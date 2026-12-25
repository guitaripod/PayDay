import Combine
import Foundation
import PayDayCore
import MidgarCore

/// Owns the in-progress document. Every mutation republishes the whole invoice
/// and its freshly-computed totals, so the view stays a pure function of state.
@MainActor
final class InvoiceEditorViewModel {
    let invoicePublisher = PassthroughSubject<Invoice, Never>()
    let totalsPublisher = PassthroughSubject<ComputedTotals, Never>()
    let validationPublisher = PassthroughSubject<[ValidationIssue], Never>()
    let savedPublisher = PassthroughSubject<Invoice, Never>()

    private(set) var invoice: Invoice
    let isNew: Bool
    /// What the database holds, or for a new document what it started as; nil until it is ready.
    private var kept: Invoice?
    private var numberReserved = false
    /// The sequence number peeked on open. A `setNumber` that still equals this
    /// is not a manual edit, so first save still reserves (advancing the counter
    /// to the same value); only a genuinely different number is treated as manual.
    private var peekedNumber = ""
    /// Set once the user edits the number to something other than the peek, so the
    /// auto-reserve on first save never overwrites a custom number.
    private var numberIsManual = false

    private let invoices: InvoiceRepository
    private let clients: ClientRepository
    private let business: BusinessRepository

    init(
        kind: DocumentType = .invoice,
        existing: Invoice? = nil,
        buyer: Party? = nil,
        invoices: InvoiceRepository = .shared,
        clients: ClientRepository = .shared,
        business: BusinessRepository = .shared
    ) {
        self.invoices = invoices
        self.clients = clients
        self.business = business
        if let existing {
            self.invoice = existing
            self.kept = existing
            self.isNew = false
        } else {
            let today = Format.today()
            self.invoice = Invoice(
                id: UUID().uuidString,
                type: kind,
                number: "",
                issueDate: today,
                dueDate: today.adding(days: AppSettings.defaultPaymentTermDays),
                currency: Currency(AppSettings.defaultCurrencyCode),
                seller: Party(id: "business", legalName: ""),
                buyer: buyer ?? Party(id: "", legalName: ""),
                buyerReference: buyer?.buyerReference.trimmed ?? "")
            self.isNew = true
        }
    }

    func start() {
        Task {
            if isNew {
                let profile = try? await business.load()
                if let profile, !profile.isDemo {
                    invoice.seller = profile.seller
                    invoice.currency = profile.currency
                    invoice.paymentMeans = profile.paymentMeans
                    invoice.paymentTerms = profile.defaultPaymentTerms
                }
                if invoice.type == .receipt {
                    invoice.status = .paid
                    invoice.paymentTerms = ""
                    invoice.paymentMeans.method = .other
                }
                // Peek (do NOT advance) on open — the number is only reserved on
                // the first save, so abandoned drafts don't burn invoice numbers.
                let seq = (try? await business.sequence(for: invoice.type))
                    ?? NumberSequence(type: invoice.type, template: NumberSequence.defaultTemplate(for: invoice.type))
                invoice.number = seq.peek(on: invoice.issueDate)
                peekedNumber = invoice.number
                kept = invoice
            }
            publish()
        }
    }

    /// Whether the person changed anything that is not saved yet.
    var hasUnsavedChanges: Bool { kept.map { $0 != invoice } ?? false }

    /// Takes over what happened to the stored document elsewhere: sharing marks it sent, and putting the person's own
    /// business on it changes its seller and its number. What the person wrote here stays.
    func adopt(_ stored: Invoice) {
        guard stored.id == invoice.id else { return }
        invoice.status = stored.status
        if invoice.seller != stored.seller {
            invoice.seller = stored.seller
            invoice.paymentMeans = stored.paymentMeans
            invoice.number = stored.number
        }
        numberReserved = true
        kept = stored
        publish()
    }

    private func publish() {
        invoicePublisher.send(invoice)
        totalsPublisher.send(invoice.totals())
        validationPublisher.send(invoice.followsEInvoiceRules ? InvoiceValidator.validate(invoice) : [])
    }

    /// Where the seller is, whose words the form uses; the device's region until a business is set up.
    var country: SellerCountry {
        let code = invoice.seller.address.countryCode
        return code.trimmed.isEmpty ? .ofDevice : SellerCountry(code)
    }

