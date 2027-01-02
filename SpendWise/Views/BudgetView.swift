import SwiftData
import SwiftUI

struct BudgetView: View {
    let today: Date
    @Environment(\.modelContext) private var context
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    @Query private var txns: [Txn]
    @Query private var bills: [Bill]
    @Query private var lines: [BudgetLine]
    @State private var monthOffset = 0
    @State private var editingIncome = false
    @State private var showingUnclassified = false
    @State private var importingStatement = false
    @State private var importMessage: String?
    @State private var addingCategory = false
    @State private var editingCategory: SpendCategory?
    @State private var editor: TxnEditor.Mode?

    private var month: Date { today.monthStart.adding(.month, monthOffset) }

    var body: some View {
        let summary = MonthSummary(month: month, categories: categories, txns: txns, bills: bills, lines: lines)
        Screen(title: "Budget") {
            HStack(spacing: 4) {
                Button("Import statement", systemImage: "tray.and.arrow.down") { importingStatement = true }
                    .frame(minWidth: 44, minHeight: 44)
                    .fileImporter(isPresented: $importingStatement, allowedContentTypes: StatementImport.allowedTypes) { importFile($0) }
                Button("Add transaction", systemImage: "plus.circle") { editor = .new }
                    .frame(minWidth: 44, minHeight: 44)
            }
        } header: {
            monthPicker
        } content: {
            Button { editingIncome = true } label: { IncomeCard(summary: summary) }
                .buttonStyle(.plain)
                .accessibilityHint("Changes your monthly income")

            HStack {
                SectionLabel(text: "Spend categories")
                Spacer()
                Button { addingCategory = true } label: {
                    Label("Add Category", systemImage: "plus")
                        .font(.footnote.weight(.semibold))
                }
                .accessibilityLabel("Add category")
            }
            ForEach(Array(stride(from: 0, to: summary.categories.count, by: 2)), id: \.self) { index in
                HStack(spacing: 14) {
                    ForEach(summary.categories[index..<min(index + 2, summary.categories.count)]) { item in
                        Button { open(item) } label: { CategoryBox(item: item, summary: summary) }
                            .buttonStyle(.plain)
                            .accessibilityHint(hint(for: item))
                            .contextMenu {
                                if let category = item.category {
                                    Button("Edit Category", systemImage: "pencil") { editingCategory = category }
                                }
                            }
                    }
                }
            }
        }
        .sheet(isPresented: $editingIncome) { IncomeEditor(month: month) }
        .sheet(isPresented: $showingUnclassified) { UnclassifiedView(month: month) }
        .sheet(isPresented: $addingCategory) { CategoryEditor(existing: nil, nextOrder: (categories.map(\.sortOrder).max() ?? -1) + 1) }
        .sheet(item: $editingCategory) { CategoryEditor(existing: $0, nextOrder: 0) }
        .sheet(item: $editor) { TxnEditor(mode: $0) }
        .alert(importMessage ?? "", isPresented: Binding(get: { importMessage != nil }, set: { if !$0 { importMessage = nil } })) {
            Button("OK") {}
        }
    }

    private func importFile(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            let entries = try StatementImport.parse(data: data, filename: url.lastPathComponent)
            let outcome = try StatementImport.importEntries(entries, into: context)
            importMessage = outcome.summary
        } catch {
            importMessage = error.localizedDescription
        }
    }

    private func open(_ item: CategorySpend) {
        if let category = item.category {
            if category.isBills {
                Navigation.shared.tab = .recurring
            } else {
                editor = .newIn(category, date: monthOffset == 0 ? today : month)
            }
        } else {
            showingUnclassified = true
        }
    }

    private func hint(for item: CategorySpend) -> String {
        guard let category = item.category else { return "Classify imported payments" }
        return category.isBills ? "Shows your bills" : "Adds spending to \(category.name)"
    }

    private var monthPicker: some View {
        HStack(spacing: 4) {
            Button { monthOffset = 0 } label: {
                Label(month.formatted(.dateTime.month(.wide).year()), systemImage: "calendar")
                    .font(.body.weight(.medium))
                    .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                    .padding(.horizontal, 14)
                    .background(Color.track.opacity(0.6), in: .rect(topLeadingRadius: 14, bottomLeadingRadius: 14))
            }
            .accessibilityHint("Returns to this month")
            HStack(spacing: 0) {
                Button("Previous month", systemImage: "chevron.left") { monthOffset -= 1 }.frame(width: 48, height: 48)
                Button("Next month", systemImage: "chevron.right") { monthOffset += 1 }.frame(width: 48, height: 48)
            }
            .labelStyle(.iconOnly)
            .background(Color.track.opacity(0.6), in: .rect(bottomTrailingRadius: 14, topTrailingRadius: 14))
        }
        .padding(.horizontal, 16).padding(.bottom, 14)
    }
}

