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
            }
            .navigationTitle("持仓参谋")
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
                    HoldingRow(snapshot: store.snapshots[h.symbol], holding: h)
                }
            }
            .onDelete { store.delete(at: $0) }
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

    private var quote: Quote? { snapshot?.quote }

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(holding.displayName).font(.headline)
                Text(holding.code).font(.caption).foregroundColor(.secondary)
                if let a = snapshot?.advice {
                    Text(a.headline)
                        .font(.caption)
                        .foregroundColor(a.score >= 70 ? .red : (a.score >= 45 ? .orange : .green))
                        .lineLimit(1)
                } else {
                    Text(store_placeholder)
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

    private var store_placeholder: String { "待刷新" }
}
