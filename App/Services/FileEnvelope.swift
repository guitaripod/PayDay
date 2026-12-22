import Foundation
import PayDayCore

/// A file as it arrived, and what is inside once every signature around it is off. Everything happens on the phone; no
/// part of the file is sent anywhere.
struct FileEnvelope: Sendable {
    static let largestFile = 60_000_000

    let name: String
    let data: Data
    /// What was signed. The same bytes as `data` when nobody signed them.
    let content: Data
    /// Everyone who signed, the innermost signature first.
    let signatures: [SignedFile.Signature]
    /// Whether a signature or a time stamp was wrapped around the content.
    let isWrapped: Bool
    let isPDF: Bool

    init(data: Data, name: String) throws(EInvoiceFile.Failure) {
        guard data.count <= Self.largestFile else { throw .tooLarge }
        let opened: SignedFile?
        do { opened = try SignedFile.open(data) } catch { throw EInvoiceFile.Failure(error) }
        self.name = name
        self.data = data
        content = opened?.content ?? data
        signatures = opened?.signatures ?? []
        isWrapped = opened != nil
        isPDF = Self.startsLikePDF(content)
    }

    /// Whether the file or a signature was changed after someone signed.
    var isAltered: Bool { signatures.contains { $0.state == .altered } }

    var mimeType: String {
        switch ending {
        case "pdf": return "application/pdf"
        case "xml": return "application/xml"
        case "eml": return "message/rfc822"
        default: return ""
        }
    }

    /// The name of what is inside: `fattura.xml.p7m` holds `fattura.xml`. Programs that sign drop the ending of the
    /// file now and then, and without one no other app would know how to open it.
    var contentName: String {
        guard isWrapped else { return name }
        var inner = name
        while let ending = Self.signedEndings.first(where: { inner.lowercased().hasSuffix(".\($0)") }) {
            inner = String(inner.dropLast(ending.count + 1))
        }
        guard let ending, !inner.lowercased().hasSuffix(".\(ending)") else { return inner }
        return "\(inner).\(ending)"
    }

    static let signedEndings = ["p7m", "m7m", "tsd", "p7s", "p7x"]

    /// The ending other apps know the content by, where it is of a kind this app reads.
    private var ending: String? {
        isPDF ? "pdf" : startsLikeMarkup ? "xml" : MailMessage.isMessage(content) ? "eml" : nil
    }

    private var startsLikeMarkup: Bool {
        content.prefix(1024).first { !Self.blanks.contains($0) } == UInt8(ascii: "<")
    }

    /// White space and the byte order mark some programs begin a text file with.
    private static let blanks: Set<UInt8> = [0x20, 0x09, 0x0A, 0x0D, 0xEF, 0xBB, 0xBF]

    /// The PDF header may stand anywhere in the first kilobyte.
    private static func startsLikePDF(_ data: Data) -> Bool {
        data.prefix(1024).range(of: Data("%PDF-".utf8)) != nil
    }
}

private extension EInvoiceFile.Failure {
    init(_ failure: SignedFile.Failure) {
        switch failure {
        case .damaged: self = .unreadable
        case .detached: self = .signatureOnly
        case .encrypted: self = .encrypted
        }
    }
}
