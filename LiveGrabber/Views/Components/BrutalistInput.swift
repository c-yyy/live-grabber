import SwiftUI

/// 新粗野主义输入框组件
struct BrutalistInput: View {
    let placeholder: String
    @Binding var text: String
    var keyboardType: UIKeyboardType = .default
    var onSubmit: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField(placeholder, text: $text, axis: .vertical)
                .font(.system(size: 14, weight: .medium))
                .foregroundColor(.black)
                .keyboardType(keyboardType)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .lineLimit(1...4)
                .padding(.bottom, 4)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(.black)
                        .frame(height: 2)
                }
                .onSubmit {
                    onSubmit?()
                }
        }
    }
}

/// 新粗野主义多行文本编辑器
struct BrutalistTextEditor: View {
    let placeholder: String
    @Binding var text: String

    var body: some View {
        ZStack(alignment: .topLeading) {
            if text.isEmpty {
                Text(placeholder)
                    .font(.system(size: 12))
                    .foregroundColor(BrutalistColors.lightGray)
                    .padding(.top, 8)
                    .padding(.leading, 4)
            }
            TextEditor(text: $text)
                .font(.system(size: 12))
                .foregroundColor(.black)
                .scrollContentBackground(.hidden)
                .background(.clear)
        }
        .frame(height: 80)
        .overlay(Rectangle().stroke(.black, lineWidth: 3))
    }
}
