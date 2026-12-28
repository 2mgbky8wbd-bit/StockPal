import SwiftUI

let cream = Color(red: 1.0, green: 0.973, blue: 0.929)

struct ContentView: View {
    @EnvironmentObject var store: ShiftStore
    var body: some View {
        TabView {
            HomeView()
                .tabItem { Label("首页", systemImage: "house.fill") }
            CalendarView()
                .tabItem { Label("月历", systemImage: "calendar") }
            StatsView()
                .tabItem { Label("统计", systemImage: "chart.bar.fill") }
            SettingsView()
                .tabItem { Label("设置", systemImage: "gearshape.fill") }
        }
        .accentColor(Color(hex: store.config.widgetAccentHex))
    }
}

// MARK: - 首页

struct HomeView: View {
    @EnvironmentObject var store: ShiftStore
    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    if !store.config.configured {
                        Text("先到「设置」选排班模板，校准今天在周期中的位置，排班就准了。")
                            .font(.subheadline)
                            .foregroundColor(.orange)
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.orange.opacity(0.12))
                            .cornerRadius(14)
                    }
                    TimelineView(.periodic(from: Date(), by: 60)) { context in
                        VStack(spacing: 16) {
                            dayCard(title: "今天", date: Date(), now: context.date)
                            dayCard(title: "明天", date: Calendar.current.date(byAdding: .day, value: 1, to: Date())!, now: context.date)
                        }
                    }
                    upcomingCard
                }
                .padding()
            }
            .background(cream.ignoresSafeArea())
            .navigationTitle("倒班提醒")
        }
        .navigationViewStyle(.stack)
    }

    private func countdownText(date: Date, now: Date) -> String? {
        guard let iv = store.shiftInterval(for: date) else { return nil }
        if now < iv.start {
            return "距开班 " + durationText(iv.start.timeIntervalSince(now))
        } else if now < iv.end {
            return "工作中 · 距下班 " + durationText(iv.end.timeIntervalSince(now))
        }
        return "已下班"
    }

    private func durationText(_ seconds: TimeInterval) -> String {
        let mins = Int(seconds / 60)
        if mins >= 60 { return "\(mins / 60) 小时 \(mins % 60) 分钟" }
        return "\(max(mins, 1)) 分钟"
    }

    private func dayCard(title: String, date: Date, now: Date) -> some View {
        let kind = store.kind(for: date)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.headline).foregroundColor(.secondary)
                Spacer()
                Text(ShiftStore.dateFormatter.string(from: date)).font(.subheadline).foregroundColor(.secondary)
            }
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(kind.name).font(.system(size: 40, weight: .bold)).foregroundColor(kind.color)
                if let iv = store.shiftInterval(for: date) {
                    Text("\(ShiftStore.timeFormatter.string(from: iv.start)) – \(ShiftStore.timeFormatter.string(from: iv.end))")
                        .font(.title3)
                } else {
                    Text("好好休息").font(.title3).foregroundColor(.secondary)
                }
            }
            if let cd = countdownText(date: date, now: now) {
                Text(cd).font(.subheadline).foregroundColor(.secondary)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white)
        .cornerRadius(18)
        .shadow(color: Color.black.opacity(0.05), radius: 8, y: 2)
    }

    private var upcomingCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("接下来 7 天").font(.headline)
            ForEach(0..<7, id: \.self) { offset in
                let date = Calendar.current.date(byAdding: .day, value: offset, to: Date())!
                let kind = store.kind(for: date)
                HStack {
                    Text(ShiftStore.dateFormatter.string(from: date)).font(.subheadline)
                    Spacer()
                    Text(kind.name)
                        .font(.subheadline.bold())
                        .foregroundColor(kind.color)
                        .padding(.horizontal, 10).padding(.vertical, 3)
                        .background(kind.lightColor).cornerRadius(8)
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white)
        .cornerRadius(18)
        .shadow(color: Color.black.opacity(0.05), radius: 8, y: 2)
    }
}

// MARK: - 月历

struct CalendarView: View {
    @EnvironmentObject var store: ShiftStore
    @State private var monthOffset = 0
    @State private var selected: Date = Date()

