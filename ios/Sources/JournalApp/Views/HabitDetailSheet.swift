import SwiftUI
#if canImport(JournalKit)
import JournalKit
#endif

/// Full Habit Detail Sheet matching Android `HabitDetailSheet.kt`:
/// - 2x2 stats grid (Current Streak, Best Streak, 30-Day Rate, Total Check-offs)
/// - Numeric Volume & Averages card (Total Logged, Daily Average, Best Day)
/// - Mon–Sun Weekly Pattern bar chart
/// - Interactive Month Heatmap Calendar with day editor (value, quick steppers, notes)
/// - Edit / Archive / Unarchive / Delete actions
public struct HabitDetailSheet: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.journalPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let progress: HabitProgress
    let records: [HabitRecord]
    let onToggleDay: (Int64) -> Void
    let onSetValue: (Int64, Double, String) -> Void
    let onEdit: () -> Void
    let onArchive: (Bool) -> Void
    let onDelete: () -> Void

    @State private var displayYear: Int
    @State private var displayMonth: Int
    @State private var editingDayEpoch: Int64? = nil
    @State private var confirmingDelete = false

    private var habit: Habit { progress.habit }
    private var habitColor: Color { Color(argb: habit.color) }
    private var today: Int64 { appState.today }
    private var weekdays: [Weekday] { Weekday.week(from: appState.settings.effectiveWeekStartIso) }

    public init(
        progress: HabitProgress,
        records: [HabitRecord],
        onToggleDay: @escaping (Int64) -> Void,
        onSetValue: @escaping (Int64, Double, String) -> Void,
        onEdit: @escaping () -> Void,
        onArchive: @escaping (Bool) -> Void,
        onDelete: @escaping () -> Void
    ) {
        self.progress = progress
        self.records = records
        self.onToggleDay = onToggleDay
        self.onSetValue = onSetValue
        self.onEdit = onEdit
        self.onArchive = onArchive
        self.onDelete = onDelete
        let (y, m, _) = EpochDay.components(for: EpochDay.today())
        _displayYear = State(initialValue: y)
        _displayMonth = State(initialValue: m)
    }

    private var recordsByDay: [Int64: HabitRecord] {
        Dictionary(records.map { ($0.dayEpoch, $0) }, uniquingKeysWith: { _, last in last })
    }

    private var completedRecords: [Int64: HabitRecord] {
        Dictionary(records.filter(\.completed).map { ($0.dayEpoch, $0) }, uniquingKeysWith: { _, last in last })
    }

    public var body: some View {
        let byDay = recordsByDay
        let completed = completedRecords
        let totalCompletions = completed.count
        let todayDone = completed[today] != nil
        let todaySched = JournalHabit.isScheduledOn(habit, dayEpoch: today)
        let streakStatus = todayDone ? "Completed today" : (todaySched ? "Scheduled today" : "Rest day")

        let totalVolume = records.reduce(0.0) { $0 + $1.value }
        let maxDayValue = records.map(\.value).max() ?? 0.0
        let avgPerActiveDay = totalVolume > 0 ? totalVolume / Double(max(1, records.filter { $0.value > 0 }.count)) : 0.0

        let weekdays = weekdays
        let weekdayCounts: [Int] = weekdays.map { weekday in
            completed.keys.filter { EpochDay.isoWeekday(for: $0) == weekday.iso }.count
        }
        let maxW = weekdayCounts.max() ?? 0
        let bestDayName: String? = maxW > 0 ? weekdays[weekdayCounts.firstIndex(of: maxW) ?? 0].name : nil

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Header
                    HStack(spacing: 14) {
                        ZStack {
                            Circle()
                                .fill(habitColor.opacity(0.2))
                                .overlay(Circle().stroke(habitColor, lineWidth: 2))
                            Text(habit.icon).font(.largeTitle)
                        }
                        .frame(width: 56, height: 56)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(habit.name)
                                .font(.title3.weight(.bold))
                                .foregroundStyle(palette.onSurface)
                            if !habit.description.isEmpty {
                                Text(habit.description)
                                    .font(.subheadline)
                                    .foregroundStyle(palette.onSurfaceVariant)
                            }
                            Text(subtitleLine)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(palette.primary)
                        }
                    }

                    // Reminder card
                    AppCard {
                        HStack(spacing: 12) {
                            Image(systemName: "clock")
                                .font(.title3)
                                .foregroundStyle(habit.reminderTime != nil ? palette.primary : palette.onSurfaceVariant)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(habit.reminderTime != nil ? "Reminder at \(JournalFmt.clock(habit.reminderTime!))" : "No reminder scheduled")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(palette.onSurface)
                                Text(habit.reminderTime != nil ? "On the days it is planned for, until it is done" : "Tap Edit below to add a reminder")
                                    .font(.caption)
                                    .foregroundStyle(palette.onSurfaceVariant)
                            }
                            Spacer()
                        }
                        .padding(14)
                    }

                    // 2x2 Stats grid
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        StatTile(label: "Current Streak", value: JournalFmt.count(progress.currentStreak, "day"), sub: streakStatus, accent: progress.currentStreak > 0 ? palette.primary : nil)
                        StatTile(label: "Best Streak", value: JournalFmt.count(progress.bestStreak, "day"), sub: "All-time record")
                        StatTile(label: "30-Day Rate", value: "\(Int(progress.completionRate30Days * 100))%", sub: "Last 30 days")
                        StatTile(label: "Total Check-offs", value: "\(totalCompletions)", sub: "All-time history")
                    }

                    // Numeric Volume & Averages
                    if habit.type == .numeric {
                        AppCard(color: palette.surfaceContainerLow) {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text("Volume & Averages")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(palette.primary)
                                    Spacer()
                                    Text("Target: \(JournalFmt.number(habit.targetValue)) \(habit.unit)")
                                        .font(.caption)
                                        .foregroundStyle(palette.onSurfaceVariant)
                                }
                                HStack(spacing: 8) {
                                    StatTile(label: "Total", value: JournalFmt.compactNumber(totalVolume), sub: habit.unit)
                                    StatTile(label: "Daily Avg", value: JournalFmt.compactNumber(avgPerActiveDay), sub: "\(habit.unit)/day")
                                    StatTile(label: "Best Day", value: JournalFmt.compactNumber(maxDayValue), sub: habit.unit)
                                }
                            }
                            .padding(14)
                        }
                    }

                    // Weekly Pattern Chart (Mon–Sun)
                    AppCard(color: palette.surfaceContainerLow) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("Weekly Pattern")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(palette.onSurface)
                                Spacer()
                                if let best = bestDayName {
                                    Text("Best: \(best)")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(palette.primary)
                                }
                            }
                            ColumnBarsView(labels: weekdays.map(\.letter), values: weekdayCounts, barHeight: 56, accentColor: habitColor)
                        }
                        .padding(14)
                    }

                    // Interactive Month Heatmap Calendar
                    monthHeatmapCard(byDay: byDay, completed: completed)

                    // Actions: Edit, Archive/Unarchive, Delete
                    HStack(spacing: 10) {
                        Button(action: onEdit) {
                            Label("Edit", systemImage: "pencil")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(palette.outline, lineWidth: 1))
                        }
                        .foregroundStyle(palette.onSurface)

                        Button { onArchive(!habit.archived) } label: {
                            Label(habit.archived ? "Unarchive" : "Archive", systemImage: habit.archived ? "tray.and.arrow.up" : "archivebox")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(palette.outline, lineWidth: 1))
                        }
                        .foregroundStyle(palette.onSurface)
                    }

                    Button {
                        confirmingDelete = true
                    } label: {
                        Label("Delete habit", systemImage: "trash")
                            .font(.subheadline.weight(.medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .foregroundStyle(palette.error)
                            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(palette.error.opacity(0.5), lineWidth: 1))
                    }
                }
                .padding(20)
            }
            .background(palette.background.ignoresSafeArea())
            .navigationTitle("Habit details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Delete \(habit.name)?", isPresented: $confirmingDelete) {
                Button("Delete", role: .destructive) { onDelete() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("All completion history for this habit will be permanently deleted.")
            }
            .sheet(isPresented: Binding(
                get: { editingDayEpoch != nil },
                set: { if !$0 { editingDayEpoch = nil } }
            )) {
                if let d = editingDayEpoch {
                    HabitDayEditorSheet(
                        habit: habit,
                        dayEpoch: d,
                        record: byDay[d]
                    ) { val, notes in
                        onSetValue(d, val, notes)
                        editingDayEpoch = nil
                    }
                    .journalTheme(appState.settings)
                }
            }
        }
    }

    private var subtitleLine: String {
        let freq: String = {
            switch habit.frequencyType {
            case .everyDay: return "Every day"
            case .specificDays: return "Scheduled days"
            case .daysPerWeek: return "\(habit.targetDaysPerWeek) days / week"
            }
        }()
        let numPart = habit.type == .numeric ? " • Target: \(JournalFmt.number(habit.targetValue)) \(habit.unit)" : ""
        let linkedPart = habit.journalLinked ? " • Journal-linked" : ""
        return freq + numPart + linkedPart
    }

    private func monthHeatmapCard(byDay: [Int64: HabitRecord], completed: [Int64: HabitRecord]) -> some View {
        let daysInMonth = EpochDay.daysInMonth(year: displayYear, month: displayMonth)
        let firstEpoch = EpochDay.from(year: displayYear, month: displayMonth, day: 1)
        let monthCompletions = (0..<daysInMonth).filter { completed[firstEpoch + Int64($0)] != nil }.count
        let monthPct = Int(Double(monthCompletions) / Double(max(1, daysInMonth)) * 100.0)
        let monthVol = habit.type == .numeric
            ? (0..<daysInMonth).reduce(0.0) { $0 + (byDay[firstEpoch + Int64($1)]?.value ?? 0.0) }
            : 0.0
        let rows = JournalAnalytics.monthGrid(year: displayYear, month: displayMonth, weekStartIso: appState.settings.effectiveWeekStartIso)

        return AppCard(color: palette.surfaceContainerLow) {
            VStack(spacing: 10) {
                HStack {
                    Button { stepMonth(-1) } label: {
                        Image(systemName: "chevron.left").frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Previous month")
                    Spacer()
                    VStack(spacing: 2) {
                        Text(JournalFmt.monthYear(year: displayYear, month: displayMonth))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.onSurface)
                        Text(
                            habit.type == .numeric && monthVol > 0
                                ? "\(monthCompletions)/\(daysInMonth) done (\(monthPct)%) • \(JournalFmt.compactNumber(monthVol)) \(habit.unit)"
                                : "\(monthCompletions) of \(daysInMonth) days (\(monthPct)%)"
                        )
                        .font(.caption2)
                        .foregroundStyle(palette.onSurfaceVariant)
                    }
                    Spacer()
                    Button { stepMonth(1) } label: {
                        Image(systemName: "chevron.right").frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("Next month")
                }

                HStack(spacing: 4) {
                    ForEach(weekdays) { weekday in
                        Text(weekday.letter)
                            .accessibilityLabel(weekday.name)
                            .font(.caption2)
                            .foregroundStyle(palette.onSurfaceVariant)
                            .frame(maxWidth: .infinity)
                    }
                }

                VStack(spacing: 4) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, week in
                        HStack(spacing: 4) {
                            ForEach(Array(week.enumerated()), id: \.offset) { _, maybeDay in
                                if let d = maybeDay {
                                    let dayNum = EpochDay.components(for: d).day
                                    let rec = byDay[d]
                                    let isDone = rec?.completed == true
                                    let val = rec?.value ?? 0
                                    let hasVal = val > 0
                                    let hasNotes = !(rec?.notes.trimmingCharacters(in: .whitespaces).isEmpty ?? true)
                                    let isT = d == today
                                    let isFuture = d > today
                                    let bg: Color = isDone ? habitColor : (hasVal ? habitColor.opacity(0.28) : (isT ? palette.surfaceVariant : Color.clear))

                                    ZStack {
                                        Circle()
                                            .fill(bg)
                                            .overlay(
                                                Circle().stroke(isT && !isDone ? (hasVal ? habitColor : palette.primary) : Color.clear, lineWidth: 1.5)
                                            )
                                        VStack(spacing: 0) {
                                            Text("\(dayNum)")
                                                .font(.system(size: habit.type == .numeric && hasVal ? 10 : 12, weight: isT || isDone || hasVal ? .bold : .regular))
                                                .foregroundStyle(isDone ? .white : (hasVal ? habitColor : (isFuture ? palette.onSurface.opacity(0.25) : palette.onSurface)))
                                            if habit.type == .numeric && hasVal {
                                                Text(JournalFmt.compactNumber(val))
                                                    .font(.system(size: 8, weight: .semibold))
                                                    .foregroundStyle(isDone ? .white.opacity(0.95) : habitColor)
                                            }
                                        }
                                        if hasNotes {
                                            VStack {
                                                Spacer()
                                                Circle()
                                                    .fill(isDone ? Color.white.opacity(0.85) : habitColor)
                                                    .frame(width: 4, height: 4)
                                                    .padding(.bottom, 3)
                                            }
                                        }
                                    }
                                    .frame(maxWidth: .infinity)
                                    .aspectRatio(1, contentMode: .fit)
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        guard !isFuture else { return }
                                        if habit.type == .numeric {
                                            editingDayEpoch = d
                                        } else {
                                            onToggleDay(d)
                                        }
                                    }
                                    .onLongPressGesture {
                                        guard !isFuture else { return }
                                        editingDayEpoch = d
                                    }
                                    .accessibilityElement(children: .ignore)
                                    .accessibilityLabel(JournalFmt.fullDate(epochDay: d))
                                    .accessibilityValue((hasVal && habit.type == .numeric ? "\(JournalFmt.number(val)) \(habit.unit), " : "") + (isDone ? "done" : "not done") + (hasNotes ? ", with a note" : ""))
                                    .accessibilityAddTraits(isFuture ? [] : .isButton)
                                } else {
                                    Color.clear
                                        .frame(maxWidth: .infinity)
                                        .aspectRatio(1, contentMode: .fit)
                                }
                            }
                        }
                    }
                }

                Text(habit.type == .numeric ? "Tap a day to change the amount or add a note" : "Tap a day to check it off, hold it to add a note")
                    .font(.caption2)
                    .foregroundStyle(palette.onSurfaceVariant)
            }
            .padding(14)
        }
    }

    private func stepMonth(_ delta: Int) {
        var m = displayMonth + delta
        var y = displayYear
        while m > 12 { m -= 12; y += 1 }
        while m < 1 { m += 12; y -= 1 }
        displayYear = y
        displayMonth = m
    }
}

