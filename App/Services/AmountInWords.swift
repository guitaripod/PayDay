import Foundation
import PayDayCore

/// A sum written out, where a receipt or a quote is expected to spell it: "mil e quinhentos reais" on a Brazilian
/// receipt, "일금 백오십만원정" on a Korean quote.
enum AmountInWords {
    static func text(_ money: Money, on type: DocumentType) -> String? {
        guard !money.isNegative else { return nil }
        switch (money.currency.code, type) {
        case ("BRL", .receipt): return reais(money.minorUnits)
        case ("KRW", .estimate), ("KRW", .receipt):
            return spelled(money.minorUnits, in: "ko_KR").map { "일금 \($0.filter { !$0.isWhitespace })원정" }
        default: return nil
        }
    }

    private static func reais(_ centavos: Int) -> String? {
        let whole = centavos / 100, rest = centavos % 100
        guard let wholeWords = spelled(whole, in: "pt_BR"), let restWords = spelled(rest, in: "pt_BR") else { return nil }
        let millions = whole >= 1_000_000 && whole % 1_000_000 == 0
        let reais = "\(wholeWords) \(millions ? "de reais" : whole == 1 ? "real" : "reais")"
        let centavoWords = "\(restWords) \(rest == 1 ? "centavo" : "centavos")"
        if rest == 0 { return reais }
        return whole == 0 ? centavoWords : "\(reais) e \(centavoWords)"
    }

    private static func spelled(_ number: Int, in locale: String) -> String? {
        let formatter = NumberFormatter()
        formatter.numberStyle = .spellOut
        formatter.locale = Locale(identifier: locale)
        return formatter.string(from: number as NSNumber)
    }
}
