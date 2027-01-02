import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct Backup: Codable {
    struct Category: Codable { var id: UUID; var name, symbol, colorHex: String; var sortOrder: Int }
    struct Transaction: Codable {
        var id: UUID; var title: String; var amount: Decimal; var date: Date; var isIncome: Bool
        var note: String; var categoryID, billID: UUID?; var billDueDate: Date?; var importID: String?
    }
    struct RecurringBill: Codable {
        var id: UUID; var name: String; var amount: Decimal; var isEstimate: Bool; var frequency: String
        var anchorDate: Date; var remindDaysBefore: Int?; var skippedDates: [Date]; var categoryID: UUID?
        var companyID: String?; var customIconSymbol: String?; var customIconColorHex: String?; var customLogoData: Data?
    }
    struct Budget: Codable { var id: UUID; var month: Date; var amount: Decimal; var isIncome: Bool; var categoryID: UUID? }

    enum Failure: LocalizedError {
        case unsupportedVersion, unreadable
        var errorDescription: String? {
            switch self {
            case .unsupportedVersion: "This backup was made by a newer version of SpendWise."
            case .unreadable: "This file isn't a SpendWise backup."
            }
        }
    }

    static let currentVersion = 1
    var version = Backup.currentVersion
    var categories: [Category]
    var transactions: [Transaction]
    var bills: [RecurringBill]
    var budgets: [Budget]

    init(_ context: ModelContext) throws {
        categories = try context.fetch(FetchDescriptor<SpendCategory>()).map {
            Category(id: $0.id, name: $0.name, symbol: $0.symbol, colorHex: $0.colorHex, sortOrder: $0.sortOrder)
        }
        transactions = try context.fetch(FetchDescriptor<Txn>()).map {
            Transaction(id: $0.id, title: $0.title, amount: $0.amount, date: $0.date, isIncome: $0.isIncome, note: $0.note,
                        categoryID: $0.category?.id, billID: $0.bill?.id, billDueDate: $0.billDueDate, importID: $0.importID)
        }
        bills = try context.fetch(FetchDescriptor<Bill>()).map {
            RecurringBill(id: $0.id, name: $0.name, amount: $0.amount, isEstimate: $0.isEstimate, frequency: $0.frequencyRaw,
                          anchorDate: $0.anchorDate, remindDaysBefore: $0.remindDaysBefore, skippedDates: $0.skippedDates,
                          categoryID: $0.category?.id, companyID: $0.companyID, customIconSymbol: $0.customIconSymbol,
                          customIconColorHex: $0.customIconColorHex, customLogoData: $0.customLogoData)
        }
        budgets = try context.fetch(FetchDescriptor<BudgetLine>()).map {
            Budget(id: $0.id, month: $0.month, amount: $0.amount, isIncome: $0.isIncome, categoryID: $0.category?.id)
        }
    }

    init(data: Data) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let backup = try? decoder.decode(Backup.self, from: data) else { throw Failure.unreadable }
        guard backup.version <= Self.currentVersion else { throw Failure.unsupportedVersion }
        self = backup
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    /// Replaces everything in the store. If saving fails, the existing data is kept.
    func restore(into context: ModelContext) throws {
        do {
            try context.deleteEverything()
            var categoryByID: [UUID: SpendCategory] = [:]
            for item in categories {
                let category = SpendCategory(id: item.id, name: item.name, symbol: item.symbol, colorHex: item.colorHex, sortOrder: item.sortOrder)
                context.insert(category)
                categoryByID[item.id] = category
            }
            var billByID: [UUID: Bill] = [:]
            for item in bills {
                let bill = Bill(id: item.id, name: item.name, amount: item.amount, isEstimate: item.isEstimate,
                                frequency: Frequency(rawValue: item.frequency) ?? .monthly, anchorDate: item.anchorDate,
                                remindDaysBefore: item.remindDaysBefore, skippedDates: item.skippedDates,
                                companyID: item.companyID, customIconSymbol: item.customIconSymbol,
                                customIconColorHex: item.customIconColorHex, customLogoData: item.customLogoData)
                context.insert(bill)
                bill.category = item.categoryID.flatMap { categoryByID[$0] }
                billByID[item.id] = bill
            }
            for item in transactions {
                let txn = Txn(id: item.id, title: item.title, amount: item.amount, date: item.date, isIncome: item.isIncome,
                              note: item.note, billDueDate: item.billDueDate, importID: item.importID)
                context.insert(txn)
                txn.category = item.categoryID.flatMap { categoryByID[$0] }
                txn.bill = item.billID.flatMap { billByID[$0] }
            }
            for item in budgets {
                let line = BudgetLine(id: item.id, month: item.month, amount: item.amount, isIncome: item.isIncome)
                context.insert(line)
                line.category = item.categoryID.flatMap { categoryByID[$0] }
            }
            try Seed.prepareCategories(context)
            try context.save()
        } catch {
            context.rollback()
            throw error
        }
    }
}

struct BackupFile: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    var data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

extension ModelContext {
    func deleteEverything() throws {
        for item in try fetch(FetchDescriptor<Txn>()) { delete(item) }
        for item in try fetch(FetchDescriptor<BudgetLine>()) { delete(item) }
        for item in try fetch(FetchDescriptor<Bill>()) { delete(item) }
        for item in try fetch(FetchDescriptor<SpendCategory>()) { delete(item) }
    }
}
