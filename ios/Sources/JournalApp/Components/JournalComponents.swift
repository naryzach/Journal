import SwiftUI
#if canImport(JournalKit)
import JournalKit
#endif

// MARK: - AppCard (18pt surfaceContainer card)

public struct AppCard<Content: View>: View {
    @Environment(\.journalPalette) private var palette
    let color: Color?
    let cornerRadius: CGFloat
    let content: Content

    public init(color: Color? = nil, cornerRadius: CGFloat = 18, @ViewBuilder content: () -> Content) {
        self.color = color
        self.cornerRadius = cornerRadius
        self.content = content()
    }

    public var body: some View {
        content
            .background(color ?? palette.surfaceContainer)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

// MARK: - Vector Mood Face Icon (Custom Canvas, No Raw Emojis!)

public struct VectorMoodIcon: View {
    @Environment(\.journalPalette) private var palette
    let mood: Mood
    var size: CGFloat = 18
    var tintOverride: Color? = nil

    public init(mood: Mood, size: CGFloat = 18, tintOverride: Color? = nil) {
        self.mood = mood
        self.size = size
        self.tintOverride = tintOverride
    }

    public init(level: Int, size: CGFloat = 18, tintOverride: Color? = nil) {
        self.mood = Mood.from(level: level)
        self.size = size
        self.tintOverride = tintOverride
    }

    public var body: some View {
        if mood != .none {
            let color = tintOverride ?? palette.moodColor(mood)
            Canvas { ctx, sz in
                let w = sz.width
                let h = sz.height
                let strokeW = max(1.4, w * 0.09)
                let rect = CGRect(x: strokeW / 2, y: strokeW / 2, width: w - strokeW, height: h - strokeW)
                ctx.stroke(Path(ellipseIn: rect), with: .color(color), lineWidth: strokeW)

                // Eyes
                let eyeR = max(1.1, w * 0.075)
                let leftEye = CGRect(x: w * 0.34 - eyeR, y: h * 0.39 - eyeR, width: eyeR * 2, height: eyeR * 2)
                let rightEye = CGRect(x: w * 0.66 - eyeR, y: h * 0.39 - eyeR, width: eyeR * 2, height: eyeR * 2)
                ctx.fill(Path(ellipseIn: leftEye), with: .color(color))
                ctx.fill(Path(ellipseIn: rightEye), with: .color(color))

                // Mouth expressing mood 1..5
                var mouth = Path()
                switch mood {
                case .awful:
                    // Deep frown
                    mouth.move(to: CGPoint(x: w * 0.28, y: h * 0.72))
                    mouth.addQuadCurve(to: CGPoint(x: w * 0.72, y: h * 0.72), control: CGPoint(x: w * 0.50, y: h * 0.48))
                case .bad:
                    // Gentle frown
                    mouth.move(to: CGPoint(x: w * 0.32, y: h * 0.69))
                    mouth.addQuadCurve(to: CGPoint(x: w * 0.68, y: h * 0.69), control: CGPoint(x: w * 0.50, y: h * 0.56))
                case .okay:
                    // Flat neutral line
                    mouth.move(to: CGPoint(x: w * 0.32, y: h * 0.65))
                    mouth.addLine(to: CGPoint(x: w * 0.68, y: h * 0.65))
                case .good:
                    // Warm smile
                    mouth.move(to: CGPoint(x: w * 0.30, y: h * 0.60))
                    mouth.addQuadCurve(to: CGPoint(x: w * 0.70, y: h * 0.60), control: CGPoint(x: w * 0.50, y: h * 0.76))
                case .great:
                    // Broad beaming smile
                    mouth.move(to: CGPoint(x: w * 0.25, y: h * 0.56))
                    mouth.addQuadCurve(to: CGPoint(x: w * 0.75, y: h * 0.56), control: CGPoint(x: w * 0.50, y: h * 0.86))
                case .none:
                    break
                }
                ctx.stroke(mouth, with: .color(color), style: StrokeStyle(lineWidth: strokeW, lineCap: .round))
            }
            .frame(width: size, height: size)
            .accessibilityLabel(mood.label)
        }
    }
}

public struct MoodPickerRow: View {
    @Environment(\.journalPalette) private var palette
    @Binding var selection: Mood
    var onPick: ((Mood) -> Void)? = nil

    public var body: some View {
        HStack(spacing: 10) {
            ForEach(Mood.ratedCases, id: \.self) { m in
                let isSelected = selection == m
                let c = palette.moodColor(m)
                Button {
                    let next: Mood = isSelected ? .none : m
                    selection = next
                    onPick?(next)
                } label: {
                    ZStack {
                        Circle()
                            .fill(isSelected ? c.opacity(0.22) : Color.clear)
                            .overlay(
                                Circle()
                                    .stroke(isSelected ? c : palette.outlineVariant, lineWidth: isSelected ? 2 : 1)
                            )
                        VectorMoodIcon(mood: m, size: 26, tintOverride: isSelected ? c : palette.onSurfaceVariant)
                    }
                    .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(m.label)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }
}

// MARK: - Harmonized TagChip & PersonChip (commit 7fbcc47)

public struct TagChip: View {
    @Environment(\.journalPalette) private var palette
    let tag: String
    var selected: Bool = false
    var showRemove: Bool = false
    var onTap: (() -> Void)? = nil

    private var display: String {
        if tag.hasPrefix("#") || tag.hasPrefix("+") { return tag }
        return "#\(tag)"
    }

    public var body: some View {
        let bg = selected ? palette.primaryContainer : palette.surfaceContainerHigh
        let fg = selected ? palette.onPrimaryContainer : palette.onSurfaceVariant
        let pill = HStack(spacing: 4) {
            if selected {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .semibold))
                    .accessibilityHidden(true)
            }
            Text(display)
                .font(.caption.weight(.medium))
                .lineLimit(1)
            if showRemove {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .accessibilityLabel("Remove")
            }
        }
        .foregroundStyle(fg)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(bg)
        .clipShape(Capsule())

        if let onTap = onTap {
            Button(action: onTap) { pill }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
        } else {
            pill
        }
    }
}

public struct PersonChip: View {
    @Environment(\.journalPalette) private var palette
    let person: String
    var selected: Bool = false
    var showRemove: Bool = false
    var onTap: (() -> Void)? = nil

    public var body: some View {
        let bg = selected ? palette.primaryContainer : palette.surfaceContainerHigh
        let fg = selected ? palette.onPrimaryContainer : palette.onSurfaceVariant
        let pill = HStack(spacing: 4) {
            if selected {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .semibold))
                    .accessibilityHidden(true)
            } else if !person.hasPrefix("+") {
                Image(systemName: "person")
                    .font(.system(size: 11, weight: .medium))
                    .accessibilityHidden(true)
            }
            Text(person)
                .font(.caption.weight(.medium))
                .lineLimit(1)
            if showRemove {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .semibold))
                    .accessibilityLabel("Remove")
            }
        }
        .foregroundStyle(fg)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(bg)
        .clipShape(Capsule())

