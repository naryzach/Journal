import SwiftUI
#if canImport(JournalKit)
import JournalKit
#endif

// MARK: - Horizontally Scrollable Writing Days Heatmap (Full History + Legend)

public struct HeatmapChartView: View {
    @Environment(\.journalPalette) private var palette
    let wordsPerDay: [Int64: Int]
    let today: Int64
    let weeks: Int
    let weekStartIso: Int

    private let cell: CGFloat = 13
    private let gap: CGFloat = 3

    public var body: some View {
        let typical = JournalAnalytics.typicalWords(wordsPerDay)
        let startDay = JournalAnalytics.heatmapStart(today: today, weeks: weeks, weekStartIso: weekStartIso)
        let totalHeight = 7 * cell + 6 * gap
        // One picture of ten years would be wider than the graphics chip can draw.
        let parts = Array(stride(from: 0, to: weeks, by: 26))

        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: gap) {
                  ForEach(parts, id: \.self) { first in
                    let count = min(26, weeks - first)
                    Canvas { ctx, _ in
                        for w in 0..<count {
                            for d in 0..<7 {
                                let day = startDay + Int64((first + w) * 7 + d)
                                if day > today { continue }
                                let words = wordsPerDay[day] ?? 0
                                let level = JournalAnalytics.heatLevel(words: words, typical: typical)
                                let x = CGFloat(w) * (cell + gap)
                                let y = CGFloat(d) * (cell + gap)
                                let rect = CGRect(x: x, y: y, width: cell, height: cell)
                                let path = Path(roundedRect: rect, cornerRadius: cell * 0.25)
                                ctx.fill(path, with: .color(palette.heat[max(0, min(4, level))]))
                            }
                        }
                    }
                    .frame(width: CGFloat(count) * (cell + gap) - gap, height: totalHeight)
                  }
                    Color.clear.frame(width: 1, height: 1).id("heatmap-end")
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Calendar of the days you wrote on")
            .onAppear {
                proxy.scrollTo("heatmap-end", anchor: .trailing)
            }
            .onChange(of: weeks) { _ in
                proxy.scrollTo("heatmap-end", anchor: .trailing)
            }
        }
    }
}

public struct HeatLegendView: View {
    @Environment(\.journalPalette) private var palette

    public var body: some View {
        HStack(spacing: 4) {
            Text("Less")
                .font(.caption2)
                .foregroundStyle(palette.onSurfaceVariant)
            ForEach(0..<5, id: \.self) { idx in
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(palette.heat[idx])
                    .frame(width: 11, height: 11)
            }
            Text("More")
                .font(.caption2)
                .foregroundStyle(palette.onSurfaceVariant)
        }
    }
}

// MARK: - Mood Trend Line Chart (1..5 guides + primary curve + semantic mood dots)

public struct MoodLineChartView: View {
    @Environment(\.journalPalette) private var palette
    let points: [MoodPoint]
    let fromDay: Int64
    let toDay: Int64

    public var body: some View {
        Canvas { ctx, size in
            let padV: CGFloat = 8
            let h = size.height - 2 * padV
            func y(_ v: Double) -> CGFloat {
                padV + CGFloat(h * (1.0 - (v - 1.0) / 4.0))
            }

            // Faint horizontal guide lines for moods 1..5
            for lvl in 1...5 {
                let yy = y(Double(lvl))
                var line = Path()
                line.move(to: CGPoint(x: 0, y: yy))
                line.addLine(to: CGPoint(x: size.width, y: yy))
                ctx.stroke(line, with: .color(palette.outlineVariant.opacity(lvl == 3 ? 0.9 : 0.45)), lineWidth: 1)
            }

            guard !points.isEmpty else { return }
            let span = CGFloat(max(1, toDay - fromDay))
            func x(_ day: Int64) -> CGFloat {
                let frac = max(0, min(1, CGFloat(day - fromDay) / span))
                return frac * (size.width - 8) + 4
            }

            if points.count > 1 {
                var path = Path()
                for (i, p) in points.enumerated() {
                    let pt = CGPoint(x: x(p.epochDay), y: y(p.average))
                    if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                }
                ctx.stroke(path, with: .color(palette.primary), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }

            for p in points {
                let lvl = max(1, min(5, Int(p.average.rounded())))
                let r: CGFloat = 3.5
                let pt = CGPoint(x: x(p.epochDay), y: y(p.average))
                let dot = CGRect(x: pt.x - r, y: pt.y - r, width: r * 2, height: r * 2)
                ctx.fill(Path(ellipseIn: dot), with: .color(palette.moodColor(level: lvl)))
            }
        }
        .frame(height: 120)
        .accessibilityElement()
        .accessibilityLabel("Line of your mood over time")
    }
}

// MARK: - Horizontal Bar & Vertical Column Bars

public struct HBarView: View {
    @Environment(\.journalPalette) private var palette
    let label: String
    let value: Int
    let maxVal: Int
    let valueText: String
    let color: Color

    public var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(palette.onSurface)
                .lineLimit(1)
                .frame(width: 96, alignment: .leading)

            GeometryReader { geo in
                let fraction: CGFloat = maxVal > 0 ? max(0.02, min(1.0, CGFloat(value) / CGFloat(maxVal))) : 0
                ZStack(alignment: .leading) {
                    Capsule().fill(palette.surfaceContainerHigh)
                    if value > 0 {
                        Capsule()
                            .fill(color)
                            .frame(width: geo.size.width * fraction)
                    }
                }
            }
            .frame(height: 14)

            Text(valueText)
                .font(.caption.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(palette.onSurfaceVariant)
                .frame(width: 44, alignment: .trailing)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

public struct ColumnBarsView: View {
    @Environment(\.journalPalette) private var palette
    let labels: [String]
    let values: [Int]
    var barHeight: CGFloat = 84
    var accentColor: Color? = nil

    public var body: some View {
        let maxVal = max(1, values.max() ?? 1)
        let accent = accentColor ?? palette.primary
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(Array(labels.enumerated()), id: \.offset) { idx, label in
                let v = idx < values.count ? values[idx] : 0
                let isBest = v == maxVal && v > 0
                VStack(spacing: 4) {
                    Text("\(v)")
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(isBest ? accent : palette.onSurfaceVariant)
                    ZStack(alignment: .bottom) {
                        Color.clear.frame(height: barHeight)
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isBest ? accent : accent.opacity(0.35))
                            .frame(height: v == 0 ? 3 : max(4, barHeight * CGFloat(v) / CGFloat(maxVal)))
                            .padding(.horizontal, 4)
                    }
                    Text(label)
                        .font(.caption2.weight(isBest ? .bold : .regular))
                        .foregroundStyle(isBest ? accent : palette.onSurface)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
            }
        }
    }
}
