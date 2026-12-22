import PDFKit
import QuickLook
import UIKit
import PayDayCore
import MidgarCore

/// A file that is no invoice, readable all the same: who signed it on top, and below it what they signed.
final class ReceivedDocumentViewController: UIViewController {
    private let document: OpenedDocument
    private let header = UIStackView()
    private let content = UIView()
    private lazy var stack = UIStackView(arrangedSubviews: [header, content])
    private lazy var besideConstraints = [
        header.widthAnchor.constraint(equalTo: stack.widthAnchor, multiplier: 0.36), content.heightAnchor.constraint(equalTo: stack.heightAnchor),
    ]
    private var preview: PreviewFile?
    private var finishedSomething = false
    private weak var origin: UIViewController?

    init(_ document: OpenedDocument) {
        self.document = document
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The viewer in the navigation bar it is always shown with, on top of whatever is open.
    static func screen(for document: OpenedDocument) -> UINavigationController {
        let navigation = UINavigationController(rootViewController: ReceivedDocumentViewController(document))
        navigation.modalPresentationStyle = .pageSheet
        return navigation
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = document.envelope.contentName
        view.backgroundColor = DesignSystem.Color.background
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        navigationItem.rightBarButtonItem = shareButton()
        buildLayout()
        embedContent()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        origin = navigationController?.presentingViewController
        MidgarSignals.noteScreen("document", feature: true)
        MidgarSignals.noteValue()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard navigationController?.isBeingDismissed == true else { return }
        ReviewPrompt.note(finishedSomething ? .good(.completion) : .minor(.completion), from: origin)
    }

    /// The header moves beside the file where the window is too low to spare its height.
    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let isLow = view.bounds.height < 480 && view.bounds.width > view.bounds.height && !header.arrangedSubviews.isEmpty
        stack.axis = isLow ? .horizontal : .vertical
        stack.alignment = isLow ? .top : .fill
        besideConstraints.forEach { $0.isActive = isLow }
    }

    private func buildLayout() {
        header.axis = .vertical
        header.spacing = DesignSystem.Spacing.s
        header.isLayoutMarginsRelativeArrangement = true
        header.directionalLayoutMargins = .init(top: DesignSystem.Spacing.s, leading: DesignSystem.Spacing.m, bottom: DesignSystem.Spacing.s, trailing: DesignSystem.Spacing.m)
        let signatures = document.envelope.signatures
        if !signatures.isEmpty {
            header.addArrangedSubview(SignatureRow(signatures, isCard: true) { [weak self] in
                self?.present(SignatureDetailsViewController.screen(for: signatures), animated: true)
            })
        }
        if let note { header.addArrangedSubview(note) }
        header.isHidden = header.arrangedSubviews.isEmpty
        header.setContentHuggingPriority(.required, for: .vertical)
        view.addSubview(stack)
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    /// Why the file is not laid out as an invoice. A signed file needs no such excuse, unless it stays locked.
    private var note: UIView? {
        guard let reason = document.reason, !document.envelope.isWrapped || reason == .lockedPDF,
              let text = Self.explanation(of: reason) else { return nil }
        return ReceivedNoteRow(text, symbol: "info.circle", color: DesignSystem.Color.secondary)
    }

    private static func explanation(of reason: EInvoiceFile.Failure) -> String? {
        switch reason {
        case .plainPDF:
            return String(localized: "This PDF has no invoice data in it. An e-invoice is an XML file, or a PDF with the XML inside (ZUGFeRD or Factur-X).",
                          comment: "Note over a PDF that is no e-invoice")
        case .lockedPDF:
            return String(localized: "This PDF is locked. Enter its password to read it.", comment: "Note over a PDF that needs a password")
        case .notAnInvoice:
            return String(localized: "Pay Day doesn't know this XML format, so here is everything in it.", comment: "Note over the contents of an XML file")
        default:
            return nil
        }
    }

    private func embedContent() {
        switch document.content {
        case .pdf:
            let pages = PDFView()
            pages.backgroundColor = .clear
            pages.autoScales = true
            pages.document = PDFDocument(data: document.envelope.content)
            pages.accessibilityIdentifier = "document.pages"
            content.addSubview(pages)
            pages.pinEdges(to: content)
        case .xml(let tree):
            let outline = XMLOutlineViewController(tree)
            navigationItem.searchController = outline.search
            navigationItem.hidesSearchBarWhenScrolling = false
            embed(outline)
        case .message(let message):
            let letter = MailMessageView(message) { [weak self] in
                EInvoiceOpener.shared.openEnclosed($0.data, named: $0.name, over: self)
            }
            content.addSubview(letter)
            letter.pinEdges(to: content)
        case .other:
            guard let file = PreviewFile(document.envelope.content, named: document.envelope.contentName, mimeType: "") else { return }
            preview = file
            let viewer = QLPreviewController()
            viewer.dataSource = file
            embed(viewer)
        }
    }

    private func embed(_ child: UIViewController) {
        addChild(child)
        content.addSubview(child.view)
        child.view.pinEdges(to: content)
        child.didMove(toParent: self)
    }

    private func shareButton() -> UIBarButtonItem {
        let icon = UIImage(systemName: "square.and.arrow.up")
        let envelope = document.envelope
        let button = envelope.isWrapped
            ? UIBarButtonItem(image: icon, menu: UIMenu(children: [
                UIAction(title: ReceivedText.shareUnsigned, image: UIImage(systemName: "doc")) { [weak self] _ in
                    self?.share(envelope.content, named: envelope.contentName)
                },
                UIAction(title: ReceivedText.shareOriginal, image: UIImage(systemName: "doc.badge.arrow.up")) { [weak self] _ in
                    self?.share(envelope.data, named: envelope.name)
                },
            ]))
            : UIBarButtonItem(image: icon, primaryAction: UIAction { [weak self] _ in self?.share(envelope.data, named: envelope.name) })
        button.accessibilityLabel = String(localized: "Share")
        button.accessibilityIdentifier = "document.share"
        return button
    }

    private func share(_ data: Data, named name: String) {
        guard let url = TemporaryFile.write(data, named: name, mimeType: document.envelope.mimeType, for: .sharing) else { return }
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        sheet.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItem
        sheet.completionWithItemsHandler = { [weak self] _, completed, _, _ in
            if completed { self?.finishedSomething = true }
        }
        present(sheet, animated: true)
    }
}

/// One file for the system's preview, written out for as long as it is shown.
final class PreviewFile: NSObject, QLPreviewControllerDataSource {
    private let url: URL

    init?(_ data: Data, named name: String, mimeType: String) {
        guard let url = TemporaryFile.write(data, named: name, mimeType: mimeType, for: .previewing) else { return nil }
        self.url = url
    }

    func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }

    func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem { url as NSURL }
}
