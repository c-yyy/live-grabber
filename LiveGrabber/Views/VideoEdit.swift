import SwiftUI
import AVFoundation
import UIKit

/// 视频编辑来源：远程直链（需下载）或本地文件。
enum VideoEditSource {
    case remote(url: String, referer: String?, fileSize: String? = nil)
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
        frames = []
        localURL = nil
        remoteURLString = nil
        remoteHeaders = [:]

        do {
            switch source {
            case .remote(let remote, let referer, let fileSize):
                var headers: [String: String] = ["User-Agent": VideoDownloadService.mobileUserAgent]
                if let referer = referer, !referer.isEmpty { headers["Referer"] = referer }
                remoteURLString = remote
                remoteHeaders = headers

                // 判断是否需要自动播放：解析站已给文件大小时，>10MB 不自动播放；
                // 未给大小时无法快速判断，默认不自动播放（封面占位，点击才加载），避免自动加载超时。
                let bytes = fileSize.flatMap { Self.parseFileSize($0) }
                let tenMB: Int64 = 10 * 1024 * 1024
                let autoPlay = bytes.map { $0 <= tenMB } ?? false

                if autoPlay {
                    guard let url = URL(string: remote) else { throw DownloadError.invalidURL }
                    // 关键优化：不再整段下载，直接拿远程直链做 AVURLAsset 流式播放
                    let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
                    let cm = try await asset.load(.duration)
                    duration = CMTimeGetSeconds(cm)

                    let item = AVPlayerItem(asset: asset)
                    let p = AVPlayer(playerItem: item)
                    p.automaticallyWaitsToMinimizeStalling = false
                    player = p

                    state = .ready

                    let dur = duration
                    if dur > 0 {
                        Task.detached(priority: .utility) { [weak self] in
                            let imgs = Self.extractFrames(from: asset, duration: dur, count: 15)
                            await MainActor.run { self?.frames = imgs }
                        }
                    }
                } else {
                    // 长视频 / 大视频 / 未知大小：不自动加载播放，仅封面占位，等待用户点击播放
                    duration = 0
                    state = .ready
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
            errorMessage = error.localizedDescription
            state = .error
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

    /// 用户点击封面后才真正加载并播放（避免长/大视频自动加载导致的超时与长等待）
    func startPlayback() {
        guard player == nil else { player?.play(); return }
        guard let remote = remoteURLString, let url = URL(string: remote) else { return }
        let headers = remoteHeaders
        let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": headers])
        Task {
            do {
                let cm = try await asset.load(.duration)
                let dur = CMTimeGetSeconds(cm)
                let item = AVPlayerItem(asset: asset)
                let p = AVPlayer(playerItem: item)
                p.automaticallyWaitsToMinimizeStalling = false
                duration = dur
                player = p
                p.play()
            } catch {
                errorMessage = error.localizedDescription
                state = .error
            }
        }
    }

    /// 解析文件大小字符串（如 "12.3MB" / "5.6M" / "1024KB"）→ 字节数
    private nonisolated static func parseFileSize(_ text: String) -> Int64? {
        let pattern = #"(\d+(?:\.\d+)?)\s*(KB|MB|GB|TB|K|M|G|T)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let numRange = Range(match.range(at: 1), in: text),
              let unitRange = Range(match.range(at: 2), in: text),
              let num = Double(text[numRange]) else { return nil }
        let unit = text[unitRange].uppercased()
        let mult: Int64
        switch unit {
        case "KB", "K": mult = 1024
        case "MB", "M": mult = 1024 * 1024
        case "GB", "G": mult = 1024 * 1024 * 1024
        case "TB", "T": mult = 1024 * 1024 * 1024 * 1024
        default: return nil
        }
        return Int64(num * Double(mult))
    }

    /// 下载当前来源到本地（带进度回调），供「保存视频」展示进度
    func downloadCurrent(_ source: VideoEditSource) async throws -> URL {
        let remote: String
        let headers: [String: String]
        switch source {
        case .remote(let url, let referer, _):
            remote = url
            var h: [String: String] = ["User-Agent": VideoDownloadService.mobileUserAgent]
            if let referer = referer, !referer.isEmpty { h["Referer"] = referer }
            headers = h
        case .local(let url):
            return url
        }
        isDownloading = true
        downloadProgress = 0
        defer { isDownloading = false }
        return try await VideoDownloadService.shared.download(remote, headers: headers) { p in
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
                url = try await VideoDownloadService.shared.download(remote, headers: remoteHeaders)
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
