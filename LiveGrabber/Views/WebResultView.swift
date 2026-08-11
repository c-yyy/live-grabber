import SwiftUI
import AVFoundation
import AVKit
import PhotosUI
import UIKit

/// 解析结果原生展示页：把网页里抓到的图片与视频分别列出。
/// - 图片：网格展示，点击单张进入**可左右滑动**的预览（分页），支持放大/缩小、旋转、保存；
/// - 视频：列表展示，每项带封面缩略图（限制在固定容器内），点击封面**抽屉式预览播放**，并提供「转为实况图」入口。
struct WebResultView: View {
    let images: [String]
    let videos: [ParsedVideo]
    let referer: String?
    /// 来源平台，用于平台相关展示（如 bilibili 时图片部分即视频封面）
    let platform: Platform
    /// 用户在视频编辑器里确认后，回调交回裁剪后的本地视频 URL 与选中的封面图 URL
    var onConvert: (URL, URL?) -> Void
    var onBack: () -> Void
    @EnvironmentObject var appState: AppState

    /// bilibili 解析时，图片部分即为视频封面：只展示 B站 域名（hdslb/bilibili）的图片。
    /// 非 bilibili 或其他平台时，原样返回所有抓到的图片。
    private var coverImages: [String] {
        if platform == .bilibili {
            let covers = images.filter { $0.contains("hdslb") || $0.contains("bilibili") }
            if !covers.isEmpty { return covers }
        }
        return images
    }

    @State private var saving = false
    @State private var statusMessage: String?
    @State private var previewImage: String?
    @State private var previewVideo: VideoPreviewTarget?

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
                            if !coverImages.isEmpty { imageSection }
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
        .sheet(item: $previewImage) { initial in
            ImagePreviewCarousel(
                images: coverImages,
                initial: initial,
                referer: referer,
                onSave: { localURL in
                    Task { await saveLocal(localURL) }
                    previewImage = nil
                },
                onClose: { previewImage = nil }
            )
        }
        .sheet(item: $previewVideo) { target in
            VideoDrawerView(
                video: target.video,
                initialQualityIndex: target.qualityIndex,
                onConvert: onConvert
            )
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
                Text("图片 (\(coverImages.count))")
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
                ForEach(coverImages, id: \.self) { url in
                    ImageThumbnailView(url: url, referer: refererFor(url))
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

            VStack(spacing: 12) {
                ForEach(Array(videos.enumerated()), id: \.element.id) { idx, video in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 12) {
                            // 封面缩略图（点击预览播放）；优先用已抓取到的真实直链（preferredURL），避免预览直链 403
                            videoThumb(url: video.preferredURL)
                                .frame(width: 90, height: 90)
                                .clipped()
                                .overlay(Rectangle().stroke(.black, lineWidth: 2))
                            .contentShape(Rectangle())
                            .onTapGesture { previewVideo = VideoPreviewTarget(video: video, qualityIndex: nil) }

                            VStack(alignment: .leading, spacing: 6) {
                                Text("视频 \(idx + 1)")
                                    .font(.system(size: 13, weight: .black))
                                    .foregroundColor(.black)
                                Text("点击封面可预览播放")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundColor(.gray)
                            Button {
                                previewVideo = VideoPreviewTarget(video: video, qualityIndex: nil)
                            } label: {
                                Text("转为实况图")
                                        .font(.system(size: 12, weight: .black))
                                        .foregroundColor(.black)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(BrutalistColors.pink)
                                        .overlay(Rectangle().stroke(.black, lineWidth: 2))
                                }
                            }
                            Spacer(minLength: 0)
                        }

                        // 清晰度选择行：点击打开视频详情页并预选该清晰度，由用户在详情页手动下载
                        qualityRow(video: video)
                    }
                    .padding(10)
                    .background(.white)
                    .overlay(Rectangle().stroke(.black, lineWidth: 2))
                }
            }
            .padding(.horizontal, 16)

