import Contacts
import UIKit
import PayDayCore

extension UIView {
    func pinEdges(to other: UIView, insets: UIEdgeInsets = .zero) {
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            topAnchor.constraint(equalTo: other.topAnchor, constant: insets.top),
            leadingAnchor.constraint(equalTo: other.leadingAnchor, constant: insets.left),
            trailingAnchor.constraint(equalTo: other.trailingAnchor, constant: -insets.right),
            bottomAnchor.constraint(equalTo: other.bottomAnchor, constant: -insets.bottom),
        ])
    }

    func pinEdges(toSafeAreaOf other: UIView, insets: UIEdgeInsets = .zero) {
        translatesAutoresizingMaskIntoConstraints = false
        let guide = other.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            topAnchor.constraint(equalTo: guide.topAnchor, constant: insets.top),
            leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: insets.left),
            trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -insets.right),
            bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -insets.bottom),
        ])
    }
}

enum ColumnWidth {
    static let form: CGFloat = 560
    static let document: CGFloat = 720
    static let dashboard: CGFloat = 1100
}

extension UIScrollView {
    /// Hosts `column` as a vertically scrolling, horizontally centred column no
    /// wider than `maxWidth`, so a form or stack reads as a column on the inner
    /// display instead of stretching across it. Narrow windows keep `insets`.
    func embedColumn(_ column: UIView, maxWidth: CGFloat, insets: UIEdgeInsets) {
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        let fill = column.widthAnchor.constraint(
            equalTo: frameLayoutGuide.widthAnchor, constant: -(insets.left + insets.right))
        fill.priority = UILayoutPriority(850)
        NSLayoutConstraint.activate([
            contentLayoutGuide.widthAnchor.constraint(equalTo: frameLayoutGuide.widthAnchor),
            column.topAnchor.constraint(equalTo: contentLayoutGuide.topAnchor, constant: insets.top),
            column.bottomAnchor.constraint(equalTo: contentLayoutGuide.bottomAnchor, constant: -insets.bottom),
            column.centerXAnchor.constraint(equalTo: contentLayoutGuide.centerXAnchor),
            column.widthAnchor.constraint(lessThanOrEqualToConstant: maxWidth),
            fill,
        ])
    }
}

/// Locale-aware money + date formatting for the UI. Machine-facing strings come
/// from `Money.canonicalString` / `CalendarDate`; these are for humans only.
enum Format {
    static func money(_ money: Money, locale: Locale = .current) -> String {
        let formatter = moneyFormatter(
            currencyCode: money.currency.code, minorUnitDigits: money.currency.minorUnitDigits, locale: locale)
        return formatter.string(from: money.amount as NSDecimalNumber)
            ?? "\(money.currency.code) \(money.canonicalString)"
    }

    /// A sentence whose last word is an amount. Danish and Icelandic write the crown as "kr.", and that stop ends the
    /// sentence too, also when the amount is wrapped in the marks that isolate its reading direction.
    static func sentence(_ text: String) -> String {
        text.hasSuffix("..") || text.hasSuffix(".\u{2069}.") ? String(text.dropLast()) : text
    }

    /// The price of one unit, with up to four decimals where it has them.
    static func unitPrice(_ price: Decimal, currency: Currency, locale: Locale = .current) -> String {
        let digits = currency.minorUnitDigits
        let fraction = -min(0, price.exponent)
        return moneyFormatter(currencyCode: currency.code, minorUnitDigits: min(max(digits, fraction), max(digits, 4)), locale: locale)
            .string(from: price as NSDecimalNumber) ?? "\(currency.code) \(price)"
    }

    /// An address over the lines and in the order its own country writes it, with the country named only when `naming`.
    static func address(_ address: PostalAddress, naming namesCountry: Bool) -> String {
        let postal = CNMutablePostalAddress()
        postal.street = [address.line1, address.line2].map(\.trimmed).filter { !$0.isEmpty }.joined(separator: "\n")
        postal.city = address.city.trimmed
        postal.state = address.region.trimmed
        postal.postalCode = address.postalCode.trimmed
        postal.isoCountryCode = address.countryCode.trimmed.lowercased()
        postal.country = namesCountry ? MandateCopy.countryName(address.countryCode, locale: .current) : ""
        return CNPostalAddressFormatter.string(from: postal, style: .mailingAddress).trimmed
    }

    /// An address in one line, or nil while there is none. Where addresses run from the city down to the house number, no
    /// commas part them.
    static func addressLine(_ address: PostalAddress) -> String? {
        let runsOn = ["CN", "JP", "KR", "TW"].contains(address.countryCode.trimmed.uppercased())
        let line = self.address(address, naming: false).split(separator: "\n").joined(separator: runsOn ? " " : ", ")
        return line.isEmpty ? nil : line
    }

    static func date(_ date: CalendarDate, style: DateFormatter.Style = .medium, locale: Locale = .current) -> String {
        var comps = DateComponents()
        comps.year = date.year
        comps.month = date.month
        comps.day = date.day
        let calendar = Calendar(identifier: .gregorian)
        guard let resolved = calendar.date(from: comps) else { return date.iso8601 }
        return dateFormatter(style: style, locale: locale).string(from: resolved)
    }

    /// A date of this year without the year, which everyone knows, and any other date in full.
    static func shortDate(_ date: CalendarDate, today: CalendarDate = today(), locale: Locale = .current) -> String {
        guard date.year == today.year else { return Self.date(date, locale: locale) }
        let calendar = Calendar(identifier: .gregorian)
        guard let day = calendar.date(from: DateComponents(year: date.year, month: date.month, day: date.day)) else { return date.iso8601 }
        return day.formatted(.dateTime.month(.abbreviated).day().locale(locale))
    }

    static func today(calendar: Calendar = Calendar(identifier: .gregorian)) -> CalendarDate {
        CalendarDate(Date(), calendar: calendar)
    }

    /// One money formatter per thread, currency and locale. Building a
    /// `NumberFormatter` costs hundreds of microseconds, and every list row, line
    /// row and totals bar asks for one.
    private static func moneyFormatter(currencyCode: String, minorUnitDigits: Int, locale: Locale) -> NumberFormatter {
        let key = "money.\(currencyCode).\(minorUnitDigits).\(locale.identifier)"
        if let cached = formatterCache()[key] as? NumberFormatter { return cached }
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currencyCode
        formatter.locale = locale
        formatter.maximumFractionDigits = minorUnitDigits
        formatter.minimumFractionDigits = minorUnitDigits
        formatterCache()[key] = formatter
        return formatter
    }

    /// One date formatter per thread, style and locale, for the same reason.
    private static func dateFormatter(style: DateFormatter.Style, locale: Locale) -> DateFormatter {
        let key = "date.\(style.rawValue).\(locale.identifier)"
        if let cached = formatterCache()[key] as? DateFormatter { return cached }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateStyle = style
        formatter.timeStyle = .none
        formatterCache()[key] = formatter
        return formatter
    }

    /// The per-thread cache itself. A `NumberFormatter` belongs to one thread, so
    /// the main thread and the PDF render threads each keep their own rather than
    /// sharing one behind a lock.
    private static func formatterCache() -> NSMutableDictionary {
        let cacheKey = "payday.format.formatters"
        if let cache = Thread.current.threadDictionary[cacheKey] as? NSMutableDictionary { return cache }
        let cache = NSMutableDictionary()
        Thread.current.threadDictionary[cacheKey] = cache
        return cache
    }
}
