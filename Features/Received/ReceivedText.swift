import Foundation
import PayDayCore

/// Everything a received e-invoice says to a person, in the interface language: the screen and the readable PDF take
/// their words from here, so both say the same.
enum ReceivedText {
    static var openTitle: String { String(localized: "Open File", comment: "Button that picks a file to read: an e-invoice, a signed file, any XML or PDF") }

    static var exampleTitle: String { String(localized: "See an Example", comment: "Button that shows a made-up received e-invoice") }

    static var markPaid: String {
        String(localized: "received.markPaid", defaultValue: "Mark Paid", comment: "Button on an invoice the person received: they have paid it")
    }

    static var markUnpaid: String {
        String(localized: "Not Paid Yet", comment: "Button that takes back marking a received invoice as paid")
    }

    static var shareUnsigned: String {
        String(localized: "Share Without Signature", comment: "Shares what is inside a digitally signed file, so any app can open it")
    }

    static var shareOriginal: String {
        String(localized: "Share Original File", comment: "Shares a received e-invoice exactly as it arrived")
    }

    static func kind(_ kind: ReceivedInvoice.Kind) -> String {
        switch kind {
        case .invoice: return String(localized: "received.kind.invoice", defaultValue: "Invoice", comment: "Kind of a received document: a sales invoice")
        case .creditNote: return Localized.name(DocumentType.creditNote)
        case .debitNote: return String(localized: "received.kind.debitNote", defaultValue: "Debit Note", comment: "Kind of a received document: it asks for more money for an earlier invoice (Italian nota di debito)")
        case .receipt: return String(localized: "received.kind.receipt", defaultValue: "Receipt", comment: "Kind of a received document that asks for no money: the receipt of a payment or a pay slip")
        case .correction: return String(localized: "received.kind.correction", defaultValue: "Corrected invoice", comment: "Kind of a received document: an invoice that corrects an earlier one")
        case .partial: return String(localized: "received.kind.partial", defaultValue: "Partial invoice", comment: "Kind of a received document: an invoice for part of the work (Abschlagsrechnung)")
        case .prepayment: return String(localized: "received.kind.prepayment", defaultValue: "Prepayment invoice", comment: "Kind of a received document: an invoice to pay in advance")
        case .selfBilled: return String(localized: "received.kind.selfBilled", defaultValue: "Self-billed invoice", comment: "Kind of a received document: an invoice the buyer wrote for the seller")
        }
    }

    /// The caption over the big amount: what the person has to do about it.
    static func amountCaption(_ invoice: ReceivedInvoice, isPaid: Bool) -> String {
        if invoice.isRefund { return String(localized: "You get back", comment: "Caption over the amount of a credit note a person received") }
        if invoice.kind == .receipt { return String(localized: "Total", comment: "Title over the sums of a received invoice") }
        if isPaid || invoice.statesPaid { return String(localized: "Paid", comment: "Caption over the amount of a received invoice that was marked as paid") }
        if invoice.directDebit != nil { return String(localized: "Collected by direct debit", comment: "Caption over the amount of a received invoice the seller debits from the person's account") }
        return invoice.isPayable
            ? String(localized: "Amount due", comment: "Caption over the amount a person has to pay for a received invoice")
            : String(localized: "Nothing to pay", comment: "Caption over a received invoice whose amount due is zero")
    }

    static func due(_ invoice: ReceivedInvoice, today: CalendarDate) -> String? {
        guard let due = invoice.dueDate else { return nil }
        let date = Format.date(due)
        guard due < today else {
            return String(localized: "Due \(date)", comment: "Line under the amount of a received invoice; the argument is a date")
        }
        return String(localized: "Was due \(date)", comment: "Line under the amount of a received invoice that is late; the argument is a date")
    }

    static func early(_ early: ReceivedInvoice.EarlyPayment, in invoice: ReceivedInvoice) -> String? {
        guard let amount = invoice.payable(with: early), let day = invoice.lastDay(of: early) else { return nil }
        return String(
            localized: "Pay by \(Format.date(day)) and it's \(Format.money(amount)) (\(percent(early.percent)) off)",
            comment: "Discount for early payment (Skonto) on a received invoice; the arguments are a date, an amount of money and a percentage")
    }

