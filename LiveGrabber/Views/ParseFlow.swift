import SwiftUI

// MARK: - 视频清晰度变体

/// 单个视频清晰度变体：解析站常提供多个清晰度供下载（如 540p / 720p / 1080p / 超高清）。
struct VideoQuality: Identifiable, Equatable {
    let id = UUID()
    let label: String      // 清晰度标签：540p / 720p / 1080p / 超高清 / 无水印 / 默认
    let url: String        // 该清晰度直链
    let fileSize: String?  // 体积提示，如 "30.5MB"
}

/// 一条解析出的视频：预览/封面直链 + 多个清晰度下载变体 + 页面 referer + 封面图。
/// 封面取自解析站 <video poster> 或封面直链，用于结果页/详情页封面占位，避免大视频抽帧等待。
struct ParsedVideo: Identifiable {
    let id = UUID()
    let previewURL: String
    let qualities: [VideoQuality]
    let referer: String?
    /// 视频封面图：解析站 <video poster> 或封面直链，用于封面占位（小图加载快，避免大视频抽首帧超时）
    let coverURL: String?

    init(previewURL: String, qualities: [VideoQuality], referer: String? = nil, coverURL: String? = nil) {
        self.previewURL = previewURL
        self.qualities = qualities
        self.referer = referer
        self.coverURL = coverURL
    }

    /// 转实况图 / 默认保存时优先使用的直链：
    /// 优先「无水印」变体（解析站明确标注的去水印链接），其次清晰度最高，最后回退预览直链。
    var preferredURL: String {
        if let wm = qualities.first(where: { $0.label.contains("无水印") }) {
            return wm.url
        }
        let best = qualities.max { qualityRank($0.label) < qualityRank($1.label) }
        return best?.url ?? previewURL
    }

    private func qualityRank(_ label: String) -> Int {
        if label.contains("超高清") || label.contains("原画") || label.contains("蓝光") { return 4000 }
        let digits = label.components(separatedBy: CharacterSet(charactersIn: "0123456789").inverted).joined()
        if let n = Int(digits), label.contains("p") { return n }
        return 0
    }
}

/// 解析到的媒体结果（图片直链 + 视频直链 + 页面 referer + 平台）。
/// 用 `Identifiable` 包装，直接作为状态机数据，随展示一起提交，杜绝数据/展示标志异步同设导致的空值。
struct MediaResult: Identifiable {
    let id = UUID()
    let images: [String]
    let videos: [ParsedVideo]
    let referer: String?
    let platform: Platform
}

/// 解析流程状态机：加载中 / 出结果 / 失败。
/// 集中管理解析状态，便于后台超时回调能读到「最新」的媒体结果（而非闭包捕获的过期值）。
final class ParseFlowViewModel: ObservableObject {
    enum Phase: Equatable { case loading, result, error }

    @Published var phase: Phase = .loading
    @Published var mediaResult: MediaResult?
    /// 每次（重新）尝试解析的标识；改变它会重建后台隐藏 WebView，强制重新加载 + 重新填入链接
    @Published var attemptId = UUID()

    /// 视频转实况图 / 导入本地视频的目标
    @Published var selectedVideoURL: String?
    @Published var selectedVideoReferer: String?
    @Published var importedLocalURL: URL?
    @Published var coverImageURL: URL?
    @Published var showProcess = false
    /// 本地/远程视频编辑器的呈现状态
    @Published var showEditor = false
    @Published var editorSource: VideoEditSource?
    /// 小红书经自建后端解析出的结果，交给 ProcessView 走 v1.0 转换流程（后端 xhs.py 带 cookie，可正常解析）
    var xhsResult: ParseResult?
    /// 标记当前 ProcessView 由小红书后端流程拉起，关闭时直接退出整个解析流程（回到首页）
    var isXhsProcess = false

    /// 解析超时时长（秒）：超过仍未抓到资源则视为失败，提示重试
    let timeout: TimeInterval = 30

    /// 启动超时计时：到点且仍未出结果时切到失败页
    func startTimeout() {
        let id = attemptId
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in
            guard let self = self else { return }
            if self.attemptId == id, self.mediaResult == nil, self.phase == .loading {
                self.phase = .error
            }
        }
    }

    /// 重试：清空结果、重置状态、重建 WebView 重新解析
    func retry() {
        mediaResult = nil
        xhsResult = nil
        isXhsProcess = false
        phase = .loading
        attemptId = UUID()
        // 超时计时改由 WebParseFlow 的 .task 按平台分支启动（小红书走后端，不需要 WebView 超时）
    }
}

