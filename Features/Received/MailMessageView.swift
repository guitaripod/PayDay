import UIKit
import PayDayCore

/// An e-mail that arrived as a file: who wrote it, the files that came with it, and its words.
///
/// The files stand above the words, because in certified mail the letter itself is one of them and the words are only
/// the operator's cover note.
final class MailMessageView: UIScrollView {
    init(_ message: MailMessage, onOpen: @escaping (MailMessage.Attachment) -> Void) {
        super.init(frame: .zero)
        alwaysBounceVertical = true
        accessibilityIdentifier = "document.message"
        let column = UIStackView(arrangedSubviews: [Self.envelope(message), Self.attachments(message, onOpen: onOpen), Self.words(message)].compactMap(\.self))
        column.axis = .vertical
        column.spacing = DesignSystem.Spacing.m
        embedColumn(column, maxWidth: ColumnWidth.form, insets: UIEdgeInsets(
            top: DesignSystem.Spacing.s, left: DesignSystem.Spacing.m, bottom: DesignSystem.Spacing.l, right: DesignSystem.Spacing.m))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// A message signed without its envelope names nobody, and gets no empty card for it.
    private static func envelope(_ message: MailMessage) -> UIView? {
        let rows: [(String, String)] = [
            (String(localized: "mail.from", defaultValue: "From", comment: "Line over an e-mail: who sent it"), message.from),
            (String(localized: "mail.to", defaultValue: "To", comment: "Line over an e-mail: who it was sent to"), message.to),
            (String(localized: "mail.date", defaultValue: "Date", comment: "Line over an e-mail: when it was sent"), message.date.map(SignatureText.moment) ?? ""),
        ].filter { !$0.1.isEmpty }
        guard !message.subject.isEmpty || !rows.isEmpty else { return nil }
        let card = ReceivedCard(message.subject.isEmpty ? nil : message.subject)
        card.rows.spacing = DesignSystem.Spacing.s
        for (name, value) in rows { card.add(ReceivedValueRow(name, value)) }
        return card
    }

    private static func attachments(_ message: MailMessage, onOpen: @escaping (MailMessage.Attachment) -> Void) -> UIView? {
        guard !message.attachments.isEmpty else { return nil }
        let card = ReceivedCard(String(localized: "Attachments", comment: "Title over the files inside a received invoice"))
        card.rows.spacing = DesignSystem.Spacing.s
        for attachment in message.attachments {
            card.add(ReceivedLinkRow(attachment.name, symbol: "paperclip") { _ in onOpen(attachment) })
        }
        return card
    }

    private static func words(_ message: MailMessage) -> UIView? {
        guard !message.text.isEmpty else { return nil }
        let text = UITextView()
        text.text = message.text
        text.font = DesignSystem.Typography.scaledSystem(16, .regular, relativeTo: .body)
        text.adjustsFontForContentSizeCategory = true
        text.textColor = DesignSystem.Color.label
        text.backgroundColor = .clear
        text.isEditable = false
        text.isScrollEnabled = false
        text.textContainerInset = .zero
        text.textContainer.lineFragmentPadding = 0
        text.dataDetectorTypes = [.link, .phoneNumber]
        text.accessibilityIdentifier = "document.words"
        return ReceivedCard().add(text)
    }
}
