import SwiftUI
import AVFoundation
import UIKit

/// 视频编辑来源：远程直链（需下载）或本地文件。
enum VideoEditSource {
    case remote(url: String, referer: String?)
    case local(URL)
}

/// 视频编辑流程：
/// 1. 加载/下载视频；2. 抽帧平铺展示（只读，便于查看内容）。
/// 封面与截取交由转换器按 Live Photo 限制自动处理，无需用户操作。
@MainActor
final class VideoEditViewModel: ObservableObject {
    enum State { case loading, ready, exporting, error }

    @Published var state: State = .loading
    @Published var duration: TimeInterval = 0
    @Published var frames: [UIImage] = []
    @Published var errorMessage: String = ""

    var player: AVPlayer?
    private var localURL: URL?
    /// 远程直链信息（流式播放用）：保存 / 转实况图时按需整段下载
    private var remoteURLString: String?
    private var remoteHeaders: [String: String] = [:]
    /// 标记是否已回退到「下载到本地再播放」，避免重复触发
    private var didFallback = false
    /// 播放失败观察（AVPlayer 不携带 WebView Cookie 时 item.status 会变 .failed）
    var itemObservation: NSKeyValueObservation?
    /// 下载进度（0~1）与进行中标志，供「保存视频」展示进度条
    @Published var downloadProgress: Double = 0
    @Published var isDownloading = false

    // MARK: - 加载

    /// 加载视频到预览。
    /// 远程直链采用「渐进式流式播放」：直接把带请求头的远程 URL 交给 AVPlayer，
    /// 由系统用 HTTP Range 边下边播（长视频网站同款方案），无需整段下载完才出播放器；
    /// 本地下载推迟到用户点击「保存视频 / 转为实况图」时才发生。
    func load(source: VideoEditSource) async {
        // 切换来源 / 清晰度时，先清掉旧的播放器与缓存
        player?.pause()
        player = nil
        itemObservation = nil
        frames = []
        localURL = nil
        remoteURLString = nil
        remoteHeaders = [:]
        didFallback = false

        do {
            switch source {
            case .remote(let remote, let referer):
                var headers: [String: String] = ["User-Agent": VideoDownloadService.mobileUserAgent]
                if let referer = referer, !referer.isEmpty { headers["Referer"] = referer }
                // 同步 WebView 的站点 Cookie：站点以自身域名代理视频流时，原生请求必须带会话 Cookie，否则 403
                if let url = URL(string: remote),
                   let ch = MediaCookieJar.shared.cookieHeader(for: url), !ch.isEmpty {
                    headers["Cookie"] = ch
                }
                remoteURLString = remote
                remoteHeaders = headers

                guard let url = URL(string: remote) else { throw DownloadError.invalidURL }

                // 关键优化：不再整段下载，直接拿远程直链做 AVURLAsset 流式播放
                let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
                let cm = try await asset.load(.duration)
                duration = CMTimeGetSeconds(cm)

                let item = AVPlayerItem(asset: asset)
                let p = AVPlayer(playerItem: item)
                p.automaticallyWaitsToMinimizeStalling = false
                player = p

                // 立即进入就绪态：播放器秒出并开始流式播放，不再等待整段下载
                state = .ready

                // 观察播放失败：AVPlayer 不携带 WebView Cookie，防盗链视频会在播放时才报 .failed，
                // 此时回退为「下载到本地再播放」（下载请求会带上 Cookie）。
                observeItem(item, remote: remote, headers: headers)

                // 抽帧在后台异步完成（仅 <10s 视频展示平铺），不阻塞播放器展示
                let dur = duration
                if dur > 0 {
                    Task.detached(priority: .utility) { [weak self] in
                        let imgs = Self.extractFrames(from: asset, duration: dur, count: 15)
                        await MainActor.run { self?.frames = imgs }
                    }
                }

            case .local(let local):
                localURL = local
                let asset = AVURLAsset(url: local)
                let cm = try await asset.load(.duration)
                duration = CMTimeGetSeconds(cm)
                player = AVPlayer(url: local)
                frames = Self.extractFrames(from: asset, duration: duration, count: 15)
                state = .ready
            }
        } catch {
            // 直链流式播放失败（多为 403 / 防盗链）：回退为「下载到本地再播放」
            if case .remote(let remote, let referer) = source {
                await fallbackToLocal(remote: remote, referer: referer)
            } else {
                errorMessage = error.localizedDescription
                state = .error
            }
        }
    }

