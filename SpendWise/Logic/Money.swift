import Foundation

extension Decimal {
    private static var currencyCode: String { Locale.current.currency?.identifier ?? "USD" }

    /// Currency text, with cents only when there are any.
    var money: String {
        var value = self, whole = Decimal()
        NSDecimalRound(&whole, &value, 0, .plain)
        return whole == self ? wholeMoney : formatted(.currency(code: Self.currencyCode))
    }

    var wholeMoney: String {
        formatted(.currency(code: Self.currencyCode).precision(.fractionLength(0)))
    }

    /// Plain text for an amount field.
    var editable: String {
        self == 0 ? "" : formatted(.number.grouping(.never).precision(.fractionLength(0...2)))
    }

    /// Reads typed text in the user's locale. Returns nil unless the whole text is a number of zero or more.
    init?(typed text: String, locale: Locale = .current) {
        let separator = locale.decimalSeparator ?? "."
        var cleaned = text.trimmingCharacters(in: .whitespaces)
        if let grouping = locale.groupingSeparator { cleaned = cleaned.replacingOccurrences(of: grouping, with: "") }
        cleaned = cleaned.replacingOccurrences(of: separator, with: ".")
        guard cleaned.contains(where: { "0123456789".contains($0) }),
              cleaned.allSatisfy({ "0123456789.".contains($0) }),
              cleaned.filter({ $0 == "." }).count <= 1,
              let value = Decimal(string: cleaned, locale: Locale(identifier: "en_US_POSIX"))
        else { return nil }
        var input = value, rounded = Decimal()
        NSDecimalRound(&rounded, &input, 2, .plain)
        self = rounded
    }

    func fraction(of total: Decimal) -> Double {
        guard total > 0 else { return 0 }
        return min(max(NSDecimalNumber(decimal: self / total).doubleValue, 0), 1)
    }

    var double: Double { NSDecimalNumber(decimal: self).doubleValue }
}
