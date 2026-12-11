import Foundation

@MainActor
final class AppStore: ObservableObject {
    @Published var holdings: [Holding] = [] {
        didSet { persist() }
    }
    @Published var snapshots: [String: StockSnapshot] = [:]
    @Published var cnIndex: [String: Quote] = [:]
    @Published var flows: [String: FundFlow] = [:]
    @Published var hotStocks: [HotStock] = []
    @Published var sectorFlows: [SectorFlow] = []
    @Published var lastRefresh: Date?
    @Published var isLoading = false
    @Published var customAlerts: [CustomAlert] = AppStore.loadCustom()
    private var tickCount = 0
    private var ticking = false
    private var lastKlineFetch: Date?
    private var alertZones: [String: [String: Any]] = AppStore.loadZones()
    @Published var remindersOn: Bool {
        didSet {
            UserDefaults.standard.set(remindersOn, forKey: "reminders")
            if remindersOn {
                NotificationManager.shared.schedulePlan(with: portfolioSummary())
            } else {
                NotificationManager.shared.cancelAll()
            }
        }
    }

    private let holdingsKey = "holdings_v1"

    init() {
        if let data = UserDefaults.standard.data(forKey: holdingsKey),
           let h = try? JSONDecoder().decode([Holding].self, from: data) {
            holdings = h
        }
        remindersOn = UserDefaults.standard.object(forKey: "reminders") as? Bool ?? true
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(holdings) {
            UserDefaults.standard.set(data, forKey: holdingsKey)
        }
    }

    // MARK: - 买卖区提醒（前台秒级 tick + 后台 fetch 共用）

    /// 区位码：0中间 1支撑低吸区 2压力减仓区 3跌破支撑 4突破压力
    static func zoneOf(price: Double, s: Double, r: Double) -> Int {
        if price <= s * 0.992 { return 3 }
        if price <= s * 1.008 { return 1 }
        if price >= r * 1.008 { return 4 }
        if price >= r * 0.992 { return 2 }
        return 0
    }

    // MARK: - 自定义买卖提醒（手工价位）+ 涨停开板检测

    private static let cdKey = "custom_cds_v1"
    private static let limitKey = "limit_state_v1"

    static func loadCustom() -> [CustomAlert] {
        if let d = UserDefaults.standard.data(forKey: "custom_alerts_v1"),
           let l = try? JSONDecoder().decode([CustomAlert].self, from: d) { return l }
        return []
    }
    static func saveCustom(_ list: [CustomAlert]) {
        if let d = try? JSONEncoder().encode(list) { UserDefaults.standard.set(d, forKey: "custom_alerts_v1") }
    }
    static func loadCustomCds() -> [String: Double] {
        if let d = UserDefaults.standard.data(forKey: cdKey),
           let c = try? JSONDecoder().decode([String: Double].self, from: d) { return c }
        return [:]
    }
    static func saveCustomCds(_ c: [String: Double]) {
        if let d = try? JSONEncoder().encode(c) { UserDefaults.standard.set(d, forKey: cdKey) }
    }
    static func loadLimitState() -> [String: Bool] {
        if let d = UserDefaults.standard.data(forKey: limitKey),
           let s = try? JSONDecoder().decode([String: Bool].self, from: d) { return s }
        return [:]
    }
    static func saveLimitState(_ s: [String: Bool]) {
        if let d = try? JSONEncoder().encode(s) { UserDefaults.standard.set(d, forKey: limitKey) }
    }

    // MARK: - 自动盯盘提醒（全自动：支/压区位 + 形态变化 + 涨停开板，无需设置）

    private static let adviceStateKey = "advice_state_v1"

    static func loadAdviceStates() -> [String: String] {
        if let d = UserDefaults.standard.data(forKey: adviceStateKey),
           let s = try? JSONDecoder().decode([String: String].self, from: d) { return s }
        return [:]
    }
    static func saveAdviceStates(_ s: [String: String]) {
        if let d = try? JSONEncoder().encode(s) { UserDefaults.standard.set(d, forKey: adviceStateKey) }
    }

