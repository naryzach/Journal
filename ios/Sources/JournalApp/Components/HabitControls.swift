import SwiftUI
#if canImport(JournalKit)
import JournalKit
#endif

/// The check mark, or the minus and plus, of one habit on one day. Days that haven't come yet can't be filled in.
struct HabitControls: View {
    @EnvironmentObject var appState: AppState
    @Environment(\.journalPalette) private var palette
    let progress: HabitProgress
    let day: Int64
    var size: CGFloat = 34

    var body: some View {
        let habit = progress.habit
        let color = Color(argb: habit.color)
        let isDone = progress.isCompleted
        Group {
            if habit.type == .yesNo {
                Button {
                    appState.toggleHabit(habitId: habit.id, dayEpoch: day)
                } label: {
                    ZStack {
                        Circle()
                            .fill(isDone ? color : Color.clear)
                            .overlay(Circle().stroke(isDone ? color : palette.outline, lineWidth: 2))
                            .frame(width: size, height: size)
                        if isDone {
                            Image(systemName: "checkmark")
                                .font(.system(size: size * 0.42, weight: .bold))
                                .foregroundStyle(.white)
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Check off \(habit.name)")
                .accessibilityValue(isDone ? "Done" : "Not done")
            } else {
                HStack(spacing: 0) {
                    step(habit, "minus", "One less", -1, palette.surfaceContainerHighest, palette.onSurface)
                    step(habit, "plus", "One more", 1, isDone ? color : palette.primaryContainer, isDone ? .white : palette.onPrimaryContainer)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(day > appState.today)
        .opacity(day > appState.today ? 0.35 : 1)
    }

    private func step(_ habit: Habit, _ icon: String, _ label: String, _ delta: Double, _ back: Color, _ front: Color) -> some View {
        Button {
            appState.incrementHabit(habitId: habit.id, dayEpoch: day, delta: delta)
        } label: {
            Image(systemName: icon)
                .font(.system(size: size * 0.4, weight: .bold))
                .foregroundStyle(front)
                .frame(width: size - 2, height: size - 2)
                .background(back)
                .clipShape(Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel("\(label): \(habit.name)")
    }
}

/// The days of the week as one letter each, in the order the user wants them.
struct Weekday: Identifiable {
    /// 1 is Monday, 7 is Sunday.
    let iso: Int
    var id: Int { iso }
    var letter: String { ["M", "T", "W", "T", "F", "S", "S"][iso - 1] }
    var name: String { ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"][iso - 1] }

    static func week(from first: Int) -> [Weekday] { (0..<7).map { Weekday(iso: (first - 1 + $0) % 7 + 1) } }
}

extension JournalFmt {
    static func amount(_ progress: HabitProgress) -> String {
        "\(number(progress.currentValue)) / \(number(progress.habit.targetValue)) \(progress.habit.unit)".trimmingCharacters(in: .whitespaces)
    }
}
