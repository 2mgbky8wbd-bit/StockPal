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

    /// App 在后台被系统唤醒时：拉一把行情，检查买卖区，需要就弹通知
    func application(_ application: UIApplication,
                     performFetchWithCompletionHandler completionHandler: @escaping (UIBackgroundFetchResult) -> Void) {
        let sem = DispatchSemaphore(value: 0)
        Task { @MainActor in
            var zones = AppStore.loadZones()
            let syms = Array(zones.keys)
            if !syms.isEmpty {
                let quotes = await DataService.shared.fetchQuotes(symbols: syms)
                let fired = AppStore.checkAlerts(quotes: quotes, zones: &zones)
                if fired { AppStore.saveZones(zones) }
                // 自定义买卖区 + 涨停开板检测（后台唤醒时同样触发）
                AppStore.checkExtraAlerts(quotes: quotes, symbols: syms)
            }
            sem.signal()
        }
        DispatchQueue.global().async {
            _ = sem.wait(timeout: .now() + 20)
            completionHandler(.newData)
        }
    }
}
