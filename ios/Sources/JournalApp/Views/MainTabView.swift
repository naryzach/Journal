import SwiftUI
#if canImport(JournalKit)
import JournalKit
#endif

public struct MainTabView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var lockManager: AppLockManager
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.journalPalette) private var palette

    public init() {}

    public var body: some View {
        ZStack {
            TabView(selection: $appState.selectedTab) {
                TimelineView()
                    .tabItem {
                        Label("Journal", systemImage: "book.closed")
                    }
                    .tag(AppTab.journal)

                CalendarView()
                    .tabItem {
                        Label("Calendar", systemImage: "calendar")
                    }
                    .tag(AppTab.calendar)

                HabitsView()
                    .tabItem {
                        Label("Habits", systemImage: "checkmark.circle")
                    }
                    .tag(AppTab.habits)

                InsightsView()
                    .tabItem {
                        Label("Insights", systemImage: "chart.xyaxis.line")
                    }
                    .tag(AppTab.insights)

                MoreView()
                    .tabItem {
                        Label("More", systemImage: "ellipsis.circle")
                    }
                    .tag(AppTab.more)
            }
            .tint(palette.primary)
            .fullScreenCover(item: $appState.editorRequest) { req in
                EditorView(request: req)
                    // Another request is another editor.
                    .id(req.id)
                    .environmentObject(appState)
                    .journalTheme(appState.settings)
            }

            // The lock has a window of its own. This is for the moment until it is there.
            if lockManager.isLocked { palette.background.ignoresSafeArea() }
        }
        .onAppear { if scenePhase == .active { appState.phaseChanged(.active) } }
        .alert(
            appState.dataProblem?.title ?? "",
            isPresented: Binding(get: { appState.dataProblem != nil }, set: { if !$0 { appState.dataProblem = nil } }),
            presenting: appState.dataProblem
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { problem in
            Text(problem.message)
        }
    }
}
