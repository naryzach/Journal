import SwiftUI
#if canImport(JournalKit)
import JournalKit
#endif

private struct DaySummary {
    let entries: Int
    let words: Int
    let avgMood: Double?
}

/// Custom Month Grid CalendarView (matches Android `CalendarScreen.kt` + commit 0ed99a4):
/// - Navigable/swipeable month grid with writing-heat shading (0..4)
/// - 6pt mood dot at bottom-center
/// - 5pt `#10B981` habit completion dot at top-right
/// - Configurable week start day
/// - Month summary line
/// - Day Habits Card with inline Yes/No toggle & `-`/`+` numeric steppers
/// - Write for Selected Day (respecting `selectedDay`!)
public struct CalendarView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.journalPalette) private var palette

    @State private var selectedDay: Int64 = EpochDay.today()
    @State private var displayedYear: Int
    @State private var displayedMonth: Int

    public init() {
        let (y, m, _) = EpochDay.components(for: EpochDay.today())
        _displayedYear = State(initialValue: y)
        _displayedMonth = State(initialValue: m)
    }

    private var today: Int64 { appState.today }
    private var weekStartIso: Int { appState.settings.effectiveWeekStartIso }

    private var byDay: [Int64: DaySummary] {
        appState.once("calendar days") {
            appState.entriesByDay.mapValues { list in
                let rated = list.filter { $0.mood != .none }
                let avg: Double? = rated.isEmpty ? nil : Double(rated.reduce(0) { $0 + $1.mood.rawValue }) / Double(rated.count)
                return DaySummary(entries: list.count, words: list.reduce(0) { $0 + $1.wordCount }, avgMood: avg)
            }
        }
    }

    private var completedHabitDays: Set<Int64> {
        appState.once("habit days") { Set(appState.habitRecords.filter(\.completed).map(\.dayEpoch)) }
    }

    private var dayEntries: [JournalEntry] { (appState.entriesByDay[selectedDay] ?? []).reversed() }

    private var dayHabits: [HabitProgress] {
        appState.habitProgress(forDay: selectedDay)
    }

    public var body: some View {
        let map = byDay
        let typical = appState.once("typical words") { JournalAnalytics.typicalWords(map.mapValues(\.words)) }
        let habitDays = completedHabitDays

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // Weekday headers
                    HStack(spacing: 4) {
                        ForEach(Weekday.week(from: weekStartIso)) { weekday in
                            Text(weekday.letter)
                                .accessibilityLabel(weekday.name)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(palette.onSurfaceVariant)
                                .frame(maxWidth: .infinity)
                        }
                    }

                    // Swipeable Month Grid
                    monthGrid(byDay: map, typical: typical, habitDays: habitDays)
                        .gesture(
                            DragGesture(minimumDistance: 36, coordinateSpace: .local)
                                .onEnded { value in
                                    guard abs(value.translation.width) > abs(value.translation.height) else { return }
                                    if value.translation.width < -40 { stepMonth(by: 1) }
                                    else if value.translation.width > 40 { stepMonth(by: -1) }
                                }
                        )

                    // Month summary line
                    monthSummaryLine(byDay: map, habitDays: habitDays)

                    // Selected day header + Write for selected day button
                    HStack {
                        Text(JournalFmt.relativeDay(epochDay: selectedDay, today: today))
                            .font(.headline.weight(.semibold))
                            .foregroundStyle(palette.onSurface)
                        Spacer()
                        Button {
                            appState.openNewEntry(journalId: appState.selectedNotebookId, dayEpoch: selectedDay)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "pencil")
                                Text("Write")
                            }
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(palette.primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .overlay(Capsule().stroke(palette.outline, lineWidth: 1))
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 4)

                    // Day Habits Card
                    if !dayHabits.isEmpty {
                        dayHabitsCard
                    }

                    // Day Entries
                    if dayEntries.isEmpty {
                        Text(selectedDay > today ? "That day hasn't happened yet." : "Nothing written on this day.")
                            .font(.subheadline)
                            .foregroundStyle(palette.onSurfaceVariant)
                            .padding(.vertical, 8)
                    } else {
                        ForEach(dayEntries) { entry in
                            let jc = appState.notebooks.count > 1 ? appState.notebook(for: entry.journalId).map { Color(argb: $0.color) } : nil
                            let thumb = entry.firstPhoto.map { appState.mediaURL(for: $0.fileName) }
                            NavigationLink {
                                EntryDetailView(entryId: entry.id)
                            } label: {
                                EntryCard(entry: entry, journalColor: jc, photoURL: thumb)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .background(palette.background.ignoresSafeArea())
            .navigationTitle(JournalFmt.monthYear(year: displayedYear, month: displayedMonth))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button { stepMonth(by: -1) } label: { Image(systemName: "chevron.left") }
                        .accessibilityLabel("Previous month")
                    Button { stepMonth(by: 1) } label: { Image(systemName: "chevron.right") }
                        .accessibilityLabel("Next month")
                    Button {
                        select(today)
                    } label: {
                        Image(systemName: "calendar.badge.clock")
                    }
                    .accessibilityLabel("Today")
                }
            }
            .onChange(of: appState.today) { [before = appState.today] now in
                // Past midnight the page moves on, unless the user is looking at another day.
                if selectedDay == before { select(now) }
            }
        }
    }

    private func select(_ day: Int64) {
        selectedDay = day
        let (y, m, _) = EpochDay.components(for: day)
        displayedYear = y
        displayedMonth = m
    }

    // MARK: - Month Grid

    private func monthGrid(byDay: [Int64: DaySummary], typical: Int, habitDays: Set<Int64>) -> some View {
        let rows = JournalAnalytics.monthGrid(year: displayedYear, month: displayedMonth, weekStartIso: weekStartIso)
        return VStack(spacing: 4) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, week in
                HStack(spacing: 4) {
                    ForEach(Array(week.enumerated()), id: \.offset) { _, maybeDay in
                        if let day = maybeDay {
                            dayCell(day: day, info: byDay[day], typical: typical, hasHabits: habitDays.contains(day))
                        } else {
                            Color.clear
                                .frame(maxWidth: .infinity)
                                .aspectRatio(1, contentMode: .fit)
                        }
                    }
                }
            }
        }
    }

    private func dayCell(day: Int64, info: DaySummary?, typical: Int, hasHabits: Bool) -> some View {
        let (_, _, dayOfMonth) = EpochDay.components(for: day)
        let level = info == nil ? 0 : JournalAnalytics.heatLevel(words: max(1, info!.words), typical: typical)
        let isSelected = day == selectedDay
        let isToday = day == today
        let bg = info != nil ? palette.heat[max(1, level)] : palette.surfaceContainerLow
        let textColor: Color = info != nil
            ? (level >= 3 ? palette.surface : palette.onSurface)
            : palette.onSurfaceVariant

        return Button {
            selectedDay = day
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(bg)
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .stroke(
                                isSelected ? palette.primary : (isToday ? palette.outline : Color.clear),
                                lineWidth: isSelected ? 2 : 1
                            )
                    )

                // Top-right 5pt #10B981 habit completion dot (commit 0ed99a4)
                if hasHabits {
                    VStack {
                        HStack {
                            Spacer()
                            Circle()
                                .fill(palette.habitDot)
                                .frame(width: 5, height: 5)
                                .padding(.top, 4)
                                .padding(.trailing, 4)
                        }
                        Spacer()
                    }
                }

                Text("\(dayOfMonth)")
                    .font(.subheadline.weight(isToday || isSelected ? .bold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .foregroundStyle(textColor)

                // Bottom-center 6pt mood dot
                if let avgMood = info?.avgMood {
                    VStack {
                        Spacer()
                        Circle()
                            .fill(palette.moodColor(level: Int(avgMood.rounded())))
                            .frame(width: 6, height: 6)
                            .padding(.bottom, 4)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .aspectRatio(1, contentMode: .fit)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            JournalFmt.fullDate(epochDay: day)
                + (info.map { ", " + JournalFmt.count($0.entries, "entry") } ?? "")
                + (hasHabits ? ", habits done" : "")
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func monthSummaryLine(byDay: [Int64: DaySummary], habitDays: Set<Int64>) -> some View {
        let inMonth = byDay.filter { day, _ in
            let (y, m, _) = EpochDay.components(for: day)
            return y == displayedYear && m == displayedMonth
        }
        let habitsInMonth = habitDays.filter { day in
            let (y, m, _) = EpochDay.components(for: day)
            return y == displayedYear && m == displayedMonth
        }.count
        let habitSuffix = habitsInMonth > 0 ? "  ·  \(JournalFmt.count(habitsInMonth, "habit day"))" : ""

        let text: String
        if inMonth.isEmpty && habitsInMonth == 0 {
            text = "No entries this month"
        } else if inMonth.isEmpty {
            text = JournalFmt.count(habitsInMonth, "habit day")
        } else {
            let entryCount = inMonth.values.reduce(0) { $0 + $1.entries }
            let wordTotal = inMonth.values.reduce(0) { $0 + $1.words }
            text = "\(JournalFmt.count(entryCount, "entry")) on \(JournalFmt.count(inMonth.count, "day"))  ·  \(JournalFmt.words(wordTotal)) words\(habitSuffix)"
        }

        return Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(palette.onSurfaceVariant)
            .padding(.top, 2)
    }

    private var dayHabitsCard: some View {
        let completedCount = dayHabits.filter(\.isCompleted).count
        return AppCard(color: palette.surfaceContainerLow) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(palette.habitDot)
                            .frame(width: 8, height: 8)
                        Text("Habits")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.onSurface)
                    }
                    Spacer()
                    Text("\(completedCount) of \(dayHabits.count) done")
                        .font(.caption)
                        .foregroundStyle(palette.onSurfaceVariant)
                }

                ForEach(dayHabits) { hp in
                    let habit = hp.habit
                    let hColor = Color(argb: habit.color)
                    let isDone = hp.isCompleted
                    HStack(spacing: 10) {
                        Text(habit.icon)
                            .font(.title3)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(habit.name)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(palette.onSurface)
                            if habit.type == .numeric {
                                Text(JournalFmt.amount(hp))
                                    .font(.caption.weight(isDone ? .semibold : .regular))
                                    .foregroundStyle(palette.onSurfaceVariant)
                            }
                        }
                        Spacer(minLength: 4)
                        HabitControls(progress: hp, day: selectedDay, size: 28)
                    }
                    .padding(.leading, 10)
                    .padding(.trailing, 4)
                    .padding(.vertical, 2)
                    .background(isDone ? hColor.opacity(0.12) : palette.surfaceContainerHighest.opacity(0.45))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .padding(14)
        }
    }

    private func stepMonth(by delta: Int) {
        var m = displayedMonth + delta
        var y = displayedYear
        while m > 12 { m -= 12; y += 1 }
        while m < 1 { m += 12; y -= 1 }
        displayedMonth = m
        displayedYear = y
    }
}
