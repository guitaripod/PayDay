import Foundation

/// An ISO 4217 currency with its minor-unit precision. Monetary amounts are
/// stored as integer minor units (cents), so the digit count is the contract
/// between a `Money` value and the decimal string emitted into invoices.
public struct Currency: Sendable, Equatable, Hashable, Codable {
    public let code: String
    public let minorUnitDigits: Int

    public init(code: String, minorUnitDigits: Int) {
        self.code = code.uppercased()
        self.minorUnitDigits = minorUnitDigits
    }

    /// The currency with an ISO 4217 code, with the two decimals nearly every one has unless the table says otherwise.
    public init(_ code: String) {
        let upper = code.uppercased()
        self.init(code: upper, minorUnitDigits: Currency.digitsByCode[upper] ?? 2)
    }

    public static let eur = Currency(code: "EUR", minorUnitDigits: 2)
    public static let usd = Currency(code: "USD", minorUnitDigits: 2)
    public static let gbp = Currency(code: "GBP", minorUnitDigits: 2)

    /// The currencies whose amounts are not written with two decimals. TWD and IDR have a minor unit on paper only:
    /// everyone who bills in them writes whole amounts.
    private static let digitsByCode: [String: Int] = [
        "BIF": 0, "CLP": 0, "DJF": 0, "GNF": 0, "IDR": 0, "ISK": 0, "JPY": 0, "KMF": 0, "KRW": 0, "PYG": 0, "RWF": 0,
        "TWD": 0, "UGX": 0, "VND": 0, "VUV": 0, "XAF": 0, "XOF": 0, "XPF": 0,
        "BHD": 3, "IQD": 3, "JOD": 3, "KWD": 3, "LYD": 3, "OMR": 3, "TND": 3,
    ]

    /// 10^digits, the scale used to convert between minor units and a decimal.
    var scale: Decimal {
        var result: Decimal = 1
        for _ in 0..<minorUnitDigits { result *= 10 }
        return result
    }
}
