import Foundation
import SwiftData
import UniformTypeIdentifiers

struct StatementEntry: Equatable {
    let date: Date
    let title: String
    let amount: Decimal
    let isIncome: Bool
    let isTransfer: Bool
    let importID: String
}

struct StatementImportResult: Equatable {
    var importedExpenses = 0
    var importedIncome = 0
    var skippedDuplicates = 0
    var skippedTransfers = 0
    var skippedPaidBills = 0

    var totalImported: Int { importedExpenses + importedIncome }

    var summary: String {
        var parts: [String] = []
        if importedExpenses > 0 {
            parts.append("\(importedExpenses) \(importedExpenses == 1 ? "payment" : "payments") added to Unclassified")
        }
        if importedIncome > 0 {
            parts.append("\(importedIncome) \(importedIncome == 1 ? "deposit" : "deposits") added as income")
        }
        if parts.isEmpty {
            parts.append("No new transactions to import")
        }
        var skipped: [String] = []
        if skippedDuplicates > 0 { skipped.append("\(skippedDuplicates) duplicate\(skippedDuplicates == 1 ? "" : "s")") }
        if skippedPaidBills > 0 { skipped.append("\(skippedPaidBills) paid bill\(skippedPaidBills == 1 ? "" : "s")") }
        if skippedTransfers > 0 { skipped.append("\(skippedTransfers) transfer\(skippedTransfers == 1 ? "" : "s")") }
        if !skipped.isEmpty {
            parts.append("Skipped " + skipped.joined(separator: ", "))
        }
        return parts.joined(separator: ". ") + "."
    }
}

enum StatementImport {
    enum Failure: LocalizedError {
        case unreadable
        case noTransactions

        var errorDescription: String? {
            switch self {
            case .unreadable: "This file couldn't be read as a CSV, QFX, or OFX bank statement."
            case .noTransactions: "No transactions were found in this file."
            }
        }
    }

    static var allowedTypes: [UTType] {
        [.commaSeparatedText, .plainText, .xml, .data]
    }

    /// Parses a DCU (or standard bank) QFX/OFX or CSV file into normalized entries.
    static func parse(data: Data, filename: String = "") throws -> [StatementEntry] {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            throw Failure.unreadable
        }
        let ext = URL(fileURLWithPath: filename).pathExtension.lowercased()
        let looksLikeOFX = ext == "qfx" || ext == "ofx"
            || text.range(of: "<STMTTRN>", options: .caseInsensitive) != nil
            || text.range(of: "OFXHEADER:", options: .caseInsensitive) != nil

