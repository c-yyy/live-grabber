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
            case .remote(let remote, let referer):
                // 站点（抖音 / 快手等）CDN 会校验 Referer 与移动端 UA，原生请求必须伪装，
                // 否则一律 403。这是经实测稳定可用的原生直连方案。
                var headers: [String: String] = ["User-Agent": VideoDownloadService.mobileUserAgent]
                if let referer = referer, !referer.isEmpty { headers["Referer"] = referer }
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

    /// 下载当前来源到本地（带进度回调），供「保存视频」展示进度
    func downloadCurrent(_ source: VideoEditSource) async throws -> URL {
        let remote: String
        let headers: [String: String]
        switch source {
        case .remote(let url, let referer):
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
