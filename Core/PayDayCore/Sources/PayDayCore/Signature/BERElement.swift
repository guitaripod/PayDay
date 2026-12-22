import Foundation

/// One element of a file in ASN.1's BER encoding, the one signatures and certificates are written in: what it is, and
/// where its content stands in the file.
///
/// Signing programs write large files in pieces of open length, so where an element ends may only show by reading what
/// is in it. All of it is bounded: a length that reaches past the file, or nesting no signature has, ends the reading.
struct BERElement: Sendable {
    enum Tag {
        static let integer: UInt8 = 0x02
        static let bitString: UInt8 = 0x03
        static let octetString: UInt8 = 0x04
        static let objectIdentifier: UInt8 = 0x06
        static let utcTime: UInt8 = 0x17
        static let generalizedTime: UInt8 = 0x18
        static let sequence: UInt8 = 0x30
        static let set: UInt8 = 0x31

        /// The tag a structure gives its optional parts, `[0]`, `[1]` and so on.
        static func context(_ number: UInt8) -> UInt8 { 0xA0 | number }
        static func primitiveContext(_ number: UInt8) -> UInt8 { 0x80 | number }
    }

    private static let maximumDepth = 32

    let tag: UInt8
    let content: Range<Int>
    /// The element with its tag and length, as it stands in the file.
    let whole: Range<Int>
    private let file: [UInt8]

    init(_ file: [UInt8]) throws(SignedFile.Failure) {
        try self.init(file, at: 0, before: file.count)
    }

    private init(_ file: [UInt8], at start: Int, before limit: Int, depth: Int = 0) throws(SignedFile.Failure) {
        guard depth <= Self.maximumDepth, start + 2 <= limit, file[start] & 0x1F != 0x1F else { throw .damaged }
        self.file = file
        tag = file[start]
        let length = file[start + 1]
        guard length != 0x80 else {
            let end = try Self.end(ofOpenElementIn: file, from: start + 2, before: limit, depth: depth)
            content = (start + 2)..<end
            whole = start..<(end + 2)
            return
        }
        var position = start + 2
        var count = Int(length)
        if length > 0x80 {
            let digits = Int(length & 0x7F)
            guard digits <= 5, position + digits <= limit else { throw .damaged }
            count = file[position..<(position + digits)].reduce(0) { $0 << 8 | Int($1) }
            position += digits
        }
        guard count <= limit - position else { throw .damaged }
        content = position..<(position + count)
        whole = start..<content.upperBound
    }

    /// Where the two zero bytes stand that close an element of open length.
    private static func end(
        ofOpenElementIn file: [UInt8], from start: Int, before limit: Int, depth: Int
    ) throws(SignedFile.Failure) -> Int {
        var position = start
        while position + 2 <= limit {
            if file[position] == 0, file[position + 1] == 0 { return position }
            position = try BERElement(file, at: position, before: limit, depth: depth + 1).whole.upperBound
        }
        throw .damaged
    }

    var isConstructed: Bool { tag & 0x20 != 0 }

    func children() throws(SignedFile.Failure) -> [BERElement] {
        guard isConstructed else { throw .damaged }
        var found: [BERElement] = []
        var position = content.lowerBound
        while position < content.upperBound {
            let child = try BERElement(file, at: position, before: content.upperBound)
            found.append(child)
            position = child.whole.upperBound
        }
        return found
    }

    /// The bytes this element holds. A long string of bytes may be split into parts, which are put together again.
    func octets() throws(SignedFile.Failure) -> [UInt8] {
        guard isConstructed else { return Array(file[content]) }
        var joined: [UInt8] = []
        joined.reserveCapacity(content.count)
        for part in try children() { joined += try part.octets() }
        return joined
    }

    /// The element as it stands in the file, tag and length included.
    var encoded: [UInt8] { Array(file[whole]) }

    /// An object identifier as the standards write it, such as `1.2.840.113549.1.7.2`.
    var objectIdentifier: String? {
        guard tag == Tag.objectIdentifier, let first = file[content].first, content.count <= 64 else { return nil }
        var numbers = [Int(min(first / 40, 2)), Int(first) - 40 * Int(min(first / 40, 2))]
        var value = 0
        for byte in file[content].dropFirst() {
            guard value < 1 << 48 else { return nil }
            value = value << 7 | Int(byte & 0x7F)
            guard byte & 0x80 == 0 else { continue }
            numbers.append(value)
            value = 0
        }
        return numbers.map(String.init).joined(separator: ".")
    }

    /// Text in any of the alphabets certificates use.
    var text: String? {
        let bytes = file[content]
        switch tag {
        case 0x0C, 0x12, 0x13, 0x16, 0x1A: return String(bytes: bytes, encoding: .utf8) ?? String(bytes: bytes, encoding: .isoLatin1)
        case 0x14: return String(bytes: bytes, encoding: .isoLatin1)
        case 0x1E: return String(bytes: bytes, encoding: .utf16BigEndian)
        case 0x1C: return String(bytes: bytes, encoding: .utf32BigEndian)
        default: return nil
        }
    }

    /// A moment as `270115120000Z` or `20270115120000Z`, or either with a zone instead of the Z.
    var date: Date? {
        guard tag == Tag.utcTime || tag == Tag.generalizedTime, content.count <= 32,
              let text = String(bytes: file[content], encoding: .ascii)
        else { return nil }
        let yearDigits = tag == Tag.utcTime ? 2 : 4
        let digits = text.prefix { $0.isNumber }.compactMap(\.wholeNumberValue)
        guard digits.count >= yearDigits + 8 else { return nil }
        func number(at start: Int, _ count: Int = 2) -> Int { digits.dropFirst(start).prefix(count).reduce(0) { $0 * 10 + $1 } }
        var year = number(at: 0, yearDigits)
        if yearDigits == 2 { year += year < 50 ? 2000 : 1900 }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Self.zone(at: text.drop { $0.isNumber || $0 == "." || $0 == "," }) ?? .gmt
        return calendar.date(from: DateComponents(
            year: year, month: number(at: yearDigits), day: number(at: yearDigits + 2),
            hour: number(at: yearDigits + 4), minute: number(at: yearDigits + 6), second: number(at: yearDigits + 8)))
    }

    /// `+0100` and the like behind a moment; nothing for Z.
    private static func zone(at text: Substring) -> TimeZone? {
        let digits = text.dropFirst().compactMap(\.wholeNumberValue)
        guard let sign = text.first, sign == "+" || sign == "-", digits.count == 4 else { return nil }
        let seconds = (digits[0] * 10 + digits[1]) * 3600 + (digits[2] * 10 + digits[3]) * 60
        return TimeZone(secondsFromGMT: sign == "-" ? -seconds : seconds)
    }
}
