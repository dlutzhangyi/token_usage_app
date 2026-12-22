import SwiftUI

struct LockScreenView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            Color.pageBackground.ignoresSafeArea()
            VStack(spacing: 16) {
                AppLogoView(size: 64)
                Text("DeepSeek 用量")
                    .font(.system(size: 20, weight: .bold))
                Text("已锁定，需要验证身份后查看")
                    .font(.system(size: 13.5))
                    .foregroundStyle(.secondary)

                if let error = model.lockError {
                    Text(error)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.red)
                        .padding(.top, 2)
                }

                Button {
                    Task { await model.unlock() }
                } label: {
                    Label("使用 Face ID 解锁", systemImage: "faceid")
                }
                .buttonStyle(PrimaryButtonStyle())
                .padding(.top, 12)
                .padding(.horizontal, 32)
            }
            .padding(24)
        }
        .task {
            await model.unlock()
        }
    }
}