    /// 形态/诊断变化提醒：advice.state（箱体整理/拉升后整理/派发等）变化时弹通知
    static func checkAdviceChanges(snapshots: [String: StockSnapshot], quotes: [String: Quote]) -> Bool {
        var fired = false
        var states = loadAdviceStates()
        let cal = Calendar.current
        let c = cal.dateComponents([.weekday, .hour, .minute], from: Date())
        let wd = c.weekday ?? 0, hm = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        let inSession = wd >= 2 && wd <= 6 && ((hm >= 550 && hm <= 700) || (hm >= 770 && hm <= 910))
        guard inSession else { return false }
        for (sym, snap) in snapshots {
            guard snap.holding.quantity > 0 else { continue }
            guard let q = quotes[sym], snap.klines.count >= 20,
                  let a = AnalysisEngine.analyze(quote: q, klines: snap.klines, code: snap.holding.code) else { continue }
            let newState = a.state
            guard !newState.isEmpty else { continue }
            if states[sym] == nil { states[sym] = newState; continue } // 首次只记录
            if states[sym] == newState { continue }
            let nm = snap.holding.displayName
            NotificationManager.shared.sendNow(
                title: "形态变化 · \(nm)",
                body: String(format: "%@ 诊断变化：%@ → %@（现价%.2f，%@）",
                            nm, states[sym]!, newState, q.current, a.headline))
            states[sym] = newState
            fired = true
        }
        if fired { saveAdviceStates(states) }
        return fired
    }

    /// 涨停幅度：创业板/科创板 20%，其余 10%
    private static func limitPct(_ symbol: String) -> Double {
        let code = String(symbol.dropFirst(2))
        return (code.hasPrefix("30") || code.hasPrefix("68")) ? 19.9 : 9.9
    }

    /// 自定义买卖区提醒 + 涨停开板检测（前台 tick 与后台 fetch 共用）
    @discardableResult
    static func checkExtraAlerts(quotes: [String: Quote], symbols: [String]) -> Bool {
        var fired = false
        let now = Date().timeIntervalSince1970
        let cal = Calendar.current
        let c = cal.dateComponents([.weekday, .hour, .minute], from: Date())
        let wd = c.weekday ?? 0, hm = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        let inSession = wd >= 2 && wd <= 6 && ((hm >= 550 && hm <= 700) || (hm >= 770 && hm <= 910))

        // ① 自定义买卖区（进入区间即提醒，15 分钟冷却）
        var cds = loadCustomCds()
        for ca in loadCustom() {
            guard let q = quotes[ca.symbol] else { continue }
            let nm = ca.name.isEmpty ? ca.symbol : ca.name
            if let lo = ca.buyLow, let hi = ca.buyHigh, q.current >= lo, q.current <= hi,
               inSession, now - (cds[ca.symbol + "_buy"] ?? 0) > 900 {
                NotificationManager.shared.sendNow(
                    title: "买卖提醒 · 买点",
                    body: String(format: "%@ %.2f 进入低吸区 %.2f-%.2f，按计划执行", nm, q.current, lo, hi))
                cds[ca.symbol + "_buy"] = now; fired = true
            }
            if let lo = ca.sellLow, let hi = ca.sellHigh, q.current >= lo, q.current <= hi,
               inSession, now - (cds[ca.symbol + "_sell"] ?? 0) > 900 {
                NotificationManager.shared.sendNow(
                    title: "买卖提醒 · 卖点",
                    body: String(format: "%@ %.2f 进入减仓区 %.2f-%.2f，按计划执行", nm, q.current, lo, hi))
                cds[ca.symbol + "_sell"] = now; fired = true
            }
        }
        if fired { saveCustomCds(cds) }

        // ② 涨停开板检测（封板→开板瞬间提醒）
        var state = loadLimitState()
        for sym in symbols {
            guard let q = quotes[sym], q.changePct.isFinite else { continue }
            let atLimit = q.changePct >= limitPct(sym)
            if let was = state[sym], was, !atLimit {
                NotificationManager.shared.sendNow(
                    title: "涨停开板提醒",
                    body: String(format: "%@ %.2f 开板（%.2f%%），放量换手看承接——分歧转一致的关键时刻",
                                q.name.isEmpty ? sym : q.name, q.current, q.changePct))
                fired = true
            }
            state[sym] = atLimit
        }
        if fired { saveLimitState(state) }
        return fired
    }

