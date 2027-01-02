import Charts
import SwiftData
import SwiftUI

struct SpendingView: View {
    let today: Date
    @Query(sort: [SortDescriptor(\Txn.date, order: .reverse), SortDescriptor(\Txn.title)]) private var txns: [Txn]
    @State private var kind = PeriodKind.month
    @State private var selectedStart: Date?
    @State private var section = Section.categories
    @AppStorage("includeBills") private var includeBills = true
    @State private var editor: TxnEditor.Mode?

    private enum Section { case categories, transactions }

    private struct Slice: Identifiable {
        let category: SpendCategory?
        let amount: Decimal
        var id: String { category?.id.uuidString ?? "none" }
        var name: String { category?.name ?? "Uncategorized" }
        var color: Color { Color(hex: category?.colorHex ?? "B4B8C0") }
    }

    var body: some View {
        let periods = kind.history(endingAt: today)
        let period = periods.first { $0.start == selectedStart } ?? periods[periods.count - 1]
        let current = txns.filter { period.contains($0.date) }
        let income = current.filter(\.isIncome).total
        let spend = current.filter { !$0.isIncome }.total

        Screen(title: "Spending", gradientDepth: 70) {
            Button("Add transaction", systemImage: "plus.circle") { editor = .new }
        } header: {
            kindPicker
            PeriodBars(periods: periods, txns: txns, selected: period) { selectedStart = $0.start }
            HStack(spacing: 16) {
                legend("Income", opacity: 1)
                legend("Spending", opacity: 0.5)
            }
            .padding(.bottom, 4)
        } content: {
            VStack(spacing: 0) {
                row("Income", icon: "arrow.down.circle", value: income)
                Divider()
                row("Total Spend", icon: "creditcard", value: spend)
                Divider()
                row("Net Income", icon: "equal.circle", value: income - spend, color: income >= spend ? .positive : .red)
            }
            .card(padding: 0)

            SectionLabel(text: period.longLabel)
            VStack(spacing: 0) {
                UnderlineTabs(options: [(.categories, "Categories"), (.transactions, "Transactions")], selection: $section)
                if section == .categories { breakdown(current) } else { list(current) }
            }
            .card(padding: 0)
        }
        .sheet(item: $editor) { TxnEditor(mode: $0) }
    }

