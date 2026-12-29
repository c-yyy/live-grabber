import SwiftUI
import Combine
import Foundation
import UIKit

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
    /// 视频编辑（截取 + 选封面）后回传的封面图
    @Published var processCoverURL: URL?

    /// 视频编辑器的呈现状态（选完本地视频先编辑再转）
    @Published var showEditor: Bool = false
    @Published var editorLocalURL: URL?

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

    /// 是否弹出「粘贴剪贴板」询问
    @Published var showClipboardPrompt: Bool = false
    /// 待粘贴的剪贴板内容（用户同意后才写入输入框）
    private var pendingClipboard: String?
    /// 本次启动是否已检查过剪贴板（避免反复打扰）
    private var clipboardChecked = false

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
        guard !trimmed.isEmpty else {
            showError("请先粘贴分享链接")
            return
        }
        // 防止把解析站自己的网址（或其他非内容链接）喂进解析流程：
        // 解析站拿到自己的网址必然解析不出媒体，表现为「解析失败」且无任何提示。
        if trimmed.lowercased().contains("kukutool") {
            showError("这是解析工具的网址，请粘贴小红书 / 抖音 / B站等内容分享链接")
            return
        }
        prefillLink = trimmed
        showWebView = true
    }

    /// 从「最近记录」点击某条带链接的记录：把链接回填并重新解析查看
    func reparse(_ link: String) {
        linkText = link
        openWebView()
    }

    /// 处理选中的本地视频：先进入编辑（截取 + 选封面），再转 Live Photo
    func handlePickedVideo(_ url: URL) {
        showPhotoPicker = false
        showFilePicker = false
        editorLocalURL = url
        showEditor = true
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

    /// 首页出现时询问是否读取剪贴板：仅当输入框为空且本次启动尚未询问过。
    func checkClipboardOnAppear() {
        guard !clipboardChecked else { return }
        clipboardChecked = true
        guard linkText.isEmpty else { return }

        let pb = UIPasteboard.general
        let candidate = pb.strings?.first ?? pb.string
        guard let raw = candidate,
              !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

        pendingClipboard = raw
        showClipboardPrompt = true
    }

    /// 用户同意：把剪贴板第一条粘贴到输入框并重新识别平台
    func applyClipboard() {
        defer { pendingClipboard = nil; showClipboardPrompt = false }
        guard let raw = pendingClipboard else { return }
        linkText = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        onLinkChanged()
    }

    /// 用户忽略
    func dismissClipboard() {
        pendingClipboard = nil
        showClipboardPrompt = false
    }
}
