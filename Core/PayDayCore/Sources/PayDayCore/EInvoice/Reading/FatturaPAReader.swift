import Foundation

/// Reads Italy's e-invoice, FatturaPA, in the ordinary and the simplified form. One file may carry several invoices from
/// the same sender to the same buyer.
struct FatturaPAReader {
    private let root: XMLTree
    private let header: XMLTree?
    private let isSimplified: Bool

    init(root: XMLTree) {
        self.root = root
        header = root.child("FatturaElettronicaHeader")
        isSimplified = root.name == "FatturaElettronicaSemplificata"
    }

    func invoices() -> [ReceivedInvoice] {
        root.children("FatturaElettronicaBody").compactMap(invoice)
    }

    private func invoice(_ body: XMLTree) -> ReceivedInvoice? {
        guard let general = body.descendant("DatiGenerali", "DatiGeneraliDocumento") else { return nil }
        let currency = EInvoiceValue.currency(general.text("Divisa"))
        var invoice = ReceivedInvoice(
            syntax: .fatturaPA,
            format: .fatturaPA(root.attributes["versione"] ?? header?.text("DatiTrasmissione", "FormatoTrasmissione")),
            kind: Self.kind(general.text("TipoDocumento")), currency: currency)
        invoice.number = general.words("Numero") ?? ""
        invoice.issueDate = EInvoiceValue.date(general.text("Data"))
        invoice.seller = participant(header?.child("CedentePrestatore"))
        invoice.buyer = participant(header?.child("CessionarioCommittente"))
        invoice.notes = [general.children("Causale").map(\.text).filter { !$0.isEmpty }.joined(separator: "\n")].filter { !$0.isEmpty }
        invoice.references = references(body)
        invoice.officialCodes = officialCodes(body, general: general)
        invoice.lines = isSimplified
            ? body.children("DatiBeniServizi").map { simplifiedLine($0, currency: currency) }
            : (body.child("DatiBeniServizi")?.children("DettaglioLinee") ?? []).map { line($0, currency: currency) }
        invoice.taxes = isSimplified
            ? body.children("DatiBeniServizi").compactMap { simplifiedTax($0, currency: currency) }
            : (body.child("DatiBeniServizi")?.children("DatiRiepilogo") ?? []).map { tax($0, currency: currency) }
        let afterTax = afterTax(general, on: sumWithVAT(body, currency: currency), currency: currency)
        invoice.adjustments = charges(body, general: general, currency: currency) + afterTax
        invoice.totals = totals(body, general: general, afterTax: afterTax, currency: currency)
        addPayments(of: body, to: &invoice)
        invoice.statesPaid = isPaidOnTheSpot(invoice)
        invoice.attachments = body.children("Allegati").compactMap(attachment)
        return invoice
    }

    /// The tax office's document types. `TD16` to `TD23` and `TD28` are written by the buyer, for what a seller abroad
    /// or a seller under reverse charge left without VAT.
    private static func kind(_ type: String?) -> ReceivedInvoice.Kind {
        switch type {
        case "TD02", "TD03": return .prepayment
        case "TD04", "TD08": return .creditNote
        case "TD05", "TD09": return .debitNote
        case "TD16", "TD17", "TD18", "TD19", "TD20", "TD21", "TD22", "TD23", "TD28": return .selfBilled
        default: return .invoice
        }
    }

    /// The simplified form leaves out a level or two, so every value is looked for where either form puts it.
    private func participant(_ element: XMLTree?) -> ReceivedInvoice.Participant {
        guard let element else { return .init() }
        var party = ReceivedInvoice.Participant()
        let identity = element.child("DatiAnagrafici", "IdentificativiFiscali") ?? element
        let names = identity.child("Anagrafica") ?? element.child("AltriDatiIdentificativi") ?? element
        party.name = names.words("Denominazione")
            ?? [names.words("Titolo"), names.words("Nome"), names.words("Cognome")].compactMap(\.self).joined(separator: " ")
        let country = identity.words("IdFiscaleIVA", "IdPaese") ?? ""
        party.vatID = (identity.words("IdFiscaleIVA", "IdCodice")).map { country + $0 } ?? ""
        party.taxNumber = identity.words("CodiceFiscale").flatMap { country + $0 == party.vatID ? nil : $0 } ?? ""
        if let office = element.child("Sede") ?? names.child("Sede") {
            let street = [office.words("Indirizzo"), office.words("NumeroCivico")].compactMap(\.self).joined(separator: " ")
            party.addressLines = street.isEmpty ? [] : [street]
            party.countryCode = office.words("Nazione") ?? ""
            party.postalCode = office.words("CAP").flatMap { party.countryCode != "IT" && $0 == "00000" ? nil : $0 } ?? ""
            party.city = [office.words("Comune"), office.words("Provincia").map { "(\($0))" }].compactMap(\.self).joined(separator: " ")
        }
        party.phone = element.words("Contatti", "Telefono") ?? ""
        party.email = element.words("Contatti", "Email") ?? ""
        return party
    }

