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
    private var tickCount = 0
    private var ticking = false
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
        cnIndex = await DataService.shared.fetchQuotes(symbols: indexSymbols)

        // 盘面机会 + 持仓资金流向 + 行业板块资金流
        sectorFlows = await DataService.shared.fetchSectorFlows()
        hotStocks = await DataService.shared.fetchHotStocks()
        flows = await DataService.shared.fetchFundFlows(symbols: symbols)

        // A股实时行情（一次请求批量拉）
        let quotes = await DataService.shared.fetchQuotes(symbols: symbols)

        var snaps: [String: StockSnapshot] = [:]
        // K线并行拉（原来逐只串行，5只持仓要5秒+）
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

        // 每 60 秒轮询板块/机会榜/主力资金；为空时 10 秒重试
        let needFast = sectorFlows.isEmpty || hotStocks.isEmpty
        if tickCount % 60 == 0 || (needFast && tickCount % 10 == 0) {
            let symbols2 = holdings.map { $0.symbol }
            sectorFlows = await DataService.shared.fetchSectorFlows()
            hotStocks = await DataService.shared.fetchHotStocks()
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
