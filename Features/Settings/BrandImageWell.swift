import PhotosUI
import UniformTypeIdentifiers
import UIKit
import MidgarCommerce
import MidgarCore

/// The tile that shows the logo or the signature on the business's documents, and offers to add, change or remove it.
/// The logo is free; the signature is part of Pro.
final class BrandImageWell: UIButton {
    private let kind: BrandImages.Kind
    private weak var host: UIViewController?
    private let paper = UIView()
    private let picture = UIImageView()
    private let title: String

    init(_ kind: BrandImages.Kind, host: UIViewController) {
        self.kind = kind
        self.host = host
        title = kind == .logo
            ? String(localized: "Logo", comment: "Tile in the business settings: the picture at the top of every document")
            : String(localized: "Signature or seal", comment: "Tile in the business settings: a drawn signature, or the seal used in East Asia, printed on documents")
        super.init(frame: .zero)
        accessibilityIdentifier = "business.\(kind.rawValue)"
        accessibilityLabel = title
        picture.contentMode = .scaleAspectFit
        paper.isUserInteractionEnabled = false
        paper.backgroundColor = .white
        paper.layer.cornerRadius = 8
        paper.layer.cornerCurve = .continuous
        paper.clipsToBounds = true
        addSubview(paper)
        paper.pinEdges(to: self, insets: UIEdgeInsets(top: 10, left: 10, bottom: 34, right: 10))
        paper.addSubview(picture)
        picture.pinEdges(to: paper, insets: UIEdgeInsets(top: 6, left: 12, bottom: 6, right: 12))
        let height = heightAnchor.constraint(equalToConstant: 124)
        height.priority = .defaultHigh
        height.isActive = true
        showsMenuAsPrimaryAction = true
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func refresh() {
        let image = BrandImages.image(kind)
        picture.image = image
        paper.isHidden = image == nil
        var config = UIButton.Configuration.plain()
        config.background.backgroundColor = DesignSystem.Color.surface
        config.background.cornerRadius = DesignSystem.Radius.control
        config.baseForegroundColor = image == nil ? DesignSystem.Color.accent : DesignSystem.Color.secondary
        config.image = image == nil ? UIImage(systemName: kind == .logo ? "photo.badge.plus" : "signature") : nil
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 26, weight: .regular)
        config.imagePlacement = .top
        config.imagePadding = 10
        config.titleAlignment = .center
        config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8)
        config.attributedTitle = AttributedString(
            title, attributes: AttributeContainer([.font: DesignSystem.Typography.scaledSystem(13, .semibold, relativeTo: .footnote)]))
        configuration = config
        contentVerticalAlignment = image == nil ? .center : .bottom
        accessibilityValue = image == nil ? String(localized: "None") : String(localized: "Added", comment: "VoiceOver: a logo or a signature is in place")
        menu = UIMenu(children: actions(hasImage: image != nil))
    }

    private func actions(hasImage: Bool) -> [UIMenuElement] {
        var actions: [UIMenuElement] = []
        if kind == .signature {
            actions.append(UIAction(title: String(localized: "Draw it", comment: "Menu: draw the signature with a finger"), image: UIImage(systemName: "hand.draw")) { [weak self] _ in
                self?.whenAllowed { $0.draw() }
            })
        }
        actions.append(UIAction(title: String(localized: "Choose a photo", comment: "Menu: take the logo or the signature from the photo library"), image: UIImage(systemName: "photo.on.rectangle")) { [weak self] _ in
            self?.whenAllowed { $0.choosePhoto() }
        })
        actions.append(UIAction(title: String(localized: "Choose a file", comment: "Menu: take the logo or the signature from Files"), image: UIImage(systemName: "folder")) { [weak self] _ in
            self?.whenAllowed { $0.chooseFile() }
        })
        if hasImage {
            actions.append(UIAction(title: String(localized: "Remove"), image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
                guard let self else { return }
                BrandImages.remove(kind)
                refresh()
            })
        }
        return actions
    }

    /// Goes on at once for a logo and for Pro; otherwise offers Pro, which the signature is part of.
    private func whenAllowed(_ action: @escaping (BrandImageWell) -> Void) {
        guard kind == .signature else { return action(self) }
        Task {
            guard await ProAccess.shared.refresh() else {
                let paywall = PaywallViewController(reason: PaywallPitch.signing)
                host?.present(UINavigationController(rootViewController: paywall), animated: true)
                return
            }
            action(self)
        }
    }

    private func draw() {
        let pad = SignaturePadViewController { [weak self] in self?.adopt($0) }
        host?.present(UINavigationController(rootViewController: pad), animated: true)
    }

    private func choosePhoto() {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        host?.present(picker, animated: true)
    }

    private func chooseFile() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.image], asCopy: true)
        picker.delegate = self
        host?.present(picker, animated: true)
    }

    /// Keeps the picture. A signature or seal is cleaned first, because it is mostly a photo of paper.
    private func adopt(_ image: UIImage) {
        let kind = kind
        Task {
            let isKept = await Task.detached(priority: .userInitiated) {
                do {
                    try BrandImages.save(kind == .signature ? BrandImages.inkOnly(image) : image, as: kind)
                    return true
                } catch {
                    MidgarLog.error("the \(kind.rawValue) was not kept: \(error)", category: .ui)
                    return false
                }
            }.value
            isKept ? Haptics.success() : Haptics.warning()
            refresh()
        }
    }
}

extension BrandImageWell: PHPickerViewControllerDelegate, UIDocumentPickerDelegate {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let provider = results.first?.itemProvider, provider.canLoadObject(ofClass: UIImage.self) else { return }
        provider.loadObject(ofClass: UIImage.self) { [weak self] object, _ in
            guard let image = object as? UIImage else { return }
            Task { @MainActor in self?.adopt(image) }
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let image = urls.first.flatMap({ UIImage(contentsOfFile: $0.path) }) else { return Haptics.warning() }
        adopt(image)
    }
}
