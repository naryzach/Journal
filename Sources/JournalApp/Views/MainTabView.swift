import SwiftUI
#if canImport(JournalKit)
import JournalKit
#endif

public struct MainTabView: View {
    @EnvironmentObject var state: AppState
    @State private var selectedTab: Int = 0

    public init() {}

    public var body: some View {
        TabView(selection: $selectedTab) {
            TimelineView()
                .tabItem {
                    Label("Timeline", systemImage: "book.pages.fill")
                }
                .tag(0)

            CalendarView()
                .tabItem {
                    Label("Calendar", systemImage: "calendar")
                }
                .tag(1)

            HabitsView()
                .tabItem {
                    Label("Habits", systemImage: "checkmark.seal.fill")
                }
                .tag(2)

            InsightsView()
                .tabItem {
                    Label("Insights", systemImage: "chart.line.uptrend.xyaxis")
                }
                .tag(3)

            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape.fill")
                }
                .tag(4)
        }
        .sheet(isPresented: $state.showingEditor) {
            EditorView(entry: nil, template: state.selectedTemplate)
        }
        .sheet(item: $state.editingEntry) { entry in
            EditorView(entry: entry, template: nil)
        }
    }
}
