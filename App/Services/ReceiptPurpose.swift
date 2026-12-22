import Foundation

/// What a receipt says the money was for, in the words receipts use: "Referente a: Pintura" on a Brazilian one,
/// "但し、浴室リフォーム代として" on a Japanese one.
enum ReceiptPurpose {
    static func text(_ subject: String, in bundle: Bundle = .main) -> String {
        let subject = subject.trimmed
        guard !subject.isEmpty else { return "" }
        return namesPrice(subject)
            ? String(localized: "receipt.purpose.price", defaultValue: "For: \(subject)", bundle: bundle,
                     comment: "Line on a receipt: what the money was for. Japanese needs it in two forms; here the text already ends with a word for a price, like お品代")
            : String(localized: "receipt.purpose", defaultValue: "For: \(subject)", bundle: bundle,
                     comment: "Line on a receipt: what the money was for, e.g. For: Bathroom renovation. In Japanese 代 follows the text")
    }

    /// Whether the text already ends with a Japanese word for a price or a fee, after which another 代 would be one too many.
    private static func namesPrice(_ subject: String) -> Bool {
        ["代", "代金", "料", "料金", "費", "費用", "金", "分", "として"].contains(where: subject.hasSuffix)
    }
}
