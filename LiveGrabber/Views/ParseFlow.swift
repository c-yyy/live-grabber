import SwiftUI
import UIKit

/// 单个清晰度的视频直链（抖音等多清晰度平台）。
struct VideoQuality: Identifiable, Hashable, Codable {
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
struct ParsedVideo: Identifiable, Hashable, Codable {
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

/// 解析结果缓存条目：同一条链接在有效期内直接复用，**不再请求解析站、不消耗解析点数**
struct ParseCacheEntry: Codable {
    let link: String
    let images: [String]
    let videos: [ParsedVideo]
    let referer: String?
    let platform: Platform
    let savedAt: Date
}

/// 解析结果缓存（UserDefaults 持久化，按链接索引）。
/// 解析站现在按点数计费，重复解析同一条内容会白烧点数；CDN 直链会过期，故只做短有效期缓存。
enum ParseCache {
    /// 缓存有效期：2 小时（超过后直链大概率已失效，不再复用）
    static let ttl: TimeInterval = 2 * 60 * 60
    /// 最多保留条数，超出按时间淘汰最旧
    static let maxEntries = 20
    private static let storeKey = "parse_result_cache_v1"

    static func key(_ link: String) -> String {
        link.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func loadAll() -> [String: ParseCacheEntry] {
        guard let data = UserDefaults.standard.data(forKey: storeKey),
              let dict = try? JSONDecoder().decode([String: ParseCacheEntry].self, from: data) else { return [:] }
        return dict
    }

    private static func saveAll(_ dict: [String: ParseCacheEntry]) {
        guard let data = try? JSONEncoder().encode(dict) else { return }
        UserDefaults.standard.set(data, forKey: storeKey)
    }

    /// 读取未过期的缓存；已过期则顺手清掉
    static func load(_ link: String) -> ParseCacheEntry? {
        let k = key(link)
        guard !k.isEmpty else { return nil }
        guard let entry = loadAll()[k] else { return nil }
        guard Date().timeIntervalSince(entry.savedAt) < ttl else {
            remove(link)
            return nil
        }
        return entry
    }

    static func save(_ entry: ParseCacheEntry) {
        let k = key(entry.link)
        guard !k.isEmpty else { return }
        let now = Date()
        var dict = loadAll().filter { now.timeIntervalSince($0.value.savedAt) < ttl }
        dict[k] = entry
        if dict.count > maxEntries {
            let kept = dict.sorted { $0.value.savedAt > $1.value.savedAt }.prefix(maxEntries)
            dict = Dictionary(uniqueKeysWithValues: kept.map { ($0.key, $0.value) })
        }
        saveAll(dict)
    }

    static func remove(_ link: String) {
        let k = key(link)
        guard !k.isEmpty else { return }
        var dict = loadAll()
        guard dict.removeValue(forKey: k) != nil else { return }
        saveAll(dict)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: storeKey)
    }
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
    let timeout: TimeInterval = 45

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

/// 解析站入口：**固定走英文区 /en**（不访问中文区）。
/// 中文区（/）会请求 lang=zh-CN 且容易撞登录/验证码限制；英文区页面文案为
/// placeholder「Paste text with link」+ 按钮「Parse Video」（自动填入/触发脚本已兼容中英文）。
private let parseSiteURL = URL(string: "https://dy.kukutool.com/en")!

/// 全屏「网页解析」流程（后台隐藏 WebView 版）。
/// 用户点击「解析」后直接进入**等待页**；后台透明运行的 WebView 加载 dy.kukutool.com、
/// 自动填入链接并触发解析、扫描结果页 DOM；解析到媒体后**直接展示原生结果页**；
/// 超时 / 失败则提示重试。视频 → Live Photo 核心能力完整保留，导入本地视频仍可兜底。
struct WebParseFlow: View {
    @Environment(\.dismiss) private var dismissFlow
    @EnvironmentObject var appState: AppState
    var prefillLink: String? = nil

