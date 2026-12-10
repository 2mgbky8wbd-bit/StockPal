import SwiftUI

struct HoldingsListView: View {
    @EnvironmentObject var store: AppStore
    @State private var showAdd = false
    @State private var showScan = false

    var body: some View {
        NavigationView {
            List {
                if !store.snapshots.isEmpty { summarySection }
                holdingsSection
                if !store.sectorFlows.isEmpty { sectorSection }
                if !store.hotStocks.isEmpty { hotSection }
            }
            .navigationTitle("")
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) { refreshButton }
                ToolbarItem(placement: .navigationBarTrailing) {
                    HStack(spacing: 14) {
                        Button { showScan = true } label: { Image(systemName: "photo.on.rectangle") }
                        Button { showAdd = true } label: { Image(systemName: "plus") }
                    }
                }
            }
            .sheet(isPresented: $showAdd) {
                AddHoldingView(store: store)
            }
            .refreshable { await store.refreshAll() }
            .sheet(isPresented: $showScan) {
                ImageImportView(store: store)
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                Task { await store.tickQuotes() }
            }
            .task {
                // 秒级实时刷新：App 在前台时每秒自动拉行情，免点击
                while !Task.isCancelled {
                    await store.tickQuotes()
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    // MARK: - 持仓体检卡

    private var summarySection: some View {
        Section("持仓体检") {
            VStack(alignment: .leading, spacing: 8) {
                let sorted = store.snapshots.values
                    .filter { $0.advice != nil }
                    .sorted { ($0.advice?.score ?? 0) > ($1.advice?.score ?? 0) }
                if let best = sorted.first, let a = best.advice {
                    HStack(spacing: 6) {
                        Image(systemName: "crown.fill").foregroundColor(.orange)
                        Text("形态最好：\(best.holding.displayName)（\(a.state)）").font(.subheadline)
                    }
                }
                if sorted.count > 1, let worst = sorted.last, let a = worst.advice {
                    HStack(spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.red)
                        Text("最弱：\(worst.holding.displayName)（\(a.state)）优先处理").font(.subheadline)
                    }
                }
                usLine
            }
            .padding(.vertical, 4)
        }
    }

    private var usLine: some View {
        HStack(spacing: 12) {
            Image(systemName: "chart.line.uptrend.xyaxis").foregroundColor(.blue)
            idxItem("上证", "sh000001")
            idxItem("深成", "sz399001")
            idxItem("创业板", "sz399006")
            idxItem("科创50", "sh000688")
        }
        .font(.footnote)
    }

    private func idxItem(_ label: String, _ key: String) -> some View {
        Group {
            if let q = store.cnIndex[key] {
                Text("\(label) \(String(format: "%+.2f%%", q.changePct))")
                    .foregroundColor(q.changePct >= 0 ? .red : .green)
                    .monospacedDigit()
            }
        }
    }

    // MARK: - 持仓列表

    private var holdingsSection: some View {
        Section(store.holdings.isEmpty ? "暂无持仓" : "我的持仓") {
            if store.holdings.isEmpty {
                Text("点右上角 + 添加持仓：输入6位股票代码（沪6、深0/3、北交所4/8/9开头），数量成本选填")
                    .font(.footnote).foregroundColor(.secondary)
            }
            ForEach(store.holdings) { h in
                NavigationLink {
                    StockDetailView(holding: h)
                } label: {
                    HoldingRow(snapshot: store.snapshots[h.symbol], holding: h, flow: store.flows[h.symbol])
                }
            }
            .onDelete { store.delete(at: $0) }
        }
    }

    // MARK: - 行业板块资金流

    private var sectorSection: some View {
        Section("行业板块 · 主力净流入") {
            ForEach(store.sectorFlows.prefix(10)) { sf in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(sf.name).font(.subheadline.weight(.medium))
                        Text("领涨 \(sf.leaderName)")
                            .font(.caption).foregroundColor(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(String(format: "%+.2f%%", sf.changePct))
                            .font(.caption).monospacedDigit()
                            .foregroundColor(sf.changePct >= 0 ? .red : .green)
                        Text(sf.netInflow >= 0
                             ? String(format: "主力+%.1f亿", sf.netInflow / 1e8)
                             : String(format: "主力%.1f亿", sf.netInflow / 1e8))
                            .font(.caption2).monospacedDigit()
                            .foregroundColor(sf.netInflow >= 0 ? .red : .green)
                    }
                }
            }
            Text("按当日主力净流入排序，每 60 秒自动更新")
                .font(.caption2).foregroundColor(.secondary)
        }
    }

