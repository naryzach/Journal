import SwiftUI
#if canImport(JournalKit)
import JournalKit
#endif

public struct HabitsView: View {
    @EnvironmentObject var state: AppState
    @State private var showingAddHabit = false

    public init() {}

    private var todayEpoch: Int64 {
        Int64(Date().timeIntervalSince1970 / 86400)
    }

    public var body: some View {
        NavigationStack {
            List {
                Section(header: Text("Today's Habits")) {
                    ForEach(state.habits.filter { !$0.archived }) { habit in
                        HabitRowView(habit: habit, todayEpoch: todayEpoch)
                    }
                    .onDelete { indices in
                        for idx in indices {
                            let h = state.habits[idx]
                            state.repository.deleteHabit(id: h.id)
                        }
                        state.refresh()
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Habits")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showingAddHabit = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showingAddHabit) {
                AddHabitSheet()
            }
        }
    }
}

private struct HabitRowView: View {
    let habit: Habit
    let todayEpoch: Int64
    @EnvironmentObject var state: AppState

    private var isCompletedToday: Bool {
        state.habitRecords.contains { $0.habitId == habit.id && $0.dayEpoch == todayEpoch && $0.completed }
    }

    private var streak: Int {
        JournalAnalytics.habitStreak(habitId: habit.id, records: state.habitRecords)
    }

    private var habitColor: Color {
        let hex = UInt32(habit.color & 0xFFFFFFFF)
        return Color(red: Double((hex >> 16) & 0xFF) / 255.0,
                     green: Double((hex >> 8) & 0xFF) / 255.0,
                     blue: Double(hex & 0xFF) / 255.0)
    }

    var body: some View {
        HStack(spacing: 14) {
            Button {
                state.toggleHabit(habitId: habit.id, dayEpoch: todayEpoch)
            } label: {
                Image(systemName: isCompletedToday ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundColor(isCompletedToday ? habitColor : .secondary)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 3) {
                Text(habit.name)
                    .font(.body)
                    .fontWeight(.medium)
                    .strikethrough(isCompletedToday, color: .secondary)

                if !habit.description.isEmpty {
                    Text(habit.description)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }

            Spacer()

            if streak > 0 {
                HStack(spacing: 4) {
                    Text("🔥")
                    Text("\(streak)d")
                        .font(.caption)
                        .fontWeight(.bold)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Color.orange.opacity(0.15))
                .foregroundColor(.orange)
                .cornerRadius(8)
            }
        }
        .padding(.vertical, 4)
    }
}

public struct AddHabitSheet: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var state: AppState

    @State private var name: String = ""
    @State private var description: String = ""
    @State private var icon: String = "checkmark.circle"
    @State private var colorHex: Int64 = 0xFF33B24A

    private let sampleIcons = ["checkmark.circle", "book.fill", "figure.run", "sparkles", "drop.fill", "heart.fill", "bed.double.fill"]
    private let sampleColors: [Int64] = [0xFF3B82C4, 0xFF33B24A, 0xFFD9453B, 0xFF7C5CC4, 0xFFF2A33A, 0xFF0F9D7A]

    public var body: some View {
        NavigationStack {
            Form {
                Section(header: Text("Habit Info")) {
                    TextField("Habit Name (e.g. Read 20 mins)", text: $name)
                    TextField("Goal / Description", text: $description)
                }

                Section(header: Text("Icon")) {
                    HStack(spacing: 16) {
                        ForEach(sampleIcons, id: \.self) { sym in
                            Image(systemName: sym)
                                .font(.title3)
                                .foregroundColor(icon == sym ? .blue : .secondary)
                                .padding(8)
                                .background(icon == sym ? Color.blue.opacity(0.15) : Color.clear)
                                .clipShape(Circle())
                                .onTapGesture { icon = sym }
                        }
                    }
                }

                Section(header: Text("Color")) {
                    HStack(spacing: 12) {
                        ForEach(sampleColors, id: \.self) { c in
                            let hex = UInt32(c & 0xFFFFFFFF)
                            let col = Color(red: Double((hex >> 16) & 0xFF) / 255.0,
                                            green: Double((hex >> 8) & 0xFF) / 255.0,
                                            blue: Double(hex & 0xFF) / 255.0)
                            Circle()
                                .fill(col)
                                .frame(width: 28, height: 28)
                                .overlay(
                                    Circle().stroke(Color.primary, lineWidth: colorHex == c ? 3 : 0)
                                )
                                .onTapGesture { colorHex = c }
                        }
                    }
                }
            }
            .navigationTitle("New Habit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let newH = Habit(name: name, description: description, color: colorHex, icon: icon)
                        state.repository.saveHabit(newH)
                        state.refresh()
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}
