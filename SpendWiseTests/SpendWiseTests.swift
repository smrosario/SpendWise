import Foundation
import SwiftData
import Testing
@testable import SpendWise

@MainActor
struct SpendWiseTests {
    private let container: ModelContainer
    private var context: ModelContext { container.mainContext }

    init() throws {
        container = try ModelContainer(
            for: SpendCategory.self, Txn.self, Bill.self, BudgetLine.self,
            configurations: ModelConfiguration(UUID().uuidString, isStoredInMemoryOnly: true)
        )
    }

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    private func addBill(_ name: String = "Rent", amount: Decimal = 1000, _ frequency: Frequency = .monthly, due: Date, remind: Int? = 2) -> Bill {
        let bill = Bill(name: name, amount: amount, frequency: frequency, anchorDate: due, remindDaysBefore: remind)
        context.insert(bill)
        return bill
    }

    private func pay(_ bill: Bill, due: Date, on date: Date? = nil) {
        let payment = Txn(title: bill.name, amount: bill.amount, date: date ?? due, billDueDate: due)
        context.insert(payment)
        payment.bill = bill
    }

    private func summary(_ month: Date, today: Date) throws -> MonthSummary {
        MonthSummary(
            month: month, today: today,
            categories: try context.fetch(FetchDescriptor<SpendCategory>()), txns: try context.fetch(FetchDescriptor<Txn>()),
            bills: try context.fetch(FetchDescriptor<Bill>()), lines: try context.fetch(FetchDescriptor<BudgetLine>())
        )
    }

    @Test func monthEndBillReturnsToThe31stAfterFebruary() {
        let bill = addBill(due: day(2027, 1, 31))
        let due = bill.unpaidOccurrences(through: day(2027, 4, 30)).map(\.dueDate)
        #expect(due == [day(2027, 1, 31), day(2027, 2, 28), day(2027, 3, 31), day(2027, 4, 30)])
    }

    @Test func everyFrequencyAdvances() {
        let start = day(2027, 1, 15)
        let second = Frequency.allCases.map { $0.occurrence(1, from: start) }
        #expect(second == [day(2027, 1, 22), day(2027, 1, 29), day(2027, 2, 15), day(2027, 4, 15), day(2027, 7, 15), day(2028, 1, 15)])
    }

    @Test func paidAndSkippedOccurrencesAreSettled() {
        let bill = addBill(due: day(2027, 1, 5))
        pay(bill, due: day(2027, 1, 5))
        bill.skippedDates.append(day(2027, 2, 5))
        #expect(bill.nextUnpaid == day(2027, 3, 5))
    }

