import UIKit
import UniformTypeIdentifiers
import PayDayCore

/// A document on its way into another app by drag and drop: the PDF, with the e-invoice in it for a Pro seller in Europe.
enum DocumentDrag {
    @MainActor
    static func provider(for document: Invoice) -> NSItemProvider {
        let provider = NSItemProvider()
        let isPro = ProAccess.shared.isPro
        let style = InvoicePDFRenderer.Style.own(isPro: isPro)
        provider.suggestedName = fileName(of: document)
        provider.registerDataRepresentation(forTypeIdentifier: UTType.pdf.identifier, visibility: .all) { deliver in
            let deliver = Delivery(deliver)
            Task.detached(priority: .userInitiated) {
                let page = InvoicePDFRenderer(style: style).render(document)
                guard isPro, document.followsEInvoiceRules else { return deliver.send(page) }
                let profile = (try? await BusinessRepository.shared.load())?.defaultEInvoiceProfile ?? .en16931
                deliver.send(FacturXEmbedder(profile: profile).embed(invoice: document, visualPDF: page).pdf)
            }
            return nil
        }
        return provider
    }

    /// A name safe to use for a file, made from the document's number: "2026/014" is not a folder.
    static func fileName(of document: Invoice) -> String {
        let disallowed = CharacterSet(charactersIn: "/\\:").union(.controlCharacters)
        let sanitized = String(document.number.unicodeScalars.map { disallowed.contains($0) ? "-" : Character($0) })
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return sanitized.isEmpty ? "invoice-\(document.id.prefix(8))" : sanitized
    }

    /// The drop's own callback, which the item provider allows to be called once from any thread.
    private struct Delivery: @unchecked Sendable {
        private let deliver: (Data?, (any Error)?) -> Void
        init(_ deliver: @escaping (Data?, (any Error)?) -> Void) { self.deliver = deliver }
        func send(_ data: Data) { deliver(data, nil) }
    }
}
