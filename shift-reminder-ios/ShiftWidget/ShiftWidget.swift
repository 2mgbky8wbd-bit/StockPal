import WidgetKit
import SwiftUI

struct ShiftEntry: TimelineEntry {
    let date: Date
    let config: AppConfig
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> ShiftEntry {
        ShiftEntry(date: Date(), config: AppConfig())
    }
    func getSnapshot(in context: Context, completion: @escaping (ShiftEntry) -> Void) {
        completion(ShiftEntry(date: Date(), config: loadConfig()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<ShiftEntry>) -> Void) {
        let now = Date()
        var entries: [ShiftEntry] = []
        // 每小时一条，覆盖未来 24 小时，倒计时保持新鲜
        for h in 0..<24 {
            let d = Calendar.current.date(byAdding: .hour, value: h, to: now)!
            entries.append(ShiftEntry(date: d, config: loadConfig()))
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
    private func loadConfig() -> AppConfig {
        let suite = UserDefaults(suiteName: ShiftStore.appGroup) ?? .standard
        if let data = suite.data(forKey: "shiftReminderConfig.v1"),
           let decoded = try? JSONDecoder().decode(AppConfig.self, from: data) {
            return decoded
        }
        return AppConfig()
    }
}

struct ShiftWidgetView: View {
    var entry: ShiftEntry
    @Environment(\.widgetFamily) var family

    private var store: ShiftStore {
        let s = ShiftStore()
        s.suppressSave = true
        s.config = entry.config
        return s
    }

    var body: some View {
        let accent = Color(hex: entry.config.widgetAccentHex)
        let background = Color(hex: entry.config.widgetBackgroundHex)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "calendar.badge.clock").foregroundColor(accent)
                Text("倒班提醒").font(.caption.bold()).foregroundColor(accent)
                Spacer()
                Text(ShiftStore.dateFormatter.string(from: entry.date))
                    .font(.caption2).foregroundColor(.secondary)
            }
            dayLine(title: "今天", date: entry.date, accent: accent)
            if family != .systemSmall {
                Divider()
                dayLine(title: "明天", date: Calendar.current.date(byAdding: .day, value: 1, to: entry.date)!, accent: accent)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(background)
    }

    private func dayLine(title: String, date: Date, accent: Color) -> some View {
        let kind = store.kind(for: date)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.caption).foregroundColor(.secondary)
                Text(kind.name).font(.title3.bold()).foregroundColor(accent)
                if let iv = store.shiftInterval(for: date) {
                    Text("\(ShiftStore.timeFormatter.string(from: iv.start))–\(ShiftStore.timeFormatter.string(from: iv.end))")
                        .font(.subheadline)
                }
            }
            if let cd = countdown(date: date) {
                Text(cd).font(.caption).foregroundColor(.secondary)
            }
        }
    }

    private func countdown(date: Date) -> String? {
        guard let iv = store.shiftInterval(for: date) else { return "休息日" }
        let now = entry.date
        if now < iv.start {
            let mins = Int(iv.start.timeIntervalSince(now) / 60)
            return mins >= 60 ? "距开班 \(mins / 60) 小时 \(mins % 60) 分" : "距开班 \(max(mins, 1)) 分钟"
        } else if now < iv.end {
            let mins = Int(iv.end.timeIntervalSince(now) / 60)
            return mins >= 60 ? "工作中 · 距下班 \(mins / 60) 小时 \(mins % 60) 分" : "工作中 · 距下班 \(max(mins, 1)) 分钟"
        }
        return "已下班"
    }
}

@main
struct ShiftWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ShiftWidget", provider: Provider()) { entry in
            ShiftWidgetView(entry: entry)
        }
        .configurationDisplayName("倒班提醒")
        .description("今天和明天的班次、时间与倒计时，颜色可在 App 设置里自定义。")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}
