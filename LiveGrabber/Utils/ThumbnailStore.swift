import Foundation
import UIKit
import AVFoundation

/// 把图片/视频生成小尺寸缩略图，写入 App 沙盒（applicationSupport/Thumbnails），
/// 返回 `file://` 绝对路径字符串，供 HistoryItem.coverURL 持久化使用。
///
/// 注意：缩略图用本地文件而非远程 URL，原因有二：
/// 1) 远程封面（如 xhscdn）常需 Referer，AsyncImage 无法附带 → 加载失败；
/// 2) 远程 URL 可能过期。本地文件最可靠。
enum ThumbnailStore {

    /// 从已下载到本地的图片文件生成缩略图
    static func thumbnailURL(fromImageAt fileURL: URL, maxSize: CGFloat = 240) -> String? {
        guard let src = UIImage(contentsOfFile: fileURL.path) else { return nil }
        let thumb = scaled(src, max: maxSize)
        guard let data = thumb.pngData() else { return nil }
        return write(data)
    }

    /// 从本地视频文件抽取某一帧作为封面缩略图
    static func thumbnailURL(fromVideoAt fileURL: URL, at time: Double = 0.1, maxSize: CGFloat = 240) -> String? {
        let asset = AVURLAsset(url: fileURL)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: maxSize * 2, height: maxSize * 2)
        do {
            let cg = try gen.copyCGImage(
                at: CMTime(seconds: time, preferredTimescale: 600),
                actualTime: nil
            )
            let img = UIImage(cgImage: cg)
            guard let data = img.pngData() else { return nil }
            return write(data)
        } catch {
            return nil
        }
    }

    // MARK: - 内部

    private static func scaled(_ image: UIImage, max: CGFloat) -> UIImage {
        let ratio = min(max / image.size.width, max / image.size.height)
        guard ratio < 1 else { return image }
        let size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }

    private static func write(_ data: Data) -> String? {
        let file = directory().appendingPathComponent(UUID().uuidString + ".png")
        do {
            try data.write(to: file)
            return file.absoluteString
        } catch {
            return nil
        }
    }

    private static func directory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("Thumbnails", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
}
