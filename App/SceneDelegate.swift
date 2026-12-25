import Combine
import UIKit
import PayDayCore
import MidgarBoardUI
import MidgarCore
import MidgarUI

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?
    private let credits = CreditsModel.shared
    private var creditsObservers: Set<AnyCancellable> = []
    private var didReportAdAttribution = false

    /// The Duo reports its new geometry about a tenth of a second before the window takes its new
    /// size, and UIKit animates none of that move between displays. `MidgarDisplayMove` photographs
    /// the window at the size it still has and dissolves it into the new layout; a window whose size
    /// did not change is left untouched.
    @available(iOS 26.0, *)
    func windowScene(
        _ windowScene: UIWindowScene, didUpdateEffectiveGeometry previousEffectiveGeometry: UIWindowScene.Geometry
    ) {
        guard !windowScene.effectiveGeometry.isInteractivelyResizing else { return }
        MidgarDisplayMove.perform(in: window)
    }

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }

        observeCreditsEvents()
        Task { await credits.start() }

        let window = UIWindow(windowScene: windowScene)
        window.overrideUserInterfaceStyle = UIUserInterfaceStyle(rawValue: AppSettings.appearance.rawValue) ?? .unspecified
        window.tintColor = DesignSystem.Color.accent
        window.rootViewController = AppRoots.hosted(Self.makeRoot())
        self.window = window
        window.makeKeyAndVisible()
        #if DEBUG
        MidgarFrameWatch.shared.startIfRequested()
        if let demo = ProcessInfo.processInfo.environment["PAYDAY_DEMO"] {
            DemoRouting.settle(window.rootViewController, screen: demo)
        }
        #endif

        openHandedFile(in: connectionOptions.urlContexts)
        MidgarBugBoard.handle(connectionOptions)
        reportAdAttributionOnce()
        MidgarLog.info("scene connected", category: .app)
    }

    /// The one quick action on the app's Home Screen icon opens the bug board.
    func windowScene(
        _ windowScene: UIWindowScene, performActionFor shortcutItem: UIApplicationShortcutItem, completionHandler: @escaping (Bool) -> Void
    ) {
        completionHandler(MidgarBugBoard.handle(shortcutItem))
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        openHandedFile(in: URLContexts)
    }

    /// Opens the e-invoice Mail, Files or another app handed over, on top of whatever is on screen: on a first launch
    /// that is the welcome screen, which waits below.
    private func openHandedFile(in contexts: Set<UIOpenURLContext>) {
        guard let url = contexts.map(\.url).first(where: \.isFileURL) else { return }
        MidgarLog.info("another app handed over a file", category: .einvoice)
        EInvoiceOpener.shared.open(url, over: window?.rootViewController)
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        reportAdAttributionOnce()
        Task { await credits.refresh() }
        Task { await ModelFeatures.refresh() }
    }

    /// Reports the install attribution once per launch, driven from scene
    /// connection rather than scene activation.
    ///
    /// It must not wait for `sceneDidBecomeActive`: on the only launch that can
    /// ever produce an attribution — the first one after an ad-driven install — a
    /// permission alert is typically on screen, and a presented system alert keeps
    /// the scene `inactive` until the user answers it. The AdServices token is
    /// short-lived, so deferring capture until then loses the install. Nothing
    /// here touches the launch critical path: the wallet does the work on its own
    /// actor and remembers mako's verdict, so an install is settled once. A test
    /// host, a demo capture and a debug build have no wallet or say it is not a
    /// production launch, and report nothing.
    private func reportAdAttributionOnce() {
        guard !didReportAdAttribution, let wallet = PayDayMidgar.shared.credits else { return }
        didReportAdAttribution = true
        Task {
            let result = await wallet.reportAdAttributionOnce()
            MidgarLog.info("ad attribution \(result.logDescription)", category: .credits)
        }
    }

    private static func makeRoot() -> UIViewController {
        #if DEBUG
        if let demo = ProcessInfo.processInfo.environment["PAYDAY_DEMO"], let root = DemoRouting.root(for: demo) {
            return root
        }
        #endif
        if AppSettings.hasOnboarded {
            return AppRoots.make()
        }
        return OnboardingViewController.makeFirstRun()
    }

    /// The balance transitions are the only app-visible trace of the wallet, so each change is written to the file log.
    private func observeCreditsEvents() {
        credits.balanceChanges
            .sink { MidgarLog.info("credits balance \($0)", category: .credits) }
            .store(in: &creditsObservers)
    }
}