    func saveCustomAlert(symbol: String, name: String, buyZone: String, sellZone: String) {
        func parse(_ s: String) -> (Double, Double)? {
            let p = s.split(separator: "-").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            if p.count == 2 { return (p[0], p[1]) }
            if p.count == 1, let v = p.first, v > 0 { return (v, v) }
            return nil
        }
        var list = Self.loadCustom().filter { $0.symbol != symbol }
        var ca = CustomAlert(symbol: symbol, name: name)
        if let (lo, hi) = parse(buyZone) { ca.buyLow = lo; ca.buyHigh = hi }
        if let (lo, hi) = parse(sellZone) { ca.sellLow = lo; ca.sellHigh = hi }
        list.append(ca)
        Self.saveCustom(list)
        customAlerts = list
    }

    func deleteCustomAlert(symbol: String) {
        customAlerts = Self.loadCustom().filter { $0.symbol != symbol }
        Self.saveCustom(customAlerts)
    }

    /// 检查并弹提醒（zones 会写回）。返回是否触发了通知。
    @discardableResult
    static func checkAlerts(quotes: [String: Quote], zones: inout [String: [String: Any]]) -> Bool {
        var fired = false
        let now = Date().timeIntervalSince1970
        let cal = Calendar.current
        let c = cal.dateComponents([.weekday, .hour, .minute], from: Date())
        let wd = c.weekday ?? 0, hm = (c.hour ?? 0) * 60 + (c.minute ?? 0)
        // 只在交易时段附近提醒（9:10-11:40 / 12:50-15:10，周一~周五）
        let inSession = wd >= 2 && wd <= 6 && ((hm >= 550 && hm <= 700) || (hm >= 770 && hm <= 910))
        for (sym, info) in zones {
            guard let q = quotes[sym],
                  let s = info["s"] as? Double, let r = info["r"] as? Double else { continue }
            let name = (info["name"] as? String) ?? sym
            let lastZone = (info["z"] as? Int) ?? 0
            let lastT = (info["t"] as? Double) ?? 0
            let z = zoneOf(price: q.current, s: s, r: r)
            defer { zones[sym]?["z"] = z }
            guard z != lastZone, z != 0 else { continue }
            // 首次见到该股不弹（避免开屏轰炸），只记状态
            if lastZone == 0 && (info["seen"] as? Bool) != true {
                zones[sym]?["seen"] = true
                continue
            }
            guard inSession, now - lastT > 900 else { continue } // 15分钟冷却
            let msg: String
            switch z {
            case 1: msg = String(format: "%@ %.2f 回踩支撑%.2f，进入低吸区", name, q.current, s)
            case 2: msg = String(format: "%@ %.2f 触及压力%.2f，减仓窗口", name, q.current, r)
            case 3: msg = String(format: "%@ %.2f 跌破支撑%.2f，注意止损", name, q.current, s)
            default: msg = String(format: "%@ %.2f 突破压力%.2f，趋势转强", name, q.current, r)
            }
            let action = (z == 1 || z == 4) ? "买点" : "卖点"
            NotificationManager.shared.sendNow(title: "买卖提醒 · \(action)", body: msg)
            zones[sym]?["t"] = now
            fired = true
        }
        return fired
    }

    static func loadZones() -> [String: [String: Any]] {
        (UserDefaults.standard.dictionary(forKey: "alert_zones") as? [String: [String: Any]]) ?? [:]
    }

    static func saveZones(_ zones: [String: [String: Any]]) {
        UserDefaults.standard.set(zones, forKey: "alert_zones")
    }

    /// 从当前快照刷新提醒区数据（refreshAll 后调用）
    func syncZones() {
        var z = Self.loadZones()
        for (sym, snap) in snapshots {
            guard let a = snap.advice, let s = a.support, let r = a.resistance else { continue }
            var info = z[sym] ?? [:]
            info["name"] = snap.holding.displayName
            info["s"] = s
            info["r"] = r
            z[sym] = info
        }
        Self.saveZones(z)
    }

    // MARK: - 快照查询（持仓 or 临时浏览的股票）

    @Published var guestSnapshots: [String: StockSnapshot] = [:]

    func snapshot(for symbol: String) -> StockSnapshot? {
        snapshots[symbol] ?? guestSnapshots[symbol]
    }

