import SwiftUI
import UIKit

struct HomeView: View {
    @EnvironmentObject var appState: AppState
    @StateObject private var viewModel = HomeViewModel()
    @State private var showSettings = false
    @State private var showClearConfirm = false

    var body: some View {
        NavigationStack {
            ZStack {
                BrutalistColors.yellow
                    .ignoresSafeArea()
                    .onTapGesture { hideKeyboard() }

                VStack(spacing: 0) {
                    headerSection

                    linkCard
                        .padding(.top, 20)

                    pickCard
                        .padding(.top, 16)

                    hintSection
                        .padding(.top, 14)

                    Spacer()

                    historySection
                }
            }
            .onAppear { viewModel.checkClipboardOnAppear() }
            .keyboardDoneToolbar()
            .navigationDestination(isPresented: $viewModel.showProcess) {
                if let link = viewModel.processLink {
                    ProcessView(link: link, localVideoURL: nil, coverImageURL: viewModel.processCoverURL)
                        .environmentObject(appState)
                } else if let url = viewModel.processLocalURL {
                    ProcessView(link: nil, localVideoURL: url, coverImageURL: viewModel.processCoverURL)
                        .environmentObject(appState)
                }
            }
            .fullScreenCover(isPresented: $viewModel.showEditor) {
                if let url = viewModel.editorLocalURL {
                    VideoDrawerView(source: .local(url)) { localURL, coverURL in
                        viewModel.processLocalURL = localURL
                        viewModel.processCoverURL = coverURL
                        viewModel.showEditor = false
                        viewModel.showProcess = true
                    }
                    .environmentObject(appState)
                }
            }
            .sheet(isPresented: $viewModel.showPhotoPicker) {
                UIImageVideoPicker(
                    onPicked: { viewModel.handlePickedVideo($0) },
                    onCancel: { viewModel.handlePickCancel() }
                )
            }
            .sheet(isPresented: $viewModel.showFilePicker) {
                FileVideoPicker(
                    onPicked: { viewModel.handlePickedVideo($0) },
                    onCancel: { viewModel.handlePickCancel() }
                )
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .fullScreenCover(isPresented: $viewModel.showWebView) {
                WebParseFlow(prefillLink: viewModel.prefillLink)
                    .environmentObject(appState)
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(action: { showSettings = true }) {
                        Image(systemName: "gearshape.fill")
                            .font(.system(size: 18, weight: .black))
                            .foregroundColor(.black)
                    }
                }
            }
            .alert("提示", isPresented: $viewModel.showError) {
                Button("确定", role: .cancel) {}
            } message: {
                Text(viewModel.errorMessage)
            }
            .alert("检测到剪贴板内容", isPresented: $viewModel.showClipboardPrompt) {
                Button("粘贴") { viewModel.applyClipboard() }
                Button("忽略", role: .cancel) { viewModel.dismissClipboard() }
            } message: {
                Text("是否将剪贴板中的内容粘贴到链接框？")
            }
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("LIVE")
                .font(.system(size: 36, weight: .black))
                .foregroundColor(.black)
            Text("GRABBER")
                .font(.system(size: 36, weight: .black))
                .foregroundColor(.black)
            Text("链接解析 · 转 iPhone Live Photo")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.black)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20)
        .padding(.top, 20)
    }

    // MARK: - Link Card

    private var linkCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("粘贴分享链接")
                .font(.system(size: 10, weight: .black))
                .foregroundColor(.black)
                .tracking(1)

            HStack(spacing: 8) {
                TextField("小红书 / 抖音 / 快手 / B站 ...", text: $viewModel.linkText)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .padding(10)
                    .background(.white)
                    .overlay(Rectangle().stroke(.black, lineWidth: 2))
                    .onChange(of: viewModel.linkText) { _ in viewModel.onLinkChanged() }

                if !viewModel.linkText.isEmpty {
                    Button(action: {
                        viewModel.linkText = ""
                        viewModel.onLinkChanged()
                    }) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 18, weight: .black))
                            .foregroundColor(.black)
                    }
                }
            }

            BrutalistButton(
                title: "解析",
                backgroundColor: BrutalistColors.green
            ) {
                viewModel.openWebView()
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

    // MARK: - Pick Card

    private var pickCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("或选择本地视频")
                .font(.system(size: 10, weight: .black))
                .foregroundColor(.black)
                .tracking(1)

            BrutalistButton(
                title: "从相册选择",
                backgroundColor: BrutalistColors.pink
            ) {
                viewModel.showPhotoPicker = true
            }

            BrutalistButton(
                title: "从文件选择",
                backgroundColor: .white
            ) {
                viewModel.showFilePicker = true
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

    // MARK: - Hint

    private var hintSection: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "lightbulb.fill")
                .font(.system(size: 12, weight: .black))
                .foregroundColor(BrutalistColors.pink)
            Text("点击「解析」后将在后台自动解析链接并提取图片与视频，完成后直接展示结果，可一键存相册或转为实况图；若解析失败可重试，也可先从其他平台下载好视频，选进来直接转。")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.black)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 24)
    }

    // MARK: - History

    private var historySection: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text("最近记录")
                    .font(.system(size: 10, weight: .black))
                    .foregroundColor(.white)
                    .tracking(1)
                Spacer()
                if !appState.historyItems.isEmpty {
                    Button(action: { showClearConfirm = true }) {
                        Text("清除记录")
                            .font(.system(size: 10, weight: .black))
                            .foregroundColor(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(BrutalistColors.pink)
                            .overlay(Rectangle().stroke(.black, lineWidth: 1.5))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.vertical, 6)
            .background(.black)

            if appState.historyItems.isEmpty {
                Text("暂无记录")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(BrutalistColors.gray)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(appState.historyItems.prefix(10)) { item in
                            HistoryRow(item: item) { link in
                                viewModel.reparse(link)
                            }
                        }
                    }
                }
                .frame(maxHeight: 240)
            }
        }
        .background(BrutalistColors.offWhite)
        .overlay(Rectangle().stroke(.black, lineWidth: 3))
        .background(Rectangle().fill(.black).offset(x: 4, y: 4))
        .padding(.trailing, 4)
        .padding(.bottom, 4)
        .padding(.horizontal, 20)
        .padding(.bottom, 20)
        .alert("清除全部记录", isPresented: $showClearConfirm) {
            Button("取消", role: .cancel) {}
            Button("清除", role: .destructive) { appState.clearHistory() }
        } message: {
            Text("将删除全部最近记录，此操作不可撤销。")
        }
    }
}

