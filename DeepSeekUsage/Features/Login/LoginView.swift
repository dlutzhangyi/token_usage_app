import SwiftUI

struct LoginView: View {
    @Environment(AppModel.self) private var model
    @State private var showLogin = false

    private let features: [(icon: String, title: String, subtitle: String)] = [
        ("creditcard.fill", "余额与今日消费", "打开就看到，支持桌面小组件"),
        ("chart.bar.fill", "Token 用量图表", "按天、模型、API Key 拆分查看"),
        ("checkmark.shield.fill", "只保存在本机", "凭证存钥匙串，不经过第三方服务器")
    ]

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.957, green: 0.965, blue: 1.0),
                    Color.pageBackground,
                    Color.pageBackground
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            ScrollView {
                VStack(spacing: 0) {
                    AppLogoView(size: 92)
                        .padding(.top, 76)

                    Text("DeepSeek 用量")
                        .font(.system(size: 27, weight: .bold))
                        .tracking(-0.4)
                        .padding(.top, 22)

                    Text("在 iPhone 上随时查看余额、\nToken 用量与账单记录")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineSpacing(4)
                        .padding(.top, 8)

                    if let notice = model.authNotice {
                        InfoBanner(message: notice)
                            .padding(.top, 18)
                    }

                    VStack(spacing: 10) {
                        ForEach(features, id: \.title) { feature in
                            HStack(spacing: 11) {
                                Image(systemName: feature.icon)
                                    .font(.system(size: 15, weight: .semibold))
                                    .foregroundStyle(Color.brandBlue)
                                    .frame(width: 32, height: 32)
                                    .background(Color.brandBlueSoft)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(feature.title)
                                        .font(.system(size: 13.5, weight: .semibold))
                                    Text(feature.subtitle)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(Color.cardBackground.opacity(0.88))
                            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                        }
                    }
                    .padding(.top, 32)

                    Button {
                        showLogin = true
                    } label: {
                        Text("登录 DeepSeek 账号")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .padding(.top, 36)

                    HStack(spacing: 5) {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 10))
                        Text("登录在官方页面完成，凭证仅保存在本机钥匙串")
                            .font(.system(size: 11.5))
                    }
                    .foregroundStyle(.tertiary)
                    .padding(.top, 12)
                    .padding(.bottom, 36)
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: 430)
                .frame(maxWidth: .infinity)
            }
        }
        .sheet(isPresented: $showLogin) {
            LoginSheet()
        }
        #if DEBUG
        .onAppear {
            if UserDefaults.standard.bool(forKey: "showLogin") {
                showLogin = true
            }
        }
        #endif
    }
}

struct LoginSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var isValidating = false
    @State private var errorText: String?
    @State private var webLoading = true
    @State private var webError: String?
    @State private var reloadID = 0

    var body: some View {
        NavigationStack {
            ZStack {
                WebLoginView(
                    onToken: { token in handle(token) },
                    onLoadingChange: { loading in webLoading = loading },
                    onError: { message in
                        webError = message
                        if message != nil { webLoading = false }
                    }
                )
                .id(reloadID)
                .ignoresSafeArea(edges: .bottom)

                if let message = webError, !isValidating {
                    VStack(spacing: 12) {
                        Image(systemName: "wifi.exclamationmark")
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundStyle(Color.warmOrange)
                        Text(message)
                            .font(.system(size: 15, weight: .semibold))
                            .multilineTextAlignment(.center)
                        Text("请检查网络连接，或切换到 Wi-Fi / 蜂窝网络后重试。\n官方页面也可能对部分网络暂时限流。")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .lineSpacing(2)
                        Button {
                            webError = nil
                            webLoading = true
                            reloadID += 1
                        } label: {
                            Text("重新加载")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 22)
                                .padding(.vertical, 10)
                                .background(Color.brandBlue)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 4)
                    }
                    .padding(22)
                    .frame(maxWidth: 300)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                } else if webLoading && !isValidating {
                    ProgressView("正在打开官方登录页…")
                        .padding(16)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                if isValidating {
                    Color.black.opacity(0.25).ignoresSafeArea()
                    ProgressView("正在验证登录…")
                        .padding(18)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            .navigationTitle("登录 DeepSeek")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .alert("登录失败", isPresented: Binding(
                get: { errorText != nil },
                set: { if !$0 { errorText = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(errorText ?? "")
            }
        }
    }

    private func handle(_ token: String) {
        guard !isValidating else { return }
        isValidating = true
        Task {
            do {
                try await model.completeLogin(token: token)
                dismiss()
            } catch {
                errorText = (error as? APIError)?.errorDescription ?? error.localizedDescription
                isValidating = false
            }
        }
    }
}
