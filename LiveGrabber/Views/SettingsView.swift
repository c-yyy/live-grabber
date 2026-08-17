import SwiftUI
import UIKit

// MARK: - 作者 / 联系方式 / 打赏 配置
// 打赏：在 Assets.xcassets 中新建名为 “DonationQR” 的 imageset 放入你的
// 支付宝/微信 个人收款码截图即可自动显示；donationURL 可填外部支持主页（Buy Me a Coffee 等）。
struct AppInfo {
    static let author = "iccy"
    static let email = "cy_rs7@163.com"
    static let avatarImageName = "AuthorAvatar"
    static let donationURL = ""            // 可选：外部支持主页链接
    static let donationImageName = "DonationQR"
    static let wechatImageName = "WeChatQR"
}

struct SettingsView: View {
    @Environment(\.dismiss) var dismiss
    @AppStorage("appLanguage") private var appLanguage = "zh-Hans"
    @AppStorage("privacy_policy_accepted") private var privacyAccepted = false
    @State private var showDonation = false
    @State private var showWeChatQR = false
    @State private var showPrivacy = false
    @State private var showCopyright = false
    @State private var showEmailCopied = false

    var body: some View {
        NavigationStack {
            ZStack {
                BrutalistColors.offWhite
                    .ignoresSafeArea()
                    .onTapGesture { hideKeyboard() }

                ScrollView {
                    VStack(spacing: 16) {
                        // 使用说明卡片
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 8) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 16, weight: .black))
                                    .foregroundColor(.black)
                                Text(tr("settings.ready"))
                                    .font(.system(size: 16, weight: .black))
                                    .foregroundColor(.black)
                                Spacer()
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .background(BrutalistColors.yellow)
                            .overlay(Rectangle().stroke(.black, lineWidth: 2))

                            VStack(alignment: .leading, spacing: 0) {
                                howToRow(icon: "doc.on.clipboard", step: "1", title: tr("settings.step1.title"), detail: tr("settings.step1.detail"))
                                Divider().background(Color.black)
                                howToRow(icon: "magnifyingglass.circle", step: "2", title: tr("settings.step2.title"), detail: tr("settings.step2.detail"))
                                Divider().background(Color.black)
                                howToRow(icon: "photo.on.rectangle.angled", step: "3", title: tr("settings.step3.title"), detail: tr("settings.step3.detail"))
                                Divider().background(Color.black)
                                howToRow(icon: "square.and.arrow.down.on.square", step: "4", title: tr("settings.step4.title"), detail: tr("settings.step4.detail"))
                            }
                            .padding(14)
                            .background(.white)
                            .overlay(Rectangle().stroke(.black, lineWidth: 2))

                            Text(tr("settings.note.local"))
                                .font(.system(size: 11))
                                .foregroundColor(BrutalistColors.gray)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .background(.white)
                        .overlay(Rectangle().stroke(.black, lineWidth: 3))
                        .background(Rectangle().fill(.black).offset(x: 4, y: 4))
                        .padding(.trailing, 4)
                        .padding(.bottom, 4)
                        .padding(.horizontal, 20)

                        // 关于 App（技术信息）
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 8) {
                                Image(systemName: "info.circle")
                                    .font(.system(size: 16, weight: .black))
                                    .foregroundColor(.black)
                                Text(tr("settings.about"))
                                    .font(.system(size: 16, weight: .black))
                                    .foregroundColor(.black)
                                Spacer()
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .background(BrutalistColors.pink)
                            .overlay(Rectangle().stroke(.black, lineWidth: 2))

                            VStack(alignment: .leading, spacing: 10) {
                                infoRow(title: tr("settings.version"), value: "1.1.0")
                                infoRow(title: tr("settings.platform"), value: "iOS 16.0+")
                                infoRow(title: tr("settings.tech"), value: "SwiftUI + AVFoundation")

                                Text(tr("settings.about.platforms"))
                                    .font(.system(size: 11))
                                    .foregroundColor(BrutalistColors.gray)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.top, 4)

                                HStack(spacing: 8) {
                                    Text(tr("settings.about.free"))
                                        .font(.system(size: 11, weight: .black))
                                        .foregroundColor(.black)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(BrutalistColors.yellow)
                                        .overlay(Rectangle().stroke(.black, lineWidth: 2))
                                }
                                .padding(.top, 8)

                                Text(tr("settings.about.desc"))
                                    .font(.system(size: 11))
                                    .foregroundColor(BrutalistColors.gray)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .padding(.top, 4)
                            }
                            .padding(14)
                            .background(.white)
                            .overlay(Rectangle().stroke(.black, lineWidth: 2))
                        }
                        .background(.white)
                        .overlay(Rectangle().stroke(.black, lineWidth: 3))
                        .background(Rectangle().fill(.black).offset(x: 4, y: 4))
                        .padding(.trailing, 4)
                        .padding(.bottom, 4)
                        .padding(.horizontal, 20)

