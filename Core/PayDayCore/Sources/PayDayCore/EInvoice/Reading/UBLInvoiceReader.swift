import Foundation

/// Reads an OASIS UBL 2.1 invoice or credit note, the syntax of Peppol and of most XRechnung files.
struct UBLInvoiceReader {
    private let root: XMLTree
    private let isCreditNote: Bool

    init(root: XMLTree) {
        self.root = root
        self.isCreditNote = root.name == "CreditNote"
    }

    func invoice() -> ReceivedInvoice? {
        guard root.child("LegalMonetaryTotal") != nil || root.child("AccountingSupplierParty") != nil else { return nil }
        let currency = EInvoiceValue.currency(root.text("DocumentCurrencyCode"))
        var invoice = ReceivedInvoice(
            syntax: .ubl,
            format: EInvoiceFormat(specification: root.text("CustomizationID"), isEmbedded: false),
            kind: .init(typeCode: root.text("InvoiceTypeCode") ?? root.text("CreditNoteTypeCode"), isCreditNoteDocument: isCreditNote),
            currency: currency)
        invoice.number = root.words("ID") ?? ""
        invoice.issueDate = EInvoiceValue.date(root.text("IssueDate"))
        invoice.dueDate = EInvoiceValue.date(root.text("DueDate") ?? root.text("PaymentMeans", "PaymentDueDate"))
        invoice.notes = root.children("Note").map(\.text).filter { !$0.isEmpty }
        invoice.deliveryDate = EInvoiceValue.date(root.text("Delivery", "ActualDeliveryDate"))
        invoice.period = period(root.child("InvoicePeriod"))
        invoice.seller = participant(root.child("AccountingSupplierParty")?.child("Party"))
        invoice.buyer = participant(root.child("AccountingCustomerParty")?.child("Party"))
        invoice.payee = participant(root.child("PayeeParty"))
        invoice.references = references()
        invoice.lines = lines(root.children(isCreditNote ? "CreditNoteLine" : "InvoiceLine"), level: 0, currency: currency)
        invoice.adjustments = root.children("AllowanceCharge").compactMap { adjustment($0, currency: currency) }
        invoice.taxes = taxTotal(currency)?.children("TaxSubtotal").map { tax($0, currency: currency) } ?? []
        invoice.totals = totals(currency)
        invoice.payments = root.children("PaymentMeans").map(payment)
        let terms = root.children("PaymentTerms").flatMap { $0.children("Note") }.map { PaymentTermsText($0.text) }
        invoice.terms = terms.map(\.words).filter { !$0.isEmpty }.joined(separator: "\n")
        invoice.earlyPayments = terms.flatMap(\.earlyPayments)
        invoice.attachments = root.children("AdditionalDocumentReference").compactMap(attachment)
        return invoice
    }

    private func period(_ element: XMLTree?) -> ReceivedInvoice.Period? {
        let period = ReceivedInvoice.Period(
            start: EInvoiceValue.date(element?.text("StartDate")), end: EInvoiceValue.date(element?.text("EndDate")))
        return period.start == nil && period.end == nil ? nil : period
    }

    private func participant(_ element: XMLTree?) -> ReceivedInvoice.Participant {
        guard let element else { return .init() }
        var party = ReceivedInvoice.Participant()
        party.tradingName = element.words("PartyName", "Name") ?? ""
        party.name = element.words("PartyLegalEntity", "RegistrationName") ?? party.tradingName
        party.registrationID = element.words("PartyLegalEntity", "CompanyID") ?? ""
        if let address = element.child("PostalAddress") {
            party.addressLines = [address.words("StreetName"), address.words("AdditionalStreetName"), address.words("AddressLine", "Line")]
                .compactMap(\.self)
            party.postalCode = address.words("PostalZone") ?? ""
            party.city = address.words("CityName") ?? ""
            party.countryCode = address.words("Country", "IdentificationCode") ?? ""
        }
        for scheme in element.children("PartyTaxScheme") {
            guard let id = scheme.words("CompanyID") else { continue }
            if scheme.words("TaxScheme", "ID")?.uppercased() == "VAT" { party.vatID = id } else { party.taxNumber = id }
        }
        party.contactName = element.words("Contact", "Name") ?? ""
        party.phone = element.words("Contact", "Telephone") ?? ""
        party.email = element.words("Contact", "ElectronicMail")
            ?? element.words("EndpointID").flatMap { $0.contains("@") ? $0 : nil } ?? ""
        return party
    }

    /// Peppol writes `NA` where the buyer gave no order number.
    private func references() -> ReceivedInvoice.References {
        var references = ReceivedInvoice.References()
        references.buyer = root.text("BuyerReference") ?? ""
        references.order = root.text("OrderReference", "ID").flatMap { $0 == "NA" ? nil : $0 } ?? ""
        references.salesOrder = root.text("OrderReference", "SalesOrderID") ?? ""
        references.contract = root.text("ContractDocumentReference", "ID") ?? ""
        references.project = root.text("ProjectReference", "ID") ?? ""
        references.deliveryNote = root.text("DespatchDocumentReference", "ID") ?? ""
        references.precedingInvoices = root.children("BillingReference")
            .compactMap { $0.text("InvoiceDocumentReference", "ID") ?? $0.text("CreditNoteDocumentReference", "ID") }
        return references
    }

    /// The invoice's lines, each followed by the sub-lines XRechnung's extension nests inside it. A sub-line explains
    /// the line above it, whose amount already holds it.
    private func lines(_ elements: [XMLTree], level: Int, currency: Currency) -> [ReceivedInvoice.Line] {
        elements.flatMap { element -> [ReceivedInvoice.Line] in
            var line = line(element, currency: currency)
            line.level = min(4, level)
            line.isCounted = level == 0
            let nested = element.children("SubInvoiceLine") + element.children("SubCreditNoteLine")
            return [line] + (level < 8 ? lines(nested, level: level + 1, currency: currency) : [])
        }
    }

