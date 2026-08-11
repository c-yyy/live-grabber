import Foundation

/// 本地使用统计：首次打开时间、累计打开次数。
/// 数据仅保存在设备本地，不上传；同时会向 AnalyticsService 发送一次启动事件（如果已配置后端）。
enum UsageStats {
    private static let firstLaunchKey = "usage_first_launch_date"
    private static let totalUsageKey = "usage_total_usage_count"

    /// 记录一次 App 使用会话（在 app 进入 active 时调用）。
    static func recordSession() {
        let now = Date().timeIntervalSince1970
        if UserDefaults.standard.object(forKey: firstLaunchKey) == nil {
            UserDefaults.standard.set(now, forKey: firstLaunchKey)
        }
        let count = UserDefaults.standard.integer(forKey: totalUsageKey) + 1
        UserDefaults.standard.set(count, forKey: totalUsageKey)

        AnalyticsService.shared.track("app_launch", payload: [
            "total_usage_count": "\(count)"
        ])
    }

    static var firstLaunchDate: Date? {
        let ts = UserDefaults.standard.double(forKey: firstLaunchKey)
        return ts > 0 ? Date(timeIntervalSince1970: ts) : nil
    }

    static var totalUsageCount: Int {
        UserDefaults.standard.integer(forKey: totalUsageKey)
    }

    static func formattedFirstLaunchDate(locale: String = Locale.current.identifier) -> String {
        guard let date = firstLaunchDate else { return "-" }
        let fmt = DateFormatter()
        fmt.dateStyle = .medium
        fmt.timeStyle = .none
        fmt.locale = Locale(identifier: locale.hasPrefix("en") ? "en_US" : "zh_Hans_CN")
        return fmt.string(from: date)
    }
}
