import Foundation

@MainActor
final class AppStore: ObservableObject {
    @Published var holdings: [Holding] = [] {
        didSet { persist() }
    }
    @Published var snapshots: [String: StockSnapshot] = [:]
    @Published var usMarket: [String: Quote] = [:]
    @Published var flows: [String: FundFlow] = [:]
    @Published var hotStocks: [HotStock] = []
    @Published var lastRefresh: Date?
    @Published var isLoading = false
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

    // MARK: - 持仓管理

    func add(_ h: Holding) {
        guard !holdings.contains(where: { $0.symbol == h.symbol }) else { return }
        holdings.append(h)
    }

    func delete(at offsets: IndexSet) {
        let removed = offsets.map { holdings[$0].symbol }
        holdings.remove(atOffsets: offsets)
        for s in removed { snapshots[s] = nil }
    }

    // MARK: - 刷新（行情 + K线 + 建议 + 隔夜美股）

    func refreshAll() async {
        guard !isLoading, !holdings.isEmpty else { return }
        isLoading = true
        defer { isLoading = false }

        let symbols = holdings.map { $0.symbol }

        // 隔夜美股指数（一次请求）
        usMarket = await DataService.shared.fetchQuotes(
            symbols: ["usDJI", "usIXIC", "usINX", "usSOXX"])

        // 盘面机会 + 持仓资金流向（一次请求）
        hotStocks = await DataService.shared.fetchHotStocks()
        flows = await DataService.shared.fetchFundFlows(symbols: symbols)

        // A股实时行情（一次请求批量拉）
        let quotes = await DataService.shared.fetchQuotes(symbols: symbols)

        var snaps: [String: StockSnapshot] = [:]
        for h in holdings {
            var holding = h
            if let q = quotes[h.symbol], !q.name.isEmpty {
                holding.name = q.name
            }
            let quote = quotes[h.symbol]
            let kl = await DataService.shared.fetchKlines(symbol: h.symbol)
            let advice = AnalysisEngine.analyze(quote: quote, klines: kl, code: h.code)
            snaps[h.symbol] = StockSnapshot(holding: holding, quote: quote,
                                            klines: kl, advice: advice)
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

        if remindersOn {
            NotificationManager.shared.schedulePlan(with: portfolioSummary())
        }
    }

    // MARK: - 持仓总评（用于推送和首页卡片）

    func portfolioSummary() -> String {
        let withAdvice = snapshots.values.filter { $0.advice != nil }
        guard !withAdvice.isEmpty else {
            return "打开持仓参谋刷新，生成今日作战计划"
        }
        let sorted = withAdvice.sorted { ($0.advice?.score ?? 0) > ($1.advice?.score ?? 0) }
        var lines: [String] = []

        // 隔夜美股
        var usBits: [String] = []
        if let n = usMarket["usIXIC"] { usBits.append("纳指\(String(format: "%+.2f%%", n.changePct))") }
        if let s = usMarket["usSOXX"] { usBits.append("半导体\(String(format: "%+.2f%%", s.changePct))") }
        if !usBits.isEmpty { lines.append("隔夜美股 " + usBits.joined(separator: " ")) }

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
