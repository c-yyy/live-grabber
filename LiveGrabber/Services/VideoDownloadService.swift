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

/// 视频下载服务：把解析站返回的直链下载到本地临时文件
struct VideoDownloadService {
    /// 与解析网页一致的移动端 Safari UA：抖音 / 快手 / B站等 CDN 会校验 UA，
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
    ///   - remoteURLString: 解析站返回的直链
    ///   - headers: 解析站一并下发的请求头。**必须原样带上**——抖音 / 快手等站点 CDN
    ///     会校验 Referer，裸请求一律 403。
    ///   - fileExtension: 落地文件的扩展名（视频 mp4 / 实况静态帧 jpg）
    func download(_ remoteURLString: String,
                  headers: [String: String] = [:],
                  fileExtension: String = "mp4",
                  onProgress: ((Double) -> Void)? = nil) async throws -> URL {
        guard let url = URL(string: remoteURLString) else {
            throw DownloadError.invalidURL
        }

        var request = URLRequest(url: url)
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }

        Logger.info("开始下载: \(url.host ?? "") (headers: \(headers.count))")

        let (bytes, response) = try await session.bytes(for: request)

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw DownloadError.failed(NSError(
                domain: "Download", code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "服务器返回 HTTP \(http.statusCode)"]
            ))
        }

        let expected = response.expectedContentLength
        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(fileExtension)
        if FileManager.default.fileExists(atPath: tmpURL.path) {
            try? FileManager.default.removeItem(at: tmpURL)
        }
        guard FileManager.default.createFile(atPath: tmpURL.path, contents: nil) else {
            throw DownloadError.failed(NSError(domain: "Download", code: -1,
                userInfo: [NSLocalizedDescriptionKey: "无法创建临时文件"]))
        }
        let handle = try FileHandle(forWritingTo: tmpURL)

        var written: Int64 = 0
        // URLSession.AsyncBytes 逐个产出 UInt8，需累积成 Data 再落盘（每 64KB 刷一次，兼顾内存与进度回报）
        var buffer = Data()
        for try await byte in bytes {
            buffer.append(byte)
            written += 1
            if buffer.count >= 65536 {
                try handle.write(contentsOf: buffer)
                buffer.removeAll(keepingCapacity: true)
            }
            if expected > 0 {
                onProgress?(min(1, Double(written) / Double(expected)))
            }
        }
        if !buffer.isEmpty {
            try handle.write(contentsOf: buffer)
        }
        try handle.close()

        Logger.info("已下载到: \(tmpURL.lastPathComponent)")
        return tmpURL
    }
}
