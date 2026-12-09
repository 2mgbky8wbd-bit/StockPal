import SwiftUI
import UserNotifications

@main
struct StockPalApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var store = AppStore()

    var body: some Scene {
        WindowGroup {
            HoldingsListView()
                .environmentObject(store)
                .task {
                    if !store.holdings.isEmpty { await store.refreshAll() }
                }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        if UserDefaults.standard.object(forKey: "reminders") == nil {
            UserDefaults.standard.set(true, forKey: "reminders")
        }
        NotificationManager.shared.requestAuthorization()
        return true
    }
}
