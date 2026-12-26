import SwiftUI
#if canImport(JournalKit)
import JournalKit
#endif

/// Full Habit Editor Sheet matching Android `HabitEditorSheet.kt` (commit 9f73756):
/// - Edit existing or create new habit
/// - 9 colors + 24 emoji icons
/// - Yes/No vs Numeric target
/// - "Fill in from my journaling" toggle (`journalLinked`: auto-sets `unit = "words"` and default target `200`)
/// - Expandable custom schedule (Every day / Specific days / Days per week), motivation notes, daily reminder time
public struct HabitEditorSheet: View {
    @Environment(\.journalPalette) private var palette
    @Environment(\.dismiss) private var dismiss

    let existingHabit: Habit?
    let onSave: (Habit) -> Void

    @State private var name: String
    @State private var color: Int64
    @State private var icon: String
    @State private var type: HabitType
    @State private var targetValueText: String
    @State private var unit: String
    @State private var journalLinked: Bool

    @State private var showAdvanced: Bool
    @State private var frequencyType: FrequencyType
    @State private var daysOfWeek: Int
    @State private var targetDaysPerWeek: Int
    @State private var description: String
    @State private var reminderEnabled: Bool
    @State private var reminderDate: Date

    @EnvironmentObject private var appState: AppState

    /// nil if it is not a number above 0.
    private var target: Double? {
        guard type == .numeric else { return 1 }
        guard let value = JournalFmt.parseNumber(targetValueText), value > 0 else { return nil }
        return value
    }

    public init(habit: Habit?, onSave: @escaping (Habit) -> Void) {
        self.existingHabit = habit
        self.onSave = onSave
        _name = State(initialValue: habit?.name ?? "")
        _color = State(initialValue: habit?.color ?? JournalPalettes.habitColors[0])
        _icon = State(initialValue: habit?.icon ?? "✓")
        _type = State(initialValue: habit?.type ?? .yesNo)
        _targetValueText = State(initialValue: habit.map { JournalFmt.number($0.targetValue) } ?? "8")
        _unit = State(initialValue: habit?.unit ?? "")
        _journalLinked = State(initialValue: habit?.journalLinked ?? false)

        let hasAdv = habit != nil && (habit!.frequencyType != .everyDay || !habit!.description.isEmpty || habit!.reminderTime != nil)
        _showAdvanced = State(initialValue: hasAdv)
        _frequencyType = State(initialValue: habit?.frequencyType ?? .everyDay)
        _daysOfWeek = State(initialValue: habit?.daysOfWeek ?? 127)
        _targetDaysPerWeek = State(initialValue: habit?.targetDaysPerWeek ?? 5)
        _description = State(initialValue: habit?.description ?? "")
        _reminderEnabled = State(initialValue: habit?.reminderTime != nil)

        var comps = DateComponents()
        if let rt = habit?.reminderTime {
            let parts = rt.split(separator: ":").compactMap { Int($0) }
            comps.hour = parts.first ?? 9
            comps.minute = parts.count > 1 ? parts[1] : 0
        } else {
            comps.hour = 9
            comps.minute = 0
        }
        _reminderDate = State(initialValue: Calendar.current.date(from: comps) ?? Date())
    }

    private func setJournalLinked(_ on: Bool) {
        journalLinked = on
        if on && type == .numeric {
            unit = "words"
            if existingHabit == nil && targetValueText == "8" {
                targetValueText = "200"
            }
        }
    }

    public var body: some View {
        let selectedColor = Color(argb: color)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // 1. Name
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Habit name")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.primary)
                        TextField("Drink water, Write daily…", text: $name)
                            .accessibilityLabel("Habit name")
                            .padding(12)
                            .background(palette.surfaceContainerHigh)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }

