import Foundation

/// Reads the invoices out of an e-invoice file: XRechnung and Peppol files in either syntax, the XML a ZUGFeRD or
/// Factur-X PDF carries, and the formats of Italy, Poland and Mexico. PDFs and signatures are opened before; this takes
/// the XML alone and builds on Linux.
public enum EInvoiceReader {
    public enum Failure: Error, Sendable, Equatable {
        /// The file is not XML, or breaks off somewhere.
        case unreadable
        /// The file is XML, but no invoice.
        case notAnInvoice
        /// The file repeats or nests beyond what a phone should hold in memory.
        case tooLarge
    }

    /// The invoices in `xml`, of which there is always one. Only Italy's format sends several in one file.
    /// - Parameter isEmbedded: whether `xml` came out of a PDF, which names the ZUGFeRD profile where the file does not.
    public static func readAll(_ xml: Data, isEmbedded: Bool = false) throws(Failure) -> [ReceivedInvoice] {
        let root = try XMLTreeParser.parse(xml)
        let found: [ReceivedInvoice?]
        switch root.name {
        case "CrossIndustryInvoice", "CrossIndustryDocument":
            found = [CIIInvoiceReader(root: root, isEmbedded: isEmbedded).invoice()]
        case "Invoice", "CreditNote":
            found = [UBLInvoiceReader(root: root).invoice()]
        case "FatturaElettronica", "FatturaElettronicaSemplificata":
            found = FatturaPAReader(root: root).invoices()
        case "Faktura":
            found = [KSeFInvoiceReader(root: root).invoice()]
        case "Comprobante":
            found = [CFDIInvoiceReader(root: root).invoice()]
        default:
            found = []
        }
        let invoices = found.compactMap(\.self).filter { !$0.number.isEmpty || $0.totals.payable != nil }
        guard !invoices.isEmpty else { throw .notAnInvoice }
        return invoices
    }

    /// The first invoice in `xml`.
    public static func read(_ xml: Data, isEmbedded: Bool = false) throws(Failure) -> ReceivedInvoice {
        try readAll(xml, isEmbedded: isEmbedded)[0]
    }
}

/// The value formats both syntaxes share.
enum EInvoiceValue {
    /// The largest amount an invoice may state. Anything above it is a broken or hostile file, and would overflow the
    /// whole-cent arithmetic of ``Money``.
    static let largestAmount: Decimal = 1_000_000_000_000

    static func decimal(_ text: String?) -> Decimal? {
        guard let text, !text.isEmpty, text.count <= 40,
              text.allSatisfy({ $0.isASCII && ($0.isNumber || "+-.eE".contains($0)) }),
              let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")),
              value.isFinite, value.magnitude <= largestAmount
        else { return nil }
        return value
    }

    static func money(_ text: String?, in currency: Currency) -> Money? {
        decimal(text).map { Money(rounding: $0, in: currency) }
    }

    /// `20270115`, `2027-01-15` and the same with a time or a zone behind it.
    static func date(_ text: String?) -> CalendarDate? {
        guard let text else { return nil }
        let digits = text.prefix(10).filter { $0.isASCII && $0.isNumber }.prefix(8)
        guard digits.count == 8, let value = Int(digits) else { return nil }
        let date = CalendarDate(year: value / 10_000, month: value / 100 % 100, day: value % 100)
        return (1...12).contains(date.month) && (1...31).contains(date.day) && date.year >= 1900 ? date : nil
    }

    static func boolean(_ text: String?) -> Bool {
        text == "true" || text == "1"
    }

    static func currency(_ text: String?) -> Currency {
        guard let text, text.count == 3, text.allSatisfy({ $0.isASCII && $0.isLetter }) else { return .eur }
        return Currency(text)
    }

    /// The sum of `amounts`, or nil when there are none.
    static func sum(_ amounts: [Decimal], in currency: Currency) -> Money? {
        amounts.isEmpty ? nil : Money(rounding: amounts.reduce(0, +), in: currency)
    }

    static func attachment(_ text: String?) -> Data? {
        text.flatMap { Data(base64Encoded: $0, options: .ignoreUnknownCharacters) }
    }
}

/// The payment terms as XRechnung writes them: plain words, with one coded line per discount
/// (`#SKONTO#TAGE=14#PROZENT=2.00#BASISBETRAG=250.00#`) that a person should read as a sentence, not as a code.
struct PaymentTermsText {
    private(set) var words = ""
    private(set) var earlyPayments: [ReceivedInvoice.EarlyPayment] = []

    init(_ text: String?) {
        guard let text else { return }
        var plain: [String] = []
        for line in text.split(whereSeparator: \.isNewline).map({ String($0).trimmed }) {
            guard line.hasPrefix("#SKONTO#") || line.hasPrefix("#VERZUG#") else {
                plain.append(line)
                continue
            }
            if line.hasPrefix("#SKONTO#"), let early = Self.earlyPayment(line) { earlyPayments.append(early) }
        }
        words = plain.filter { !$0.isEmpty }.joined(separator: "\n")
    }

    private static func earlyPayment(_ line: String) -> ReceivedInvoice.EarlyPayment? {
        var values: [String: String] = [:]
        for field in line.split(separator: "#").dropFirst() {
            let pair = field.split(separator: "=", maxSplits: 1).map(String.init)
            if pair.count == 2 { values[pair[0]] = pair[1] }
        }
        guard let days = values["TAGE"].flatMap(Int.init), (0...3650).contains(days),
              let percent = EInvoiceValue.decimal(values["PROZENT"]), percent > 0
        else { return nil }
        return .init(days: days, percent: percent, base: EInvoiceValue.decimal(values["BASISBETRAG"]))
    }
}
