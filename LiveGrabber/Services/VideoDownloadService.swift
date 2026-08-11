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
    static let shared = VideoDownloadService()
    private let session: URLSession

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 300
        self.session = URLSession(configuration: config)
    }

    /// 下载远程媒体，返回本地临时文件地址
    /// - Parameters:
    ///   - remoteURLString: 后端返回的直链
    ///   - headers: 后端一并下发的请求头。**必须原样带上**——B站等站点的 CDN
    ///     会校验 Referer，裸请求一律 403。
    ///   - fileExtension: 落地文件的扩展名（视频 mp4 / 实况静态帧 jpg）
    ///   - onProgress: 可选下载进度回调，参数为 0...1（未知总大小时始终为 0）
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

        // 流式下载以回报进度（HTTP 状态码在响应首部即已就绪，无需等待完整body）
        let (bytes, response) = try await session.bytes(for: request)

        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw DownloadError.failed(NSError(
                domain: "Download", code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "服务器返回 HTTP \(http.statusCode)"]
            ))
        }

        let expected = response.expectedContentLength
        let finalURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension(fileExtension)

        if FileManager.default.fileExists(atPath: finalURL.path) {
            try? FileManager.default.removeItem(at: finalURL)
        }
        FileManager.default.createFile(atPath: finalURL.path, contents: nil)

        let handle = try FileHandle(forWritingTo: finalURL)
        defer { try? handle.close() }

        // AsyncBytes 逐字节（UInt8）产出，缓冲累积写以减少系统调用
        var buffer = Data()
        var received: Int64 = 0
        let flushThreshold = 64 * 1024
        do {
            for try await byte in bytes {
                buffer.append(byte)
                received += 1
                if buffer.count >= flushThreshold {
                    try handle.write(contentsOf: buffer)
                    buffer.removeAll(keepingCapacity: true)
                    if expected > 0 {
                        onProgress?(min(1.0, Double(received) / Double(expected)))
                    }
                }
            }
            if !buffer.isEmpty {
                try handle.write(contentsOf: buffer)
            }
            if expected > 0 {
                onProgress?(1.0)
            }
        } catch {
            try? FileManager.default.removeItem(at: finalURL)
            throw error
        }

        Logger.info("已下载到: \(finalURL.lastPathComponent)")
        return finalURL
    }
}