    // MARK: - 盘面机会榜

    private var hotSection: some View {
        Section("盘面机会 · 主力净流入榜") {
            if store.hotStocks.isEmpty {
                Text("下拉刷新获取").font(.footnote).foregroundColor(.secondary)
            }
            ForEach(store.hotStocks.prefix(10)) { hs in
                let code6 = String(hs.symbol.dropFirst(2))
                if let sym = MarketHelper.symbol(forCode: code6) {
                    NavigationLink {
                        StockDetailView(holding: Holding(code: code6, symbol: sym, name: hs.name))
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(hs.name).font(.subheadline.weight(.medium))
                                HStack(spacing: 6) {
                                    Text(String(format: "%.2f", hs.price))
                                        .font(.caption).monospacedDigit()
                                    Text(String(format: "%+.2f%%", hs.changePct))
                                        .font(.caption).monospacedDigit()
                                        .foregroundColor(hs.changePct >= 0 ? .red : .green)
                                    Text(hs.netInflow >= 0
                                         ? String(format: "主力+%.0f万", hs.netInflow)
                                         : String(format: "主力%.0f万", hs.netInflow))
                                        .font(.caption2)
                                        .foregroundColor(hs.netInflow >= 0 ? .red : .green)
                                }
                            }
                            Spacer()
                            if store.holdings.contains(where: { $0.symbol == sym }) {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.secondary)
                            } else {
                                Button {
                                    store.add(Holding(code: code6, symbol: sym, name: hs.name))
                                    Task { await store.refreshAll() }
                                } label: {
                                    Image(systemName: "plus.circle.fill")
                                        .font(.title3)
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                }
            }
            if store.hotStocks.isEmpty == false {
                Text("按当日主力净流入排序，前 12 名；点 + 直接加入持仓")
                    .font(.caption2).foregroundColor(.secondary)
            }
        }
    }

    private var refreshButton: some View {
        Button {
            Task { await store.refreshAll() }
        } label: {
            if store.isLoading {
                ProgressView()
            } else {
                Image(systemName: "arrow.clockwise")
            }
        }
    }
}

// MARK: - 单行

struct HoldingRow: View {
    let snapshot: StockSnapshot?
    let holding: Holding
    var flow: FundFlow?

    private var quote: Quote? { snapshot?.quote }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(holding.displayName).font(.headline)
                    if let a = snapshot?.advice {
                        if let s = a.support {
                            Text("支\(String(format: "%.2f", s))")
                                .font(.caption2).foregroundColor(.green)
                        }
                        if let r = a.resistance {
                            Text("压\(String(format: "%.2f", r))")
                                .font(.caption2).foregroundColor(.red)
                        }
                    }
                }
                HStack(spacing: 6) {
                    Text(holding.code).font(.caption).foregroundColor(.secondary)
                    if let f = flow {
                        Text(f.net >= 0
                             ? String(format: "主力+%.0f万", f.net)
                             : String(format: "主力%.0f万", f.net))
                            .font(.caption2)
                            .foregroundColor(f.net >= 0 ? .red : .green)
                    }
                }
                if let a = snapshot?.advice {
                    Text(a.headline)
                        .font(.caption)
                        .foregroundColor(a.score >= 70 ? .red : (a.score >= 45 ? .orange : .green))
                        .lineLimit(1)
                } else {
                    Text("待刷新")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                if let q = quote {
                    Text(String(format: "%+.2f%%", q.changePct))
                        .font(.title3.weight(.semibold)).monospacedDigit()
                        .foregroundColor(q.changePct >= 0 ? .red : .green)
                    Text(String(format: "%.2f", q.current))
                        .font(.caption).monospacedDigit()
                        .foregroundColor(.secondary)
                } else {
                    Text("—").font(.title3).foregroundColor(.secondary)
                    Text("待刷新").font(.caption).foregroundColor(.secondary)
                }
            }
        }
    }
}
