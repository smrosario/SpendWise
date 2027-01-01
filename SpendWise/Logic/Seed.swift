import Foundation
import SwiftData

enum Seed {
    static let categories: [(name: String, symbol: String, color: String)] = [
        ("Groceries", "cart.fill", "5B9A6F"),
        ("Dining", "fork.knife", "E39A5B"),
        ("Transport", "car.fill", "5F8FD9"),
        ("Shopping", "bag.fill", "D977A8"),
        ("Entertainment", "popcorn.fill", "8E7AD6"),
        ("Health", "heart.fill", "D95F6A"),
        ("Home", "house.fill", "4FA3A5"),
        ("Utilities", "bolt.fill", "D4B03F"),
        ("Subscriptions", "play.rectangle.fill", "6C6FD1"),
        ("Other", "ellipsis.circle.fill", "8A8F98"),
    ]

    static func defaultsIfEmpty(_ context: ModelContext) throws {
        guard try context.fetchCount(FetchDescriptor<SpendCategory>()) == 0 else { return }
        for (index, item) in categories.enumerated() {
            context.insert(SpendCategory(name: item.name, symbol: item.symbol, colorHex: item.color, sortOrder: index))
        }
        try context.save()
    }

    #if DEBUG
    /// Invented data for previews and UI checks. Loaded only with the `-demoData` launch argument, into an in-memory store.
    static func demo(_ context: ModelContext) throws {
        try defaultsIfEmpty(context)
        let all = try context.fetch(FetchDescriptor<SpendCategory>())
        func category(_ name: String) -> SpendCategory? { all.first { $0.name == name } }
        let today = Date.now.calendarDay
        let firstMonth = today.monthStart.adding(.month, -5)

        for (name, amount) in [("Groceries", 520), ("Dining", 260), ("Transport", 180), ("Shopping", 200), ("Entertainment", 120)] {
            try context.setBudget(Decimal(amount), for: category(name), from: firstMonth)
        }
        try context.setBudget(4800, for: nil, from: firstMonth)

        let purchases: [(String, String, Decimal, Int)] = [
            ("Trader Joe's", "Groceries", 84.12, 0), ("Blue Bottle", "Dining", 7.5, 0), ("Shell", "Transport", 46.3, 3),
            ("Costco", "Groceries", 162.48, 6), ("Thai Basil", "Dining", 38.9, 8), ("Target", "Shopping", 71.25, 11),
            ("AMC", "Entertainment", 32, 14), ("Safeway", "Groceries", 93.07, 17), ("Pharmacy", "Health", 24.6, 19),
            ("Ramen House", "Dining", 41.2, 22),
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

        let bills: [(String, String?, String, Decimal, Bool, Int)] = [
            ("DTE", "dte", "Utilities", 59.03, true, 0),
            ("Tesla", "tesla", "Transport", 499, false, 3),
            ("AT&T", "att", "Utilities", 85, false, 6),
            ("Spotify", "spotify", "Subscriptions", 11.99, false, 8),
            ("Dropbox", "dropbox", "Subscriptions", 12.98, false, 12),
        ]
        for (name, companyID, group, amount, estimate, offset) in bills {
            let next = today.adding(.day, offset)
            let bill = Bill(name: name, amount: amount, isEstimate: estimate, frequency: .monthly,
                            anchorDate: next.adding(.month, -5), companyID: companyID)
            context.insert(bill)
            bill.category = category(group)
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
