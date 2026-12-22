import Foundation

/// One wrapper around a signed file, in the cryptographic message syntax (CMS, once PKCS #7) or as a time-stamped file.
struct SignatureEnvelope {
    let content: Data
    let signatures: [SignedFile.Signature]

    private enum Kind {
        static let signedData = "1.2.840.113549.1.7.2"
        static let envelopedData = "1.2.840.113549.1.7.3"
        static let authenticatedEnvelopedData = "1.2.840.113549.1.9.16.1.23"
        static let timestampedData = "1.2.840.113549.1.9.16.1.31"
    }

    /// Nil when `file` is no signature at all.
    static func open(_ file: Data) throws(SignedFile.Failure) -> SignatureEnvelope? {
        guard let bytes = SignatureTransport.bytes(of: file) else { return nil }
        switch kind(of: bytes) {
        case Kind.signedData: return try signed(body(of: BERElement(bytes)).children())
        case Kind.timestampedData: return try timestamped(body(of: BERElement(bytes)).children())
        case Kind.envelopedData, Kind.authenticatedEnvelopedData: throw .encrypted
        default: return nil
        }
    }

    private static func signed(_ parts: [BERElement]) throws(SignedFile.Failure) -> SignatureEnvelope {
        guard parts.count >= 3, parts[2].tag == BERElement.Tag.sequence else { throw .damaged }
        guard let inside = try parts[2].children().first(where: { $0.tag == BERElement.Tag.context(0) }),
              let octets = try inside.children().first?.octets()
        else { throw .detached }
        let content = Data(octets)
        let rest = parts.dropFirst(3)
        let certificates = try rest.first { $0.tag == BERElement.Tag.context(0) }?.children()
            .compactMap { try? SignerCertificate($0) } ?? []
        var signatures: [SignedFile.Signature] = []
        for signer in try rest.last(where: { $0.tag == BERElement.Tag.set })?.children() ?? [] {
            signatures.append(try SignerInfo(signer, certificates: certificates).signature(of: content))
        }
        return SignatureEnvelope(content: content, signatures: signatures)
    }

    /// A time-stamped file (`.tsd`) puts a stamp beside the file, which is usually signed itself.
    private static func timestamped(_ parts: [BERElement]) throws(SignedFile.Failure) -> SignatureEnvelope {
        let strings: Set<UInt8> = [BERElement.Tag.octetString, BERElement.Tag.octetString | 0x20]
        guard let inside = parts.first(where: { strings.contains($0.tag) }) else { throw .detached }
        return SignatureEnvelope(content: Data(try inside.octets()), signatures: [])
    }

    /// The kind a file says it is in its first few bytes. A file that only happens to begin like one has none.
    private static func kind(of bytes: [UInt8]) -> String? {
        guard bytes.count > 16, bytes[0] == BERElement.Tag.sequence else { return nil }
        let lengthDigits = bytes[1] > 0x80 ? Int(bytes[1] & 0x7F) : 0
        let start = 2 + lengthDigits
        guard lengthDigits <= 5, start + 2 < bytes.count, bytes[start] == BERElement.Tag.objectIdentifier, bytes[start + 1] < 0x40 else { return nil }
        let end = start + 2 + Int(bytes[start + 1])
        guard end <= bytes.count else { return nil }
        return (try? BERElement(Array(bytes[start..<end])))?.objectIdentifier
    }

    private static func body(of element: BERElement) throws(SignedFile.Failure) -> BERElement {
        guard let body = try element.children().dropFirst().first?.children().first else { throw .damaged }
        return body
    }
}

/// The ways a signature travels: as it is, or as text because mail systems once took nothing else.
enum SignatureTransport {
    static func bytes(of file: Data) -> [UInt8]? {
        let blanks: Set<UInt8> = [0x20, 0x09, 0x0A, 0x0D]
        guard let start = file.firstIndex(where: { !blanks.contains($0) }) else { return nil }
        if file[start] == BERElement.Tag.sequence { return Array(file[start...]) }
        let head = file[start...].prefix(64)
        if head.starts(with: Data("-----BEGIN".utf8)) { return decoded(withoutArmour(file[start...])) }
        guard head.starts(with: Data("MI".utf8)), head.allSatisfy({ isBase64($0) || blanks.contains($0) }) else { return nil }
        return decoded(file[start...])
    }

    private static func decoded(_ text: Data) -> [UInt8]? {
        Data(base64Encoded: text, options: .ignoreUnknownCharacters).map(Array.init)
    }

    /// The lines between `-----BEGIN PKCS7-----` and `-----END PKCS7-----`.
    private static func withoutArmour(_ text: Data) -> Data {
        let lines = text.split(whereSeparator: { $0 == 0x0A || $0 == 0x0D })
        return Data(lines.dropFirst().prefix { $0.first != UInt8(ascii: "-") }.joined())
    }

    private static func isBase64(_ byte: UInt8) -> Bool {
        switch byte {
        case UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"), UInt8(ascii: "0")...UInt8(ascii: "9"),
             UInt8(ascii: "+"), UInt8(ascii: "/"), UInt8(ascii: "="): return true
        default: return false
        }
    }
}