    @StateObject private var flow: ParseFlowViewModel
    /// 命中缓存时的条目：非 nil 表示本次**不加载解析站、不消耗解析点数**，直接展示缓存结果
    @State private var cacheEntry: ParseCacheEntry?
    /// 解析站 /api/parse 返回的失败状态码与响应体（失败页展示真实原因，避免盲目重试白烧点数）
    @State private var failStatus: Int?
    @State private var failBody: String?
    /// 解析站已成功返回（2xx）但结果页仍没抓到媒体：说明问题在 DOM 抓取侧，不在站点
    @State private var parseOk = false

    /// 媒体去重签名，避免连续多条相同回传重复切换页面
    @State private var lastMediaSig: String?
    /// 已写入历史的解析轮次（避免同一轮多次回传重复记历史）
    @State private var historyLoggedAttempt: UUID?
    /// 解析诊断日志（JS 侧状态 / 失败线索），失败页展示并可一键复制排查
    @State private var diagLines: [String] = []

    /// 根据入口链接识别平台（如 bilibili），用于结果页做平台相关展示
    private var detectedPlatform: Platform {
        guard let link = prefillLink, !link.isEmpty else { return .unknown }
        return URLMatcher.detectPlatform(link)
    }

    @State private var showImportSheet = false
    @State private var showPhotoPicker = false
    @State private var showFilePicker = false

