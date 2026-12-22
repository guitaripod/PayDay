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
        canvas.backgroundColor = .white
        canvas.isScrollEnabled = false
        canvas.layer.cornerRadius = DesignSystem.Radius.card
        canvas.layer.cornerCurve = .continuous
        canvas.clipsToBounds = true
        canvas.isAccessibilityElement = true
        canvas.accessibilityLabel = String(localized: "Sign here", comment: "Title of the sheet where the person draws a signature")
        canvas.accessibilityTraits = .allowsDirectInteraction
        view.addSubview(canvas)
        canvas.translatesAutoresizingMaskIntoConstraints = false
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            canvas.topAnchor.constraint(equalTo: guide.topAnchor, constant: DesignSystem.Spacing.m),
            canvas.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: DesignSystem.Spacing.m),
            canvas.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -DesignSystem.Spacing.m),
            canvas.heightAnchor.constraint(equalToConstant: 260),
        ])
        if let sheet = navigationController?.sheetPresentationController { sheet.detents = [.medium()] }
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
