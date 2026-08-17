import SwiftUI

@main
struct LiveGrabberApp: App {
    @StateObject private var appState = AppState()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
                .preferredColorScheme(.light)
                .onChange(of: scenePhase) { newPhase in
                    if newPhase == .active {
                        UsageStats.recordSession()
                    }
                }
        }
    }
}

/// 根容器：在首次启动且用户尚未同意隐私政策时，强制弹出隐私政策（告知-同意原则）。
struct RootView: View {
    @AppStorage("privacy_policy_accepted") private var accepted = false
    @State private var showGate = false

    var body: some View {
        HomeView()
            .onAppear {
                if !accepted { showGate = true }
            }
            .fullScreenCover(isPresented: $showGate) {
                PrivacyPolicySheet(forced: true)
            }
    }
}

/// 全局应用状态
final class AppState: ObservableObject {
    /// 默认国内节点地址（已部署的解析后端）。用户无需手动填写即可使用。
    static let defaultDomesticBackendURL = "https://api.heic2any.online"

    @Published var historyItems: [HistoryItem] = []

    /// 自建后端地址（设置中配置，多后端路由使用）。默认指向已部署的国内节点。
    @AppStorage("domestic_backend_url") var domesticBackendURL: String = AppState.defaultDomesticBackendURL
    @AppStorage("overseas_backend_url") var overseasBackendURL: String = ""

    init() {
        loadHistory()
        // 兼容旧版：曾以空字符串存储过该键的设备，回退到默认域名，避免要求手动填写
        if domesticBackendURL.isEmpty {
            domesticBackendURL = AppState.defaultDomesticBackendURL
        }
    }

    func addHistory(_ item: HistoryItem) {
        historyItems.insert(item, at: 0)
        if historyItems.count > 20 {
            historyItems = Array(historyItems.prefix(20))
        }
        saveHistory()
    }

    /// 删除单条记录
    func removeHistory(_ id: UUID) {
        historyItems.removeAll { $0.id == id }
        saveHistory()
    }

    /// 一键清空所有记录
    func clearHistory() {
        historyItems.removeAll()
        saveHistory()
    }

    private func saveHistory() {
        let data = historyItems.map { $0.toDictionary() }
        UserDefaults.standard.set(data, forKey: "history_items")
    }

    private func loadHistory() {
        guard let data = UserDefaults.standard.array(forKey: "history_items") as? [[String: Any]] else {
            return
        }
        historyItems = data.compactMap { HistoryItem.fromDictionary($0) }
    }
}