    /// Puts the client on the invoice, with the reference that client asks for unless this invoice already has one.
    func setBuyer(_ party: Party) {
        invoice.buyer = party
        if invoice.buyerReference.trimmed.isEmpty { invoice.buyerReference = party.buyerReference.trimmed }
        publish()
    }
    func setBuyerReference(_ value: String) { invoice.buyerReference = value.trimmed; publish() }
    func setNumber(_ value: String) {
        invoice.number = value
        numberIsManual = value.trimmed != peekedNumber
        publish()
    }
    func setIssueDate(_ date: CalendarDate) {
        invoice.issueDate = date
        invoice.dueDate = date.adding(days: AppSettings.defaultPaymentTermDays)
        publish()
    }
    func setDueDate(_ date: CalendarDate) { invoice.dueDate = date; publish() }
    /// The date of supply; picking the issue date itself clears it, so it keeps following the issue date.
    func setDeliveryDate(_ date: CalendarDate) {
        invoice.deliveryDate = date == invoice.issueDate ? nil : date
        publish()
    }
    func setNote(_ value: String) { invoice.note = value; publish() }
    func setSubject(_ value: String) { invoice.subject = value.trimmed; publish() }
    func setCurrency(_ code: String) {
        let prepaid = invoice.prepaidMoney.amount
        invoice.currency = Currency(code)
        setPrepaid(prepaid)
    }
    /// What the client paid before, taken off the amount due and never more than it.
    func setPrepaid(_ amount: Decimal) {
        let total = invoice.totals().summary.taxInclusiveTotal
        let paid = Money(rounding: max(0, amount), in: invoice.currency)
        invoice.prepaidMinorUnits = min(paid.minorUnits, max(0, total.minorUnits))
        publish()
    }
    func setPaymentMethod(_ method: PaymentMeans.Method) { invoice.paymentMeans.method = method; publish() }
    func setPaymentTerms(_ value: String) { invoice.paymentTerms = value; publish() }

    func upsert(_ line: LineItem) {
        if let index = invoice.lines.firstIndex(where: { $0.id == line.id }) {
            invoice.lines[index] = line
        } else {
            invoice.lines.append(line)
        }
        publish()
    }

    func removeLine(id: String) {
        invoice.lines.removeAll { $0.id == id }
        publish()
    }

    func removeLine(at index: Int) {
        guard invoice.lines.indices.contains(index) else { return }
        invoice.lines.remove(at: index)
        publish()
    }

    func duplicateLine(id: String) {
        guard let index = invoice.lines.firstIndex(where: { $0.id == id }) else { return }
        var copy = invoice.lines[index]
        copy.id = UUID().uuidString
        invoice.lines.insert(copy, at: index + 1)
        publish()
    }

    /// Reorder a line (drag-to-reorder in the editor). Fires the full publish so
    /// the VC's `invoice` mirror resyncs; the table has already committed the move
    /// animation by the time the reload runs, so there is no animation fight.
    func moveLine(from: Int, to: Int) {
        guard invoice.lines.indices.contains(from), to >= 0, to <= invoice.lines.count else { return }
        let line = invoice.lines.remove(at: from)
        invoice.lines.insert(line, at: min(to, invoice.lines.count))
        publish()
    }

    func appendDraftedLines(_ drafts: [InvoiceAIService.DraftedLine]) {
        let vat = defaultVAT()
        for draft in drafts {
            invoice.lines.append(LineItem(
                id: UUID().uuidString, name: draft.name, details: draft.details,
                quantity: draft.quantity, unitPrice: draft.unitPrice,
                vatCategory: vat.category, vatRatePercent: vat.rate))
        }
        publish()
    }

    func newLineTemplate() -> LineItem {
        let vat = defaultVAT()
        let unit = invoice.lines.last?.unit ?? (country.isEuropean ? .hour : .piece)
        return LineItem(id: UUID().uuidString, name: "", quantity: 1, unit: unit, unitPrice: 0,
                        vatCategory: vat.category, vatRatePercent: vat.rate)
    }

    /// A new line's VAT: exempt for a small business under § 19 UStG, which charges none, otherwise the default rate.
    private func defaultVAT() -> (category: VATCategory, rate: Decimal) {
        invoice.seller.usesSmallBusinessScheme
            ? (.exempt, 0)
            : (.standard, Decimal(AppSettings.defaultVATRatePercent))
    }

    /// Saves a document whose form is already gone, unless it was deleted meanwhile.
    func keepIfStillThere() {
        Task {
            if !isNew, (try? await invoices.fetch(id: invoice.id)) == nil { return }
            save()
        }
    }

    func save(completion: ((Invoice?) -> Void)? = nil) {
        Task {
            do {
                if isNew && !numberReserved && !numberIsManual {
                    if let reserved = try? await business.nextNumber(for: invoice.type, on: invoice.issueDate) {
                        invoice.number = reserved
                        numberReserved = true
                    } else {
                        MidgarLog.error("invoice number reservation failed, will retry on next save", category: .db)
                    }
                }
                if !invoice.buyer.id.isEmpty { try await clients.save(invoice.buyer) }
                try await invoices.save(invoice)
                kept = invoice
                publish()
                savedPublisher.send(invoice)
                completion?(invoice)
            } catch {
                MidgarLog.error("save failed: \(error)", category: .db)
                completion?(nil)
            }
        }
    }
}
