import UIKit

/// Two stacks in one scroll view: side by side in a wide window, with the gap between them on the fold when there is
/// one so nothing sits on the crease in book pose, and one above the other in a narrow window.
final class FoldAwareColumns: UIView {
    let leading = UIStackView()
    let trailing = UIStackView()
    /// Keeps the stacks one above the other in a window of any width.
    var staysOneColumn = false

    private var leadingWidth = NSLayoutConstraint()
    private var gap = NSLayoutConstraint()
    private var stackedConstraints: [NSLayoutConstraint] = []
    private var sideBySideConstraints: [NSLayoutConstraint] = []

    private static let sideBySideWidth: CGFloat = 760
    private static let minimumColumn: CGFloat = 240

    init(in scrollView: UIScrollView) {
        super.init(frame: .zero)
        for column in [leading, trailing] {
            column.axis = .vertical
            column.spacing = DesignSystem.Spacing.l
            column.translatesAutoresizingMaskIntoConstraints = false
            addSubview(column)
        }
        scrollView.embedColumn(self, maxWidth: ColumnWidth.dashboard, insets: UIEdgeInsets(
            top: DesignSystem.Spacing.m, left: DesignSystem.Spacing.m,
            bottom: DesignSystem.Spacing.l, right: DesignSystem.Spacing.m))
        leadingWidth = leading.widthAnchor.constraint(equalToConstant: 0)
        gap = trailing.leadingAnchor.constraint(equalTo: leading.trailingAnchor, constant: DesignSystem.Spacing.l)
        NSLayoutConstraint.activate([
            leading.topAnchor.constraint(equalTo: topAnchor),
            leading.leadingAnchor.constraint(equalTo: leadingAnchor),
        ])
        stackedConstraints = [
            leading.trailingAnchor.constraint(equalTo: trailingAnchor),
            trailing.topAnchor.constraint(equalTo: leading.bottomAnchor, constant: DesignSystem.Spacing.l),
            trailing.leadingAnchor.constraint(equalTo: leadingAnchor),
            trailing.trailingAnchor.constraint(equalTo: trailingAnchor),
            trailing.bottomAnchor.constraint(equalTo: bottomAnchor),
        ]
        sideBySideConstraints = [
            leadingWidth,
            gap,
            trailing.topAnchor.constraint(equalTo: topAnchor),
            trailing.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottomAnchor.constraint(greaterThanOrEqualTo: leading.bottomAnchor),
            bottomAnchor.constraint(greaterThanOrEqualTo: trailing.bottomAnchor),
        ]
        NSLayoutConstraint.activate(stackedConstraints)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Fits the columns to the width `scrollView` has in `view` now. Call it from `viewDidLayoutSubviews`.
    func arrange(in scrollView: UIScrollView, of view: UIView) {
        let width = scrollView.bounds.width
        let isWide = width >= Self.sideBySideWidth && !staysOneColumn
        if isWide != sideBySideConstraints.first?.isActive {
            NSLayoutConstraint.deactivate(isWide ? stackedConstraints : sideBySideConstraints)
            NSLayoutConstraint.activate(isWide ? sideBySideConstraints : stackedConstraints)
        }
        guard isWide else { return }
        let columnsWidth = min(ColumnWidth.dashboard, width - DesignSystem.Spacing.m * 2)
        let origin = (width - columnsWidth) / 2
        if let fold = fold(in: view), fold.width < columnsWidth - Self.minimumColumn * 2 {
            let foldStart = scrollView.convert(CGPoint(x: fold.minX, y: 0), from: view).x
            gap.constant = fold.width
            leadingWidth.constant = min(max(Self.minimumColumn, foldStart - origin), columnsWidth - fold.width - Self.minimumColumn)
        } else {
            gap.constant = DesignSystem.Spacing.l
            leadingWidth.constant = (columnsWidth - DesignSystem.Spacing.l) / 2
        }
    }

    /// The fold's frame in `view` when the device has a vertical one that crosses it, whether or not it is active.
    private func fold(in view: UIView) -> CGRect? {
        guard #available(iOS 27.1, *) else { return nil }
        return view.reservedRegions(kind: .division, options: .includeInactive)
            .map(\.frame)
            .first { $0.width > 0 && $0.height > $0.width }
    }
}
