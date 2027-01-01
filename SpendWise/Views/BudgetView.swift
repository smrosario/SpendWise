import SwiftData
import SwiftUI

struct BudgetView: View {
    let today: Date
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    @Query private var txns: [Txn]
    @Query private var bills: [Bill]
    @Query private var lines: [BudgetLine]
    @State private var monthOffset = 0
    @State private var editing: BudgetTarget?

    private var month: Date { today.monthStart.adding(.month, monthOffset) }

    var body: some View {
        let summary = MonthSummary(month: month, today: today, categories: categories, txns: txns, bills: bills, lines: lines)
        Screen(title: "Budget") {
            Button("Add budget", systemImage: "plus.circle") { editing = .new }
        } header: {
            monthPicker
        } content: {
            spendingCard(summary)
            HStack(alignment: .top, spacing: 14) {
                Button { Navigation.shared.tab = .recurring } label: {
                    smallCard("Bills & Utilities", icon: "doc.text", headline: "\(summary.billsUnpaid.wholeMoney) left to pay",
                              detail: "\(summary.billsPaid.wholeMoney) paid", value: summary.billsPaid.fraction(of: summary.billsTotal))
                }
                Button { editing = .income } label: {
                    smallCard("Earnings", icon: "dollarsign.circle", headline: earningsHeadline(summary),
                              detail: "\(summary.earned.wholeMoney) earned", value: summary.earned.fraction(of: summary.expectedIncome))
                }
                .accessibilityHint("Sets your expected monthly income")
            }
            .buttonStyle(.plain)
            if summary.expectedIncome > 0 { unassignedRow(summary) }

            HStack {
                SectionLabel(text: "Category budgets")
                Spacer()
                Button("Add Budget") { editing = .new }.font(.subheadline.weight(.semibold))
            }
            if summary.categories.isEmpty {
                ContentUnavailableView {
                    Label("No budgets yet", systemImage: "chart.pie")
                } description: {
                    Text("Set a monthly amount for groceries, dining or anything else you want to watch.")
                } actions: {
                    Button("Add Budget") { editing = .new }.buttonStyle(.borderedProminent)
                }
                .card()
            }
            ForEach(summary.categories) { item in
                Button { editing = .category(item.category) } label: { CategoryBudgetRow(item: item) }.buttonStyle(.plain)
            }
            if summary.unbudgetedSpent > 0 {
                HStack(spacing: 12) {
                    CategoryIcon(category: nil, fallback: "infinity")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Everything Else").font(.body.weight(.medium))
                        Text("Spending without a budget").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(summary.unbudgetedSpent.money).font(.body.weight(.semibold))
                }
                .card()
                .accessibilityElement(children: .combine)
            }
        }
        .sheet(item: $editing) { BudgetEditor(target: $0, month: month) }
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

    private func spendingCard(_ summary: MonthSummary) -> some View {
        let over = summary.spendingLeft < 0
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "wallet.bifold").font(.title3).accessibilityHidden(true)
                Spacer()
                if let perDay = summary.perDay, let days = summary.daysLeft {
                    Text("\(perDay.wholeMoney)/day for \(days)d")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Color.positive)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Color.positive.opacity(0.12), in: .capsule)
                }
            }
            Text("Spending").font(.subheadline).foregroundStyle(.secondary)
            Text(summary.spendingBudget == 0 ? "No budget set" : over ? "\((-summary.spendingLeft).wholeMoney) over budget" : "\(summary.spendingLeft.wholeMoney) left to spend")
                .font(.title3.weight(.semibold))
                .foregroundStyle(over && summary.spendingBudget > 0 ? Color.red : .primary)
            ProgressBar(value: summary.spent.fraction(of: summary.spendingBudget), color: over ? .red : .progress)
            HStack {
                Text("\(summary.spent.wholeMoney) spent")
                Spacer()
                Text("\(summary.spendingBudget.wholeMoney) budgeted").foregroundStyle(.secondary)
            }
            .font(.footnote)
        }
        .card()
        .accessibilityElement(children: .combine)
    }

    private func earningsHeadline(_ summary: MonthSummary) -> String {
        if summary.expectedIncome == 0 { return "Set expected income" }
        let left = summary.expectedIncome - summary.earned
        return left > 0 ? "\(left.wholeMoney) to earn" : "All earned"
    }

    private func smallCard(_ title: String, icon: String, headline: String, detail: String, value: Double) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon).font(.title3).accessibilityHidden(true)
            Text(title).font(.footnote).foregroundStyle(.secondary)
            Text(headline).font(.subheadline.weight(.semibold)).lineLimit(2, reservesSpace: true)
            ProgressBar(value: value)
            Text(detail).font(.footnote)
        }
        .card(padding: 14)
        .accessibilityElement(children: .combine)
    }

    private func unassignedRow(_ summary: MonthSummary) -> some View {
        let short = summary.unassigned < 0
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(short ? "Over-planned" : "Left to assign").font(.subheadline.weight(.semibold))
                Text("Expected income minus bills and budgets").font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            Text((short ? -summary.unassigned : summary.unassigned).wholeMoney)
                .font(.body.weight(.semibold)).foregroundStyle(short ? Color.red : .positive)
        }
        .card()
        .accessibilityElement(children: .combine)
    }
}

