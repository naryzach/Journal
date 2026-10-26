import SwiftUI
#if canImport(JournalKit)
import JournalKit
#endif

@main
public struct JournalApp: App {
    @StateObject private var appState = AppState()

    public init() {}

    public var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(appState)
        }
    }
}