    private var monthDate: Date {
        Calendar.current.date(byAdding: .month, value: monthOffset, to: Date())!
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    HStack {
                        Button { monthOffset -= 1 } label: { Image(systemName: "chevron.left") }
                        Spacer()
                        Text(monthTitle).font(.headline)
                        Spacer()
                        Button { monthOffset += 1 } label: { Image(systemName: "chevron.right") }
                    }
                    .padding(.horizontal, 4)

                    HStack(spacing: 0) {
                        ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { d in
                            Text(d).font(.caption).foregroundColor(.secondary)
                                .frame(maxWidth: .infinity)
                        }
                    }

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                        ForEach(Array(daysInGrid.enumerated()), id: \.offset) { _, date in
                            if let date = date {
                                dayCell(date)
                            } else {
                                Color.clear.frame(height: 52)
                            }
                        }
                    }

                    detailCard
                }
                .padding()
            }
            .background(cream.ignoresSafeArea())
            .navigationTitle("月历")
        }
        .navigationViewStyle(.stack)
    }

    private var monthTitle: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月"
        return f.string(from: monthDate)
    }

    private var daysInGrid: [Date?] {
        let cal = Calendar.current
        let comps = cal.dateComponents([.year, .month], from: monthDate)
        let first = cal.date(from: comps)!
        let count = cal.range(of: .day, in: .month, for: first)!.count
        // 周一为一周开始
        let weekday = cal.component(.weekday, from: first) // 1=周日
        let blanks = (weekday + 5) % 7
        var result: [Date?] = Array(repeating: nil, count: blanks)
        for d in 0..<count {
            result.append(cal.date(byAdding: .day, value: d, to: first))
        }
        return result
    }

    private func dayCell(_ date: Date) -> some View {
        let kind = store.kind(for: date)
        let isToday = Calendar.current.isDateInToday(date)
        let isSelected = Calendar.current.isDate(date, inSameDayAs: selected)
        return Button { selected = date } label: {
            VStack(spacing: 2) {
                Text("\(Calendar.current.component(.day, from: date))")
                    .font(.subheadline.bold())
                    .foregroundColor(isToday ? .white : .primary)
                Text(kind.short).font(.caption2.bold()).foregroundColor(kind.color)
            }
            .frame(height: 52)
            .frame(maxWidth: .infinity)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 10).fill(kind.lightColor)
                    if isToday {
                        RoundedRectangle(cornerRadius: 10)
                            .fill(Color(hex: store.config.widgetAccentHex))
                            .frame(width: 26, height: 26)
                            .offset(y: -9)
                    }
                    if isSelected {
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color(hex: store.config.widgetAccentHex), lineWidth: 2)
                    }
                }
            )
        }
        .buttonStyle(.plain)
    }

    private var detailCard: some View {
        let kind = store.kind(for: selected)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(ShiftStore.dateFormatter.string(from: selected)).font(.headline)
                Spacer()
                Text(kind.name).font(.headline).foregroundColor(kind.color)
            }
            if let iv = store.shiftInterval(for: selected) {
                Text("\(ShiftStore.timeFormatter.string(from: iv.start)) – \(ShiftStore.timeFormatter.string(from: iv.end))，共 \(String(format: "%.1f", store.durationHours(for: selected))) 小时")
                    .font(.subheadline).foregroundColor(.secondary)
            }
            Text(store.isOverridden(selected) ? "这一天是手动改的班次" : "按排班周期自动推算")
                .font(.caption).foregroundColor(.secondary)
            HStack(spacing: 8) {
                ForEach(ShiftKind.allCases) { k in
                    Button(k.name) { store.setOverride(k, for: selected) }
                        .font(.subheadline)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(kind == k ? k.color : k.lightColor)
                        .foregroundColor(kind == k ? .white : k.color)
                        .cornerRadius(10)
                }
                if store.isOverridden(selected) {
                    Button("恢复自动") { store.setOverride(nil, for: selected) }
                        .font(.subheadline)
                        .padding(.horizontal, 12).padding(.vertical, 7)
                        .background(Color.gray.opacity(0.12))
                        .cornerRadius(10)
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white)
        .cornerRadius(18)
        .shadow(color: Color.black.opacity(0.05), radius: 8, y: 2)
    }
}

// MARK: - 统计