        if let onTap = onTap {
            Button(action: onTap) { pill }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
        } else {
            pill
        }
    }
}

// MARK: - ColorDot & DateBadge

public struct ColorDot: View {
    let color: Color
    var size: CGFloat = 10

    public var body: some View {
        Circle()
            .fill(color)
            .frame(width: size, height: size)
    }
}

public struct DateBadge: View {
    @Environment(\.journalPalette) private var palette
    let epochDay: Int64

    public var body: some View {
        let (_, _, day) = EpochDay.components(for: epochDay)
        VStack(spacing: 1) {
            Text("\(day)")
                .font(.title3.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(palette.primary)
            Text(JournalFmt.weekdayShortUpper(epochDay: epochDay))
                .font(.caption2.weight(.medium))
                .foregroundStyle(palette.onSurfaceVariant)
        }
        // Large letters get smaller here before they break in two.
        .lineLimit(1)
        .minimumScaleFactor(0.4)
        .frame(width: 44)
    }
}

// MARK: - EntryCard (18pt surfaceContainer + 44pt DateBadge + Serif Title/Preview + 72pt Photo Thumb)

public struct EntryCard: View {
    @Environment(\.journalPalette) private var palette
    @Environment(\.writingStyle) private var writing
    let entry: JournalEntry
    let journalColor: Color?
    let photoURL: URL?
    var selected: Bool = false

