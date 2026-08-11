import Foundation
import WebKit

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

/// 从内嵌 WebView 抓取并暂存 Cookie，供原生下载 / 播放使用。
///
/// 许多解析站（如 dy.kukutool.com）会以**自身域名代理**视频流（`*.dy.kukutool.com/...mp4`），
/// 原生 `URLSession` / `AVPlayer` 与 `WKWebView` **不共享 Cookie 存储**——
/// 网页端能播放是因为带着站点会话 Cookie，而 App 原生请求直链时没有这些 Cookie，
/// 站点便以 403「你没有所访问请求的资源的许可」拒绝。把 WebView 的 Cookie 同步给原生请求即可消除该差异。
final class MediaCookieJar {
    static let shared = MediaCookieJar()
    private let lock = NSLock()
    private var cookies: [HTTPCookie] = []

    /// 合并写入（同名同域覆盖），由 WebView 解析出媒体时调用。
    func store(_ new: [HTTPCookie]) {
        lock.lock()
        defer { lock.unlock() }
        var merged = cookies
        for c in new {
            merged.removeAll { $0.name == c.name && $0.domain == c.domain }
            merged.append(c)
        }
        cookies = merged
    }

    /// 构造匹配目标 URL 域名的 `Cookie` 请求头（多个以 `; ` 拼接），无匹配返回 nil。
    func cookieHeader(for url: URL) -> String? {
        guard let host = url.host else { return nil }
        let matched = lock.withLock { cookies }.filter { cookie in
            let d = cookie.domain
            if d.hasPrefix(".") {
                return host == String(d.dropFirst()) || host.hasSuffix(d)
            }
            return host == d || host.hasSuffix("." + d)
        }
        guard !matched.isEmpty else { return nil }
        return matched.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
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
                  fileExtension: String = "mp4",
                  onProgress: ((Double) -> Void)? = nil) async throws -> URL {
        guard let url = URL(string: remoteURLString) else {
            throw DownloadError.invalidURL
        }

        var request = URLRequest(url: url)
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        // 同步 WebView 的站点 Cookie：站点以自身域名代理视频流时，原生请求必须带会话 Cookie，否则 403
        if let cookieHeader = MediaCookieJar.shared.cookieHeader(for: url), !cookieHeader.isEmpty {
            request.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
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

/// 通过隐藏 WebView 自身的 `fetch` 拉取媒体字节流（自动携带 WebView 的 Cookie / 会话态），
/// 以 base64 分块回传、原生边收边写文件，彻底绕开原生 `URLSession` / `AVPlayer`
/// 因缺失鉴权上下文（签名 URL、站点会话 Cookie、Origin 等）导致的 403。
/// 仅当原生请求（带 Referer + Cookie）仍失败时才作为兜底使用。
final class MediaFetchBridge: NSObject {
    static let shared = MediaFetchBridge()
    /// 隐藏 WebView 引用（由 ParseWebView.makeUIView 设置），取流必须在其上下文内发起
    weak var webView: WKWebView?
    private var pending: [String: PendingFetch] = [:]
    private let lock = NSLock()

    struct PendingFetch {
        let tempURL: URL
        let handle: FileHandle
        var total: Int64
        var received: Int64
        let onProgress: ((Double) -> Void)?
        let completion: (Result<URL, Error>) -> Void
    }

    /// 在 WebView 上下文内取流并写入本地临时文件。
    /// - Parameters:
    ///   - url: 媒体直链
    ///   - referer: 原页面 referer（透传给 WebView fetch 的 Referer 头）
    ///   - onProgress: 0~1 进度
    ///   - completion: 成功返回本地文件 URL，失败返回错误
    func fetch(url: String,
               referer: String?,
               onProgress: ((Double) -> Void)? = nil,
               completion: @escaping (Result<URL, Error>) -> Void) {
        guard let wv = webView else {
            completion(.failure(NSError(domain: "MediaFetch", code: -1,
                userInfo: [NSLocalizedDescriptionKey: "解析页已关闭，请返回重试"])))
            return
        }
        let tag = UUID().uuidString
        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mp4")
        FileManager.default.createFile(atPath: tmpURL.path, contents: nil)
        guard let handle = try? FileHandle(forWritingTo: tmpURL) else {
            completion(.failure(NSError(domain: "MediaFetch", code: -1,
                userInfo: [NSLocalizedDescriptionKey: "无法创建临时文件"])))
            return
        }
        pending[tag] = PendingFetch(tempURL: tmpURL, handle: handle, total: 0,
                                    received: 0, onProgress: onProgress, completion: completion)

        let js = "try{ window.__lgFetchMedia(\(url.jsLiteral), \((referer ?? "").jsLiteral), '\(tag)'); }catch(e){ window.webkit.messageHandlers.lgMedia.postMessage({tag:'\(tag)', error:String(e)}); }"
        wv.evaluateJavaScript(js, completionHandler: nil)
    }

    /// 接收 WebView 回传的分块消息（base64 chunk / 进度 total / 结束 done / 错误 error）
    func handle(message: [String: Any]) {
        guard let tag = message["tag"] as? String else { return }
        lock.lock()
        guard var p = pending[tag] else { lock.unlock(); return }

        if let total = message["total"] as? Int64, total > 0 { p.total = total }

        if let error = message["error"] as? String {
            pending.removeValue(forKey: tag)
            lock.unlock()
            try? p.handle.close()
            p.completion(.failure(NSError(domain: "MediaFetch", code: -2,
                userInfo: [NSLocalizedDescriptionKey: "WebView 取流失败：\(error)"])))
            return
        }

        if let chunk = message["chunk"] as? String,
           let data = Data(base64Encoded: chunk) {
            try? p.handle.write(contentsOf: data)
            p.received += Int64(data.count)
        }
        if let received = message["received"] as? Int64 { p.received = received }

        if message["done"] as? Bool == true {
            let finalURL = p.tempURL
            let prog = p.onProgress
            pending.removeValue(forKey: tag)
            lock.unlock()
            try? p.handle.close()
            prog?(1)
            p.completion(.success(finalURL))
        } else {
            let prog = p.onProgress
            let total = p.total
            let received = p.received
            pending[tag] = p
            lock.unlock()
            let ratio = total > 0 ? min(1, Double(received) / Double(total)) : 0
            prog?(ratio)
        }
    }
}

extension String {
    /// 转义为单引号包裹的 JS 字符串字面量（处理反斜杠 / 单引号 / 控制字符）
    var jsLiteral: String {
        let escaped = self
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\t", with: "\\t")
        return "'\(escaped)'"
    }
}
