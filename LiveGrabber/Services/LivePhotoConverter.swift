import AVFoundation
import ImageIO
import Photos
import UIKit
import CoreMedia

/// 转换错误
enum ConverterError: LocalizedError {
    case keyFrameExtractionFailed
    case jpegCreationFailed
    case jpegFinalizeFailed
    case exportSessionFailed
    case exportFailed(String)
    case exportCancelled
    case videoTrimFailed

    var errorDescription: String? {
        switch self {
        case .keyFrameExtractionFailed:  return "关键帧提取失败"
        case .jpegCreationFailed:        return "JPEG 创建失败"
        case .jpegFinalizeFailed:        return "JPEG 写入失败"
        case .exportSessionFailed:       return "导出会话创建失败"
        case .exportFailed(let msg):     return "视频导出失败: \(msg)"
        case .exportCancelled:           return "视频导出已取消"
        case .videoTrimFailed:           return "视频截取失败"
        }
    }
}

/// Live Photo 资源对
struct LivePhotoResources {
    let imageURL: URL
    let videoURL: URL
    let assetIdentifier: String
}

/// Live Photo 转换核心
final class LivePhotoConverter {

    /// 最大视频时长（秒），超过则截取中间段
    private let maxVideoDuration: TimeInterval = 5.0

    /// 截取段时长（秒）
    private let clipDuration: TimeInterval = 3.0

    // MARK: - Public

    /// 主入口：视频 → Live Photo 资源对
    /// - Parameters:
    ///   - videoURL: 输入视频文件 URL
    ///   - progress: 进度回调（阶段 + 0.0~1.0）
    /// - Returns: Live Photo 资源对
    func convert(
        videoURL: URL,
        coverImageURL: URL? = nil,
        progress: @escaping (ConvertPhase, Double) -> Void
    ) async throws -> LivePhotoResources {

        let assetIdentifier = UUID().uuidString
        let videoAsset = AVURLAsset(url: videoURL)

        // 获取视频时长
        let duration = try await videoAsset.load(.duration)
        let durationSeconds = CMTimeGetSeconds(duration)
        Logger.info("视频时长: \(durationSeconds)秒")

        // 判断是否需要截取
        var sourceVideoURL = videoURL
        var needsCleanup = false

        if durationSeconds > maxVideoDuration {
            // Phase 0: 截取中间段
            progress(.extractingFrame, 0.1)
            let trimmedURL = try await trimVideo(asset: videoAsset, duration: duration)
            sourceVideoURL = trimmedURL
            needsCleanup = true
            progress(.extractingFrame, 0.3)
        }

        defer {
            if needsCleanup {
                try? FileManager.default.removeItem(at: sourceVideoURL)
            }
        }

        let sourceAsset = AVURLAsset(url: sourceVideoURL)
        let sourceDuration = try await sourceAsset.load(.duration)
        let midTime = CMTime(
            seconds: CMTimeGetSeconds(sourceDuration) / 2.0,
            preferredTimescale: sourceDuration.timescale
        )

        // Phase 1: 封面帧（优先用编辑选中的封面，否则抽中间帧）
        progress(.extractingFrame, 0.4)
        let keyFrame: CGImage
        if let coverURL = coverImageURL,
           let src = CGImageSourceCreateWithURL(coverURL as CFURL, nil),
           let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) {
            keyFrame = cg
        } else {
            keyFrame = try await extractKeyFrame(from: sourceVideoURL, at: midTime)
        }
        progress(.extractingFrame, 1.0)

        // Phase 2: 写入 JPEG + 元数据
        progress(.writingJPEG, 0)
        let jpegURL = try writeJPEG(from: keyFrame, assetIdentifier: assetIdentifier)
        progress(.writingJPEG, 1.0)

