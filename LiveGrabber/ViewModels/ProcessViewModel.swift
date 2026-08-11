import SwiftUI
import Combine
import Foundation

/// 转换流程状态管理（解析 → 下载 → Live Photo → 相册）
@MainActor
final class ProcessViewModel: ObservableObject {

    // MARK: - Published State

    @Published var state: ProcessState = .idle
    @Published var currentPhase: ConvertPhase?
    @Published var progress: Double = 0
    @Published var errorMessage: String = ""

    /// 解析完成后的结果（预览阶段展示封面/标题/作者，并供用户选实况图）
    @Published var parsedResult: ParseResult?
    /// 多张实况图时用户选中的那张
    @Published var selectedLiveIndex: Int = 0

    /// 视频编辑后回传的封面图（优先于内部抽帧）
    var coverImageURL: URL?

    private var failedStepIndex: Int = 0

    // MARK: - Step States

    var parseStepState: StepState { stepState(for: .parsing) }
    var downloadStepState: StepState { stepState(for: .downloading) }
    var convertStepState: StepState { stepState(for: .converting) }
    var saveStepState: StepState { stepState(for: .saving) }

    // MARK: - Services

    private let converter = LivePhotoConverter()
    private let photoLibrary = PhotoLibraryService()

    // MARK: - Process

    /// 入口：先只做解析，成功进入预览状态（展示封面/标题/作者、选实况图），
    /// 由用户点「转为实况图」触发真正的转换。本地视频则跳过解析直接转。
    func begin(link: String?, localVideoURL: URL?, appState: AppState) async {
        // 本地直转（用户已自行下载好视频）
        if let localURL = localVideoURL {
            await convertAndSave(videoURL: localURL, appState: appState,
                                 title: localURL.lastPathComponent, platform: .unknown, author: nil,
                                 coverImageURL: coverImageURL)
            return
        }

        guard let link = link, !link.isEmpty else {
            handleFailure(message: "缺少分享链接", step: .parsing)
            return
        }

        do {
            state = .parsing
            failedStepIndex = ProcessState.parsing.stepIndex
            progress = 0
            let result = try await LinkParserService.shared.parse(
                link: link,
                domesticBaseURL: appState.domesticBackendURL,
                overseasBaseURL: appState.overseasBackendURL
            )
            Logger.info("解析成功 platform=\(result.platform.rawValue) type=\(result.type.rawValue) live=\(result.livePhotos.count)")

            parsedResult = result
            selectedLiveIndex = 0
            state = .preview
        } catch let error as ParseError {
            handleFailure(message: error.errorDescription ?? "解析失败", step: .parsing)
        } catch {
            handleFailure(message: error.localizedDescription, step: .parsing)
        }
    }

    /// 网页解析自动捕获的远程视频直链：下载 → 转 Live Photo → 保存（跳过解析/预览）。
    /// 网页路径只给到视频直链，故走「抽中间帧」合成实况图。
    func beginRemoteVideo(urlString: String, referer: String?, appState: AppState) async {
        var headers: [String: String] = [:]
        if let referer = referer, !referer.isEmpty {
            headers["Referer"] = referer
        }
        do {
            state = .downloading
            failedStepIndex = ProcessState.downloading.stepIndex
            progress = 0
            let localURL = try await VideoDownloadService.shared.download(urlString, headers: headers)
            progress = 1.0
            await convertAndSave(videoURL: localURL, appState: appState, title: "视频", platform: .unknown, author: nil, coverImageURL: coverImageURL)
        } catch let error as DownloadError {
            handleFailure(message: error.errorDescription ?? "下载失败", step: .downloading)
        } catch let error as ConverterError {
            handleFailure(message: error.errorDescription ?? "转换失败", step: .converting)
        } catch let error as PhotoLibraryError {
            handleFailure(message: error.errorDescription ?? "保存失败", step: .saving)
        } catch {
            handleFailure(message: error.localizedDescription, step: state)
        }
    }

