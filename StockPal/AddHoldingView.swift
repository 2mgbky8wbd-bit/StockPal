import SwiftUI

struct AddHoldingView: View {
    @ObservedObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var qty = ""
    @State private var cost = ""
    @State private var errMsg: String?

    private var detected: String? { MarketHelper.symbol(forCode: code) }
    private var marketName: String { MarketHelper.marketName(forCode: code) }

    var body: some View {
        NavigationView {
            Form {
                Section("股票") {
                    TextField("6位代码，如 688981", text: $code)
                        .keyboardType(.numberPad)
                    if !code.isEmpty {
                        Text(marketName.isEmpty
                             ? "代码无效"
                             : "识别：\(marketName) · \(detected ?? "")")
                            .font(.footnote)
                            .foregroundColor(marketName.isEmpty ? .red : .secondary)
                    }
                }
                Section("持仓信息（选填，用于算盈亏）") {
                    TextField("数量（股）", text: $qty)
                        .keyboardType(.decimalPad)
                    TextField("成本价（元）", text: $cost)
                        .keyboardType(.decimalPad)
                }
                if let e = errMsg {
                    Section {
                        Text(e).font(.footnote).foregroundColor(.red)
                    }
                }
                Section {
                    Text("数据源：腾讯行情/东财K线（免费公开接口）。北交所股票K线可能受限，App会自动切换数据源。")
                        .font(.caption).foregroundColor(.secondary)
                }
            }
            .navigationTitle("添加持仓")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func save() {
        guard let sym = detected else {
            errMsg = "代码无效：需要6位数字（沪市6开头、深市0/3开头、北交所4/8/9开头）"
            return
        }
        guard !store.holdings.contains(where: { $0.symbol == sym }) else {
            errMsg = "该股票已在持仓里"
            return
        }
        let h = Holding(code: code.trimmingCharacters(in: .whitespaces),
                        symbol: sym,
                        name: "",
                        quantity: Double(qty) ?? 0,
                        cost: Double(cost) ?? 0)
        store.add(h)
        dismiss()
        Task { await store.refreshAll() }
    }
}
