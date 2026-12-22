import Foundation

/// How the buyer is asked to pay (BG-16). For a freelancer this is almost
/// always a SEPA credit transfer to an IBAN; the code follows UNCL 4461.
public struct PaymentMeans: Sendable, Equatable, Hashable, Codable {
    public enum Method: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
        /// SEPA / credit transfer.
        case creditTransfer = "58"
        /// Card.
        case card = "48"
        /// Direct debit.
        case directDebit = "59"
        /// Cash.
        case cash = "10"
        /// Pix, Brazil's instant transfer, which the code list leaves to the two parties to name.
        case pix = "ZZZ"
        /// Other / undefined.
        case other = "1"

        public var displayName: String {
            switch self {
            case .creditTransfer: return "Bank transfer (SEPA)"
            case .card: return "Card"
            case .directDebit: return "Direct debit"
            case .cash: return "Cash"
            case .pix: return "Pix"
            case .other: return "Other"
            }
        }
    }

    public var method: Method
    public var iban: String
    public var bic: String
    public var accountName: String
    /// A structured creditor reference / payment remittance note (BT-83).
    public var remittanceReference: String
    /// The key a Brazilian seller is paid by: an e-mail, a phone number, a CPF or CNPJ, or a random key.
    public var pixKey: String
    /// Any other way to pay, in the seller's words: a local account number, a payment app, a link.
    public var details: String

    /// The IBAN stripped of the spaces banks print for readability and
    /// uppercased — the only form an EN 16931 or XRechnung Schematron
    /// accepts on the wire (BT-84). Display keeps the user's spacing.
    public var normalizedIBAN: String {
        iban.filter { !$0.isWhitespace }.uppercased()
    }

    /// The BIC normalized the same way (BT-86).
    public var normalizedBIC: String {
        bic.filter { !$0.isWhitespace }.uppercased()
    }

    public init(
        method: Method = .creditTransfer,
        iban: String = "",
        bic: String = "",
        accountName: String = "",
        remittanceReference: String = "",
        pixKey: String = "",
        details: String = ""
    ) {
        self.method = method
        self.iban = iban
        self.bic = bic
        self.accountName = accountName
        self.remittanceReference = remittanceReference
        self.pixKey = pixKey
        self.details = details
    }

    /// Tolerant decoding, as for ``Party``: a row stored before a field existed stays readable.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        method = try c.decodeIfPresent(Method.self, forKey: .method) ?? .creditTransfer
        iban = try c.decodeIfPresent(String.self, forKey: .iban) ?? ""
        bic = try c.decodeIfPresent(String.self, forKey: .bic) ?? ""
        accountName = try c.decodeIfPresent(String.self, forKey: .accountName) ?? ""
        remittanceReference = try c.decodeIfPresent(String.self, forKey: .remittanceReference) ?? ""
        pixKey = try c.decodeIfPresent(String.self, forKey: .pixKey) ?? ""
        details = try c.decodeIfPresent(String.self, forKey: .details) ?? ""
    }
}