        // Phase 3: 导出 MOV + 元数据
        progress(.exportingMOV, 0)
        let movURL = try await exportToMOV(
            from: sourceVideoURL,
            assetIdentifier: assetIdentifier
        ) { p in
            progress(.exportingMOV, p)
        }
        progress(.exportingMOV, 1.0)

        return LivePhotoResources(
            imageURL: jpegURL,
            videoURL: movURL,
            assetIdentifier: assetIdentifier
        )
    }

    /// 实况图直配：平台已经同时给了静态帧和动态视频，直接配对即可。
    ///
    /// 与 `convert(videoURL:)` 的区别：不从视频里抽帧，而是用平台下发的原图。
    /// 小红书实况图的原图分辨率通常高于视频帧，成片更清晰。
    func pair(
        imageURL: URL,
        videoURL: URL,
        progress: @escaping (ConvertPhase, Double) -> Void
    ) async throws -> LivePhotoResources {

        let assetIdentifier = UUID().uuidString

        // Phase 1: 读原图
        progress(.extractingFrame, 0.3)
        guard let source = CGImageSourceCreateWithURL(imageURL as CFURL, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ConverterError.keyFrameExtractionFailed
        }
        progress(.extractingFrame, 1.0)

        // Phase 2: 重写 JPEG 并注入 AssetIdentifier
        progress(.writingJPEG, 0)
        let jpegURL = try writeJPEG(from: cgImage, assetIdentifier: assetIdentifier)
        progress(.writingJPEG, 1.0)

        // Phase 3: 视频过长时先截中段，再转封装 MOV
        var sourceVideoURL = videoURL
        var needsCleanup = false
        let asset = AVURLAsset(url: videoURL)
        let duration = try await asset.load(.duration)
        if CMTimeGetSeconds(duration) > maxVideoDuration {
            sourceVideoURL = try await trimVideo(asset: asset, duration: duration)
            needsCleanup = true
        }
        defer {
            if needsCleanup { try? FileManager.default.removeItem(at: sourceVideoURL) }
        }

        progress(.exportingMOV, 0)
        let movURL = try await exportToMOV(from: sourceVideoURL, assetIdentifier: assetIdentifier) { p in
            progress(.exportingMOV, p)
        }
        progress(.exportingMOV, 1.0)

        Logger.info("实况图直配完成（用原图，未抽帧）")
        return LivePhotoResources(imageURL: jpegURL, videoURL: movURL, assetIdentifier: assetIdentifier)
    }

    // MARK: - 视频截取

    /// 截取视频中间段（3秒）
    private func trimVideo(asset: AVURLAsset, duration: CMTime) async throws -> URL {
        let totalSeconds = CMTimeGetSeconds(duration)
        let midPoint = totalSeconds / 2.0
        let startTime = max(0, midPoint - clipDuration / 2.0)
        let startCM = CMTime(seconds: startTime, preferredTimescale: duration.timescale)
        let endCM = CMTime(seconds: startTime + clipDuration, preferredTimescale: duration.timescale)
        let timeRange = CMTimeRange(start: startCM, end: endCM)

        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("trimmed_\(UUID().uuidString).mp4")

        try? FileManager.default.removeItem(at: outputURL)

        guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            throw ConverterError.exportSessionFailed
        }

        exporter.outputURL = outputURL
        exporter.outputFileType = AVFileType.mp4
        exporter.timeRange = timeRange
        exporter.shouldOptimizeForNetworkUse = true

        return try await withCheckedThrowingContinuation { continuation in
            exporter.exportAsynchronously {
                switch exporter.status {
                case .completed:
                    Logger.info("视频截取完成: \(startTime)~\(startTime + 3)秒")
                    continuation.resume(returning: outputURL)
                case .failed:
                    continuation.resume(throwing: exporter.error ?? ConverterError.videoTrimFailed)
                case .cancelled:
                    continuation.resume(throwing: ConverterError.exportCancelled)
                default:
                    continuation.resume(throwing: ConverterError.videoTrimFailed)
                }
            }
        }
    }

    // MARK: - 关键帧提取

    /// 从视频中提取指定时间点的关键帧
    private func extractKeyFrame(from videoURL: URL, at time: CMTime) async throws -> CGImage {
        let asset = AVURLAsset(url: videoURL)
        let imageGenerator = AVAssetImageGenerator(asset: asset)
        imageGenerator.appliesPreferredTrackTransform = true
        imageGenerator.requestedTimeToleranceBefore = .zero
        imageGenerator.requestedTimeToleranceAfter = .zero

        // 在后台线程执行
        let cgImage = try await Task.detached(priority: .userInitiated) {
            try imageGenerator.copyCGImage(at: time, actualTime: nil)
        }.value

        return cgImage
    }

    // MARK: - JPEG 写入

    /// 将 CGImage 写入 JPEG 文件，并注入 AssetIdentifier 元数据
    private func writeJPEG(from cgImage: CGImage, assetIdentifier: String) throws -> URL {
        let jpegURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("live_photo_\(assetIdentifier).jpg")

        // 删除已存在文件
        try? FileManager.default.removeItem(at: jpegURL)

        guard let destination = CGImageDestinationCreateWithURL(
            jpegURL as CFURL,
            "public.jpeg" as CFString,
            1,
            nil
        ) else {
            throw ConverterError.jpegCreationFailed
        }

        // 构建包含 AssetIdentifier 的元数据
        // AssetIdentifier 存储在 MakerApple.17
        let metadata: [String: Any] = [
            "{MakerApple}": [
                "17": assetIdentifier
            ]
        ]

        CGImageDestinationAddImage(destination, cgImage, metadata as CFDictionary)

        guard CGImageDestinationFinalize(destination) else {
            throw ConverterError.jpegFinalizeFailed
        }

        Logger.info("JPEG 写入完成: \(jpegURL.lastPathComponent)")
        return jpegURL
    }

    // MARK: - MOV 导出

    /// 将视频转封装为 MOV，注入 AssetIdentifier
    private func exportToMOV(
        from videoURL: URL,
        assetIdentifier: String,
        progress: @escaping (Double) -> Void
    ) async throws -> URL {

        let movURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("live_photo_\(assetIdentifier).mov")

        // 删除已存在文件
        try? FileManager.default.removeItem(at: movURL)

        let asset = AVURLAsset(url: videoURL)

        // 创建 AssetIdentifier 元数据项
        let identifierItem = AVMutableMetadataItem()
        identifierItem.key = "com.apple.quicktime.content.identifier" as NSString
        identifierItem.keySpace = .quickTimeMetadata
        identifierItem.value = assetIdentifier as NSString
        identifierItem.dataType = "com.apple.metadata.datatype.string"

        guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
            throw ConverterError.exportSessionFailed
        }

        exporter.outputURL = movURL
        exporter.outputFileType = AVFileType.mov
        exporter.metadata = [identifierItem]
        exporter.shouldOptimizeForNetworkUse = true

        return try await withCheckedThrowingContinuation { continuation in
            // 进度监听定时器
            let progressTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { timer in
                progress(Double(exporter.progress))
                if exporter.progress >= 1.0 {
                    timer.invalidate()
                }
            }

            exporter.exportAsynchronously {
                progressTimer.invalidate()
                progress(1.0)

                switch exporter.status {
                case .completed:
                    Logger.info("MOV 导出完成: \(movURL.lastPathComponent)")
                    continuation.resume(returning: movURL)
                case .failed:
                    let msg = exporter.error?.localizedDescription ?? "未知错误"
                    continuation.resume(throwing: ConverterError.exportFailed(msg))
                case .cancelled:
                    continuation.resume(throwing: ConverterError.exportCancelled)
                default:
                    continuation.resume(throwing: ConverterError.exportFailed("异常状态"))
                }
            }
        }
    }
}
