import SwiftUI

struct ProcessView: View {
    @StateObject private var viewModel = ProcessViewModel()
    let link: String?
    let localVideoURL: URL?
    var remoteVideoURL: String? = nil
    var remoteReferer: String? = nil
    /// 视频编辑后回传的封面图（优先于内部抽帧）
    var coverImageURL: URL? = nil
    /// 预解析结果（小红书经自建后端解析后直接注入，跳过 begin 重新解析）
    var parsedResult: ParseResult? = nil
    @EnvironmentObject var appState: AppState
    @Environment(\.dismiss) var dismiss

    var body: some View {
        ZStack {
            BrutalistColors.blue.ignoresSafeArea()

            VStack(spacing: 0) {
                headerSection

                if viewModel.state == .preview, let result = viewModel.parsedResult {
                    previewCard(result)
                }

                stepsSection

                Spacer()

                if viewModel.state == .error {
                    errorSection
                }

                if viewModel.state == .success {
                    successSection
                }

                if viewModel.state != .success && viewModel.state != .error {
                    if viewModel.state == .preview {
                        convertButtonSection
                    } else {
                        bottomProgressSection
                    }
                }
            }
        }
        .navigationBarBackButtonHidden(viewModel.state == .success)
        .toolbar {
            if viewModel.state != .success {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(action: { dismiss() }) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 16, weight: .black))
                            .foregroundColor(.black)
                    }
                }
            }
        }
        .task {
            viewModel.coverImageURL = coverImageURL
            if let pre = parsedResult {
                // 小红书：直接注入后端解析结果，进入预览态（实况图选择 / 转 Live Photo）
                viewModel.parsedResult = pre
                viewModel.selectedLiveIndex = 0
                viewModel.state = .preview
            } else if let remote = remoteVideoURL, !remote.isEmpty {
                await viewModel.beginRemoteVideo(urlString: remote, referer: remoteReferer, appState: appState)
            } else {
                await viewModel.begin(link: link, localVideoURL: localVideoURL, appState: appState)
            }
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("转换中")
                    .font(.system(size: 11, weight: .black))
                    .tracking(1)
                    .foregroundColor(.black)
                Text("·")
                    .font(.system(size: 11, weight: .black))
                    .foregroundColor(.black)
                Text("Live Photo")
                    .font(.system(size: 11, weight: .black))
                    .foregroundColor(.black)
            }
            Text("正在转换")
                .font(.system(size: 24, weight: .black))
                .foregroundColor(.black)
            Text("Live Photo")
                .font(.system(size: 24, weight: .black))
                .foregroundColor(.black)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 20)
    }

    // MARK: - Steps

    private var stepsSection: some View {
        VStack(spacing: 6) {
            StepRow(title: "解析链接", state: viewModel.parseStepState)
            StepRow(title: "下载视频", state: viewModel.downloadStepState)
            StepRow(
                title: viewModel.currentPhase?.rawValue ?? "转换 Live Photo",
                state: viewModel.convertStepState,
                progress: viewModel.state == .converting ? viewModel.progress : 0
            )
            StepRow(title: "保存到相册", state: viewModel.saveStepState)
        }
        .padding(.horizontal, 20)
        .padding(.top, 20)
    }

    // MARK: - 预览卡片（解析结果展示封面 / 标题 / 作者，并选实况图）

    private func previewCard(_ result: ParseResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                coverThumbnail(result.coverURL)
                    .frame(width: 100, height: 100)

                VStack(alignment: .leading, spacing: 6) {
                    PlatformChip(platform: result.platform, isDetected: true)
                    Text(result.title.isEmpty ? "无标题" : result.title)
                        .font(.system(size: 14, weight: .black))
                        .foregroundColor(.black)
                        .lineLimit(3)
                    if let author = result.author, !author.isEmpty {
                        Text("@\(author)")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(BrutalistColors.lightGray)
                    }
                    Text(mediaTypeLabel(result))
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(.black)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(BrutalistColors.yellow)
                        .overlay(Rectangle().stroke(.black, lineWidth: 2))
                }
                Spacer()
            }

            if result.livePhotos.count > 1 {
                Text("有多张实况图，选一张转换")
                    .font(.system(size: 11, weight: .black))
                    .foregroundColor(.black)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Array(result.livePhotos.enumerated()), id: \.element.id) { idx, pair in
                            Button {
                                viewModel.selectedLiveIndex = idx
                            } label: {
                                coverThumbnail(pair.imageURL)
                                    .frame(width: 64, height: 64)
                                    .overlay(Rectangle().stroke(
                                        viewModel.selectedLiveIndex == idx ? BrutalistColors.pink : .black,
                                        lineWidth: viewModel.selectedLiveIndex == idx ? 4 : 2))
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(16)
        .background(.white)
        .overlay(Rectangle().stroke(.black, lineWidth: 3))
        .background(Rectangle().fill(.black).offset(x: 4, y: 4))
        .padding(.trailing, 4)
        .padding(.bottom, 4)
        .padding(.horizontal, 20)
    }

    private func coverThumbnail(_ urlString: String?) -> some View {
        Group {
            if let urlString = urlString, let url = URL(string: urlString) {
                AsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        Rectangle().fill(BrutalistColors.offWhite)
                    }
                }
            } else {
                Rectangle().fill(BrutalistColors.offWhite)
            }
        }
        .overlay(Rectangle().stroke(.black, lineWidth: 2))
        .clipped()
    }

    private func mediaTypeLabel(_ result: ParseResult) -> String {
        switch result.type {
        case .live:
            return result.livePhotos.count > 1 ? "实况图 · \(result.livePhotos.count) 张" : "实况图"
        case .video:
            return "视频"
        case .image:
            return "图文笔记"
        }
    }

    // MARK: - 转换按钮（预览确认后触发）

    private var convertButtonSection: some View {
        VStack(spacing: 12) {
            if let result = viewModel.parsedResult,
               (!result.livePhotos.isEmpty || result.videoURL?.isEmpty == false) {
                BrutalistButton(title: "转为实况图", backgroundColor: BrutalistColors.green) {
                    Task { await viewModel.startConvert(appState: appState) }
                }
                .padding(.horizontal, 20)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 28, weight: .black))
                        .foregroundColor(.black)
                    Text("这是图文笔记，没有动态内容，无法转为实况图")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.black)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 20)
                    BrutalistButton(title: "返回", backgroundColor: .white) {
                        dismiss()
                    }
                    .padding(.horizontal, 20)
                }
                .padding(.bottom, 20)
            }
        }
    }

    // MARK: - Bottom Progress

    private var bottomProgressSection: some View {
        VStack(spacing: 8) {
            if let phase = viewModel.currentPhase {
                Text(phase.rawValue)
                    .font(.system(size: 12, weight: .black))
                    .foregroundColor(.black)
            }

            BrutalistProgress(
                progress: viewModel.progress,
                color: BrutalistColors.pink,
                height: 18
            )
            .padding(.horizontal, 20)

            Text("\(Int(viewModel.progress * 100))%")
                .font(.system(size: 14, weight: .black))
                .foregroundColor(.black)
        }
        .padding(.bottom, 30)
    }

    // MARK: - Error

    private var errorSection: some View {
        VStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 20, weight: .black))
                        .foregroundColor(.black)
                    Text("出错了")
                        .font(.system(size: 18, weight: .black))
                        .foregroundColor(.black)
                }

                Text(viewModel.errorMessage)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
            .background(BrutalistColors.red)
            .overlay(Rectangle().stroke(.black, lineWidth: 4))
            .background(Rectangle().fill(.black).offset(x: 6, y: 6))
            .padding(.trailing, 6)
            .padding(.bottom, 6)
            .padding(.horizontal, 20)

            BrutalistButton(title: "返回重试", backgroundColor: .white) {
                dismiss()
            }
            .padding(.horizontal, 20)
        }
        .padding(.bottom, 30)
    }

    // MARK: - Success

    private var successSection: some View {
        VStack(spacing: 16) {
            ZStack {
                Image(systemName: "checkmark")
                    .font(.system(size: 36, weight: .black))
                    .foregroundColor(.black)
            }
            .frame(width: 72, height: 72)
            .background(BrutalistColors.yellow)
            .overlay(Rectangle().stroke(.black, lineWidth: 4))
            .background(Rectangle().fill(.black).offset(x: 6, y: 6))
            .padding(.trailing, 6)
            .padding(.bottom, 6)

            Text("保存成功")
                .font(.system(size: 28, weight: .black))
                .foregroundColor(.black)

            Text("Live Photo 已写入相册")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.black)

            VStack(spacing: 10) {
                BrutalistButton(title: "打开相册查看", backgroundColor: BrutalistColors.yellow) {
                    PhotoLibraryService().openPhotoLibrary()
                }
                BrutalistButton(title: "再转一个", backgroundColor: .white) {
                    dismiss()
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
        }
        .padding(.bottom, 30)
    }
}