    private var kindPicker: some View {
        HStack(spacing: 8) {
            ForEach(PeriodKind.allCases) { option in
                Button {
                    kind = option
                    selectedStart = nil
                } label: {
                    Text(option.rawValue)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14).frame(minHeight: 36)
                        .foregroundStyle(kind == option ? .black : .white)
                        .background(kind == option ? Color.gold : .white.opacity(0.14), in: .capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(kind == option ? .isSelected : [])
            }
        }
    }

    private func legend(_ text: String, opacity: Double) -> some View {
        HStack(spacing: 6) {
            Circle().fill(Color.gold.opacity(opacity)).frame(width: 7, height: 7)
            Text(text).font(.caption.weight(.medium))
        }
        .accessibilityHidden(true)
    }

    private func row(_ title: String, icon: String, value: Decimal, color: Color = .primary) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).frame(width: 36, height: 36).background(Color.track.opacity(0.5), in: .circle).accessibilityHidden(true)
            Text(title)
            Spacer()
            Text(value.money).fontWeight(.semibold).foregroundStyle(color)
        }
        .padding(.horizontal, 16).padding(.vertical, 11)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func breakdown(_ current: [Txn]) -> some View {
        let expenses = current.filter { !$0.isIncome && (includeBills || !$0.isBillPayment) }
        let slices = Dictionary(grouping: expenses) { $0.category?.id }
            .map { Slice(category: $0.value[0].category, amount: $0.value.total) }
            .sorted { ($0.amount, $1.name) > ($1.amount, $0.name) }
        let total = expenses.total

        VStack(spacing: 16) {
            Toggle("Include bills", isOn: $includeBills)
                .font(.subheadline).foregroundStyle(.secondary).tint(.accentColor)
            if slices.isEmpty {
                empty
            } else {
                Chart(slices) { slice in
                    SectorMark(angle: .value("Amount", slice.amount.double), innerRadius: .ratio(0.86), angularInset: 1.5)
                        .cornerRadius(3)
                        .foregroundStyle(slice.color)
                }
                .frame(height: 210)
                .overlay {
                    VStack(spacing: 2) {
                        Text("Total").font(.subheadline).foregroundStyle(.secondary)
                        Text(total.wholeMoney).font(.title.weight(.semibold))
                    }
                }
                .accessibilityHidden(true)
                ForEach(slices) { slice in
                    HStack(spacing: 12) {
                        CategoryIcon(category: slice.category, size: 34)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(slice.name)
                            Text(slice.amount.fraction(of: total).formatted(.percent.precision(.fractionLength(0))) + " of spending")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(slice.amount.money).fontWeight(.semibold)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .padding(16)
    }

    @ViewBuilder
    private func list(_ current: [Txn]) -> some View {
        if current.isEmpty {
            empty.padding(16)
        } else {
            LazyVStack(spacing: 0) {
                ForEach(current) { txn in
                    Button { editor = .edit(txn) } label: {
                        HStack(spacing: 12) {
                            CategoryIcon(category: txn.category, fallback: txn.isIncome ? "arrow.down" : "questionmark", size: 36)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(txn.title).lineLimit(1)
                                Text(txn.date.formatted(.dateTime.month(.abbreviated).day()) + (txn.isBillPayment ? " · Bill" : ""))
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text((txn.isIncome ? "+" : "") + txn.amount.money)
                                .fontWeight(.semibold).foregroundStyle(txn.isIncome ? Color.positive : .primary)
                        }
                        .padding(.horizontal, 16).padding(.vertical, 10)
                        .contentShape(.rect)
                        .accessibilityElement(children: .combine)
                    }
                    .buttonStyle(.plain)
                    Divider().padding(.leading, 64)
                }
            }
        }
    }

    private var empty: some View {
        ContentUnavailableView {
            Label("Nothing here yet", systemImage: "tray")
        } description: {
            Text("Transactions you add for this period show up here.")
        } actions: {
            Button("Add Transaction") { editor = .new }.buttonStyle(.borderedProminent).foregroundStyle(Color.onAccent)
        }
    }
}

private struct PeriodBars: View {
    let periods: [Period]
    let txns: [Txn]
    let selected: Period
    let onSelect: (Period) -> Void

    var body: some View {
        let totals = periods.map { period in
            let inside = txns.filter { period.contains($0.date) }
            return (period: period, income: inside.filter(\.isIncome).total, spend: inside.filter { !$0.isIncome }.total)
        }
        let peak = totals.map { max($0.income, $0.spend) }.max() ?? 0

        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(totals, id: \.period) { item in
                    Button { onSelect(item.period) } label: {
                        VStack(spacing: 6) {
                            HStack(alignment: .bottom, spacing: 5) {
                                bar(item.income, peak: peak, opacity: 1)
                                bar(item.spend, peak: peak, opacity: 0.5)
                            }
                            .frame(height: 46, alignment: .bottom)
                            Text(item.period.shortLabel).font(.caption.weight(.medium)).lineLimit(1)
                        }
                        .frame(width: 58, height: 80)
                        .overlay {
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(item.period == selected ? Color.gold : .white.opacity(0.22), lineWidth: item.period == selected ? 2 : 1)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(item.period.longLabel), income \(item.income.money), spending \(item.spend.money)")
                    .accessibilityAddTraits(item.period == selected ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
        }
        .scrollIndicators(.hidden)
        .defaultScrollAnchor(.trailing)
        .id(selected.kind)
    }

    private func bar(_ amount: Decimal, peak: Decimal, opacity: Double) -> some View {
        UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3)
            .fill(Color.gold.opacity(opacity))
            .frame(width: 10, height: max(2, 46 * amount.fraction(of: peak)))
    }
}
