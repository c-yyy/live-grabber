import Foundation

/// 版权声明条款。硬编码中英文两版，按 App 语言取值。
/// 侧重：用户责任、平台条款遵守、版权法律、免责声明。
struct CopyrightItem {
    let title: String
    let paragraphs: [String]
}

enum CopyrightDisclaimer {
    /// 声明最后更新日期
    static let lastUpdated = "2026-08-13"

    static func items(language: String) -> [CopyrightItem] {
        if language.hasPrefix("en") { return english }
        return chinese
    }

    // MARK: - 简体中文

    private static let chinese: [CopyrightItem] = [
        CopyrightItem(title: "一、声明", paragraphs: [
            "Live Grabber（以下简称「本应用」）是一款本地视频处理工具，核心功能是将视频转换为 iPhone 原生 Live Photo（实况照片）。本应用不托管、不存储、不分发任何第三方音视频内容。",
            "本应用与抖音、小红书、B站、快手等任何第三方平台均无隶属、合作或代理关系。App 内显示的平台名称仅为事实性标识，不代表该平台的 endorsement 或授权。"
        ]),
        CopyrightItem(title: "二、用户责任", paragraphs: [
            "用户在使用本应用时，应遵守中华人民共和国相关法律法规，包括但不限于《著作权法》《信息网络传播权保护条例》以及各内容平台的服务条款。",
            "用户应仅对本有权使用的内容进行转换操作。用户自行承担因下载、转换、使用第三方内容而产生的全部法律责任。",
            "本应用不鼓励、不支持任何侵犯他人著作权或违反平台规则的行为。"
        ]),
        CopyrightItem(title: "三、版权与知识产权", paragraphs: [
            "本应用仅提供技术工具功能（视频格式转换、Live Photo 合成），不对任何第三方内容的版权归属进行审查或担保。",
            "如权利人认为本应用的功能被用于侵犯其合法权益，可通过邮箱 cy_rs7@163.com 联系我们，我们将在合理期限内配合处理。"
        ]),
        CopyrightItem(title: "四、免责", paragraphs: [
            "本应用「按现状」提供，开发者不对 App 的可用性、准确性、完整性作任何明示或暗示的保证。",
            "在法律允许的最大范围内，开发者不对因使用本应用而产生的任何直接或间接损失承担责任。",
            "本声明的最终解释权归开发者所有。"
        ])
    ]

    // MARK: - English

    private static let english: [CopyrightItem] = [
        CopyrightItem(title: "1. Statement", paragraphs: [
            "Live Grabber (the \"App\") is a local video processing tool whose core function is converting videos into native iPhone Live Photos. The App does not host, store, or distribute any third-party audio or video content.",
            "The App is not affiliated with, partnered with, or endorsed by any third-party platform such as Douyin, Xiaohongshu, Bilibili, or Kuaishou. Platform names shown within the App are factual labels only and do not imply endorsement or authorization."
        ]),
        CopyrightItem(title: "2. User Responsibility", paragraphs: [
            "When using this App, users must comply with all applicable laws and regulations, including but not limited to copyright laws and the terms of service of each content platform.",
            "Users should only convert content that they have the right to use. Users bear all legal responsibility arising from downloading, converting, or using third-party content.",
            "The App does not encourage or support any act of copyright infringement or violation of platform rules."
        ]),
        CopyrightItem(title: "3. Copyright & Intellectual Property", paragraphs: [
            "This App provides only a technical tool (video format conversion, Live Photo composition) and does not review or warrant the copyright ownership of any third-party content.",
            "If a rights holder believes that the App's functionality is being used to infringe upon their lawful rights, they may contact us at cy_rs7@163.com, and we will cooperate in processing within a reasonable period."
        ]),
        CopyrightItem(title: "4. Disclaimer", paragraphs: [
            "The App is provided \"as is,\" and the developer makes no express or implied warranties regarding its availability, accuracy, or completeness.",
            "To the maximum extent permitted by law, the developer shall not be liable for any direct or indirect damages arising from the use of this App.",
            "The developer reserves the right of final interpretation of this disclaimer."
        ])
    ]
}