    static func finding(_ finding: ReceivedInvoiceFinding) -> String {
        switch finding {
        case .linesDoNotAddUp(let stated, let expected):
            return Format.sentence(String(localized: "The items add up to \(Format.money(expected)), but the invoice says \(Format.money(stated)).", comment: "Warning on a received invoice; both arguments are amounts of money"))
        case .netDoesNotAddUp(let stated, let expected):
            return Format.sentence(String(localized: "After discounts and charges the net amount should be \(Format.money(expected)), but the invoice says \(Format.money(stated)).", comment: "Warning on a received invoice; both arguments are amounts of money"))
        case .vatDoesNotAddUp(let rate, let stated, let expected):
            return Format.sentence(String(localized: "VAT at \(percent(rate)) should be \(Format.money(expected)), but the invoice says \(Format.money(stated)).", comment: "Warning on a received invoice; the arguments are a percentage and two amounts of money"))
        case .totalDoesNotAddUp(let stated, let expected):
            return Format.sentence(String(localized: "Net and VAT make \(Format.money(expected)), but the invoice says \(Format.money(stated)).", comment: "Warning on a received invoice; both arguments are amounts of money"))
        case .amountDueDoesNotAddUp(let stated, let expected):
            return Format.sentence(String(localized: "The amount due should be \(Format.money(expected)), but the invoice says \(Format.money(stated)).", comment: "Warning on a received invoice; both arguments are amounts of money"))
        case .invalidIBAN:
            return String(localized: "The IBAN has a typing error in it. Ask the sender for the right one before you pay.", comment: "Warning on a received invoice whose bank account number fails its checksum")
        case .otherIBANOnPage(let iban):
            return String(localized: "The page shows another bank account than the invoice data: \(IBAN.grouped(iban)). Call the sender before you pay.", comment: "Warning on a received PDF invoice; the argument is a bank account number")
        case .changedIBAN(let previous):
            return String(localized: "The bank account is new. This sender's last invoice asked for payment to \(IBAN.grouped(previous)). Call them before you pay.", comment: "Warning on a received invoice; the argument is a bank account number")
        case .numberSeenBefore:
            return String(localized: "You already have an invoice with this number from this sender, with other contents.", comment: "Warning on a received invoice")
        case .changedAfterSigning:
            return String(localized: "This file was changed after it was signed. Ask the sender to send it again before you pay.", comment: "Warning on a received invoice whose digital signature no longer matches the file")
        case .notAnEInvoiceInGermany:
            return String(localized: "This file is missing data German tax offices ask for in an e-invoice. Ask the sender for a full one.", comment: "Warning on a received ZUGFeRD file of an old or reduced kind")
        }
    }

    /// How many at which price, as "32 × 62,00 €/hour": the unit stays with the price, where it is singular in every
    /// language whatever the number.
    static func quantity(_ line: ReceivedInvoice.Line, currency: Currency) -> String? {
        let unit = unit(line.unitCode)
        guard let price = line.unitPrice else { return line.quantity.map { "\(number($0)) \(unit)".trimmed } }
        let per = "\(line.priceQuantity == 1 ? "" : number(line.priceQuantity)) \(unit)".trimmed
        let priceText = unitPrice(price, currency: currency) + (per.isEmpty ? "" : "/\(per)")
        return line.quantity.map { "\(number($0)) × \(priceText)" } ?? priceText
    }

    /// The VAT on one line: its rate, or the reason there is none.
    static func vat(rate: Decimal?, category: VATCategory?) -> String? {
        if let category, category != .standard, category != .zeroRated { return Localized.name(category) }
        return rate.map { String(localized: "\(percent($0)) VAT", comment: "VAT rate of a line on a received invoice, e.g. 19 % VAT") }
    }

