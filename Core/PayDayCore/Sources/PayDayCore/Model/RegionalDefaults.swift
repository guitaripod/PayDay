import Foundation

/// The invoicing defaults a new seller in a country starts from: the currency they bill in, the standard tax their
/// lines carry, what the number of a business is called there and how money is sent. A starting point only: the
/// seller can change every one of them in their business settings.
public struct RegionalDefaults: Sendable, Equatable {
    /// What the tax on a sale is called.
    public enum SalesTax: Sendable, Equatable {
        /// Value added tax, in the interface language's own word.
        case vat
        /// A tax its country knows by these letters in every language, e.g. "GST".
        case acronym(String)
        /// Japan's 消費税.
        case consumptionTax
        /// Taiwan's 營業稅.
        case businessTax
        /// No single tax on every sale, as in the United States and Brazil.
        case other
    }

    /// How a seller asks for a transfer.
    public enum PaymentStyle: Sendable, Equatable {
        /// By an international account number.
        case iban
        /// By the seller's Pix key.
        case pix
        /// By the country's own account details, written out.
        case details
    }

    public let countryCode: String
    public let currencyCode: String
    public let standardVATRatePercent: Decimal
    public let eInvoiceProfile: EInvoiceProfile
    public let salesTax: SalesTax
    /// What the number a business prints is called there, e.g. "CNPJ / CPF"; nil where a VAT ID does that job or the
    /// number has no name of its own.
    public let businessNumberName: String?
    public let paymentStyle: PaymentStyle

    /// The defaults for `countryCode`, or nil when it names no country a business can be in.
    public static func forCountry(_ countryCode: String) -> RegionalDefaults? {
        let code = countryCode.trimmed.uppercased()
        if let (currency, rate) = european[code] {
            return RegionalDefaults(countryCode: code, currency: currency, row: Row(rate))
        }
        guard supported.contains(code), let currency = currency(of: code) else { return nil }
        return RegionalDefaults(countryCode: code, currency: currency, row: elsewhere[code] ?? Row("0"))
    }

    /// Every country a seller can pick when setting up.
    public static var supportedCountryCodes: [String] { supported.sorted() }

    /// Whether a seller in `countryCode` writes invoices by the European e-invoice rules. A seller that names no
    /// country counts as one, so nothing the rules ask for goes unsaid.
    public static func isEuropean(_ countryCode: String) -> Bool {
        let code = countryCode.trimmed.uppercased()
        return code.isEmpty || european[code] != nil
    }

    /// What `number` is called in its country: the name of the country's business number, and for Brazil the one of the
    /// two whose length it has.
    public func businessNumberName(for number: String) -> String? {
        guard countryCode == "BR" else { return businessNumberName }
        return number.filter { $0.isLetter || $0.isNumber }.count == 11 ? "CPF" : "CNPJ"
    }

    private init(countryCode: String, currency: String, row: Row) {
        self.countryCode = countryCode
        currencyCode = currency
        standardVATRatePercent = Decimal(string: row.rate) ?? 0
        eInvoiceProfile = .en16931
        salesTax = row.tax
        businessNumberName = row.number
        paymentStyle = countryCode == "BR" ? .pix : IBAN.isUsed(in: countryCode) ? .iban : .details
    }

    /// What a country outside the European table needs beyond its currency.
    private struct Row {
        let rate: String
        let tax: SalesTax
        let number: String?

        init(_ rate: String, _ tax: SalesTax = .vat, number: String? = nil) {
            self.rate = rate
            self.tax = tax
            self.number = number
        }
    }

    /// The EU member states plus the European neighbours that invoice into it.
    private static let european: [String: (currency: String, rate: String)] = [
        "AT": ("EUR", "20"), "BE": ("EUR", "21"), "BG": ("EUR", "20"), "HR": ("EUR", "25"),
        "CY": ("EUR", "19"), "CZ": ("CZK", "21"), "DK": ("DKK", "25"), "EE": ("EUR", "24"),
        "FI": ("EUR", "25.5"), "FR": ("EUR", "20"), "DE": ("EUR", "19"), "GR": ("EUR", "24"),
        "HU": ("HUF", "27"), "IE": ("EUR", "23"), "IT": ("EUR", "22"), "LV": ("EUR", "21"),
        "LT": ("EUR", "21"), "LU": ("EUR", "17"), "MT": ("EUR", "18"), "NL": ("EUR", "21"),
        "PL": ("PLN", "23"), "PT": ("EUR", "23"), "RO": ("RON", "21"), "SK": ("EUR", "23"),
        "SI": ("EUR", "22"), "ES": ("EUR", "21"), "SE": ("SEK", "25"),
        "NO": ("NOK", "25"), "CH": ("CHF", "8.1"), "GB": ("GBP", "20"),
    ]

