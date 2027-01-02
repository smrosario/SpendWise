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

    private func summary(_ month: Date) throws -> MonthSummary {
        MonthSummary(
            month: month,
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

    private func addCategory(_ name: String, color: String = "000000", id: UUID = UUID(), order: Int = 0) -> SpendCategory {
        let category = SpendCategory(id: id, name: name, symbol: "tag", colorHex: color, sortOrder: order)
        context.insert(category)
        return category
    }

    @Test func monthSummaryTracksSpendingAgainstIncome() throws {
        let bills = addCategory("Bills", id: SpendCategory.billsID), food = addCategory("Food")
        context.insert(Txn(title: "Groceries", amount: 120.50, date: day(2027, 9, 3), category: food))
        context.insert(Txn(title: "Gift", amount: 40, date: day(2027, 9, 4)))
        context.insert(Txn(title: "Last month", amount: 99, date: day(2027, 8, 31), category: food))
        context.insert(Txn(title: "Pay", amount: 2000, date: day(2027, 9, 1), isIncome: true))
        // Paid early, in August, but it is September's rent.
        pay(addBill(due: day(2027, 9, 1)), due: day(2027, 9, 1), on: day(2027, 8, 30))
        _ = addBill("Power", amount: 60, due: day(2027, 9, 20))

        let result = try summary(day(2027, 9, 1))
        #expect(result.income == 5000)
        #expect(result.categories.first { $0.category === bills }?.spent == 1000)
        #expect(result.categories.first { $0.category === food }?.spent == 120.50)
        #expect(result.categories.last?.category == nil && result.categories.last?.spent == 40)
        #expect(result.left == 3839.50)
        #expect(result.billsUnpaid == 60)
    }

    @Test func incomeBarShowsSliversAndNeverOverflows() {
        #expect(IncomeBar.widths(spent: [0, 0], income: 5000, total: 300) == [0, 0])
        #expect(IncomeBar.widths(spent: [2500, 5], income: 5000, total: 300) == [150, 4])
        #expect(IncomeBar.widths(spent: [6000, 2000], income: 5000, total: 300) == [225, 75])
        #expect(IncomeBar.widths(spent: [4999, 1], income: 5000, total: 300).reduce(0, +) <= 300.001)
    }

    @Test func miscIsAddedOnceAndStaysDeleted() throws {
        let defaults = try #require(UserDefaults(suiteName: UUID().uuidString))
        _ = addCategory("Bills", id: SpendCategory.billsID)
        func misc() throws -> SpendCategory? { try context.fetch(FetchDescriptor<SpendCategory>()).first { $0.name == "Misc." } }
        try Seed.prepareCategories(context, defaults: defaults)
        context.delete(try #require(try misc()))
        try context.save()
        try Seed.prepareCategories(context, defaults: defaults)
        #expect(try misc() == nil)
    }

    @Test func olderCategoriesUpgradeWithoutLosingSpending() throws {
        let dining = addCategory("Dining", color: "E39A5B"), transport = addCategory("Transport", color: "5F8FD9", order: 1), custom = addCategory("Pets", order: 2)
        let utilities = addCategory("Utilities")
        _ = addCategory("Health")
        context.insert(Txn(title: "Gas", amount: 30, date: day(2027, 9, 3), category: transport))
        context.insert(Txn(title: "Lunch", amount: 12, date: day(2027, 9, 3), category: dining))
        let power = addBill("Power", due: day(2027, 9, 1))
        power.category = utilities
        try context.save()

        try Seed.prepareCategories(context)
        try context.save()
        let after = try context.fetch(FetchDescriptor<SpendCategory>(sortBy: [SortDescriptor(\.sortOrder)]))
        #expect(after.map(\.name) == ["Bills", "Groceries", "Home", "Entertainment", "Restaurants", "Misc.", "Transport", "Pets"])
        #expect(after[4] === dining && dining.colorHex == "E5533D" && dining.transactions.count == 1)
        #expect(power.category?.isBills == true)
        #expect(Set(after.prefix(7).map(\.colorHex)).count == 7 && transport.colorHex != "5F8FD9")
        #expect(transport.transactions.count == 1 && after.contains { $0 === custom })

        try Seed.prepareCategories(context)
        #expect(try context.fetchCount(FetchDescriptor<SpendCategory>()) == 8)
    }

    @Test func paymentsStillCountAsBillsAfterTheBillIsDeleted() throws {
        _ = addCategory("Bills", id: SpendCategory.billsID)
        let bill = addBill(due: day(2027, 9, 1))
        pay(bill, due: day(2027, 9, 1))
        try context.save()
        context.delete(bill)
        try context.save()
        #expect(try summary(day(2027, 9, 1)).categories.map(\.spent) == [1000])
    }

    @Test func incomeChangesApplyForwardOnly() throws {
        try context.setIncome(3000, from: day(2027, 2, 1))
        try context.setIncome(6000, from: day(2027, 6, 1))
        try context.setIncome(4000, from: day(2027, 3, 1))
        let lines = try context.fetch(FetchDescriptor<BudgetLine>())
        #expect([1, 2, 3, 6, 9].map { lines.income(in: day(2027, $0, 1)) } == [5000, 3000, 4000, 4000, 4000])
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
        try context.setIncome(4200, from: day(2027, 1, 1))
        try context.save()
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
        #expect(after.budgets.map(\.amount) == [4200])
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

    @Test func qfxImportPlacesCardPurchasesInUnclassifiedAndSkipsDuplicatesAndTransfers() throws {
        let bills = addCategory("Bills", id: SpendCategory.billsID)
        let spotify = addBill("Spotify", due: day(2027, 1, 5))
        spotify.amount = Decimal(string: "11.99")!
        spotify.category = bills
        let payment = Txn(title: "Spotify", amount: spotify.amount, date: day(2027, 1, 5), category: bills, bill: spotify, billDueDate: day(2027, 1, 5))
        context.insert(payment)
        try context.save()

        let qfx = """
        OFXHEADER:100
        <OFX><CREDITCARDMSGSRSV1><CCSTMTTRNRS><CCSTMTRS><BANKTRANLIST>
        <STMTTRN>
        <TRNTYPE>DEBIT
        <DTPOSTED>20270102120000[-5:EST]
        <TRNAMT>-64.50
        <FITID>DCU001
        <NAME>TRADER JOE&apos;S #123
        </STMTTRN>
        <STMTTRN>
        <TRNTYPE>DEBIT
        <DTPOSTED>20270106120000[-5:EST]
        <TRNAMT>-11.99
        <FITID>DCU002
        <NAME>SPOTIFY USA
        </STMTTRN>
        <STMTTRN>
        <TRNTYPE>CREDIT
        <DTPOSTED>20270107120000[-5:EST]
        <TRNAMT>450.00
        <FITID>DCU003
        <NAME>ONLINE PAYMENT THANK YOU
        </STMTTRN>
        </BANKTRANLIST></CCSTMTRS></CCSTMTTRNRS></CREDITCARDMSGSRSV1></OFX>
        """
        let entries = try StatementImport.parse(data: Data(qfx.utf8), filename: "account_history.qfx")
        let first = try StatementImport.importEntries(entries, into: context)
        #expect(first.importedExpenses == 1)
        #expect(first.skippedPaidBills == 1)
        #expect(first.skippedTransfers == 1)

        let txns = try context.fetch(FetchDescriptor<Txn>())
        let imported = try #require(txns.first { $0.importID == "ofx:DCU001" })
        #expect(imported.title == "TRADER JOE'S #123")
        #expect(imported.amount == Decimal(string: "64.50"))
        #expect(imported.category == nil && !imported.isIncome)

        // Re-importing the same file skips everything as duplicate or transfer.
        let second = try StatementImport.importEntries(entries, into: context)
        #expect(second.totalImported == 0 && second.skippedDuplicates == 1 && second.skippedPaidBills == 1 && second.skippedTransfers == 1)
    }

    @Test func csvImportHandlesSignedAndSplitColumns() throws {
        let csv = """
        Date,Description,Amount
        01/02/2027,"COSTCO WHSE #1042, MI",-142.30
        01/03/2027,PAYROLL DIRECT DEPOSIT,2500.00
        01/04/2027,TRANSFER TO SAVINGS,-200.00
        """
        let entries = try StatementImport.parse(data: Data(csv.utf8), filename: "dcu.csv")
        let outcome = try StatementImport.importEntries(entries, into: context)
        #expect(outcome.importedExpenses == 1 && outcome.importedIncome == 1 && outcome.skippedTransfers == 1)

        let splitCSV = """
        Date,Description,Debit,Credit
        01/05/2027,BLUE BOTTLE COFFEE,$7.50,
        """
        let splitEntries = try StatementImport.parse(data: Data(splitCSV.utf8), filename: "split.csv")
        let splitOutcome = try StatementImport.importEntries(splitEntries, into: context)
        #expect(splitOutcome.importedExpenses == 1)
    }

    @Test func walletTapLogsExpenseIntoUnclassified() throws {
        let outcome = WalletCapture.record(amount: 12.34, merchant: "Blue Bottle Coffee", card: "DCU Visa", date: day(2027, 1, 2), in: context)
        if case .logged(let merchant, let amount) = outcome {
            #expect(merchant == "Blue Bottle Coffee")
            #expect(amount == Decimal(string: "12.34"))
        } else {
            Issue.record("expected logged, got \(outcome.message)")
        }

        let txns = try context.fetch(FetchDescriptor<Txn>())
        #expect(txns.count == 1)
        let txn = try #require(txns.first)
        #expect(txn.title == "Blue Bottle Coffee")
        #expect(txn.amount == Decimal(string: "12.34"))
        #expect(txn.category == nil && !txn.isIncome)
        #expect(txn.note.contains("DCU Visa"))
        #expect(txn.importID?.hasPrefix("wallet:") == true)
    }

    @Test func walletTapIgnoresDoubleFireWithinTenMinutesButAllowsLaterRepeat() throws {
        let at = day(2027, 1, 2)
        WalletCapture.record(amount: 5.50, merchant: "Blue Bottle", card: nil, date: at, in: context)
        let again = WalletCapture.record(amount: 5.50, merchant: "BLUE BOTTLE", card: nil, date: at.addingTimeInterval(300), in: context)
        if case .duplicate = again {} else { Issue.record("expected duplicate, got \(again.message)") }
        #expect(try context.fetchCount(FetchDescriptor<Txn>()) == 1)

        let later = WalletCapture.record(amount: 5.50, merchant: "Blue Bottle", card: nil, date: at.addingTimeInterval(660), in: context)
        if case .logged = later {} else { Issue.record("expected logged, got \(later.message)") }
        #expect(try context.fetchCount(FetchDescriptor<Txn>()) == 2)
    }

    @Test func walletTapRejectsInvalidAmountsAndFallsBackOnEmptyMerchant() throws {
        for bad in [0.0, -3.25, Double.nan, Double.infinity] {
            let outcome = WalletCapture.record(amount: bad, merchant: "Cafe", card: nil, date: day(2027, 1, 2), in: context)
            if case .invalid = outcome {} else { Issue.record("expected invalid for \(bad), got \(outcome.message)") }
        }
        #expect(try context.fetchCount(FetchDescriptor<Txn>()) == 0)

        let outcome = WalletCapture.record(amount: 1, merchant: "  ", card: nil, date: day(2027, 1, 2), in: context)
        if case .logged(let merchant, _) = outcome {
            #expect(merchant == "Apple Pay purchase")
        } else {
            Issue.record("expected logged fallback merchant, got \(outcome.message)")
        }
    }

    @Test func statementImportSkipsWalletCapturedPurchaseOnce() throws {
        WalletCapture.record(amount: 84.50, merchant: "Trader Joe's", card: "DCU Visa", date: day(2027, 1, 2), in: context)
        let amount = Decimal(string: "84.50")!
        // The statement posts two days after the tap, with a store number added to the title.
        let entries = [
            StatementEntry(date: day(2027, 1, 4), title: "TRADER JOES #123", amount: amount, isIncome: false, isTransfer: false, importID: "ofx:POST1"),
            StatementEntry(date: day(2027, 1, 4), title: "TRADER JOES #123", amount: amount, isIncome: false, isTransfer: false, importID: "ofx:POST2"),
        ]
        let outcome = try StatementImport.importEntries(entries, into: context)
        #expect(outcome.skippedDuplicates == 1 && outcome.importedExpenses == 1)
        #expect(try context.fetchCount(FetchDescriptor<Txn>()) == 2)
    }
}

private extension [Backup.Transaction] {
    var total: Decimal { reduce(0) { $0 + $1.amount } }
}
