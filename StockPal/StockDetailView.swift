import SwiftUI

struct StockDetailView: View {
    let holding: Holding

    @State var buyZone = ""
    @State var sellZone = ""

    @EnvironmentObject var store: AppStore
    private var snapshot: StockSnapshot? { store.snapshot(for: holding.symbol) }

    var body: some View {
        Group {
            if let snap = snapshot {
                content(snap)
            } else {
                ProgressView("加载中…")
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
        .task(id: holding.symbol) {
            if snapshot == nil { await store.loadSnapshot(for: holding) }
        }
    }

    private func content(_ snap: StockSnapshot) -> some View {
        List {
            if !store.holdings.contains(where: { $0.symbol == snap.holding.symbol }) {
                Section {
                    Button {
                        Task { await store.addHolding(snap.holding) }
                    } label: {
                        HStack {
                            Spacer()
                            Image(systemName: "plus.circle.fill")
                            Text("加入我的持仓").font(.headline)
                            Spacer()
                        }
                    }
                }
            }
            if let q = snap.quote { quoteSection(q) }
            if let a = snap.advice { adviceSection(a) }
            flowSection(snap)
            if snap.holding.quantity > 0 { positionSection(snap) }
            customAlertSection(snap)
            if snap.klines.count >= 20 { klineSection(snap) }
        }
        .navigationTitle(snap.holding.displayName)
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: - 行情

    private func quoteSection(_ q: Quote) -> some View {
        Section("今日行情") {
            HStack(alignment: .firstTextBaseline) {
                Text(String(format: "%.2f", q.current))
                    .font(.system(size: 34, weight: .bold)).monospacedDigit()
                    .foregroundColor(q.changePct >= 0 ? .red : .green)
                Text(String(format: "%+.2f%%", q.changePct))
                    .font(.title3).monospacedDigit()
                    .foregroundColor(q.changePct >= 0 ? .red : .green)
                Spacer()
            }
            gridRow("今开", String(format: "%.2f", q.open),
                    "昨收", String(format: "%.2f", q.prevClose))
            gridRow("最高", String(format: "%.2f", q.high),
                    "最低", String(format: "%.2f", q.low))
            gridRow("换手", String(format: "%.2f%%", q.turnover),
                    "成交额", String(format: "%.1f亿", q.amount / 10000))
        }
    }

    private func gridRow(_ l1: String, _ v1: String, _ l2: String, _ v2: String) -> some View {
        HStack {
            Text(l1).foregroundColor(.secondary)
            Text(v1).monospacedDigit()
            Spacer()
            Text(l2).foregroundColor(.secondary)
            Text(v2).monospacedDigit()
        }
        .font(.subheadline)
    }

    // MARK: - 诊断建议

    private func adviceSection(_ a: Advice) -> some View {
        Section("诊断与建议") {
            VStack(alignment: .leading, spacing: 6) {
                Text(a.headline).font(.headline)
                Text(a.trendLine).font(.footnote).foregroundColor(.secondary)
                Text(a.volumeLine).font(.footnote).foregroundColor(.secondary)
                Text(a.positionLine).font(.footnote).foregroundColor(.secondary)
            }
            .padding(.vertical, 2)

            HStack {
                levelView("支撑", a.support)
                Spacer()
                levelView("压力", a.resistance)
            }

            ForEach(a.actionLines, id: \.self) { line in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "bolt.fill")
                        .font(.caption2).foregroundColor(.orange)
                    Text(line).font(.subheadline)
                }
            }

            HStack {
                Text("形态分")
                Spacer()
                Text("\(a.score)/100")
                    .font(.title3.weight(.bold))
                    .foregroundColor(a.score >= 70 ? .red : (a.score >= 45 ? .orange : .green))
            }
        }
    }

    @ViewBuilder
    private func levelView(_ label: String, _ value: Double?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundColor(.secondary)
            Text(value.map { String(format: "%.2f", $0) } ?? "—")
                .font(.title3.weight(.semibold)).monospacedDigit()
        }
    }