            // 无水印提示：解析得到的视频均为去水印版本
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 14, weight: .black))
                    .foregroundColor(.black)
                Text("以上视频均为解析得到的无水印版本，可放心保存或转为实况图。")
                    .font(.system(size: 11))
                    .foregroundColor(BrutalistColors.gray)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(BrutalistColors.yellow.opacity(0.3))
            .overlay(Rectangle().stroke(.black, lineWidth: 2))
            .padding(.horizontal, 16)

            // 视频编辑提示：选帧功能暂未开放，引导使用原生编辑
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "info.circle.fill")
                    .font(.system(size: 14, weight: .black))
                    .foregroundColor(.black)
                Text("提示：如需更精细的裁剪或选段，可先将视频保存到相册，再使用 iOS 照片 App 自带的编辑功能处理。")
                    .font(.system(size: 11))
                    .foregroundColor(BrutalistColors.gray)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(BrutalistColors.yellow.opacity(0.3))
            .overlay(Rectangle().stroke(.black, lineWidth: 2))
            .padding(.horizontal, 16)
        }
    }

    /// 单条视频的「清晰度选择」行：横向滚动展示各清晰度按钮，点击打开视频详情页并预选该清晰度，
    /// 由用户在详情页手动「保存视频 / 转为实况图」，不再点按即静默保存到相册。
    private func qualityRow(video: ParsedVideo) -> some View {
        let qs = video.qualities.isEmpty
            ? [VideoQuality(label: "预览", url: video.previewURL, fileSize: nil)]
            : video.qualities
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(qs.enumerated()), id: \.element.id) { i, q in
                    Button {
                        previewVideo = VideoPreviewTarget(video: video, qualityIndex: i)
                    } label: {
                        VStack(spacing: 2) {
                            Text(q.label)
                                .font(.system(size: 11, weight: .black))
                            if let size = q.fileSize {
                                Text(size)
                                    .font(.system(size: 9, weight: .medium))
                                    .opacity(0.85)
                            }
                        }
                        .foregroundColor(.black)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(BrutalistColors.green)
                        .overlay(Rectangle().stroke(.black, lineWidth: 2))
                    }
                }
            }
            .padding(.horizontal, 2)
        }
    }

    private func videoThumb(url: String) -> some View {
        if platform == .bilibili, let cover = coverImages.first {
            return AnyView(
                ImageThumbnailView(url: cover, referer: refererFor(cover))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
            )
        }
        return AnyView(
            VideoThumbnailView(url: url, referer: refererFor(url))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
        )
    }

    // MARK: - 保存逻辑

    private func refererFor(_ urlString: String) -> String? {
        if let u = URL(string: urlString),
           let host = u.host?.lowercased(),
           host.contains("xhscdn") || host.contains("xiaohongshu") {
            return "https://www.xiaohongshu.com"
        }
        if let u = URL(string: urlString),
           let host = u.host?.lowercased(),
           host.contains("hdslb") || host.contains("bilibili") {
            return "https://www.bilibili.com"
        }
        return referer
    }

    /// 保存编辑后的本地图片文件（已裁剪/旋转）
    private func saveLocal(_ localURL: URL) async {
        guard !saving else { return }
        saving = true
        await MainActor.run { statusMessage = "正在保存图片…" }
        do {
            try await PhotoLibraryService.shared.saveImage(url: localURL)
            let thumb = ThumbnailStore.thumbnailURL(fromImageAt: localURL)
            await MainActor.run {
                appState.addHistory(HistoryItem(platform: .unknown, title: "图片", author: nil, coverURL: thumb))
                statusMessage = "已保存 1 张图片"
            }
            AnalyticsService.shared.track("save_image", payload: ["count": "1"])
        } catch {
            await MainActor.run { statusMessage = "保存失败：\(error.localizedDescription)" }
        }
        saving = false
    }

    private func saveAllImages() async {
        guard !saving, !coverImages.isEmpty else { return }
        saving = true
        var ok = 0
        var firstThumb: String?
        for (i, url) in coverImages.enumerated() {
            do {
                let local = try await VideoDownloadService.shared.download(
                    url, headers: refererHeaders(url), fileExtension: "jpg")
                try await PhotoLibraryService.shared.saveImage(url: local)
                if i == 0 { firstThumb = ThumbnailStore.thumbnailURL(fromImageAt: local) }
                try? FileManager.default.removeItem(at: local)
                ok += 1
                await MainActor.run { statusMessage = "已保存 \(ok)/\(coverImages.count) 张" }
            } catch {
                await MainActor.run { statusMessage = "第 \(ok+1) 张保存失败，已跳过" }
            }
        }
        await MainActor.run {
            appState.addHistory(HistoryItem(platform: .unknown, title: "图片 ×\(ok)", author: nil, coverURL: firstThumb))
            statusMessage = "共保存 \(ok) 张图片"
        }
        AnalyticsService.shared.track("save_image", payload: ["count": "\(ok)"])
        saving = false
    }

    private func refererHeaders(_ urlString: String) -> [String: String] {
        if let r = refererFor(urlString), !r.isEmpty {
            return ["Referer": r]
        }
        return [:]
    }
}