    private func line(_ element: XMLTree, currency: Currency) -> ReceivedInvoice.Line {
        var line = ReceivedInvoice.Line()
        let item = element.child("Item")
        let quantity = element.child("InvoicedQuantity", "CreditedQuantity")
        line.id = element.text("ID") ?? ""
        line.note = element.children("Note").map(\.text).filter { !$0.isEmpty }.joined(separator: "\n")
        line.name = item?.words("Name") ?? ""
        line.details = item?.text("Description") ?? ""
        line.articleNumber = item?.text("SellersItemIdentification", "ID") ?? ""
        line.quantity = EInvoiceValue.decimal(quantity?.text)
        line.unitCode = quantity?.attributes["unitCode"] ?? ""
        line.unitPrice = EInvoiceValue.decimal(element.text("Price", "PriceAmount"))
        line.priceQuantity = EInvoiceValue.decimal(element.text("Price", "BaseQuantity")).flatMap { $0 > 0 ? $0 : nil } ?? 1
        line.vatCategory = item?.text("ClassifiedTaxCategory", "ID").flatMap(VATCategory.init)
        line.vatRate = EInvoiceValue.decimal(item?.text("ClassifiedTaxCategory", "Percent"))
        line.period = period(element.child("InvoicePeriod"))
        line.adjustments = element.children("AllowanceCharge").compactMap { adjustment($0, currency: currency) }
        line.total = EInvoiceValue.money(element.text("LineExtensionAmount"), in: currency)
        return line
    }

    private func adjustment(_ element: XMLTree, currency: Currency) -> ReceivedInvoice.Adjustment? {
        guard let amount = EInvoiceValue.money(element.text("Amount"), in: currency) else { return nil }
        return .init(
            isCharge: EInvoiceValue.boolean(element.text("ChargeIndicator")),
            reason: element.text("AllowanceChargeReason") ?? "",
            percent: EInvoiceValue.decimal(element.text("MultiplierFactorNumeric")),
            amount: amount)
    }

    /// A file that also states its VAT in the seller's accounting currency carries two totals; the one in the
    /// invoice's own currency holds the breakdown.
    private func taxTotal(_ currency: Currency) -> XMLTree? {
        let totals = root.children("TaxTotal")
        return totals.first { $0.child("TaxAmount")?.attributes["currencyID"] == currency.code } ?? totals.first
    }

    private func tax(_ element: XMLTree, currency: Currency) -> ReceivedInvoice.Tax {
        let category = element.child("TaxCategory")
        return ReceivedInvoice.Tax(
            category: category?.text("ID").flatMap(VATCategory.init),
            rate: EInvoiceValue.decimal(category?.text("Percent")),
            base: EInvoiceValue.money(element.text("TaxableAmount"), in: currency),
            amount: EInvoiceValue.money(element.text("TaxAmount"), in: currency),
            exemptionReason: category?.text("TaxExemptionReason") ?? "")
    }

    private func totals(_ currency: Currency) -> ReceivedInvoice.Totals {
        let element = root.child("LegalMonetaryTotal")
        func amount(_ name: String) -> Money? { EInvoiceValue.money(element?.text(name), in: currency) }
        let passedOn = root.children("PrepaidPayment").compactMap { EInvoiceValue.decimal($0.text("PaidAmount")) }
        return ReceivedInvoice.Totals(
            lines: amount("LineExtensionAmount"), allowances: amount("AllowanceTotalAmount"), charges: amount("ChargeTotalAmount"),
            net: amount("TaxExclusiveAmount"), tax: EInvoiceValue.money(taxTotal(currency)?.text("TaxAmount"), in: currency),
            gross: amount("TaxInclusiveAmount"), rounding: amount("PayableRoundingAmount"), prepaid: amount("PrepaidAmount"),
            thirdParty: passedOn.isEmpty ? nil : Money(rounding: passedOn.reduce(0, +), in: currency),
            payable: amount("PayableAmount"))
    }

    private func payment(_ element: XMLTree) -> ReceivedInvoice.Payment {
        let account = element.child("PayeeFinancialAccount")
        return ReceivedInvoice.Payment(
            method: .init(code: element.text("PaymentMeansCode")),
            description: element.child("PaymentMeansCode")?.attributes["name"] ?? "",
            iban: IBAN.normalized(account?.text("ID") ?? ""),
            bic: account?.text("FinancialInstitutionBranch", "ID") ?? "",
            accountName: account?.text("Name") ?? "",
            reference: element.text("PaymentID") ?? "",
            mandate: element.text("PaymentMandate", "ID") ?? "",
            debitedIBAN: IBAN.normalized(element.text("PaymentMandate", "PayerFinancialAccount", "ID") ?? ""))
    }

    private func attachment(_ element: XMLTree) -> ReceivedInvoice.Attachment? {
        let binary = element.descendant("Attachment", "EmbeddedDocumentBinaryObject")
        let link = element.text("Attachment", "ExternalReference", "URI") ?? ""
        guard binary != nil || !link.isEmpty else { return nil }
        return .init(
            id: element.text("ID") ?? "", title: element.text("DocumentDescription") ?? "",
            fileName: binary?.attributes["filename"] ?? "", mimeType: binary?.attributes["mimeCode"] ?? "",
            data: EInvoiceValue.attachment(binary?.text), link: link)
    }
}
