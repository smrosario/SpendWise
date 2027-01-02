import AppIntents
import Foundation
import SwiftData

enum WalletCaptureOutcome {
    case logged(merchant: String, amount: Decimal)
    case duplicate
    case invalid
    case failed

    var message: String {
        switch self {
        case .logged(let merchant, let amount):
            "Added \(merchant) · \(amount.money) to Unclassified in SpendWise."
        case .duplicate:
            "Already logged in SpendWise — not added again."
        case .invalid:
            "Couldn't log that payment in SpendWise."
        case .failed:
            "SpendWise couldn't save that payment. Open SpendWise to check your data."
        }
    }
}

/// Records an Apple Pay tap (via the Shortcuts Wallet/Transaction automation) as an uncategorized expense.
enum WalletCapture {
    /// How close in time an identical repeat may be before it counts as the automation firing twice for one tap.
    static let duplicateWindow: TimeInterval = 600

    @discardableResult
    static func record(amount: Double, merchant: String, card: String?, date: Date = .now, in context: ModelContext) -> WalletCaptureOutcome {
        guard amount.isFinite, amount > 0 else { return .invalid }
        let value = rounded(amount)
        guard value > 0 else { return .invalid }

        let name = clean(merchant).isEmpty ? "Apple Pay purchase" : clean(merchant)
        let normalized = normalize(name)
        let stamp = Int(date.timeIntervalSince1970)

        do {
            let existing = try context.fetch(FetchDescriptor<Txn>())
            if existing.contains(where: { isRecentDuplicate($0, amount: value, normalized: normalized, stamp: stamp) }) {
                return .duplicate
            }
        } catch {
            return .failed
        }

        let cardName = card.map(clean) ?? ""
        let note = cardName.isEmpty ? "Apple Pay tap" : "Apple Pay tap · \(cardName)"
        let txn = Txn(
            title: name,
            amount: value,
            date: date,
            isIncome: false,
            note: note,
            category: nil,
            importID: "wallet:\(stamp):\(normalized):\(value)"
        )
        context.insert(txn)
        do {
            try context.save()
            return .logged(merchant: name, amount: value)
        } catch {
            context.rollback()
            return .failed
        }
    }

    private static func isRecentDuplicate(_ txn: Txn, amount: Decimal, normalized: String, stamp: Int) -> Bool {
        guard let importID = txn.importID, importID.hasPrefix("wallet:") else { return false }
        let parts = importID.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count >= 3, let otherStamp = Int(parts[1]) else { return false }
        return txn.amount == amount
            && parts[2] == normalized
            && abs(stamp - otherStamp) <= Int(duplicateWindow)
    }

    private static func rounded(_ value: Double) -> Decimal {
        var decimal = NSDecimalNumber(value: value).decimalValue
        var result = Decimal()
        NSDecimalRound(&result, &decimal, 2, .plain)
        return result
    }

    private static func clean(_ text: String) -> String {
        text.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    private static func normalize(_ text: String) -> String {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }
}

/// Shortcuts action used by a Wallet "Transaction" automation: Amount, Merchant and Card come from the tap.
struct LogWalletPurchaseIntent: AppIntent {
    static var title: LocalizedStringResource = "Log Apple Pay Purchase"
    static var description = IntentDescription(
        "Adds an Apple Pay tap payment to SpendWise as Unclassified. Use it in a Shortcuts Wallet automation."
    )
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Amount") var amount: Double
    @Parameter(title: "Merchant") var merchant: String
    @Parameter(title: "Card") var card: String?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        switch SpendWiseStore.result {
        case .failure:
            return .result(dialog: IntentDialog(stringLiteral: "SpendWise can't open its data right now. Open SpendWise to check."))
        case .success(let container):
            let outcome = WalletCapture.record(amount: amount, merchant: merchant, card: card, in: container.mainContext)
            return .result(dialog: IntentDialog(stringLiteral: outcome.message))
        }
    }
}

struct SpendWiseShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogWalletPurchaseIntent(),
            phrases: ["Log Apple Pay purchase in \(.applicationName)"],
            shortTitle: "Log Apple Pay Purchase",
            systemImageName: "wallet.pass"
        )
    }
}
