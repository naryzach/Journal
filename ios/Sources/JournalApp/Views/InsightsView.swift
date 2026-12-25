import SwiftUI
#if canImport(JournalKit)
import JournalKit
#endif

private enum InsightsRange: String, CaseIterable {
    case month = "30d"
    case quarter = "90d"
    case year = "1y"
    case all = "All"

    var fullLabel: String {
        switch self {
        case .month: return "30 days"
        case .quarter: return "90 days"
        case .year: return "1 year"
        case .all: return "All time"
        }
    }

    var days: Int64? {
        switch self {
        case .month: return 30
        case .quarter: return 90
        case .year: return 365
        case .all: return nil
        }
    }
}

/// Insights Screen matching Android `InsightsScreen.kt`:
/// - Time range chips (`30d`, `90d`, `1y`, `All`)
/// - 2x2 Stat Grid (Current streak, Longest streak, Entries, Words)
/// - Horizontally scrollable Writing Days Heatmap (full history + Less..More legend)
/// - Mood Trend Line Chart + Average Mood + 5..1 distribution bars
/// - When You Write (weekday columns + time-of-day bars)
/// - Journals breakdown + tappable Top Tags & Top People
public struct InsightsView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.journalPalette) private var palette

    @State private var range: InsightsRange = .quarter
    @State private var filteredTarget: FilteredListTarget? = nil

    public init() {}

    public var body: some View {
        let all = appState.activeEntries
        let today = EpochDay.today()

        NavigationStack {
            Group {
                if all.isEmpty {
                    ScrollView {
                        EmptyStateView(
                            icon: "chart.xyaxis.line",
                            title: "Nothing to show yet",
                            message: "Write a few entries and your streaks, moods, and writing patterns will show up here."
                        )
                    }
                } else {
                    insightsBody(all: all, today: today)
                }
            }
            .background(palette.background.ignoresSafeArea())
            .navigationTitle("Insights")
            .sheet(item: $filteredTarget) { target in
                NavigationStack {
                    FilteredEntriesListView(target: target)
                        .environmentObject(appState)
                        .journalTheme(appState.settings)
                }
            }
        }
    }

    private func insightsBody(all: [JournalEntry], today: Int64) -> some View {
        let earliestDay = all.map(\.dayEpoch).min() ?? today
        let fromDay = range.days.map { today - $0 + 1 } ?? earliestDay
        let inRange = all.filter { $0.dayEpoch >= fromDay }
        let allDays = Set(all.map(\.dayEpoch))
        let streaks = JournalAnalytics.streaks(days: allDays, today: today)
        let totalWords = inRange.reduce(0) { $0 + $1.wordCount }
        let perDay = JournalAnalytics.wordsPerDay(all)
        let weekStartIso = appState.settings.effectiveWeekStartIso
        let heatmapWeeks = max(26, min(520, Int(((max(0, today - earliestDay)) + 6) / 7 + 2)))
        let statsInRange = JournalAnalytics.computeStats(entries: inRange, today: today)

        return ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                // Range chips
                HStack(spacing: 8) {
                    ForEach(InsightsRange.allCases, id: \.self) { r in
                        let sel = range == r
                        Button {
                            range = r
                        } label: {
                            Text(r.fullLabel)
                                .font(.caption.weight(.medium))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(sel ? palette.primaryContainer : palette.surfaceContainerHigh)
                                .foregroundStyle(sel ? palette.onPrimaryContainer : palette.onSurfaceVariant)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }

                // 2x2 Stat Grid
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    StatTile(
                        label: "Current streak",
                        value: JournalFmt.count(streaks.current, "day"),
                        sub: streaks.current > 0 ? "keep it going" : "write today to start one",
                        accent: streaks.current > 0 ? palette.primary : nil
                    )
                    StatTile(
                        label: "Longest streak",
                        value: JournalFmt.count(streaks.longest, "day"),
                        sub: "of \(JournalFmt.count(streaks.writingDays, "writing day"))"
                    )
                    StatTile(
                        label: "Entries",
                        value: "\(inRange.count)",
                        sub: range == .all ? "all time" : "in the last \(range.fullLabel)"
                    )
                    StatTile(
                        label: "Words",
                        value: JournalFmt.words(totalWords),
                        sub: inRange.isEmpty ? nil : "\(totalWords / inRange.count) per entry"
                    )
                }
                .padding(.top, 4)

                // Writing Days Heatmap
                SectionHeader(title: "Writing days")
                AppCard {
                    VStack(spacing: 8) {
                        HeatmapChartView(wordsPerDay: perDay, today: today, weeks: heatmapWeeks, weekStartIso: weekStartIso)
                        HStack {
                            Text("Scroll back for history")
                                .font(.caption2)
                                .foregroundStyle(palette.onSurfaceVariant)
                            Spacer()
                            HeatLegendView()
                        }
                    }
                    .padding(14)
                }

                // Mood Trend Line + Distribution
                SectionHeader(title: "Mood")
                AppCard {
                    let rated = inRange.filter { $0.mood != .none }
                    VStack(alignment: .leading, spacing: 10) {
                        if rated.isEmpty {
                            Text("Add a mood to your entries in the editor to see how you've been feeling.")
                                .font(.subheadline)
                                .foregroundStyle(palette.onSurfaceVariant)
                        } else {
                            let avg = JournalAnalytics.averageMood(inRange) ?? 3.0
                            let avgMood = Mood.from(level: max(1, min(5, Int(avg.rounded()))))
                            let rawSeries = JournalAnalytics.moodSeries(inRange, fromDay: fromDay, toDay: today)
                            let series = JournalAnalytics.smooth(rawSeries, window: range == .month ? 3 : 7)

                            HStack(spacing: 10) {
                                VectorMoodIcon(mood: avgMood, size: 28)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Average: \(avgMood.label)")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(palette.onSurface)
                                    Text(String(format: "%.1f out of 5 across %@", avg, JournalFmt.count(rated.count, "rated entry")))
                                        .font(.caption)
                                        .foregroundStyle(palette.onSurfaceVariant)
                                }
                            }

                            MoodLineChartView(points: series, fromDay: fromDay, toDay: today)

                            let dist = JournalAnalytics.moodDistribution(inRange)
                            let maxD = max(1, dist.max() ?? 1)
                            ForEach((1...5).reversed(), id: \.self) { level in
                                HBarView(
                                    label: Mood.from(level: level).label,
                                    value: dist[level - 1],
                                    maxVal: maxD,
                                    valueText: "\(dist[level - 1])",
                                    color: palette.moodColor(level: level)
                                )
                            }
                        }
                    }
                    .padding(14)
                }

                // When You Write
                SectionHeader(title: "When you write")
                AppCard {
                    VStack(spacing: 14) {
                        let byWeekday = JournalAnalytics.byWeekday(inRange)
                        let isoShort = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
                        let order = (0..<7).map { (weekStartIso - 1 + $0) % 7 }
                        ColumnBarsView(
                            labels: order.map { isoShort[$0] },
                            values: order.map { byWeekday[$0] }
                        )

                        let byTime = JournalAnalytics.byTimeOfDay(inRange)
                        let maxT = max(1, byTime.values.max() ?? 1)
                        VStack(spacing: 4) {
                            ForEach(TimeOfDay.allCases, id: \.self) { tod in
                                let c = byTime[tod] ?? 0
                                HBarView(label: tod.rawValue, value: c, maxVal: maxT, valueText: "\(c)", color: palette.secondary)
                            }
                        }
                    }
                    .padding(14)
                }

                // Top Tags (tappable!)
                if !statsInRange.topTags.isEmpty {
                    SectionHeader(title: "Most-used tags")
                    AppCard {
                        let top = Array(statsInRange.topTags.prefix(8))
                        let maxC = max(1, top.first?.count ?? 1)
                        VStack(spacing: 4) {
                            ForEach(top, id: \.tag) { item in
                                Button {
                                    filteredTarget = .tag(item.tag)
                                } label: {
                                    HBarView(label: "#\(item.tag)", value: item.count, maxVal: maxC, valueText: "\(item.count)", color: palette.tertiary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(14)
                    }
                }

                // Top People (tappable!)
                if !statsInRange.topPeople.isEmpty {
                    SectionHeader(title: "People mentioned most")
                    AppCard {
                        let top = Array(statsInRange.topPeople.prefix(8))
                        let maxC = max(1, top.first?.count ?? 1)
                        VStack(spacing: 4) {
                            ForEach(top, id: \.person) { item in
                                Button {
                                    filteredTarget = .person(item.person)
                                } label: {
                                    HBarView(label: item.person, value: item.count, maxVal: maxC, valueText: "\(item.count)", color: palette.primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(14)
                    }
                }

                // Journals breakdown
                if appState.notebooks.count > 1 {
                    SectionHeader(title: "Journals")
                    AppCard {
                        let counts = Dictionary(grouping: inRange, by: \.journalId).mapValues(\.count)
                        let maxJ = max(1, counts.values.max() ?? 1)
                        VStack(spacing: 4) {
                            ForEach(appState.notebooks) { nb in
                                let c = counts[nb.id] ?? 0
                                HBarView(label: nb.name, value: c, maxVal: maxJ, valueText: "\(c)", color: Color(argb: nb.color))
                            }
                        }
                        .padding(14)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
    }
}
