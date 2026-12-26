import SwiftUI
#if canImport(JournalKit)
import JournalKit
#endif

/// Full Habits Screen matching Android `HabitsScreen.kt`:
/// - `WeekCalendarBar` 7-day strip with completion dots + Today jump
/// - Numeric habits (`cur / target unit`, progress bar, `-`/`+` steppers) + Yes/No habits
/// - Journal-linked icon indicator (`pencil`)
/// - Tapping a habit opens `HabitDetailSheet`; Archived habits section with safe ID-based actions (fixes delete-index bug!)
public struct HabitsView: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.journalPalette) private var palette

    @State private var selectedDay: Int64 = EpochDay.today()
    @State private var showingCreateSheet = false
    @State private var editingHabit: Habit? = nil
    @State private var inspectingHabitId: String? = nil
    @State private var showArchived = false
    /// The editor opens once the details are gone: two sheets can't be on the screen at once.
    @State private var editNext: Habit? = nil

    private var today: Int64 { appState.today }
    /// The first day of the week that is shown.
    private var weekStart: Int64 {
        let first = appState.settings.effectiveWeekStartIso
        return selectedDay - Int64((EpochDay.isoWeekday(for: selectedDay) - first + 7) % 7)
    }
    private var isToday: Bool { selectedDay == today }

    private var dayHabits: [HabitProgress] {
        appState.habitProgress(forDay: selectedDay)
    }

    private var archivedProgress: [HabitProgress] {
        appState.habitProgress(forDay: selectedDay, includeArchived: true).filter(\.habit.archived)
    }

    private var completedDaysInWeek: Set<Int64> {
        let weekStart = weekStart
        let weekEnd = weekStart + 6
        return Set(appState.habitRecords.filter { $0.completed && $0.dayEpoch >= weekStart && $0.dayEpoch <= weekEnd }.map(\.dayEpoch))
    }

    public init() {}

    public var body: some View {
        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                palette.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 12) {
                        weekCalendarBar

                        // Selected date header
                        HStack {
                            Text(JournalFmt.relativeDay(epochDay: selectedDay, today: today))
                                .font(.headline.weight(.bold))
                                .foregroundStyle(palette.primary)
                            Spacer()
                            // A habit that was done on a day off counts on both sides.
                            let doneCount = dayHabits.filter(\.isCompleted).count
                            let schedCount = dayHabits.filter { $0.isScheduled || $0.isCompleted }.count
                            if schedCount > 0 {
                                Text("\(doneCount) of \(schedCount) done")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(palette.onSurfaceVariant)
                            }
                        }
                        .padding(.horizontal, 4)

                        if dayHabits.isEmpty {
                            EmptyStateView(
                                icon: "target",
                                title: archivedProgress.isEmpty ? "No habits yet" : "All your habits are archived",
                                message: "Something small you would like to do more often: a walk, a glass of water, a page in here.",
                                actionTitle: archivedProgress.isEmpty ? "Create your first habit" : "Create a habit"
                            ) {
                                showingCreateSheet = true
                            }
                        } else {
                            VStack(spacing: 10) {
                                ForEach(dayHabits) { prog in
                                    habitCard(prog)
                                }
                            }
                        }

                        if !archivedProgress.isEmpty {
                            DisclosureGroup("Archived (\(archivedProgress.count))", isExpanded: $showArchived) {
                                VStack(spacing: 8) {
                                    ForEach(archivedProgress) { prog in
                                        habitCard(prog)
                                            .opacity(0.65)
                                    }
                                }
                                .padding(.top, 8)
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.onSurfaceVariant)
                            .padding(.top, 8)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 4)
                    .padding(.bottom, 90)
                }

                // FAB to add habit
                Button {
                    showingCreateSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(palette.onPrimary)
                        .frame(width: 56, height: 56)
                        .background(palette.primary)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .shadow(color: .black.opacity(0.18), radius: 8, y: 4)
                }
                .accessibilityLabel("New habit")
                .padding(.trailing, 18)
                .padding(.bottom, 16)
            }
            .navigationTitle("Habits")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    if !isToday {
                        Button("Today") { selectedDay = today }
                    }
                }
            }
            .onChange(of: appState.today) { [before = appState.today] now in
                if selectedDay == before { selectedDay = now }
            }
            .sheet(isPresented: $showingCreateSheet) {
                HabitEditorSheet(habit: nil) { saved in
                    appState.saveHabit(saved)
                    showingCreateSheet = false
                }
                .journalTheme(appState.settings)
            }
            .sheet(item: $editingHabit) { h in
                HabitEditorSheet(habit: h) { saved in
                    appState.saveHabit(saved)
                    editingHabit = nil
                }
                .journalTheme(appState.settings)
            }
            .sheet(isPresented: Binding(
                get: { inspectingHabitId != nil },
                set: { if !$0 { inspectingHabitId = nil } }
            ), onDismiss: {
                editingHabit = editNext
                editNext = nil
            }) {
                if let hid = inspectingHabitId,
                   let prog = appState.habitProgress(forDay: selectedDay, includeArchived: true).first(where: { $0.habit.id == hid }) {
                    HabitDetailSheet(
                        progress: prog,
                        records: appState.habitRecords.filter { $0.habitId == hid },
                        onToggleDay: { day in appState.toggleHabit(habitId: hid, dayEpoch: day) },
                        onSetValue: { day, val, notes in appState.setHabitValue(habitId: hid, dayEpoch: day, value: val, notes: notes) },
                        onEdit: {
                            editNext = prog.habit
                            inspectingHabitId = nil
                        },
                        onArchive: { archived in
                            appState.archiveHabit(id: hid, archived: archived)
                            inspectingHabitId = nil
                        },
                        onDelete: {
                            appState.deleteHabit(id: hid)
                            inspectingHabitId = nil
                        }
                    )
                    .environmentObject(appState)
                    .journalTheme(appState.settings)
                }
            }
        }
    }

    // MARK: - WeekCalendarBar (7-day strip with completion dots)

    private var weekCalendarBar: some View {
        let startOfWeek = weekStart
        let weekdays = Weekday.week(from: appState.settings.effectiveWeekStartIso)
        let completedDays = completedDaysInWeek

        return AppCard(color: palette.surfaceContainerLow) {
            VStack(spacing: 8) {
                HStack {
                    Button { selectedDay -= 7 } label: {
                        Image(systemName: "chevron.left")
                            .font(.subheadline)
                            .foregroundStyle(palette.onSurface)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Previous week")
                    Spacer()
                    Text(JournalFmt.monthYear(epochDay: selectedDay))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(palette.onSurface)
                    Spacer()
                    Button { selectedDay += 7 } label: {
                        Image(systemName: "chevron.right")
                            .font(.subheadline)
                            .foregroundStyle(palette.onSurface)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Next week")
                }

                HStack(spacing: 4) {
                    ForEach(0..<7, id: \.self) { i in
                        let day = startOfWeek + Int64(i)
                        let (_, _, dayNum) = EpochDay.components(for: day)
                        let isSel = day == selectedDay
                        let isT = day == today
                        let hasDone = completedDays.contains(day)

                        Button {
                            selectedDay = day
                        } label: {
                            VStack(spacing: 4) {
                                Text(weekdays[i].letter)
                                    .font(.caption2)
                                    .foregroundStyle(isSel ? palette.onPrimaryContainer : palette.onSurfaceVariant)
                                ZStack {
                                    if isT && !isSel {
                                        Circle().stroke(palette.primary, lineWidth: 1.5)
                                    }
                                    Text("\(dayNum)")
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.5)
                                        .font(.subheadline.weight(isSel || isT ? .bold : .regular))
                                        .foregroundStyle(isSel ? palette.onPrimaryContainer : (isT ? palette.primary : palette.onSurface))
                                }
                                .frame(width: 30, height: 30)
                                Circle()
                                    .fill(hasDone ? palette.primary : Color.clear)
                                    .frame(width: 5, height: 5)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(isSel ? palette.primaryContainer : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(JournalFmt.fullDate(epochDay: day) + (hasDone ? ", habits done" : ""))
                        .accessibilityAddTraits(isSel ? .isSelected : [])
                    }
                }
            }
            .padding(10)
        }
    }

    // MARK: - HabitItemCard

    private func habitCard(_ prog: HabitProgress) -> some View {
        let habit = prog.habit
        let hColor = Color(argb: habit.color)
        let isDone = prog.isCompleted

        return AppCard {
            HStack(spacing: 8) {
              Button { inspectingHabitId = habit.id } label: {
                HStack(spacing: 14) {
                // Emoji circle icon
                ZStack {
                    Circle()
                        .fill(isDone ? hColor : hColor.opacity(0.15))
                        .overlay(
                            Circle()
                                .stroke(isDone ? Color.clear : hColor, lineWidth: 1.5)
                        )
                    Text(habit.icon)
                        .font(.title3)
                }
                .frame(width: 44, height: 44)

                // Info column
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(habit.name)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(palette.onSurface)
                            .lineLimit(1)
                        if habit.journalLinked {
                            Image(systemName: "pencil")
                                .font(.caption2)
                                .foregroundStyle(palette.onSurfaceVariant)
                        }
                        if prog.currentStreak > 0 {
                            Text("\(prog.currentStreak)d")
                                .accessibilityLabel(", \(JournalFmt.count(prog.currentStreak, "day")) in a row")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(palette.onSurfaceVariant)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(palette.surfaceVariant)
                                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                        }
                    }

                    if habit.type == .numeric {
                        Text(JournalFmt.amount(prog))
                            .font(.caption.weight(isDone ? .semibold : .regular))
                            .foregroundStyle(palette.onSurfaceVariant)
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(hColor.opacity(0.2))
                                Capsule()
                                    .fill(hColor)
                                    .frame(width: geo.size.width * CGFloat(prog.progressFraction))
                            }
                        }
                        .frame(height: 6)
                    } else {
                        let sched: String = {
                            switch habit.frequencyType {
                            case .everyDay: return "Every day"
                            case .specificDays: return prog.isScheduled ? "Planned for this day" : "Not planned for this day"
                            case .daysPerWeek: return "\(JournalFmt.count(habit.targetDaysPerWeek, "day")) a week"
                            }
                        }()
                        Text(sched)
                            .font(.caption)
                            .foregroundStyle(palette.onSurfaceVariant)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
              }
              .buttonStyle(.plain)
              .accessibilityElement(children: .combine)
              .accessibilityHint("Opens the details")

                HabitControls(progress: prog, day: selectedDay)
            }
            .padding(.leading, 14)
            .padding(.trailing, 8)
            .padding(.vertical, 12)
        }
    }
}
