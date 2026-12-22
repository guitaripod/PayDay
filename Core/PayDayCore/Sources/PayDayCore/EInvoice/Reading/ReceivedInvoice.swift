import Foundation

/// An e-invoice as its file states it, whoever made it and in whichever syntax.
///
/// Nothing here is computed: every amount is the one the sender wrote, so what the person reads is what their
/// accounting will read. ``ReceivedInvoice/findings`` compares the amounts with each other.
public struct ReceivedInvoice: Sendable, Equatable {
    public enum Syntax: String, Sendable, Equatable {
        case cii = "CII", ubl = "UBL", fatturaPA = "FatturaPA", ksef = "KSeF", cfdi = "CFDI"
    }

    public enum Kind: Sendable, Equatable {
        case invoice, creditNote, debitNote, correction, partial, prepayment, selfBilled
        /// A document in the shape of an invoice that asks for nothing, such as a pay slip or a payment's receipt.
        case receipt

        /// UNTDID 1001 codes as EN 16931 allows them for BT-3.
        init(typeCode: String?, isCreditNoteDocument: Bool = false) {
            switch typeCode {
            case "81", "83", "261", "262", "296", "308", "381", "396", "420", "458", "532": self = .creditNote
            case "384": self = .correction
            case "326", "875", "876": self = .partial
            case "386": self = .prepayment
            case "389": self = .selfBilled
            default: self = isCreditNoteDocument ? .creditNote : .invoice
            }
        }
    }

    public struct Period: Sendable, Equatable {
        public var start: CalendarDate?
        public var end: CalendarDate?
    }

    /// A seller, a buyer or a payee, with only what the file carries.
    public struct Participant: Sendable, Equatable {
        public var name = ""
        public var tradingName = ""
        public var addressLines: [String] = []
        public var postalCode = ""
        public var city = ""
        public var countryCode = ""
        public var vatID = ""
        public var taxNumber = ""
        public var registrationID = ""
        public var contactName = ""
        public var phone = ""
        public var email = ""

        public init() {}

        public var isEmpty: Bool { self == Participant() }

        /// The name a person knows the business by.
        public var displayName: String { name.isEmpty ? tradingName : name }

        /// The address in the order it is written on an envelope, without the country.
        public var postalLines: [String] {
            let place = [postalCode, city].filter { !$0.isEmpty }.joined(separator: " ")
            return addressLines + (place.isEmpty ? [] : [place])
        }
    }

    public struct Line: Sendable, Equatable {
        public var id = ""
        public var name = ""
        public var details = ""
        public var note = ""
        public var articleNumber = ""
        public var quantity: Decimal?
        public var unitCode = ""
        /// The net price of `priceQuantity` units.
        public var unitPrice: Decimal?
        public var priceQuantity: Decimal = 1
        public var total: Money?
        public var vatCategory: VATCategory?
        public var vatRate: Decimal?
        public var period: Period?
        public var adjustments: [Adjustment] = []
        /// Zero for a line that adds to the invoice, more for one that only explains the line above it.
        public var level = 0
        /// Whether `total` belongs to the invoice's sum of lines.
        public var isCounted = true
        /// Whether a correction repeats this line only to show what it was before.
        public var isBeforeCorrection = false

        public init() {}
    }

    /// A discount or an extra charge, on one line or on the whole invoice.
    public struct Adjustment: Sendable, Equatable {
        /// Which sum it changes on the way from the lines to what is due.
        public enum Step: Sendable, Equatable {
            /// The net amount, so VAT is counted on what is left.
            case net
            /// The total with its VAT.
            case gross
            /// Only what is due, such as interest or a balance from before.
            case payable
        }

        public var isCharge = false
        public var reason = ""
        public var percent: Decimal?
        public var amount: Money
        public var step: Step

        public init(isCharge: Bool, reason: String, percent: Decimal?, amount: Money, step: Step = .net) {
            self.isCharge = isCharge
            self.reason = reason
            self.percent = percent
            self.amount = amount
            self.step = step
        }
    }

    public struct Tax: Sendable, Equatable {
        /// The tax's own name, where it is not VAT.
        public var name = ""
        public var category: VATCategory?
        public var rate: Decimal?
        public var base: Money?
        public var amount: Money?
        public var exemptionReason = ""
    }

    public struct Totals: Sendable, Equatable {
        public var lines: Money?
        public var allowances: Money?
        public var charges: Money?
        public var net: Money?
        public var tax: Money?
        public var gross: Money?
        public var rounding: Money?
        public var prepaid: Money?
        /// Amounts the sender passes on for someone else, which XRechnung's extension adds to what is due.
        public var thirdParty: Money?
        /// Income tax the buyer keeps back and pays to the tax office for the sender.
        public var withheld: Money?
        /// VAT the buyer pays to the tax office itself instead of to the sender (Italy's split payment).
        public var vatPaidByBuyer: Money?
        /// Stamp duty on the invoice, which some senders count into the total and others only name.
        public var stampDuty: Money?
        /// Whether `gross` only adds up with the stamp duty in it.
        public var isStampDutyCounted = false
        /// A discount on the total with VAT together with its rounding, below zero when it lowers the total.
        public var afterTax: Money?
        public var payable: Money?
    }

    /// One of several payments an invoice is split into, each with a day of its own.
    public struct Installment: Sendable, Equatable {
        public var dueDate: CalendarDate?
        public var amount: Money
    }

