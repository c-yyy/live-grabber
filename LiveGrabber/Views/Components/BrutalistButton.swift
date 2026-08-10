import SwiftUI

/// 新粗野主义按钮组件
struct BrutalistButton: View {
    let title: String
    let backgroundColor: Color
    var isEnabled: Bool = true
    var isLoading: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: {
            if isEnabled && !isLoading {
                action()
            }
        }) {
            HStack(spacing: 8) {
                if isLoading {
                    ProgressView()
                        .scaleEffect(0.8)
                        .tint(.black)
                }
                Text(title)
                    .font(.system(size: 16, weight: .black))
                    .foregroundColor(.black)
                    .tracking(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .background(isEnabled ? backgroundColor : BrutalistColors.lightGray)
            .overlay(
                Rectangle()
                    .stroke(.black, lineWidth: 3)
            )
            .background(
                Rectangle()
                    .fill(.black)
                    .offset(x: 4, y: 4)
            )
            .padding(.trailing, 4)
            .padding(.bottom, 4)
        }
        .disabled(!isEnabled || isLoading)
        .animation(.easeInOut(duration: 0.15), value: isLoading)
    }
}
