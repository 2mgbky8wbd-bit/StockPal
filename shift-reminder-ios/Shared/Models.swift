import Foundation
import SwiftUI
import UserNotifications
#if canImport(WidgetKit)
import WidgetKit
#endif

enum ShiftKind: String, Codable, CaseIterable, Identifiable {
    case day, night, rest
    var id: String { rawValue }
    var name: String {
        switch self {
        case .day: return "白班"
        case .night: return "夜班"
        case .rest: return "休息"
        }
    }
    var short: String {
        switch self {
        case .day: return "白"
        case .night: return "夜"
        case .rest: return "休"
        }
    }
    var color: Color {
        switch self {
        case .day: return Color(red: 0.98, green: 0.62, blue: 0.20)
        case .night: return Color(red: 0.36, green: 0.42, blue: 0.78)
        case .rest: return Color(red: 0.35, green: 0.72, blue: 0.52)
        }
    }
    var lightColor: Color { color.opacity(0.16) }
}

struct ShiftTemplate: Identifiable {
    let id: String
    let name: String
    let cycle: [ShiftKind]
}

let shiftTemplates: [ShiftTemplate] = [
    ShiftTemplate(id: "byxx", name: "白夜休休", cycle: [.day, .night, .rest, .rest]),
    ShiftTemplate(id: "byx", name: "白夜休", cycle: [.day, .night, .rest]),
    ShiftTemplate(id: "bbyyxx", name: "白白夜夜休休", cycle: [.day, .day, .night, .night, .rest, .rest]),
    ShiftTemplate(id: "yx", name: "夜班上一休一", cycle: [.night, .rest]),
    ShiftTemplate(id: "bx", name: "白班上一休一", cycle: [.day, .rest]),
    ShiftTemplate(id: "bbbbyyxx", name: "四白两夜两休", cycle: [.day, .day, .day, .day, .night, .night, .rest, .rest]),
    ShiftTemplate(id: "custom", name: "自定义循环", cycle: [.day, .night, .rest, .rest])
]

struct AppConfig: Codable {
    var templateId: String = "byxx"
    var cycle: [ShiftKind] = [.day, .night, .rest, .rest]
    var referenceDate: Date = Calendar.current.startOfDay(for: Date())
    var referenceIndex: Int = 0
    var dayStartHour: Int = 8
    var dayEndHour: Int = 20
    var nightStartHour: Int = 20
    var nightEndHour: Int = 8
    var reminderAdvanceMinutes: Int = 60 // -1 不提醒
    var overrides: [String: ShiftKind] = [:]
    var configured: Bool = false
    // 小组件外观：主题色与背景色（hex，如 #FF9E33）
    var widgetAccentHex: String = "#F59E0B"
    var widgetBackgroundHex: String = "#FFF8ED"
}

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        let r = Double((v >> 16) & 0xFF) / 255
        let g = Double((v >> 8) & 0xFF) / 255
        let b = Double(v & 0xFF) / 255
        self.init(red: r, green: g, blue: b)
    }
    var hexString: String {
        let ui = UIColor(self)
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        ui.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
}

let widgetAccentPresets = ["#F59E0B", "#3B82F6", "#8B5CF6", "#10B981", "#EC4899", "#EF4444", "#0F766E", "#334155"]
let widgetBackgroundPresets = ["#FFF8ED", "#EFF6FF", "#F5F3FF", "#ECFDF5", "#FDF2F8", "#FEF2F2", "#F0FDF9", "#F8FAFC"]

final class ShiftStore: ObservableObject {
    @Published var config: AppConfig {
        didSet { if !suppressSave { save() } }
    }
    var suppressSave = false
    private let key = "shiftReminderConfig.v1"
    static let appGroup = "group.com.muse.shiftreminder"
    private var defaults: UserDefaults {
        UserDefaults(suiteName: Self.appGroup) ?? .standard
    }