    public var body: some View {
        let bg = selected ? palette.primaryContainer : palette.surfaceContainer
        HStack(alignment: .top, spacing: 8) {
            DateBadge(epochDay: entry.dayEpoch)

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    if let jc = journalColor {
                        ColorDot(color: jc, size: 8)
                    }
                    Text(JournalFmt.time(entry.createdAt, zoneId: entry.zoneId))
                        .font(.caption)
                        .foregroundStyle(palette.onSurfaceVariant)
                    if entry.starred {
                        Image(systemName: "star.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.tertiary)
                    }
                    VectorMoodIcon(mood: entry.mood, size: 15)
                }

                if !entry.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(entry.title)
                        .font(writing.font(size: 16, weight: .semibold))
                        .foregroundStyle(palette.onSurface)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }

                let prev = entry.preview
                if !prev.isEmpty {
                    Text(prev)
                        .font(writing.font(size: 14))
                        .foregroundStyle(palette.onSurfaceVariant)
                        .lineLimit(entry.title.isEmpty ? 4 : 2)
                        .multilineTextAlignment(.leading)
                } else if entry.title.isEmpty {
                    Text(entry.photos.count > 0 ? "Photo" : (entry.audioNotes.count > 0 ? "Voice note" : "Empty entry"))
                        .font(.subheadline)
                        .foregroundStyle(palette.outline)
                }

                let hasMeta = !entry.photos.isEmpty || !entry.audioNotes.isEmpty || !entry.placeName.isEmpty || !entry.people.isEmpty || !entry.tags.isEmpty
                if hasMeta {
                    FlowLayout(horizontalSpacing: 6, verticalSpacing: 4) {
                        if !entry.photos.isEmpty {
                            MetaBadge(icon: "photo", text: "\(entry.photos.count)")
                        }
                        if !entry.audioNotes.isEmpty {
                            MetaBadge(icon: "waveform", text: "\(entry.audioNotes.count)")
                        }
                        if !entry.placeName.isEmpty {
                            MetaBadge(icon: "mappin", text: entry.placeName)
                        }
                        ForEach(Array(entry.people.prefix(2)), id: \.self) { p in
                            PersonChip(person: p)
                        }
                        if entry.people.count > 2 {
                            Text("+\(entry.people.count - 2)")
                                .font(.caption2)
                                .foregroundStyle(palette.onSurfaceVariant)
                        }
                        ForEach(Array(entry.tags.prefix(3)), id: \.self) { t in
                            TagChip(tag: t)
                        }
                        if entry.tags.count > 3 {
                            Text("+\(entry.tags.count - 3)")
                                .font(.caption2)
                                .foregroundStyle(palette.onSurfaceVariant)
                        }
                    }
                    .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let url = photoURL {
                PhotoThumbnailView(url: url, size: CGSize(width: 72, height: 72), cornerRadius: 12)
            }
        }
        .padding(.leading, 8)
        .padding(.trailing, 12)
        .padding(.vertical, 12)
        .background(bg)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

private struct MetaBadge: View {
    @Environment(\.journalPalette) private var palette
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 11))
            Text(text)
                .font(.caption)
                .lineLimit(1)
        }
        .foregroundStyle(palette.onSurfaceVariant)
    }
}

// MARK: - StatTile, SectionHeader, EmptyStateView

public struct StatTile: View {
    @Environment(\.journalPalette) private var palette
    let label: String
    let value: String
    var sub: String? = nil
    var accent: Color? = nil

    public var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(palette.onSurfaceVariant)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(value)
                .font(.title2.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(accent ?? palette.onSurface)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            if let sub = sub {
                Text(sub)
                    .font(.caption2)
                    .foregroundStyle(palette.onSurfaceVariant)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(palette.surfaceContainer)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

public struct SectionHeader: View {
    @Environment(\.journalPalette) private var palette
    let title: String

    public var body: some View {
        Text(title)
            .font(.headline.weight(.semibold))
            .foregroundStyle(palette.onSurface)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 16)
            .padding(.bottom, 4)
    }
}

public struct EmptyStateView: View {
    @Environment(\.journalPalette) private var palette
    let icon: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    public var body: some View {
        VStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 44))
                .foregroundStyle(palette.outline)
                .accessibilityHidden(true)
            Text(title)
                .font(.headline.weight(.semibold))
                .foregroundStyle(palette.onSurface)
                .multilineTextAlignment(.center)
            Text(message)
                .font(.subheadline)
                .foregroundStyle(palette.onSurfaceVariant)
                .multilineTextAlignment(.center)
            if let actionTitle = actionTitle, let action = action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(palette.primary)
                        .foregroundStyle(palette.onPrimary)
                        .clipShape(Capsule())
                }
                .padding(.top, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(32)
    }
}

// MARK: - SwiftUI FlowLayout (iOS 16+)

public struct FlowLayout: Layout {
    public var horizontalSpacing: CGFloat
    public var verticalSpacing: CGFloat

    public init(horizontalSpacing: CGFloat = 8, verticalSpacing: CGFloat = 6) {
        self.horizontalSpacing = horizontalSpacing
        self.verticalSpacing = verticalSpacing
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowH: CGFloat = 0
        var totalW: CGFloat = 0

        for sub in subviews {
            let sz = size(of: sub, within: maxW)
            if x > 0 && x + sz.width > maxW {
                x = 0
                y += rowH + verticalSpacing
                rowH = 0
            }
            rowH = max(rowH, sz.height)
            x += sz.width + horizontalSpacing
            totalW = max(totalW, min(maxW, x - horizontalSpacing))
        }
        return CGSize(width: proposal.width ?? totalW, height: y + rowH)
    }

    /// A long tag or place is cut off at the end of the row instead of running out of it.
    private func size(of view: LayoutSubview, within width: CGFloat) -> CGSize {
        let ideal = view.sizeThatFits(.unspecified)
        return ideal.width <= width ? ideal : view.sizeThatFits(ProposedViewSize(width: width, height: nil))
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowH: CGFloat = 0

        for sub in subviews {
            let sz = size(of: sub, within: bounds.width)
            if x > bounds.minX && x + sz.width > bounds.maxX {
                x = bounds.minX
                y += rowH + verticalSpacing
                rowH = 0
            }
            sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(sz))
            rowH = max(rowH, sz.height)
            x += sz.width + horizontalSpacing
        }
    }
}