private struct CategoryBudgetRow: View {
    let item: CategoryBudget
    var body: some View {
        let over = item.left < 0
        HStack(spacing: 12) {
            ZStack {
                Circle().stroke(Color.track, lineWidth: 4)
                Circle().trim(from: 0, to: item.spent.fraction(of: item.budget))
                    .stroke(over ? Color.red : Color(hex: item.category.colorHex), style: .init(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: item.category.symbol).font(.footnote).foregroundStyle(Color(hex: item.category.colorHex))
            }
            .frame(width: 42, height: 42)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.category.name).font(.body.weight(.medium))
                Text(over ? "\((-item.left).money) over" : "\(item.left.money) left to spend")
                    .font(.subheadline).foregroundStyle(over ? Color.red : .secondary)
            }
            Spacer()
            Text(item.budget.money).font(.body.weight(.semibold))
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary).accessibilityHidden(true)
        }
        .card()
        .accessibilityElement(children: .combine)
    }
}

enum BudgetTarget: Identifiable {
    case new, income, category(SpendCategory)
    var id: String {
        switch self {
        case .new: "new"
        case .income: "income"
        case .category(let category): category.id.uuidString
        }
    }
}

private struct BudgetEditor: View {
    let target: BudgetTarget
    let month: Date
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Query(sort: \SpendCategory.sortOrder) private var categories: [SpendCategory]
    @Query private var lines: [BudgetLine]
    @State private var category: SpendCategory?
    @State private var amount = ""

    private var isIncome: Bool { if case .income = target { true } else { false } }
    private var isNew: Bool { if case .new = target { true } else { false } }
    private var parsed: Decimal? {
        guard let value = Decimal(typed: amount), value > 0, isIncome || category != nil else { return nil }
        return value
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if isNew {
                        Picker("Category", selection: $category) {
                            Text("Choose").tag(SpendCategory?.none)
                            ForEach(categories.filter { lines.budget(for: $0, in: month) == 0 }) {
                                Label($0.name, systemImage: $0.symbol).tag(Optional($0))
                            }
                        }
                    }
                    AmountField(label: isIncome ? "Expected per month" : "Monthly budget", text: $amount)
                } footer: {
                    Text("Applies to \(month.formatted(.dateTime.month(.wide).year())) and every month after it. Earlier months don't change.")
                }
                if !isNew, current > 0 {
                    Button(isIncome ? "Remove Expected Income" : "Remove Budget", role: .destructive) { save(0) }
                }
            }
            .navigationTitle(isIncome ? "Expected Income" : category?.name ?? "New Budget")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { if let parsed { save(parsed) } }.disabled(parsed == nil)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            if case .category(let existing) = target { category = existing }
            amount = current.editable
        }
    }

    private var current: Decimal {
        switch target {
        case .new: 0
        case .income: lines.expectedIncome(in: month)
        case .category(let category): lines.budget(for: category, in: month)
        }
    }

    private func save(_ value: Decimal) {
        do {
            try context.setBudget(value, for: isIncome ? nil : category, from: month)
            if context.commit() { dismiss() }
        } catch {
            context.rollback()
            Navigation.shared.saveError = error.localizedDescription
        }
    }
}
