import SwiftUI
import CarPlay

@main
struct TravellerApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(AppModel.shared)
                .environment(AudioPlayer.shared)
                .environment(LibraryStore.shared)
                .preferredColorScheme(.dark)
                .tint(Theme.accent)
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // Lets Siri understand "Fly to Tokyo with Traveller" for every city on the globe.
        TravellerShortcuts.updateAppShortcutParameters()
        return true
    }

    func application(_ application: UIApplication,
                     configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        if session.role == .carTemplateApplication {
            let config = UISceneConfiguration(name: "CarPlay", sessionRole: session.role)
            config.delegateClass = CarPlaySceneDelegate.self
            return config
        }
        // SwiftUI supplies its own window scene delegate.
        return UISceneConfiguration(name: nil, sessionRole: session.role)
    }
}