    /// 启动时先查缓存：同一条链接在有效期内直接复用结果，不加载解析站、不消耗解析点数
    init(prefillLink: String? = nil) {
        self.prefillLink = prefillLink
        let link = (prefillLink ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let vm = ParseFlowViewModel()
        if !link.isEmpty, let entry = ParseCache.load(link) {
            vm.mediaResult = MediaResult(images: entry.images, videos: entry.videos,
                                         referer: entry.referer, platform: entry.platform)
            vm.phase = .result
            _flow = StateObject(wrappedValue: vm)
            _cacheEntry = State(initialValue: entry)
        } else {
            _flow = StateObject(wrappedValue: vm)
            _cacheEntry = State(initialValue: nil)
        }
    }

    var body: some View {
        ZStack {
            // 后台隐藏 WebView：仍在视图层级内（保证正常加载与执行 JS），仅透明不展示给用户。
            // 命中缓存时不创建 WebView —— 不请求解析站、不消耗解析点数。
            if cacheEntry == nil {
                ParseWebView(
                    initialURL: parseSiteURL,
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

                        // 写入结果缓存：同链接有效期内直接复用，不再消耗解析点数
                        let cacheLink = (prefillLink ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        if !cacheLink.isEmpty {
                            ParseCache.save(ParseCacheEntry(link: cacheLink, images: images, videos: videos,
                                                            referer: referer, platform: detectedPlatform,
                                                            savedAt: Date()))
                        }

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
                    onDiagnostic: { line in
                        diagLines.append(line)
                        if diagLines.count > 150 { diagLines.removeFirst(diagLines.count - 150) }
                        handleDiagnostic(line)
                    },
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
                    VStack(spacing: 0) {
                        // 命中缓存时提示「未消耗解析点数」，并给出手动重新解析入口（直链过期时用）
                        if let entry = cacheEntry {
                            cacheBanner(entry)
                        }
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
                    }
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
            ScrollView {
                VStack(spacing: 20) {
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

                    // 解析站返回的真实失败原因（点数/次数限制、验证码等）+ DOM 抓取侧线索，避免用户盲目重试白烧点数
                    if failReasonText != nil || diagHint != nil {
                        VStack(alignment: .leading, spacing: 6) {
                            if let reason = failReasonText {
                                Text(reason)
                                    .font(.system(size: 12, weight: .black))
                                    .foregroundColor(.black)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            if isQuotaFailure {
                                Text("这是解析站的点数 / 次数限制，重复重试会继续消耗点数。可稍后再试，或改用「导入本地视频」。")
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundColor(.black)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            if let body = failBody, !body.isEmpty {
                                Text(String(body.prefix(240)))
                                    .font(.system(size: 9, design: .monospaced))
                                    .foregroundColor(.black)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            if let hint = diagHint {
                                Text(hint)
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundColor(.black)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(10)
                        .background(BrutalistColors.yellow)
                        .overlay(Rectangle().stroke(.black, lineWidth: 2))
                        .padding(.horizontal, 24)
                    }

                    VStack(spacing: 12) {
                        BrutalistButton(title: "重试", backgroundColor: BrutalistColors.green) {
                            reparse()
                        }
                        BrutalistButton(title: "导入本地视频", backgroundColor: .white) {
                            showImportSheet = true
                        }
                        BrutalistButton(title: "返回", backgroundColor: .white) {
                            dismissFlow()
                        }
                    }
                    .frame(maxWidth: 240)

                    diagnosticsSection
                }
                .padding(.vertical, 24)
            }
        }
    }

    /// 诊断信息区：展示 JS 侧状态与失败线索（页面 URL / 元素计数 / 错误文案 / 站点请求），可一键复制排查
    private var diagnosticsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("诊断信息")
                    .font(.system(size: 11, weight: .black))
                    .foregroundColor(.black)
                Spacer()
                Button(action: copyDiagnostics) {
                    Text("复制")
                        .font(.system(size: 10, weight: .black))
                        .foregroundColor(.black)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.white)
                        .overlay(Rectangle().stroke(.black, lineWidth: 1.5))
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                if diagLines.isEmpty {
                    Text("（暂无诊断日志）")
                        .font(.system(size: 9, design: .monospaced))
                        .foregroundColor(BrutalistColors.gray)
                } else {
                    ForEach(Array(diagLines.suffix(15).enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(size: 9, design: .monospaced))
                            .foregroundColor(.black)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .background(.white)
        .overlay(Rectangle().stroke(.black, lineWidth: 2))
        .padding(.horizontal, 20)
    }

    /// 复制最近诊断日志到剪贴板，便于反馈排查
    private func copyDiagnostics() {
        UIPasteboard.general.string = diagLines.suffix(60).joined(separator: "\n")
    }

    // MARK: - 省解析点数：缓存横幅 / 重新解析 / 失败原因

    /// 缓存命中横幅：说明本次未消耗解析点数，并提供「重新解析」（直链过期时用）
    private func cacheBanner(_ entry: ParseCacheEntry) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 13, weight: .black))
                .foregroundColor(.black)
            VStack(alignment: .leading, spacing: 2) {
                Text("来自缓存，未消耗解析点数")
                    .font(.system(size: 11, weight: .black))
                    .foregroundColor(.black)
                Text("解析于\(cacheAgeText(entry.savedAt))；若保存失败说明直链已过期，请重新解析")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundColor(.black)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button(action: reparse) {
                Text("重新解析")
                    .font(.system(size: 10, weight: .black))
                    .foregroundColor(.black)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(.white)
                    .overlay(Rectangle().stroke(.black, lineWidth: 1.5))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(BrutalistColors.yellow)
        .overlay(Rectangle().stroke(.black, lineWidth: 2))
    }

    private func cacheAgeText(_ date: Date) -> String {
        let minutes = max(0, Int(Date().timeIntervalSince(date) / 60))
        if minutes < 1 { return "刚刚" }
        if minutes < 60 { return "\(minutes) 分钟前" }
        return "\(minutes / 60) 小时前"
    }

    /// 重新解析：清掉该链接缓存后走真实解析（会消耗解析点数）
    private func reparse() {
        let link = (prefillLink ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !link.isEmpty { ParseCache.remove(link) }
        cacheEntry = nil
        failStatus = nil
        failBody = nil
        parseOk = false
        lastMediaSig = nil
        flow.mediaResult = nil
        flow.phase = .loading
        flow.attemptId = UUID()
        flow.startTimeout()
    }

    /// 解析站 /api/parse 的终止性状态码：出现即可判失败（配额 / 登录 / 验证码），不必白等到超时
    private static let terminalParseStatuses: Set<Int> = [511, 533, 535, 538, 539, 541]
    /// 属于「再点重试也大概率白烧点数」的配额类失败
    private static let quotaStatuses: Set<Int> = [533, 535, 538, 539, 541]

    private static func describeParseStatus(_ status: Int) -> String {
        switch status {
        case 500: return "解析站服务器内部错误"
        case 511: return "验证码错误"
        case 533: return "解析点数不足（需升级会员或充值积分）"
        case 535: return "今日免登录解析次数已用完，需登录解析站账号"
        case 536: return "小红书解析失败（站点提示需查看解决教程）"
        case 538: return "小红书解析超限（今日限额已用完）"
        case 539: return "免费高级解析次数已用完"
        case 541: return "需消耗已购高级解析次数"
        case 555: return "解析站未知错误"
        default: return "解析站返回异常状态"
        }
    }

    private var failReasonText: String? {
        if let status = failStatus { return "解析站返回 \(status)：\(Self.describeParseStatus(status))" }
        if parseOk { return "解析站已成功返回（HTTP 200），但结果页上没抓到可保存的媒体" }
        return nil
    }

    /// 从最近一条 DIAG 推断「为什么没抓到媒体」，失败页直接告诉用户卡在哪
    private var diagHint: String? {
        guard let line = diagLines.last(where: { $0.hasPrefix("DIAG ") }) else { return nil }
        func num(_ key: String) -> Int {
            guard let r = line.range(of: " " + key + "=") else { return 0 }
            return Int(line[r.upperBound...].prefix(while: { $0.isNumber })) ?? 0
        }
        let rawImg = num("rawImg"), rawVid = num("rawVid")
        let accImg = num("accImg"), accVid = num("accVid")
        let blob = num("blob"), vHttp = num("vHttp")
        let copyBtns = num("copyBtns"), extra = num("extra")
        if blob > 0 && accVid == 0 { return "页面用 blob: 方式播放视频，原生侧无法直接下载（站点没给出直链）。" }
        if vHttp > 0 && accVid == 0 { return "页面上有 \(vHttp) 个视频元素，但直链未被识别。" }
        if rawVid > 0 && accVid == 0 { return "页面上有 \(rawVid) 个视频元素，但直链未被识别。" }
        if extra > 0 && accVid == 0 { return "从页面里捞到 \(extra) 条疑似直链，但都没通过校验。" }
        if copyBtns > 0 && accVid == 0 { return "页面有 \(copyBtns) 个复制按钮，但没抓到直链。" }
        if rawImg > 0 && accImg == 0 { return "页面上有 \(rawImg) 张图片，但都被过滤掉了（多为小图标）。" }
        if rawImg == 0 && rawVid == 0 { return "结果页上没有任何图片 / 视频元素（可能结果还没渲染出来，或需要额外操作）。" }
        return nil
    }

    private var isQuotaFailure: Bool {
        guard let status = failStatus else { return false }
        return Self.quotaStatuses.contains(status)
    }

    /// 处理 JS 诊断行：抓到 /api/parse 的响应状态后记录真实失败原因；
    /// 终止性状态码直接切失败页（不再白等 30s 超时），并避免用户反复重试消耗点数
    private func handleDiagnostic(_ line: String) {
        let prefix = "PARSE_RESP status="
        guard line.hasPrefix(prefix) else { return }
        let digits = line.dropFirst(prefix.count).prefix(while: { $0.isNumber })
        guard let status = Int(digits), status > 0 else { return }
        // 2xx = 解析站层面成功（响应体常是加密的，由站点前端解密后渲染）。
        // 这时抓不到媒体属于 DOM 抓取侧问题，绝不能当失败原因显示（曾误报「解析站返回 200：异常状态」）。
        if (200...299).contains(status) {
            parseOk = true
            return
        }
        failStatus = status
        if let range = line.range(of: " body=") {
            failBody = String(line[range.upperBound...])
        }
        guard Self.terminalParseStatuses.contains(status) else { return }
        // 稍等片刻，确认确实没有结果再切失败页
        let attempt = flow.attemptId
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            if flow.attemptId == attempt, flow.mediaResult == nil, flow.phase == .loading {
                flow.phase = .error
            }
        }
    }
}
