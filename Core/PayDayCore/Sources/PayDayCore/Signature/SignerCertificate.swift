import Foundation

/// The certificate a person or a business signs with: whose it is, who vouches for that, and from when until when.
public struct SignerCertificate: Sendable, Equatable {
    public private(set) var name = ""
    public private(set) var organization = ""
    /// The tax number qualified certificates carry, such as an Italian codice fiscale, without its country prefix.
    public private(set) var taxNumber = ""
    public private(set) var issuer = ""
    public private(set) var validFrom: Date?
    public private(set) var validUntil: Date?
    /// The certificate itself, as the system's own functions take it.
    public let data: Data

    let serialNumber: [UInt8]
    let issuerName: [UInt8]
    private(set) var keyIdentifier: [UInt8] = []

    private enum Attribute {
        static let commonName = "2.5.4.3"
        static let surname = "2.5.4.4"
        static let serialNumber = "2.5.4.5"
        static let organization = "2.5.4.10"
        static let givenName = "2.5.4.42"
        static let subjectKeyIdentifier = "2.5.29.14"
    }

    init(_ element: BERElement) throws(SignedFile.Failure) {
        guard element.tag == BERElement.Tag.sequence, let body = try element.children().first else { throw .damaged }
        var fields = try body.children()[...]
        if fields.first?.tag == BERElement.Tag.context(0) { fields = fields.dropFirst() }
        let ordered = Array(fields)
        guard ordered.count >= 6 else { throw .damaged }
        data = Data(element.encoded)
        serialNumber = try ordered[0].octets()
        issuerName = ordered[2].encoded
        let authority = try Self.names(in: ordered[2])
        issuer = authority[Attribute.commonName] ?? authority[Attribute.organization] ?? ""
        let validity = try ordered[3].children()
        validFrom = validity.first?.date
        validUntil = validity.dropFirst().first?.date
        let subject = try Self.names(in: ordered[4])
        name = Self.name(from: subject)
        organization = subject[Attribute.organization] ?? ""
        taxNumber = Self.taxNumber(from: subject[Attribute.serialNumber] ?? "")
        for part in ordered.dropFirst(6) where part.tag == BERElement.Tag.context(3) {
            keyIdentifier = (try? Self.keyIdentifier(in: part)) ?? []
        }
    }

    /// The first value of every attribute of a distinguished name.
    private static func names(in element: BERElement) throws(SignedFile.Failure) -> [String: String] {
        var found: [String: String] = [:]
        for group in try element.children() {
            for attribute in try group.children() {
                let pair = try attribute.children()
                guard pair.count == 2, let key = pair[0].objectIdentifier, let value = pair[1].text?.trimmed, found[key] == nil else { continue }
                found[key] = value
            }
        }
        return found
    }

    /// A person's given and family name where the certificate has both, because the common name puts them in either
    /// order and some issuers add numbers to it.
    private static func name(from subject: [String: String]) -> String {
        let person = [subject[Attribute.givenName], subject[Attribute.surname]].compactMap(\.self).filter { !$0.isEmpty }
        if person.count == 2 { return person.joined(separator: " ") }
        return subject[Attribute.commonName] ?? subject[Attribute.organization] ?? ""
    }

    /// `TINIT-RSSMRA80A01H501U` and the older `IT:RSSMRA80A01H501U`. Any other serial number says nothing to a person.
    private static func taxNumber(from serial: String) -> String {
        if serial.hasPrefix("TIN"), let dash = serial.firstIndex(of: "-") { return String(serial[serial.index(after: dash)...]) }
        if serial.dropFirst(2).first == ":" { return String(serial.dropFirst(3)) }
        return ""
    }

    private static func keyIdentifier(in extensions: BERElement) throws(SignedFile.Failure) -> [UInt8] {
        for entry in try extensions.children().first?.children() ?? [] {
            let parts = try entry.children()
            guard parts.first?.objectIdentifier == Attribute.subjectKeyIdentifier, let value = parts.last else { continue }
            return try BERElement(value.octets()).octets()
        }
        return []
    }
}
