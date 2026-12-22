import Foundation
import PayDayCore

extension Localized {
    /// How much of something, as a person writes it: "16 hours", "1 lump sum", "38 m²". The unit follows the number's
    /// plural in every language; ``name(_:)-UnitCode`` is the unit on its own.
    static func quantity(_ quantity: Decimal, _ unit: UnitCode) -> String {
        let number = DecimalInput.text(quantity), count = pluralCount(quantity)
        switch unit {
        case .piece: return String(localized: "quantity.piece", defaultValue: "\(number) \(count) pieces", comment: "How many pieces, on a quote or an invoice")
        case .set: return String(localized: "quantity.set", defaultValue: "\(number) \(count) sets", comment: "How many sets, on a quote or an invoice")
        case .box: return String(localized: "quantity.box", defaultValue: "\(number) \(count) boxes", comment: "How many boxes, on a quote or an invoice")
        case .hour: return String(localized: "quantity.hour", defaultValue: "\(number) \(count) hours", comment: "How many hours of work, on a quote or an invoice")
        case .day: return String(localized: "quantity.day", defaultValue: "\(number) \(count) days", comment: "How many days of work, on a quote or an invoice")
        case .week: return String(localized: "quantity.week", defaultValue: "\(number) \(count) weeks", comment: "How many weeks, on a quote or an invoice")
        case .month: return String(localized: "quantity.month", defaultValue: "\(number) \(count) months", comment: "How many months, on a quote or an invoice")
        case .lumpSum: return String(localized: "quantity.lumpSum", defaultValue: "\(number) \(count) lump sums", comment: "One piece of work for one price, on a quote or an invoice")
        case .word: return String(localized: "quantity.word", defaultValue: "\(number) \(count) words", comment: "How many words of a text, on a quote or an invoice")
        case .litre: return "\(number) L"
        case .metre: return "\(number) m"
        case .kilogram, .squareMetre, .cubicMetre, .foot, .squareFoot, .kilometre: return "\(number) \(name(unit))"
        }
    }

    /// The whole number whose plural suits `quantity`. A fraction below two takes the form of none and a larger one that
    /// of two, so that "1.5 hours" and the French "1,5 heure" both come out right.
    static func pluralCount(_ quantity: Decimal) -> Int {
        let number = NSDecimalNumber(decimal: quantity)
        let whole = number.intValue
        return Decimal(whole) == quantity ? whole : (quantity < 2 ? 0 : 2)
    }
}