                    // 2. Color (9 Android colors)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Color")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.primary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 2) {
                                ForEach(Array(JournalPalettes.habitColors.enumerated()), id: \.element) { index, c in
                                    let isSel = color == c
                                    Button { color = c } label: {
                                        ZStack {
                                            Circle()
                                                .fill(Color(argb: c))
                                                .frame(width: 36, height: 36)
                                                .overlay(Circle().stroke(isSel ? palette.onSurface : Color.clear, lineWidth: 2.5))
                                            if isSel {
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: 14, weight: .bold))
                                                    .foregroundStyle(.white)
                                                    .accessibilityHidden(true)
                                            }
                                        }
                                        .frame(width: 44, height: 44)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Color \(index + 1)")
                                    .accessibilityAddTraits(isSel ? .isSelected : [])
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }

                    // 3. Icon (24 emoji icons)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Icon")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.primary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(JournalPalettes.habitIcons, id: \.self) { ic in
                                    let isSel = icon == ic
                                    Button { icon = ic } label: {
                                        Text(ic)
                                            .font(.title3)
                                            .frame(width: 40, height: 40)
                                            .background(isSel ? selectedColor.opacity(0.25) : palette.surfaceContainer)
                                            .overlay(Circle().stroke(isSel ? selectedColor : Color.clear, lineWidth: 2))
                                            .clipShape(Circle())
                                            .frame(minHeight: 44)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityAddTraits(isSel ? .isSelected : [])
                                }
                            }
                            .padding(.horizontal, 2)
                        }
                    }

                    // 4. Type of tracking
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Type of tracking")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(palette.primary)
                        HStack(spacing: 8) {
                            chipChoice("Yes / No Check-off", selected: type == .yesNo) {
                                type = .yesNo
                            }
                            chipChoice("Numeric Target", selected: type == .numeric) {
                                type = .numeric
                                if journalLinked { setJournalLinked(true) }
                                else if unit.trimmingCharacters(in: .whitespaces).isEmpty { unit = "times" }
                            }
                        }

                        if type == .numeric {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(journalLinked ? "Words per day" : "Daily target")
                                        .font(.caption2)
                                        .foregroundStyle(palette.onSurfaceVariant)
                                    TextField(journalLinked ? "200" : "8", text: $targetValueText)
                                        .accessibilityLabel("Daily target")
                                        .keyboardType(.decimalPad)
                                        .padding(10)
                                        .background(palette.surfaceContainerHigh)
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                                .frame(maxWidth: 130)

                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Unit")
                                        .font(.caption2)
                                        .foregroundStyle(palette.onSurfaceVariant)
                                    TextField("glasses, min, pages", text: Binding(
                                        get: { journalLinked ? "words" : unit },
                                        set: { unit = $0 }
                                    ))
                                    .accessibilityLabel("Unit")
                                    .autocorrectionDisabled()
                                    .textInputAutocapitalization(.never)
                                    .disabled(journalLinked)
                                    .padding(10)
                                    .background(palette.surfaceContainerHigh.opacity(journalLinked ? 0.5 : 1))
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                            }
                            if target == nil {
                                Text("The target has to be a number above 0.")
                                    .font(.caption)
                                    .foregroundStyle(palette.error)
                            }
                        }
                    }

                    // 5. Fill in from my journaling (commit 9f73756)
                    HStack(spacing: 12) {
                        Image(systemName: "pencil")
                            .foregroundStyle(journalLinked ? palette.primary : palette.onSurfaceVariant)
                            .frame(width: 24)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Fill in from my journaling")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(palette.onSurface)
                            Text(journalLinkedSubtitle)
                                .font(.caption)
                                .foregroundStyle(palette.onSurfaceVariant)
                        }
                        Spacer()
                        Toggle("Fill in from my journaling", isOn: Binding(get: { journalLinked }, set: { setJournalLinked($0) }))
                            .labelsHidden()
                            .tint(palette.primary)
                    }
                    .padding(12)
                    .background(palette.surfaceContainerLow)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                    // 6. Custom schedule & details
                    DisclosureGroup(isExpanded: $showAdvanced) {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("Schedule")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(palette.primary)
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    chipChoice("Every day", selected: frequencyType == .everyDay) { frequencyType = .everyDay }
                                    chipChoice("Specific days", selected: frequencyType == .specificDays) { frequencyType = .specificDays }
                                    chipChoice("Days per week", selected: frequencyType == .daysPerWeek) { frequencyType = .daysPerWeek }
                                }
                            }

                            if frequencyType == .specificDays {
                                HStack(spacing: 0) {
                                    ForEach(Weekday.week(from: appState.settings.effectiveWeekStartIso)) { weekday in
                                        let bit = 1 << (weekday.iso - 1)
                                        let isSel = (daysOfWeek & bit) != 0
                                        Button {
                                            if isSel {
                                                if daysOfWeek.nonzeroBitCount > 1 { daysOfWeek &= ~bit }
                                            } else {
                                                daysOfWeek |= bit
                                            }
                                        } label: {
                                            Text(weekday.letter)
                                                .font(.caption.weight(.bold))
                                                .frame(width: 36, height: 36)
                                                .background(isSel ? selectedColor : palette.surfaceContainerHighest)
                                                .foregroundStyle(isSel ? .white : palette.onSurface)
                                                .clipShape(Circle())
                                                .frame(maxWidth: .infinity, minHeight: 44)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel(weekday.name)
                                        .accessibilityAddTraits(isSel ? .isSelected : [])
                                    }
                                }
                            }

                            if frequencyType == .daysPerWeek {
                                HStack(spacing: 0) {
                                    ForEach(1...7, id: \.self) { num in
                                        let isSel = targetDaysPerWeek == num
                                        Button { targetDaysPerWeek = num } label: {
                                            Text("\(num)")
                                                .font(.caption.weight(.bold))
                                                .frame(width: 36, height: 36)
                                                .background(isSel ? selectedColor : palette.surfaceContainerHighest)
                                                .foregroundStyle(isSel ? .white : palette.onSurface)
                                                .clipShape(Circle())
                                                .frame(maxWidth: .infinity, minHeight: 44)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel(num == 1 ? "1 day a week" : "\(num) days a week")
                                        .accessibilityAddTraits(isSel ? .isSelected : [])
                                    }
                                }
                            }

                            // Motivation notes
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Description / Motivation (optional)")
                                    .font(.caption)
                                    .foregroundStyle(palette.onSurfaceVariant)
                                TextField("Why do you want to build this habit?", text: $description, axis: .vertical)
                                    .accessibilityLabel("Description")
                                    .lineLimit(2...4)
                                    .padding(10)
                                    .background(palette.surfaceContainerHigh)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }

                            // Daily reminder
                            VStack(alignment: .leading, spacing: 8) {
                                Toggle("Daily reminder", isOn: $reminderEnabled)
                                    .tint(palette.primary)
                                if reminderEnabled {
                                    DatePicker("Remind at", selection: $reminderDate, displayedComponents: .hourAndMinute)
                                }
                            }
                            .padding(12)
                            .background(palette.surfaceContainer)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .padding(.top, 10)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Custom schedule & details")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(palette.onSurface)
                            Text(scheduleSummary)
                                .font(.caption)
                                .foregroundStyle(palette.onSurfaceVariant)
                        }
                    }
                    .padding(14)
                    .background(palette.surfaceContainerLow)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .padding(20)
            }
            .background(palette.background.ignoresSafeArea())
            .navigationTitle(existingHabit == nil ? "New habit" : "Edit habit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Save") { saveHabit() }
                        .fontWeight(.semibold)
                        .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || target == nil)
                }
            }
        }
    }

    private var journalLinkedSubtitle: String {
        if !journalLinked { return "Let writing in the journal complete this habit for you" }
        if type == .numeric { return "Counts the words you write each day toward the target" }
        return "Checked off on any day you write an entry"
    }

    private var scheduleSummary: String {
        let base: String = {
            switch frequencyType {
            case .everyDay: return "Every day"
            case .specificDays: return "Specific days of week"
            case .daysPerWeek: return targetDaysPerWeek == 1 ? "1 day a week" : "\(targetDaysPerWeek) days a week"
            }
        }()
        if reminderEnabled {
            let comps = Calendar.current.dateComponents([.hour, .minute], from: reminderDate)
            return "\(base) • Reminder at \(JournalFmt.clock(hour: comps.hour ?? 9, minute: comps.minute ?? 0))"
        }
        return base
    }

    private func chipChoice(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(selected ? palette.primaryContainer : palette.surfaceContainerHigh)
                .foregroundStyle(selected ? palette.onPrimaryContainer : palette.onSurfaceVariant)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func saveHabit() {
        guard let target else { return }
        var rt: String? = nil
        if reminderEnabled {
            let comps = Calendar.current.dateComponents([.hour, .minute], from: reminderDate)
            rt = String(format: "%02d:%02d", comps.hour ?? 9, comps.minute ?? 0)
        }
        let habit = Habit(
            id: existingHabit?.id ?? UUID().uuidString,
            name: name.trimmingCharacters(in: .whitespaces),
            description: description.trimmingCharacters(in: .whitespacesAndNewlines),
            color: color,
            icon: icon,
            type: type,
            targetValue: target,
            unit: type == .numeric ? (journalLinked ? "words" : unit.trimmingCharacters(in: .whitespaces)) : "",
            frequencyType: frequencyType,
            daysOfWeek: frequencyType == .specificDays ? daysOfWeek : 127,
            targetDaysPerWeek: frequencyType == .daysPerWeek ? targetDaysPerWeek : 7,
            reminderTime: rt,
            archived: existingHabit?.archived ?? false,
            sortOrder: existingHabit?.sortOrder ?? 0,
            createdAt: existingHabit?.createdAt ?? Int64(Date().timeIntervalSince1970 * 1000),
            journalLinked: journalLinked
        )
        onSave(habit)
    }
}
