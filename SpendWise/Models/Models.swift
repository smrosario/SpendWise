import Foundation
import SwiftData

@Model
final class SpendCategory {
    var id: UUID = UUID()
    var name: String = ""
    var symbol: String = "tag.fill"
    var colorHex: String = "7A8BE0"
    var sortOrder: Int = 0

    @Relationship(deleteRule: .nullify, inverse: \Txn.category) var transactions: [Txn] = []
    @Relationship(deleteRule: .nullify, inverse: \Bill.category) var bills: [Bill] = []
    @Relationship(deleteRule: .cascade, inverse: \BudgetLine.category) var budgetLines: [BudgetLine] = []

    init(id: UUID = UUID(), name: String, symbol: String, colorHex: String, sortOrder: Int) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.colorHex = colorHex
        self.sortOrder = sortOrder
    }

    /// Fixed, so the Bills category is still recognized after it is renamed or restored from a backup.
    static let billsID = UUID(uuidString: "B1115000-0000-4000-8000-000000000001")!
    var isBills: Bool { id == Self.billsID }
}

@Model
final class Txn {
    var id: UUID = UUID()
    var title: String = ""
    var amount: Decimal = Decimal.zero
    var date: Date = Date.now
    var isIncome: Bool = false
    var note: String = ""
    var category: SpendCategory?
    var bill: Bill?
    /// The occurrence this payment settles. It outlives `bill`, so payments still count as bills after the bill is deleted.
    var billDueDate: Date?
    /// Stable ID from a bank statement import (OFX FITID or CSV fingerprint) used to skip duplicates on re-import.
    var importID: String?

    var isBillPayment: Bool { billDueDate != nil }

    init(
        id: UUID = UUID(), title: String, amount: Decimal, date: Date, isIncome: Bool = false,
        note: String = "", category: SpendCategory? = nil, bill: Bill? = nil, billDueDate: Date? = nil,
        importID: String? = nil
    ) {
        self.id = id
        self.title = title
        self.amount = amount
        self.date = date.calendarDay
        self.isIncome = isIncome
        self.note = note
        self.category = category
        self.bill = bill
        self.billDueDate = billDueDate?.calendarDay
        self.importID = importID
    }
}

@Model
final class Bill {
    var id: UUID = UUID()
    var name: String = ""
    var amount: Decimal = Decimal.zero
    var isEstimate: Bool = false
    var frequencyRaw: String = Frequency.monthly.rawValue
    /// First due date. Later occurrences are computed from it, and nothing before it is ever due.
    var anchorDate: Date = Date.now
    /// Days of advance notice. Nil turns reminders off for this bill.
    var remindDaysBefore: Int?
    var skippedDates: [Date] = []
    var companyID: String?
    var customIconSymbol: String?
    var customIconColorHex: String?
    @Attribute(.externalStorage) var customLogoData: Data?
    var category: SpendCategory?
    @Relationship(deleteRule: .nullify, inverse: \Txn.bill) var payments: [Txn] = []

    var frequency: Frequency {
        get { Frequency(rawValue: frequencyRaw) ?? .monthly }
        set { frequencyRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(), name: String, amount: Decimal, isEstimate: Bool = false, frequency: Frequency,
        anchorDate: Date, remindDaysBefore: Int? = 2, skippedDates: [Date] = [], companyID: String? = nil,
        customIconSymbol: String? = nil, customIconColorHex: String? = nil, customLogoData: Data? = nil,
        category: SpendCategory? = nil
    ) {
        self.id = id
        self.name = name
        self.amount = amount
        self.isEstimate = isEstimate
        self.frequencyRaw = frequency.rawValue
        self.anchorDate = anchorDate.calendarDay
        self.remindDaysBefore = remindDaysBefore
        self.skippedDates = skippedDates
        self.companyID = companyID
        self.customIconSymbol = customIconSymbol
        self.customIconColorHex = customIconColorHex
        self.customLogoData = customLogoData
        self.category = category
    }
}

/// A monthly amount that applies from `month` until a later line replaces it.
@Model
final class BudgetLine {
    var id: UUID = UUID()
    var month: Date = Date.now
    var amount: Decimal = Decimal.zero
    /// True for monthly income. Other lines are category limits from earlier versions, kept so old data and backups still load.
    var isIncome: Bool = false
    var category: SpendCategory?

    init(id: UUID = UUID(), month: Date, amount: Decimal, isIncome: Bool = false, category: SpendCategory? = nil) {
        self.id = id
        self.month = month.monthStart
        self.amount = amount
        self.isIncome = isIncome
        self.category = category
    }
}
