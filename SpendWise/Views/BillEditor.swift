import SwiftData
import SwiftUI
import UserNotifications

struct BillEditor: View {
    enum Mode: Identifiable {
        case new, edit(Bill)
        var id: String { if case .edit(let bill) = self { bill.id.uuidString } else { "new" } }
    }

    let mode: Mode
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    @State private var name = ""
    @State private var amount = ""
    @State private var isEstimate = false
    @State private var frequency = Frequency.monthly
    @State private var nextDue = Date.now.calendarDay
    @State private var category: SpendCategory?
    @State private var remind: Int? = 2
    @State private var notificationsDenied = false
    @FocusState private var nameFocused: Bool

    private var existing: Bill? { if case .edit(let bill) = mode { bill } else { nil } }
    private var trimmedName: String { name.trimmingCharacters(in: .whitespaces) }
    private var parsed: Decimal? { Decimal(typed: amount).flatMap { $0 > 0 ? $0 : nil } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Name, such as Rent", text: $name).focused($nameFocused).accessibilityLabel("Name")
                    AmountField(label: "Amount", text: $amount)
                    Toggle("Amount varies", isOn: $isEstimate)
                    CategoryPicker(selection: $category, categories: categories)
                }
                Section {
                    DatePicker("Next due", selection: $nextDue, displayedComponents: .date)
                    Picker("Repeats", selection: $frequency) { ForEach(Frequency.allCases) { Text($0.label).tag($0) } }
                }
                Section {
                    Picker("Remind me", selection: $remind) {
                        Text("Never").tag(Int?.none)
                        Text("On the due date").tag(Int?(0))
                        Text("1 day before").tag(Int?(1))
                        ForEach([2, 3, 5, 7], id: \.self) { Text("\($0) days before").tag(Int?($0)) }
                    }
                    if notificationsDenied, remind != nil {
                        Button("Turn On Notifications in Settings") {
                            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
                        }
                    }
                } footer: {
                    if notificationsDenied, remind != nil {
                        Text("Notifications are off for SpendWise, so this reminder won't appear.")
                    } else if let remind, remind > 0 {
                        Text("You'll also get a reminder on the due date if the bill is still unpaid.")
                    }
                }
            }
            .navigationTitle(existing == nil ? "New Bill" : "Edit Bill")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(trimmedName.isEmpty || parsed == nil)
                }
            }
        }
        .onAppear(perform: load)
        .task {
            notificationsDenied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
        }
    }

    private func load() {
        guard let existing else {
            nameFocused = true
            return
        }
        name = existing.name
        amount = existing.amount.editable
        isEstimate = existing.isEstimate
        frequency = existing.frequency
        nextDue = existing.nextUnpaid
        category = existing.category
        remind = existing.remindDaysBefore
    }

    private func save() {
        guard let parsed else { return }
        if let existing {
            existing.reschedule(nextDue: nextDue, frequency: frequency)
            apply(to: existing, amount: parsed)
        } else {
            let bill = Bill(name: trimmedName, amount: parsed, frequency: frequency, anchorDate: nextDue)
            context.insert(bill)
            apply(to: bill, amount: parsed)
        }
        guard context.commit() else { return }
        dismiss()
        if remind != nil {
            Task {
                if await Reminders.requestPermission() { Reminders.sync(context) }
            }
        }
    }

    private func apply(to bill: Bill, amount: Decimal) {
        bill.name = trimmedName
        bill.amount = amount
        bill.isEstimate = isEstimate
        bill.category = category
        bill.remindDaysBefore = remind
    }
}

extension Bill {
    /// Moves the anchor only when the schedule really changed. Re-anchoring a bill due on the 31st
    /// while its next date is February 28 would otherwise move it to the 28th for good.
    func reschedule(nextDue: Date, frequency newFrequency: Frequency) {
        guard newFrequency != frequency || !nextDue.isSameDay(as: nextUnpaid) else { return }
        frequency = newFrequency
        anchorDate = nextDue.calendarDay
    }
}
