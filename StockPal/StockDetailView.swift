import SwiftUI

struct StockDetailView: View {
    let holding: Holding

    @State var buyZone = ""
    @State var sellZone = ""

    @EnvironmentObject var store: AppStore

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let snap = store.snapshots.first(where: { $0.value.holding.symbol == holding.symbol })?.value {
                        header(snap)
                        if let q = snap.quote { quoteSection(q) }
                        if let a = snap.advice { adviceSection(a) }
                        customAlertSection(snap)
                        flowSection(snap)
                        klineSection(snap)
                    } else {
                        ProgressView("加载中…")
                    }
                }
                .padding()
            }
            .navigationTitle(holding.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(destination: AddHoldingView(edit: holding)) {
                        Image(systemName: "pencil")
                    }
                }
            }
        }
    }

    private func header(_ snap: StockSnapshot) -> some View {
        let q = snap.quote
        return HStack {
            if let q = q {
                VStack(alignment: .leading, spacing: 2) {
                    Text(String(format: "%@ %.2f", holding.displayName, q.current))
                        .font(.title2.bold())
                        .foregroundColor(q.changePct >= 0 ? .red : .green)
                    Text(String(format: "%+.2f%%", q.changePct))
                        .font(.subheadline)
                        .foregroundColor(q.changePct >= 0 ? .red : .green)
                }
                Spacer()
                if let h = snap.advice?.holding {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("持仓").font(.caption2).foregroundColor(.secondary)
                        Text(String(format: "%@ %@股 @ %.2f", h.side == .long ? "多" : "空", h.shares, h.cost))
                            .font(.caption).monospacedDigit()
                    }
                }
            } else {
                Text(holding.displayName).font(.title2)
            }
        }
    }

    private func quoteSection(_ q: Quote) -> some View {
        Section("行情") {
            HStack {
                Text("现价").foregroundColor(.secondary)
                Spacer()
                Text(String(format: "%.2f", q.current)).font(.headline).monospacedDigit()
            }
            HStack {
                Text("涨跌").foregroundColor(.secondary)
                Spacer()
                Text(String(format: "%+.2f%%", q.changePct))
                    .foregroundColor(q.changePct >= 0 ? .red : .green)
                    .monospacedDigit()
            }
            HStack {
                Text("开/高/低").foregroundColor(.secondary)
                Spacer()
                Text(String(format: "%.2f / %.2f / %.2f", q.open, q.high, q.low))
                    .font(.caption).monospacedDigit()
            }
            if let s = q.support, let r = q.resistance {
                HStack {
                    Text("支撑/压力").foregroundColor(.secondary)
                    Spacer()
                    Text(String(format: "%.2f / %.2f", s, r))
                        .font(.caption).monospacedDigit()
                }
            }
        }
    }

    private func adviceSection(_ a: Advice) -> some View {
        Section("体检结论") {
            HStack {
                Circle().fill(a.level.color).frame(width: 10, height: 10)
                Text(a.level.displayName)
                    .font(.headline)
                    .foregroundColor(a.level.color)
                Spacer()
                Text(String(format: "%.0f 分", a.score))
                    .font(.headline).foregroundColor(.secondary)
            }
            if !a.reasons.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(a.reasons, id: \.self) { Text("· " + $0)
                        .font(.caption).foregroundColor(.secondary) }
                }
            }
            if !a.suggestion.isEmpty {
                Text(a.suggestion).font(.subheadline)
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

    private func flowSection(_ snap: StockSnapshot) -> some View {
        Section("近期走势") {
            if snap.klines.isEmpty {
                Text("暂无K线").foregroundColor(.secondary)
            } else {
                let recent = Array(snap.klines.suffix(10)).reversed()
                ForEach(recent, id: \.date) { k in
                    HStack {
                        Text(k.date.suffix(5)).font(.caption2).foregroundColor(.secondary).frame(width: 42, alignment: .leading)
                        Spacer()
                        Text(String(format: "%.2f", k.close)).font(.caption).monospacedDigit()
                        Text(String(format: "%+.2f%%", k.changePct))
                            .font(.caption2).monospacedDigit()
                            .foregroundColor(k.changePct >= 0 ? .red : .green)
                            .frame(width: 58, alignment: .trailing)
                    }
                }
            }
        }
    }

    private func klineSection(_ snap: StockSnapshot) -> some View {
        Section("K线") {
            if snap.klines.isEmpty {
                Text("暂无K线").foregroundColor(.secondary)
            } else {
                let recent = Array(snap.klines.suffix(30)).reversed()
                Chart {
                ForEach(recent, id: \.date) { k in
                    BarMark(
                        x: .value("日期", k.date),
                        yStart: .value("下", k.low),
                        yEnd: .value("上", k.high)
                    )
                    .foregroundColor(k.changePct >= 0 ? Color.red.opacity(0.55) : Color.green.opacity(0.55))
                    PointMark(
                        x: .value("日期", k.date),
                        y: .value("收盘", k.close)
                    )
                    .symbolSize(CGSize(width: 5, height: 5))
                    .foregroundColor(k.changePct >= 0 ? .red : .green)
                }
            }
            .frame(height: 180)
        }
        }
    }
}
