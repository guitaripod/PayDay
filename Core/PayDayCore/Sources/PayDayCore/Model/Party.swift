import Foundation

/// A trade party — the seller (BG-4) or buyer (BG-7). The same value type
/// represents the user's own business and each client; which role it plays is
/// decided by where it sits on an ``Invoice``.
public struct Party: Sendable, Equatable, Hashable, Codable, Identifiable {
    public var id: String
    public var legalName: String
    public var tradingName: String
    public var contactName: String
    public var email: String
    public var phone: String
    public var address: PostalAddress

    /// EN 16931 BT-31 / BT-48 — the VAT identifier, including the country
    /// prefix (e.g. "FI12345678"). Empty when the party is not VAT registered.
    public var vatID: String

    /// BT-30 / BT-47 — legal registration identifier (company number).
    public var legalRegistrationID: String

    /// BT-32 — the seller's tax registration number with the local tax office (the German Steuernummer, e.g.
    /// "30/123/45678"). Identifies a seller that has no VAT identifier. Empty when not given.
    public var taxNumber: String

    /// The buyer reference (BT-10) this client asks every invoice to carry: the Leitweg-ID of a German public buyer,
    /// or a cost centre. Copied onto a new invoice when the client is picked.
    public var buyerReference: String

    /// Whether the seller uses the German small-business scheme (Kleinunternehmerregelung, § 19 UStG): it charges no
    /// VAT, and every exempt line says so on the invoice.
    public var usesSmallBusinessScheme: Bool

    public init(
        id: String,
        legalName: String,
        tradingName: String = "",
        contactName: String = "",
        email: String = "",
        phone: String = "",
        address: PostalAddress = PostalAddress(),
        vatID: String = "",
        legalRegistrationID: String = "",
        taxNumber: String = "",
        buyerReference: String = "",
        usesSmallBusinessScheme: Bool = false
    ) {
        self.id = id
        self.legalName = legalName
        self.tradingName = tradingName
        self.contactName = contactName
        self.email = email
        self.phone = phone
        self.address = address
        self.vatID = vatID
        self.legalRegistrationID = legalRegistrationID
        self.taxNumber = taxNumber
        self.buyerReference = buyerReference
        self.usesSmallBusinessScheme = usesSmallBusinessScheme
    }

    /// Tolerant decoding: a party is stored as a JSON payload, so a field added by a later version must not make an
    /// older row unreadable, and a field a later version dropped (the Peppol address) is ignored.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        legalName = try c.decodeIfPresent(String.self, forKey: .legalName) ?? ""
        tradingName = try c.decodeIfPresent(String.self, forKey: .tradingName) ?? ""
        contactName = try c.decodeIfPresent(String.self, forKey: .contactName) ?? ""
        email = try c.decodeIfPresent(String.self, forKey: .email) ?? ""
        phone = try c.decodeIfPresent(String.self, forKey: .phone) ?? ""
        address = try c.decodeIfPresent(PostalAddress.self, forKey: .address) ?? PostalAddress()
        vatID = try c.decodeIfPresent(String.self, forKey: .vatID) ?? ""
        legalRegistrationID = try c.decodeIfPresent(String.self, forKey: .legalRegistrationID) ?? ""
        taxNumber = try c.decodeIfPresent(String.self, forKey: .taxNumber) ?? ""
        buyerReference = try c.decodeIfPresent(String.self, forKey: .buyerReference) ?? ""
        usesSmallBusinessScheme = try c.decodeIfPresent(Bool.self, forKey: .usesSmallBusinessScheme) ?? false
    }

    public var hasVATID: Bool { !vatID.trimmed.isEmpty }

    public var hasTaxNumber: Bool { !taxNumber.trimmed.isEmpty }

    /// The ISO 3166 prefix of the VAT id ("FI12345678" → "FI"), uppercased.
    public var vatCountryPrefix: String {
        String(vatID.trimmed.prefix(2)).uppercased()
    }

    public var displayName: String {
        tradingName.isEmpty ? legalName : tradingName
    }
}

extension String {
    public var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
