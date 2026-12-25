import UIKit
import UniformTypeIdentifiers
import PayDayCore
import MidgarCore

/// Every way a file comes in: picked in the app, handed over by Mail or Files, or the example.
@MainActor
final class EInvoiceOpener: NSObject, UIDocumentPickerDelegate {
    static let shared = EInvoiceOpener()

    private weak var presenter: UIViewController?

    func pick(from presenter: UIViewController?) {
        guard let presenter else { return }
        self.presenter = presenter
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: Self.readableTypes)
        picker.delegate = self
        presenter.present(picker, animated: true)
    }

    /// XML, PDF, e-mails and signed files. The system names no type for the last two that holds on every phone, so each
    /// ending counts as whatever type this phone gives it: this app's own, or the one of another app.
    static var readableTypes: [UTType] {
        ([.xml, .pdf, .emailMessage] + (["eml"] + FileEnvelope.signedEndings).compactMap { UTType(filenameExtension: $0) }).reduce(into: []) {
            if !$0.contains($1) { $0.append($1) }
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        open(url, over: presenter)
    }

    /// Opens the file at `url` on top of whatever `presenter` shows, and keeps an invoice with the others.
    func open(_ url: URL, over presenter: UIViewController?) {
        Task { [weak presenter] in await show(await OpenedFile.open(url), over: presenter) }
    }

    /// Opens a file that came inside another one, such as the attachment of an e-mail.
    func openEnclosed(_ data: Data, named name: String, over presenter: UIViewController?) {
        Task { [weak presenter] in await show(await OpenedFile.openEnclosed(data, name: name), over: presenter) }
    }

    private func show(_ outcome: Result<OpenedFile, EInvoiceFile.Failure>, over presenter: UIViewController?) async {
        switch outcome {
        case .success(.invoice(let file)):
            MidgarLog.info(
                "opened a received e-invoice: \(file.invoice.syntax.rawValue), \(file.invoice.format.name ?? "unnamed"), \(file.invoices.count) in the file, \(file.envelope.signatures.count) signatures",
                category: .einvoice)
            await show(file, over: presenter)
        case .success(.document(let document)):
            MidgarLog.info(
                "opened a file that is no invoice: \(document.envelope.mimeType), \(document.envelope.signatures.count) signatures", category: .einvoice)
            Haptics.success()
            present(ReceivedDocumentViewController.screen(for: document), over: presenter)
        case .failure(let failure):
            MidgarLog.notice("a received file could not be read: \(failure)", category: .einvoice)
            explain(failure, over: presenter)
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
        guard let file = ExampleEInvoice.file(for: .current) else { return }
        present(ReceivedInvoiceViewController.screen(for: file, kept: nil), over: presenter)
    }

    private func show(_ file: EInvoiceFile, over presenter: UIViewController?) async {
        let kept: ReceivedRepository.Kept?
        do { kept = try await ReceivedRepository.shared.keep(file) } catch {
            MidgarLog.failure(.storage, .unknown, "keeping a received invoice failed: \(error)", category: .db)
            kept = nil
        }
        Haptics.success()
        if let kept, let pad = presenter?.view.window?.rootViewController?.appRoot as? PadRootViewController, pad.presentedViewController == nil {
            return pad.showReceived(file, kept: kept)
        }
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
        case .signatureOnly:
            return (String(localized: "This is only a signature", comment: "Alert title"),
                    String(localized: "The file it belongs to travels separately. Open that one instead.", comment: "Alert message after opening a digital signature that has no document inside"))
        case .encrypted:
            return (String(localized: "This file is encrypted", comment: "Alert title"),
                    String(localized: "Only the person it was encrypted for can open it. Ask the sender for a file that is signed, not encrypted.", comment: "Alert message after opening an encrypted file"))
        case .unreadable, .plainPDF, .lockedPDF, .notAnInvoice:
            return (String(localized: "This file can't be read", comment: "Alert title"),
                    String(localized: "It is damaged or incomplete. Ask the sender to send it again.", comment: "Alert message after opening a broken file"))
        case .tooLarge:
            return (String(localized: "This file is too large", comment: "Alert title"),
                    String(localized: "Pay Day opens files of up to \(Int64(FileEnvelope.largestFile).formatted(.byteCount(style: .file))).", comment: "Alert message after opening a very large file; the argument is a size such as 60 MB"))
        case .inaccessible:
            return (String(localized: "This file can't be opened", comment: "Alert title"),
                    String(localized: "Save it to the Files app first, then open it from there.", comment: "Alert message when another app's file could not be read"))
        }
    }
}