/// 视频详情页打开目标：携带可选的初始清晰度下标（结果页点某清晰度时预选）。
private struct VideoPreviewTarget: Identifiable {
    let video: ParsedVideo
    let qualityIndex: Int?
    var id: String { video.id.uuidString }
}

// MARK: - 图片预览（左右滑动分页 + 编辑：缩放/旋转/裁剪）

private struct ImagePreviewCarousel: View {
    let images: [String]
    var onSave: (URL) -> Void
    var onClose: () -> Void
    let referer: String?
    @State private var current: String
    @Environment(\.dismiss) private var dismiss

    init(images: [String], initial: String, referer: String?, onSave: @escaping (URL) -> Void, onClose: @escaping () -> Void) {
        self.images = images
        self.onSave = onSave
        self.onClose = onClose
        self.referer = referer
        _current = State(initialValue: initial)
    }

    var body: some View {
        ZStack {
            BrutalistColors.offWhite.ignoresSafeArea()
            VStack(spacing: 0) {
                HStack {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .black))
                            .foregroundColor(.black)
                            .frame(width: 34, height: 34)
                            .background(.white)
                            .overlay(Rectangle().stroke(.black, lineWidth: 2))
                    }
                    Spacer()
                    Text("图片预览")
                        .font(.system(size: 15, weight: .black))
                        .foregroundColor(.black)
                    Spacer()
                    Text("\(indexDisplay) / \(images.count)")
                        .font(.system(size: 12, weight: .black))
                        .foregroundColor(.black)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(BrutalistColors.yellow)
                Divider().background(Color.black)

                TabView(selection: $current) {
                    ForEach(images, id: \.self) { url in
                        ImageEditorView(
                            url: url,
                            referer: refererFor(url),
                            onSave: onSave,
                            onClose: onClose
                        )
                        .tag(url)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func refererFor(_ urlString: String) -> String? {
        if let u = URL(string: urlString),
           let host = u.host?.lowercased(),
           host.contains("xhscdn") || host.contains("xiaohongshu") {
            return "https://www.xiaohongshu.com"
        }
        if let u = URL(string: urlString),
           let host = u.host?.lowercased(),
           host.contains("hdslb") || host.contains("bilibili") {
            return "https://www.bilibili.com"
        }
        return referer
    }

    private var indexDisplay: Int {
        (images.firstIndex(of: current) ?? 0) + 1
    }
}

/// 单图编辑器：支持捏合/双击缩放、拖拽平移、旋转 90°、重置、按居中裁剪框裁剪并保存。
private struct ImageEditorView: View {
    let url: String
    let referer: String?
    var onSave: (URL) -> Void
    var onClose: () -> Void

    @State private var uiImage: UIImage?
    @State private var loading = true
    @State private var failed = false

    @State private var scale: CGFloat = 1
    @State private var lastScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastOffset: CGSize = .zero
    @State private var rotation: Double = 0   // 角度，90° 步进

    var body: some View {
        VStack(spacing: 0) {
            GeometryReader { geo in
                ZStack {
                    Color.clear

                    if let img = uiImage {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFit()
                            .scaleEffect(scale)
                            .rotationEffect(.degrees(rotation))
                            .offset(offset)
                            .frame(width: geo.size.width, height: geo.size.height)
                            .simultaneousGesture(magnificationGesture)
                            .overlay(panOverlay)
                            .onTapGesture(count: 2) { withAnimation { toggleZoom() } }
                    } else if loading {
                        ProgressView()
                    } else {
                        VStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 28))
                            Text("图片加载失败")
                                .font(.system(size: 12, weight: .bold))
                        }
                        .foregroundColor(.black)
                    }
                }
                .onAppear {
                    if uiImage == nil { loadImage() }
                }
            }

            bottomToolbar
        }
    }

