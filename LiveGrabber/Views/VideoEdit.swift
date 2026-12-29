import SwiftUI
import AVFoundation
import UIKit

/// 视频编辑来源：远程直链（需下载）或本地文件。
enum VideoEditSource {
    case remote(url: String, referer: String?, qualities: [VideoQuality] = [])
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
    /// 记录来源：远程视频流式播放阶段不落盘，转实况图时才按需下载完整文件
    private var currentSource: VideoEditSource?
    /// 循环播放观察者（播完自动回到开头继续播放）
    private var loopObserver: NSObjectProtocol?

    /// 开启循环播放：播到结尾不停止，自动 seek 回 0 继续。
    /// 预览场景下用户不用反复点播放；切换清晰度 / 重新加载时会先移除旧观察者。
    private func enableLoop(for player: AVPlayer) {
        disableLoop()
        player.actionAtItemEnd = .none
        loopObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak player] _ in
            guard let player else { return }
            player.seek(to: .zero) { _ in
                if player.rate == 0 { player.play() }
            }
        }
    }

    private func disableLoop() {
        if let obs = loopObserver {
            NotificationCenter.default.removeObserver(obs)
            loopObserver = nil
        }
    }

    deinit {
        if let obs = loopObserver { NotificationCenter.default.removeObserver(obs) }
    }

    // MARK: - 加载

    /// 远程视频**流式播放**：AVPlayer 直接加载远程直链（带 Referer），边下边播，缩短等待；
    /// 本地视频直接加载。转实况图需要的完整文件在 confirm 时才下载。
    func load(source: VideoEditSource) async {
        currentSource = source
        // 重置上次状态（切换清晰度时会重复调用）
        disableLoop()
        player?.pause()
        player = nil
        frames = []
        duration = 0
        localURL = nil
        do {
            switch source {
            case .remote(let remote, let referer, _):
                guard let url = URL(string: remote) else { throw DownloadError.invalidURL }
                var headers: [String: String] = [:]
                if let referer = referer, !referer.isEmpty { headers["Referer"] = referer }
                let options = headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": headers]
                let asset = AVURLAsset(url: url, options: options)
                // 先就绪播放器（流式，边下边播），时长与抽帧异步填充，不阻塞播放
                let p = AVPlayer(playerItem: AVPlayerItem(asset: asset))
                enableLoop(for: p)
                player = p
                state = .ready
                let dur = (try? await asset.load(.duration)).map { CMTimeGetSeconds($0) } ?? 0
                duration = dur
                // 抽帧放后台线程，避免远程拉取阻塞主线程
                Task.detached(priority: .userInitiated) { [weak self, asset, dur] in
                    guard let self else { return }
                    let f = self.generateFrames(asset: asset, count: 15, duration: dur)
                    await MainActor.run { self.frames = f }
                }
            case .local(let local):
                localURL = local
                let asset = AVURLAsset(url: local)
                let cm = try await asset.load(.duration)
                duration = CMTimeGetSeconds(cm)
                let p = AVPlayer(url: local)
                enableLoop(for: p)
                player = p
                frames = generateFrames(asset: asset, count: 15, duration: duration)
                state = .ready
            }
        } catch {
            errorMessage = error.localizedDescription
            state = .error
        }
    }

    // MARK: - 抽帧（只读平铺展示）

    /// 平铺抽帧，仅用于展示视频切片，不做封面选取。nonisolated 以便远程视频在后台线程抽帧。
    nonisolated private func generateFrames(asset: AVURLAsset, count: Int, duration: TimeInterval) -> [UIImage] {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 240, height: 240)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero

        var result: [UIImage] = []
        guard duration > 0, count > 1 else {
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

    // MARK: - 确认

    /// 返回视频本地 URL；封面由转换器按 Live Photo 限制自动选取（中间帧），无需用户选帧。
    /// 远程视频流式播放阶段并未落盘，这里才把完整文件下载到本地（转实况图属用户主动操作，等待可接受）。
    func confirm() async -> (URL, URL?)? {
        state = .exporting
        defer { state = .ready }
        if let localURL = localURL { return (localURL, nil) }
        guard let source = currentSource,
              case .remote(let remote, let referer, _) = source else { return nil }
        var headers: [String: String] = [:]
        if let referer = referer, !referer.isEmpty { headers["Referer"] = referer }
        guard let local = try? await VideoDownloadService.shared.download(remote, headers: headers) else { return nil }
        localURL = local
        return (local, nil)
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
