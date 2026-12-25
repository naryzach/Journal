import SwiftUI
#if canImport(JournalKit)
import JournalKit
#endif

public struct MainTabView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var lockManager: AppLockManager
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
                    .environmentObject(appState)
                    .journalTheme(appState.settings)
            }

            if lockManager.isLocked {
                LockScreenView()
                    .transition(.opacity)
                    .zIndex(10)
            } else if lockManager.isPrivacyBlurVisible {
                ZStack {
                    palette.background.ignoresSafeArea()
                    VStack(spacing: 12) {
                        Image(systemName: "book.closed.fill")
                            .font(.system(size: 48))
                            .foregroundStyle(palette.primary)
                        Text("Journal")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(palette.onSurface)
                    }
                }
                .zIndex(9)
            }
        }
    }
}