    private func references(_ body: XMLTree) -> ReceivedInvoice.References {
        var references = ReceivedInvoice.References()
        let general = body.child("DatiGenerali")
        func numbers(_ element: String, _ number: String = "IdDocumento") -> [String] {
            Self.unique((general?.children(element) ?? []).compactMap { $0.words(number) })
        }
        references.order = numbers("DatiOrdineAcquisto").joined(separator: ", ")
        references.contract = (numbers("DatiContratto") + numbers("DatiConvenzione")).joined(separator: ", ")
        references.deliveryNote = numbers("DatiDDT", "NumeroDDT").joined(separator: ", ")
        references.precedingInvoices = numbers("DatiFattureCollegate")
        if let corrected = general?.descendant("DatiGeneraliDocumento", "DatiFatturaRettificata")?.words("NumeroFR") {
            references.precedingInvoices = [corrected]
        }
        return references
    }

    private func officialCodes(_ body: XMLTree, general: XMLTree) -> [ReceivedInvoice.OfficialCode] {
        let documents = body.child("DatiGenerali")?.children ?? []
        let transmission = header?.child("DatiTrasmissione")
        let recipient = transmission?.words("CodiceDestinatario").flatMap { $0 == "0000000" ? nil : $0 }
        let regime = header?.words("CedentePrestatore", "DatiAnagrafici", "RegimeFiscale") ?? header?.words("CedentePrestatore", "RegimeFiscale")
        let codes: [(String, [String])] = [
            ("Tipo documento", [OfficialNames.described(general.text("TipoDocumento"), in: OfficialNames.italianDocumentTypes)].compactMap(\.self)),
            ("Regime fiscale", [OfficialNames.described(regime, in: OfficialNames.italianTaxRegimes)].compactMap(\.self)),
            ("CIG", documents.compactMap { $0.words("CodiceCIG") }),
            ("CUP", documents.compactMap { $0.words("CodiceCUP") }),
            ("Codice destinatario", [recipient].compactMap(\.self)),
            ("PEC", [transmission?.words("PECDestinatario")].compactMap(\.self)),
        ]
        return codes.filter { !$0.1.isEmpty }.map { .init(name: $0.0, value: Self.unique($0.1).joined(separator: ", ")) }
    }

    /// Lines that only carry a sentence, such as the number of a delivery note, come with a price and a total of zero.
    private func line(_ element: XMLTree, currency: Currency) -> ReceivedInvoice.Line {
        var line = ReceivedInvoice.Line()
        line.id = element.text("NumeroLinea") ?? ""
        line.name = element.words("Descrizione") ?? ""
        line.articleNumber = element.children("CodiceArticolo").compactMap { $0.words("CodiceValore") }.joined(separator: ", ")
        line.period = period(element)
        line.note = element.children("AltriDatiGestionali").compactMap(managementNote).joined(separator: "\n")
        let price = EInvoiceValue.decimal(element.text("PrezzoUnitario"))
        let total = EInvoiceValue.money(element.text("PrezzoTotale"), in: currency)
        line.isCounted = price != 0 || !(total?.isZero ?? true)
        guard line.isCounted else { return line }
        line.quantity = EInvoiceValue.decimal(element.text("Quantita"))
        line.unitCode = element.words("UnitaMisura") ?? ""
        line.unitPrice = price
        line.total = total
        (line.vatCategory, line.vatRate) = (Self.category(element.text("Natura")), EInvoiceValue.decimal(element.text("AliquotaIVA")))
        line.adjustments = element.children("ScontoMaggiorazione").compactMap {
            adjustment($0, base: (price ?? 0) * (line.quantity ?? 1), units: line.quantity ?? 1, currency: currency)
        }
        return line
    }

