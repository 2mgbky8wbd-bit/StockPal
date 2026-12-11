import SwiftUI

struct StockDetailView: View {
    let holding: Holding

    @State var buyZone = ""
    @State var sellZone = ""

    @EnvironmentObject var store: AppStore

    var body: some View {
        NavigationStack {
            Group {
                if let snap = store.snapshots.first(where: { $0.value.holding.symbol == holding.symbol })?.value {
                    content(snap)
                } else {
                    ProgressView("加载中…")
                }
            }
            .navigationTitle(holding.displayName)
            .navigationBarTitleDisplayMode(.inline)
        }
        .task { await store.refreshAll() }
    }

    @ViewBuilder
    private func content(_ snap: StockSnapshot) -> some View {
        List {
            if let q = snap.quote { quoteSection(q) }
            if let a = snap.advice { adviceSection(a) }
            customAlertSection(snap)
            flowSection(snap)
            costSection(snap)
            klineSection(snap)
        }
    }

    // MARK: - 实时行情

    private func quoteSection(_ q: Quote) -> some View {
        Section(q.name) {
            HStack {
                Text("现价").foregroundColor(.secondary)
                Spacer()
                Text(String(format: "%.2f", q.current))
                    .font(.title2).bold().monospacedDigit()
                    .foregroundColor(q.changePct >= 0 ? .red : .green)
            }
            HStack {
                Text("涨跌").foregroundColor(.secondary)
                Spacer()
                Text(String(format: "%+.2f（%+.2f%%）", q.change, q.changePct))
                    .foregroundColor(q.changePct >= 0 ? .red : .green)
                    .monospacedDigit()
            }
            HStack {
                Text("今开 / 最高 / 最低").foregroundColor(.secondary)
                Spacer()
                Text(String(format: "%.2f / %.2f / %.2f", q.open, q.high, q.low))
                    .monospacedDigit()
            }
            HStack {
                Text("成交量 / 换手").foregroundColor(.secondary)
                Spacer()
                Text(String(format: "%.0f万手 / %.2f%%", q.volume / 1e4, q.turnover))
                    .monospacedDigit()
            }
            if let ts = q.timestamp {
                HStack {
                    Text("更新时间").foregroundColor(.secondary)
                    Spacer()
                    Text(ts).font(.caption2)
                }
            }
        }
    }

    // MARK: - 建议卡