                        // 语言
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 8) {
                                Image(systemName: "globe")
                                    .font(.system(size: 16, weight: .black))
                                    .foregroundColor(.black)
                                Text(tr("settings.language"))
                                    .font(.system(size: 16, weight: .black))
                                    .foregroundColor(.black)
                                Spacer()
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .background(BrutalistColors.yellow)
                            .overlay(Rectangle().stroke(.black, lineWidth: 2))

                            Picker(selection: $appLanguage) {
                                Text("中文").tag("zh-Hans")
                                Text("English").tag("en")
                            } label: { EmptyView() }
                            .pickerStyle(.segmented)
                            .padding(14)
                            .background(.white)
                            .overlay(Rectangle().stroke(.black, lineWidth: 2))
                        }
                        .background(.white)
                        .overlay(Rectangle().stroke(.black, lineWidth: 3))
                        .background(Rectangle().fill(.black).offset(x: 4, y: 4))
                        .padding(.trailing, 4)
                        .padding(.bottom, 4)
                        .padding(.horizontal, 20)

                        // 关于作者
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 8) {
                                Image(systemName: "person.crop.circle")
                                    .font(.system(size: 16, weight: .black))
                                    .foregroundColor(.black)
                                Text(tr("settings.about.author"))
                                    .font(.system(size: 16, weight: .black))
                                    .foregroundColor(.black)
                                Spacer()
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .background(BrutalistColors.yellow)
                            .overlay(Rectangle().stroke(.black, lineWidth: 2))

                            VStack(alignment: .leading, spacing: 0) {
                                // 作者
                                HStack(spacing: 12) {
                                    Image(AppInfo.avatarImageName)
                                        .interpolation(.none)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 34, height: 34)
                                        .clipShape(RoundedRectangle(cornerRadius: 4))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 4)
                                                .stroke(.black, lineWidth: 2)
                                        )
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(tr("settings.author"))
                                            .font(.system(size: 11))
                                            .foregroundColor(BrutalistColors.gray)
                                        Text(AppInfo.author)
                                            .font(.system(size: 13, weight: .black))
                                            .foregroundColor(.black)
                                    }
                                    Spacer()
                                    Button(action: { showWeChatQR = true }) {
                                        Image("WeChatQR")
                                            .resizable()
                                            .scaledToFill()
                                            .frame(width: 26, height: 26)
                                            .clipShape(RoundedRectangle(cornerRadius: 4))
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 4)
                                                    .stroke(.black, lineWidth: 2)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.vertical, 10)

                                Divider().background(Color.black)

                                // 反馈邮箱（点击复制）
                                Button(action: copyEmail) {
                                    HStack(spacing: 12) {
                                        Image(systemName: "envelope.fill")
                                            .font(.system(size: 16, weight: .black))
                                            .foregroundColor(.black)
                                            .frame(width: 34, height: 34)
                                            .background(BrutalistColors.yellow.opacity(0.35))
                                            .overlay(Rectangle().stroke(.black, lineWidth: 2))
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(tr("settings.feedback"))
                                                .font(.system(size: 11))
                                                .foregroundColor(BrutalistColors.gray)
                                            Text(AppInfo.email)
                                                .font(.system(size: 13, weight: .black))
                                                .foregroundColor(.black)
                                        }
                                        Spacer()
                                        Image(systemName: "doc.on.doc")
                                            .font(.system(size: 14, weight: .black))
                                            .foregroundColor(.black)
                                    }
                                }
                                .padding(.vertical, 10)

                                Divider().background(Color.black)

                                // 小额打赏入口
                                Button(action: { showDonation = true }) {
                                    HStack(spacing: 12) {
                                        Image(systemName: "heart.fill")
                                            .font(.system(size: 16, weight: .black))
                                            .foregroundColor(.white)
                                            .frame(width: 34, height: 34)
                                            .background(BrutalistColors.pink)
                                            .overlay(Rectangle().stroke(.black, lineWidth: 2))
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(tr("settings.donate"))
                                                .font(.system(size: 11))
                                                .foregroundColor(BrutalistColors.gray)
                                            Text(tr("settings.donate.desc"))
                                                .font(.system(size: 13, weight: .black))
                                                .foregroundColor(.black)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 14, weight: .black))
                                            .foregroundColor(.black)
                                    }
                                }
                                .padding(.vertical, 10)
                            }
                            .padding(14)
                            .background(.white)
                            .overlay(Rectangle().stroke(.black, lineWidth: 2))
                        }
                        .background(.white)
                        .overlay(Rectangle().stroke(.black, lineWidth: 3))
                        .background(Rectangle().fill(.black).offset(x: 4, y: 4))
                        .padding(.trailing, 4)
                        .padding(.bottom, 4)
                        .padding(.horizontal, 20)

                        // 使用统计
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 8) {
                                Image(systemName: "chart.bar")
                                    .font(.system(size: 16, weight: .black))
                                    .foregroundColor(.black)
                                Text(tr("settings.usage"))
                                    .font(.system(size: 16, weight: .black))
                                    .foregroundColor(.black)
                                Spacer()
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .background(BrutalistColors.yellow)
                            .overlay(Rectangle().stroke(.black, lineWidth: 2))

                            VStack(alignment: .leading, spacing: 10) {
                                infoRow(title: tr("settings.first.use"), value: UsageStats.formattedFirstLaunchDate(locale: appLanguage))
                                infoRow(title: tr("settings.usage.count"), value: "\(UsageStats.totalUsageCount)")
                            }
                            .padding(14)
                            .background(.white)
                            .overlay(Rectangle().stroke(.black, lineWidth: 2))
                        }
                        .background(.white)
                        .overlay(Rectangle().stroke(.black, lineWidth: 3))
                        .background(Rectangle().fill(.black).offset(x: 4, y: 4))
                        .padding(.trailing, 4)
                        .padding(.bottom, 4)
                        .padding(.horizontal, 20)

                        // 隐私政策
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 8) {
                                Image(systemName: "hand.raised.fill")
                                    .font(.system(size: 16, weight: .black))
                                    .foregroundColor(.black)
                                Text(tr("settings.privacy"))
                                    .font(.system(size: 16, weight: .black))
                                    .foregroundColor(.black)
                                Spacer()
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                            .background(BrutalistColors.yellow)
                            .overlay(Rectangle().stroke(.black, lineWidth: 2))

                            VStack(alignment: .leading, spacing: 0) {
                                Button(action: { showPrivacy = true }) {
                                    HStack(spacing: 12) {
                                        Image(systemName: "doc.text.fill")
                                            .font(.system(size: 16, weight: .black))
                                            .foregroundColor(.black)
                                            .frame(width: 34, height: 34)
                                            .background(BrutalistColors.yellow.opacity(0.35))
                                            .overlay(Rectangle().stroke(.black, lineWidth: 2))
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(tr("settings.privacy.view"))
                                                .font(.system(size: 11))
                                                .foregroundColor(BrutalistColors.gray)
                                            Text(tr("settings.privacy.desc"))
                                                .font(.system(size: 13, weight: .black))
                                                .foregroundColor(.black)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 14, weight: .black))
                                            .foregroundColor(.black)
                                    }
                                }
                                .padding(.vertical, 10)

                                if privacyAccepted {
                                    Divider().background(Color.black)
                                    HStack(spacing: 8) {
                                        Image(systemName: "checkmark.seal.fill")
                                            .font(.system(size: 14, weight: .black))
                                            .foregroundColor(.black)
                                        Text(tr("settings.privacy.accepted"))
                                            .font(.system(size: 12, weight: .black))
                                            .foregroundColor(.black)
                                        Spacer()
                                        Text(PrivacyPolicy.lastUpdated)
                                            .font(.system(size: 11))
                                            .foregroundColor(BrutalistColors.gray)
                                    }
                                    .padding(.vertical, 10)
                                }
                            }
                            .padding(14)
                            .background(.white)
                            .overlay(Rectangle().stroke(.black, lineWidth: 2))

                            // 版权声明
                            VStack(alignment: .leading, spacing: 0) {
                                Button(action: { showCopyright = true }) {
                                    HStack(spacing: 12) {
                                        Image(systemName: "doc.richtext.fill")
                                            .font(.system(size: 16, weight: .black))
                                            .foregroundColor(.black)
                                            .frame(width: 34, height: 34)
                                            .background(BrutalistColors.pink.opacity(0.35))
                                            .overlay(Rectangle().stroke(.black, lineWidth: 2))
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(tr("settings.copyright.view"))
                                                .font(.system(size: 11))
                                                .foregroundColor(BrutalistColors.gray)
                                            Text(tr("settings.copyright.desc"))
                                                .font(.system(size: 13, weight: .black))
                                                .foregroundColor(.black)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 14, weight: .black))
                                            .foregroundColor(.black)
                                    }
                                }
                                .padding(.vertical, 10)
                            }
                            .padding(14)
                            .background(.white)
                            .overlay(Rectangle().stroke(.black, lineWidth: 2))
                        }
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
            .navigationTitle(tr("settings.title"))
            .navigationBarTitleDisplayMode(.inline)
            .keyboardDoneToolbar()
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(tr("settings.done")) {
                        dismiss()
                    }
                    .font(.system(size: 14, weight: .black))
                    .foregroundColor(.black)
                }
            }
            .sheet(isPresented: $showDonation) {
                DonationSheet()
            }
            .sheet(isPresented: $showWeChatQR) {
                WeChatQRSheet()
            }
            .sheet(isPresented: $showPrivacy) {
                PrivacyPolicySheet()
            }
            .sheet(isPresented: $showCopyright) {
                CopyrightDisclaimerSheet()
            }
            .alert(tr("settings.email.copied"), isPresented: $showEmailCopied) {
                Button(tr("settings.ok"), role: .cancel) {}
            }
        }
    }

    // MARK: - Helpers

    private func copyEmail() {
        UIPasteboard.general.string = AppInfo.email
        showEmailCopied = true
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
    }

    private func howToRow(icon: String, step: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .black))
                .foregroundColor(.black)
                .frame(width: 34, height: 34)
                .background(BrutalistColors.yellow.opacity(0.35))
                .overlay(Rectangle().stroke(.black, lineWidth: 2))

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(step)
                        .font(.system(size: 11, weight: .black))
                        .foregroundColor(.black)
                        .frame(width: 18, height: 18)
                        .background(BrutalistColors.pink)
                        .overlay(Rectangle().stroke(.black, lineWidth: 2))

                    Text(title)
                        .font(.system(size: 13, weight: .black))
                        .foregroundColor(.black)
                }

                Text(detail)
                    .font(.system(size: 11))
                    .foregroundColor(BrutalistColors.gray)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 10)
    }
}