    private func managementNote(_ element: XMLTree) -> String? {
        let value = element.words("RiferimentoTesto") ?? element.words("RiferimentoNumero") ?? element.words("RiferimentoData")
        return value.map { [element.words("TipoDato"), $0].compactMap(\.self).joined(separator: ": ") }
    }

    private func period(_ element: XMLTree) -> ReceivedInvoice.Period? {
        let period = ReceivedInvoice.Period(
            start: EInvoiceValue.date(element.text("DataInizioPeriodo")), end: EInvoiceValue.date(element.text("DataFinePeriodo")))
        return period.start == nil && period.end == nil ? nil : period
    }

    /// The simplified form states what a thing costs with its VAT, and the VAT as an amount or as a rate.
    private func simplifiedLine(_ element: XMLTree, currency: Currency) -> ReceivedInvoice.Line {
        var line = ReceivedInvoice.Line()
        line.name = element.words("Descrizione") ?? ""
        line.total = EInvoiceValue.money(element.text("Importo"), in: currency)
        line.vatRate = EInvoiceValue.decimal(element.text("DatiIVA", "Aliquota"))
        line.vatCategory = Self.category(element.text("Natura"))
        return line
    }

    private func simplifiedTax(_ element: XMLTree, currency: Currency) -> ReceivedInvoice.Tax? {
        let amount = EInvoiceValue.money(element.text("DatiIVA", "Imposta"), in: currency)
        guard amount != nil || element.text("Natura") != nil else { return nil }
        return .init(
            category: Self.category(element.text("Natura")), rate: EInvoiceValue.decimal(element.text("DatiIVA", "Aliquota")),
            base: nil, amount: amount, exemptionReason: Self.exemption(element))
    }

    /// Discounts and surcharges on the total with VAT, as an amount or as a share of `sum`, and how that total was rounded.
    private func afterTax(_ general: XMLTree, on sum: Money?, currency: Currency) -> [ReceivedInvoice.Adjustment] {
        let discounts = general.children("ScontoMaggiorazione").compactMap { element -> ReceivedInvoice.Adjustment? in
            var found = adjustment(element, base: sum?.amount, units: 1, currency: currency)
            found?.step = .gross
            return found
        }
        guard let rounding = EInvoiceValue.money(general.text("Arrotondamento"), in: currency), !rounding.isZero else { return discounts }
        let amount = Money(rounding: rounding.amount.magnitude, in: currency)
        return discounts + [.init(isCharge: !rounding.isNegative, reason: "Arrotondamento", percent: nil, amount: amount, step: .gross)]
    }

    /// What is added before VAT: the share for the sender's pension fund that Italian professionals charge, and expenses.
    private func charges(_ body: XMLTree, general: XMLTree, currency: Currency) -> [ReceivedInvoice.Adjustment] {
        let funds = general.children("DatiCassaPrevidenziale").compactMap { fund -> ReceivedInvoice.Adjustment? in
            guard let amount = EInvoiceValue.money(fund.text("ImportoContributoCassa"), in: currency) else { return nil }
            let name = ["Cassa previdenziale", fund.words("TipoCassa")].compactMap(\.self).joined(separator: " ")
            return .init(isCharge: true, reason: name, percent: EInvoiceValue.decimal(fund.text("AlCassa")), amount: amount)
        }
        let summary = body.child("DatiBeniServizi")?.children("DatiRiepilogo") ?? []
        let expenses = EInvoiceValue.sum(summary.compactMap { EInvoiceValue.decimal($0.text("SpeseAccessorie")) }, in: currency)
        let extra = expenses.flatMap { $0.isZero ? nil : ReceivedInvoice.Adjustment(isCharge: true, reason: "Spese accessorie", percent: nil, amount: $0) }
        return funds + [extra].compactMap(\.self)
    }

    /// A discount (`SC`) or a surcharge (`MG`), stated as an amount for each unit or as a share of the price.
    private func adjustment(_ element: XMLTree, base: Decimal?, units: Decimal, currency: Currency) -> ReceivedInvoice.Adjustment? {
        let percent = EInvoiceValue.decimal(element.text("Percentuale"))
        let stated = EInvoiceValue.decimal(element.text("Importo")).map { $0 * units }
        guard let amount = stated ?? percent.flatMap({ share in base.map { $0 * share / 100 } }), amount != 0,
              amount.magnitude <= EInvoiceValue.largestAmount
        else { return nil }
        return .init(isCharge: element.text("Tipo") == "MG", reason: "", percent: percent, amount: Money(rounding: amount, in: currency))
    }

