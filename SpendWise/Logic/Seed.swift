import Foundation
import SwiftData

enum Seed {
    /// None of these are green, because green means unspent income on the Budget tab.
    static let categories: [(name: String, symbol: String, color: String)] = [
        ("Bills", "doc.text.fill", "3F7FE0"),
        ("Groceries", "cart.fill", "F2A93B"),
        ("Home", "house.fill", "8E5FD6"),
        ("Entertainment", "popcorn.fill", "E65FA8"),
        ("Restaurants", "fork.knife", "E5533D"),
        ("Misc.", "ellipsis.circle.fill", "2CA6B8"),
    ]

    /// Defaults from before the Bills category existed.
    private static let oldDefaults = [
        "Groceries": "5B9A6F", "Dining": "E39A5B", "Transport": "5F8FD9", "Shopping": "D977A8", "Entertainment": "8E7AD6",
        "Health": "D95F6A", "Home": "4FA3A5", "Utilities": "D4B03F", "Subscriptions": "6C6FD1", "Other": "8A8F98",
    ]

    /// Older categories that are kept get a color unlike the five defaults, so their bar segments stand apart.
    private static let keptColors = [
        "Transport": "2AA7B8", "Shopping": "9A6A45", "Health": "8C2F45", "Utilities": "C7BE2E", "Subscriptions": "2F3E75",
    ]

    /// Creates the default categories, or upgrades older data to them.
    /// Older categories that are still in use are kept. The caller saves.
    static func prepareCategories(_ context: ModelContext, defaults: UserDefaults = .standard) throws {
        // Misc. is added to older data only once, so deleting it is permanent.
        let addedMisc = defaults.bool(forKey: "seededMiscCategory")
        defer { defaults.set(true, forKey: "seededMiscCategory") }
        let existing = try context.fetch(FetchDescriptor<SpendCategory>(sortBy: [SortDescriptor(\.sortOrder)]))
        if existing.contains(where: \.isBills) {
            if !addedMisc,
               !existing.contains(where: { $0.name == "Misc." || $0.name == "Misc" }),
               let misc = categories.last {
                let nextOrder = (existing.map(\.sortOrder).max() ?? -1) + 1
                context.insert(SpendCategory(name: misc.name, symbol: misc.symbol, colorHex: misc.color, sortOrder: nextOrder))
            }
            return
        }

        if let dining = existing.first(where: { $0.name == "Dining" }), !existing.contains(where: { $0.name == "Restaurants" }) {
            dining.name = "Restaurants"
            if dining.colorHex == oldDefaults["Dining"] { dining.colorHex = categories[4].color }
        }
        var ordered: [SpendCategory] = []
        for item in categories {
            if let match = existing.first(where: { $0.name == item.name }) {
                if match.colorHex == oldDefaults[item.name] { match.colorHex = item.color }
                ordered.append(match)
            } else {
                let category = SpendCategory(name: item.name, symbol: item.symbol, colorHex: item.color, sortOrder: 0)
                context.insert(category)
                ordered.append(category)
            }
        }
        let bills = ordered[0]
        bills.id = SpendCategory.billsID

        let retired = existing.filter { old in oldDefaults[old.name] != nil && !ordered.contains { $0 === old } }
        for bill in try context.fetch(FetchDescriptor<Bill>()) where bill.category == nil || retired.contains(where: { $0 === bill.category }) {
            bill.category = bills
        }
        let txns = try context.fetch(FetchDescriptor<Txn>())
        for txn in txns where txn.isBillPayment && (txn.category == nil || retired.contains { $0 === txn.category }) {
            txn.category = bills
        }
        for category in existing where !ordered.contains(where: { $0 === category }) {
            let inUse = !category.budgetLines.isEmpty || txns.contains { $0.category === category }
            if inUse || !retired.contains(where: { $0 === category }) {
                if let color = keptColors[category.name], category.colorHex == oldDefaults[category.name] { category.colorHex = color }
                ordered.append(category)
            } else {
                context.delete(category)
            }
        }
        for (index, category) in ordered.enumerated() { category.sortOrder = index }
    }

    #if DEBUG
    /// Invented data for previews and UI checks. Loaded only with the `-demoData` launch argument, into an in-memory store.
    static func demo(_ context: ModelContext) throws {
        try prepareCategories(context)
        let all = try context.fetch(FetchDescriptor<SpendCategory>())
        func category(_ name: String) -> SpendCategory? { all.first { $0.name == name } }
        let today = Date.now.calendarDay

        let purchases: [(String, String, Decimal, Int)] = [
            ("Trader Joe's", "Groceries", 84.12, 0), ("Blue Bottle", "Restaurants", 7.5, 0), ("IKEA", "Home", 246.3, 3),
            ("Costco", "Groceries", 262.48, 6), ("Thai Basil", "Restaurants", 68.9, 8), ("Home Depot", "Home", 171.25, 11),
            ("AMC", "Entertainment", 132, 14), ("Safeway", "Groceries", 93.07, 17), ("Concert", "Entertainment", 124.6, 19),
            ("Ramen House", "Restaurants", 141.2, 22),
        ]
        for back in 0...5 {
            let month = today.monthStart.adding(.month, -back)
            for (title, name, amount, day) in purchases {
                let date = month.adding(.day, day)
                guard date <= today else { continue }
                context.insert(Txn(title: title, amount: amount + Decimal(back * 3), date: date, category: category(name)))
            }
            for day in [0, 14] where month.adding(.day, day) <= today {
                context.insert(Txn(title: "Paycheck", amount: 2400, date: month.adding(.day, day), isIncome: true))
            }
        }

        let bills: [(String, String?, Decimal, Bool, Int)] = [
            ("DTE", "dte", 59.03, true, 0),
            ("Tesla", "tesla", 499, false, 3),
            ("AT&T", "att", 85, false, 6),
            ("Spotify", "spotify", 11.99, false, 8),
            ("Dropbox", "dropbox", 12.98, false, 12),
        ]
        for (name, companyID, amount, estimate, offset) in bills {
            let next = today.adding(.day, offset)
            let bill = Bill(name: name, amount: amount, isEstimate: estimate, frequency: .monthly,
                            anchorDate: next.adding(.month, -5), companyID: companyID)
            context.insert(bill)
            bill.category = category("Bills")
            for occurrence in bill.unpaidOccurrences(through: today.adding(.day, -1)) {
                let payment = Txn(title: name, amount: amount, date: occurrence.dueDate, billDueDate: occurrence.dueDate)
                context.insert(payment)
                payment.category = bill.category
                payment.bill = bill
            }
        }
        try context.save()
    }
    #endif
}