// MARK: - 打赏弹窗
// 显示个人收款码（支付宝/微信），不经过 App 内购买，避免 Apple 抽成。
struct DonationSheet: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("appLanguage") private var appLanguage = "zh-Hans"

    private var qrImage: UIImage? {
        UIImage(named: AppInfo.donationImageName)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: dismiss.callAsFunction) {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .black))
                        .foregroundColor(.black)
                        .frame(width: 34, height: 34)
                        .background(.white)
                        .overlay(Rectangle().stroke(.black, lineWidth: 2))
                }
                Spacer()
                Text(tr("donation.title"))
                    .font(.system(size: 16, weight: .black))
                    .foregroundColor(.black)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(BrutalistColors.yellow)
            Divider().background(Color.black)

            ScrollView {
                VStack(spacing: 18) {
                    Text(tr("donation.coffee"))
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.black)
                        .multilineTextAlignment(.center)
                        .padding(.top, 20)

                    VStack(alignment: .leading, spacing: 6) {
                        Text(tr("donation.free"))
                            .font(.system(size: 12, weight: .black))
                            .foregroundColor(.black)
                        Text(tr("donation.cost"))
                            .font(.system(size: 11))
                            .foregroundColor(BrutalistColors.gray)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white)
                    .overlay(Rectangle().stroke(.black, lineWidth: 2))
                    .padding(.horizontal, 24)

                    // 收款码：有图显示图，无图显示占位提示
                    Group {
                        if let img = qrImage {
                            Image(uiImage: img)
                                .interpolation(.none)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 260, height: 260)
                        } else {
                            VStack(spacing: 8) {
                                Image(systemName: "qrcode")
                                    .font(.system(size: 48, weight: .black))
                                    .foregroundColor(.black)
                                Text(tr("donation.qr.placeholder"))
                                    .font(.system(size: 13, weight: .black))
                                    .foregroundColor(.black)
                                Text(tr("donation.qr.hint"))
                                    .font(.system(size: 11))
                                    .foregroundColor(BrutalistColors.gray)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(width: 260, height: 260)
                        }
                    }
                    .overlay(Rectangle().stroke(.black, lineWidth: 3))
                    .background(Rectangle().fill(.black).offset(x: 4, y: 4))
                    .background(.white)
                    .padding(.trailing, 4)
                    .padding(.bottom, 4)

                    Text(tr("donation.scan"))
                        .font(.system(size: 11))
                        .foregroundColor(BrutalistColors.gray)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)

                    if !AppInfo.donationURL.isEmpty, let url = URL(string: AppInfo.donationURL) {
                        Link(destination: url) {
                            Text(tr("donation.homepage"))
                                .font(.system(size: 13, weight: .black))
                                .foregroundColor(.black)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 10)
                                .background(BrutalistColors.pink)
                                .overlay(Rectangle().stroke(.black, lineWidth: 2))
                        }
                    }

                    // 海外用户备选说明
                    VStack(alignment: .leading, spacing: 6) {
                        Text(tr("donation.overseas"))
                            .font(.system(size: 12, weight: .black))
                            .foregroundColor(.black)
                        Text(tr("donation.overseas.desc"))
                            .font(.system(size: 11))
                            .foregroundColor(BrutalistColors.gray)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white)
                    .overlay(Rectangle().stroke(.black, lineWidth: 2))
                    .padding(.horizontal, 24)

                    Spacer(minLength: 20)
                }
            }
        }
    }
}