    private func tax(_ element: XMLTree, currency: Currency) -> ReceivedInvoice.Tax {
        .init(
            category: Self.category(element.text("Natura")), rate: EInvoiceValue.decimal(element.text("AliquotaIVA")),
            base: EInvoiceValue.money(element.text("ImponibileImporto"), in: currency),
            amount: EInvoiceValue.money(element.text("Imposta"), in: currency), exemptionReason: Self.exemption(element))
    }

    private static func exemption(_ element: XMLTree) -> String {
        guard let code = element.words("Natura") else { return "" }
        return element.words("RiferimentoNormativo").map { "\(code): \($0)" }
            ?? OfficialNames.described(code, in: OfficialNames.italianExemptions) ?? code
    }

    /// The tax office's reasons for a line without VAT.
    private static func category(_ code: String?) -> VATCategory? {
        guard let code else { return nil }
        switch code {
        case "N3.1": return .export
        case "N3.2": return .intraCommunity
        case let code where code.hasPrefix("N3"): return .zeroRated
        case "N4": return .exempt
        case let code where code.hasPrefix("N6"): return .reverseCharge
        default: return .outsideScope
        }
    }

    /// The amounts of `field` in the summary of each VAT rate.
    private func summed(_ field: String, _ body: XMLTree, currency: Currency) -> Money? {
        let summary = body.child("DatiBeniServizi")?.children("DatiRiepilogo") ?? []
        return EInvoiceValue.sum(summary.compactMap { EInvoiceValue.decimal($0.text(field)) }, in: currency)
    }

    private func sumWithVAT(_ body: XMLTree, currency: Currency) -> Money? {
        guard !isSimplified else {
            return EInvoiceValue.sum(body.children("DatiBeniServizi").compactMap { EInvoiceValue.decimal($0.text("Importo")) }, in: currency)
        }
        let parts = [summed("ImponibileImporto", body, currency: currency), summed("Imposta", body, currency: currency)]
        return EInvoiceValue.sum(parts.compactMap { $0?.amount }, in: currency)
    }

    /// The file states the total of the document but not what is left to pay, which is less when the buyer keeps back
    /// income tax or pays the VAT to the tax office itself.
    private func totals(
        _ body: XMLTree, general: XMLTree, afterTax: [ReceivedInvoice.Adjustment], currency: Currency
    ) -> ReceivedInvoice.Totals {
        var totals = ReceivedInvoice.Totals()
        if !isSimplified {
            totals.net = summed("ImponibileImporto", body, currency: currency)
            totals.tax = summed("Imposta", body, currency: currency)
        }
        totals.stampDuty = EInvoiceValue.money(general.text("DatiBollo", "ImportoBollo"), in: currency).flatMap(Self.unlessZero)
        totals.afterTax = EInvoiceValue.sum(afterTax.map { $0.isCharge ? $0.amount.amount : -$0.amount.amount }, in: currency)
            .flatMap(Self.unlessZero)
        totals.withheld = EInvoiceValue.sum(
            general.children("DatiRitenuta").compactMap { EInvoiceValue.decimal($0.text("ImportoRitenuta")) }, in: currency
        ).flatMap(Self.unlessZero)
        totals.vatPaidByBuyer = EInvoiceValue.sum(
            (body.child("DatiBeniServizi")?.children("DatiRiepilogo") ?? []).filter { $0.text("EsigibilitaIVA") == "S" }
                .compactMap { EInvoiceValue.decimal($0.text("Imposta")) }, in: currency
        ).flatMap(Self.unlessZero)
        let sum = sumWithVAT(body, currency: currency)
        let stated = isSimplified ? nil : EInvoiceValue.money(general.text("ImportoTotaleDocumento"), in: currency)
        totals.gross = stated.map { totalBeforeWithholding($0, sum: sum, totals: totals) } ?? sum
        totals.isStampDutyCounted = isStampDutyCounted(totals, sum: sum)
        totals.payable = totals.gross.map { gross in
            Money(rounding: gross.amount - (totals.withheld?.amount ?? 0) - (totals.vatPaidByBuyer?.amount ?? 0), in: currency)
        }
        return totals
    }