    /// 预览确认后：下载 → 转 Live Photo → 保存相册
    func startConvert(appState: AppState) async {
        guard let result = parsedResult else { return }

        do {
            let resources: LivePhotoResources
            let localVideo: URL

            if !result.livePhotos.isEmpty {
                // 实况图：平台同时给了原图和动态视频，直接配对，画质优于抽帧
                let idx = min(max(selectedLiveIndex, 0), result.livePhotos.count - 1)
                let pair = result.livePhotos[idx]
                state = .downloading
                failedStepIndex = ProcessState.downloading.stepIndex
                progress = 0
                let still = try await VideoDownloadService.shared.download(
                    pair.imageURL, headers: result.headers, fileExtension: "jpg")
                progress = 0.5
                localVideo = try await downloadMotion(pair.videoURL, headers: result.headers)
                progress = 1.0

                state = .converting
                failedStepIndex = ProcessState.converting.stepIndex
                progress = 0
                currentPhase = .extractingFrame
                resources = try await converter.pair(imageURL: still, videoURL: localVideo) { [weak self] phase, p in
                    Task { @MainActor in
                        self?.currentPhase = phase
                        self?.progress = p
                    }
                }
                try? FileManager.default.removeItem(at: still)
            } else {
                // 普通视频：下载后抽中间帧合成
                guard let videoURLString = result.videoURL, !videoURLString.isEmpty else {
                    throw ParseError.serverMessage("该内容无可下载视频（可能是纯图文笔记）")
                }
                state = .downloading
                failedStepIndex = ProcessState.downloading.stepIndex
                progress = 0
                localVideo = try await VideoDownloadService.shared.download(
                    videoURLString, headers: result.headers)

                state = .converting
                failedStepIndex = ProcessState.converting.stepIndex
                progress = 0
                currentPhase = .extractingFrame
                resources = try await converter.convert(videoURL: localVideo, coverImageURL: coverImageURL) { [weak self] phase, p in
                    Task { @MainActor in
                        self?.currentPhase = phase
                        self?.progress = p
                    }
                }
            }
            Logger.info("Live Photo 转换完成")

            // 保存相册
            state = .saving
            failedStepIndex = ProcessState.saving.stepIndex
            progress = 0
            try await photoLibrary.saveLivePhoto(imageURL: resources.imageURL, videoURL: resources.videoURL)
            progress = 1.0

            photoLibrary.cleanupLivePhotoFiles(resources: resources)
            try? FileManager.default.removeItem(at: localVideo)

            await finalizeLivePhoto(
                resources,
                appState: appState,
                title: result.title.isEmpty ? "视频" : result.title,
                platform: result.platform,
                author: result.author
            )

            state = .success
            Logger.info("全部流程完成")

        } catch let error as ParseError {
            handleFailure(message: error.errorDescription ?? "解析失败", step: state)
        } catch let error as DownloadError {
            handleFailure(message: error.errorDescription ?? "下载失败", step: state)
        } catch let error as ConverterError {
            handleFailure(message: error.errorDescription ?? "转换失败", step: state)
        } catch let error as PhotoLibraryError {
            handleFailure(message: error.errorDescription ?? "保存失败", step: state)
        } catch {
            handleFailure(message: error.localizedDescription, step: state)
        }
    }

    /// 小封装：下载动态视频（沿用统一下载服务）
    private func downloadMotion(_ urlString: String, headers: [String: String]) async throws -> URL {
        return try await VideoDownloadService.shared.download(urlString, headers: headers)
    }

    // MARK: - 本地直转

    private func convertAndSave(videoURL: URL, appState: AppState, title: String, platform: Platform, author: String?, coverImageURL: URL? = nil) async {
        do {
            state = .converting
            failedStepIndex = ProcessState.converting.stepIndex
            progress = 0
            currentPhase = .extractingFrame
            let resources = try await converter.convert(videoURL: videoURL, coverImageURL: coverImageURL) { [weak self] phase, p in
                Task { @MainActor in
                    self?.currentPhase = phase
                    self?.progress = p
                }
            }
            await finalizeLivePhoto(resources, appState: appState, title: title)
            try? FileManager.default.removeItem(at: videoURL)
        } catch let error as ConverterError {
            handleFailure(message: error.errorDescription ?? "转换失败", step: .converting)
        } catch let error as PhotoLibraryError {
            handleFailure(message: error.errorDescription ?? "保存失败", step: .saving)
        } catch {
            handleFailure(message: error.localizedDescription, step: state)
        }
    }

    /// 把转换好的 Live Photo 资源对写入相册、清理临时文件、记历史（含本地缩略图）、置成功
    private func finalizeLivePhoto(_ resources: LivePhotoResources, appState: AppState, title: String, platform: Platform = .unknown, author: String? = nil) async {
        do {
            // 先用本地实况图静帧生成缩略图（必须在清理临时文件之前）
            let cover = ThumbnailStore.thumbnailURL(fromImageAt: resources.imageURL)

            state = .saving
            failedStepIndex = ProcessState.saving.stepIndex
            progress = 0
            try await photoLibrary.saveLivePhoto(imageURL: resources.imageURL, videoURL: resources.videoURL)
            progress = 1.0

            photoLibrary.cleanupLivePhotoFiles(resources: resources)

            appState.addHistory(HistoryItem(platform: platform, title: title, author: author, coverURL: cover))

            state = .success
            AnalyticsService.shared.track("convert_live_photo", payload: [
                "platform": platform.rawValue,
                "title": title
            ])
            Logger.info("Live Photo 保存完成")
        } catch let error as PhotoLibraryError {
            handleFailure(message: error.errorDescription ?? "保存失败", step: .saving)
        } catch {
            handleFailure(message: error.localizedDescription, step: .saving)
        }
    }

    // MARK: - Error Handling

    private func handleFailure(message: String, step: ProcessState) {
        errorMessage = message
        failedStepIndex = step.stepIndex
        state = .error
        Logger.error("处理失败 [\(step.title)]: \(message)")
    }

    // MARK: - Step State Logic

    private func stepState(for target: ProcessState) -> StepState {
        let targetIdx = target.stepIndex

        // 预览阶段：解析已完成，下载/转换/保存尚未开始
        if state == .preview {
            return target == .parsing ? .done : .pending
        }

        if state == .success {
            return .done
        }

        if state == .error {
            if failedStepIndex > targetIdx {
                return .done
            } else if failedStepIndex == targetIdx {
                return .active
            } else {
                return .pending
            }
        }

        let currentIdx = state.stepIndex
        if currentIdx > targetIdx {
            return .done
        } else if currentIdx == targetIdx {
            return .active
        } else {
            return .pending
        }
    }
}