private struct IncomeCard: View {
    let summary: MonthSummary

    var body: some View {
        let over = summary.left < 0
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Total monthly income").font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Image(systemName: "pencil").foregroundStyle(.secondary).accessibilityHidden(true)
            }
            Text(summary.income.money)
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .lineLimit(1).minimumScaleFactor(0.6)
            bar
            HStack {
                Text("\(summary.spent.money) spent")
                Spacer()
                Text(over ? "\((-summary.left).money) over" : "\(summary.left.money) left")
                    .fontWeight(.semibold)
                    .foregroundStyle(over ? Color.red : .positive)
            }
            .font(.subheadline)
        }
        .card(padding: 20)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private var bar: some View {
        GeometryReader { geo in
            let widths = IncomeBar.widths(spent: summary.categories.map(\.spent), income: summary.income, total: geo.size.width)
            HStack(spacing: 0) {
                ForEach(Array(summary.categories.enumerated()), id: \.element.id) { index, item in
                    Rectangle().fill(item.color).frame(width: widths[index])
                }
                Spacer(minLength: 0)
            }
            .background(Color.remaining)
            .animation(.snappy, value: widths)
        }
        .frame(height: 24)
        .clipShape(.capsule)
        .accessibilityHidden(true)
    }
}

private struct CategoryBox: View {
    let item: CategorySpend
    let summary: MonthSummary

    private var detail: String {
        if item.category == nil { return "\(item.count) to classify" }
        if item.category?.isBills == true, summary.billsUnpaid > 0 { return "\(summary.billsUnpaid.money) still due" }
        let share = NSDecimalNumber(decimal: item.spent / summary.income).doubleValue
        if share > 0, share < 0.01 { return "Under \(0.01.formatted(.percent)) of income" }
        return share.formatted(.percent.precision(.fractionLength(0))) + " of income"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: item.category?.symbol ?? "tray.full.fill")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(item.color, in: .circle)
                .accessibilityHidden(true)
            Text(item.category?.name ?? "Unclassified").font(.subheadline.weight(.medium)).lineLimit(1).padding(.top, 4)
            Text(item.spent.money).font(.title3.weight(.bold)).lineLimit(1).minimumScaleFactor(0.7)
            Text(detail).font(.footnote).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(item.color.opacity(0.16), in: .rect(cornerRadius: 20))
        .background(Color.card, in: .rect(cornerRadius: 20))
        .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(item.color.opacity(0.45)) }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private extension CategorySpend {
    var color: Color { Color(hex: category?.colorHex ?? "8A8F98") }
}

private struct IncomeEditor: View {
    let month: Date
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query private var lines: [BudgetLine]
    @State private var amount = ""

    private var parsed: Decimal? { Decimal(typed: amount).flatMap { $0 > 0 ? $0 : nil } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    AmountField(label: "Income per month", text: $amount)
                } footer: {
                    Text("Applies to \(month.formatted(.dateTime.month(.wide).year())) and every month after it. Earlier months don't change.")
                }
            }
            .navigationTitle("Monthly Income")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(parsed == nil) }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear { amount = lines.income(in: month).editable }
    }

    private func save() {
        guard let parsed else { return }
        do {
            try context.setIncome(parsed, from: month)
            if context.commit() { dismiss() }
        } catch {
            context.rollback()
            Navigation.shared.saveError = error.localizedDescription
        }
    }
}
