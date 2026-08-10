import SwiftUI

// MARK: - Color Extension

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: 1.0
        )
    }
}

// MARK: - Brutalist Colors

enum BrutalistColors {
    // 主色调 - 大胆撞色
    static let yellow    = Color(hex: 0xFFD93D)   // 主背景色 / 高亮
    static let pink      = Color(hex: 0xFF6B9D)   // 强调色 / 按钮
    static let blue      = Color(hex: 0x4D9FFF)   // 次要背景
    static let green     = Color(hex: 0x6BCB77)   // 成功色
    static let red       = Color(hex: 0xFF5757)   // 错误色
    static let purple    = Color(hex: 0xB388FF)   // 辅助色

    // 中性色
    static let black     = Color(hex: 0x000000)   // 边框 / 文字
    static let white     = Color(hex: 0xFFFFFF)   // 卡片背景
    static let gray      = Color(hex: 0x666666)   // 次要文字
    static let lightGray = Color(hex: 0x999999)   // 占位文字
    static let offWhite  = Color(hex: 0xF5F5F0)   // 页面背景
}

// MARK: - Brutalist Dimensions

enum BrutalistDimensions {
    // 边框
    static let borderWidth: CGFloat      = 3      // 标准边框 3px
    static let borderWidthThick: CGFloat = 4      // 粗边框 4px (容器)
    static let borderWidthThin: CGFloat  = 2      // 细边框 2px (小元素)

    // 硬阴影 - 偏移量，无模糊
    static let shadowSmall: (x: CGFloat, y: CGFloat)  = (4, 4)
    static let shadowMedium: (x: CGFloat, y: CGFloat) = (6, 6)
    static let shadowLarge: (x: CGFloat, y: CGFloat)  = (8, 8)

    // 圆角 - 新粗野主义通常直角或极小圆角
    static let cornerRadius: CGFloat = 0   // 直角
    static let cornerRadiusSm: CGFloat = 4 // 小圆角（部分元素）

    // 间距
    static let padding: CGFloat      = 16
    static let paddingSmall: CGFloat = 8
    static let paddingLarge: CGFloat = 24
}

// MARK: - Brutalist Typography

enum BrutalistTypography {
    // 字体大小
    static let title: CGFloat    = 28   // 大标题
    static let heading: CGFloat  = 22   // 标题
    static let body: CGFloat     = 14   // 正文
    static let caption: CGFloat  = 11   // 说明文字
    static let micro: CGFloat    = 10   // 微小文字

    // 便捷字体构造器
    static func font(_ size: CGFloat, _ weight: Font.Weight = .heavy) -> Font {
        .system(size: size, weight: weight)
    }
}