struct StatsView: View {
    @EnvironmentObject var store: ShiftStore
    @State private var monthOffset = 0

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    HStack {
                        Button { monthOffset -= 1 } label: { Image(systemName: "chevron.left") }
                        Spacer()
                        Text(monthTitle).font(.headline)
                        Spacer()
                        Button { monthOffset += 1 } label: { Image(systemName: "chevron.right") }
                    }
                    ForEach(ShiftKind.allCases) { kind in
                        HStack {
                            Circle().fill(kind.color).frame(width: 14, height: 14)
                            Text(kind.name).font(.body)
                            Spacer()
                            Text("\(count(kind)) 天").font(.headline)
                        }
                        .padding()
                        .background(Color.white).cornerRadius(14)
                    }
                    HStack {
                        Text("本月工时估算").font(.body)
                        Spacer()
                        Text("\(String(format: "%.0f", totalHours)) 小时").font(.headline)
                    }
                    .padding()
                    .background(Color.white).cornerRadius(14)
                    Text("按班次起止时间计算，未扣休息时间。")
                        .font(.caption).foregroundColor(.secondary)
                }
                .padding()
            }
            .background(cream.ignoresSafeArea())
            .navigationTitle("月统计")
        }
        .navigationViewStyle(.stack)
    }

    private var monthDate: Date {
        Calendar.current.date(byAdding: .month, value: monthOffset, to: Date())!
    }
    private var monthTitle: String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy年M月"
        return f.string(from: monthDate)
    }
    private var monthDays: [Date] {
        let cal = Calendar.current
        let first = cal.date(from: cal.dateComponents([.year, .month], from: monthDate))!
        let count = cal.range(of: .day, in: .month, for: first)!.count
        return (0..<count).compactMap { cal.date(byAdding: .day, value: $0, to: first) }
    }
    private func count(_ kind: ShiftKind) -> Int {
        monthDays.filter { store.kind(for: $0) == kind }.count
    }
    private var totalHours: Double {
        monthDays.reduce(0) { $0 + store.durationHours(for: $1) }
    }
}

// MARK: - 设置

struct SettingsView: View {
    @EnvironmentObject var store: ShiftStore

    var body: some View {
        NavigationView {
            Form {
                Section(header: Text("排班模板")) {
                    Picker("模板", selection: templateBinding) {
                        ForEach(shiftTemplates) { t in
                            Text(t.name).tag(t.id)
                        }
                    }
                    Text("当前循环：" + store.config.cycle.map { $0.short }.joined(separator: " → "))
                        .font(.subheadline).foregroundColor(.secondary)
                    if store.config.templateId == "custom" {
                        customCycleEditor
                    }
                }

                Section(header: Text("校准周期")) {
                    DatePicker("参考日期", selection: referenceDateBinding, displayedComponents: .date)
                    Picker("这天在周期中是", selection: referenceIndexBinding) {
                        ForEach(Array(store.config.cycle.enumerated()), id: \.offset) { i, kind in
                            Text("第 \(i + 1) 天 · \(kind.name)").tag(i)
                        }
                    }
                }

                Section(header: Text("班次时间")) {
                    hourPicker("白班开始", binding: hourBinding(\.dayStartHour))
                    hourPicker("白班结束", binding: hourBinding(\.dayEndHour))
                    hourPicker("夜班开始", binding: hourBinding(\.nightStartHour))
                    hourPicker("夜班结束（次日）", binding: hourBinding(\.nightEndHour))
                }

                Section(header: Text("上班提醒")) {
                    Picker("提前提醒", selection: reminderBinding) {
                        Text("不提醒").tag(-1)
                        Text("准时").tag(0)
                        Text("提前 1 小时").tag(60)
                        Text("提前 12 小时").tag(720)
                    }
                    Button("允许通知权限") { store.requestNotificationPermission() }
                }

                Section(header: Text("小组件颜色")) {
                    Text("主题色").font(.subheadline)
                    presetRow(colors: widgetAccentPresets, selected: store.config.widgetAccentHex) { hex in
                        store.config.widgetAccentHex = hex
                    }
                    ColorPicker("自定义主题色", selection: accentColorBinding)
                    Text("背景色").font(.subheadline)
                    presetRow(colors: widgetBackgroundPresets, selected: store.config.widgetBackgroundHex) { hex in
                        store.config.widgetBackgroundHex = hex
                    }
                    ColorPicker("自定义背景色", selection: backgroundColorBinding)
                    Text("改完颜色后，小组件会自动刷新；若没变，稍等或重新添加小组件。")
                        .font(.caption).foregroundColor(.secondary)
                }

                Section(header: Text("关于")) {
                    Text("数据只存本机，无账号、无联网、无广告。")
                        .font(.subheadline).foregroundColor(.secondary)
                }
            }
            .navigationTitle("设置")
        }
        .navigationViewStyle(.stack)
    }