// MARK: - 微信二维码弹窗

struct WeChatQRSheet: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("appLanguage") private var appLanguage = "zh-Hans"

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: dismiss.callAsFunction) {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .black))
                        .foregroundColor(.black)
                        .frame(width: 34, height: 34)
                        .background(.white)
                        .overlay(Rectangle().stroke(.black, lineWidth: 2))
                }
                Spacer()
                Text(tr("wechat.title"))
                    .font(.system(size: 16, weight: .black))
                    .foregroundColor(.black)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(BrutalistColors.yellow)
            Divider().background(Color.black)

            ScrollView {
                VStack(spacing: 18) {
                    Text(tr("wechat.scan"))
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.black)
                        .multilineTextAlignment(.center)
                        .padding(.top, 20)

                    Image("WeChatQR")
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 260, height: 260)
                        .overlay(Rectangle().stroke(.black, lineWidth: 3))
                        .background(Rectangle().fill(.black).offset(x: 4, y: 4))
                        .background(.white)
                        .padding(.trailing, 4)
                        .padding(.bottom, 4)

                    Text(tr("wechat.hint"))
                        .font(.system(size: 11))
                        .foregroundColor(BrutalistColors.gray)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)

                    Spacer(minLength: 20)
                }
            }
        }
    }
}

// MARK: - 隐私政策弹窗
// forced = true 时为首次启动强制同意（无关闭按钮；未同意不可关闭）。
// forced = false 时为设置页"查看隐私政策"入口（可正常关闭）。
struct PrivacyPolicySheet: View {
    var forced: Bool = false