    /// 盘面机会等非持仓股票：按需拉一份快照供详情页用
    func loadSnapshot(for h: Holding) async {
        guard snapshots[h.symbol] == nil, guestSnapshots[h.symbol] == nil else { return }
        let quote = await DataService.shared.fetchQuotes(symbols: [h.symbol])[h.symbol]
        let kl = await DataService.shared.fetchKlines(symbol: h.symbol)
        let advice = AnalysisEngine.analyze(quote: quote, klines: kl, code: h.code)
        guestSnapshots[h.symbol] = StockSnapshot(holding: h, quote: quote,
                                                  klines: kl, advice: advice)
        if let f = await DataService.shared.fetchFundFlows(symbols: [h.symbol])[h.symbol] {
            flows[h.symbol] = f
        }
    }

    // MARK: - 持仓管理

    func add(_ h: Holding) {
        guard !holdings.contains(where: { $0.symbol == h.symbol }) else { return }
        holdings.append(h)
    }

    /// 添加并只加载这一只（不全量刷新，秒出）
    func addHolding(_ h: Holding) async {
        guard !holdings.contains(where: { $0.symbol == h.symbol }) else { return }
        holdings.append(h)
        await loadOne(h)
    }

    /// 只拉单只股票的行情/K线/建议/资金（不动其他持仓）
    func loadOne(_ h: Holding) async {
        let quote = await DataService.shared.fetchQuotes(symbols: [h.symbol])[h.symbol]
        let kl = await DataService.shared.fetchKlines(symbol: h.symbol)
        let advice = AnalysisEngine.analyze(quote: quote, klines: kl, code: h.code)
        var hh = h
        if let q = quote, !q.name.isEmpty { hh.name = q.name }
        snapshots[h.symbol] = StockSnapshot(holding: hh, quote: quote,
                                            klines: kl, advice: advice)
        if let f = await DataService.shared.fetchFundFlows(symbols: [h.symbol])[h.symbol] {
            flows[h.symbol] = f
        }
    }

    func delete(at offsets: IndexSet) {
        let removed = offsets.map { holdings[$0].symbol }
        holdings.remove(atOffsets: offsets)
        for s in removed { snapshots[s] = nil }
    }

    private let indexSymbols = ["sh000001", "sz399001", "sz399006", "sh000688"]

    // MARK: - 刷新（行情 + K线 + 建议 + A股指数 + 板块资金流）

    func refreshAll() async {
        guard !isLoading, !holdings.isEmpty else { return }
        isLoading = true
        defer { isLoading = false }

        let symbols = holdings.map { $0.symbol }

        // A股四大指数
        // 四路请求并行（原来串行排队，7个请求要7秒+）
        async let cnIdx = DataService.shared.fetchQuotes(symbols: indexSymbols)
        async let sect = DataService.shared.fetchSectorFlows()
        async let fl = DataService.shared.fetchFundFlows(symbols: symbols)
        async let qs = DataService.shared.fetchQuotes(symbols: symbols)

        cnIndex = await cnIdx
        sectorFlows = await sect
        flows = await fl
        let quotes = await qs

        // K线 5 分钟内不重拉（日线一天才变一次），直接复用缓存
        let klinesFresh = lastKlineFetch.map { Date().timeIntervalSince($0) < 300 } ?? false

        var snaps: [String: StockSnapshot] = [:]
        if klinesFresh {
            for h in holdings {
                var hh = h
                if let q = quotes[h.symbol], !q.name.isEmpty { hh.name = q.name }
                if let old = snapshots[h.symbol] {
                    snaps[h.symbol] = StockSnapshot(holding: hh, quote: quotes[h.symbol],
                                                    klines: old.klines, advice: old.advice)
                } else {
                    let kl = await DataService.shared.fetchKlines(symbol: h.symbol)
                    let advice = AnalysisEngine.analyze(quote: quotes[h.symbol], klines: kl, code: h.code)
                    snaps[h.symbol] = StockSnapshot(holding: hh, quote: quotes[h.symbol],
                                                    klines: kl, advice: advice)
                }
            }
        } else {
            await withTaskGroup(of: (String, [KLine], Quote?).self) { group in
                for h in holdings {
                    let q = quotes[h.symbol]
                    group.addTask {
                        let kl = await DataService.shared.fetchKlines(symbol: h.symbol)
                        return (h.symbol, kl, q)
                    }
                }
                for await (sym, kl, q) in group {
                    if let h = holdings.first(where: { $0.symbol == sym }) {
                        var hh = h
                        if let qq = q, !qq.name.isEmpty { hh.name = qq.name }
                        let advice = AnalysisEngine.analyze(quote: q, klines: kl, code: h.code)
                        snaps[sym] = StockSnapshot(holding: hh, quote: q, klines: kl, advice: advice)
                    }
                }
            }
            lastKlineFetch = Date()
        }
        // 名称写回持仓
        holdings = holdings.map { h in
            var copy = h
            if let q = quotes[h.symbol], !q.name.isEmpty, h.name != q.name {
                copy.name = q.name
            }
            return copy
        }
        snapshots = snaps
        lastRefresh = Date()
        syncZones()
        alertZones = Self.loadZones()

        if remindersOn {
            NotificationManager.shared.schedulePlan(with: portfolioSummary())
        }
    }

