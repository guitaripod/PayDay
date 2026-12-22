import Foundation
import PayDayCore

/// The sums of a received invoice from its items down to what is due, in the order they follow from each other. The
/// screen and the readable PDF both list these rows, so both say the same.
struct ReceivedTotals: Equatable {
    struct Row: Equatable {
        let name: String
        let amount: Money
    }

    let rows: [Row]
    let result: Row?

    init(_ invoice: ReceivedInvoice) {
        let totals = invoice.totals
        guard let due = totals.payable ?? totals.gross else {
            (rows, result) = ([], nil)
            return
        }
        let gross = totals.gross ?? due
        rows = Self.toTotal(invoice) + Self.fromTotal(invoice, gross: gross, due: due)
        result = Row(name: gross == due ? Self.totalName : Self.dueName, amount: due)
    }

    /// From the items over the net amount and the taxes to the total. The items are only worth a row of their own when
    /// something is added to them or taken off.
    private static func toTotal(_ invoice: ReceivedInvoice) -> [Row] {
        let totals = invoice.totals
        let beforeTax = invoice.adjustments.filter { $0.step == .net }.map(row)
        let items = beforeTax.isEmpty ? nil : totals.lines.map { Row(name: itemsName, amount: $0) }
        let net = totals.net.map { Row(name: String(localized: "Net", comment: "Sum of a received invoice before VAT"), amount: $0) }
        let taxes = invoice.taxes.compactMap { tax in tax.amount.map { Row(name: ReceivedText.tax(tax), amount: $0) } }
        let duty = totals.isStampDutyCounted ? totals.stampDuty.map {
            Row(name: String(localized: "Stamp duty", comment: "Tax on an Italian invoice (imposta di bollo), a row in the sums of a received invoice"), amount: $0)
        } : nil
        return [items].compactMap(\.self) + beforeTax + [net].compactMap(\.self) + taxes
            + invoice.adjustments.filter { $0.step == .gross }.map(row) + [duty].compactMap(\.self)
    }

    /// From the total to what is due, for an invoice that asks for more or less than its total.
    private static func fromTotal(_ invoice: ReceivedInvoice, gross: Money, due: Money) -> [Row] {
        guard gross != due else { return [] }
        let totals = invoice.totals
        let total = Row(
            name: String(localized: "Total with VAT", comment: "Sum of a received invoice including VAT, before subtracting what was paid"), amount: gross)
        let changes: [(String, Money?)] = [
            (String(localized: "Already paid", comment: "Amount of a received invoice that was paid before"), totals.prepaid.map { -$0 }),
            (String(localized: "Tax you withhold", comment: "Income tax the buyer keeps back from a received invoice and pays to the tax office (Italian ritenuta d'acconto, Mexican retenciones)"),
             totals.withheld.map { -$0 }),
            (String(localized: "VAT you pay to the tax office", comment: "VAT the buyer of a received invoice pays to the tax office itself (Italian split payment)"),
             totals.vatPaidByBuyer.map { -$0 }),
        ]
        let rounding = (String(localized: "Rounding", comment: "Rounding difference on a received invoice"), totals.rounding)
        return [total] + rows(changes) + settlements(invoice) + rows([rounding])
    }

    /// What is added to the amount due or taken off it for other reasons: each with the sender's own words when they
    /// explain the whole difference, and as one sum when they do not.
    private static func settlements(_ invoice: ReceivedInvoice) -> [Row] {
        let named = invoice.adjustments.filter { $0.step == .payable }.map(row)
        let sum = named.reduce(Money.zero(invoice.currency)) { $0 + $1.amount }
        guard let stated = invoice.totals.thirdParty, stated != sum else { return named }
        return rows([(String(localized: "Other amounts", comment: "Sums on a received invoice that are not part of its total, such as fees passed on for someone else"), stated)])
    }

    private static func rows(_ values: [(String, Money?)]) -> [Row] {
        values.compactMap { value in value.1.flatMap { $0.isZero ? nil : Row(name: value.0, amount: $0) } }
    }

    private static func row(_ adjustment: ReceivedInvoice.Adjustment) -> Row {
        Row(name: ReceivedText.adjustment(adjustment), amount: adjustment.isCharge ? adjustment.amount : -adjustment.amount)
    }

    private static var itemsName: String { String(localized: "Items", comment: "Title over the lines of a received invoice") }
    private static var totalName: String { String(localized: "Total", comment: "Title over the sums of a received invoice") }
    private static var dueName: String { String(localized: "Amount due", comment: "Caption over the amount a person has to pay for a received invoice") }
}
