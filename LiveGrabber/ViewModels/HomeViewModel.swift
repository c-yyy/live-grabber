import SwiftUI
import Combine
import Foundation

/// 首页状态管理
final class HomeViewModel: ObservableObject {

    /// 已选中的本地视频文件（直接转 Live Photo）
    @Published var selectedVideoURL: URL?

    /// 是否展示「从相册选择」面板
    @Published var showPhotoPicker: Bool = false
    /// 是否展示「从文件选择」面板
    @Published var showFilePicker: Bool = false

    /// 进入转换流程
    @Published var showProcess: Bool = false
    @Published var processLink: String?
    @Published var processLocalURL: URL?

    /// 是否展示「网页解析」全屏流程（内嵌 dy.kukutool.com）
    @Published var showWebView: Bool = false
    /// 打开网页解析时预填的链接（用户在首页输入框已粘贴）
    @Published var prefillLink: String?

    /// 链接输入框文本
    @Published var linkText: String = ""
    /// 识别出的平台
    @Published var detectedPlatform: Platform?
    /// 是否支持该平台
    @Published var isSupported: Bool = false

    @Published var showError: Bool = false
    @Published var errorMessage: String = ""

    /// 当前链接是否可解析
    var canParse: Bool {
        guard let p = detectedPlatform else { return false }
        return p != .unknown
    }

    /// 输入框变化时重新识别平台
    func onLinkChanged() {
        if let link = URLMatcher.detectLink(in: linkText) {
            let p = URLMatcher.detectPlatform(link)
            detectedPlatform = p
            isSupported = (p != .unknown)
        } else {
            detectedPlatform = nil
            isSupported = false
        }
    }

    /// 触发解析流程（旧后端模式，保留备用）
    func startParse() {
        guard canParse else { return }
        processLink = linkText
        showProcess = true
    }

    /// 打开「网页解析」全屏流程（推荐路径）
    func openWebView() {
        let trimmed = linkText.trimmingCharacters(in: .whitespacesAndNewlines)
        prefillLink = trimmed.isEmpty ? nil : trimmed
        showWebView = true
    }

    /// 处理选中的本地视频
    func handlePickedVideo(_ url: URL) {
        showPhotoPicker = false
        showFilePicker = false
        processLocalURL = url
        showProcess = true
    }

    /// 取消选择
    func handlePickCancel() {
        showPhotoPicker = false
        showFilePicker = false
    }

    /// 显示错误
    func showError(_ message: String) {
        errorMessage = message
        showError = true
    }
}
