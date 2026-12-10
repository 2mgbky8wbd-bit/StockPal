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
                HStack {
                    Text(store.portfolioSummary())
                        .font(.footnote).foregroundColor(.secondary)
                    Spacer()
                }
                HStack {
                    Toggle("交易日 9:20 / 14:50 提醒", isOn: $store.remindersOn)
                        .font(.footnote)
                    if let d = store.lastRefresh {
                        Text("更新 \(d.formatted(date: .omitted, time: .shortened))")
                            .font(.caption2).foregroundColor(.secondary)
                    }
                }
            }
            .padding(.vertical, 4)
        }
    }

    private var usLine: some View {
        HStack(spacing: 12) {
            Image(systemName: "globe.asia.australia").foregroundColor(.blue)
            usItem("纳指", "usIXIC")
            usItem("标普", "usINX")
            usItem("道指", "usDJI")
            usItem("半导体", "usSOXX")
        }
        .font(.footnote)
    }

    private func usItem(_ label: String, _ key: String) -> some View {
        Group {
            if let q = store.usMarket[key] {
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
                    StockDetailView(snapshot: store.snapshots[h.symbol], holding: h)
                } label: {
                    HoldingRow(snapshot: store.snapshots[h.symbol], holding: h, flow: store.flows[h.symbol])
                }
            }
            .onDelete { store.delete(at: $0) }
        }
    }

    // MARK: - 盘面机会榜

    private var hotSection: some View {
        Section("盘面机会 · 主力净流入榜") {
            if store.hotStocks.isEmpty {
                Text("下拉刷新获取").font(.footnote).foregroundColor(.secondary)
            }
            ForEach(store.hotStocks.prefix(10)) { hs in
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
                    if let sym = MarketHelper.symbol(forCode: String(hs.symbol.dropFirst(2))) {
                        if store.holdings.contains(where: { $0.symbol == sym }) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.secondary)
                        } else {
                            Button {
                                store.add(Holding(code: String(hs.symbol.dropFirst(2)),
                                                   symbol: sym, name: hs.name))
                                Task { await store.refreshAll() }
                            } label: {
                                Image(systemName: "plus.circle.fill")
                                    .font(.title3)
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
                Text(holding.displayName).font(.headline)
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
                    Text(String(format: "%.2f", q.current))
                        .font(.title3.weight(.semibold)).monospacedDigit()
                        .foregroundColor(q.changePct >= 0 ? .red : .green)
                    Text(String(format: "%+.2f%%", q.changePct))
                        .font(.caption).monospacedDigit()
                        .foregroundColor(q.changePct >= 0 ? .red : .green)
                } else {
                    Text("—").font(.title3).foregroundColor(.secondary)
                    Text("待刷新").font(.caption).foregroundColor(.secondary)
                }
            }
        }
    }
}