    // MARK: - 手势

    /// 双指捏合缩放；使用 simultaneousGesture 避免拦截 TabView 的左右翻页。
    private var magnificationGesture: some Gesture {
        MagnificationGesture()
            .onChanged { v in
                let delta = v / lastScale
                lastScale = v
                scale = min(max(scale * delta, 1), 6)
            }
            .onEnded { _ in
                lastScale = 1
                if scale < 1.01 { withAnimation { scale = 1; offset = .zero; lastOffset = .zero } }
            }
    }

    /// 单指平移；仅在放大时启用，通过 panOverlay 的 allowsHitTesting 控制，
    /// 未放大时 overlay 不响应，滑动可正常交给 TabView 翻页。
    private var panGesture: some Gesture {
        DragGesture()
            .onChanged { v in
                guard scale > 1.01 else { return }
                offset = CGSize(width: lastOffset.width + v.translation.width,
                                height: lastOffset.height + v.translation.height)
            }
            .onEnded { _ in
                lastOffset = offset
            }
    }

    private var panOverlay: some View {
        Color.clear
            .contentShape(Rectangle())
            .allowsHitTesting(scale > 1.01)
            .simultaneousGesture(magnificationGesture)
            .simultaneousGesture(panGesture)
    }

    private func toggleZoom() {
        if scale > 1.01 {
            scale = 1; offset = .zero; lastOffset = .zero
        } else {
            scale = 2.5
        }
    }

    private func resetAll() {
        withAnimation {
            scale = 1
            offset = .zero
            lastOffset = .zero
            rotation = 0
        }
    }

    // MARK: - 底部工具栏

    private var bottomToolbar: some View {
        HStack(spacing: 12) {
            editorActionButton("旋转") { withAnimation { rotation = (rotation + 90).truncatingRemainder(dividingBy: 360) } }
            editorActionButton("重置") { resetAll() }
            Spacer()
            BrutalistButton(title: "保存到相册", backgroundColor: BrutalistColors.green) {
                saveEdited()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(BrutalistColors.yellow)
    }

    private func editorActionButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 12, weight: .black))
                .foregroundColor(.black)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(.white)
                .overlay(Rectangle().stroke(.black, lineWidth: 2))
        }
    }

    // MARK: - 加载 / 保存

    private func loadImage() {
        guard let u = URL(string: url) else { failed = true; loading = false; return }
        if u.isFileURL {
            if let img = UIImage(contentsOfFile: u.path) { uiImage = img }
            else { failed = true }
            loading = false
            return
        }
        var headers: [String: String] = [:]
        if let r = referer, !r.isEmpty { headers["Referer"] = r }
        Task {
            do {
                let local = try await VideoDownloadService.shared.download(url, headers: headers, fileExtension: "jpg")
                if let img = UIImage(contentsOfFile: local.path) {
                    await MainActor.run { uiImage = img }
                } else {
                    await MainActor.run { failed = true }
                }
                try? FileManager.default.removeItem(at: local)
            } catch {
                await MainActor.run { failed = true }
            }
            await MainActor.run { loading = false }
        }
    }

    private func saveEdited() {
        guard let img = uiImage else { return }
        // 保存整图；若用户旋转过，则按旋转朝向导出（缩放仅用于查看，不影响像素）
        let toSave: UIImage = (rotation != 0) ? rotateImage(img, by: rotation) : img
        guard let data = toSave.jpegData(compressionQuality: 0.9) else { return }
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("lg_img_\(UUID().uuidString).jpg")
        do {
            try data.write(to: tmp)
            onSave(tmp)
        } catch {
            // 写入失败静默忽略
        }
    }

    // MARK: - 旋转

    /// 绕中心旋转 UIImage（角度，支持任意值，用于 90° 步进导出朝向）。
    private func rotateImage(_ image: UIImage, by degrees: Double) -> UIImage {
        guard let cg = image.cgImage else { return image }
        let rad = degrees * .pi / 180
        let w = CGFloat(cg.width)
        let h = CGFloat(cg.height)
        let newW = abs(w * cos(rad)) + abs(h * sin(rad))
        let newH = abs(w * sin(rad)) + abs(h * cos(rad))
        UIGraphicsBeginImageContextWithOptions(CGSize(width: newW, height: newH), false, 1)
        if let ctx = UIGraphicsGetCurrentContext() {
            ctx.translateBy(x: newW / 2, y: newH / 2)
            ctx.rotate(by: rad)
            ctx.draw(cg, in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
        }
        let result = UIGraphicsGetImageFromCurrentImageContext() ?? image
        UIGraphicsEndImageContext()
        return result
    }
}

