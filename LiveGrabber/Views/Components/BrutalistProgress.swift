import SwiftUI

/// 新粗野主义进度条组件
struct BrutalistProgress: View {
    let progress: Double   // 0.0 ~ 1.0
    var color: Color = BrutalistColors.pink
    var height: CGFloat = 14

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                // 背景轨道
                Rectangle()
                    .fill(.white)
                    .overlay(
                        Rectangle()
                            .stroke(.black, lineWidth: 2)
                    )

                // 进度填充
                Rectangle()
                    .fill(color)
                    .frame(width: max(0, geo.size.width * progress))
                    .overlay(
                        Rectangle()
                            .stroke(.black, lineWidth: 2)
                    )
            }
        }
        .frame(height: height)
    }
}

/// 圆形进度指示器（新粗野主义风格）
struct BrutalistCircleProgress: View {
    let progress: Double
    var size: CGFloat = 80
    var color: Color = BrutalistColors.yellow

    var body: some View {
        ZStack {
            // 背景
            Circle()
                .fill(.white)
                .overlay(Circle().stroke(.black, lineWidth: 4))

            // 进度
            Circle()
                .trim(from: 0, to: progress)
                .stroke(color, style: StrokeStyle(lineWidth: 8, lineCap: .butt))
                .rotationEffect(.degrees(-90))
                .frame(width: size - 12, height: size - 12)

            // 百分比文字
            Text("\(Int(progress * 100))%")
                .font(.system(size: 14, weight: .black))
                .foregroundColor(.black)
        }
        .frame(width: size, height: size)
    }
}
