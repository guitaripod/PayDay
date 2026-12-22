import Foundation

/// One part of a message: a few named lines, a blank one, and the content, which may be more parts.
struct MailPart {
    private let headers: [String: String]
    /// The content as it travels, before its transfer encoding is undone.
    private let body: Data

    init(_ data: Data) {
        let data = Self.withoutMailboxLine(data)
        let (head, body) = Self.split(data)
        headers = Self.headers(in: MailText.string(head, charset: nil))
        self.body = body
    }

    /// The value of a named line, folded lines joined. The first one counts where a name repeats.
    func header(_ name: String) -> String? { headers[name] }

    /// The value of a named line in readable words. An address without a name loses its brackets.
    func words(_ name: String) -> String {
        let words = MailText.decodingWords(header(name) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard words.first == "<", words.firstIndex(of: ">") == words.indices.last else { return words }
        return String(words.dropFirst().dropLast())
    }

    var type: String {
        let value = header("content-type")?.prefix { $0 != ";" }.trimmingCharacters(in: .whitespaces).lowercased() ?? ""
        return value.contains("/") ? value : "text/plain"
    }

    var isAttachment: Bool {
        header("content-disposition")?.trimmingCharacters(in: .whitespaces).lowercased().hasPrefix("attachment") ?? false
    }

    var isFlowed: Bool { parameter("format", of: "content-type")?.lowercased() == "flowed" }

    var fileName: String {
        MailText.decodingWords(parameter("filename", of: "content-disposition") ?? parameter("name", of: "content-type") ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The name the part travels under. A message inside a message is called by its subject.
    var attachmentName: String {
        guard fileName.isEmpty else { return fileName }
        guard type == "message/rfc822" else { return type.split(separator: "/").last.map(String.init) ?? type }
        let subject = MailPart(content).words("subject")
        return "\(subject.isEmpty ? "message" : subject).eml"
    }

    /// The content with its transfer encoding undone.
    var content: Data {
        switch header("content-transfer-encoding")?.trimmingCharacters(in: .whitespaces).lowercased() {
        case "base64": return Data(base64Encoded: body, options: .ignoreUnknownCharacters) ?? body
        case "quoted-printable": return MailText.decodingQuotedPrintable(body)
        default: return body
        }
    }

    /// The parts between the lines that carry the boundary. A message cut short keeps what arrived of its last part.
    var parts: [MailPart] {
        guard let boundary = parameter("boundary", of: "content-type"), !boundary.isEmpty else { return [] }
        let marker = Data("--\(boundary)".utf8)
        var found: [MailPart] = []
        var start: Data.Index?
        var search = body.startIndex
        while let hit = body.range(of: marker, in: search..<body.endIndex) {
            search = hit.upperBound
            let isLineStart = hit.lowerBound == body.startIndex || body[hit.lowerBound - 1] == UInt8(ascii: "\n")
            let isLast = body[hit.upperBound...].starts(with: Data("--".utf8))
            let rest = body[hit.upperBound...].prefix { $0 != UInt8(ascii: "\n") }
            guard isLineStart, isLast || rest.allSatisfy({ [0x20, 0x09, 0x0D].contains($0) }) else { continue }
            if let start { found.append(MailPart(Data(body[start..<max(start, lineEnd(before: hit.lowerBound))]))) }
            guard !isLast else { return found }
            start = min(rest.endIndex + 1, body.endIndex)
            search = start ?? search
        }
        if let start { found.append(MailPart(Data(body[start...]))) }
        return found
    }

    /// The line break in front of a boundary belongs to the boundary, not to the part above it.
    private func lineEnd(before index: Data.Index) -> Data.Index {
        guard index > body.startIndex else { return index }
        let newline = index - 1
        return newline > body.startIndex && body[newline - 1] == UInt8(ascii: "\r") ? newline - 1 : newline
    }

    /// A value behind the semicolons of a named line, also when it is split into numbered pieces or written with an
    /// alphabet of its own (`filename*0*=utf-8''Fattura%20n.%201`).
    func parameter(_ name: String, of header: String) -> String? {
        let values = MailText.parameters(of: self.header(header) ?? "")
        if let plain = values[name] { return plain }
        if let extended = values["\(name)*"] { return MailText.decodingPercents(extended) }
        var pieces = ""
        var isExtended = false
        for index in 0..<100 {
            if let piece = values["\(name)*\(index)*"] {
                isExtended = true
                pieces += piece
            } else if let piece = values["\(name)*\(index)"] {
                pieces += piece
            } else { break }
        }
        return pieces.isEmpty ? nil : isExtended ? MailText.decodingPercents(pieces) : pieces
    }

    /// A file kept by a mail program may begin with a line of the mailbox it was cut from.
    private static func withoutMailboxLine(_ data: Data) -> Data {
        guard data.starts(with: Data("From ".utf8)), let end = data.firstIndex(of: UInt8(ascii: "\n")) else { return data }
        return data[(end + 1)...]
    }

    /// Everything before the first blank line, and everything after it.
    private static func split(_ data: Data) -> (head: Data, body: Data) {
        let breaks = ["\r\n\r\n", "\n\n"].compactMap { data.range(of: Data($0.utf8)) }
        guard let first = breaks.min(by: { $0.lowerBound < $1.lowerBound }) else { return (data, Data()) }
        return (data[..<first.lowerBound], data[first.upperBound...])
    }

    /// The named lines, or nothing when the first line has no name: then the text is something else. A line that lost
    /// its name further down is left out.
    private static func headers(in text: String) -> [String: String] {
        guard text.utf8.count < 1_000_000 else { return [:] }
        var found: [String: String] = [:]
        var last = ""
        for line in text.split(whereSeparator: \.isNewline) {
            if line.first == " " || line.first == "\t" {
                found[last]? += " " + line.trimmingCharacters(in: .whitespaces)
                continue
            }
            guard let colon = line.firstIndex(of: ":"), colon > line.startIndex,
                  line[..<colon].allSatisfy({ $0.isASCII && !$0.isWhitespace })
            else {
                guard !found.isEmpty else { return [:] }
                last = ""
                continue
            }
            let name = line[..<colon].lowercased()
            last = found[name] == nil ? name : ""
            if !last.isEmpty { found[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces) }
        }
        return found
    }
}