// MARK: - 视频封面缩略图

private struct VideoThumbnailView: View {
    let url: String
    let referer: String?
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let image = image {
                Image(uiImage: image).resizable().scaledToFill()
            } else if failed {
                MediaPlaceholder(isLoading: false)
            } else {
                MediaPlaceholder(isLoading: true)
            }

            if image != nil {
                Circle()
                    .fill(Color.black.opacity(0.45))
                    .frame(width: 32, height: 32)
                    .overlay(
                        Image(systemName: "play.fill")
                            .font(.system(size: 14, weight: .black))
                            .foregroundColor(.white)
                            .offset(x: 1)
                    )
            }
        }
        .clipped()
        .onAppear { generate() }
    }

    private func generate() {
        guard image == nil, let u = URL(string: url) else {
            failed = true
            return
        }
        var headers: [String: String] = ["User-Agent": VideoDownloadService.mobileUserAgent]
        if let r = referer, !r.isEmpty { headers["Referer"] = r }
        let options: [String: Any] = ["AVURLAssetHTTPHeaderFieldsKey": headers]
        let asset = AVURLAsset(url: u, options: options)
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 240, height: 240)
        gen.generateCGImagesAsynchronously(forTimes: [NSValue(time: CMTime(seconds: 0.1, preferredTimescale: 600))]) { _, cg, _, _, error in
            DispatchQueue.main.async {
                if let cg = cg {
                    image = UIImage(cgImage: cg)
                } else {
                    failed = true
                }
            }
        }
    }
}

// MARK: - 通用占位（加载中 / 加载失败）

private struct MediaPlaceholder: View {
    var isLoading: Bool

    var body: some View {
        ZStack {
            Color.gray.opacity(0.12)
            if isLoading {
                VStack(spacing: 6) {
                    ProgressView()
                        .progressViewStyle(CircularProgressViewStyle(tint: .black))
                        .scaleEffect(1.1)
                    Text("加载中")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.gray)
                }
            } else {
                VStack(spacing: 4) {
                    Image(systemName: "photo.fill")
                        .font(.system(size: 22, weight: .black))
                        .foregroundColor(.gray)
                    Text("加载失败")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(.gray)
                }
            }
        }
    }
}

// MARK: - 图片缩略图（带 Referer，含加载/失败占位）

private struct ImageThumbnailView: View {
    let url: String
    let referer: String?
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let image = image {
                Image(uiImage: image).resizable().scaledToFill()
            } else if failed {
                MediaPlaceholder(isLoading: false)
            } else {
                MediaPlaceholder(isLoading: true)
            }
        }
        .clipped()
        .onAppear { load() }
    }

    private func load() {
        guard image == nil else { return }
        guard let u = URL(string: url) else { failed = true; return }
        var headers: [String: String] = [:]
        if let r = referer, !r.isEmpty { headers["Referer"] = r }
        Task {
            do {
                let local = try await VideoDownloadService.shared.download(
                    url, headers: headers, fileExtension: "jpg")
                if let img = UIImage(contentsOfFile: local.path) {
                    await MainActor.run { image = img }
                } else {
                    await MainActor.run { failed = true }
                }
                try? FileManager.default.removeItem(at: local)
            } catch {
                await MainActor.run { failed = true }
            }
        }
    }
}

// MARK: - 视频编辑抽屉（截取片段 + 抽帧选封面）

struct VideoDrawerView: View {
    let video: ParsedVideo
    var onConvert: (URL, URL?) -> Void
    /// 编辑来源模板：本地导入时为 .local（无多清晰度），网页解析时为 .remote（带 referer）
    let baseSource: VideoEditSource
    @Environment(\.dismiss) private var dismiss
    @StateObject private var vm = VideoEditViewModel()
    @State private var exporting = false
    @State private var savingVideo = false
    @State private var saveVideoMsg: String?
    /// 用户选中的清晰度（默认最高 / 无水印）
    @State private var selectedIndex: Int = 0

