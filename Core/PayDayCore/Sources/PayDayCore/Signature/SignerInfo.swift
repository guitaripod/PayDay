import Foundation

/// What a signature says about one signer, and the values it takes to check it.
struct SignerInfo {
    let certificate: SignerCertificate?
    let digestAlgorithm: String
    let signatureAlgorithm: String
    /// The fingerprint and the salt a signature with random padding (RSA-PSS) was made with.
    let padding: Padding
    let signature: [UInt8]
    /// What was signed: the statements about the file, or nil when the file itself was signed.
    let statements: [UInt8]?
    /// The fingerprint of the file among those statements.
    private(set) var digest: [UInt8]?
    private(set) var signedAt: Date?
    private(set) var stampedAt: Date?

    struct Padding {
        var digestAlgorithm = "1.3.14.3.2.26"
        var saltLength = 20
    }

    private enum Attribute {
        static let messageDigest = "1.2.840.113549.1.9.4"
        static let signingTime = "1.2.840.113549.1.9.5"
        static let timestamp = "1.2.840.113549.1.9.16.2.14"
    }

    init(_ element: BERElement, certificates: [SignerCertificate]) throws(SignedFile.Failure) {
        let parts = try element.children()
        guard parts.count >= 5 else { throw .damaged }
        certificate = try Self.certificate(for: parts[1], among: certificates)
        digestAlgorithm = try parts[2].children().first?.objectIdentifier ?? ""
        let signed = parts[3].tag == BERElement.Tag.context(0) ? parts[3] : nil
        let rest = parts.dropFirst(signed == nil ? 3 : 4)
        guard let algorithm = rest.first, let value = rest.dropFirst().first else { throw .damaged }
        signatureAlgorithm = try algorithm.children().first?.objectIdentifier ?? ""
        padding = try Self.padding(in: algorithm.children().dropFirst().first)
        signature = try value.octets()
        statements = signed.map(Self.asSet)
        for (kind, value) in try Self.attributes(in: signed) {
            switch kind {
            case Attribute.messageDigest: digest = try value.octets()
            case Attribute.signingTime: signedAt = value.date
            default: break
            }
        }
        let unsigned = rest.first { $0.tag == BERElement.Tag.context(1) }
        for (kind, value) in try Self.attributes(in: unsigned) where kind == Attribute.timestamp {
            stampedAt = TimestampToken.date(in: value.encoded)
        }
    }

    func signature(of content: Data) -> SignedFile.Signature {
        .init(certificate: certificate, signedAt: signedAt, stampedAt: stampedAt, state: SignatureCheck.state(of: self, content: content))
    }

    /// The signer's certificate, named by its issuer and number or by the identifier of its key.
    private static func certificate(
        for identifier: BERElement, among certificates: [SignerCertificate]
    ) throws(SignedFile.Failure) -> SignerCertificate? {
        guard identifier.tag == BERElement.Tag.sequence else {
            let key = try identifier.octets()
            return certificates.first { $0.keyIdentifier == key }
        }
        let parts = try identifier.children()
        guard parts.count == 2 else { throw .damaged }
        let number = try parts[1].octets()
        let numbered = certificates.filter { $0.serialNumber == number }
        return numbered.first { $0.issuerName == parts[0].encoded } ?? numbered.first
    }

    /// The padding a signature names, or the values the standard gives one that names none.
    private static func padding(in element: BERElement?) throws(SignedFile.Failure) -> Padding {
        var padding = Padding()
        guard let element, element.tag == BERElement.Tag.sequence else { return padding }
        for part in try element.children() {
            guard let value = try part.children().first else { continue }
            if part.tag == BERElement.Tag.context(0), let digest = try value.children().first?.objectIdentifier {
                padding.digestAlgorithm = digest
            } else if part.tag == BERElement.Tag.context(2) {
                padding.saltLength = try value.octets().suffix(2).reduce(0) { $0 << 8 | Int($1) }
            }
        }
        return padding
    }

    private static func attributes(in element: BERElement?) throws(SignedFile.Failure) -> [(String, BERElement)] {
        var found: [(String, BERElement)] = []
        for attribute in try element?.children() ?? [] {
            let parts = try attribute.children()
            guard let kind = parts.first?.objectIdentifier, let value = try parts.dropFirst().first?.children().first else { continue }
            found.append((kind, value))
        }
        return found
    }

    /// The statements are signed as a set, while the file tags them as an optional part.
    private static func asSet(_ element: BERElement) -> [UInt8] {
        var bytes = element.encoded
        bytes[0] = BERElement.Tag.set
        return bytes
    }
}

/// A time-stamping authority's own small signed file, of which only the moment matters here.
enum TimestampToken {
    static func date(in token: [UInt8]) -> Date? {
        guard let envelope = try? SignatureEnvelope.open(Data(token)),
              let fields = try? BERElement(Array(envelope.content)).children()
        else { return nil }
        return fields.first { $0.tag == BERElement.Tag.generalizedTime }?.date
    }
}