/// 全屏「网页解析」流程（后台隐藏 WebView 版）。
/// 用户点击「解析」后直接进入**等待页**；后台透明运行的 WebView 加载 dy.kukutool.com、
/// 自动填入链接并触发解析、扫描结果页 DOM；解析到媒体后**直接展示原生结果页**；
/// 超时 / 失败则提示重试。视频 → Live Photo 核心能力完整保留，导入本地视频仍可兜底。
struct WebParseFlow: View {
    @Environment(\.dismiss) private var dismissFlow
    @EnvironmentObject var appState: AppState
    var prefillLink: String? = nil

    @StateObject private var flow = ParseFlowViewModel()

    /// 媒体去重签名，避免连续多条相同回传重复切换页面
    @State private var lastMediaSig: String?

    /// 根据入口链接识别平台（如 bilibili），用于结果页做平台相关展示
    private var detectedPlatform: Platform {
        guard let link = prefillLink, !link.isEmpty else { return .unknown }
        return URLMatcher.detectPlatform(link)
    }

    /// 是否小红书链接：小红书需 cookie，内嵌 dy.kukutool.com 无 cookie 会被拒，
    /// 故改走自建后端（v1.0 方案）。
    private var isXiaohongshu: Bool {
        detectedPlatform == .xiaohongshu
    }

    /// 小红书经自建后端解析（v1.0 方案）：后端 /api/parse（xhs.py 带 cookie）可正常解析小红书，
    /// 拿到 ParseResult 后交给 ProcessView 走「下载 → 转 Live Photo → 保存」流程（实况图配对 + 带 Referer 下载）。
    private func parseXiaohongshuViaBackend() async {
        guard let link = prefillLink, !link.isEmpty else { return }
        do {
            let result = try await LinkParserService.shared.parse(
                link: link,
                domesticBaseURL: appState.domesticBackendURL,
                overseasBaseURL: appState.overseasBackendURL
            )
            flow.xhsResult = result
            flow.isXhsProcess = true
            flow.showProcess = true
        } catch {
            flow.phase = .error
        }
    }

    @State private var showImportSheet = false
    @State private var showPhotoPicker = false
    @State private var showFilePicker = false

