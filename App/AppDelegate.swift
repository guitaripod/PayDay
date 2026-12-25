import UIKit
import MidgarCore
import MidgarStage
import MidgarUI

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        PayDayMidgar.configureLogging()
        MidgarTheme.install(.payDay)
        PayDayMidgar.shared.start()
        MidgarHeroRenderer.prepare()
        ReviewPrompt.start()
        _ = DatabaseManager.shared
        seedLocalData()
        MidgarLog.info("app launched", category: .app)
        return true
    }

    override func buildMenu(with builder: any UIMenuBuilder) {
        super.buildMenu(with: builder)
        guard builder.system == .main, UIDevice.current.userInterfaceIdiom == .pad else { return }
        PadRootViewController.install(in: builder)
    }

    private func seedLocalData() {
        #if DEBUG
        if DemoWorld.isActive {
            DemoWorld.reseed()
            return
        }
        #endif
        DemoSeeder.seedIfNeeded()
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(
            name: "Default Configuration", sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}
