import SwiftUI

@main
struct DeepSeekUsageApp: App {
    @State private var model: AppModel

    init() {
        let initialModel = MainActor.assumeIsolated { AppModel() }
        _model = State(initialValue: initialModel)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .onOpenURL { url in
                    model.handleOpenURL(url)
                }
        }
    }
}
