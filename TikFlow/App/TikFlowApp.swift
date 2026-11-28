import SwiftUI

@main
struct TikFlowApp: App {
    @StateObject private var state = AppState()
    @AppStorage("tikflow.theme") private var theme = "dark"

    private var colorScheme: ColorScheme? {
        switch theme {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(state)
                .preferredColorScheme(colorScheme)
                .task { await state.onAppear() }
        }
    }
}
