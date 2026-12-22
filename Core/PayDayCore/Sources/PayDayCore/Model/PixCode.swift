import Foundation

/// The payload of a Pix QR code (BR Code), which every Brazilian banking app reads to fill in a payment: EMV fields of
/// a tag, a two-digit length and a value, laid out as the central bank's manual asks and closed by a checksum.
public enum PixCode {
    /// The text to encode for paying `invoice`, or nil when it is not a Brazilian Pix payment: another currency, no
    /// usable key, or nothing due.
    public static func payload(for invoice: Invoice) -> String? {
        let due = invoice.totals().summary.payableAmount
        guard invoice.type == .invoice, invoice.currency.code == "BRL", due.minorUnits > 0 else { return nil }
        let means = invoice.paymentMeans
        return payload(
            key: means.pixKey, name: means.accountName.trimmed.isEmpty ? invoice.seller.legalName : means.accountName,
            city: invoice.seller.address.city, amount: due.canonicalString, reference: invoice.number)
    }

    static func payload(key: String, name: String, city: String, amount: String?, reference: String) -> String? {
        guard let key = registeredKey(key) else { return nil }
        let receiver = plain(name, limit: 25)
        guard !receiver.isEmpty else { return nil }
        let town = plain(city, limit: 15)
        let transaction = String(reference.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(25))
        let fields = [
            field("00", "01"),
            field("26", field("00", "br.gov.bcb.pix") + field("01", key)),
            field("52", "0000"),
            field("53", "986"),
            amount.map { field("54", $0) } ?? "",
            field("58", "BR"),
            field("59", receiver),
            field("60", town.isEmpty ? "BRASIL" : town),
            field("62", field("05", transaction.isEmpty ? "***" : transaction)),
        ]
        let unsigned = fields.joined() + "6304"
        return unsigned + checksum(unsigned)
    }

    /// A key in the form the central bank keeps it, or nil when `text` is none: an e-mail or random key in lowercase, a
    /// CPF or CNPJ without its punctuation, and a phone number with the country code people leave out. Eleven digits
    /// are a CPF when their check digits say so and a mobile number otherwise.
    public static func registeredKey(_ text: String) -> String? {
        let key = text.filter { !$0.isWhitespace }
        if key.contains("@") {
            let sides = key.split(separator: "@", omittingEmptySubsequences: false)
            return sides.count == 2 && !sides[0].isEmpty && sides[1].contains(".") && key.count <= 77 ? key.lowercased() : nil
        }
        if UUID(uuidString: key) != nil { return key.lowercased() }
        let bare = key.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.uppercased()
        let digits = bare.filter(\.isNumber)
        if key.hasPrefix("+") { return (11...15).contains(digits.count) ? "+" + digits : nil }
        if bare.count == 14 { return bare }
        guard bare == digits else { return nil }
        switch digits.count {
        case 11 where !key.contains("(") && isCPF(digits): return digits
        case 10, 11: return "+55" + digits
        case 12, 13: return digits.hasPrefix("55") ? "+" + digits : nil
        default: return nil
        }
    }

    /// Whether the last two of eleven digits are the check digits of the first nine.
    static func isCPF(_ digits: String) -> Bool {
        let values = digits.compactMap(\.wholeNumberValue)
        guard values.count == 11, Set(values).count > 1 else { return false }
        return (9...10).allSatisfy { length in
            let sum = zip(values.prefix(length), stride(from: length + 1, through: 2, by: -1)).reduce(0) { $0 + $1.0 * $1.1 }
            return sum * 10 % 11 % 10 == values[length]
        }
    }

    private static func field(_ tag: String, _ value: String) -> String {
        tag + (value.count < 10 ? "0" : "") + String(value.count) + value
    }

    /// Letters without their accents, cut to `limit`: the lengths count characters, and some banks refuse anything
    /// beyond ASCII.
    private static func plain(_ text: String, limit: Int) -> String {
        let folded = text.folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX"))
        let ascii = folded.filter { $0.isASCII && !$0.isNewline }
        return String(ascii.trimmed.prefix(limit)).trimmed
    }

    /// CRC-16 with polynomial 0x1021 and initial value 0xFFFF, as four hexadecimal digits.
    private static func checksum(_ text: String) -> String {
        let crc = text.utf8.reduce(UInt16(0xFFFF)) { crc, byte in
            (0..<8).reduce(crc ^ UInt16(byte) << 8) { value, _ in
                value & 0x8000 == 0 ? value << 1 : value << 1 ^ 0x1021
            }
        }
        let hexadecimal = String(crc, radix: 16, uppercase: true)
        return String(repeating: "0", count: 4 - hexadecimal.count) + hexadecimal
    }
}
