import Foundation

/// Something about a received invoice worth a look before it is paid.
public enum ReceivedInvoiceFinding: Sendable, Equatable, Hashable {
    /// The lines add up to another amount than the invoice states.
    case linesDoNotAddUp(stated: Money, expected: Money)
    /// The discounts and charges do not lead from the lines to the net amount.
    case netDoesNotAddUp(stated: Money, expected: Money)
    /// One rate's VAT is not that percentage of its base.
    case vatDoesNotAddUp(rate: Decimal, stated: Money, expected: Money)
    /// Net and VAT do not make the total.
    case totalDoesNotAddUp(stated: Money, expected: Money)
    /// What is due does not follow from the total and what was paid already.
    case amountDueDoesNotAddUp(stated: Money, expected: Money)
    /// The IBAN fails its own checksum.
    case invalidIBAN(String)
    /// The page of the PDF names another account than the invoice data.
    case otherIBANOnPage(String)
    /// This seller's earlier invoice named another account.
    case changedIBAN(previous: String)
    /// This seller's invoice with this number was opened before, with other contents.
    case numberSeenBefore
    /// German tax offices do not take this file as an e-invoice.
    case notAnEInvoiceInGermany
}

extension ReceivedInvoice {
    /// What the invoice's own data contradicts. Empty for an invoice whose numbers agree, which is nearly every one.
    public var findings: [ReceivedInvoiceFinding] {
        arithmeticFindings + accountFindings + formatFindings
    }

    /// Whether the file states enough amounts for ``findings`` to have compared them.
    public var hasComparableTotals: Bool {
        totals.net != nil && totals.tax != nil && totals.gross != nil
    }

    /// Every sum is compared with room for the rounding of its parts, because programs round per line or per total and
    /// a cent of difference is not worth a person's worry. What is due is left alone where nothing is asked for, and in
    /// the MINIMUM profile, which has no place for what was paid already.
    private var arithmeticFindings: [ReceivedInvoiceFinding] {
        var findings: [ReceivedInvoiceFinding] = []
        let counted = lines.filter(\.isCounted)
        if let stated = totals.lines, !counted.isEmpty, counted.allSatisfy({ $0.total != nil }) {
            let expected = sum(counted.map(\.total))
            if differs(stated, expected, parts: counted.count) { findings.append(.linesDoNotAddUp(stated: stated, expected: expected)) }
        }
        if let stated = totals.net, let lines = totals.lines {
            let expected = sum([lines, totals.charges]) - sum([totals.allowances])
            if differs(stated, expected) { findings.append(.netDoesNotAddUp(stated: stated, expected: expected)) }
        }
        for tax in taxes {
            guard let rate = tax.rate, let base = tax.base, let stated = tax.amount else { continue }
            let expected = Money(rounding: base.amount * rate / 100, in: currency)
            if differs(stated, expected, parts: counted.count) {
                findings.append(.vatDoesNotAddUp(rate: rate, stated: stated, expected: expected))
            }
        }
        if let stated = totals.gross, let net = totals.net, let tax = totals.tax, differs(stated, sum([net, tax])) {
            findings.append(.totalDoesNotAddUp(stated: stated, expected: sum([net, tax])))
        }
        if let stated = totals.payable, !stated.isZero, let gross = totals.gross, format != .zugferd(.minimum) {
            let expected = sum([gross, totals.rounding, totals.thirdParty]) - sum([totals.prepaid])
            if differs(stated, expected) { findings.append(.amountDueDoesNotAddUp(stated: stated, expected: expected)) }
        }
        return findings
    }

    private var accountFindings: [ReceivedInvoiceFinding] {
        guard let iban = transfer?.iban, looksLikeIBAN(iban), !IBAN.isValid(iban) else { return [] }
        return [.invalidIBAN(iban)]
    }

    private var formatFindings: [ReceivedInvoiceFinding] {
        let isGerman = seller.countryCode == "DE" && buyer.countryCode == "DE"
        return isGerman && !format.countsAsEInvoiceInGermany ? [.notAnEInvoiceInGermany] : []
    }

    /// A payee outside the IBAN countries is named by a plain account number, which has no checksum to fail.
    private func looksLikeIBAN(_ account: String) -> Bool {
        account.prefix(2).allSatisfy(\.isLetter) && account.dropFirst(2).prefix(2).allSatisfy(\.isNumber)
    }

    private func sum(_ amounts: [Money?]) -> Money {
        Money(rounding: amounts.compactMap { $0?.amount }.reduce(0, +), in: currency)
    }

    private func differs(_ stated: Money, _ expected: Money, parts: Int = 1) -> Bool {
        abs(stated.minorUnits - expected.minorUnits) > max(2, parts)
    }
}
