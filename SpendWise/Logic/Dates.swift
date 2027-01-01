import Foundation

extension Date {
    /// Noon on this calendar day. Noon keeps a stored day from shifting to a neighbour when the phone changes time zone.
    var calendarDay: Date {
        let cal = Calendar.current
        return cal.date(bySettingHour: 12, minute: 0, second: 0, of: self) ?? self
    }

    var monthStart: Date {
        let cal = Calendar.current
        return (cal.dateInterval(of: .month, for: self)?.start ?? self).calendarDay
    }

    func adding(_ component: Calendar.Component, _ value: Int) -> Date {
        Calendar.current.date(byAdding: component, value: value, to: self) ?? self
    }

    func isSameDay(as other: Date) -> Bool {
        Calendar.current.isDate(self, inSameDayAs: other)
    }

    func isSameMonth(as other: Date) -> Bool {
        Calendar.current.isDate(self, equalTo: other, toGranularity: .month)
    }

    /// Whole calendar days from `other` to this date. Negative when this date is earlier.
    func days(since other: Date) -> Int {
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: other), to: cal.startOfDay(for: self)).day ?? 0
    }

    func relativeDue(to today: Date) -> String {
        switch days(since: today) {
        case 0: "Today"
        case 1: "Tomorrow"
        case -1: "1 day overdue"
        case let d where d < 0: "\(-d) days overdue"
        case let d: "in \(d) days"
        }
    }
}

enum PeriodKind: String, CaseIterable, Identifiable {
    case week = "Week", month = "Month", quarter = "Quarter", year = "Year"
    var id: Self { self }

    var historyCount: Int {
        switch self {
        case .week, .month: 12
        case .quarter: 8
        case .year: 5
        }
    }

    func start(containing date: Date) -> Date {
        let cal = Calendar.current
        switch self {
        case .week: return cal.dateInterval(of: .weekOfYear, for: date)?.start ?? date
        case .month: return cal.dateInterval(of: .month, for: date)?.start ?? date
        case .year: return cal.dateInterval(of: .year, for: date)?.start ?? date
        case .quarter:
            let parts = cal.dateComponents([.year, .month], from: date)
            let month = ((parts.month ?? 1) - 1) / 3 * 3 + 1
            return cal.date(from: DateComponents(year: parts.year, month: month)) ?? date
        }
    }

    func shift(_ start: Date, by count: Int) -> Date {
        switch self {
        case .week: start.adding(.day, 7 * count)
        case .month: start.adding(.month, count)
        case .quarter: start.adding(.month, 3 * count)
        case .year: start.adding(.year, count)
        }
    }

    /// Recent periods, oldest first, ending with the one that contains `today`.
    func history(endingAt today: Date) -> [Period] {
        let current = start(containing: today)
        return (0..<historyCount).reversed().map { Period(kind: self, start: shift(current, by: -$0)) }
    }
}

struct Period: Identifiable, Hashable {
    let kind: PeriodKind
    let start: Date
    var id: Date { start }
    var end: Date { kind.shift(start, by: 1) }

    func contains(_ date: Date) -> Bool { date >= start && date < end }

    var shortLabel: String {
        switch kind {
        case .week: return start.formatted(.dateTime.month(.defaultDigits).day())
        case .month: return start.formatted(.dateTime.month(.abbreviated))
        case .year: return start.formatted(.dateTime.year())
        case .quarter:
            let quarter = (Calendar.current.component(.month, from: start) - 1) / 3 + 1
            return "Q\(quarter) ’" + start.formatted(.dateTime.year(.twoDigits))
        }
    }

    var longLabel: String {
        switch kind {
        case .week: "Week of " + start.formatted(.dateTime.month(.abbreviated).day().year())
        case .month: start.formatted(.dateTime.month(.wide).year())
        case .quarter, .year: shortLabel
        }
    }
}
