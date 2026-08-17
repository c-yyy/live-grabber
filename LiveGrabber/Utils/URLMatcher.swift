import Foundation

/// 链接识别与平台判定（支持「文本 + 链接 + 文本」混合粘贴）
struct URLMatcher {

    /// 从混合文本中提取第一个看起来像链接的子串
    static func detectLink(in text: String) -> String? {
        let patterns: [String] = [
            // 小红书短链（含 xhslink.cn 与缺协议头）
            "(?:https?://)?(?:[A-Za-z0-9-]+\\.)?xhslink\\.(?:com|cn)/[A-Za-z0-9/_?=&%().-]+",
            // 小红书长链
            "https?://(?:www\\.)?xiaohongshu\\.com/(?:explore|discovery)/item/[a-f0-9]+",
            // 抖音
            "https?://v\\.douyin\\.com/[A-Za-z0-9/]+",
            "https?://(?:www\\.)?douyin\\.com/[A-Za-z0-9/_?=&%-]+",
            // 快手
            "https?://(?:www\\.)?kuaishou\\.com/[A-Za-z0-9/_?=&%-]+",
            "https?://(?:v\\.)?kuaishou\\.com/[A-Za-z0-9/]+",
            // B站
            "https?://(?:www\\.)?bilibili\\.com/[A-Za-z0-9/_?=&%-]+",
            "https?://(?:www\\.)?b23\\.tv/[A-Za-z0-9/_?=&%-]+",
            // 微博
            "https?://(?:www\\.)?(?:weibo\\.com|weibo\\.cn|t\\.cn)/[A-Za-z0-9/_?=&%-]+",
            // 知乎
            "https?://(?:www\\.)?zhihu\\.com/[A-Za-z0-9/_?=&%-]+",
            // Facebook
            "https?://(?:www\\.)?facebook\\.com/[A-Za-z0-9/_?=&%-]+",
            // TikTok
            "https?://(?:vt\\.)?tiktok\\.com/[A-Za-z0-9/]+",
            "https?://(?:www\\.)?tiktok\\.com/[A-Za-z0-9/_?=&%-]+",
            // Instagram
            "https?://(?:www\\.)?instagram\\.com/[A-Za-z0-9/_?=&%-]+",
            // YouTube
            "https?://(?:www\\.)?youtube\\.com/[A-Za-z0-9/_?=&%-]+",
            "https?://youtu\\.be/[A-Za-z0-9_-]+",
            // X / Twitter
            "https?://(?:www\\.)?x\\.com/[A-Za-z0-9/_?=&%-]+",
            "https?://(?:www\\.)?twitter\\.com/[A-Za-z0-9/_?=&%-]+",
            // 兜底：任意 http(s) 链接
            "https?://[A-Za-z0-9.-]+\\.[A-Za-z]{2,}/[A-Za-z0-9/_?=&%().-]+"
        ]
        for p in patterns {
            if let m = extract(pattern: p, from: text) {
                return m
            }
        }
        return nil
    }

    /// 判断链接属于哪个平台
    static func detectPlatform(_ url: String) -> Platform {
        let u = url.lowercased()
        if u.contains("xiaohongshu.com") || u.contains("xhslink.com") || u.contains("xhslink.cn") {
            return .xiaohongshu
        }
        if u.contains("douyin.com") || u.contains("v.douyin.com") || u.contains("iesdouyin.com") {
            return .douyin
        }
        if u.contains("kuaishou.com") || u.contains("v.kuaishou.com") || u.contains("gifshow.com") {
            return .kuaishou
        }
        if u.contains("bilibili.com") || u.contains("b23.tv") || u.contains("bili.tv") {
            return .bilibili
        }
        if u.contains("weibo.com") || u.contains("weibo.cn") || u.contains("t.cn") {
            return .weibo
        }
        if u.contains("zhihu.com") {
            return .zhihu
        }
        if u.contains("instagram.com") {
            return .instagram
        }
        if u.contains("tiktok.com") || u.contains("vt.tiktok.com") {
            return .tiktok
        }
        if u.contains("youtube.com") || u.contains("youtu.be") {
            return .youtube
        }
        if u.contains("x.com") || u.contains("twitter.com") {
            return .x
        }
        return .unknown
    }

    // MARK: - Private

    private static func extract(pattern: String, from text: String) -> String? {
        guard let rx = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return nil
        }
        let range = NSRange(text.startIndex..., in: text)
        guard let m = rx.firstMatch(in: text, range: range) else { return nil }
        return (text as NSString).substring(with: m.range)
    }
}
