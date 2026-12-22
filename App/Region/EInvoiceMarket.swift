import Foundation

/// The kind of invoice file people are sent where they live. Every country has made its own, and each is known there by
/// a name that means nothing next door.
enum EInvoiceMarket: CaseIterable {
    case germany, france, italy, poland, mexico, peppol, other

    init(region: String) {
        switch region {
        case "DE", "AT": self = .germany
        case "FR", "RE", "GP", "MQ", "GF", "YT": self = .france
        case "IT", "SM", "VA": self = .italy
        case "PL": self = .poland
        case "MX": self = .mexico
        case "BE", "NL", "LU", "SE", "NO", "DK", "FI", "IS", "IE", "EE", "LV", "LT", "SI", "HR", "GR", "CY", "MT", "AU", "NZ", "SG", "MY", "AE", "OM":
            self = .peppol
        default: self = .other
        }
    }

    /// Where the person is, or the region a capture asks for.
    @MainActor static var current: EInvoiceMarket { EInvoiceMarket(region: DashboardViewModel.countryCode(for: nil)) }

    /// The names to look for, the most familiar one first. They are the same in every language.
    var formats: String {
        switch self {
        case .germany: return "XRechnung, ZUGFeRD"
        case .france: return "Factur-X, UBL"
        case .italy: return "P7M, FatturaPA"
        case .poland: return "KSeF, FA(3)"
        case .mexico: return "CFDI"
        case .peppol: return "Peppol, UBL"
        case .other: return "XRechnung, Peppol, P7M"
        }
    }

    /// The tax office's own service that answers whether an invoice is genuine, where there is one.
    var authority: String? {
        switch self {
        case .poland: return "KSeF"
        case .mexico: return "SAT"
        default: return nil
        }
    }
}