    /// 实际可用的清晰度列表：解析站未给出多清晰度时，回退为单条「默认」变体
    private var effQualities: [VideoQuality] {
        if video.qualities.isEmpty {
            return [VideoQuality(label: "默认", url: video.previewURL, fileSize: nil)]
        }
        return video.qualities
    }

    /// 当前选中清晰度对应的编辑来源（用于下载/播放/转实况图）
    private var currentSource: VideoEditSource {
        let q = effQualities[selectedIndex]
        switch baseSource {
        case .local:
            return baseSource
        case .remote(_, let referer, _):
            return .remote(url: q.url, referer: referer, fileSize: q.fileSize)
        }
    }

    /// 网页解析路径：传入带多清晰度的 ParsedVideo
    /// - Parameter initialQualityIndex: 结果页点某清晰度时预选该下标；不传则用 preferredIndex（无水印优先→最高清）。
    init(video: ParsedVideo, initialQualityIndex: Int? = nil, onConvert: @escaping (URL, URL?) -> Void) {
        self.video = video
        self.onConvert = onConvert
        self.baseSource = .remote(url: video.preferredURL, referer: video.referer)
        let qs = video.qualities.isEmpty
            ? [VideoQuality(label: "默认", url: video.previewURL, fileSize: nil)]
            : video.qualities
        let idx = initialQualityIndex.map { min(max($0, 0), qs.count - 1) } ?? Self.preferredIndex(in: qs)
        _selectedIndex = State(initialValue: idx)
    }

    /// 本地/相册导入路径：无多清晰度，单条处理
    init(source: VideoEditSource, onConvert: @escaping (URL, URL?) -> Void) {
        self.onConvert = onConvert
        self.baseSource = source
        switch source {
        case .remote(let url, let referer, _):
            self.video = ParsedVideo(previewURL: url, qualities: [], referer: referer)
        case .local(let url):
            self.video = ParsedVideo(previewURL: url.absoluteString, qualities: [], referer: nil)
        }
        _selectedIndex = State(initialValue: 0)
    }

    /// 默认选中：优先「无水印」变体，其次清晰度最高（同档取最后一个）。
    private static func preferredIndex(in qs: [VideoQuality]) -> Int {
        if let i = qs.firstIndex(where: { $0.label.contains("无水印") }) { return i }
        var best = 0
        var bestRank = Int.min
        for (i, q) in qs.enumerated() {
            let r = qualityRank(q.label)
            if r > bestRank { bestRank = r; best = i }
        }
        return best
    }

