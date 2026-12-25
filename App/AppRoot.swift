import UIKit
import PayDayCore

/// The app's main screen as every other screen sees it: a place that can bring a document forward or start a new one,
/// whether it is the iPhone's tabs or the iPad's sidebar.
@MainActor
protocol AppRoot: UIViewController {
    /// Brings `document` forward among the documents of its kind, and leaves the screen it was made from.
    func show(_ document: Invoice)
    /// Brings the documents of `kind` forward and starts a new one there.
    func start(_ kind: DocumentType)
    /// Brings the documents on `shelf` forward.
    func open(_ shelf: DocumentShelf)
}

@MainActor
enum AppRoots {
    /// The main screen for this device, in the window size a DEBUG launch asks for.
    static func make() -> UIViewController & AppRoot {
        UIDevice.current.userInterfaceIdiom == .pad ? PadRootViewController() : RootViewController()
    }

    /// The main screen as a window's root, inside the window size a DEBUG launch asks for.
    static func hosted(_ root: UIViewController) -> UIViewController {
        #if DEBUG
        return DebugWindowFrame.wrapIfRequested(root)
        #else
        return root
        #endif
    }
}

extension UIViewController {
    /// The app's main screen this one is part of or was presented over, or nil before the welcome is over.
    var appRoot: (any AppRoot)? {
        var candidate: UIViewController? = self
        while let current = candidate {
            if let root = current as? any AppRoot { return root }
            candidate = current.parent ?? current.presentingViewController
        }
        return children.lazy.compactMap { $0 as? any AppRoot }.first
    }
}
