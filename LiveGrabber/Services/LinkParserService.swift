import Foundation

/// 解析层错误
enum ParseError: LocalizedError {
    case unsupportedLink
    case noBackend
    case invalidResponse
    case network(Error)
    case serverMessage(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedLink:
            return "暂不支持该链接，请粘贴小红书 / 抖音 / 快手 / B站 等平台分享链接"
        case .noBackend:
            return "尚未配置解析后端地址，请到「设置」填写你的服务器地址"
        case .invalidResponse:
            return "解析结果格式异常，请稍后重试"
        case .network(let e):
            return "网络错误：\(e.localizedDescription)"
        case .serverMessage(let m):
            return m
        }
    }
}

/// 多后端路由：按平台把请求发到对应节点（国内 / 海外）
struct BackendRouter {
    static func baseURL(for platform: Platform, domestic: String, overseas: String) -> String? {
        let raw = platform.backendRegion == .domestic ? domestic : overseas
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// 链接解析服务：调用自建后端 /api/parse，拿回直链 JSON
struct LinkParserService {
    static let shared = LinkParserService()
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        self.session = URLSession(configuration: config)
    }

    /// 解析分享链接，返回直链结果
    /// - Parameters:
    ///   - link: 用户粘贴的文本（可含杂文本，内部自动提取链接）
    ///   - domesticBaseURL: 国内节点地址（设置里填）
    ///   - overseasBaseURL: 海外节点地址（可选）
    func parse(link: String, domesticBaseURL: String, overseasBaseURL: String) async throws -> ParseResult {
        // 1. 提取链接子串
        guard let urlString = URLMatcher.detectLink(in: link) else {
            throw ParseError.unsupportedLink
        }
        let platform = URLMatcher.detectPlatform(urlString)

        // 2. 路由到对应后端节点
        guard let base = BackendRouter.baseURL(for: platform, domestic: domesticBaseURL, overseas: overseasBaseURL) else {
            throw ParseError.noBackend
        }

        // 3. 拼接口地址：<base>/api/parse?url=<链接>
        guard var components = URLComponents(string: base) else { throw ParseError.noBackend }
        let path = components.path.hasSuffix("/") ? components.path + "api/parse" : components.path + "/api/parse"
        components.path = path
        components.queryItems = [URLQueryItem(name: "url", value: urlString)]

        guard let url = components.url else { throw ParseError.invalidResponse }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        Logger.info("请求后端解析: \(url.absoluteString)")

        // 4. 发起请求
        let (data, response) = try await session.data(for: request)

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw ParseError.network(NSError(domain: "HTTP", code: http.statusCode,
                                             userInfo: [NSLocalizedDescriptionKey: "后端返回 HTTP \(http.statusCode)"]))
        }

        // 5. 先读 success / error，再解码业务字段
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ParseError.invalidResponse
        }
        let success = json["success"] as? Bool ?? true
        if let err = json["error"] as? String, success == false {
            throw ParseError.serverMessage(err)
        }
        let hasVideo = (json["video_url"] as? String) != nil
        let hasImages = (json["images"] as? [String]) != nil
        guard hasVideo || hasImages else {
            // 没有直链也没有图片，视为解析失败
            if let err = json["error"] as? String { throw ParseError.serverMessage(err) }
            throw ParseError.serverMessage("未能获取到可下载的媒体")
        }

        do {
            return try JSONDecoder().decode(ParseResult.self, from: data)
        } catch {
            throw ParseError.invalidResponse
        }
    }
}
