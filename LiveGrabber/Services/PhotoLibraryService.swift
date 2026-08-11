import Photos
import UIKit

/// 相册保存错误
enum PhotoLibraryError: LocalizedError {
    case permissionDenied
    case saveFailed(String)

    var errorDescription: String? {
        switch self {
        case .permissionDenied:        return "相册权限被拒绝，请在设置中开启"
        case .saveFailed(let msg):     return "保存失败: \(msg)"
        }
    }
}

/// 相册保存服务
final class PhotoLibraryService {
    /// 全局单例（供 SwiftUI View 直接调用保存）
    static let shared = PhotoLibraryService()

    /// 检查相册写入权限
    func checkPermission() async -> PHAuthorizationStatus {
        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .notDetermined {
            return await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        }
        return status
    }

    /// 将 JPEG + MOV 配对保存为 Live Photo
    func saveLivePhoto(imageURL: URL, videoURL: URL) async throws {
        let status = await checkPermission()
        guard status == .authorized || status == .limited else {
            throw PhotoLibraryError.permissionDenied
        }

        Logger.info("开始保存 Live Photo 到相册")

        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, fileURL: imageURL, options: nil)
            request.addResource(with: .pairedVideo, fileURL: videoURL, options: nil)
        }

        Logger.info("Live Photo 保存成功")
    }

    /// 将单张图片保存到相册（用于网页里直接抓取到的图片）
    func saveImage(url: URL) async throws {
        let status = await checkPermission()
        guard status == .authorized || status == .limited else {
            throw PhotoLibraryError.permissionDenied
        }

        Logger.info("开始保存图片到相册")

        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: url)
        }

        Logger.info("图片保存成功")
    }

    /// 将视频文件保存到相册
    func saveVideo(url: URL) async throws {
        let status = await checkPermission()
        guard status == .authorized || status == .limited else {
            throw PhotoLibraryError.permissionDenied
        }

        Logger.info("开始保存视频到相册")

        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
        }

        Logger.info("视频保存成功")
    }

    /// 打开系统相册
    func openPhotoLibrary() {
        guard let url = URL(string: "photos-redirect://") else { return }
        DispatchQueue.main.async {
            UIApplication.shared.open(url)
        }
    }

    /// 清理 Live Photo 临时文件
    func cleanupLivePhotoFiles(resources: LivePhotoResources) {
        try? FileManager.default.removeItem(at: resources.imageURL)
        try? FileManager.default.removeItem(at: resources.videoURL)
        Logger.info("已清理 Live Photo 临时文件")
    }
}
