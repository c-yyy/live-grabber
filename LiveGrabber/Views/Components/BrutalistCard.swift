import SwiftUI

/// 新粗野主义卡片组件
struct BrutalistCard<Content: View>: View {
    var backgroundColor: Color = .white
    var borderColor: Color = .black
    var borderWidth: CGFloat = 3
    var shadowOffset: CGFloat = 4
    let content: () -> Content

    var body: some View {
        content()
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

/// 步骤行
struct StepRow: View {
    let title: String
    let state: StepState
    var progress: Double = 0

    var body: some View {
        let isActive = state == .active
        HStack(spacing: 8) {
            // 状态指示器
            ZStack {
                Circle()
                    .fill(state == .done ? BrutalistColors.green : .white)
                    .frame(width: 20, height: 20)
                    .overlay(Circle().stroke(.black, lineWidth: 2))
                if state == .done {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .black))
                        .foregroundColor(.black)
                } else if state == .active {
                    ProgressView()
                        .scaleEffect(0.5)
                }
            }

            Text(title)
                .font(.system(size: 12, weight: .black))
                .foregroundColor(.black)
                .strikethrough(state == .done, color: .black)
                .opacity(state == .pending ? 0.4 : 1.0)

            Spacer()
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isActive ? BrutalistColors.yellow : .clear)
        .overlay(
            isActive ? Rectangle().stroke(.black, lineWidth: 3) : Rectangle().stroke(.clear, lineWidth: 0)
        )
        .background(
            Rectangle()
                .fill(isActive ? .black : .clear)
                .offset(x: isActive ? 3 : 0, y: isActive ? 3 : 0)
        )
        .padding(.trailing, isActive ? 3 : 0)
        .padding(.bottom, isActive ? 3 : 0)
        .overlay(alignment: .bottom) {
            if isActive && progress > 0 {
                BrutalistProgress(progress: progress, color: BrutalistColors.pink)
                    .padding(.horizontal, 8)
                    .padding(.bottom, 2)
            }
        }
    }
}

/// 平台展示芯片（纯展示，自动识别高亮，不可手动切换）
struct PlatformChip: View {
    let platform: Platform
    let isDetected: Bool

    var body: some View {
        VStack(spacing: 4) {
            ZStack {
                Rectangle()
                    .fill(isDetected ? platform.color : .white)
                    .frame(width: 44, height: 44)
                    .overlay(Rectangle().stroke(.black, lineWidth: 2))

                PlatformIcon(platform: platform, size: 28)
            }
            .overlay(alignment: .topTrailing) {
                if isDetected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 8, weight: .black))
                        .foregroundColor(.white)
                        .frame(width: 14, height: 14)
                        .background(BrutalistColors.green)
                        .overlay(Rectangle().stroke(.black, lineWidth: 1.5))
                        .offset(x: 5, y: -5)
                }
            }
            .background(Rectangle().fill(.black).offset(x: 3, y: 3))
            .padding(.trailing, 3)
            .padding(.bottom, 3)

            Text(platform.shortName)
                .font(.system(size: 9, weight: .black))
                .foregroundColor(isDetected ? .black : BrutalistColors.gray)
        }
    }
}

// MARK: - Platform 展示扩展

extension Platform {
    /// 平台图标资源名（矢量 SVG，置于 Assets.xcassets）。无对应图标的平台返回 nil，调用方回退到 SF Symbol。
    var iconAssetName: String? {
        switch self {
        case .xiaohongshu: return "platform_xiaohongshu"
        case .douyin:      return "platform_douyin"
        case .kuaishou:    return "platform_kuaishou"
        case .bilibili:    return "platform_bilibili"
        case .weibo:       return "platform_weibo"
        case .zhihu:       return "platform_zhihu"
        case .instagram:   return "platform_instagram"
        case .tiktok:      return "platform_tiktok"
        case .facebook:    return "platform_facebook"
        case .youtube, .x, .unknown: return nil
        }
    }

    /// 平台图标（真实存在的 SF Symbol）——仅作无矢量图标时的回退
    var glyph: String {
        switch self {
        case .xiaohongshu: return "book.fill"
        case .douyin:      return "music.note"
        case .kuaishou:    return "play.rectangle.fill"
        case .bilibili:    return "tv.fill"
        case .weibo:       return "waveform"
        case .zhihu:       return "character.book.closed"
        case .instagram:   return "instagram"
        case .tiktok:      return "music.note"
        case .facebook:    return "f.square"
        case .youtube:     return "play.rectangle.fill"
        case .x:           return "xmark"
        case .unknown:     return "link"
        }
    }

    /// 品牌色
    var color: Color {
        switch self {
        case .xiaohongshu: return BrutalistColors.pink
        case .douyin:      return BrutalistColors.blue
        case .kuaishou:    return BrutalistColors.purple
        case .bilibili:    return BrutalistColors.blue
        case .weibo:       return BrutalistColors.red
        case .zhihu:       return BrutalistColors.blue
        case .instagram:   return BrutalistColors.purple
        case .tiktok:      return BrutalistColors.blue
        case .facebook:    return BrutalistColors.blue
        case .youtube:     return BrutalistColors.red
        case .x:           return BrutalistColors.black
        case .unknown:     return BrutalistColors.gray
        }
    }

    /// 简称（用于图标下方）
    var shortName: String {
        switch self {
        case .xiaohongshu: return "小红书"
        case .douyin:      return "抖音"
        case .kuaishou:    return "快手"
        case .bilibili:    return "B站"
        case .weibo:       return "微博"
        case .zhihu:       return "知乎"
        case .instagram:   return "INS"
        case .tiktok:      return "TikTok"
        case .facebook:    return "Facebook"
        case .youtube:     return "油管"
        case .x:           return "X"
        case .unknown:     return "未知"
        }
    }
}

/// 平台图标：优先使用提供的矢量 SVG 图标，缺失时回退到 SF Symbol。
struct PlatformIcon: View {
    let platform: Platform
    var size: CGFloat = 24
    var monochrome: Bool = false

    var body: some View {
        if let asset = platform.iconAssetName {
            Image(asset)
                .resizable()
                .renderingMode(monochrome ? .template : .original)
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size, height: size)
                .foregroundColor(monochrome ? .black : nil)
        } else {
            Image(systemName: platform.glyph)
                .font(.system(size: size * 0.82, weight: .black))
                .foregroundColor(.black)
        }
    }
}
