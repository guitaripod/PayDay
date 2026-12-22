import PencilKit
import UIKit

/// White paper to sign on with a finger or a pencil.
final class SignaturePadViewController: UIViewController, PKCanvasViewDelegate {
    private let canvas = PKCanvasView()
    private let onSign: (UIImage) -> Void
    private lazy var done = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.sign() })

    init(onSign: @escaping (UIImage) -> Void) {
        self.onSign = onSign
        super.init(nibName: nil, bundle: nil)
        isModalInPresentation = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = String(localized: "Sign here", comment: "Title of the sheet where the person draws a signature")
        view.backgroundColor = DesignSystem.Color.background
        let clear = UIBarButtonItem(title: String(localized: "Clear", comment: "Wipes the drawn signature to start again"), primaryAction: UIAction { [weak self] _ in
            self?.canvas.drawing = PKDrawing()
        })
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        navigationItem.rightBarButtonItems = [done, clear]
        done.isEnabled = false

        canvas.delegate = self
        canvas.drawingPolicy = .anyInput
        canvas.tool = PKInkingTool(.pen, color: .black, width: 4)
        canvas.overrideUserInterfaceStyle = .light
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.isScrollEnabled = false
        canvas.isAccessibilityElement = true
        canvas.accessibilityLabel = String(localized: "Sign here", comment: "Title of the sheet where the person draws a signature")
        canvas.accessibilityTraits = .allowsDirectInteraction
        let paper = makePaper()
        view.addSubview(paper)
        paper.addSubview(canvas)
        canvas.pinEdges(to: paper)
        paper.translatesAutoresizingMaskIntoConstraints = false
        let guide = view.safeAreaLayoutGuide
        let height = paper.heightAnchor.constraint(equalToConstant: 260)
        height.priority = .defaultHigh
        NSLayoutConstraint.activate([
            paper.topAnchor.constraint(equalTo: guide.topAnchor, constant: DesignSystem.Spacing.m),
            paper.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: DesignSystem.Spacing.m),
            paper.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -DesignSystem.Spacing.m),
            paper.bottomAnchor.constraint(lessThanOrEqualTo: guide.bottomAnchor, constant: -DesignSystem.Spacing.m),
            height,
        ])
        navigationController?.sheetPresentationController?.detents = [.solidHalf(DesignSystem.Color.background)]
    }

    /// White paper with a cross and a line to sign on. It lies under the canvas, so neither becomes part of the signature.
    private func makePaper() -> UIView {
        let paper = UIView()
        paper.overrideUserInterfaceStyle = .light
        paper.backgroundColor = .white
        paper.layer.cornerRadius = DesignSystem.Radius.card
        paper.layer.cornerCurve = .continuous
        paper.clipsToBounds = true
        let line = UIView()
        line.backgroundColor = .opaqueSeparator
        let cross = UIImageView(image: UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .medium)))
        cross.tintColor = .tertiaryLabel
        for mark in [line, cross] {
            paper.addSubview(mark)
            mark.translatesAutoresizingMaskIntoConstraints = false
        }
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: paper.leadingAnchor, constant: DesignSystem.Spacing.l),
            line.trailingAnchor.constraint(equalTo: paper.trailingAnchor, constant: -DesignSystem.Spacing.l),
            line.heightAnchor.constraint(equalToConstant: 1),
            NSLayoutConstraint(item: line, attribute: .centerY, relatedBy: .equal, toItem: paper, attribute: .centerY, multiplier: 1.44, constant: 0),
            cross.leadingAnchor.constraint(equalTo: line.leadingAnchor),
            cross.bottomAnchor.constraint(equalTo: line.topAnchor, constant: -DesignSystem.Spacing.s),
        ])
        return paper
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        done.isEnabled = !canvasView.drawing.bounds.isEmpty
    }

    private func sign() {
        let ink = canvas.drawing.bounds.insetBy(dx: -8, dy: -8)
        guard !canvas.drawing.bounds.isEmpty else { return }
        var image = UIImage()
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent { image = canvas.drawing.image(from: ink, scale: 3) }
        onSign(image)
        dismiss(animated: true)
    }
}
