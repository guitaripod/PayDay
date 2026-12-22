import Foundation

/// International bank account numbers: the form on the wire, the form a person reads, and the checksum that catches a
/// mistyped or damaged one.
public enum IBAN {
    public static func normalized(_ text: String) -> String {
        text.filter { !$0.isWhitespace }.uppercased()
    }

    /// Groups of four, as banks print it.
    public static func grouped(_ text: String) -> String {
        let characters = Array(normalized(text))
        return stride(from: 0, to: characters.count, by: 4)
            .map { String(characters[$0..<min($0 + 4, characters.count)]) }
            .joined(separator: " ")
    }

    /// ISO 13616: two letters, two check digits from 02 to 98, the length of the country, and a remainder of 1 when the
    /// whole is divided by 97. A country the registry gained later is only held to the length every IBAN has.
    public static func isValid(_ text: String) -> Bool {
        let iban = Array(normalized(text).utf8)
        guard (15...34).contains(iban.count), iban.prefix(2).allSatisfy(isLetter), iban[2...3].allSatisfy(isDigit),
              iban.allSatisfy({ isLetter($0) || isDigit($0) }) else { return false }
        let country = String(decoding: iban.prefix(2), as: UTF8.self)
        guard lengths[country, default: iban.count] == iban.count,
              (2...98).contains(Int(iban[2] - 48) * 10 + Int(iban[3] - 48)) else { return false }
        let remainder = (iban[4...] + iban[..<4]).reduce(0) { remainder, byte in
            isDigit(byte) ? (remainder * 10 + Int(byte) - 48) % 97 : (remainder * 100 + Int(byte) - 55) % 97
        }
        return remainder == 1
    }

    /// Every valid IBAN of a known country written in `text`, with or without the spaces between its groups. Used on the
    /// page of a PDF, where the account a person reads should be the one the invoice data names.
    public static func found(in text: String) -> [String] {
        let characters = Array(text.uppercased())
        var found: [String] = []
        for start in characters.indices where startsIBAN(characters, at: start) {
            guard let length = lengths[String(characters[start...start + 1])] else { continue }
            var candidate = ""
            for character in characters[start...] where candidate.count < length {
                if character == " " || character == "\u{00A0}" { continue }
                guard character.isASCII, character.isLetter || character.isNumber else { break }
                candidate.append(character)
            }
            if isValid(candidate), !found.contains(candidate) { found.append(candidate) }
        }
        return found
    }

    /// Whether `iban` stands anywhere in `text`, even where a narrow column broke it over two lines.
    public static func isWritten(_ iban: String, in text: String) -> Bool {
        let iban = normalized(iban)
        return !iban.isEmpty && normalized(text).contains(iban)
    }

    /// Whether banks in `countryCode` number their accounts this way.
    public static func isUsed(in countryCode: String) -> Bool {
        lengths[countryCode.uppercased()] != nil
    }

    /// How long an IBAN is in each country of SWIFT's registry.
    private static let lengths: [String: Int] = [
        "AD": 24, "AE": 23, "AL": 28, "AT": 20, "AZ": 28, "BA": 20, "BE": 16, "BG": 22, "BH": 22, "BI": 27, "BR": 29,
        "BY": 28, "CH": 21, "CR": 22, "CY": 28, "CZ": 24, "DE": 22, "DJ": 27, "DK": 18, "DO": 28, "EE": 20, "EG": 29,
        "ES": 24, "FI": 18, "FK": 18, "FO": 18, "FR": 27, "GB": 22, "GE": 22, "GI": 23, "GL": 18, "GR": 27, "GT": 28,
        "HN": 28, "HR": 21, "HU": 28, "IE": 22, "IL": 23, "IQ": 23, "IS": 26, "IT": 27, "JO": 30, "KW": 30, "KZ": 20,
        "LB": 28, "LC": 32, "LI": 21, "LT": 20, "LU": 20, "LV": 21, "LY": 25, "MC": 27, "MD": 24, "ME": 22, "MK": 19,
        "MN": 20, "MR": 27, "MT": 31, "MU": 30, "NI": 28, "NL": 18, "NO": 15, "OM": 23, "PK": 24, "PL": 28, "PS": 29,
        "PT": 25, "QA": 29, "RO": 24, "RS": 22, "RU": 33, "SA": 24, "SC": 31, "SD": 18, "SE": 24, "SI": 19, "SK": 24,
        "SM": 27, "SO": 23, "ST": 25, "SV": 28, "TL": 23, "TN": 24, "TR": 26, "UA": 29, "VA": 22, "VG": 24, "XK": 20,
        "YE": 30,
    ]

    /// Two letters and two digits that do not continue a longer word.
    private static func startsIBAN(_ characters: [Character], at start: Int) -> Bool {
        guard start + 14 < characters.count else { return false }
        if start > 0, characters[start - 1].isLetter || characters[start - 1].isNumber { return false }
        return characters[start].isASCII && characters[start].isLetter
            && characters[start + 1].isASCII && characters[start + 1].isLetter
            && characters[start + 2].isASCII && characters[start + 2].isNumber
            && characters[start + 3].isASCII && characters[start + 3].isNumber
    }

    private static func isLetter(_ byte: UInt8) -> Bool { (65...90).contains(byte) }
    private static func isDigit(_ byte: UInt8) -> Bool { (48...57).contains(byte) }
}