    private func presetRow(colors: [String], selected: String, action: @escaping (String) -> Void) -> some View {
        HStack(spacing: 10) {
            ForEach(colors, id: \.self) { hex in
                Button { action(hex) } label: {
                    Circle()
                        .fill(Color(hex: hex))
                        .frame(width: 32, height: 32)
                        .overlay(
                            Circle().stroke(
                                selected.uppercased() == hex.uppercased() ? Color.primary : Color.gray.opacity(0.3),
                                lineWidth: selected.uppercased() == hex.uppercased() ? 3 : 1)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
    }

    private var customCycleEditor: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(store.config.cycle.enumerated()), id: \.offset) { i, kind in
                HStack {
                    Text("第 \(i + 1) 天")
                    Spacer()
                    Picker("", selection: cycleKindBinding(i)) {
                        ForEach(ShiftKind.allCases) { k in Text(k.name).tag(k) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 180)
                    Button {
                        if store.config.cycle.count > 1 {
                            store.config.cycle.remove(at: i)
                            clampReferenceIndex()
                            markConfigured()
                        }
                    } label: { Image(systemName: "minus.circle.fill").foregroundColor(.red) }
                }
            }
            Button {
                store.config.cycle.append(.rest)
                markConfigured()
            } label: { Label("加一天", systemImage: "plus.circle") }
        }
    }

    private func hourPicker(_ title: String, binding: Binding<Int>) -> some View {
        Picker(title, selection: binding) {
            ForEach(0..<24, id: \.self) { h in
                Text(String(format: "%02d:00", h)).tag(h)
            }
        }
    }

    private func clampReferenceIndex() {
        if store.config.referenceIndex >= store.config.cycle.count {
            store.config.referenceIndex = max(store.config.cycle.count - 1, 0)
        }
    }

    private func markConfigured() {
        store.config.configured = true
        store.rescheduleNotifications()
    }

    // Bindings
    private var templateBinding: Binding<String> {
        Binding(get: { store.config.templateId }, set: { id in
            store.config.templateId = id
            if let t = shiftTemplates.first(where: { $0.id == id }), id != "custom" {
                store.config.cycle = t.cycle
                clampReferenceIndex()
            }
            markConfigured()
        })
    }
    private var referenceDateBinding: Binding<Date> {
        Binding(get: { store.config.referenceDate }, set: {
            store.config.referenceDate = Calendar.current.startOfDay(for: $0)
            markConfigured()
        })
    }
    private var referenceIndexBinding: Binding<Int> {
        Binding(get: { store.config.referenceIndex }, set: {
            store.config.referenceIndex = $0
            markConfigured()
        })
    }
    private func hourBinding(_ keyPath: WritableKeyPath<AppConfig, Int>) -> Binding<Int> {
        Binding(get: { store.config[keyPath: keyPath] }, set: {
            store.config[keyPath: keyPath] = $0
            markConfigured()
        })
    }
    private var reminderBinding: Binding<Int> {
        Binding(get: { store.config.reminderAdvanceMinutes }, set: {
            store.config.reminderAdvanceMinutes = $0
            if $0 >= 0 { store.requestNotificationPermission() }
            markConfigured()
        })
    }
    private func cycleKindBinding(_ index: Int) -> Binding<ShiftKind> {
        Binding(get: { store.config.cycle[index] }, set: {
            store.config.cycle[index] = $0
            markConfigured()
        })
    }
    private var accentColorBinding: Binding<Color> {
        Binding(get: { Color(hex: store.config.widgetAccentHex) }, set: {
            store.config.widgetAccentHex = $0.hexString
        })
    }
    private var backgroundColorBinding: Binding<Color> {
        Binding(get: { Color(hex: store.config.widgetBackgroundHex) }, set: {
            store.config.widgetBackgroundHex = $0.hexString
        })
    }
}
