import Foundation

/// 视频下载错误
enum DownloadError: LocalizedError {
    case invalidURL
    case failed(Error)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "视频地址无效，无法下载"
        case .failed(let e):
            return "下载失败：\(e.localizedDescription)"
        }
    }
}

/// 视频下载服务：把后端返回的直链下载到本地临时文件
struct VideoDownloadService {
    /// 与内嵌 WebView 一致的移动端 Safari UA：抖音 / 快手等 CDN 会校验 UA，
    /// 原生 URLSession 默认 UA 会被判为异常请求而返回 403，必须伪装成移动端 Safari。
    static let mobileUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 16_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/16.0 Mobile/15E148 Safari/604.1"

    static let shared = VideoDownloadService()
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 300
        // 所有原生下载统一带上移动端 Safari UA（见上方说明），调用方只需额外传 Referer。
        config.httpAdditionalHeaders = ["User-Agent": Self.mobileUserAgent]
        self.session = URLSession(configuration: config)
    }

    /// 下载远程媒体，返回本地临时文件地址
    /// - Parameters:
    ///   - remoteURLString: 后端返回的直链
    ///   - headers: 后端一并下发的请求头。**必须原样带上**——B站等站点的 CDN
    ///     会校验 Referer，裸请求一律 403。
    ///   - fileExtension: 落地文件的扩展名（视频 mp4 / 实况静态帧 jpg）
    func download(_ remoteURLString: String,
                  headers: [String: String] = [:],
                  fileExtension: String = "mp4") async throws -> URL {
        guard let url = URL(string: remoteURLString) else {
            throw DownloadError.invalidURL
        }

        var request = URLRequest(url: url)
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }

        Logger.info("开始下载: \(url.host ?? "") (headers: \(headers.count))")

        let (tmpURL, response) = try await session.download(for: request)

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw DownloadError.failed(NSError(
                domain: "Download", code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "服务器返回 HTTP \(http.statusCode)"]
            ))
        }

        let finalURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(fileExtension)

        if FileManager.default.fileExists(atPath: finalURL.path) {
            try? FileManager.default.removeItem(at: finalURL)
        }
        try FileManager.default.moveItem(at: tmpURL, to: finalURL)

        Logger.info("已下载到: \(finalURL.lastPathComponent)")
        return finalURL
    }
}