    /// A code or number a country's tax rules put on the invoice, under the name those rules give it, which people
    /// there know and no other language has a word for: `CIG`, `Folio fiscal`, `NIP`.
    public struct OfficialCode: Sendable, Equatable {
        public var name: String
        public var value: String
    }

    public struct Payment: Sendable, Equatable {
        public enum Method: Sendable, Equatable {
            case transfer, directDebit, card, cash, other

            /// UNTDID 4461 codes for BT-81.
            init(code: String?) {
                switch code {
                case "30", "31", "42", "57", "58": self = .transfer
                case "49", "59": self = .directDebit
                case "48", "54", "55": self = .card
                case "10": self = .cash
                default: self = .other
                }
            }
        }

        public var method: Method
        public var description = ""
        public var iban = ""
        public var bic = ""
        public var accountName = ""
        public var reference = ""
        public var mandate = ""
        public var debitedIBAN = ""
    }

    /// A discount for paying early (Skonto), or interest for paying late.
    public struct EarlyPayment: Sendable, Equatable {
        public var days: Int
        public var percent: Decimal
        public var base: Decimal?
    }

    public struct References: Sendable, Equatable {
        public var buyer = ""
        public var order = ""
        public var salesOrder = ""
        public var contract = ""
        public var project = ""
        public var deliveryNote = ""
        public var precedingInvoices: [String] = []
    }

    /// A file the sender put inside the invoice: a time sheet, a delivery note, a photo.
    public struct Attachment: Sendable, Equatable {
        public var id = ""
        public var title = ""
        public var fileName = ""
        public var mimeType = ""
        public var data: Data?
        public var link = ""

        public init(
            id: String = "", title: String = "", fileName: String = "", mimeType: String = "", data: Data? = nil, link: String = ""
        ) {
            self.id = id
            self.title = title
            self.fileName = fileName
            self.mimeType = mimeType
            self.data = data
            self.link = link
        }
    }

    public var syntax: Syntax
    public var format: EInvoiceFormat
    public var kind: Kind
    public var number = ""
    public var issueDate: CalendarDate?
    public var dueDate: CalendarDate?
    public var deliveryDate: CalendarDate?
    public var period: Period?
    public var currency: Currency
    public var seller = Participant()
    public var buyer = Participant()
    public var payee = Participant()
    public var references = References()
    public var notes: [String] = []
    public var lines: [Line] = []
    public var adjustments: [Adjustment] = []
    public var taxes: [Tax] = []
    public var totals = Totals()
    public var payments: [Payment] = []
    /// Empty when everything is due at once.
    public var installments: [Installment] = []
    /// Whether the file itself says that it was paid.
    public var statesPaid = false
    public var officialCodes: [OfficialCode] = []
    /// The page of Mexico's tax office that says whether it knows this invoice and whether it was cancelled.
    var satCheck: URL?
    public var terms = ""
    public var earlyPayments: [EarlyPayment] = []
    public var attachments: [Attachment] = []

    init(syntax: Syntax, format: EInvoiceFormat, kind: Kind, currency: Currency) {
        self.syntax = syntax
        self.format = format
        self.kind = kind
        self.currency = currency
    }

    /// Whether money comes back instead of going out: a credit note, or an invoice whose amount due is negative. Italian
    /// credit notes come with amounts above or below zero and mean the same.
    public var isRefund: Bool {
        guard let payable = totals.payable else { return kind == .creditNote }
        return kind == .creditNote ? syntax == .fatturaPA || !payable.isNegative : payable.isNegative
    }

    /// Whether anything is left to pay by the person who received it.
    public var isPayable: Bool {
        guard let payable = totals.payable, kind != .receipt, !statesPaid else { return false }
        return !isRefund && !payable.isZero
    }

    /// The bank account to pay into: the first transfer with an IBAN, or an account named without a method.
    public var transfer: Payment? {
        payments.first { $0.method == .transfer && !$0.iban.isEmpty }
            ?? payments.first { $0.method == .other && !$0.iban.isEmpty }
    }

    /// The direct debit that collects this invoice, when the sender takes the money instead of waiting for it.
    public var directDebit: Payment? {
        payments.first { $0.method == .directDebit }
    }

    /// What is left to pay when the invoice is paid within the terms of `early`, or nil when it cannot be told.
    public func payable(with early: EarlyPayment) -> Money? {
        guard let payable = totals.payable, early.percent > 0, early.percent < 100 else { return nil }
        let discount = Money(rounding: (early.base ?? payable.amount) * early.percent / 100, in: currency)
        return Money(rounding: payable.amount - discount.amount, in: currency)
    }

    /// The page on which a country's tax office says whether it has this very invoice, where there is one.
    /// - Parameter digest: the SHA-256 of the XML file, by which Poland's KSeF finds an invoice.
    public func officialCheck(digest: some Sequence<UInt8>) -> URL? {
        guard syntax == .ksef else { return satCheck }
        let number = seller.taxNumber.filter(\.isNumber)
        guard number.count == 10, let day = issueDate else { return nil }
        let date = [(day.day, 2), (day.month, 2), (day.year, 4)].map { part in
            String(repeating: "0", count: max(0, part.1 - String(part.0).count)) + String(part.0)
        }.joined(separator: "-")
        let code = Data(digest).base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        return URL(string: "https://qr.ksef.mf.gov.pl/invoice/\(number)/\(date)/\(code)")
    }

    /// The last day `early` still applies, counted from the invoice date.
    public func lastDay(of early: EarlyPayment) -> CalendarDate? {
        issueDate?.adding(days: early.days)
    }
}
