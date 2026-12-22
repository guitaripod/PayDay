import Foundation

/// The payload of a GiroCode, the QR code European banking apps read to fill in a SEPA transfer (EPC069-12).
public enum GiroCode {
    /// The text to encode for paying `invoice`, or nil when it cannot be paid by a SEPA transfer: another currency,
    /// no valid IBAN, nothing due, or an amount beyond what the standard allows.
    public static func payload(for invoice: ReceivedInvoice) -> String? {
        guard invoice.isPayable, let transfer = invoice.transfer, let amount = invoice.totals.payable else { return nil }
        let payee = [transfer.accountName, invoice.payee.displayName, invoice.seller.displayName].first { !$0.isEmpty }
        return payload(
            name: payee ?? "", iban: transfer.iban, bic: transfer.bic, amount: amount,
            reference: transfer.reference.isEmpty ? invoice.number : transfer.reference)
    }

    /// The text to encode beside the account number on an invoice of one's own, or nil when it cannot be paid by a SEPA
    /// transfer.
    public static func payload(for invoice: Invoice) -> String? {
        guard invoice.type == .invoice else { return nil }
        let means = invoice.paymentMeans
        return payload(
            name: means.accountName.trimmed.isEmpty ? invoice.seller.legalName : means.accountName,
            iban: means.iban, bic: means.bic, amount: invoice.totals().summary.payableAmount,
            reference: means.remittanceReference.trimmed.isEmpty ? invoice.number : means.remittanceReference)
    }

    static func payload(name: String, iban: String, bic: String, amount: Money, reference: String) -> String? {
        let payee = singleLine(name, limit: 70)
        guard amount.currency == .eur, (1...99_999_999_999).contains(amount.minorUnits), IBAN.isValid(iban), !payee.isEmpty
        else { return nil }
        let normalizedBIC = bic.filter { !$0.isWhitespace }.uppercased()
        let isStructured = isCreditorReference(reference)
        let fields = [
            "BCD", "002", "1", "SCT",
            [8, 11].contains(normalizedBIC.count) ? normalizedBIC : "",
            payee, IBAN.normalized(iban), "EUR" + amount.canonicalString, "",
            isStructured ? IBAN.normalized(reference) : "",
            isStructured ? "" : singleLine(reference, limit: 140),
        ]
        return fields.joined(separator: "\n").trimmed
    }

    /// ISO 11649: `RF`, two check digits and up to 21 characters, checked like an IBAN.
    private static func isCreditorReference(_ text: String) -> Bool {
        let reference = IBAN.normalized(text)
        guard reference.hasPrefix("RF"), (5...25).contains(reference.count) else { return false }
        let padded = reference.prefix(4) + String(repeating: "0", count: max(0, 15 - reference.count)) + reference.dropFirst(4)
        return IBAN.isValid(String(padded))
    }

    private static func singleLine(_ text: String, limit: Int) -> String {
        String(text.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(limit))
    }
}
