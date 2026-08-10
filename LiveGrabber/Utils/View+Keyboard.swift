import SwiftUI
import UIKit

extension View {
    /// 收回当前第一响应者（键盘）
    func hideKeyboard() {
        UIApplication.shared.sendAction(
            #selector(UIResponder.resignFirstResponder),
            to: nil,
            from: nil,
            for: nil
        )
    }

    /// 在键盘工具栏右侧加一个「完成」按钮，保证输入时随时可收起键盘
    func keyboardDoneToolbar() -> some View {
        self.toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("完成") { hideKeyboard() }
                    .font(.system(size: 14, weight: .black))
            }
        }
    }
}
