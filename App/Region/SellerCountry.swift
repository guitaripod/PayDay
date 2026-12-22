import Foundation
import PayDayCore

/// What a country calls the things a document names, and how its pages look: the words of a form and of a PDF follow the
/// seller's country, whatever language the app speaks.
struct SellerCountry: Equatable {
    /// The ISO 3166 code, or empty while no country is chosen.
    let code: String
    let defaults: RegionalDefaults?

    init(_ code: String) {
        self.code = code.trimmed.uppercased()
        defaults = RegionalDefaults.forCountry(self.code)
    }

    /// Where the person is, or the region a capture asks for.
    @MainActor static var ofDevice: SellerCountry { SellerCountry(DashboardViewModel.countryCode(for: nil)) }

    var isEuropean: Bool { RegionalDefaults.isEuropean(code) }

    /// Where the European e-invoice rules do not reach, people come to write a document of their own, not to read one.
    var leadsWithWriting: Bool { !isEuropean }

    /// The kinds of document a person writes here, the one they come for first.
    var kinds: [DocumentType] {
        guard leadsWithWriting else { return [.invoice, .estimate, .receipt] }
        return Self.receiptsFirst.contains(code) ? [.receipt, .invoice, .estimate] : [.estimate, .invoice, .receipt]
    }

    /// Where more people look for a receipt than for a quote: the English-speaking countries outside Europe that say
    /// "receipt maker", and Japan with its 領収書.
    private static let receiptsFirst: Set = ["AU", "CA", "JP", "NZ", "PH", "US", "ZA"]

    /// The country in the interface language.
    var name: String { MandateCopy.countryName(code, locale: .current) }

    var taxName: String {
        switch defaults?.salesTax ?? .vat {
        case .vat: return String(localized: "VAT", comment: "Value-added tax; invoice PDF table column header")
        case .acronym(let letters): return letters
        case .consumptionTax: return String(localized: "Consumption tax", comment: "Japan's tax on a sale (消費税); a column header and a total on a quote")
        case .businessTax: return String(localized: "Business tax", comment: "Taiwan's tax on a sale (營業稅); a column header and a total on a quote")
        case .other: return Self.anyTaxName
        }
    }

    /// What the column of tax rates is headed: the country's own word while it is short enough for so narrow a column.
    var taxHeading: String { taxName.count > 8 ? Self.anyTaxName : taxName }

    private static var anyTaxName: String {
        String(localized: "Tax", comment: "Any tax on a sale where a country has no single one; a column header and a total on a quote")
    }

    /// Whether builders there measure a floor or a wall in feet.
    var measuresInFeet: Bool { ["CA", "LR", "MM", "PR", "US"].contains(code) }

    /// What the number a business prints is called: a VAT ID in Europe, the country's own name for it elsewhere.
    func numberName(for number: String = "") -> String {
        if isEuropean { return String(localized: "VAT ID", comment: "Seller VAT identifier, EN 16931 BT-31") }
        let name = number.trimmed.isEmpty ? defaults?.businessNumberName : defaults?.businessNumberName(for: number)
        return name ?? String(localized: "Tax ID", comment: "A business's tax number, in a country whose own name for it the app does not know")
    }

    /// Whether an address names a state, province or region of its own.
    var addressesNameStates: Bool { !isEuropean && !["KR", "TW", "HK", "MO", "SG"].contains(code) }

    /// Whether a business signs with a seal beside its name instead of by hand below.
    var usesSeals: Bool { ["KR", "JP", "TW", "CN", "HK", "MO"].contains(code) }

    /// US Letter where offices print on it, otherwise A4, in points.
    var paperSize: CGSize {
        let letter: Set = ["BZ", "CA", "CL", "CO", "CR", "GT", "MX", "NI", "PA", "PH", "PR", "SV", "US", "VE"]
        return letter.contains(code) ? CGSize(width: 612, height: 792) : CGSize(width: 595.2, height: 841.8)
    }
}
