import Foundation

/// An e-mail that arrived as a file: what it says, and the files that came with it.
///
/// Mail programs that sign a whole message send it as `smime.p7m`, and Italy's certified mail carries the real letter
/// inside another one as `postacert.eml`. Both are text no person can read before the parts are taken apart.
public struct MailMessage: Sendable, Equatable {
    public struct Attachment: Sendable, Equatable {
        public let name: String
        public let mimeType: String
        public let data: Data
    }

    /// Empty where the message names none, as in a signed part that left its envelope behind.
    public let subject: String
    public let from: String
    public let to: String
    public let date: Date?
    /// The words of the message. One written only as a web page comes without its markup.
    public let text: String
    public let attachments: [Attachment]

    /// The longest text a phone should lay out in one piece.
    static let longestText = 200_000

    /// Whether `data` begins like a message, told from the names of its first lines.
    public static func isMessage(_ data: Data) -> Bool {
        let part = MailPart(data)
        if part.header("content-type") != nil { return true }
        return part.header("from") != nil && ["date", "to", "subject", "message-id", "received"].contains { part.header($0) != nil }
    }

    /// Takes the message in `data` apart, or returns nil when it is none.
    public static func read(_ data: Data) -> MailMessage? {
        guard isMessage(data) else { return nil }
        let part = MailPart(data)
        var contents = MailContents()
        contents.collect(part)
        return MailMessage(
            subject: part.words("subject"), from: part.words("from"), to: part.words("to"), date: part.header("date").flatMap(MailText.date),
            text: String(contents.text.prefix(longestText)), attachments: contents.attachments)
    }
}

/// What a message holds once its parts are sorted into words to read and files to open.
struct MailContents {
    private(set) var plain: [String] = []
    private(set) var markup: [String] = []
    private(set) var attachments: [MailMessage.Attachment] = []
    private var partsLeft = 500

    /// The words as the sender typed them, or else those of the web page made of them.
    var text: String {
        let written = plain.filter { !$0.isEmpty }
        return (written.isEmpty ? markup : written).joined(separator: "\n\n")
    }

    /// A signature says nothing to a reader, and would only look like another file to open.
    private static let signatures: Set<String> = [
        "application/pkcs7-signature", "application/x-pkcs7-signature", "application/pgp-signature",
    ]

    mutating func collect(_ part: MailPart, depth: Int = 0, isDecoration: Bool = false) {
        guard partsLeft > 0, depth < 16 else { return }
        partsLeft -= 1
        if part.type.hasPrefix("multipart/") {
            let inner = part.parts
            guard !inner.isEmpty else { return plain.append(MailText.unwrapped(MailText.string(part.content, charset: nil), isFlowed: false)) }
            for each in inner { collect(each, depth: depth + 1, isDecoration: isDecoration || part.type == "multipart/related") }
        } else if !Self.signatures.contains(part.type) {
            add(part, isDecoration: isDecoration)
        }
    }

    private mutating func add(_ part: MailPart, isDecoration: Bool) {
        if part.type.hasPrefix("text/"), !part.isAttachment, part.fileName.isEmpty {
            let text = MailText.string(part.content, charset: part.parameter("charset", of: "content-type"))
            guard part.type == "text/html" else { return plain.append(MailText.unwrapped(text, isFlowed: part.isFlowed)) }
            return markup.append(MailText.words(ofHTML: text))
        }
        let isPicture = isDecoration && part.type.hasPrefix("image/") && part.header("content-id") != nil
        let data = part.content
        guard !isPicture || part.isAttachment, !data.isEmpty else { return }
        attachments.append(.init(name: part.attachmentName, mimeType: part.type, data: data))
    }
}
