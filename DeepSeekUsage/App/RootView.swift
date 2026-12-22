import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Group {
                switch model.phase {
                case .loading:
                    LaunchLoadingView()
                case .loggedOut:
                    LoginView()
                case .loggedIn:
                    MainTabView()
                }
            }

            if model.isLocked {
                LockScreenView()
                    .transition(.opacity)
                    .zIndex(10)
            }
        }
        .task {
            await model.bootstrap()
        }
        .onChange(of: scenePhase) { _, newPhase in
            switch newPhase {
            case .background, .inactive:
                if model.phase == .loggedIn {
                    model.lockIfNeeded()
                }
            default:
                break
            }
        }
    }
}

struct LaunchLoadingView: View {
    var body: some View {
        ZStack {
            Color.pageBackground.ignoresSafeArea()
            VStack(spacing: 18) {
                AppLogoView(size: 80)
                ProgressView()
                    .tint(.brandBlue)
            }
        }
    }
}

struct MainTabView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.selectedTab) {
            OverviewView()
                .tabItem { Label("总览", systemImage: "square.grid.2x2.fill") }
                .tag(AppTab.overview)

            UsageView()
                .tabItem { Label("用量", systemImage: "chart.bar.fill") }
                .tag(AppTab.usage)

            BillingView()
                .tabItem { Label("账单", systemImage: "doc.text.fill") }
                .tag(AppTab.billing)

            SettingsView()
                .tabItem { Label("设置", systemImage: "slider.horizontal.3") }
                .tag(AppTab.settings)
        }
        .tint(.brandBlue)
    }
}
