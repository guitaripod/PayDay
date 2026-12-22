import Foundation

/// The ways mail writes text so that it survives the oldest server on its way.
enum MailText {
    /// Text in the alphabet the sender names, or the likeliest one where the name is missing or wrong.
    static func string(_ data: Data, charset: String?) -> String {
        let named = charset.flatMap(encoding).flatMap { String(data: data, encoding: $0) }
        return named ?? String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252)
            ?? String(data: data, encoding: .isoLatin1) ?? ""
    }

    /// Programs that say `iso-8859-1` mean Windows' version of it, which has the euro sign.
    private static func encoding(named name: String) -> String.Encoding? {
        let name = name.trimmingCharacters(in: CharacterSet(charactersIn: " \"'")).lowercased()
        if ["iso-8859-1", "latin1", "windows-1252", "cp1252"].contains(name) { return .windowsCP1252 }
        #if canImport(Darwin)
        let known = CFStringConvertIANACharSetNameToEncoding(name as CFString)
        guard known != kCFStringEncodingInvalidId else { return nil }
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(known))
        #else
        return nil
        #endif
    }

    /// `Tue, 22 Dec 2026 10:11:12 +0100 (CET)`. A pattern with two digits for the year reads all four as well.
    static func date(_ text: String) -> Date? {
        let plain = text.prefix { $0 != "(" }.trimmingCharacters(in: .whitespaces)
        let withoutDay = plain.firstIndex(of: ",").map { plain[plain.index(after: $0)...].trimmingCharacters(in: .whitespaces) } ?? plain
        let reader = DateFormatter()
        reader.locale = Locale(identifier: "en_US_POSIX")
        for format in ["d MMM yy HH:mm:ss Z", "d MMM yy HH:mm Z", "d MMM yy HH:mm:ss zzz"] {
            reader.dateFormat = format
            if let date = reader.date(from: withoutDay) { return date }
        }
        return nil
    }

    /// The `name=value` pairs behind the first semicolon, quotes taken off.
    static func parameters(of header: String) -> [String: String] {
        var pairs: [String] = [""]
        var isQuoted = false
        var isEscaped = false
        for character in header {
            if isEscaped {
                pairs[pairs.count - 1].append(character)
                isEscaped = false
            } else if character == "\\", isQuoted {
                isEscaped = true
            } else if character == "\"" {
                isQuoted.toggle()
            } else if character == ";", !isQuoted {
                pairs.append("")
            } else {
                pairs[pairs.count - 1].append(character)
            }
        }
        return pairs.dropFirst().reduce(into: [:]) { values, pair in
            guard let equals = pair.firstIndex(of: "=") else { return }
            let name = pair[..<equals].trimmingCharacters(in: .whitespaces).lowercased()
            if values[name] == nil { values[name] = pair[pair.index(after: equals)...].trimmingCharacters(in: .whitespaces) }
        }
    }

    /// `utf-8''Fattura%20n.%201.pdf`.
    static func decodingPercents(_ text: String) -> String {
        let fields = text.split(separator: "'", maxSplits: 2, omittingEmptySubsequences: false)
        let (charset, value) = fields.count == 3 ? (String(fields[0]), fields[2]) : ("utf-8", Substring(text))
        return string(decodingHexadecimal(Data(value.utf8), after: UInt8(ascii: "%")), charset: charset)
    }

    static func decodingQuotedPrintable(_ data: Data) -> Data {
        decodingHexadecimal(data, after: UInt8(ascii: "="), joinsLines: true)
    }

    /// Two hexadecimal digits behind `mark` are one byte. With `joinsLines`, a mark at the end of a line joins it to
    /// the next one.
    private static func decodingHexadecimal(_ data: Data, after mark: UInt8, joinsLines: Bool = false) -> Data {
        var decoded = Data(capacity: data.count)
        var index = data.startIndex
        while index < data.endIndex {
            defer { index += 1 }
            guard data[index] == mark else {
                decoded.append(data[index])
                continue
            }
            let next = data[(index + 1)...].prefix(2)
            if next.count == 2, let high = digit(next[next.startIndex]), let low = digit(next[next.startIndex + 1]) {
                decoded.append(high << 4 | low)
                index += 2
            } else if joinsLines, let end = data[(index + 1)...].firstIndex(where: { ![0x20, 0x09, 0x0D].contains($0) }), data[end] == UInt8(ascii: "\n") {
                index = end
            } else {
                decoded.append(mark)
            }
        }
        return decoded
    }

    private static func digit(_ byte: UInt8) -> UInt8? {
        Character(UnicodeScalar(byte)).hexDigitValue.map(UInt8.init)
    }

    /// Words written as `=?utf-8?Q?Citt=C3=A0?=`. Two of them with only a space between belong together, because a long
    /// one is cut wherever the line ends.
    static func decodingWords(_ text: String) -> String {
        var decoded = ""
        var pending: (charset: String, bytes: Data)?
        var rest = Substring(text)
        func finish() {
            if let word = pending { decoded += string(word.bytes, charset: word.charset) }
            pending = nil
        }
        while let start = rest.range(of: "=?") {
            guard let word = EncodedWord(rest[start.lowerBound...]) else {
                finish()
                decoded += rest[..<start.upperBound]
                rest = rest[start.upperBound...]
                continue
            }
            let between = rest[..<start.lowerBound]
            if pending == nil || !between.allSatisfy(\.isWhitespace) {
                finish()
                decoded += between
            }
            if let open = pending, open.charset == word.charset {
                pending?.bytes.append(word.bytes)
            } else {
                finish()
                pending = (word.charset, word.bytes)
            }
            rest = word.rest
        }
        finish()
        return decoded + rest
    }

    private struct EncodedWord {
        let charset: String
        let bytes: Data
        let rest: Substring

        init?(_ text: Substring) {
            let fields = text.dropFirst(2).split(separator: "?", maxSplits: 2, omittingEmptySubsequences: false)
            guard fields.count == 3, let end = fields[2].range(of: "?="), !fields[0].isEmpty else { return nil }
            let written = fields[2][..<end.lowerBound]
            switch fields[1].lowercased() {
            case "b":
                guard let bytes = Data(base64Encoded: String(written), options: .ignoreUnknownCharacters) else { return nil }
                self.bytes = bytes
            case "q":
                bytes = decodingHexadecimal(Data(written.replacingOccurrences(of: "_", with: " ").utf8), after: UInt8(ascii: "="))
            default:
                return nil
            }
            charset = fields[0].prefix { $0 != "*" }.lowercased()
            rest = fields[2][end.upperBound...]
        }
    }

    /// Plain text with the line breaks of its writer. In a flowed text a space at the end of a line says that the
    /// break was only made to fit the line.
    static func unwrapped(_ text: String, isFlowed: Bool) -> String {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)
        guard isFlowed else { return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) }
        var joined = ""
        for line in lines {
            joined += line
            if !line.hasSuffix(" ") || line == "-- " { joined += "\n" }
        }
        return joined.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The words of a web page, one line for each block of it.
    static func words(ofHTML html: String) -> String {
        var words = ""
        var rest = Substring(html)
        var hidden: String?
        while let open = rest.firstIndex(of: "<") {
            if hidden == nil { words += collapsed(rest[..<open]) }
            rest = rest[open...]
            if rest.hasPrefix("<!--") {
                rest = rest.range(of: "-->").map { rest[$0.upperBound...] } ?? ""
                continue
            }
            guard let close = rest.firstIndex(of: ">") else { break }
            let tag = rest[rest.index(after: open)..<close]
            rest = rest[rest.index(after: close)...]
            let name = tag.drop { $0 == "/" }.prefix { $0.isLetter || $0.isNumber }.lowercased()
            if let inside = hidden {
                if tag.hasPrefix("/"), name == inside { hidden = nil }
            } else if ["style", "script", "head", "title"].contains(name), !tag.hasPrefix("/") {
                hidden = name
            } else if name == "li", !tag.hasPrefix("/") {
                words += "\n• "
            } else if ["td", "th"].contains(name), tag.hasPrefix("/") {
                words += " "
            } else if ["br", "p", "div", "tr", "table", "ul", "ol", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "hr"].contains(name) {
                words += name == "p" || name.hasPrefix("h") ? "\n\n" : "\n"
            }
        }
        if hidden == nil { words += collapsed(rest) }
        return tidied(decodingEntities(words))
    }

    /// Line breaks and runs of spaces in the source of a page are one space on the page.
    private static func collapsed(_ text: Substring) -> String {
        text.replacingOccurrences(of: "[ \\t\\r\\n]+", with: " ", options: .regularExpression)
    }

    /// No spaces at the ends of lines, and never more than one empty line in a row.
    private static func tidied(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .joined(separator: "\n")
            .replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let entities: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "euro": "€", "pound": "£", "copy": "©", "reg": "®",
        "hellip": "…", "ndash": "–", "mdash": "—", "lsquo": "‘", "rsquo": "’", "sbquo": "‚", "ldquo": "“", "rdquo": "”", "bdquo": "„",
        "laquo": "«", "raquo": "»", "bull": "•", "middot": "·", "deg": "°", "ordf": "ª", "ordm": "º", "szlig": "ß", "zwnj": "", "shy": "",
        "agrave": "à", "egrave": "è", "igrave": "ì", "ograve": "ò", "ugrave": "ù", "Agrave": "À", "Egrave": "È", "Igrave": "Ì", "Ograve": "Ò", "Ugrave": "Ù",
        "aacute": "á", "eacute": "é", "iacute": "í", "oacute": "ó", "uacute": "ú", "Aacute": "Á", "Eacute": "É", "Iacute": "Í", "Oacute": "Ó", "Uacute": "Ú",
        "acirc": "â", "ecirc": "ê", "icirc": "î", "ocirc": "ô", "ucirc": "û", "auml": "ä", "euml": "ë", "iuml": "ï", "ouml": "ö", "uuml": "ü",
        "Auml": "Ä", "Ouml": "Ö", "Uuml": "Ü", "ntilde": "ñ", "Ntilde": "Ñ", "ccedil": "ç", "Ccedil": "Ç", "atilde": "ã", "otilde": "õ",
        "aring": "å", "Aring": "Å", "aelig": "æ", "AElig": "Æ", "oslash": "ø", "Oslash": "Ø",
    ]

    /// `&agrave;`, `&#224;` and `&#xE0;` are all an à. What is no such code stays as it is.
    private static func decodingEntities(_ text: String) -> String {
        var decoded = ""
        var rest = Substring(text)
        while let start = rest.firstIndex(of: "&") {
            decoded += rest[..<start]
            rest = rest[start...]
            guard let end = rest.prefix(12).firstIndex(of: ";"), let value = character(named: rest[rest.index(after: start)..<end]) else {
                decoded += "&"
                rest = rest.dropFirst()
                continue
            }
            decoded += value
            rest = rest[rest.index(after: end)...]
        }
        return decoded + rest
    }

    private static func character(named name: Substring) -> String? {
        guard name.hasPrefix("#") else { return entities[String(name)] }
        let digits = name.dropFirst()
        let code = digits.lowercased().hasPrefix("x") ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
        return code.flatMap(UnicodeScalar.init).map { String(Character($0)) }
    }
}
