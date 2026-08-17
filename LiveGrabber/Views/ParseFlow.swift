import SwiftUI

/// 单个清晰度的视频直链（抖音等多清晰度平台）。
struct VideoQuality: Identifiable, Hashable {
    /// 用 url 作为稳定 id：增量回传重建对象时 id 不变，避免列表/进度状态闪烁
    var id: String { url }
    /// 清晰度标签，如 "540p" / "720p" / "1080p" / "超高清"；未知时为空串
    let label: String
    /// 文件大小，如 "30.5MB"；未知时为 nil
    let size: String?
    let url: String
    let referer: String?
}

/// 解析到的视频：默认/预览直链 + 可选的多清晰度列表。
/// 非多清晰度平台（小红书/B站等）qualities 为空，仅用 previewURL。
struct ParsedVideo: Identifiable, Hashable {
    /// 用 previewURL 作为稳定 id
    var id: String { previewURL }
    let previewURL: String
    let qualities: [VideoQuality]
    let referer: String?
    /// 优先用第一个清晰度直链，否则回退预览直链
    var selectedURL: String { qualities.first?.url ?? previewURL }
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
        phase = .loading
        attemptId = UUID()
        startTimeout()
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
    /// 已写入历史的解析轮次（避免同一轮多次回传重复记历史）
    @State private var historyLoggedAttempt: UUID?

    /// 根据入口链接识别平台（如 bilibili），用于结果页做平台相关展示
    private var detectedPlatform: Platform {
        guard let link = prefillLink, !link.isEmpty else { return .unknown }
        return URLMatcher.detectPlatform(link)
    }

    @State private var showImportSheet = false
    @State private var showPhotoPicker = false
    @State private var showFilePicker = false

    var body: some View {
        ZStack {
            // 后台隐藏 WebView：仍在视图层级内（保证正常加载与执行 JS），仅透明不展示给用户
            ParseWebView(
                initialURL: URL(string: "https://dy.kukutool.com/")!,
                prefillLink: prefillLink,
                onMediaParsed: { images, videos, referer in
                    // 质量门控：已有含视频的有效结果时，忽略「视频消失」的降级回传。
                    // 后台 WebView 偶发跨域跳转 / 页面重载会导致 DOM 变空白（仅一张占位图、无视频），
                    // 这种回传不应覆盖用户已看到的真实结果页（ceee6d9 兜底层修复）。
                    if let existing = flow.mediaResult, existing.videos.count > 0, videos.count == 0 {
                        return
                    }
                    // 签名含全部清晰度（label+url），确保后续更全的清晰度回传能更新结果页
                    let sig = images.joined(separator: "|") + "##" + videos.map { v in
                        v.previewURL + ";" + v.qualities.map { $0.label + $0.url }.joined(separator: ",")
                    }.joined(separator: "|")
                    guard sig != lastMediaSig else { return }
                    lastMediaSig = sig
                    flow.mediaResult = MediaResult(images: images, videos: videos, referer: referer, platform: detectedPlatform)
                    flow.phase = .result

                    // 解析成功即写入历史（每轮解析只记一次）：平台 / 链接 / 时间
                    if historyLoggedAttempt != flow.attemptId {
                        historyLoggedAttempt = flow.attemptId
                        let rawLink = (prefillLink ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        appState.addHistory(HistoryItem(
                            platform: detectedPlatform,
                            title: detectedPlatform.shortName,
                            link: rawLink.isEmpty ? nil : rawLink,
                            createdAt: Date()
                        ))
                    }
                },
                onImport: { showImportSheet = true },
                onClose: { dismissFlow() },
                hidden: true
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .opacity(0)
            .allowsHitTesting(false)
            .id(flow.attemptId)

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
            // attemptId 变化（含首次与重试）会自动取消旧任务并重启计时
            flow.startTimeout()
        }
        .confirmationDialog("导入视频", isPresented: $showImportSheet) {
            Button("从相册导入") { showPhotoPicker = true }
            Button("从文件导入") { showFilePicker = true }
            Button("取消", role: .cancel) {}
        }
        .fullScreenCover(isPresented: $flow.showProcess) {
            if let remote = flow.selectedVideoURL {
                ProcessView(
                    link: prefillLink,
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