// MARK: - History Row

struct HistoryRow: View {
    let item: HistoryItem
    let onReView: (String) -> Void
    @EnvironmentObject var appState: AppState
    @State private var copied = false

    var body: some View {
        HStack(spacing: 10) {
            if let cover = item.coverURL, let url = URL(string: cover) {
                Group {
                    if url.isFileURL {
                        if let img = UIImage(contentsOfFile: url.path) {
                            Image(uiImage: img).resizable().scaledToFill()
                        } else {
                            Rectangle().fill(item.platform.color)
                        }
                    } else {
                        AsyncImage(url: url) { phase in
                            switch phase {
                            case .success(let image):
                                image.resizable().scaledToFill()
                            default:
                                Rectangle().fill(item.platform.color)
                            }
                        }
                    }
                }
                .frame(width: 44, height: 44)
                .clipped()
                .overlay(Rectangle().stroke(.black, lineWidth: 2))
            } else {
                Image(systemName: item.platform.glyph)
                    .font(.system(size: 12, weight: .black))
                    .foregroundColor(.black)
                    .frame(width: 28, height: 28)
                    .background(item.platform.color)
                    .overlay(Rectangle().stroke(.black, lineWidth: 2))
            }

            // 主内容：有链接时可点击重新查看
            Button(action: {
                if let link = item.link, !link.isEmpty { onReView(link) }
            }) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.black)
                        .lineLimit(1)
                    if let link = item.link, !link.isEmpty {
                        Text(link)
                            .font(.system(size: 9))
                            .foregroundColor(BrutalistColors.lightGray)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    HStack(spacing: 6) {
                        if let author = item.author {
                            Text("@\(author)")
                                .font(.system(size: 10))
                                .foregroundColor(BrutalistColors.lightGray)
                        }
                        Text(item.timeAgo)
                            .font(.system(size: 10))
                            .foregroundColor(BrutalistColors.lightGray)
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(item.link?.isEmpty ?? true)

            Spacer()

            HStack(spacing: 6) {
                if let link = item.link, !link.isEmpty {
                    Button(action: copyLink) {
                        Text(copied ? "已复制" : "复制")
                            .font(.system(size: 10, weight: .black))
                            .foregroundColor(.black)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(copied ? BrutalistColors.green : .white)
                            .overlay(Rectangle().stroke(.black, lineWidth: 1.5))
                    }
                }
                Button(action: { appState.removeHistory(item.id) }) {
                    Image(systemName: "trash")
                        .font(.system(size: 12, weight: .black))
                        .foregroundColor(.black)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.white)
                        .overlay(Rectangle().stroke(.black, lineWidth: 1.5))
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.white)
        .overlay(Rectangle().stroke(.black, lineWidth: 1))
    }

    private func copyLink() {
        guard let link = item.link, !link.isEmpty else { return }
        UIPasteboard.general.string = link
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            copied = false
        }
    }
}