    private static func qualityRank(_ label: String) -> Int {
        if label.contains("超高清") || label.contains("原画") || label.contains("蓝光") { return 4000 }
        let digits = label.components(separatedBy: CharacterSet(charactersIn: "0123456789").inverted).joined()
        if let n = Int(digits), label.contains("p") { return n }
        return 0
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: { dismiss() }) {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .black))
                        .foregroundColor(.black)
                        .frame(width: 34, height: 34)
                        .background(.white)
                        .overlay(Rectangle().stroke(.black, lineWidth: 2))
                }
                Spacer()
                Text("视频预览")
                    .font(.system(size: 15, weight: .black))
                    .foregroundColor(.black)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(BrutalistColors.yellow)
            Divider().background(Color.black)

            if vm.state == .loading {
                ProgressView()
                    .padding(40)
                Text("正在准备视频…")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.black)
                Spacer()
            } else if vm.state == .error {
                VStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 28))
                        .foregroundColor(BrutalistColors.red)
                    Text(vm.errorMessage)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(.black)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }
                .padding(.top, 40)
                Spacer()
            } else {
                if let player = vm.player {
                    VideoPlayer(player: player)
                        .onAppear { player.play() }
                        .frame(maxWidth: .infinity)
                        .aspectRatio(16 / 9, contentMode: .fit)
                        .background(Color.black)
                        .padding(12)
                } else {
                    // 封面占位 + 点击播放：长 / 大视频不自动加载，避免准备超时
                    Button {
                        vm.startPlayback()
                    } label: {
                        ZStack {
                            coverPlaceholder
                            Image(systemName: "play.circle.fill")
                                .font(.system(size: 54, weight: .black))
                                .foregroundColor(.white)
                                .shadow(radius: 4)
                        }
                        .frame(maxWidth: .infinity)
                        .aspectRatio(16 / 9, contentMode: .fit)
                        .background(Color.black)
                        .padding(12)
                    }
                }

                if vm.duration < 10 {
                    FrameStripView(frames: vm.frames)
                        .padding(.horizontal, 12)
                }

                // 清晰度选择：默认最高（无水印优先），用户可切换
                qualitySelector
                    .padding(.top, 12)

                Spacer()

                if let msg = saveVideoMsg {
                    Text(msg)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.bottom, 6)
                }

                if vm.isDownloading {
                    ProgressView(value: vm.downloadProgress)
                        .progressViewStyle(.linear)
                        .tint(BrutalistColors.green)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 6)
                }

                BrutalistButton(title: savingVideo ? "保存中…" : "保存视频", backgroundColor: BrutalistColors.green) {
                    Task { await saveVideo() }
                }
                .padding(.horizontal, 20)

                BrutalistButton(title: exporting ? "处理中…" : "转为实况图", backgroundColor: BrutalistColors.pink) {
                    Task { await confirm() }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
        }
        .task { await vm.load(source: currentSource) }
        .onChange(of: selectedIndex) { _ in
            Task { await vm.load(source: currentSource) }
        }
        .onDisappear {
            vm.player?.pause()
            vm.player = nil
        }
    }

    // MARK: - 封面占位

    @ViewBuilder
    private var coverPlaceholder: some View {
        if let cover = video.coverURL, !cover.isEmpty {
            RemoteImageView(url: cover, referer: video.referer)
        } else {
            VideoThumbnailView(url: video.preferredURL, referer: video.referer)
        }
    }

    // MARK: - 清晰度选择

    private var qualitySelector: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("选择清晰度")
                .font(.system(size: 12, weight: .black))
                .foregroundColor(.black)
                .padding(.horizontal, 12)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Array(effQualities.enumerated()), id: \.element.id) { i, q in
                        Button {
                            selectedIndex = i
                        } label: {
                            VStack(spacing: 2) {
                                Text(q.label)
                                    .font(.system(size: 12, weight: .black))
                                if let size = q.fileSize {
                                    Text(size)
                                        .font(.system(size: 9, weight: .medium))
                                        .opacity(0.85)
                                }
                            }
                            .foregroundColor(i == selectedIndex ? .white : .black)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(i == selectedIndex ? Color.black : Color.white)
                            .overlay(Rectangle().stroke(.black, lineWidth: 2))
                        }
                    }
                }
                .padding(.horizontal, 12)
            }
        }
    }

    private func confirm() async {
        exporting = true
        defer { exporting = false }
        guard let result = await vm.confirm() else { return }
        dismiss()
        onConvert(result.0, result.1)
    }

    private func saveVideo() async {
        guard !savingVideo else { return }
        savingVideo = true
        defer { savingVideo = false }
        do {
            let url = try await vm.downloadCurrent(currentSource)
            try await PhotoLibraryService.shared.saveVideo(url: url)
            await MainActor.run { saveVideoMsg = "已保存到相册" }
            AnalyticsService.shared.track("save_video")
        } catch {
            await MainActor.run { saveVideoMsg = "保存失败：\(error.localizedDescription)" }
        }
    }
}

/// 带移动端 UA + Referer 加载远程封面图（解析站封面常需 Referer，AsyncImage 无法附带会 403）
struct RemoteImageView: View {
    let url: String
    let referer: String?
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        Group {
            if let image = image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else if failed {
                Color.black
            } else {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: .white))
            }
        }
        .task { await load() }
    }

    private func load() async {
        guard let u = URL(string: url), image == nil else { return }
        var req = URLRequest(url: u)
        req.setValue(VideoDownloadService.mobileUserAgent, forHTTPHeaderField: "User-Agent")
        if let referer = referer, !referer.isEmpty {
            req.setValue(referer, forHTTPHeaderField: "Referer")
        }
        if let (data, _) = try? await URLSession.shared.data(for: req),
           let img = UIImage(data: data) {
            await MainActor.run { image = img }
        } else {
            await MainActor.run { failed = true }
        }
    }
}

extension String: Identifiable {
    public var id: String { self }
}
