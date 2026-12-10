import Foundation
import UserNotifications

final class NotificationManager: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationManager()

    override init() {
        super.init()
        // App 前台时也弹横幅
        UNUserNotificationCenter.current().delegate = self
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    func requestAuthorization() {
        UNUserNotificationCenter.current()
            .requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
    }

    // MARK: - 实时买卖提醒（支持/压力区触发，立即弹）

    /// 立即弹一条买卖提醒
    func sendNow(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let req = UNNotificationRequest(identifier: "alert_\(Int(Date().timeIntervalSince1970))",
                                        content: content,
                                        trigger: nil) // nil = 立即
        UNUserNotificationCenter.current().add(req)
    }

    /// 每个交易日 9:20 开盘作战计划 + 14:50 尾盘检查（重新调度会覆盖旧的）
    func schedulePlan(with summary: String) {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()

        center.getNotificationSettings { settings in
            guard settings.authorizationStatus == .authorized ||
                  settings.authorizationStatus == .provisional else { return }

            let body = String(summary.prefix(200))

            let morning = UNMutableNotificationContent()
            morning.title = "开盘作战计划"
            morning.body = body
            morning.sound = .default

            for wd in 2...6 { // 周一~周五
                var comps = DateComponents()
                comps.hour = 9
                comps.minute = 20
                comps.weekday = wd
                let trig = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
                let req = UNNotificationRequest(identifier: "morning_plan_\(wd)",
                                                content: morning, trigger: trig)
                center.add(req)
            }

            let eod = UNMutableNotificationContent()
            eod.title = "尾盘检查"
            eod.body = "该执行的别拖：计划里的减仓/离场线到了就动手，别拖到明天"
            eod.sound = .default
            for wd in 2...6 {
                var comps = DateComponents()
                comps.hour = 14
                comps.minute = 50
                comps.weekday = wd
                let trig = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
                let req = UNNotificationRequest(identifier: "eod_check_\(wd)",
                                                content: eod, trigger: trig)
                center.add(req)
            }
        }
    }

    func cancelAll() {
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
    }
}
