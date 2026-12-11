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
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(holding.name)
                                    .font(.title2.bold())
                                Text(holding.symbol)
                                    .font(.caption.monospacedDigit())
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            if let q = snap.quote {
                                VStack(alignment: .trailing, spacing: 2) {
                                    Text(String(format: "%.2f", q.price))
                                        .font(.title2.bold())
                                        .foregroundColor(q.changePct >= 0 ? .red : .green)
                                    Text(String(format: "%+.2f%%", q.changePct))
                                        .font(.headline)
                                        .foregroundColor(q.changePct >= 0 ? .red : .green)
                                }
                            }
                        }

                        HStack(spacing: 10) {
                            if holding.isIndex {
                                Badge(text: "指数", color: .blue)
                            }
                            Badge(text: "持仓 \(holding.qty) 股", color: .gray)
                            if let q = snap.quote {
                                Badge(text: "流通 \(DataService.formatAmount(q.turnover))", color: .gray)
                            }
                            Spacer()
                            if let a = snap.advice {
                                Badge(text: a.level.displayName, color: a.level.color)
                            }
                        }

                        if let q = snap.quote { quoteSection(q) }
                        if let a = snap.advice { adviceSection(a) }
                        customAlertSection(snap)
                        flowSection(snap)
                        klineSection(snap)
                    }
                    .padding(.horizontal)
                    .padding(.bottom, 30)
                }
            } else {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("加载中…")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .navigationTitle(holding.name)
        .navigationBarTitleDisplayMode(.inline)
        .task { await store.refresh(for: holding.symbol) }
    }

    // MARK: - 行情

    private func quoteSection(_ q: Quote) -> some View {
        HStack(spacing: 10) {
            quoteCard("今开", q.open, q.changePct >= 0)
            quoteCard("最高", q.high, q.changePct >= 0)
            quoteCard("最低", q.low, q.changePct >= 0)
            quoteCard("换手", String(format: "%.2f%%", q.turnoverRate), q.turnoverRate >= 3)
            quoteCard("流通值", DataService.formatAmount(q.circulatingValue), false)
        }
    }

    private func quoteCard(_ title: String, _ value: Double, _ up: Bool) -> some View {
        VStack(spacing: 3) {
            Text(title).font(.caption2).foregroundColor(.secondary)
            Text(value > 100 ? String(format: "%.2f", value) : String(format: "%.2f", value))
                .font(.headline.monospacedDigit())
                .foregroundColor(up ? .red : .green)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color.gray.opacity(0.08))
        .cornerRadius(8)
    }

    // MARK: - 体检

    private func adviceSection(_ a: Advice) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(a.level.displayName)
                    .font(.headline)
                    .foregroundColor(a.level.color)
                Spacer()
                Text(String(format: "%.0f 分", a.score))
                    .font(.headline.monospacedDigit())
                    .foregroundColor(a.level.color)
            }
            ForEach(Array(a.items.enumerated()), id: \.offset) { _, item in
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: item.level == .danger ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundColor(item.level == .danger ? .red : .green)
                        .font(.caption)
                    Text(item.text)
                        .font(.subheadline)
                        .foregroundColor(.primary)
                }
            }
            if !a.summary.isEmpty {
                Divider()
                Text(a.summary)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(Color.gray.opacity(0.06))
        .cornerRadius(12)
    }

    // MARK: - 自定义买卖区提醒

    private func customAlertSection(_ snap: StockSnapshot) -> some View {
        let alerts = store.customAlerts.filter { $0.symbol == holding.symbol }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("买卖区提醒")
                    .font(.headline)
                Spacer()
                if !alerts.isEmpty {
                    Text("已设 \(alerts.count) 条")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
            if alerts.isEmpty {
                Text("还没设买卖区。填价格区间或单值，如峨眉山低吸 13.11-13.50、卖出 15.00。")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            HStack(spacing: 8) {
                TextField("低吸价", text: $buyZone)
                    .keyboardType(.decimalPad)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                    .frame(maxWidth: .infinity)
                TextField("卖出价", text: $sellZone)
                    .keyboardType(.decimalPad)
                    .textFieldStyle(RoundedBorderTextFieldStyle())
                    .frame(maxWidth: .infinity)
            }
            Button {
                store.saveCustomAlert(symbol: holding.symbol, name: holding.displayName,
                                     buyZone: buyZone, sellZone: sellZone)
                buyZone = ""
                sellZone = ""
            } label: {
                Text("保存提醒")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color.blue)
                    .foregroundColor(.white)
                    .cornerRadius(8)
            }
            if !alerts.isEmpty {
                ForEach(alerts.indices, id: \.self) { i in
                    HStack {
                        if alerts[i].buyLow != nil {
                            Text("低吸 \(String(format: "%.2f", alerts[i].buyLow!))")
                                .font(.subheadline.monospacedDigit())
                                .foregroundColor(.blue)
                        }
                        if alerts[i].sellHigh != nil {
                            Text("卖出 \(String(format: "%.2f", alerts[i].sellHigh!))")
                                .font(.subheadline.monospacedDigit())
                                .foregroundColor(.red)
                        }
                        Spacer()
                        Button(role: .destructive) {
                            store.deleteCustomAlert(symbol: holding.symbol)
                        } label: {
                            Text("删除")
                                .font(.caption)
                                .foregroundColor(.red)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(Color.gray.opacity(0.06))
        .cornerRadius(12)
    }

    // MARK: - 资金

    private func flowSection(_ snap: StockSnapshot) -> some View {
        if let f = snap.fundFlow {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("主力资金")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    Text(f.mainNet > 0 ? "+\(DataService.formatAmount(f.mainNet))" : "\(DataService.formatAmount(f.mainNet))")
                        .font(.headline.monospacedDigit())
                        .foregroundColor(f.mainNet > 0 ? .red : .green)
                }
                .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 2) {
                    Text("超大单")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                    Text(f.superLargeNet > 0 ? "+\(DataService.formatAmount(f.superLargeNet))" : "\(DataService.formatAmount(f.superLargeNet))")
                        .font(.subheadline.monospacedDigit())
                        .foregroundColor(f.superLargeNet > 0 ? .red : .green)
                }
                .frame(maxWidth: .infinity)
            }
            .padding()
            .background(Color.gray.opacity(0.06))
            .cornerRadius(12)
        }
    }

    // MARK: - 近期走势

    private func klineSection(_ snap: StockSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("近期走势")
                .font(.headline)
            if snap.klines.isEmpty {
                Text("加载中…")
                    .font(.caption)
                    .foregroundColor(.secondary)
            } else {
                let slice = Array(snap.klines.suffix(30))
                let prices = slice.map { $0.close }
                let minP = (prices.min() ?? 0) * 0.98
                let maxP = (prices.max() ?? 1) * 1.02
                GeometryReader { geo in
                    HStack(alignment: .bottom, spacing: 2) {
                        ForEach(slice.indices, id: \.self) { i in
                            let h = max(2, geo.height * CGFloat((slice[i].close - minP) / (maxP - minP)))
                            Rectangle()
                                .fill(slice[i].changePct >= 0 ? Color.red.opacity(0.7) : Color.green.opacity(0.7))
                                .frame(width: geo.width / CGFloat(slice.count) - 1, height: h)
                        }
                    }
                }
                .frame(height: 90)
                HStack {
                    Text(String(slice.first?.date ?? ""))
                        .font(.caption2)
                    Spacer()
                    Text(String(slice.last?.date ?? ""))
                        .font(.caption2)
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(Color.gray.opacity(0.06))
        .cornerRadius(12)
    }
}