    var body: some View {
        ZStack {
            if isXiaohongshu {
                // 小红书走自建后端解析（v1.0 方案）：内嵌 dy.kukutool.com 无 cookie 会被小红书拒绝，
                // 故不加载该网页，直接调后端 /api/parse（xhs.py 带 cookie 可正常解析）。
                Color.clear
            } else {
            // 后台隐藏 WebView：仍在视图层级内（保证正常加载与执行 JS），仅透明不展示给用户
            ParseWebView(
                initialURL: URL(string: "https://dy.kukutool.com/")!,
                prefillLink: prefillLink,
                onMediaParsed: { images, videos, referer in
                    // 质量门控：已有含视频的有效结果时，忽略「视频消失」的降级回传。
                    // 后台 WebView 偶发跨域跳转 / 页面重载会导致 DOM 变空白（仅一张占位图、无视频），
                    // 这种回传不应覆盖用户已看到的真实结果页。
                    if let existing = flow.mediaResult, existing.videos.count > 0, videos.count == 0 {
                        return
                    }
                    let sig = images.joined(separator: "|") + "##" + videos.map(\.previewURL).joined(separator: "|")
                    guard sig != lastMediaSig else { return }
                    lastMediaSig = sig
                    flow.mediaResult = MediaResult(images: images, videos: videos, referer: referer, platform: detectedPlatform)
                    flow.phase = .result
                },
                onImport: { showImportSheet = true },
                onClose: { dismissFlow() },
                hidden: true
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(0)
            .allowsHitTesting(false)
            .id(flow.attemptId)
            }

            // 前台 UI：随解析状态切换
            switch flow.phase {
            case .loading:
                loadingView
            case .result:
                if let r = flow.mediaResult {
                    WebResultView(
                        images: r.images,
                        videos: r.videos,
                        referer: r.referer,
                        platform: r.platform,
                        onConvert: { localURL, coverURL in
                            flow.importedLocalURL = localURL
                            flow.coverImageURL = coverURL
                            flow.showProcess = true
                        },
                        onBack: { dismissFlow() }
                    )
                    .environmentObject(appState)
                    .transition(.opacity)
                }
            case .error:
                errorView
            }
        }
        .animation(.easeInOut, value: flow.phase)
        .task(id: flow.attemptId) {
            // attemptId 变化（含首次与重试）会自动取消旧任务并重启
            if isXiaohongshu {
                await parseXiaohongshuViaBackend()
            } else {
                flow.startTimeout()
            }
        }
        .confirmationDialog("导入视频", isPresented: $showImportSheet) {
            Button("从相册导入") { showPhotoPicker = true }
            Button("从文件导入") { showFilePicker = true }
            Button("取消", role: .cancel) {}
        }
        .fullScreenCover(isPresented: $flow.showProcess, onDismiss: {
            // 小红书后端流程拉起的 ProcessView 关闭后，直接退出整个解析流程回到首页
            if flow.isXhsProcess {
                flow.isXhsProcess = false
                flow.xhsResult = nil
                dismissFlow()
            }
        }) {
            if let xhs = flow.xhsResult {
                // 小红书：直接注入后端解析结果，走 v1.0 转换流程（实况图配对 / 带 Referer 下载）
                ProcessView(link: nil, localVideoURL: nil, parsedResult: xhs)
                    .environmentObject(appState)
            } else if let remote = flow.selectedVideoURL {
                ProcessView(
                    link: nil,
                    localVideoURL: nil,
                    remoteVideoURL: remote,
                    remoteReferer: flow.selectedVideoReferer,
                    coverImageURL: flow.coverImageURL
                )
                .environmentObject(appState)
            } else if let local = flow.importedLocalURL {
                ProcessView(link: nil, localVideoURL: local, coverImageURL: flow.coverImageURL)
                    .environmentObject(appState)
            }
        }
        .fullScreenCover(isPresented: $flow.showEditor) {
            if let src = flow.editorSource {
                VideoDrawerView(source: src) { localURL, coverURL in
                    flow.importedLocalURL = localURL
                    flow.coverImageURL = coverURL
                    flow.showEditor = false
                    flow.showProcess = true
                }
                .environmentObject(appState)
            }
        }
        .sheet(isPresented: $showPhotoPicker) {
            UIImageVideoPicker(
                onPicked: { url in
                    flow.editorSource = .local(url)
                    flow.selectedVideoURL = nil
                    flow.importedLocalURL = nil
                    showPhotoPicker = false
                    flow.showEditor = true
                },
                onCancel: { showPhotoPicker = false }
            )
        }
        .sheet(isPresented: $showFilePicker) {
            FileVideoPicker(
                onPicked: { url in
                    flow.editorSource = .local(url)
                    flow.selectedVideoURL = nil
                    flow.importedLocalURL = nil
                    showFilePicker = false
                    flow.showEditor = true
                },
                onCancel: { showFilePicker = false }
            )
        }
    }

    // MARK: - 加载页（等待解析）

    private var loadingView: some View {
        ZStack {
            BrutalistColors.blue.ignoresSafeArea()
            VStack(spacing: 22) {
                ProgressView()
                    .progressViewStyle(CircularProgressViewStyle(tint: .black))
                    .scaleEffect(1.8)
                Text("正在解析链接")
                    .font(.system(size: 18, weight: .black))
                    .foregroundColor(.black)
                Text("请稍候，解析完成后将自动展示结果")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.black)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
                Button(action: { dismissFlow() }) {
                    Text("取消")
                        .font(.system(size: 13, weight: .black))
                        .foregroundColor(.black)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 8)
                        .background(.white)
                        .overlay(Rectangle().stroke(.black, lineWidth: 2))
                }
                .padding(.top, 8)
            }
        }
    }

    // MARK: - 失败页（提示重试 / 兜底导入）

    private var errorView: some View {
        ZStack {
            BrutalistColors.offWhite.ignoresSafeArea()
            VStack(spacing: 22) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 44, weight: .black))
                    .foregroundColor(BrutalistColors.red)
                Text("解析失败")
                    .font(.system(size: 20, weight: .black))
                    .foregroundColor(.black)
                Text("未能获取到可保存的图片或视频，请检查链接后重试，或导入本地已保存的视频。")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.black)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 40)
                VStack(spacing: 12) {
                    BrutalistButton(title: "重试", backgroundColor: BrutalistColors.green) {
                        flow.retry()
                    }
                    BrutalistButton(title: "导入本地视频", backgroundColor: .white) {
                        showImportSheet = true
                    }
                    BrutalistButton(title: "返回", backgroundColor: .white) {
                        dismissFlow()
                    }
                }
                .frame(maxWidth: 240)
            }
        }
    }
}
