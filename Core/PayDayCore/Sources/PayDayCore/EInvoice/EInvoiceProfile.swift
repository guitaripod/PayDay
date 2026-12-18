import Foundation

/// The e-invoice profile to emit, all in the CII syntax. `en16931` is the full EN 16931 (ZUGFeRD / Factur-X
/// COMFORT) profile embedded in the hybrid PDF, `basic` its leanest compliant subset, and `xrechnung` the German
/// CIUS (XRechnung 3.0) that German public buyers require and many German businesses ask for as a plain XML file.
public enum EInvoiceProfile: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case basic
    case en16931
    case xrechnung

    /// The CII `GuidelineSpecifiedDocumentContextParameter/ID` URN (BT-24).
    public var ciiGuidelineID: String {
        switch self {
        case .basic: return "urn:cen.eu:en16931:2017#compliant#urn:factur-x.eu:1p0:basic"
        case .en16931: return "urn:cen.eu:en16931:2017"
        case .xrechnung: return "urn:cen.eu:en16931:2017#compliant#urn:xeinkauf.de:kosit:xrechnung_3.0"
        }
    }

    /// The ZUGFeRD / Factur-X XMP `ConformanceLevel` written into the PDF/A-3 metadata.
    public var xmpConformanceLevel: String {
        switch self {
        case .basic: return "BASIC"
        case .en16931: return "EN 16931"
        case .xrechnung: return "XRECHNUNG"
        }
    }

    public var displayName: String {
        switch self {
        case .basic: return "ZUGFeRD Basic"
        case .en16931: return "ZUGFeRD EN 16931"
        case .xrechnung: return "XRechnung 3.0"
        }
    }
}

/// The business process (BT-23) every Pay Day invoice declares: plain billing, the value XRechnung recommends.
public enum BusinessProcess {
    public static let billing = "urn:fdc:peppol.eu:2017:poacc:billing:01:1.0"
}

public enum EInvoiceError: Error, Sendable, Equatable {
    case notEInvoiceable(DocumentType)
    case missingSeller
    case missingBuyer
    case noLines
    case validationFailed([ValidationIssue])
}