    private func adviceSection(_ a: Advice) -> some View {
        Section("体检卡") {
            HStack {
                Text(a.judgment.displayName)
                    .font(.headline)
                    .foregroundColor(a.judgment.color)
                Spacer()
                Text(a.score, format: "%.0f 分")
                    .font(.headline).bold()
            }
            if !a.details.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(a.details, id: \.self) { d in
                        Text("· " + d).font(.subheadline).foregroundColor(.secondary)
                    }
                }
            }
        }
    }

    // MARK: - 自定义买卖提醒（手工价位）

    @ViewBuilder
    private func customAlertSection(_ snap: StockSnapshot) -> some View {
        let existing = store.customAlerts.first { $0.symbol == snap.holding.symbol }
        Section("自定义买卖提醒") {
            HStack {
                Text("低吸区").foregroundColor(.secondary)
                Spacer()
                TextField("如 13.11-13.50", text: $buyZone)
                    .textFieldStyle(.roundedBorder)
            }
            HStack {
                Text("减仓区").foregroundColor(.secondary)
                Spacer()
                TextField("如 9.00-10.00", text: $sellZone)
                    .textFieldStyle(.roundedBorder)
            }
            if existing?.buyLow != nil || existing?.sellLow != nil {
                HStack {
                    if let lo = existing?.buyLow, let hi = existing?.buyHigh {
                        Text("低吸区 \(String(format: "%.2f", lo))-\(String(format: "%.2f", hi))")
                            .font(.caption).foregroundColor(.secondary).monospacedDigit()
                    }
                    Spacer()
                    if let lo = existing?.sellLow, let hi = existing?.sellHigh {
                        Text("减仓区 \(String(format: "%.2f", lo))-\(String(format: "%.2f", hi))")
                            .font(.caption).foregroundColor(.orange).monospacedDigit()
                    }
                }
            }
            Button {
                store.saveCustomAlert(symbol: snap.holding.symbol, name: snap.holding.displayName,
                                      buyZone: buyZone, sellZone: sellZone)
            } label: {
                Text(existing == nil ? "设定买卖提醒" : "更新买卖提醒")
                    .frame(maxWidth: .infinity).font(.headline)
            }
            .buttonStyle(.borderedProminent)
            if existing != nil {
                Button("删除提醒") {
                    store.deleteCustomAlert(symbol: snap.holding.symbol)
                    buyZone = ""; sellZone = ""
                }
                .frame(maxWidth: .infinity).foregroundColor(.red)
            }
        }
    }

    // MARK: - 资金流

    private func flowSection(_ snap: StockSnapshot) -> some View {
        Section("资金流（主力净流入）") {
            if snap.klines.isEmpty {
                Text("暂无数据").foregroundColor(.secondary)
            } else {
                let total = snap.klines.reduce(0.0) { $0 + $1.mainInflow }
                HStack {
                    Text("近 \(snap.klines.count) 日累计").foregroundColor(.secondary)
                    Spacer()
                    Text(String(format: "%+.0f 万", total / 1e4))
                        .foregroundColor(total >= 0 ? .red : .green)
                        .monospacedDigit()
                }
                let recent = Array(snap.klines.suffix(5).reversed())
                ForEach(recent, id: \.date) { k in
                    HStack {
                        Text(String(k.date.suffix(5)))
                            .font(.subheadline).monospacedDigit()
                            .foregroundColor(.secondary)
                        Spacer()
                        Text(String(format: "%+.0f 万", k.mainInflow / 1e4))
                            .font(.subheadline).monospacedDigit()
                            .foregroundColor(k.mainInflow >= 0 ? .red : .green)
                    }
                }
            }
        }
    }

    // MARK: - 成本

    private func costSection(_ snap: StockSnapshot) -> some View {
        Section("成本") {
            HStack {
                Text("成本").foregroundColor(.secondary)
                Spacer()
                Text(String(format: "%.3f", snap.holding.cost)).monospacedDigit()
            }
            if let q = snap.quote {
                let pnl = (q.current - snap.holding.cost) * snap.holding.quantity
                let pnlPct = snap.holding.cost > 0 ? (q.current / snap.holding.cost - 1) * 100 : 0
                HStack {
                    Text("浮动盈亏").foregroundColor(.secondary)
                    Spacer()
                    Text(String(format: "%+.0f 元（%+.2f%%）", pnl, pnlPct))
                        .monospacedDigit()
                        .foregroundColor(pnl >= 0 ? .red : .green)
                }
            }
        }
    }

    // MARK: - 近期走势

    private func klineSection(_ snap: StockSnapshot) -> some View {
        Section("近12个交易日") {
            let recent = Array(snap.klines.suffix(12).reversed())
            ForEach(recent, id: \.date) { k in
                HStack {
                    Text(String(k.date.suffix(5)))
                        .font(.subheadline).monospacedDigit()
                        .foregroundColor(.secondary)
                    Spacer()
                    if let prev = snap.klines.first(where: { $0.date == k.date })?.close,
                       let idx = snap.klines.firstIndex(where: { $0.date == k.date }), idx > 0 {
                        let pct = (k.close / snap.klines[idx - 1].close - 1) * 100
                        Text(String(format: "%.2f  (%+.2f%%)", k.close, pct))
                            .font(.subheadline).monospacedDigit()
                            .foregroundColor(pct >= 0 ? .red : .green)
                    } else {
                        Text(String(format: "%.2f", k.close))
                            .font(.subheadline).monospacedDigit()
                    }
                }
            }
        }
    }
}
