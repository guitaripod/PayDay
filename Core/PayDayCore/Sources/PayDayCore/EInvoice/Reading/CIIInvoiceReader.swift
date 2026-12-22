import Foundation

/// Reads a UN/CEFACT Cross Industry Invoice: XRechnung CII, ZUGFeRD 2, Factur-X, and the ZUGFeRD 1 files older
/// programs still send, which hold the same terms under other element names.
struct CIIInvoiceReader {
    private let root: XMLTree
    private let isEmbedded: Bool

    init(root: XMLTree, isEmbedded: Bool) {
        self.root = root
        self.isEmbedded = isEmbedded
    }

    func invoice() -> ReceivedInvoice? {
        guard let transaction = root.child("SupplyChainTradeTransaction", "SpecifiedSupplyChainTradeTransaction"),
              let document = root.child("ExchangedDocument", "HeaderExchangedDocument") else { return nil }
        let agreement = transaction.child("ApplicableHeaderTradeAgreement", "ApplicableSupplyChainTradeAgreement")
        let delivery = transaction.child("ApplicableHeaderTradeDelivery", "ApplicableSupplyChainTradeDelivery")
        let settlement = transaction.child("ApplicableHeaderTradeSettlement", "ApplicableSupplyChainTradeSettlement")
        let context = root.child("ExchangedDocumentContext", "SpecifiedExchangedDocumentContext")
        let currency = EInvoiceValue.currency(settlement?.text("InvoiceCurrencyCode"))

        var invoice = ReceivedInvoice(
            syntax: .cii,
            format: EInvoiceFormat(
                specification: context?.text("GuidelineSpecifiedDocumentContextParameter", "ID"), isEmbedded: isEmbedded),
            kind: .init(typeCode: document.text("TypeCode")),
            currency: currency)
        invoice.number = document.words("ID") ?? ""
        invoice.issueDate = date(document, "IssueDateTime")
        invoice.notes = document.children("IncludedNote").flatMap { $0.children("Content") }.map(\.text).filter { !$0.isEmpty }
        invoice.deliveryDate = delivery?.child("ActualDeliverySupplyChainEvent").flatMap { date($0, "OccurrenceDateTime") }
        invoice.seller = participant(agreement?.child("SellerTradeParty"))
        invoice.buyer = participant(agreement?.child("BuyerTradeParty"))
        invoice.payee = participant(settlement?.child("PayeeTradeParty"))
        invoice.references = references(agreement: agreement, delivery: delivery, settlement: settlement)
        invoice.lines = lines(transaction, currency: currency)
        invoice.attachments = agreement?.children("AdditionalReferencedDocument").compactMap(attachment) ?? []
        if let settlement { readSettlement(settlement, into: &invoice) }
        return invoice
    }

    private func readSettlement(_ settlement: XMLTree, into invoice: inout ReceivedInvoice) {
        let currency = invoice.currency
        invoice.period = period(settlement.child("BillingSpecifiedPeriod"))
        invoice.adjustments = settlement.children("SpecifiedTradeAllowanceCharge").compactMap { adjustment($0, currency: currency) }
            + settlement.children("SpecifiedLogisticsServiceCharge").compactMap { shippingCharge($0, currency: currency) }
        invoice.taxes = settlement.children("ApplicableTradeTax").map { tax($0, currency: currency) }
        invoice.payments = payments(settlement)
        let terms = settlement.children("SpecifiedTradePaymentTerms")
        invoice.dueDate = terms.lazy.compactMap { date($0, "DueDateDateTime") }.first
        let texts = terms.map { PaymentTermsText($0.text("Description")) }
        invoice.terms = texts.map(\.words).filter { !$0.isEmpty }.joined(separator: "\n")
        invoice.earlyPayments = texts.flatMap(\.earlyPayments) + terms.compactMap(discountTerms)
        let summation = settlement.child(
            "SpecifiedTradeSettlementHeaderMonetarySummation", "SpecifiedTradeSettlementMonetarySummation")
        if let summation { invoice.totals = totals(summation, currency: currency) }
        let passedOn = settlement.children("SpecifiedFinancialAdjustment")
            .compactMap { EInvoiceValue.decimal($0.text("ActualAmount")) }
        if !passedOn.isEmpty { invoice.totals.thirdParty = Money(rounding: passedOn.reduce(0, +), in: currency) }
    }

    private func date(_ parent: XMLTree, _ name: String) -> CalendarDate? {
        guard let element = parent.child(name) else { return nil }
        return EInvoiceValue.date(element.text("DateTimeString") ?? element.text("DateTime") ?? element.text)
    }

    private func period(_ element: XMLTree?) -> ReceivedInvoice.Period? {
        guard let element else { return nil }
        let period = ReceivedInvoice.Period(start: date(element, "StartDateTime"), end: date(element, "EndDateTime"))
        return period.start == nil && period.end == nil ? nil : period
    }

