import UIKit

/// Looks after what a person typed on a form that has a Save button. Back asks what to do with it, and a form that goes
/// away any other way, with a swipe or because something else takes its place beside a list, saves it.
@MainActor
final class UnsavedWork {
    private weak var form: UIViewController?
    private let isUnsaved: () -> Bool
    private let save: () -> Void
    private let keep: () -> Void
    private var isSettled = false

    /// `save` is what the Save button does, with its messages; `keep` stores the same quietly, once the form is gone.
    init(on form: UIViewController, isUnsaved: @escaping () -> Bool, save: @escaping () -> Void, keep: @escaping () -> Void) {
        self.form = form
        self.isUnsaved = isUnsaved
        self.save = save
        self.keep = keep
    }

    /// To be called when the form appears. Beside a list the form is the first screen of its column, where a back
    /// action would draw a button that leads nowhere.
    func formAppears() {
        guard let form else { return }
        let hasWayBack = form.navigationController.map { $0.viewControllers.first !== form } ?? false
        form.navigationItem.backAction = hasWayBack ? UIAction { [weak self] _ in self?.goBack() } : nil
    }

    /// To be called when the form has disappeared.
    func formDisappeared() {
        guard let form, form.isMovingFromParent, !isSettled, isUnsaved() else { return }
        keep()
    }

    private func goBack() {
        form?.view.endEditing(true)
        guard let form, isUnsaved() else { return leave() }
        let question = UIAlertController(
            title: String(localized: "Save your changes?", comment: "Question when someone presses Back on a form with changes that are not saved"),
            message: nil, preferredStyle: .alert)
        let save = UIAlertAction(title: String(localized: "Save"), style: .default) { [weak self] _ in self?.save() }
        question.addAction(save)
        question.addAction(UIAlertAction(
            title: String(localized: "Discard Changes", comment: "Button that throws away what was typed on a form"), style: .destructive) { [weak self] _ in self?.leave() })
        question.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        question.preferredAction = save
        form.present(question, animated: true)
    }

    private func leave() {
        isSettled = true
        form?.navigationController?.popViewController(animated: true)
    }
}

extension UIViewController {
    /// Keeps the sheet this form came in from closing at a press beside it once something was typed on it. Its own
    /// buttons still close it.
    func holdSheetOnceTyped() {
        let hold = UIAction { [weak self] _ in self?.isModalInPresentation = true }
        view.everyTextField.forEach { $0.addAction(hold, for: .editingChanged) }
    }

    /// Turns the Save button into a tick for a moment, where saving leaves the form on the screen.
    func confirmSavedInBar() {
        guard let save = navigationItem.rightBarButtonItem else { return }
        let tick = UIBarButtonItem(image: UIImage(systemName: "checkmark"), style: .plain, target: nil, action: nil)
        tick.isEnabled = false
        navigationItem.rightBarButtonItem = tick
        UIAccessibility.post(notification: .announcement, argument: String(localized: "Saved", comment: "VoiceOver says it after a document was saved"))
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
            guard self?.navigationItem.rightBarButtonItem === tick else { return }
            self?.navigationItem.rightBarButtonItem = save
        }
    }
}

private extension UIView {
    var everyTextField: [UITextField] {
        (self as? UITextField).map { [$0] } ?? subviews.flatMap(\.everyTextField)
    }
}