    // MARK: - 播放失败兜底

    private func observeItem(_ item: AVPlayerItem, remote: String, headers: [String: String]) {
        itemObservation = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
            guard observed.status == .failed else { return }
            Task { @MainActor in
                await self?.maybeFallback(remote: remote, headers: headers)
            }
        }
    }

    private func maybeFallback(remote: String, headers: [String: String]) async {
        guard !didFallback else { return }
        await fallbackToLocal(remote: remote, headers: headers)
    }

    /// 流式播放失败（403 / 防盗链）时的兜底：先尝试原生整段下载（带 Cookie + Referer），
    /// 若仍失败则改由隐藏 WebView 自身上下文取流（携带其会话 Cookie，最贴近浏览器），写本地后再播放。
    private func fallbackToLocal(remote: String, referer: String? = nil, headers: [String: String] = [:]) async {
        guard !didFallback else { return }
        didFallback = true
        guard let url = URL(string: remote) else {
            errorMessage = "视频地址无效，无法播放"
            state = .error
            return
        }
        var h = headers
        if h["Referer"] == nil, let referer = referer, !referer.isEmpty { h["Referer"] = referer }
        if h["Cookie"] == nil, let ch = MediaCookieJar.shared.cookieHeader(for: url), !ch.isEmpty { h["Cookie"] = ch }

        // 回到加载态，提示「正在准备视频…」
        state = .loading
        errorMessage = ""

        // 1) 先尝试原生下载（带 Referer + Cookie）
        if let localURL = try? await VideoDownloadService.shared.download(remote, headers: h) {
            self.localURL = localURL
            await playLocal(localURL)
            return
        }
        // 2) 原生失败（多为 403 / 防盗链）：改由隐藏 WebView 自身上下文取流（携带其会话 Cookie，最贴近浏览器）
        do {
            let localURL = try await downloadViaWebView(remote: remote, referer: referer)
            self.localURL = localURL
            await playLocal(localURL)
        } catch {
            errorMessage = error.localizedDescription
            state = .error
        }
    }

    /// 下载到本地再播放（本地文件无防盗链问题）
    private func playLocal(_ url: URL) async {
        do {
            let asset = AVURLAsset(url: url)
            let cm = try await asset.load(.duration)
            duration = CMTimeGetSeconds(cm)
            let item = AVPlayerItem(asset: asset)
            let p = AVPlayer(playerItem: item)
            p.automaticallyWaitsToMinimizeStalling = false
            player = p
            state = .ready
        } catch {
            errorMessage = error.localizedDescription
            state = .error
        }
    }

    /// 经隐藏 WebView 自身上下文取流（自动携带 WebView 会话 Cookie），返回本地文件 URL
    private func downloadViaWebView(remote: String, referer: String?, onProgress: ((Double) -> Void)? = nil) async throws -> URL {
        try await withCheckedThrowingContinuation { cont in
            MediaFetchBridge.shared.fetch(url: remote, referer: referer, onProgress: onProgress) { result in
                cont.resume(with: result)
            }
        }
    }

    // MARK: - 抽帧（只读平铺展示）

    /// 平铺抽帧，仅用于展示视频切片，不做封面选取。
    /// 不在主线程调用（远程直链下逐帧抽图 = 多次范围请求，放后台执行）。
    private nonisolated static func extractFrames(from asset: AVURLAsset, duration: TimeInterval, count: Int) -> [UIImage] {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 240, height: 240)
        // 不强制精确帧（默认容差吸附到最近关键帧），远程直链下可显著减少范围请求

        var result: [UIImage] = []
        guard duration > 0 else { return result }
        guard count > 1 else {
            if let cg = try? generator.copyCGImage(at: .zero, actualTime: nil) {
                result.append(UIImage(cgImage: cg))
            }
            return result
        }
        for i in 0..<count {
            let t = CMTime(seconds: duration * Double(i) / Double(count - 1), preferredTimescale: 600)
            if let cg = try? generator.copyCGImage(at: t, actualTime: nil) {
                result.append(UIImage(cgImage: cg))
            }
        }
        if result.isEmpty, let cg = try? generator.copyCGImage(at: .zero, actualTime: nil) {
            result.append(UIImage(cgImage: cg))
        }
        return result
    }

    /// 下载当前来源到本地（带进度回调），供「保存视频」展示进度。
    /// 原生下载失败（403 / 防盗链）时兜底为 WebView 自身上下文取流。
    func downloadCurrent(_ source: VideoEditSource) async throws -> URL {
        let remote: String
        let baseHeaders: [String: String]
        let referer: String?
        switch source {
        case .remote(let url, let ref):
            remote = url
            referer = ref
            var h: [String: String] = ["User-Agent": VideoDownloadService.mobileUserAgent]
            if let ref = ref, !ref.isEmpty { h["Referer"] = ref }
            if let u = URL(string: url), let ch = MediaCookieJar.shared.cookieHeader(for: u), !ch.isEmpty { h["Cookie"] = ch }
            baseHeaders = h
        case .local(let url):
            return url
        }
        isDownloading = true
        downloadProgress = 0
        defer { isDownloading = false }
        // 1) 原生下载（带 Referer + Cookie）
        if let url = try? await VideoDownloadService.shared.download(remote, headers: baseHeaders, onProgress: { p in
            Task { @MainActor in self.downloadProgress = p }
        }) {
            return url
        }
        // 2) 兜底：WebView 自身上下文取流（携带会话 Cookie）
        return try await downloadViaWebView(remote: remote, referer: referer) { p in
            Task { @MainActor in self.downloadProgress = p }
        }
    }

    // MARK: - 确认

    /// 返回视频本地 URL；封面由转换器按 Live Photo 限制自动选取（中间帧），无需用户选帧。
    /// 远程直链预览时本地文件尚未下载，这里按需整段下载（流式播放不影响预览，下载只在用户真正转换时发生）。
    func confirm() async -> (URL, URL?)? {
        do {
            let url: URL
            if let localURL = localURL {
                url = localURL
            } else if let remote = remoteURLString {
                state = .exporting
                // 1) 原生下载（带 Referer + Cookie）
                if let u = try? await VideoDownloadService.shared.download(remote, headers: remoteHeaders) {
                    url = u
                } else {
                    // 2) 兜底：WebView 自身上下文取流（携带会话 Cookie）
                    url = try await downloadViaWebView(remote: remote, referer: remoteHeaders["Referer"])
                }
                localURL = url
            } else {
                return nil
            }
            state = .ready
            return (url, nil)
        } catch {
            errorMessage = error.localizedDescription
            state = .error
            return nil
        }
    }
}

// MARK: - 帧平铺展示（只读）

/// 视频抽帧平铺展示，仅做展示，不参与封面选取。
struct FrameStripView: View {
    let frames: [UIImage]
    private let height: CGFloat = 56

    var body: some View {
        if frames.isEmpty {
            Rectangle()
                .fill(Color.gray.opacity(0.2))
                .frame(maxWidth: .infinity, maxHeight: height)
                .overlay(Rectangle().stroke(.black, lineWidth: 2))
        } else {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(Array(frames.enumerated()), id: \.offset) { _, img in
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(height: height)
                            .frame(minWidth: 72)
                            .clipped()
                            .overlay(
                                Rectangle().stroke(.black, lineWidth: 1.5)
                                    .padding(-0.75)
                            )
                    }
                }
            }
            .frame(height: height)
            .overlay(Rectangle().stroke(.black, lineWidth: 2))
        }
    }
}