    init() {
        let suite = UserDefaults(suiteName: Self.appGroup) ?? .standard
        if let data = suite.data(forKey: key),
           let decoded = try? JSONDecoder().decode(AppConfig.self, from: data) {
            config = decoded
        } else {
            config = AppConfig()
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(config) {
            defaults.set(data, forKey: key)
        }
        #if canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    static func dateKey(_ date: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    func cycleKind(for date: Date) -> ShiftKind {
        let cal = Calendar.current
        let target = cal.startOfDay(for: date)
        let ref = cal.startOfDay(for: config.referenceDate)
        let diff = cal.dateComponents([.day], from: ref, to: target).day ?? 0
        let count = max(config.cycle.count, 1)
        let idx = ((config.referenceIndex + diff) % count + count) % count
        return config.cycle[idx]
    }

    func kind(for date: Date) -> ShiftKind {
        if let o = config.overrides[Self.dateKey(date)] { return o }
        return cycleKind(for: date)
    }

    func isOverridden(_ date: Date) -> Bool {
        config.overrides[Self.dateKey(date)] != nil
    }

    func setOverride(_ kind: ShiftKind?, for date: Date) {
        let k = Self.dateKey(date)
        if let kind = kind {
            config.overrides[k] = kind
        } else {
            config.overrides.removeValue(forKey: k)
        }
        rescheduleNotifications()
    }

    /// 某天班次的起止时间（夜班按开班日算，结束在次日）
    func shiftInterval(for date: Date) -> (start: Date, end: Date)? {
        let cal = Calendar.current
        let day = cal.startOfDay(for: date)
        switch kind(for: date) {
        case .rest:
            return nil
        case .day:
            let s = cal.date(byAdding: .hour, value: config.dayStartHour, to: day)!
            var e = cal.date(byAdding: .hour, value: config.dayEndHour, to: day)!
            if e <= s { e = cal.date(byAdding: .day, value: 1, to: e)! }
            return (s, e)
        case .night:
            let s = cal.date(byAdding: .hour, value: config.nightStartHour, to: day)!
            var e = cal.date(byAdding: .hour, value: config.nightEndHour, to: day)!
            if e <= s { e = cal.date(byAdding: .day, value: 1, to: e)! }
            return (s, e)
        }
    }

    func durationHours(for date: Date) -> Double {
        guard let iv = shiftInterval(for: date) else { return 0 }
        return iv.end.timeIntervalSince(iv.start) / 3600
    }

    // MARK: - 通知

    func requestNotificationPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in
            DispatchQueue.main.async { self.rescheduleNotifications() }
        }
    }

    func rescheduleNotifications() {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        guard config.reminderAdvanceMinutes >= 0 else { return }
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        for offset in 0..<30 {
            guard let date = cal.date(byAdding: .day, value: offset, to: today),
                  let iv = shiftInterval(for: date) else { continue }
            let fire = iv.start.addingTimeInterval(-Double(config.reminderAdvanceMinutes) * 60)
            guard fire > Date() else { continue }
            let content = UNMutableNotificationContent()
            let kind = kind(for: date)
            content.title = "上班提醒"
            let timeText = Self.timeFormatter.string(from: iv.start)
            if config.reminderAdvanceMinutes == 0 {
                content.body = "\(kind.name)到点了，\(timeText) 开班"
            } else if config.reminderAdvanceMinutes >= 60 {
                content.body = "\(config.reminderAdvanceMinutes / 60) 小时后\(kind.name)，\(timeText) 开班"
            } else {
                content.body = "\(config.reminderAdvanceMinutes) 分钟后\(kind.name)，\(timeText) 开班"
            }
            content.sound = .default
            let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
            let req = UNNotificationRequest(identifier: "shift-\(Self.dateKey(date))", content: content, trigger: trigger)
            center.add(req)
        }
    }

    static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "HH:mm"
        return f
    }()

    static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEEE"
        return f
    }()
}
