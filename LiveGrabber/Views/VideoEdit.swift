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

    // MARK: - 加载

    func load(source: VideoEditSource) async {
        do {
            let url: URL
            switch source {
            case .remote(let remote, let referer, _):
                var headers: [String: String] = [:]
                if let referer = referer, !referer.isEmpty { headers["Referer"] = referer }
                url = try await VideoDownloadService.shared.download(remote, headers: headers)
            case .local(let local):
                url = local
            }
            localURL = url

            let asset = AVURLAsset(url: url)
            let cm = try await asset.load(.duration)
            let seconds = CMTimeGetSeconds(cm)
            duration = seconds

            player = AVPlayer(url: url)
            frames = extractFrames(asset: asset, count: 15)
            state = .ready
        } catch {
            errorMessage = error.localizedDescription
            state = .error
        }
    }

    // MARK: - 抽帧（只读平铺展示）

    /// 平铺抽帧，仅用于展示视频切片，不做封面选取。
    private func extractFrames(asset: AVURLAsset, count: Int) -> [UIImage] {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 240, height: 240)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero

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

    // MARK: - 确认

    /// 返回视频本地 URL；封面由转换器按 Live Photo 限制自动选取（中间帧），无需用户选帧。
    func confirm() async -> (URL, URL?)? {
        guard let localURL = localURL else { return nil }
        state = .exporting
        state = .ready
        return (localURL, nil)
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
