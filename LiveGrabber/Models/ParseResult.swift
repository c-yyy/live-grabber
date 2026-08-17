import Foundation
import SwiftUI

/// 后端节点区域：决定请求路由到国内还是海外服务器
enum BackendRegion: String, Codable {
    case domestic
    case overseas
}

/// 媒体类型
enum MediaType: String, Codable {
    case video
    case image
    case live
}

/// 支持的平台
enum Platform: String, Codable, CaseIterable, Identifiable {
    case xiaohongshu = "xiaohongshu"
    case douyin = "douyin"
    case kuaishou = "kuaishou"
    case bilibili = "bilibili"
    case weibo = "weibo"
    case zhihu = "zhihu"
    case instagram = "instagram"
    case tiktok = "tiktok"
    case facebook = "facebook"
    case youtube = "youtube"
    case x = "x"
    case unknown = "unknown"

    var id: String { rawValue }

    /// 该平台由哪个后端节点服务（用于多后端路由）
    var backendRegion: BackendRegion {
        switch self {
        case .xiaohongshu, .douyin, .kuaishou, .bilibili, .weibo, .zhihu:
            return .domestic
        case .instagram, .tiktok, .youtube, .x, .facebook:
            return .overseas
        case .unknown:
            return .domestic
        }
    }
}

/// 一张实况图：静态帧 + 对应的动态视频
/// 小红书笔记里的「实况」就是这种成对结构，正好对应 iOS Live Photo 的两个文件
struct LivePhotoPair: Decodable, Hashable, Identifiable {
    var id: String { imageURL + videoURL }
    let imageURL: String
    let videoURL: String

    enum CodingKeys: String, CodingKey {
        case imageURL = "image_url"
        case videoURL = "video_url"
    }
}

/// 解析结果（对齐后端 /api/parse 返回的 JSON 字段）
struct ParseResult: Identifiable, Decodable {
    let id = UUID()
    let platform: Platform
    let type: MediaType
    let title: String
    let author: String?
    let videoURL: String?
    let coverURL: String?
    let duration: Double
    let images: [String]
    /// 实况图配对列表（仅小红书等支持实况的平台会有）
    let livePhotos: [LivePhotoPair]
    /// 下载直链时必须携带的请求头。
    /// B站等站点的 CDN 会校验 Referer，不带会直接 403。
    let headers: [String: String]

    enum CodingKeys: String, CodingKey {
        case platform
        case type
        case title
        case author
        case videoURL = "video_url"
        case coverURL = "cover_url"
        case duration
        case images
        case livePhotos = "live_photos"
        case headers
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        platform = try c.decodeIfPresent(Platform.self, forKey: .platform) ?? .unknown
        type = try c.decodeIfPresent(MediaType.self, forKey: .type) ?? .video
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        author = try c.decodeIfPresent(String.self, forKey: .author)
        videoURL = try c.decodeIfPresent(String.self, forKey: .videoURL)
        coverURL = try c.decodeIfPresent(String.self, forKey: .coverURL)
        duration = try c.decodeIfPresent(Double.self, forKey: .duration) ?? 0
        images = try c.decodeIfPresent([String].self, forKey: .images) ?? []
        livePhotos = try c.decodeIfPresent([LivePhotoPair].self, forKey: .livePhotos) ?? []
        headers = try c.decodeIfPresent([String: String].self, forKey: .headers) ?? [:]
    }
}