    private func participant(_ element: XMLTree?) -> ReceivedInvoice.Participant {
        guard let element else { return .init() }
        var party = ReceivedInvoice.Participant()
        party.name = element.words("Name") ?? ""
        party.tradingName = element.words("SpecifiedLegalOrganization", "TradingBusinessName") ?? ""
        party.registrationID = element.words("SpecifiedLegalOrganization", "ID") ?? ""
        if let address = element.child("PostalTradeAddress") {
            party.addressLines = ["LineOne", "LineTwo", "LineThree"].compactMap { address.words($0) }
            party.postalCode = address.words("PostcodeCode") ?? ""
            party.city = address.words("CityName") ?? ""
            party.countryCode = address.words("CountryID") ?? ""
        }
        for registration in element.children("SpecifiedTaxRegistration") {
            guard let id = registration.child("ID"), !id.text.isEmpty else { continue }
            if id.attributes["schemeID"] == "FC" { party.taxNumber = id.text } else { party.vatID = id.text }
        }
        let contact = element.child("DefinedTradeContact")
        party.contactName = contact?.words("PersonName") ?? contact?.words("DepartmentName") ?? ""
        party.phone = contact?.words("TelephoneUniversalCommunication", "CompleteNumber") ?? ""
        party.email = contact?.words("EmailURIUniversalCommunication", "URIID")
            ?? contact?.words("EmailURIUniversalCommunication", "CompleteNumber")
            ?? electronicMail(element) ?? ""
        return party
    }

    /// The electronic address (BT-34, BT-49) when it is an email address and not a routing number.
    private func electronicMail(_ element: XMLTree) -> String? {
        element.words("URIUniversalCommunication", "URIID").flatMap { $0.contains("@") ? $0 : nil }
    }

