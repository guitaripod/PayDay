import Foundation

/// What kind of e-invoice a file says it is, read from its specification identifier (BT-24).
public enum EInvoiceFormat: Sendable, Equatable, Hashable {
    /// How much of the invoice a ZUGFeRD / Factur-X file carries as data.
    public enum Profile: String, Sendable, Equatable, Hashable {
        case minimum = "MINIMUM"
        case basicWL = "BASIC WL"
        case basic = "BASIC"
        case en16931 = "EN 16931"
        case comfort = "COMFORT"
        case extended = "EXTENDED"
    }

    case xrechnung(version: String?)
    case zugferd(Profile)
    case zugferd1(Profile)
    case peppol
    case en16931
    /// Italy's format, with the code of who it is for: `FPR12` for businesses, `FPA12` for public offices, `FSM10` for
    /// the simplified invoice.
    case fatturaPA(String?)
    /// The structured invoice of Poland's national exchange, with its version.
    case ksef(version: String?)
    /// Mexico's invoice.
    case cfdi(version: String?)
    case unknown

    /// - Parameter isEmbedded: whether the data came out of a PDF. The plain EN 16931 identifier is what a ZUGFeRD PDF
    ///   of the EN 16931 profile carries, so only the PDF tells the two apart.
    init(specification: String?, isEmbedded: Bool) {
        let id = specification?.lowercased() ?? ""
        if id.contains("xrechnung") {
            self = .xrechnung(version: Self.version(after: "xrechnung_", in: id))
        } else if id.contains("ferd:crossindustrydocument") {
            self = .zugferd1(Self.profile(in: id) ?? .comfort)
        } else if id.contains("factur-x") || id.contains("zugferd") || id.contains("cpro.gouv.fr") {
            self = .zugferd(Self.profile(in: id) ?? .en16931)
        } else if id.contains("peppol") {
            self = .peppol
        } else if id.contains("en16931") {
            self = isEmbedded ? .zugferd(.en16931) : .en16931
        } else {
            self = .unknown
        }
    }

    /// The format's own name, the same in every language. Nil when the file names none the reader knows.
    public var name: String? {
        switch self {
        case .xrechnung(let version): return ["XRechnung", version].compactMap(\.self).joined(separator: " ")
        case .zugferd(let profile): return "ZUGFeRD / Factur-X \(profile.rawValue)"
        case .zugferd1(let profile): return "ZUGFeRD 1.0 \(profile.rawValue)"
        case .peppol: return "Peppol BIS Billing 3.0"
        case .en16931: return "EN 16931"
        case .fatturaPA(let code): return ["FatturaPA", code].compactMap(\.self).joined(separator: " ")
        case .ksef(let version): return ["KSeF", version].compactMap(\.self).joined(separator: " ")
        case .cfdi(let version): return ["CFDI", version].compactMap(\.self).joined(separator: " ")
        case .unknown: return nil
        }
    }

    /// Whether German VAT law takes this file as an e-invoice. The finance ministry's letters accept XRechnung and
    /// ZUGFeRD from version 2.0.1, but not the MINIMUM and BASIC WL profiles, which leave out the lines.
    public var countsAsEInvoiceInGermany: Bool {
        switch self {
        case .xrechnung, .peppol, .en16931: return true
        case .zugferd(let profile): return profile != .minimum && profile != .basicWL
        case .zugferd1: return false
        case .fatturaPA, .ksef, .cfdi, .unknown: return true
        }
    }

    private static func profile(in id: String) -> Profile? {
        if id.contains("minimum") { return .minimum }
        if id.contains("basicwl") || id.contains("basic-wl") { return .basicWL }
        if id.contains("extended") { return .extended }
        if id.contains("comfort") { return .comfort }
        if id.contains("basic") { return .basic }
        return nil
    }

    private static func version(after marker: String, in id: String) -> String? {
        guard let range = id.range(of: marker, options: .backwards) else { return nil }
        let version = id[range.upperBound...].prefix { $0.isNumber || $0 == "." }
        return version.isEmpty ? nil : String(version)
    }
}
