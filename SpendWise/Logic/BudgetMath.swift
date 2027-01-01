import Foundation
import SwiftData

struct CategoryBudget: Identifiable {
    let category: SpendCategory
    let budget: Decimal
    let spent: Decimal
    var id: UUID { category.id }
    var left: Decimal { budget - spent }
}

/// One month of the budget. Bill payments count only under bills, never against a category budget.
struct MonthSummary {
    let categories: [CategoryBudget]
    let spendingBudget: Decimal
    let spent: Decimal
    /// Spending in categories that have no budget this month.
    let unbudgetedSpent: Decimal
    let billsPaid: Decimal
    let billsUnpaid: Decimal
    let earned: Decimal
    let expectedIncome: Decimal
    /// Days remaining including today, or nil when the month is not the current one.
    let daysLeft: Int?

    var spendingLeft: Decimal { spendingBudget - spent }
    var billsTotal: Decimal { billsPaid + billsUnpaid }
    /// Expected income that is not yet assigned to bills or category budgets.
    var unassigned: Decimal { expectedIncome - billsTotal - spendingBudget }

    var perDay: Decimal? {
        guard let daysLeft, daysLeft > 0, spendingLeft > 0 else { return nil }
        return spendingLeft / Decimal(daysLeft)
    }

    init(month: Date, today: Date, categories allCategories: [SpendCategory], txns: [Txn], bills: [Bill], lines: [BudgetLine]) {
        let period = Period(kind: .month, start: PeriodKind.month.start(containing: month))
        let inMonth = txns.filter { period.contains($0.date) }
        let everyday = inMonth.filter { !$0.isIncome && !$0.isBillPayment }

        categories = allCategories.compactMap { category in
            let budget = lines.budget(for: category, in: month)
            guard budget > 0 else { return nil }
            return CategoryBudget(
                category: category, budget: budget,
                spent: everyday.filter { $0.category?.id == category.id }.total
            )
        }
        spendingBudget = categories.reduce(0) { $0 + $1.budget }
        spent = everyday.total
        unbudgetedSpent = spent - categories.reduce(0) { $0 + $1.spent }

        // Grouped by due date, so rent paid a day early stays in the month it was for.
        billsPaid = txns.filter { $0.billDueDate.map(period.contains) ?? false }.total
        billsUnpaid = bills.unpaidOccurrences(through: period.end)
            .filter { period.contains($0.dueDate) }
            .reduce(0) { $0 + $1.bill.amount }

        earned = inMonth.filter(\.isIncome).total
        expectedIncome = lines.expectedIncome(in: month)
        daysLeft = period.contains(today) ? period.end.days(since: today) : nil
    }
}

extension Sequence where Element == Txn {
    var total: Decimal { reduce(0) { $0 + $1.amount } }
}

extension Sequence where Element == BudgetLine {
    func budget(for category: SpendCategory, in month: Date) -> Decimal {
        filter { !$0.isIncome && $0.category?.id == category.id }.effective(in: month)
    }

    func expectedIncome(in month: Date) -> Decimal {
        filter(\.isIncome).effective(in: month)
    }

    private func effective(in month: Date) -> Decimal {
        filter { $0.month <= month.monthStart }.max { $0.month < $1.month }?.amount ?? 0
    }
}

extension ModelContext {
    /// Sets a budget for `month` and every later month. Earlier months keep their amounts.
    /// A nil category sets expected income.
    func setBudget(_ amount: Decimal, for category: SpendCategory?, from month: Date) throws {
        let start = month.monthStart
        for line in try fetch(FetchDescriptor<BudgetLine>()) where line.month >= start {
            let matches = category.map { !line.isIncome && line.category?.id == $0.id } ?? line.isIncome
            if matches { delete(line) }
        }
        insert(BudgetLine(month: start, amount: amount, isIncome: category == nil, category: category))
    }
}
