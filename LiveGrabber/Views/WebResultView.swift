import SwiftUI
import PhotosUI

/// 解析结果原生展示页：把网页里抓到的图片与视频分别列出。
/// - 图片：网格展示，可单张或一键全存相册；
/// - 视频：列表展示，点击「转为实况图」走原有 Live Photo 管线。
struct WebResultView: View {
    let images: [String]
    let videos: [String]
    let referer: String?
    /// 用户点了某个视频，回调交给上层去转 Live Photo
    var onPickVideo: (String, String?) -> Void
    var onBack: () -> Void
    @EnvironmentObject var appState: AppState

    @State private var saving = false
    @State private var statusMessage: String?
    @State private var previewImage: String?

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: 110, maximum: 160), spacing: 10)]
    }

    var body: some View {
        ZStack {
            BrutalistColors.offWhite.ignoresSafeArea()

            VStack(spacing: 0) {
                header
                Divider().background(Color.black)

                if images.isEmpty && videos.isEmpty {
                    Spacer()
                    Text("未识别到可保存的图片或视频")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.black)
                    Spacer()
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            if !images.isEmpty { imageSection }
                            if !videos.isEmpty { videoSection }
                        }
                        .padding(.vertical, 16)
                    }
                }

                if let status = statusMessage {
                    Text(status)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(BrutalistColors.yellow)
                }
            }
        }
        .sheet(item: $previewImage) { url in
            imagePreview(url)
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .black))
                    .foregroundColor(.black)
                    .frame(width: 34, height: 34)
                    .background(.white)
                    .overlay(Rectangle().stroke(.black, lineWidth: 2))
            }
            Text("解析结果")
                .font(.system(size: 18, weight: .black))
                .foregroundColor(.black)
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(BrutalistColors.yellow)
    }

    // MARK: - 图片区

    private var imageSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("图片 (\(images.count))")
                    .font(.system(size: 14, weight: .black))
                    .foregroundColor(.black)
                Spacer()
                if !saving {
                    Button(action: { Task { await saveAllImages() } }) {
                        Text("全部保存")
                            .font(.system(size: 12, weight: .black))
                            .foregroundColor(.black)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(BrutalistColors.green)
                            .overlay(Rectangle().stroke(.black, lineWidth: 2))
                    }
                }
            }
            .padding(.horizontal, 16)

            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(images, id: \.self) { url in
                    AsyncImage(url: URL(string: url)) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFill()
                        default:
                            Rectangle().fill(Color.gray.opacity(0.2))
                        }
                    }
                    .frame(width: 110, height: 150)
                    .overlay(Rectangle().stroke(.black, lineWidth: 2))
                    .clipped()
                    .contentShape(Rectangle())
                    .onTapGesture { previewImage = url }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    // MARK: - 视频区

    private var videoSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("视频 (\(videos.count))")
                .font(.system(size: 14, weight: .black))
                .foregroundColor(.black)
                .padding(.horizontal, 16)

            VStack(spacing: 10) {
                ForEach(Array(videos.enumerated()), id: \.element) { idx, url in
                    Button {
                        onPickVideo(url, refererFor(url))
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "play.circle.fill")
                                .font(.system(size: 28, weight: .black))
                                .foregroundColor(.black)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("视频 \(idx + 1)")
                                    .font(.system(size: 13, weight: .black))
                                    .foregroundColor(.black)
                                Text("转为实况图")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundColor(.gray)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundColor(.black)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.white)
                        .overlay(Rectangle().stroke(.black, lineWidth: 2))
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    // MARK: - 图片预览（点击放大 + 保存）

    private func imagePreview(_ urlString: String) -> some View {
        ZStack {
            BrutalistColors.offWhite.ignoresSafeArea()
            VStack(spacing: 16) {
                HStack {
                    Button(action: { previewImage = nil }) {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .black))
                            .foregroundColor(.black)
                            .frame(width: 34, height: 34)
                            .background(.white)
                            .overlay(Rectangle().stroke(.black, lineWidth: 2))
                    }
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)

                if let url = URL(string: urlString) {
                    AsyncImage(url: url) { phase in
                        switch phase {
                        case .success(let image):
                            image.resizable().scaledToFit()
                        default:
                            ProgressView()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                BrutalistButton(title: "保存到相册", backgroundColor: BrutalistColors.green) {
                    Task {
                        await saveOne(urlString)
                        previewImage = nil
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
        }
    }

    // MARK: - 保存逻辑

    private func refererFor(_ urlString: String) -> String? {
        if let u = URL(string: urlString),
           let host = u.host?.lowercased(),
           host.contains("xhscdn") || host.contains("xiaohongshu") {
            return "https://www.xiaohongshu.com"
        }
        return referer
    }

    private func saveOne(_ urlString: String) async {
        guard !saving else { return }
        saving = true
        statusMessage = "正在保存图片…"
        do {
            let local = try await VideoDownloadService.shared.download(
                urlString, headers: refererHeaders(urlString), fileExtension: "jpg")
            try await PhotoLibraryService.shared.saveImage(url: local)
            try? FileManager.default.removeItem(at: local)
            await MainActor.run { statusMessage = "已保存 1 张图片" }
        } catch {
            await MainActor.run { statusMessage = "保存失败：\(error.localizedDescription)" }
        }
        saving = false
    }

    private func saveAllImages() async {
        guard !saving, !images.isEmpty else { return }
        saving = true
        var ok = 0
        for url in images {
            do {
                let local = try await VideoDownloadService.shared.download(
                    url, headers: refererHeaders(url), fileExtension: "jpg")
                try await PhotoLibraryService.shared.saveImage(url: local)
                try? FileManager.default.removeItem(at: local)
                ok += 1
                await MainActor.run { statusMessage = "已保存 \(ok)/\(images.count) 张" }
            } catch {
                await MainActor.run { statusMessage = "第 \(ok+1) 张保存失败，已跳过" }
            }
        }
        await MainActor.run { statusMessage = "共保存 \(ok) 张图片" }
        saving = false
    }

    private func refererHeaders(_ urlString: String) -> [String: String] {
        if let r = refererFor(urlString), !r.isEmpty {
            return ["Referer": r]
        }
        return [:]
    }
}

extension String: Identifiable {
    public var id: String { self }
}
