import Foundation
import SwiftData

struct CategorySpend: Identifiable {
    /// Nil for spending that has no category.
    let category: SpendCategory?
    let spent: Decimal
    let count: Int
    var id: String { category?.id.uuidString ?? "none" }
}

/// One month of income, and how much of it each category has used.
struct MonthSummary {
    static let defaultIncome: Decimal = 5000

    let income: Decimal
    /// Every category in order, plus uncategorized spending when there is any.
    let categories: [CategorySpend]
    let billsUnpaid: Decimal

    var spent: Decimal { categories.reduce(0) { $0 + $1.spent } }
    var left: Decimal { income - spent }

    init(month: Date, categories allCategories: [SpendCategory], txns: [Txn], bills: [Bill], lines: [BudgetLine]) {
        let period = Period(kind: .month, start: PeriodKind.month.start(containing: month))
        // Bill payments go by due date, so rent paid a day early stays in the month it was for.
        let expenses = txns.filter { !$0.isIncome && period.contains($0.billDueDate ?? $0.date) }
        let byCategory = Dictionary(grouping: expenses) { txn in
            txn.category?.id ?? (txn.isBillPayment ? SpendCategory.billsID : nil)
        }

        var result = allCategories.map {
            let items = byCategory[$0.id] ?? []
            return CategorySpend(category: $0, spent: items.total, count: items.count)
        }
        if let uncategorized = byCategory[nil] {
            result.append(CategorySpend(category: nil, spent: uncategorized.total, count: uncategorized.count))
        }
        categories = result
        income = lines.income(in: month)
        billsUnpaid = bills.unpaidOccurrences(through: period.end)
            .filter { period.contains($0.dueDate) }
            .reduce(0) { $0 + $1.bill.amount }
    }
}

enum IncomeBar {
    /// Segment widths in points. Small amounts get a visible sliver, and overspending fills the bar exactly.
    static func widths(spent: [Decimal], income: Decimal, total: Double, minimum: Double = 4) -> [Double] {
        let scale = max(income, spent.reduce(0, +))
        guard scale > 0 else { return spent.map { _ in 0 } }
        let raw = spent.map { $0 > 0 ? max(minimum, total * $0.fraction(of: scale)) : 0 }
        let sum = raw.reduce(0, +)
        return sum > total ? raw.map { $0 * total / sum } : raw
    }
}

extension Sequence where Element == Txn {
    var total: Decimal { reduce(0) { $0 + $1.amount } }
}

extension Sequence where Element == BudgetLine {
    func income(in month: Date) -> Decimal {
        let line = filter { $0.isIncome && $0.month <= month.monthStart }.max { $0.month < $1.month }
        guard let line, line.amount > 0 else { return MonthSummary.defaultIncome }
        return line.amount
    }
}

extension ModelContext {
    /// Sets monthly income for `month` and every later month. Earlier months keep their amounts.
    func setIncome(_ amount: Decimal, from month: Date) throws {
        let start = month.monthStart
        for line in try fetch(FetchDescriptor<BudgetLine>()) where line.isIncome && line.month >= start { delete(line) }
        insert(BudgetLine(month: start, amount: amount, isIncome: true))
    }
}
