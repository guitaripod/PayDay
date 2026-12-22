import UIKit
import UniformTypeIdentifiers
import PayDayCore
import MidgarCore

/// Every way a received e-invoice comes in: picked in the app, handed over by Mail or Files, or the example.
@MainActor
final class EInvoiceOpener: NSObject, UIDocumentPickerDelegate {
    static let shared = EInvoiceOpener()

    private weak var presenter: UIViewController?

    func pick(from presenter: UIViewController?) {
        guard let presenter else { return }
        self.presenter = presenter
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.xml, .pdf])
        picker.delegate = self
        presenter.present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        open(url, over: presenter)
    }

    /// Opens the file at `url` on top of whatever `presenter` shows, and keeps it with the others.
    func open(_ url: URL, over presenter: UIViewController?) {
        Task { [weak presenter] in
            let result = await EInvoiceFile.open(url)
            switch result {
            case .success(let file):
                MidgarLog.info("opened a received e-invoice: \(file.invoice.syntax.rawValue), \(file.invoice.format.name ?? "unnamed")", category: .einvoice)
                await show(file, over: presenter)
            case .failure(let failure):
                MidgarLog.notice("a received file is no e-invoice: \(failure)", category: .einvoice)
                explain(failure, over: presenter)
            }
        }
    }

    /// Opens a kept invoice again.
    func open(id: String, over presenter: UIViewController?) {
        Task { [weak presenter] in
            guard let (file, kept) = try? await ReceivedRepository.shared.file(id: id) else {
                return explain(.unreadable, over: presenter)
            }
            present(ReceivedInvoiceViewController.screen(for: file, kept: kept), over: presenter)
        }
    }

    /// Shows an e-invoice made up on the phone, for someone who has none at hand.
    func openExample(over presenter: UIViewController?) {
        guard let file = ExampleEInvoice.file() else { return }
        present(ReceivedInvoiceViewController.screen(for: file, kept: nil), over: presenter)
    }

    private func show(_ file: EInvoiceFile, over presenter: UIViewController?) async {
        let kept: ReceivedRepository.Kept?
        do { kept = try await ReceivedRepository.shared.keep(file) } catch {
            MidgarLog.failure(.storage, .unknown, "keeping a received invoice failed: \(error)", category: .db)
            kept = nil
        }
        Haptics.success()
        present(ReceivedInvoiceViewController.screen(for: file, kept: kept), over: presenter)
    }

    /// Presents on the frontmost screen, because a file can arrive while an editor or another invoice is open.
    private func present(_ screen: UIViewController, over presenter: UIViewController?) {
        var top = presenter?.view.window?.rootViewController ?? presenter
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        top?.present(screen, animated: true)
    }

    private func explain(_ failure: EInvoiceFile.Failure, over presenter: UIViewController?) {
        Haptics.warning()
        let (title, message) = Self.explanation(of: failure)
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default))
        present(alert, over: presenter)
    }

    static func explanation(of failure: EInvoiceFile.Failure) -> (title: String, message: String) {
        switch failure {
        case .plainPDF:
            return (String(localized: "This PDF is not an e-invoice", comment: "Alert title"),
                    String(localized: "It only shows an invoice. An e-invoice carries its data too: an XML file, or a PDF with the XML inside (ZUGFeRD or Factur-X).", comment: "Alert message after opening a PDF without invoice data"))
        case .lockedPDF:
            return (String(localized: "This PDF is locked", comment: "Alert title"),
                    String(localized: "Open it with its password, save a copy without one and open that.", comment: "Alert message after opening a PDF that needs a password"))
        case .notAnInvoice:
            return (String(localized: "This file is not an e-invoice", comment: "Alert title"),
                    String(localized: "Pay Day reads XRechnung, ZUGFeRD, Factur-X and Peppol invoices.", comment: "Alert message after opening an XML file that holds something else; the names stay as they are"))
        case .unreadable:
            return (String(localized: "This file can't be read", comment: "Alert title"),
                    String(localized: "It is damaged or incomplete. Ask the sender to send it again.", comment: "Alert message after opening a broken file"))
        case .tooLarge:
            return (String(localized: "This file is too large", comment: "Alert title"),
                    String(localized: "Pay Day opens e-invoices of up to 25 MB.", comment: "Alert message after opening a very large file"))
        case .inaccessible:
            return (String(localized: "This file can't be opened", comment: "Alert title"),
                    String(localized: "Save it to the Files app first, then open it from there.", comment: "Alert message when another app's file could not be read"))
        }
    }
}