    /// Some senders take the withheld tax off before they state the total. Such a total only adds up without that tax.
    private func totalBeforeWithholding(_ stated: Money, sum: Money?, totals: ReceivedInvoice.Totals) -> Money {
        guard let withheld = totals.withheld, let sum else { return stated }
        let optional = [totals.stampDuty, totals.afterTax]
        let isStatedWithout = !stated.agrees(with: sum, countingAnyOf: optional) && stated.agrees(with: sum - withheld, countingAnyOf: optional)
        return isStatedWithout ? stated + withheld : stated
    }

    private func isStampDutyCounted(_ totals: ReceivedInvoice.Totals, sum: Money?) -> Bool {
        guard let duty = totals.stampDuty, let gross = totals.gross, let sum else { return false }
        return !gross.agrees(with: sum, countingAnyOf: [totals.afterTax]) && gross.agrees(with: sum + duty, countingAnyOf: [totals.afterTax])
    }

    private static func unlessZero(_ amount: Money) -> Money? {
        amount.isZero ? nil : amount
    }

    /// Cash and cards named with no later day to pay are how shops and hotels invoice what was paid at the counter.
    private func isPaidOnTheSpot(_ invoice: ReceivedInvoice) -> Bool {
        guard !invoice.payments.isEmpty, invoice.payments.allSatisfy({ $0.method == .cash || $0.method == .card }) else { return false }
        return invoice.dueDate.map { due in invoice.issueDate.map { due <= $0 } ?? false } ?? true
    }

    /// Several payments are parts of the amount due when together they make it, and ways to choose from when each one
    /// is all of it.
    private func addPayments(of body: XMLTree, to invoice: inout ReceivedInvoice) {
        let details = body.children("DatiPagamento").flatMap { $0.children("DettaglioPagamento") }
        invoice.payments = details.map(payment)
        let parts = details.compactMap { detail -> ReceivedInvoice.Installment? in
            guard let amount = EInvoiceValue.money(detail.text("ImportoPagamento"), in: invoice.currency) else { return nil }
            return .init(dueDate: dueDate(detail), amount: amount)
        }
        invoice.dueDate = details.compactMap(dueDate).min()
        guard let due = invoice.totals.payable, let sum = EInvoiceValue.sum(parts.map(\.amount.amount), in: invoice.currency), !sum.isZero else { return }
        let areChoices = parts.count > 1 && parts.allSatisfy { $0.amount == parts[0].amount } && sum.amount.magnitude > due.amount.magnitude
        if areChoices {
            invoice.totals.payable = parts[0].amount
        } else {
            invoice.totals.payable = sum
            invoice.installments = parts.count > 1 ? parts : []
        }
    }

    private func dueDate(_ detail: XMLTree) -> CalendarDate? {
        if let date = EInvoiceValue.date(detail.text("DataScadenzaPagamento")) { return date }
        guard let start = EInvoiceValue.date(detail.text("DataRiferimentoTerminiPagamento")),
              let days = detail.text("GiorniTerminiPagamento").flatMap(Int.init), (0...3650).contains(days)
        else { return nil }
        return start.adding(days: days)
    }

    private func payment(_ element: XMLTree) -> ReceivedInvoice.Payment {
        let code = element.text("ModalitaPagamento") ?? ""
        return ReceivedInvoice.Payment(
            method: Self.method(code), description: OfficialNames.italianPayments[code] ?? "",
            iban: IBAN.normalized(element.text("IBAN") ?? ""), bic: element.words("BIC") ?? "",
            accountName: element.words("Beneficiario") ?? "", reference: element.words("CodicePagamento") ?? "")
    }

    private static func method(_ code: String) -> ReceivedInvoice.Payment.Method {
        switch code {
        case "MP05": return .transfer
        case "MP09", "MP10", "MP11", "MP16", "MP17", "MP19", "MP20", "MP21": return .directDebit
        case "MP08": return .card
        case "MP01", "MP04": return .cash
        default: return .other
        }
    }

    private func attachment(_ element: XMLTree) -> ReceivedInvoice.Attachment? {
        guard let data = EInvoiceValue.attachment(element.text("Attachment")), !data.isEmpty else { return nil }
        let name = element.words("NomeAttachment") ?? ""
        let format = (element.words("FormatoAttachment") ?? "").lowercased()
        return .init(
            title: element.words("DescrizioneAttachment") ?? "",
            fileName: name.contains(".") || format.isEmpty ? name : "\(name).\(format)",
            mimeType: format == "pdf" ? "application/pdf" : "", data: data)
    }

    private static func unique(_ values: [String]) -> [String] {
        values.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }
}
