import SwiftUI
#if canImport(JournalKit)
import JournalKit
#endif

@main
public struct JournalApp: App {
    @StateObject private var appState = AppState()
    @Environment(\.scenePhase) private var scenePhase

    public init() {}

    public var body: some Scene {
        WindowGroup {
            MainTabView()
                .environmentObject(appState)
                .environmentObject(appState.lockManager)
                .environmentObject(appState.backupService)
                .journalTheme(appState.settings)
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)) { _ in
                    appState.repository.flush()
                }
        }
        .onChange(of: scenePhase) { appState.phaseChanged($0) }
    }
}
