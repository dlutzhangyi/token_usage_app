import SwiftUI

@MainActor
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var showClearConfirm = false
    @State private var showLogoutConfirm = false

    private var appVersion: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }

    private var avatarLetter: String {
        if let name = model.profile?.name, let first = name.first {
            return String(first)
        }
        return "D"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                PageHeader("设置")
                    .padding(.bottom, 2)

                if let message = model.errorMessage {
                    ErrorBanner(message: message) {
                        Task { await model.refreshAll() }
                    }
                }

                accountCard

                SectionLabel("数据")
                    .padding(.top, 6)
                Card(padding: 0) {
                    VStack(spacing: 0) {
                        settingRow(icon: "arrow.clockwise", color: .brandBlue, title: "自动刷新", value: "打开 App 时", showsChevron: false)
                        Divider().padding(.leading, 53)
                        Button {
                            showClearConfirm = true
                        } label: {
                            settingRow(icon: "trash.fill", color: .warmOrange, title: "清除缓存", value: model.cacheSizeText, showsChevron: true)
                        }
                        .buttonStyle(.plain)
                    }
                }

                SectionLabel("安全")
                    .padding(.top, 6)
                Card(padding: 0) {
                    HStack(spacing: 11) {
                        iconTile("lock.fill", color: .positiveGreen)
                        Text("Face ID 解锁")
                            .font(.system(size: 14.5))
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { model.faceIDEnabled },
                            set: { model.setFaceIDEnabled($0) }
                        ))
                        .labelsHidden()
                        .tint(.positiveGreen)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                }
                Text("开启后，每次从后台回到 App 都需要 Face ID 或锁屏密码验证。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 4)

                SectionLabel("关于")
                    .padding(.top, 6)
                Card(padding: 0) {
                    settingRow(icon: "info.circle.fill", color: .gray, title: "版本", value: appVersion, showsChevron: false)
                }
                Text("数据直接来自 platform.deepseek.com，不经过任何第三方服务器；本 App 仅提供只读查询，不会修改账号、API Key 或发起支付。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
                    .lineSpacing(2)
                    .padding(.horizontal, 4)
                    .padding(.top, 2)

                Button {
                    showLogoutConfirm = true
                } label: {
                    Text("退出登录")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(Color.cardBackground)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.top, 14)
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 28)
        }
        .pageBackground()
        .confirmationDialog("清除本地缓存？", isPresented: $showClearConfirm, titleVisibility: .visible) {
            Button("清除并刷新", role: .destructive) {
                Task { await model.clearCache() }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("会删除缓存的余额、用量和账单数据并重新获取，不会退出登录。")
        }
        .confirmationDialog("确定退出登录？", isPresented: $showLogoutConfirm, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) {
                model.logout()
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("退出后会清除本机保存的登录凭证与缓存，需要重新登录 DeepSeek 账号。")
        }
    }

    private var accountCard: some View {
        Button {
            Task { await model.refreshAll() }
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill(
                            LinearGradient(
                                colors: [Color.brandBlue, Color.brandBlueLight],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 46, height: 46)
                    Text(avatarLetter)
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.profile?.account ?? "已登录")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text("已登录 · 点击刷新账号")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if model.isLoadingOverview {
                    ProgressView()
                } else {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(14)
            .background(Color.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func iconTile(_ systemName: String, color: Color) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 28, height: 28)
            .background(color)
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
    }

    private func settingRow(icon: String, color: Color, title: String, value: String, showsChevron: Bool) -> some View {
        HStack(spacing: 11) {
            iconTile(icon, color: color)
            Text(title)
                .font(.system(size: 14.5))
                .foregroundStyle(.primary)
            Spacer()
            Text(value)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}
