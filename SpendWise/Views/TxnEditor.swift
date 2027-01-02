import SwiftData
import SwiftUI

struct TxnEditor: View {
    enum Mode: Identifiable {
        case new, newIn(SpendCategory, date: Date), edit(Txn)
        var id: String {
            switch self {
            case .new: "new"
            case .newIn(let category, _): "new-\(category.id.uuidString)"
            case .edit(let txn): txn.id.uuidString
            }
        }
    }

    let mode: Mode
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    @State private var isIncome = false
    @State private var title = ""
    @State private var amount = ""
    @State private var date = Date.now
    @State private var category: SpendCategory?
    @State private var note = ""
    @State private var confirmDelete = false
    @FocusState private var titleFocused: Bool

    private var existing: Txn? { if case .edit(let txn) = mode { txn } else { nil } }
    private var isBill: Bool { existing?.isBillPayment == true }
    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespaces) }
    private var parsed: Decimal? { Decimal(typed: amount).flatMap { $0 > 0 ? $0 : nil } }

    var body: some View {
        NavigationStack {
            Form {
                if !isBill {
                    Picker("Type", selection: $isIncome) {
                        Text("Expense").tag(false)
                        Text("Income").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
                Section {
                    TextField(isIncome ? "Source, such as Paycheck" : "Where you spent it", text: $title)
                        .focused($titleFocused)
                        .accessibilityLabel("Name")
                    AmountField(label: "Amount", text: $amount)
                    DatePicker("Date", selection: $date, displayedComponents: .date)
                    if !isIncome { CategoryPicker(selection: $category, categories: categories) }
                    TextField("Note", text: $note, axis: .vertical)
                }
                if existing != nil {
                    Section {
                        Button("Delete Transaction", role: .destructive) { confirmDelete = true }
                    } footer: {
                        if isBill { Text("This is a bill payment. Deleting it marks the bill as unpaid again.") }
                    }
                }
            }
            .navigationTitle(existing == nil ? "New Transaction" : "Edit Transaction")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(trimmedTitle.isEmpty || parsed == nil)
                }
            }
            .confirmationDialog("Delete this transaction?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let existing { context.delete(existing) }
                    if context.commit() { dismiss() }
                }
            }
        }
        .onAppear(perform: load)
    }

    private func load() {
        guard let existing else {
            titleFocused = true
            if case .newIn(let preset, let day) = mode {
                category = preset
                date = day
            }
            return
        }
        isIncome = existing.isIncome
        title = existing.title
        amount = existing.amount.editable
        date = existing.date
        category = existing.category
        note = existing.note
    }

    private func save() {
        guard let parsed else { return }
        let txn = existing ?? Txn(title: trimmedTitle, amount: parsed, date: date)
        if existing == nil { context.insert(txn) }
        txn.title = trimmedTitle
        txn.amount = parsed
        txn.date = date.calendarDay
        txn.isIncome = isIncome
        txn.category = isIncome ? nil : category
        txn.note = note
        if context.commit() { dismiss() }
    }
}
