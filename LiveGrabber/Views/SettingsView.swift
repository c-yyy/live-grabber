import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) var dismiss

    @AppStorage("domestic_backend_url") private var domesticBackendURL: String = AppState.defaultDomesticBackendURL
    @AppStorage("overseas_backend_url") private var overseasBackendURL: String = ""

    var body: some View {
        NavigationStack {
            ZStack {
                BrutalistColors.offWhite
                    .ignoresSafeArea()
                    .onTapGesture { hideKeyboard() }

                ScrollView {
                    VStack(spacing: 16) {
                        // 使用说明卡片
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 16, weight: .black))
                                    .foregroundColor(.black)
                                Text("开箱即用")
                                    .font(.system(size: 14, weight: .black))
                                    .foregroundColor(.black)
                            }

                            VStack(alignment: .leading, spacing: 6) {
                                howToRow("1", "粘贴分享链接", "小红书 / 抖音 / 快手 / B站 等")
                                howToRow("2", "点「解析」", "先预览封面与实况图，确认后再转换")
                                howToRow("3", "保存为 Live Photo", "自动写入系统相册")
                                howToRow("4", "或选本地视频直接转", "从相册 / 文件 App 选入")
                            }
                            .padding(10)
                            .background(BrutalistColors.yellow)
                            .overlay(Rectangle().stroke(.black, lineWidth: 2))

                            Text("视频转 Live Photo 全程在本地完成，不会上传。链接解析由你自己的后端服务处理（填写下方地址即可启用）。")
                                .font(.system(size: 11))
                                .foregroundColor(BrutalistColors.gray)
                        }
                        .padding(16)
                        .background(.white)
                        .overlay(Rectangle().stroke(.black, lineWidth: 3))
                        .background(Rectangle().fill(.black).offset(x: 4, y: 4))
                        .padding(.trailing, 4)
                        .padding(.bottom, 4)
                        .padding(.horizontal, 20)

                        // 后端地址配置
                        VStack(alignment: .leading, spacing: 10) {
                            Text("解析后端（自建服务器）")
                                .font(.system(size: 14, weight: .black))
                                .foregroundColor(.black)

                            backendField(title: "国内节点地址", placeholder: "https://your.domain", text: $domesticBackendURL)
                            backendField(title: "海外节点地址（可选）", placeholder: "https://overseas.domain", text: $overseasBackendURL)

                            Text("国内节点已默认指向 api.heic2any.online，一般无需修改。国内平台（小红书/抖音/快手/B站）走国内节点；海外平台（Instagram/TikTok/YouTube/X）走海外节点，留空则暂不可用。地址格式如 https://你的域名，需支持 HTTPS。")
                                .font(.system(size: 11))
                                .foregroundColor(BrutalistColors.gray)
                                .padding(.top, 2)

                            platformRow(name: "小红书 / 抖音 / 快手 / B站", status: "国内节点", color: BrutalistColors.green)
                            platformRow(name: "Instagram / TikTok / YouTube / X", status: "海外节点", color: BrutalistColors.green)
                        }
                        .padding(16)
                        .background(.white)
                        .overlay(Rectangle().stroke(.black, lineWidth: 3))
                        .background(Rectangle().fill(.black).offset(x: 4, y: 4))
                        .padding(.trailing, 4)
                        .padding(.bottom, 4)
                        .padding(.horizontal, 20)

                        // 关于卡片
                        VStack(alignment: .leading, spacing: 8) {
                            Text("关于")
                                .font(.system(size: 14, weight: .black))
                                .foregroundColor(.black)

                            infoRow(title: "版本", value: "1.1.0")
                            infoRow(title: "平台", value: "iOS 16.0+")
                            infoRow(title: "技术", value: "SwiftUI + AVFoundation")

                            Text("Live Grabber 是一个无水印视频下载 + Live Photo 转换工具。视频转 Live Photo 在本地完成；链接解析由你自建的后端服务完成。")
                                .font(.system(size: 11))
                                .foregroundColor(BrutalistColors.gray)
                                .padding(.top, 4)
                        }
                        .padding(16)
                        .background(.white)
                        .overlay(Rectangle().stroke(.black, lineWidth: 3))
                        .background(Rectangle().fill(.black).offset(x: 4, y: 4))
                        .padding(.trailing, 4)
                        .padding(.bottom, 4)
                        .padding(.horizontal, 20)
                    }
                    .padding(.vertical, 20)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .keyboardDoneToolbar()
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("完成") {
                        dismiss()
                    }
                    .font(.system(size: 14, weight: .black))
                    .foregroundColor(.black)
                }
            }
        }
    }

    private func infoRow(title: String, value: String) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.black)
            Spacer()
            Text(value)
                .font(.system(size: 12))
                .foregroundColor(BrutalistColors.gray)
        }
        .padding(.vertical, 4)
    }

    private func howToRow(_ step: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(step)
                .font(.system(size: 11, weight: .black))
                .foregroundColor(.black)
                .frame(width: 18, height: 18)
                .background(BrutalistColors.pink)
                .overlay(Rectangle().stroke(.black, lineWidth: 2))

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(.black)
                Text(detail)
                    .font(.system(size: 10))
                    .foregroundColor(BrutalistColors.gray)
            }
        }
    }

    private func platformRow(name: String, status: String, color: Color) -> some View {
        HStack {
            Text(name)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(.black)
            Spacer()
            Text(status)
                .font(.system(size: 10, weight: .black))
                .foregroundColor(.black)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(color)
                .overlay(Rectangle().stroke(.black, lineWidth: 2))
        }
        .padding(.vertical, 4)
    }

    private func backendField(title: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(.black)
            TextField(placeholder, text: text)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .padding(8)
                .background(.white)
                .overlay(Rectangle().stroke(.black, lineWidth: 2))
        }
    }
}
