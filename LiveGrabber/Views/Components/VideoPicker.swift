import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

/// 从系统「相册」选择视频，回调本地临时文件 URL
struct PhotoVideoPicker: UIViewControllerRepresentable {
    let onPicked: (URL) -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var config = PHPickerConfiguration(photoLibrary: .shared())
        config.filter = .videos
        config.selectionLimit = 1
        config.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let parent: PhotoVideoPicker

        init(_ parent: PhotoVideoPicker) { self.parent = parent }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            picker.dismiss(animated: true)
            guard let result = results.first else { parent.onCancel(); return }

            let type = UTType.movie.identifier
            guard result.itemProvider.hasItemConformingToTypeIdentifier(type) else {
                parent.onCancel()
                return
            }

            result.itemProvider.loadFileRepresentation(forTypeIdentifier: type) { url, _ in
                guard let url = url else {
                    DispatchQueue.main.async { self.parent.onCancel() }
                    return
                }
                let ext = url.pathExtension.isEmpty ? "mov" : url.pathExtension
                let tmp = FileManager.default.temporaryDirectory
                    .appendingPathComponent("picked_\(UUID().uuidString).\(ext)")
                try? FileManager.default.removeItem(at: tmp)
                do {
                    try FileManager.default.copyItem(at: url, to: tmp)
                    DispatchQueue.main.async { self.parent.onPicked(tmp) }
                } catch {
                    DispatchQueue.main.async { self.parent.onCancel() }
                }
            }
        }
    }
}

/// 从系统「相册」选择视频（UIImagePickerController 实现）。
/// 比 PHPicker 更稳：PHPicker 依赖跨进程宿主（mobile.usermanagerd），在受限/沙箱环境下常取不到 URL；
/// UIImagePickerController 进程内直接访问相册，返回本地临时文件 URL。
struct UIImageVideoPicker: UIViewControllerRepresentable {
    let onPicked: (URL) -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.mediaTypes = ["public.movie"]
        picker.videoQuality = .typeHigh
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: UIImageVideoPicker

        init(_ parent: UIImageVideoPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            picker.dismiss(animated: true)
            guard let url = info[.mediaURL] as? URL else {
                parent.onCancel()
                return
            }
            let ext = url.pathExtension.isEmpty ? "mov" : url.pathExtension
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("album_\(UUID().uuidString).\(ext)")
            try? FileManager.default.removeItem(at: tmp)
            do {
                try FileManager.default.copyItem(at: url, to: tmp)
                parent.onPicked(tmp)
            } catch {
                parent.onCancel()
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            picker.dismiss(animated: true)
            parent.onCancel()
        }
    }
}

/// 从系统「文件」App 选择视频，回调本地临时文件 URL
struct FileVideoPicker: UIViewControllerRepresentable {
    let onPicked: (URL) -> Void
    let onCancel: () -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(
            forOpeningContentTypes: [.movie, .video, .mpeg4Movie, .quickTimeMovie, .avi]
        )
        picker.delegate = context.coordinator
        picker.allowsMultipleSelection = false
        return picker
    }

    func updateUIViewController(_ uiViewController: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let parent: FileVideoPicker

        init(_ parent: FileVideoPicker) { self.parent = parent }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else { parent.onCancel(); return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }

            let ext = url.pathExtension.isEmpty ? "mov" : url.pathExtension
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent("file_\(UUID().uuidString).\(ext)")
            try? FileManager.default.removeItem(at: tmp)
            do {
                try FileManager.default.copyItem(at: url, to: tmp)
                parent.onPicked(tmp)
            } catch {
                parent.onCancel()
            }
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
            parent.onCancel()
        }
    }
}
