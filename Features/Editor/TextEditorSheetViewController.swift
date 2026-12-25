import UIKit

/// A small modal wrapping a multi-line text view, for fields like notes and
/// payment terms that outgrow a single-line alert field.
final class TextEditorSheetViewController: UIViewController {
    private let onSave: (String) -> Void
    private let initialText: String
    private let textView = UITextView()
    private let barFoot = BarFoot()

    init(title: String, text: String, onSave: @escaping (String) -> Void) {
        self.onSave = onSave
        self.initialText = text
        super.init(nibName: nil, bundle: nil)
        self.title = title
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = DesignSystem.Color.background
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .save, primaryAction: UIAction { [weak self] _ in self?.commit() })
        barFoot.attach(to: self) { [weak self] in self?.refreshBarFoot() }
        refreshBarFoot()

        textView.text = initialText
        textView.font = DesignSystem.Typography.body()
        textView.adjustsFontForContentSizeCategory = true
        textView.backgroundColor = .clear
        textView.textContainerInset = UIEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        textView.translatesAutoresizingMaskIntoConstraints = false
        textView.delegate = self
        view.addSubview(textView)
        NSLayoutConstraint.activate([
            textView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            textView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            textView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            textView.bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
        ])
        if let sheet = sheetPresentationController { sheet.detents = [.medium(), .large()] }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        textView.becomeFirstResponder()
    }

    private func commit() {
        onSave(textView.text ?? "")
        dismiss(animated: true)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshBarFoot()
    }

    /// Save at the foot of the bar while it runs down an edge, above the
    /// keyboard, so the note ends under the thumb and not at the far corner.
    private func refreshBarFoot() {
        let save = UIBarButtonItem.foot(String(localized: "Save"), "checkmark.circle") { [weak self] in
            self?.commit()
        }
        VerticalBar.rank(save, .keep)
        barFoot.update([save])
    }}

extension TextEditorSheetViewController: UITextViewDelegate {
    /// A press beside the sheet no longer closes it once there is something to lose.
    func textViewDidChange(_ textView: UITextView) { isModalInPresentation = textView.text != initialText }
}