    @Environment(\.dismiss) private var dismiss
    @AppStorage("privacy_policy_accepted") private var accepted = false
    @AppStorage("appLanguage") private var appLanguage = "zh-Hans"

    private var items: [PrivacyItem] { PrivacyPolicy.items(language: appLanguage) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if !forced {
                    Button(action: dismiss.callAsFunction) {
                        Image(systemName: "xmark")
                            .font(.system(size: 16, weight: .black))
                            .foregroundColor(.black)
                            .frame(width: 34, height: 34)
                            .background(.white)
                            .overlay(Rectangle().stroke(.black, lineWidth: 2))
                    }
                }
                Spacer()
                Text(tr("privacy.title"))
                    .font(.system(size: 16, weight: .black))
                    .foregroundColor(.black)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(BrutalistColors.yellow)
            Divider().background(Color.black)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(tr("privacy.intro"))
                        .font(.system(size: 12))
                        .foregroundColor(BrutalistColors.gray)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(tr("privacy.updated"))
                            .font(.system(size: 11, weight: .black))
                            .foregroundColor(.black)
                        Text(PrivacyPolicy.lastUpdated)
                            .font(.system(size: 11))
                            .foregroundColor(BrutalistColors.gray)
                    }

                    ForEach(items, id: \.title) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(item.title)
                                .font(.system(size: 13, weight: .black))
                                .foregroundColor(.black)
                                .fixedSize(horizontal: false, vertical: true)
                            ForEach(item.paragraphs, id: \.self) { p in
                                Text(p)
                                    .font(.system(size: 11))
                                    .foregroundColor(BrutalistColors.gray)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    Spacer(minLength: 20)
                }
                .padding(20)
            }

            // 底部操作
            if forced {
                Button(action: {
                    accepted = true
                    dismiss()
                }) {
                    Text(tr("privacy.accept"))
                        .font(.system(size: 15, weight: .black))
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(BrutalistColors.pink)
                        .overlay(Rectangle().stroke(.black, lineWidth: 2))
                }
            } else {
                Button(action: dismiss.callAsFunction) {
                    Text(tr("privacy.close"))
                        .font(.system(size: 15, weight: .black))
                        .foregroundColor(.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(BrutalistColors.yellow)
                        .overlay(Rectangle().stroke(.black, lineWidth: 2))
                }
            }
        }
        .background(BrutalistColors.offWhite.ignoresSafeArea())
        .interactiveDismissDisabled(forced)
    }
}

