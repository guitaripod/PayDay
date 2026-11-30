import UIKit

/// The foot of a screen's vertical bar: the rooms the screen leads to and the
/// one-press actions a thumb reaches for, handed to the system toolbar and shown
/// only while the bar runs down a side edge.
///
/// A horizontal bar keeps the layout every other iPhone has, so the same items
/// are never drawn there: without a vertical bar they would be a strip under the
/// content that eats the screen's last row. The items are plain buttons with a
/// symbol and a title, which is the shape a vertical bar can place; a custom
/// view or a menu does not survive the turn.
@MainActor
final class BarFoot {
    private weak var controller: UIViewController?
    private var items: [UIBarButtonItem] = []
    private var pendingChange: DispatchWorkItem?

    /// Ties the foot to the screen whose toolbar it fills and calls `onChange`
    /// once the bar has settled after a fold, a turn or a change of column. The
    /// bar reports several intermediate axes while a split view collapses, and
    /// rebuilding the items on each of them in one runloop is wasted work the
    /// system may still be laying out.
    func attach(to controller: UIViewController, onChange: @escaping @MainActor () -> Void) {
        self.controller = controller
        VerticalBar.observe(controller) { [weak self] _ in
            self?.settle(onChange)
        }
    }

    private func settle(_ change: @escaping @MainActor () -> Void) {
        pendingChange?.cancel()
        let work = DispatchWorkItem { change() }
        pendingChange = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }

    /// The screen's current rooms and actions, in the order they are drawn, with
    /// the one-press action a thumb should find first placed last.
    func update(_ items: [UIBarButtonItem], animated: Bool = false) {
        self.items = items
        refresh(animated: animated)
    }

    /// Re-reads the traits and hands the bar what it should show right now. Call
    /// when the screen returns to the front: a pushed child hides the toolbar for
    /// its own layout, and this puts the foot back.
    ///
    /// The items stay installed while the bar is horizontal, and only the
    /// toolbar's visibility follows the axis: re-setting the same items as a
    /// split view collapses makes the bar draw its last button twice.
    func refresh(animated: Bool = false) {
        guard let controller else { return }
        let vertical = VerticalBar.isPresent(in: controller.traitCollection)
        let wanted: [UIBarButtonItem]? = items.isEmpty ? nil : items
        if !composeMatches(controller.toolbarItems, wanted) {
            controller.setToolbarItems(wanted, animated: animated)
        }
        guard let navigation = controller.navigationController,
              navigation.topViewController === controller else { return }
        if navigation.isToolbarHidden != !vertical {
            navigation.setToolbarHidden(!vertical, animated: animated)
        }
    }

    /// Whether the bar already shows these rooms and actions. Re-applying an
    /// unchanged set costs a layout pass and can leave a duplicate behind.
    private func composeMatches(_ shown: [UIBarButtonItem]?, _ wanted: [UIBarButtonItem]?) -> Bool {
        guard let shown, let wanted else { return shown == nil && wanted == nil }
        guard shown.count == wanted.count else { return false }
        return zip(shown, wanted).allSatisfy { $0.title == $1.title && $0.image === $1.image }
    }
}

extension UIBarButtonItem {
    /// A bar item a vertical bar can draw: a symbol and the words for it, acting
    /// on one press and never opening a menu, which would close by itself at the
    /// foot of the bar.
    static func foot(_ title: String, _ symbol: String, _ action: @escaping @MainActor () -> Void) -> UIBarButtonItem {
        UIBarButtonItem(primaryAction: UIAction(title: title, image: UIImage(systemName: symbol)) { _ in action() })
    }
}
