import SwiftUI
import Charts
#if canImport(JournalKit)
import JournalKit
#endif

public struct InsightsView: View {
    @EnvironmentObject var state: AppState

    public init() {}

    private var stats: JournalStats {
        JournalAnalytics.computeStats(entries: state.entries)
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // Streaks & Stats Grid
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        StatTile(title: "Writing Streak", value: "\(stats.currentStreakDays) days", icon: "flame.fill", color: .orange)
                        StatTile(title: "Longest Streak", value: "\(stats.longestStreakDays) days", icon: "trophy.fill", color: .yellow)
                        StatTile(title: "Total Entries", value: "\(stats.totalEntries)", icon: "book.pages.fill", color: .blue)
                        StatTile(title: "Words Written", value: "\(stats.totalWords)", icon: "text.word.spacing", color: .purple)
                    }

                    // Mood Distribution
                    if !stats.moodDistribution.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Mood Overview")
                                .font(.headline)

                            let moodList = [Mood.great, Mood.good, Mood.okay, Mood.bad, Mood.awful].compactMap { m -> (mood: Mood, count: Int)? in
                                guard let count = stats.moodDistribution[m], count > 0 else { return nil }
                                return (m, count)
                            }

                            Chart {
                                ForEach(moodList, id: \.mood) { item in
                                    BarMark(
                                        x: .value("Count", item.count),
                                        y: .value("Mood", "\(item.mood.emoji) \(item.mood.label)")
                                    )
                                    .foregroundStyle(Color.blue.gradient)
                                }
                            }
                            .frame(height: CGFloat(max(120, moodList.count * 30)))
                            .chartXAxis {
                                AxisMarks(position: .bottom)
                            }
                        }
                        .padding()
                        .background(Color(UIColor.secondarySystemBackground))
                        .cornerRadius(14)
                    }

                    // Top Tags
                    if !stats.topTags.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Top Tags")
                                .font(.headline)

                            FlowLayout(spacing: 8) {
                                ForEach(stats.topTags.prefix(8), id: \.tag) { item in
                                    HStack(spacing: 4) {
                                        Text("#\(item.tag)")
                                            .fontWeight(.medium)
                                        Text("(\(item.count))")
                                            .foregroundColor(.secondary)
                                    }
                                    .font(.subheadline)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Color.blue.opacity(0.12))
                                    .foregroundColor(.blue)
                                    .cornerRadius(8)
                                }
                            }
                        }
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(UIColor.secondarySystemBackground))
                        .cornerRadius(14)
                    }

                    // Top People Mentioned
                    if !stats.topPeople.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("People Mentioned")
                                .font(.headline)

                            FlowLayout(spacing: 8) {
                                ForEach(stats.topPeople.prefix(8), id: \.person) { item in
                                    HStack(spacing: 4) {
                                        Text("@\(item.person)")
                                            .fontWeight(.medium)
                                        Text("(\(item.count))")
                                            .foregroundColor(.secondary)
                                    }
                                    .font(.subheadline)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Color.purple.opacity(0.12))
                                    .foregroundColor(.purple)
                                    .cornerRadius(8)
                                }
                            }
                        }
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(UIColor.secondarySystemBackground))
                        .cornerRadius(14)
                    }
                }
                .padding()
            }
            .navigationTitle("Insights")
        }
    }
}

private struct StatTile: View {
    let title: String
    let value: String
    let icon: String
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon)
                .foregroundColor(color)
                .font(.title2)
            Text(title)
                .font(.caption)
                .foregroundColor(.secondary)
            Text(value)
                .font(.headline)
                .fontWeight(.bold)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(UIColor.secondarySystemBackground))
        .cornerRadius(14)
    }
}

private struct FlowLayout: Layout {
    var spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 0
        var height: CGFloat = 0
        var x: CGFloat = 0
        var rowHeight: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > width && x > 0 {
                x = 0
                height += rowHeight + spacing
                rowHeight = 0
            }
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
        return CGSize(width: width, height: height + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x + size.width > bounds.maxX && x > bounds.minX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            view.place(at: CGPoint(x: x, y: y), proposal: .unspecified)
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
    }
}