// MARK: - 版权声明弹窗
// 设置页"查看版权声明"入口（可正常关闭）。
struct CopyrightDisclaimerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("appLanguage") private var appLanguage = "zh-Hans"

    private var items: [CopyrightItem] { CopyrightDisclaimer.items(language: appLanguage) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: dismiss.callAsFunction) {
                    Image(systemName: "xmark")
                        .font(.system(size: 16, weight: .black))
                        .foregroundColor(.black)
                        .frame(width: 34, height: 34)
                        .background(.white)
                        .overlay(Rectangle().stroke(.black, lineWidth: 2))
                }
                Spacer()
                Text(tr("copyright.title"))
                    .font(.system(size: 16, weight: .black))
                    .foregroundColor(.black)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(BrutalistColors.pink)
            Divider().background(Color.black)

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(tr("copyright.intro"))
                        .font(.system(size: 12))
                        .foregroundColor(BrutalistColors.gray)
                        .fixedSize(horizontal: false, vertical: true)

                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(tr("copyright.updated"))
                            .font(.system(size: 11, weight: .black))
                            .foregroundColor(.black)
                        Text(CopyrightDisclaimer.lastUpdated)
                            .font(.system(size: 11))
                            .foregroundColor(BrutalistColors.gray)
                    }

                    ForEach(items, id: \.title) { item in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(item.title)
                                .font(.system(size: 13, weight: .black))
                                .foregroundColor(.black)
                                .fixedSize(horizontal: false, vertical: true)
                            ForEach(item.paragraphs, id: \.self) { p in
                                Text(p)
                                    .font(.system(size: 11))
                                    .foregroundColor(BrutalistColors.gray)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    Spacer(minLength: 20)
                }
                .padding(20)
            }

            Button(action: dismiss.callAsFunction) {
                Text(tr("copyright.close"))
                    .font(.system(size: 15, weight: .black))
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(BrutalistColors.pink)
                    .overlay(Rectangle().stroke(.black, lineWidth: 2))
            }
        }
        .background(BrutalistColors.offWhite.ignoresSafeArea())
        .interactiveDismissDisabled(false)
    }
}
