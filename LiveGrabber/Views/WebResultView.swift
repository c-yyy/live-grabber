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
    @State private var saveImageProgress: Double = 0
    @State private var statusMessage: String?
    @State private var previewImage: String?
    @State private var previewVideo: ParsedVideo?
    /// 抖音等多清晰度：各清晰度下载进度（qualityId=url → 0...1）。用字典支持多个清晰度并行下载。
    @State private var qualityProgress: [String: Double] = [:]
    /// 各清晰度结果提示（qualityId=url → 文案）
    @State private var qualityMsg: [String: String] = [:]
    /// 体积兜底阈值（MB）：超过则不展示「转实况图」。主判定按清晰度（>1080p 不转），此为体积兜底。
    private let livePhotoMaxMB: Double = 100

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
                isSavingImage: $saving,
                onSave: { localURL in
                    Task { await saveLocal(localURL) }
                    previewImage = nil
                },
                onClose: { previewImage = nil }
            )
        }
        .sheet(item: $previewVideo) { video in
            VideoDrawerView(
                source: .remote(url: video.selectedURL,
                                referer: video.referer ?? refererFor(video.selectedURL),
                                qualities: video.qualities),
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
            // 来源平台标签（小红书/抖音/B站等）
            if platform != .unknown {
                HStack(spacing: 4) {
                    Image(systemName: platform.glyph)
                        .font(.system(size: 10, weight: .black))
                    Text(platform.shortName)
                        .font(.system(size: 11, weight: .black))
                }
                .foregroundColor(.black)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(platform.color)
                .overlay(Rectangle().stroke(.black, lineWidth: 2))
                .padding(.leading, 8)
            }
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

                if saving && saveImageProgress > 0 {
                    ProgressView(value: saveImageProgress)
                        .progressViewStyle(LinearProgressViewStyle(tint: .black))
                        .padding(.horizontal, 16)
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

            VStack(spacing: 10) {
                ForEach(Array(videos.enumerated()), id: \.element.id) { idx, video in
                    if platform == .douyin {
                        douyinVideoCard(video, idx: idx)
                    } else {
                        videoDrawerRow(video, idx: idx)
                    }
                }
            }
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

    /// 小红书/B站等单视频：封面缩略图 + 抽屉预览（保留原自动播放预览逻辑）
    private func videoDrawerRow(_ video: ParsedVideo, idx: Int) -> some View {
        HStack(spacing: 12) {
            videoThumb(url: video.selectedURL)
                .frame(width: 84, height: 84)
                .clipped()
                .overlay(Rectangle().stroke(.black, lineWidth: 2))
                .contentShape(Rectangle())
                .onTapGesture { previewVideo = video }

            VStack(alignment: .leading, spacing: 6) {
                Text("视频 \(idx + 1)")
                    .font(.system(size: 13, weight: .black))
                    .foregroundColor(.black)
                Text("点击封面可预览播放")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(.gray)
                Button {
                    previewVideo = video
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
        .padding(10)
        .background(.white)
        .overlay(Rectangle().stroke(.black, lineWidth: 2))
    }

    /// 抖音等多清晰度视频：封面 + 各清晰度列表。
    /// 不自动播放、不预下载视频——只有用户点「保存」或「实况图」时才下载对应直链。
    private func douyinVideoCard(_ video: ParsedVideo, idx: Int) -> some View {
        let items: [VideoQuality] = video.qualities.isEmpty
            ? [VideoQuality(label: "视频", size: nil, url: video.previewURL, referer: video.referer)]
            : video.qualities
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                // 封面缩略图：尺寸/描边与图片列表一致，scaledToFit 保持原比例完整展示（不裁剪）；
                // 点击抽屉弹出播放（默认第一个清晰度）
                if let cover = coverImages.first {
                    VideoCoverThumb(url: cover, referer: refererFor(cover))
                        .overlay(Rectangle().stroke(.black, lineWidth: 2))
                        .overlay(playBadge)
                        .contentShape(Rectangle())
                        .onTapGesture { previewVideo = video }
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("视频 \(idx + 1) · \(items.count) 种清晰度")
                        .font(.system(size: 13, weight: .black))
                        .foregroundColor(.black)
                    Text("点击封面播放预览")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundColor(.gray)
                }
                Spacer(minLength: 0)
            }

            ForEach(items) { q in
                qualityRow(q)
            }
        }
        .padding(10)
        .background(BrutalistColors.offWhite)
        .overlay(Rectangle().stroke(.black, lineWidth: 2))
    }

    /// 封面中央的播放角标（提示可点击播放）
    private var playBadge: some View {
        Circle()
            .fill(Color.black.opacity(0.45))
            .frame(width: 32, height: 32)
            .overlay(
                Image(systemName: "play.fill")
                    .font(.system(size: 13, weight: .black))
                    .foregroundColor(.white)
                    .offset(x: 1)
            )
    }

    /// 单个清晰度行：保存 / 转实况图（过大则不显示转实况图并给提示）；下载中显示绿色进度条+百分比；可并行
    private func qualityRow(_ q: VideoQuality) -> some View {
        let progress = qualityProgress[q.id]
        let tooBig = shouldHideConvert(q)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text((q.label.isEmpty ? "清晰度" : q.label) + (q.size.map { " · \($0)" } ?? ""))
                    .font(.system(size: 13, weight: .black))
                    .foregroundColor(.black)
                Spacer()
                if let p = progress {
                    ProgressView(value: p)
                        .progressViewStyle(LinearProgressViewStyle(tint: BrutalistColors.green))
                        .frame(width: 70)
                    Text("\(Int(p * 100))%")
                        .font(.system(size: 11, weight: .black))
                        .foregroundColor(BrutalistColors.green)
                        .frame(width: 38, alignment: .trailing)
                } else {
                    Button { Task { await saveQuality(q) } } label: {
                        Text("保存")
                            .font(.system(size: 12, weight: .black))
                            .foregroundColor(.black)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(BrutalistColors.green)
                            .overlay(Rectangle().stroke(.black, lineWidth: 2))
                    }
                    if !tooBig {
                        Button { Task { await convertQuality(q) } } label: {
                            Text("实况图")
                                .font(.system(size: 12, weight: .black))
                                .foregroundColor(.black)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(BrutalistColors.pink)
                                .overlay(Rectangle().stroke(.black, lineWidth: 2))
                        }
                    }
                }
            }
            if let msg = qualityMsg[q.id] {
                Text(msg)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.black)
            }
            if tooBig {
                Text("该清晰度超过 1080p 或体积过大，不建议转实况图：实况图只保留约 3–5 秒画面，画质到 1080p 已足够，更高清晰度/更大体积下载慢、转换不划算。")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundColor(BrutalistColors.gray)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(10)
        .background(.white)
        .overlay(Rectangle().stroke(.black, lineWidth: 2))
    }

    /// 是否不建议转实况图：清晰度超过 1080p（超高清/原画/4K/2K 等），或体积超过兜底阈值。
    /// 依据：实况图仅保留约 3–5 秒画面，画质到 1080p 已足够，更高清晰度/更大体积都不划算。
    private func shouldHideConvert(_ q: VideoQuality) -> Bool {
        if isAbove1080p(q.label) { return true }
        if let size = q.size {
            let num = size.replacingOccurrences(of: "MB", with: "").trimmingCharacters(in: .whitespaces)
            if let mb = Double(num), mb > livePhotoMaxMB { return true }
        }
        return false
    }

    /// 清晰度是否超过 1080p（超高清/原画/蓝光/4K/2K，或数字 >1080p）
    private func isAbove1080p(_ label: String) -> Bool {
        let l = label.lowercased()
        if l.contains("超高清") || l.contains("原画") || l.contains("蓝光")
            || l.contains("4k") || l.contains("2k") { return true }
        if let pRange = l.range(of: "p") {
            let digits = l[..<pRange.lowerBound].filter { $0.isNumber }
            if let n = Int(digits), n > 1080 { return true }
        }
        return false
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
        if let u = URL(string: urlString),
           let host = u.host?.lowercased(),
           host.contains("365yg") || host.contains("douyinvod") || host.contains("bytecdn")
            || host.contains("byteicdn") || host.contains("aweme") || host.contains("muscdn")
            || host.contains("ixigua") || host.contains("douyin") || host.contains("douyinpic") {
            return "https://www.douyin.com"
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
        } catch {
            await MainActor.run { statusMessage = "保存失败：\(error.localizedDescription)" }
        }
        saving = false
    }

    private func saveAllImages() async {
        guard !saving, !coverImages.isEmpty else { return }
        saving = true
        saveImageProgress = 0
        let total = Double(coverImages.count)
        var ok = 0
        var firstThumb: String?
        for (i, url) in coverImages.enumerated() {
            do {
                let local = try await VideoDownloadService.shared.download(
                    url, headers: refererHeaders(url), fileExtension: "jpg"
                ) { fraction in
                    Task { @MainActor in
                        saveImageProgress = min(1.0, (Double(i) + fraction) / total)
                    }
                }
                try await PhotoLibraryService.shared.saveImage(url: local)
                if i == 0 { firstThumb = ThumbnailStore.thumbnailURL(fromImageAt: local) }
                try? FileManager.default.removeItem(at: local)
                ok += 1
                saveImageProgress = min(1.0, Double(ok) / total)
                await MainActor.run { statusMessage = "已保存 \(ok)/\(coverImages.count) 张" }
            } catch {
                await MainActor.run { statusMessage = "第 \(ok+1) 张保存失败，已跳过" }
            }
        }
        saveImageProgress = 1
        await MainActor.run {
            appState.addHistory(HistoryItem(platform: .unknown, title: "图片 ×\(ok)", author: nil, coverURL: firstThumb))
            statusMessage = "共保存 \(ok) 张图片"
        }
        saving = false
    }

    private func refererHeaders(_ urlString: String) -> [String: String] {
        if let r = refererFor(urlString), !r.isEmpty {
            return ["Referer": r]
        }
        return [:]
    }

    // MARK: - 抖音清晰度：按需下载（保存 / 转实况图）

    private func qualityHeaders(_ q: VideoQuality) -> [String: String] {
        let r = q.referer ?? refererFor(q.url)
        if let r = r, !r.isEmpty { return ["Referer": r] }
        return [:]
    }

    /// 保存某一清晰度：此时才下载对应直链 → 存相册。只挡「该清晰度重复下载」，不挡其他清晰度 → 支持并行。
    @MainActor
    private func saveQuality(_ q: VideoQuality) async {
        guard qualityProgress[q.id] == nil else { return }
        qualityProgress[q.id] = 0
        qualityMsg[q.id] = nil
        defer { qualityProgress.removeValue(forKey: q.id) }
        do {
            let local = try await VideoDownloadService.shared.download(q.url, headers: qualityHeaders(q)) { p in
                Task { @MainActor in qualityProgress[q.id] = p }
            }
            try await PhotoLibraryService.shared.saveVideo(url: local)
            try? FileManager.default.removeItem(at: local)
            qualityMsg[q.id] = "已保存 \(q.label.isEmpty ? "视频" : q.label) 到相册"
        } catch {
            qualityMsg[q.id] = "保存失败：\(error.localizedDescription)"
        }
    }

    /// 转实况图：此时才下载对应直链 + 封面 → 交给转换流程。同样支持与其他清晰度并行。
    @MainActor
    private func convertQuality(_ q: VideoQuality) async {
        guard qualityProgress[q.id] == nil else { return }
        qualityProgress[q.id] = 0
        qualityMsg[q.id] = nil
        defer { qualityProgress.removeValue(forKey: q.id) }
        do {
            let local = try await VideoDownloadService.shared.download(q.url, headers: qualityHeaders(q)) { p in
                Task { @MainActor in qualityProgress[q.id] = p }
            }
            // 顺手下载封面作为 Live Photo 静帧（可选，失败不阻塞）
            var coverLocal: URL? = nil
            if let cover = coverImages.first {
                coverLocal = try? await VideoDownloadService.shared.download(cover, headers: refererHeaders(cover), fileExtension: "jpg")
            }
            onConvert(local, coverLocal)
        } catch {
            qualityMsg[q.id] = "下载失败：\(error.localizedDescription)"
        }
    }
}

// MARK: - 图片预览（左右滑动分页 + 编辑：缩放/旋转/裁剪）

private struct ImagePreviewCarousel: View {
    let images: [String]
    var onSave: (URL) -> Void
    var onClose: () -> Void
    let referer: String?
    var isSavingImage: Binding<Bool>
    @State private var current: String
    @Environment(\.dismiss) private var dismiss

    init(images: [String], initial: String, referer: String?, isSavingImage: Binding<Bool>, onSave: @escaping (URL) -> Void, onClose: @escaping () -> Void) {
        self.images = images
        self.onSave = onSave
        self.onClose = onClose
        self.referer = referer
        self.isSavingImage = isSavingImage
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
                    Text("\(indexDisplay) / \(images.count)")
                        .font(.system(size: 12, weight: .black))
                        .foregroundColor(.black)
                }
                .padding(.horizontal, 14)
                .padding(.top, 10)

                TabView(selection: $current) {
                    ForEach(images, id: \.self) { url in
                        ImageEditorView(
                            url: url,
                            referer: refererFor(url),
                            isSavingImage: isSavingImage,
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
        if let u = URL(string: urlString),
           let host = u.host?.lowercased(),
           host.contains("365yg") || host.contains("douyinvod") || host.contains("bytecdn")
            || host.contains("byteicdn") || host.contains("aweme") || host.contains("muscdn")
            || host.contains("ixigua") || host.contains("douyin") || host.contains("douyinpic") {
            return "https://www.douyin.com"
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
    var isSavingImage: Binding<Bool>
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
            BrutalistButton(
                title: "保存到相册",
                backgroundColor: BrutalistColors.green,
                isEnabled: !isSavingImage.wrappedValue,
                isLoading: isSavingImage.wrappedValue
            ) {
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
        var headers: [String: String] = [:]
        if let r = referer, !r.isEmpty { headers["Referer"] = r }
        let options = headers.isEmpty ? nil : ["AVURLAssetHTTPHeaderFieldsKey": headers]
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

// MARK: - 视频封面缩略图（与图片列表同款尺寸，scaledToFit 保持原比例完整展示）

/// 抖音视频封面：固定为图片列表同款尺寸（110x150），内部 scaledToFit 完整展示原比例（不裁剪），
/// 比例不一致的空白处用浅灰填充。点击由外层加了播放角标 + 跳转播放抽屉。
private struct VideoCoverThumb: View {
    let url: String
    let referer: String?
    @State private var image: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            Color.gray.opacity(0.12)
            if let img = image {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFit()
            } else if failed {
                MediaPlaceholder(isLoading: false)
            } else {
                MediaPlaceholder(isLoading: true)
            }
        }
        .frame(width: 110, height: 150)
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
    let source: VideoEditSource
    var onConvert: (URL, URL?) -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var vm = VideoEditViewModel()
    @State private var exporting = false
    @State private var savingVideo = false
    @State private var saveVideoProgress: Double = 0
    @State private var saveVideoMsg: String?
    /// 当前选中的清晰度；nil 时默认用第一档
    @State private var selectedQuality: VideoQuality?

    /// 多清晰度列表（仅远程多清晰度平台非空）
    private var qualities: [VideoQuality] {
        if case .remote(_, _, let q) = source { return q }
        return []
    }
    private var refererValue: String? {
        if case .remote(_, let r, _) = source { return r }
        return nil
    }
    private var currentQuality: VideoQuality? { selectedQuality ?? qualities.first }
    /// 当前应加载/下载的直链：选中清晰度优先，否则远程默认地址
    private var effectiveURL: String? {
        if let q = currentQuality { return q.url }
        if case .remote(let u, _, _) = source { return u }
        return nil
    }
    private var effectiveReferer: String? { currentQuality?.referer ?? refererValue }

    private func loadCurrent() async {
        switch source {
        case .remote:
            guard let u = effectiveURL else { return }
            await vm.load(source: .remote(url: u, referer: effectiveReferer, qualities: qualities))
        case .local(let l):
            await vm.load(source: .local(l))
        }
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
                Text("视频编辑")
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
                }

                if vm.duration < 10 {
                    FrameStripView(frames: vm.frames)
                        .padding(.horizontal, 12)
                }

                // 多清晰度选择（抖音等）：切换即重载对应直链
                if qualities.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(qualities) { q in
                                Button {
                                    selectedQuality = q
                                } label: {
                                    Text((q.label.isEmpty ? "清晰度" : q.label) + (q.size.map { " \($0)" } ?? ""))
                                        .font(.system(size: 12, weight: .black))
                                        .foregroundColor(.black)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(currentQuality?.id == q.id ? BrutalistColors.green : .white)
                                        .overlay(Rectangle().stroke(.black, lineWidth: 2))
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                    }
                    .padding(.bottom, 6)
                }

                Spacer()

                if let msg = saveVideoMsg {
                    Text(msg)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.bottom, 6)
                }

                BrutalistButton(
                    title: saveVideoTitle,
                    backgroundColor: BrutalistColors.green,
                    isEnabled: !savingVideo,
                    isLoading: savingVideo
                ) {
                    Task { await saveVideo() }
                }
                .padding(.horizontal, 20)

                if savingVideo && saveVideoProgress > 0 {
                    ProgressView(value: saveVideoProgress)
                        .progressViewStyle(.linear)
                        .tint(BrutalistColors.green)
                        .padding(.horizontal, 24)
                        .padding(.bottom, 4)
                }

                BrutalistButton(
                    title: exporting ? "处理中…" : "转为实况图",
                    backgroundColor: BrutalistColors.pink,
                    isEnabled: !exporting,
                    isLoading: exporting
                ) {
                    Task { await confirm() }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
        }
        .task { await loadCurrent() }
        .onChange(of: selectedQuality) { _ in
            Task { await loadCurrent() }
        }
        .onDisappear {
            vm.player?.pause()
            vm.player = nil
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
        saveVideoProgress = 0
        defer { savingVideo = false }
        do {
            let url: URL
            switch source {
            case .remote:
                guard let remote = effectiveURL, !remote.isEmpty else {
                    throw NSError(domain: "VideoDrawer", code: -1, userInfo: [NSLocalizedDescriptionKey: "无效的视频地址"])
                }
                var headers: [String: String] = [:]
                if let referer = effectiveReferer, !referer.isEmpty { headers["Referer"] = referer }
                url = try await VideoDownloadService.shared.download(remote, headers: headers) { p in
                    Task { @MainActor in saveVideoProgress = p }
                }
            case .local(let local):
                url = local
            }
            await MainActor.run { saveVideoProgress = 1 }
            try await PhotoLibraryService.shared.saveVideo(url: url)
            await MainActor.run { saveVideoMsg = "已保存到相册" }
        } catch {
            await MainActor.run { saveVideoMsg = "保存失败：\(error.localizedDescription)" }
        }
    }

    private var saveVideoTitle: String {
        if savingVideo {
            return saveVideoProgress > 0 ? "保存中 \(Int(saveVideoProgress * 100))%" : "保存中…"
        }
        return "保存视频"
    }
}

extension String: Identifiable {
    public var id: String { self }
}
