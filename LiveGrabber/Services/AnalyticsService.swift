import Foundation
import UIKit
import CryptoKit

/// 无 SDK 埋点服务。
/// 通过原生 URLSession 把事件 POST 到配置的统计后台 `/collect`。
/// 默认 endpoint 为空，即关闭；部署 Cloudflare Worker 等无服务器后台后，在 UserDefaults 设置
/// `analytics_endpoint` 即可启用（或在下面 defaultEndpoint 常量里写死）。
final class AnalyticsService {
    static let shared = AnalyticsService()

    private let endpointKey = "analytics_endpoint"

    private var endpoint: String? {
        UserDefaults.standard.string(forKey: endpointKey)?.trimmingCharacters(in: .whitespaces)
    }

    private lazy var userID: String = Self.stableUserID()

    private init() {}

    /// 发送一个埋点事件。
    /// 合规：未同意隐私政策（告知-同意原则）或 endpoint 未配置时，静默丢弃，不发送任何数据。
    func track(_ event: String, payload: [String: String] = [:]) {
        guard UserDefaults.standard.bool(forKey: "privacy_policy_accepted") else { return }
        guard let endpoint = endpoint, !endpoint.isEmpty,
              let url = URL(string: endpoint) else { return }

        var body: [String: Any] = [
            "event": event,
            "user_id": userID,
            "timestamp": ISO8601DateFormatter().string(from: Date()),
            "platform": "ios",
            "app_version": appVersion(),
            "os_version": "iOS \(UIDevice.current.systemVersion)",
            "device_model": UIDevice.current.model,
            "payload": payload
        ]

        // 如 endpoint 不带 /collect 后缀，这里自动补全
        let finalURL = url.appendingPathComponent("collect")

        Task {
            await send(url: finalURL, body: body)
        }
    }

    @MainActor
    private func send(url: URL, body: [String: Any]) async {
        do {
            var request = URLRequest(url: url)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body, options: [])

            let (_, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode >= 400 {
                print("[Analytics] failed status \(http.statusCode)")
            }
        } catch {
            print("[Analytics] send error: \(error.localizedDescription)")
        }
    }

    private func appVersion() -> String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown"
    }

    /// 基于 vendor ID 生成稳定匿名 ID，本地做 SHA256 避免上传原始 ID。
    private static func stableUserID() -> String {
        let raw = UIDevice.current.identifierForVendor?.uuidString ?? fallbackID()
        let salt = Bundle.main.bundleIdentifier ?? "com.livegrabber.app"
        let data = Data((raw + salt).utf8)
        let hash = SHA256.hash(data: data)
        return hash.compactMap { String(format: "%02x", $0) }.joined()
    }

    private static func fallbackID() -> String {
        if let stored = UserDefaults.standard.string(forKey: "analytics_fallback_user_id"), !stored.isEmpty {
            return stored
        }
        let uuid = UUID().uuidString
        UserDefaults.standard.set(uuid, forKey: "analytics_fallback_user_id")
        return uuid
    }
}
