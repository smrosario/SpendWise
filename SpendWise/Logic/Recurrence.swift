import Foundation

enum Frequency: String, CaseIterable, Identifiable {
    case weekly, biweekly, monthly, quarterly, semiannual, yearly
    var id: Self { self }

    var label: String {
        switch self {
        case .weekly: "Weekly"
        case .biweekly: "Every 2 weeks"
        case .monthly: "Monthly"
        case .quarterly: "Every 3 months"
        case .semiannual: "Every 6 months"
        case .yearly: "Yearly"
        }
    }

    /// Always offset from the anchor, never from the previous occurrence. Otherwise a bill due
    /// on the 31st would stay on the 28th after February.
    func occurrence(_ index: Int, from anchor: Date) -> Date {
        switch self {
        case .weekly: anchor.adding(.day, 7 * index)
        case .biweekly: anchor.adding(.day, 14 * index)
        case .monthly: anchor.adding(.month, index)
        case .quarterly: anchor.adding(.month, 3 * index)
        case .semiannual: anchor.adding(.month, 6 * index)
        case .yearly: anchor.adding(.year, index)
        }
    }
}

struct BillOccurrence: Identifiable {
    let bill: Bill
    let dueDate: Date
    var id: String { "\(bill.id.uuidString)-\(Int(dueDate.timeIntervalSince1970))" }
}

extension Bill {
    func isSettled(on dueDate: Date) -> Bool {
        skippedDates.contains { $0.isSameDay(as: dueDate) }
            || payments.contains { $0.billDueDate?.isSameDay(as: dueDate) == true }
    }

    /// Occurrences from the anchor through `end` that are neither paid nor skipped, oldest first.
    func unpaidOccurrences(through end: Date) -> [BillOccurrence] {
        var result: [BillOccurrence] = []
        var index = 0
        while true {
            let due = frequency.occurrence(index, from: anchorDate)
            guard due <= end else { return result }
            if !isSettled(on: due) { result.append(BillOccurrence(bill: self, dueDate: due)) }
            index += 1
        }
    }

    var nextUnpaid: Date {
        var index = 0
        while true {
            let due = frequency.occurrence(index, from: anchorDate)
            if !isSettled(on: due) { return due }
            index += 1
        }
    }
}

extension Array where Element == Bill {
    func unpaidOccurrences(through end: Date) -> [BillOccurrence] {
        flatMap { $0.unpaidOccurrences(through: end) }
            .sorted { ($0.dueDate, $0.bill.name) < ($1.dueDate, $1.bill.name) }
    }
}