    @Test func deletingAPaymentMakesTheBillUnpaid() throws {
        let bill = addBill(due: day(2027, 1, 5))
        pay(bill, due: day(2027, 1, 5))
        try context.save()
        context.delete(try #require(bill.payments.first))
        try context.save()
        #expect(bill.nextUnpaid == day(2027, 1, 5))
    }

    @Test func savingABillWithoutScheduleChangesKeepsItsAnchor() {
        let bill = addBill(due: day(2027, 1, 31))
        pay(bill, due: day(2027, 1, 31))
        bill.reschedule(nextDue: day(2027, 2, 28), frequency: .monthly)
        #expect(bill.anchorDate == day(2027, 1, 31))
        bill.reschedule(nextDue: day(2027, 2, 20), frequency: .monthly)
        #expect(bill.unpaidOccurrences(through: day(2027, 3, 31)).map(\.dueDate) == [day(2027, 2, 20), day(2027, 3, 20)])
    }

    @Test func monthSummarySeparatesBillsFromSpending() throws {
        let food = SpendCategory(name: "Food", symbol: "cart", colorHex: "000000", sortOrder: 0)
        context.insert(food)
        try context.setBudget(300, for: food, from: day(2027, 9, 1))
        try context.setBudget(4000, for: nil, from: day(2027, 9, 1))
        context.insert(Txn(title: "Groceries", amount: 120.50, date: day(2027, 9, 3), category: food))
        context.insert(Txn(title: "Gift", amount: 40, date: day(2027, 9, 4)))
        context.insert(Txn(title: "Last month", amount: 99, date: day(2027, 8, 31), category: food))
        context.insert(Txn(title: "Pay", amount: 2000, date: day(2027, 9, 1), isIncome: true))
        // Paid early, in August, but it is September's rent.
        pay(addBill(due: day(2027, 9, 1)), due: day(2027, 9, 1), on: day(2027, 8, 30))
        _ = addBill("Power", amount: 60, due: day(2027, 9, 20))

        let result = try summary(day(2027, 9, 1), today: day(2027, 9, 18))
        #expect(result.spent == 160.50)
        #expect(result.spendingLeft == 139.50)
        #expect(result.unbudgetedSpent == 40)
        #expect(result.billsPaid == 1000)
        #expect(result.billsUnpaid == 60)
        #expect(result.earned == 2000)
        #expect(result.unassigned == 2640)
        #expect(result.daysLeft == 13)
        #expect(try summary(day(2027, 8, 1), today: day(2027, 9, 18)).perDay == nil)
    }

    @Test func paymentsStillCountAsBillsAfterTheBillIsDeleted() throws {
        let bill = addBill(due: day(2027, 9, 1))
        pay(bill, due: day(2027, 9, 1))
        try context.save()
        context.delete(bill)
        try context.save()
        let result = try summary(day(2027, 9, 1), today: day(2027, 9, 2))
        #expect(result.billsPaid == 1000)
        #expect(result.spent == 0)
    }

    @Test func budgetChangesApplyForwardOnly() throws {
        let food = SpendCategory(name: "Food", symbol: "cart", colorHex: "000000", sortOrder: 0)
        context.insert(food)
        try context.setBudget(300, for: food, from: day(2027, 1, 1))
        try context.setBudget(500, for: food, from: day(2027, 6, 1))
        try context.setBudget(400, for: food, from: day(2027, 3, 1))
        let lines = try context.fetch(FetchDescriptor<BudgetLine>())
        #expect([1, 2, 3, 6, 9].map { lines.budget(for: food, in: day(2027, $0, 1)) } == [300, 300, 400, 400, 400])
        #expect(lines.budget(for: food, in: day(2026, 12, 1)) == 0)
    }

    @Test func remindersCoverLeadAndDueDayForUnpaidBillsOnly() {
        let bill = addBill("Rent", .yearly, due: day(2027, 9, 10), remind: 2)
        _ = addBill("Silent", due: day(2027, 9, 10), remind: nil)
        let now = day(2027, 9, 1)
        let plan = Reminders.plan(bills: [bill], now: now, minutes: 540, showAmounts: true)
        #expect(plan.map { Calendar.current.component(.day, from: $0.fireDate) } == [8, 10])
        #expect(plan.allSatisfy { Calendar.current.component(.hour, from: $0.fireDate) == 9 })
        #expect(plan[0].title == "Rent is due in 2 days")
        #expect(!Reminders.plan(bills: [bill], now: now, minutes: 540, showAmounts: false)[0].body.contains("1,000"))
        pay(bill, due: day(2027, 9, 10))
        #expect(Reminders.plan(bills: [bill], now: now, minutes: 540, showAmounts: true).isEmpty)
    }

    @Test func silentBillsAreNotPlannedAndPlanStaysUnderTheSystemLimit() {
        let silent = addBill("Silent", due: day(2027, 9, 10), remind: nil)
        let weekly = (0..<5).map { addBill("Weekly \($0)", .weekly, due: day(2027, 9, 10)) }
        let plan = Reminders.plan(bills: weekly + [silent], now: day(2027, 9, 1), minutes: 540, showAmounts: true)
        #expect(plan.count == Reminders.limit)
        #expect(!plan.contains { $0.title.contains("Silent") })
    }

    @Test func amountsParseInTheUsersLocale() {
        let us = Locale(identifier: "en_US"), german = Locale(identifier: "de_DE")
        #expect(Decimal(typed: "1,234.56", locale: us) == Decimal(string: "1234.56"))
        #expect(Decimal(typed: "1.234,56", locale: german) == Decimal(string: "1234.56"))
        for bad in ["", ".", "12abc", "1.2.3", "-5"] { #expect(Decimal(typed: bad, locale: us) == nil) }
    }

    @Test func backupRoundTripKeepsEverything() throws {
        try Seed.demo(context)
        let before = try Backup(context).encoded()
        let counts = try (context.fetchCount(FetchDescriptor<Txn>()), context.fetchCount(FetchDescriptor<Bill>()))
        let parsed = try Backup(data: before)
        try parsed.restore(into: context)
        let after = try Backup(context)
        #expect(after.transactions.count == counts.0)
        #expect(after.bills.count == counts.1)
        #expect(after.transactions.total == parsed.transactions.total)
        #expect(after.transactions.filter { $0.billID != nil }.count == parsed.transactions.filter { $0.billID != nil }.count)
        #expect(after.transactions.filter { $0.categoryID != nil }.count == parsed.transactions.filter { $0.categoryID != nil }.count)
        #expect(after.budgets.filter { $0.categoryID != nil }.count == parsed.budgets.filter { $0.categoryID != nil }.count)
        #expect(after.bills.contains { $0.amount == Decimal(string: "59.03") })
    }

    @Test func unreadableBackupIsRejected() {
        #expect(throws: Backup.Failure.self) { try Backup(data: Data("{}".utf8)) }
    }

    @Test func periodsCoverWholeQuarters() {
        let quarter = PeriodKind.quarter.history(endingAt: day(2027, 5, 20)).last!
        #expect(quarter.contains(day(2027, 4, 1)) && quarter.contains(day(2027, 6, 30)))
        #expect(!quarter.contains(day(2027, 3, 31)) && !quarter.contains(day(2027, 7, 1)))
    }
}

private extension [Backup.Transaction] {
    var total: Decimal { reduce(0) { $0 + $1.amount } }
}
