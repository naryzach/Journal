import SwiftUI
#if canImport(JournalKit)
import JournalKit
#endif

public struct CalendarView: View {
    @EnvironmentObject var state: AppState
    @State private var selectedDate = Date()

    public init() {}

    private var calendar: Calendar { Calendar.current }

    private var selectedDayEpoch: Int64 {
        Int64(selectedDate.timeIntervalSince1970 / 86400)
    }

    private var dayEntries: [JournalEntry] {
        state.entries.filter { $0.dayEpoch == selectedDayEpoch }
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Native DatePicker in graphical calendar style
                DatePicker("Select Date", selection: $selectedDate, displayedComponents: [.date])
                    .datePickerStyle(.graphical)
                    .padding()
                    .background(Color(UIColor.secondarySystemBackground))

                Divider()

                // Entries on selected day
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Entries on \(formatDate(selectedDate))")
                            .font(.headline)
                        Spacer()
                        Text("\(dayEntries.count)")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                    }
                    .padding(.horizontal)
                    .padding(.top, 12)

                    if dayEntries.isEmpty {
                        VStack(spacing: 8) {
                            Spacer()
                            Text("No entries on this day")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                            Button {
                                state.selectedTemplate = nil
                                state.showingEditor = true
                            } label: {
                                Text("Write Entry")
                                    .font(.subheadline)
                                    .fontWeight(.semibold)
                            }
                            Spacer()
                        }
                        .frame(maxWidth: .infinity)
                    } else {
                        List {
                            ForEach(dayEntries) { entry in
                                HStack {
                                    if entry.mood != .none {
                                        Text(entry.mood.emoji)
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(entry.title.isEmpty ? "Untitled" : entry.title)
                                            .font(.body)
                                            .fontWeight(.medium)
                                        Text(entry.preview)
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    state.editingEntry = entry
                                }
                            }
                        }
                        .listStyle(.plain)
                    }
                }
            }
            .navigationTitle("Calendar")
        }
    }

    private func formatDate(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .medium
        return f.string(from: d)
    }
}