    // MARK: - 秒级实时刷新（只拉行情+指数，K线/建议不动；每60秒顺带刷资金流/板块）

    func tickQuotes() async {
        guard !ticking, !holdings.isEmpty else { return }
        ticking = true
        defer { ticking = false }
        tickCount += 1

        let symbols = holdings.map { $0.symbol }
        var all = symbols
        all.append(contentsOf: indexSymbols)
        let quotes = await DataService.shared.fetchQuotes(symbols: all)
        guard !quotes.isEmpty else { return }

        for (sym, q) in quotes {
            if indexSymbols.contains(sym) {
                cnIndex[sym] = q
            } else if snapshots[sym] != nil {
                snapshots[sym]?.quote = q
                if snapshots[sym]?.holding.name.isEmpty == true, !q.name.isEmpty {
                    snapshots[sym]?.holding.name = q.name
                }
            }
        }
        lastRefresh = Date()

        // 买卖区实时检查（支撑/压力）
        if !alertZones.isEmpty {
            let fired = Self.checkAlerts(quotes: quotes, zones: &alertZones)
            if fired { Self.saveZones(alertZones) }
        }

        // 自定义买卖区（手工价位）+ 涨停开板检测
        Self.checkExtraAlerts(quotes: quotes, symbols: symbols)

        // 形态/诊断变化自动提醒（每 10 秒重算一次建议，形态变了就弹）
        if tickCount % 10 == 0, Self.checkAdviceChanges(snapshots: snapshots, quotes: quotes) {
            // fired
        }

        // 每 60 秒轮询板块/主力资金；为空时 10 秒重试
        let needFast = sectorFlows.isEmpty
        if tickCount % 60 == 0 || (needFast && tickCount % 10 == 0) {
            let symbols2 = holdings.map { $0.symbol }
            sectorFlows = await DataService.shared.fetchSectorFlows()
            flows = await DataService.shared.fetchFundFlows(symbols: symbols2)
        }
    }

    // MARK: - 持仓总评（用于推送和首页卡片）

    func portfolioSummary() -> String {
        let withAdvice = snapshots.values.filter { $0.advice != nil }
        guard !withAdvice.isEmpty else {
            return "打开App刷新，生成今日作战计划"
        }
        let sorted = withAdvice.sorted { ($0.advice?.score ?? 0) > ($1.advice?.score ?? 0) }
        var lines: [String] = []

        // A股大盘
        var idxBits: [String] = []
        if let q = cnIndex["sh000001"] { idxBits.append("上证\(String(format: "%+.2f%%", q.changePct))") }
        if let q = cnIndex["sz399006"] { idxBits.append("创业板\(String(format: "%+.2f%%", q.changePct))") }
        if !idxBits.isEmpty { lines.append("大盘 " + idxBits.joined(separator: " ")) }

        if let best = sorted.first, let a = best.advice {
            lines.append("形态最好 \(best.holding.displayName)：\(a.state)，持有为主")
        }
        if sorted.count > 1, let worst = sorted.last, let a = worst.advice {
            lines.append("最弱 \(worst.holding.displayName)：\(a.state)，优先处理")
        }
        let states = Dictionary(grouping: withAdvice, by: { $0.advice?.state ?? "" })
            .map { "\($0.value.count)只\($0.key)" }
            .joined(separator: " / ")
        lines.append(states)
        lines.append("仓位向趋势票集中，高位票逢强兑现")
        return lines.joined(separator: "；")
    }

    // MARK: - 盈亏

    func profit(of snapshot: StockSnapshot) -> Double? {
        guard let q = snapshot.quote,
              snapshot.holding.cost > 0, snapshot.holding.quantity > 0 else { return nil }
        return (q.current - snapshot.holding.cost) * snapshot.holding.quantity
    }
}