private struct HabitDayEditorSheet: View {
    @Environment(\.journalPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let habit: Habit
    let dayEpoch: Int64
    let onSave: (Double, String) -> Void

    @State private var valueText: String
    @State private var completedToggle: Bool
    @State private var notes: String

    init(habit: Habit, dayEpoch: Int64, record: HabitRecord?, onSave: @escaping (Double, String) -> Void) {
        self.habit = habit
        self.dayEpoch = dayEpoch
        self.onSave = onSave
        _valueText = State(initialValue: record != nil && record!.value > 0 ? JournalFmt.number(record!.value) : "")
        _completedToggle = State(initialValue: record?.completed == true)
        _notes = State(initialValue: record?.notes ?? "")
    }

    /// nil if what was typed is not a number.
    private var currentValue: Double? { valueText.trimmingCharacters(in: .whitespaces).isEmpty ? 0 : JournalFmt.parseNumber(valueText) }

    var body: some View {
        let steps: [Double] = habit.targetValue >= 100 ? [-25, -10, 10, 25] : (habit.targetValue >= 20 ? [-10, -5, 5, 10] : [-5, -1, 1, 5])
        NavigationStack {
            Form {
                Group {
                    Section(JournalFmt.fullDate(epochDay: dayEpoch)) {
                        if habit.type == .numeric {
                            TextField(habit.unit.isEmpty ? "Amount" : "Amount (\(habit.unit))", text: $valueText)
                                .accessibilityLabel("Amount")
                                .keyboardType(.decimalPad)
                            HStack {
                                ForEach(steps, id: \.self) { delta in
                                    Button(delta > 0 ? "+\(Int(delta))" : "\(Int(delta))") {
                                        let next = max(0, (currentValue ?? 0) + delta)
                                        valueText = JournalFmt.number(next)
                                    }
                                    .buttonStyle(.bordered)
                                }
                            }
                        } else {
                            Toggle("Completed", isOn: $completedToggle)
                        }
                    }
                    Section("Notes") {
                        TextField("Optional note for this day…", text: $notes, axis: .vertical)
                            .lineLimit(2...5)
                    }
                }
                .listRowBackground(palette.surfaceContainer)
            }
            .scrollContentBackground(.hidden)
            .background(palette.background.ignoresSafeArea())
            .navigationTitle("\(habit.icon) \(habit.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Save") {
                        let val = habit.type == .numeric ? (currentValue ?? 0) : (completedToggle ? 1.0 : 0.0)
                        onSave(val, notes)
                    }
                    .disabled(habit.type == .numeric && (currentValue ?? -1) < 0)
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
