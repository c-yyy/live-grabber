import SwiftUI

// MARK: - Hard Shadow Modifier

/// 硬阴影修饰器 - 纯黑色偏移，无模糊
struct HardShadow: ViewModifier {
    var offset: CGFloat = 4
    var color: Color = .black

    func body(content: Content) -> some View {
        content
            .background(
                Rectangle()
                    .fill(color)
                    .offset(x: offset, y: offset)
            )
            .padding(.trailing, offset)
            .padding(.bottom, offset)
    }
}

// MARK: - Brutal Border Modifier

/// 粗黑边框修饰器
struct BrutalBorder: ViewModifier {
    var width: CGFloat = 3
    var color: Color = .black

    func body(content: Content) -> some View {
        content
            .overlay(
                Rectangle()
                    .stroke(color, lineWidth: width)
            )
    }
}

// MARK: - Brutalist Card Modifier

/// 新粗野主义卡片样式 - 白色背景 + 黑色粗边框 + 硬阴影
struct BrutalistCardModifier: ViewModifier {
    var backgroundColor: Color = .white
    var borderColor: Color = .black
    var borderWidth: CGFloat = 3
    var shadowOffset: CGFloat = 4

    func body(content: Content) -> some View {
        content
            .background(backgroundColor)
            .overlay(
                Rectangle()
                    .stroke(borderColor, lineWidth: borderWidth)
            )
            .background(
                Rectangle()
                    .fill(.black)
                    .offset(x: shadowOffset, y: shadowOffset)
            )
            .padding(.trailing, shadowOffset)
            .padding(.bottom, shadowOffset)
    }
}

// MARK: - View Extensions

extension View {
    /// 应用新粗野主义卡片样式
    func brutalistCard(
        bg: Color = .white,
        border: CGFloat = 3,
        shadow: CGFloat = 4
    ) -> some View {
        modifier(BrutalistCardModifier(
            backgroundColor: bg,
            borderWidth: border,
            shadowOffset: shadow
        ))
    }

    /// 应用硬阴影
    func hardShadow(offset: CGFloat = 4, color: Color = .black) -> some View {
        modifier(HardShadow(offset: offset, color: color))
    }

    /// 应用粗黑边框
    func brutalBorder(width: CGFloat = 3, color: Color = .black) -> some View {
        modifier(BrutalBorder(width: width, color: color))
    }
}