    /// The countries whose standard rate, tax name or business number is known. Where sales are taxed by state, by city
    /// or only for larger sellers the rate starts at 0, so no quote charges a tax its seller does not owe.
    private static let elsewhere: [String: Row] = [
        "AE": Row("5", number: "TRN"), "AL": Row("20", number: "NIPT"), "AM": Row("20"), "AR": Row("21", number: "CUIT"),
        "AU": Row("10", .acronym("GST"), number: "ABN"), "AZ": Row("18", number: "VÖEN"), "BA": Row("17"),
        "BD": Row("15", number: "BIN"), "BH": Row("10"), "BO": Row("13", number: "NIT"),
        "BR": Row("0", .other, number: "CNPJ / CPF"), "CA": Row("5", .acronym("GST/HST"), number: "GST/HST No."),
        "CL": Row("19", number: "RUT"), "CN": Row("0"), "CO": Row("19", number: "NIT"),
        "CR": Row("13", number: "Cédula"), "DO": Row("18", .acronym("ITBIS"), number: "RNC"),
        "EC": Row("15", number: "RUC"), "EG": Row("14"), "GE": Row("18"), "GH": Row("15", number: "TIN"),
        "GT": Row("12", number: "NIT"), "HK": Row("0", .other), "HN": Row("15", .acronym("ISV"), number: "RTN"),
        "ID": Row("11", .acronym("PPN"), number: "NPWP"), "IL": Row("18"), "IN": Row("18", .acronym("GST"), number: "GSTIN"),
        "IS": Row("24"), "JP": Row("10", .consumptionTax, number: "登録番号"), "KE": Row("16", number: "PIN"),
        "KR": Row("10", number: "사업자등록번호"), "KW": Row("0", .other), "KZ": Row("16", number: "БИН"), "LI": Row("8.1"),
        "MA": Row("20", number: "ICE"), "MC": Row("20"), "MD": Row("20"), "ME": Row("21", .acronym("PDV"), number: "PIB"),
        "MK": Row("18"), "MX": Row("16", number: "RFC"), "MY": Row("0", .acronym("SST"), number: "TIN"),
        "NG": Row("7.5", number: "TIN"), "NI": Row("15", number: "RUC"), "NZ": Row("15", .acronym("GST"), number: "GST No."),
        "OM": Row("5"), "PA": Row("7", .acronym("ITBMS"), number: "RUC"), "PE": Row("18", .acronym("IGV"), number: "RUC"),
        "PH": Row("12", number: "TIN"), "PY": Row("10", number: "RUC"), "QA": Row("0", .other),
        "RS": Row("20", .acronym("PDV"), number: "PIB"), "SA": Row("15", number: "VAT No."),
        "SG": Row("9", .acronym("GST"), number: "UEN"), "SV": Row("13", number: "NIT"), "TH": Row("7"),
        "TR": Row("20", .acronym("KDV"), number: "VKN"), "TW": Row("5", .businessTax, number: "統一編號"),
        "UA": Row("20"), "US": Row("0", .other, number: "EIN"), "UY": Row("22", number: "RUT"),
        "VE": Row("16", number: "RIF"), "VN": Row("10", number: "MST"), "ZA": Row("15", number: "VAT No."),
    ]

    /// Regions with a code but no business of their own: unions, uninhabited islands and parts of another country.
    private static let withoutBusinesses: Set<String> = [
        "AC", "AQ", "BV", "CP", "CQ", "DG", "EA", "EU", "EZ", "HM", "IC", "QO", "TA", "TF", "UM", "UN", "XA", "XB",
    ]

    private static let supported: Set<String> = {
        let regions = Locale.Region.isoRegions.map(\.identifier)
            .filter { $0.count == 2 && $0.allSatisfy(\.isLetter) && !withoutBusinesses.contains($0) && currency(of: $0) != nil }
        return Set(regions).union(european.keys)
    }()

    private static func currency(of countryCode: String) -> String? {
        Locale(identifier: "und_\(countryCode)").currency?.identifier
    }
}