    // MARK: - 资金流向

    private func flowSection(_ snap: StockSnapshot) -> some View {
        Section("主力资金流向") {
            if let f = store.flows[snap.holding.symbol] {
                HStack {
                    Text("主力流入").foregroundColor(.secondary)
                    Spacer()
                    Text(String(format: "%.0f 万", f.inflow))
                        .monospacedDigit().foregroundColor(.red)
                }
                HStack {
                    Text("主力流出").foregroundColor(.secondary)
                    Spacer()
                    Text(String(format: "%.0f 万", f.outflow))
                        .monospacedDigit().foregroundColor(.green)
                }
                HStack {
                    Text("主力净流入").foregroundColor(.secondary)
                    Spacer()
                    Text(String(format: "%+.0f 万", f.net))
                        .font(.body.weight(.semibold)).monospacedDigit()
                        .foregroundColor(f.net >= 0 ? .red : .green)
                }
                HStack {
                    Text("解读").foregroundColor(.secondary)
                    Spacer()
                    Text(f.net >= 0 ? "主力今天在买，注意持续性" : "主力今天在撤，冲高谨慎")
                        .font(.caption).foregroundColor(.secondary)
                }
            } else {
                Text("该股今日不在资金榜前列（或暂无数据）")
                    .font(.footnote).foregroundColor(.secondary)
            }
        }
    }

    // MARK: - 持仓

    private func positionSection(_ snap: StockSnapshot) -> some View {
        Section("持仓") {
            HStack {
                Text("数量").foregroundColor(.secondary)
                Spacer()
                Text("\(Int(snap.holding.quantity)) 股").monospacedDigit()
            }
            if snap.holding.cost > 0 {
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
                        Text(String(format: "%+.0f 元（%+.2f%%)", pnl, pnlPct))
                            .monospacedDigit()
                            .foregroundColor(pnl >= 0 ? .red : .green)
                    }
                }
            }
        }
    }

    // MARK: - 自定义买卖区提醒

    private func customAlertSection(_ snap: StockSnapshot) -> some View {
        let list = store.customAlerts.filter { $0.symbol == holding.symbol }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("自定义买卖区").font(.headline)
                Spacer()
                Text("设置后实时监控提醒").font(.caption).foregroundColor(.gray)
            }
            if !list.isEmpty {
                ForEach(list, id: \.id) { a in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(a.buyLow.map { String(format: "%.2f", $0) } ?? "—")
                                .foregroundColor(.green).font(.subheadline).monospacedDigit()
                            Text("低吸区").font(.caption2).foregroundColor(.gray)
                            Spacer()
                            Text(a.sellLow.map { String(format: "%.2f", $0) } ?? "—")
                                .foregroundColor(.red).font(.subheadline).monospacedDigit()
                            Text("卖出区").font(.caption2).foregroundColor(.gray)
                        }
                        Button(role: .destructive) { store.deleteCustomAlert(symbol: holding.symbol) } label: {
                            Text("删除提醒").font(.caption2).foregroundColor(.red)
                        }
                    }
                }
            } else {
                Text("还没设买卖区。填价格区间或单值，如峨眉山低吸 13.11-13.50、卖出 15.00。")
                    .font(.caption).foregroundColor(.gray)
            }
            HStack {
                TextField("低吸区，如 13.11-13.50", text: $buyZone)
                    .textFieldStyle(.roundedBorder).frame(width: 150)
                TextField("卖出区，如 15.00", text: $sellZone)
                    .textFieldStyle(.roundedBorder).frame(width: 110)
                Button("保存") {
                    store.saveCustomAlert(symbol: holding.symbol, name: holding.displayName,
                                        buyZone: buyZone, sellZone: sellZone)
                }
                .buttonStyle(.bordered).font(.subheadline)
            }
        }
        .padding(.top, 4)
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