        let entries = looksLikeOFX ? parseOFX(text) : parseCSV(text)
        guard !entries.isEmpty else { throw Failure.noTransactions }
        return entries
    }

    /// Imports parsed entries into SwiftData. Card purchases land in Unclassified (`category = nil`).
    @discardableResult
    static func importEntries(_ entries: [StatementEntry], into context: ModelContext) throws -> StatementImportResult {
        let existing = try context.fetch(FetchDescriptor<Txn>())
        // Purchases already in the app can each match only one statement entry, so a second
        // identical charge on the statement is still imported as its own purchase.
        var pool = existing
        var seenIDs = Set(existing.compactMap(\.importID))
        var result = StatementImportResult()

        for entry in entries {
            if entry.isTransfer {
                result.skippedTransfers += 1
                continue
            }
            if seenIDs.contains(entry.importID) {
                result.skippedDuplicates += 1
                continue
            }
            if let match = walletMatch(entry, in: pool) {
                pool.removeAll { $0 === match }
                result.skippedDuplicates += 1
                continue
            }
            if let match = duplicateMatch(entry, in: pool) {
                pool.removeAll { $0 === match }
                result.skippedDuplicates += 1
                continue
            }
            if !entry.isIncome, let match = paidBillMatch(entry, in: pool) {
                pool.removeAll { $0 === match }
                result.skippedPaidBills += 1
                continue
            }

            let txn = Txn(
                title: entry.title,
                amount: entry.amount,
                date: entry.date,
                isIncome: entry.isIncome,
                category: nil,
                importID: entry.importID
            )
            context.insert(txn)
            seenIDs.insert(entry.importID)
            if entry.isIncome {
                result.importedIncome += 1
            } else {
                result.importedExpenses += 1
            }
        }
        try context.save()
        return result
    }

    // MARK: - OFX / QFX

    private static func parseOFX(_ text: String) -> [StatementEntry] {
        let pattern = "<STMTTRN>([\\s\\S]*?)</STMTTRN>"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))

        var entries: [StatementEntry] = []
        for match in matches {
            let block = ns.substring(with: match.range(at: 1))
            guard let dateStr = ofxField("DTPOSTED", in: block),
                  let date = parseOFXDate(dateStr),
                  let amtStr = ofxField("TRNAMT", in: block),
                  let signed = parseDecimal(amtStr),
                  signed != 0
            else { continue }

            let trnType = (ofxField("TRNTYPE", in: block) ?? "").uppercased()
            let name = decodeEntities(ofxField("NAME", in: block) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let memo = decodeEntities(ofxField("MEMO", in: block) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let title = cleanTitle(name.isEmpty ? memo : name)
            guard !title.isEmpty else { continue }

            let isIncome: Bool
            if signed < 0 {
                isIncome = false
            } else if trnType == "DEBIT" || trnType == "POS" {
                isIncome = false
            } else {
                isIncome = true
            }
            let amount = signed < 0 ? -signed : signed
            let isTransfer = trnType == "XFER" || looksLikeTransfer(title: title, memo: memo, isIncome: isIncome)

            let fitID = ofxField("FITID", in: block)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let importID = (fitID?.isEmpty == false)
                ? "ofx:\(fitID!)"
                : fingerprint(date: date, amount: amount, title: title, isIncome: isIncome)

            entries.append(StatementEntry(
                date: date, title: title, amount: amount,
                isIncome: isIncome, isTransfer: isTransfer, importID: importID
            ))
        }
        return entries
    }

    private static func ofxField(_ tag: String, in block: String) -> String? {
        let pattern = "<\(tag)>([^<\\r\\n]+)"
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
        let ns = block as NSString
        guard let match = regex.firstMatch(in: block, range: NSRange(location: 0, length: ns.length)) else { return nil }
        return ns.substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func parseOFXDate(_ raw: String) -> Date? {
        let digits = raw.prefix(8)
        guard digits.count == 8,
              let year = Int(digits.prefix(4)),
              let month = Int(digits.dropFirst(4).prefix(2)),
              let day = Int(digits.dropFirst(6).prefix(2))
        else { return nil }
        var parts = DateComponents()
        parts.year = year; parts.month = month; parts.day = day
        return Calendar.current.date(from: parts)?.calendarDay
    }

    // MARK: - CSV

    private static func parseCSV(_ text: String) -> [StatementEntry] {
        let cleaned = text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        let rows = parseCSVRows(cleaned).filter { row in row.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty } }
        guard rows.count >= 2 else { return [] }

        guard let headerIndex = rows.prefix(10).firstIndex(where: isHeaderRow) else { return [] }
        let headers = rows[headerIndex].map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }

        let dateCol = headers.firstIndex { $0.contains("date") }
        let descCol = headers.firstIndex { $0.contains("description") || $0.contains("payee") || $0.contains("merchant") || $0 == "name" }
            ?? headers.firstIndex { $0.contains("memo") || $0.contains("transaction") }
        let memoCol = headers.firstIndex { $0.contains("memo") }
        let amountCol = headers.firstIndex { $0 == "amount" || $0.contains("amount") }
        let debitCol = headers.firstIndex { $0.contains("debit") || $0.contains("withdrawal") || $0.contains("outflow") }
        let creditCol = headers.firstIndex { $0.contains("credit") || $0.contains("deposit") || $0.contains("inflow") }
        let typeCol = headers.firstIndex { $0 == "type" || $0 == "transaction type" || $0 == "debit/credit" }

        guard let dateCol, let descCol, (amountCol != nil || debitCol != nil || creditCol != nil) else { return [] }

        var entries: [StatementEntry] = []
        var counts: [String: Int] = [:]

        for row in rows.dropFirst(headerIndex + 1) {
            guard dateCol < row.count, descCol < row.count,
                  let date = parseCSVDate(row[dateCol])
            else { continue }

            let rawDesc = row[descCol].trimmingCharacters(in: .whitespacesAndNewlines)
            let rawMemo = (memoCol != nil && memoCol! < row.count) ? row[memoCol!].trimmingCharacters(in: .whitespacesAndNewlines) : ""
            let title = cleanTitle(rawDesc.isEmpty ? rawMemo : rawDesc)
            guard !title.isEmpty else { continue }

            let parsedAmount: (Decimal, Bool)?
            if let amountCol, amountCol < row.count, let signed = parseDecimal(row[amountCol]), signed != 0 {
                let typeVal = (typeCol != nil && typeCol! < row.count) ? row[typeCol!].lowercased() : ""
                let isIncome: Bool
                if typeVal.contains("debit") || typeVal == "d" {
                    isIncome = false
                } else if typeVal.contains("credit") || typeVal == "c" {
                    isIncome = true
                } else {
                    isIncome = signed > 0
                }
                parsedAmount = (signed < 0 ? -signed : signed, isIncome)
            } else if let debitCol, debitCol < row.count, let debit = parseDecimal(row[debitCol]), debit != 0 {
                parsedAmount = (debit < 0 ? -debit : debit, false)
            } else if let creditCol, creditCol < row.count, let credit = parseDecimal(row[creditCol]), credit != 0 {
                parsedAmount = (credit < 0 ? -credit : credit, true)
            } else {
                parsedAmount = nil
            }
            guard let (amount, isIncome) = parsedAmount else { continue }

            let isTransfer = looksLikeTransfer(title: title, memo: rawMemo, isIncome: isIncome)
            let baseID = fingerprint(date: date, amount: amount, title: title, isIncome: isIncome)
            let occurrence = (counts[baseID] ?? 0) + 1
            counts[baseID] = occurrence
            let importID = occurrence == 1 ? baseID : "\(baseID)#\(occurrence)"

            entries.append(StatementEntry(
                date: date, title: title, amount: amount,
                isIncome: isIncome, isTransfer: isTransfer, importID: importID
            ))
        }
        return entries
    }

    private static func isHeaderRow(_ row: [String]) -> Bool {
        let lower = row.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
        let hasDate = lower.contains { $0.contains("date") }
        let hasAmount = lower.contains { $0.contains("amount") || $0.contains("debit") || $0.contains("credit") || $0.contains("withdrawal") }
        return hasDate && hasAmount
    }

    private static func parseCSVRows(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        let chars = Array(text)
        var i = 0

        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" {
                        field.append("\"")
                        i += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(c)
                }
            } else {
                switch c {
                case "\"": inQuotes = true
                case ",":
                    row.append(field)
                    field = ""
                case "\r":
                    row.append(field)
                    rows.append(row)
                    row = []
                    field = ""
                    if i + 1 < chars.count && chars[i + 1] == "\n" { i += 1 }
                case "\n":
                    row.append(field)
                    rows.append(row)
                    row = []
                    field = ""
                default:
                    field.append(c)
                }
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows
    }

    private static func parseCSVDate(_ raw: String) -> Date? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let formats = ["MM/dd/yyyy", "M/d/yyyy", "yyyy-MM-dd", "MM-dd-yyyy", "M/d/yy", "MM/dd/yy"]
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        for format in formats {
            formatter.dateFormat = format
            if let date = formatter.date(from: trimmed) { return date.calendarDay }
        }
        return nil
    }

    // MARK: - Helpers

    private static func parseDecimal(_ raw: String) -> Decimal? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        let accountingNegative = s.hasPrefix("(") && s.hasSuffix(")")
        if accountingNegative { s = String(s.dropFirst().dropLast()) }
        s = s.replacingOccurrences(of: "$", with: "")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: " ", with: "")
        guard let value = Decimal(string: s, locale: Locale(identifier: "en_US_POSIX")) else { return nil }
        return accountingNegative ? -abs(value) : value
    }

    private static func decodeEntities(_ text: String) -> String {
        text.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
    }

    private static func cleanTitle(_ raw: String) -> String {
        raw.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    private static func normalize(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    private static func fingerprint(date: Date, amount: Decimal, title: String, isIncome: Bool) -> String {
        let day = date.formatted(.iso8601.year().month().day())
        return "csv:\(day):\(amount):\(isIncome ? "in" : "out"):\(normalize(title))"
    }

    private static func looksLikeTransfer(title: String, memo: String, isIncome: Bool) -> Bool {
        let combined = "\(title) \(memo)".lowercased()
        let transferPhrases = [
            "payment thank you", "payment - thank you", "online payment", "autopay payment",
            "credit card payment", "visa payment", "dcu visa", "transfer to ", "transfer from ",
            "home banking transfer", "internet transfer", "internal transfer",
        ]
        if transferPhrases.contains(where: { combined.contains($0) }) { return true }
        if isIncome && combined.contains("payment") && combined.contains("thank you") { return true }
        return false
    }

    private static func duplicateMatch(_ entry: StatementEntry, in existing: [Txn]) -> Txn? {
        let target = normalize(entry.title)
        return existing.first { txn in
            guard txn.isIncome == entry.isIncome, txn.amount == entry.amount else { return false }
            return abs(txn.date.days(since: entry.date)) <= 1 && normalize(txn.title) == target
        }
    }

    /// A purchase already logged from an Apple Pay tap. Statements post a day or two after the tap,
    /// and bank titles often add store numbers, so allow a short lag and a contained merchant name.
    private static func walletMatch(_ entry: StatementEntry, in existing: [Txn]) -> Txn? {
        guard !entry.isIncome else { return nil }
        let target = normalize(entry.title)
        guard target.count >= 4 else { return nil }
        return existing.first { txn in
            guard txn.importID?.hasPrefix("wallet:") == true,
                  !txn.isIncome, txn.amount == entry.amount
            else { return false }
            let lag = entry.date.days(since: txn.date)
            guard lag >= -1, lag <= 4 else { return false }
            let name = normalize(txn.title)
            guard name.count >= 4 else { return false }
            return target == name || target.contains(name) || name.contains(target)
        }
    }

    private static func paidBillMatch(_ entry: StatementEntry, in existing: [Txn]) -> Txn? {
        let entryWords = words(entry.title)
        return existing.first { txn in
            guard txn.isBillPayment, txn.amount == entry.amount else { return false }
            guard abs(txn.date.days(since: entry.date)) <= 5 else { return false }
            return !entryWords.isDisjoint(with: words(txn.title))
        }
    }

    private static func words(_ text: String) -> Set<String> {
        Set(text.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted).filter { $0.count >= 3 })
    }
}