    private func references(agreement: XMLTree?, delivery: XMLTree?, settlement: XMLTree?) -> ReceivedInvoice.References {
        var references = ReceivedInvoice.References()
        references.buyer = agreement?.text("BuyerReference") ?? ""
        references.order = documentID(agreement?.child("BuyerOrderReferencedDocument"))
        references.salesOrder = documentID(agreement?.child("SellerOrderReferencedDocument"))
        references.contract = documentID(agreement?.child("ContractReferencedDocument"))
        references.project = [agreement?.text("SpecifiedProcuringProject", "ID"), agreement?.text("SpecifiedProcuringProject", "Name")]
            .compactMap(\.self).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }.joined(separator: " · ")
        references.deliveryNote = documentID(delivery?.child("DespatchAdviceReferencedDocument", "DeliveryNoteReferencedDocument"))
        references.precedingInvoices = settlement?.children("InvoiceReferencedDocument").map(documentID).filter { !$0.isEmpty } ?? []
        return references
    }

    /// ZUGFeRD 1 called the same field `ID`.
    private func documentID(_ element: XMLTree?) -> String {
        element?.text("IssuerAssignedID") ?? element?.text("ID") ?? ""
    }

    private func lines(_ transaction: XMLTree, currency: Currency) -> [ReceivedInvoice.Line] {
        var levels: [String: Int] = [:]
        return transaction.children("IncludedSupplyChainTradeLineItem").map { item in
            var line = line(item, currency: currency)
            let document = item.child("AssociatedDocumentLineDocument")
            if let parent = document?.text("ParentLineID") { line.level = min(4, (levels[parent] ?? 0) + 1) }
            levels[line.id] = line.level
            let role = document?.text("LineStatusReasonCode")
            line.isCounted = role != "GROUP" && role != "INFORMATION"
            return line
        }
    }

    private func line(_ item: XMLTree, currency: Currency) -> ReceivedInvoice.Line {
        var line = ReceivedInvoice.Line()
        let product = item.child("SpecifiedTradeProduct")
        let agreement = item.child("SpecifiedLineTradeAgreement", "SpecifiedSupplyChainTradeAgreement")
        let delivery = item.child("SpecifiedLineTradeDelivery", "SpecifiedSupplyChainTradeDelivery")
        let settlement = item.child("SpecifiedLineTradeSettlement", "SpecifiedSupplyChainTradeSettlement")
        line.id = item.text("AssociatedDocumentLineDocument", "LineID") ?? ""
        line.note = item.child("AssociatedDocumentLineDocument")?.children("IncludedNote")
            .compactMap { $0.text("Content") }.joined(separator: "\n") ?? ""
        line.name = product?.words("Name") ?? ""
        line.details = product?.text("Description") ?? ""
        line.articleNumber = product?.text("SellerAssignedID") ?? ""
        let quantity = delivery?.child("BilledQuantity")
        line.quantity = EInvoiceValue.decimal(quantity?.text)
        line.unitCode = quantity?.attributes["unitCode"] ?? ""
        let price = agreement?.child("NetPriceProductTradePrice")
        line.unitPrice = EInvoiceValue.decimal(price?.text("ChargeAmount"))
        line.priceQuantity = EInvoiceValue.decimal(price?.text("BasisQuantity")).flatMap { $0 > 0 ? $0 : nil } ?? 1
        let tax = settlement?.child("ApplicableTradeTax")
        line.vatCategory = tax?.text("CategoryCode").flatMap(VATCategory.init)
        line.vatRate = EInvoiceValue.decimal(tax?.text("RateApplicablePercent") ?? tax?.text("ApplicablePercent"))
        line.period = period(settlement?.child("BillingSpecifiedPeriod"))
        line.adjustments = settlement?.children("SpecifiedTradeAllowanceCharge").compactMap { adjustment($0, currency: currency) } ?? []
        let summation = settlement?.child(
            "SpecifiedTradeSettlementLineMonetarySummation", "SpecifiedTradeSettlementMonetarySummation")
        line.total = EInvoiceValue.money(summation?.text("LineTotalAmount"), in: currency)
        return line
    }

    private func adjustment(_ element: XMLTree, currency: Currency) -> ReceivedInvoice.Adjustment? {
        guard let amount = EInvoiceValue.money(element.text("ActualAmount"), in: currency) else { return nil }
        return .init(
            isCharge: EInvoiceValue.boolean(element.text("ChargeIndicator", "Indicator") ?? element.text("ChargeIndicator")),
            reason: element.text("Reason") ?? "",
            percent: EInvoiceValue.decimal(element.text("CalculationPercent")),
            amount: amount)
    }

    private func shippingCharge(_ element: XMLTree, currency: Currency) -> ReceivedInvoice.Adjustment? {
        guard let amount = EInvoiceValue.money(element.text("AppliedAmount"), in: currency) else { return nil }
        return .init(isCharge: true, reason: element.text("Description") ?? "", percent: nil, amount: amount)
    }

    private func tax(_ element: XMLTree, currency: Currency) -> ReceivedInvoice.Tax {
        ReceivedInvoice.Tax(
            category: element.text("CategoryCode").flatMap(VATCategory.init),
            rate: EInvoiceValue.decimal(element.text("RateApplicablePercent") ?? element.text("ApplicablePercent")),
            base: EInvoiceValue.money(element.text("BasisAmount"), in: currency),
            amount: EInvoiceValue.money(element.text("CalculatedAmount"), in: currency),
            exemptionReason: element.text("ExemptionReason") ?? "")
    }

    private func payments(_ settlement: XMLTree) -> [ReceivedInvoice.Payment] {
        let reference = settlement.text("PaymentReference") ?? ""
        let mandate = settlement.children("SpecifiedTradePaymentTerms").lazy.compactMap { $0.text("DirectDebitMandateID") }.first ?? ""
        return settlement.children("SpecifiedTradeSettlementPaymentMeans").map { means in
            let account = means.child("PayeePartyCreditorFinancialAccount")
            return ReceivedInvoice.Payment(
                method: .init(code: means.text("TypeCode")),
                description: means.text("Information") ?? "",
                iban: IBAN.normalized(account?.text("IBANID") ?? account?.text("ProprietaryID") ?? ""),
                bic: means.text("PayeeSpecifiedCreditorFinancialInstitution", "BICID") ?? "",
                accountName: account?.text("AccountName") ?? "",
                reference: reference,
                mandate: mandate,
                debitedIBAN: IBAN.normalized(means.text("PayerPartyDebtorFinancialAccount", "IBANID") ?? ""))
        }
    }

    /// The structured discount of ZUGFeRD EXTENDED.
    private func discountTerms(_ terms: XMLTree) -> ReceivedInvoice.EarlyPayment? {
        guard let discount = terms.child("ApplicableTradePaymentDiscountTerms"),
              let measure = discount.child("BasisPeriodMeasure"), measure.attributes["unitCode"] ?? "DAY" == "DAY",
              let days = EInvoiceValue.decimal(measure.text), (0...3650).contains(days),
              let percent = EInvoiceValue.decimal(discount.text("CalculationPercent")), percent > 0
        else { return nil }
        return .init(
            days: NSDecimalNumber(decimal: days).intValue, percent: percent,
            base: EInvoiceValue.decimal(discount.text("BasisAmount")))
    }

    private func totals(_ element: XMLTree, currency: Currency) -> ReceivedInvoice.Totals {
        func amount(_ name: String) -> Money? { EInvoiceValue.money(element.text(name), in: currency) }
        let taxTotals = element.children("TaxTotalAmount")
        let tax = taxTotals.first { $0.attributes["currencyID"] == currency.code } ?? taxTotals.first
        return ReceivedInvoice.Totals(
            lines: amount("LineTotalAmount"), allowances: amount("AllowanceTotalAmount"), charges: amount("ChargeTotalAmount"),
            net: amount("TaxBasisTotalAmount"), tax: EInvoiceValue.money(tax?.text, in: currency),
            gross: amount("GrandTotalAmount"), rounding: amount("RoundingAmount"), prepaid: amount("TotalPrepaidAmount"),
            payable: amount("DuePayableAmount") ?? amount("GrandTotalAmount"))
    }

    private func attachment(_ element: XMLTree) -> ReceivedInvoice.Attachment? {
        let binary = element.child("AttachmentBinaryObject")
        let link = element.text("URIID") ?? ""
        guard binary != nil || !link.isEmpty else { return nil }
        return .init(
            id: documentID(element), title: element.text("Name") ?? "",
            fileName: binary?.attributes["filename"] ?? "", mimeType: binary?.attributes["mimeCode"] ?? "",
            data: EInvoiceValue.attachment(binary?.text), link: link)
    }
}