    /// A tax in the sums: value added tax by its rate or the reason there is none, any other by its own name.
    static func tax(_ tax: ReceivedInvoice.Tax) -> String {
        guard tax.name.isEmpty else { return tax.rate.map { "\(tax.name) (\(percent($0)))" } ?? tax.name }
        return vat(rate: tax.rate, category: tax.category) ?? String(localized: "VAT", comment: "Value added tax")
    }

    static func adjustment(_ adjustment: ReceivedInvoice.Adjustment) -> String {
        let name = !adjustment.reason.isEmpty ? adjustment.reason
            : adjustment.isCharge
                ? String(localized: "Charge", comment: "An extra charge on a received invoice that gives no reason")
                : String(localized: "Discount", comment: "A discount on a received invoice that gives no reason")
        return adjustment.percent.map { "\(name) (\(percent($0)))" } ?? name
    }

    /// How the sender wants the money, in the sender's own words or its tax office's, each way once.
    static func paymentMethods(_ invoice: ReceivedInvoice) -> String {
        invoice.payments.map(\.description).reduce(into: [String]()) { if !$1.isEmpty, !$0.contains($1) { $0.append($1) } }.joined(separator: ", ")
    }

    /// Why some of the invoice has no VAT, each reason once.
    static func exemptions(_ invoice: ReceivedInvoice) -> [String] {
        Set(invoice.taxes.map(\.exemptionReason)).filter { !$0.isEmpty }.sorted()
    }

    static var beforeCorrection: String {
        String(localized: "Before the correction", comment: "Over a line of a corrected invoice that only shows what the line was before")
    }

    static func signed(_ adjustment: ReceivedInvoice.Adjustment) -> String {
        adjustment.isCharge ? Format.money(adjustment.amount) : Format.money(-adjustment.amount)
    }

    static func period(_ period: ReceivedInvoice.Period) -> String {
        [period.start, period.end].compactMap(\.self).map { Format.date($0) }.joined(separator: " – ")
    }

    static func country(_ code: String) -> String {
        Locale.current.localizedString(forRegionCode: code) ?? code
    }

    static func percent(_ value: Decimal) -> String {
        (value / 100).formatted(.percent.precision(.fractionLength(0...2)))
    }

    private static func number(_ value: Decimal) -> String {
        value.formatted(.number.precision(.fractionLength(0...4)))
    }

    /// A unit price keeps the decimals the sender wrote, which are often more than a currency has.
    private static func unitPrice(_ price: Decimal, currency: Currency) -> String {
        price.formatted(.currency(code: currency.code).precision(.fractionLength(currency.minorUnitDigits...6)))
    }

    /// UN/ECE unit codes as a person reads them. Units with a symbol of their own need no words, "a unit of service"
    /// says nothing a person would miss, and a code nothing here knows is shown as the sender wrote it.
    static func unit(_ code: String) -> String {
        switch code.uppercased() {
        case "", "E48", "ACT", "ZZ": return ""
        case "C62", "H87", "EA", "NAR", "PCE", "XPP": return Localized.name(UnitCode.piece)
        case "HUR": return Localized.name(UnitCode.hour)
        case "DAY": return Localized.name(UnitCode.day)
        case "WEE": return Localized.name(UnitCode.week)
        case "MON": return Localized.name(UnitCode.month)
        case "KGM": return Localized.name(UnitCode.kilogram)
        case "LTR": return Localized.name(UnitCode.litre)
        case "MTR": return Localized.name(UnitCode.metre)
        case "MTK": return Localized.name(UnitCode.squareMetre)
        case "MTQ": return Localized.name(UnitCode.cubicMetre)
        case "KMT", "KTM": return Localized.name(UnitCode.kilometre)
        case "SET": return Localized.name(UnitCode.set)
        case "BX", "XBX": return Localized.name(UnitCode.box)
        case "LS": return Localized.name(UnitCode.lumpSum)
        case "KWH": return "kWh"
        case "GRM": return "g"
        case "TNE": return "t"
        case "CMT": return "cm"
        case "MMT": return "mm"
        case "MIN": return "min"
        case "P1": return "%"
        default: return code
        }
    }
}
