import SwiftUI
import Vision
import UIKit

struct RecognizedStock: Identifiable {
    let id = UUID()
    let code: String
    var name: String
    var qty: String = ""     // 数量（股）
    var cost: String = ""    // 成本价
    var selected: Bool = true
}

// MARK: - 相册选择器（iOS 15 兼容）

struct ImagePicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .photoLibrary
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: ImagePicker
        init(_ parent: ImagePicker) { self.parent = parent }
        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage {
                parent.onImage(img)
            }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

// MARK: - 截图识别视图

struct ImageImportView: View {
    @ObservedObject var store: AppStore
    @Environment(\.dismiss) private var dismiss
    @State private var showPicker = false
    @State private var scanning = false
    @State private var stocks: [RecognizedStock] = []
    @State private var errorMsg: String?

    var body: some View {
        NavigationView {
            List {
                Section {
                    Button {
                        showPicker = true
                    } label: {
                        Label(scanning ? "识别中…" : "选择持仓截图", systemImage: "photo.on.rectangle")
                    }
                    .disabled(scanning)
                } footer: {
                    Text("从相册选持仓截图，自动识别代码、名称、数量、成本。券商App、同花顺、东方财富持仓页均可，识别结果可修改后再导入。")
                }
                if scanning {
                    Section {
                        HStack {
                            ProgressView()
                            Text("正在识别持仓…").font(.subheadline).foregroundColor(.secondary)
                        }
                    }
                }
                if let e = errorMsg {
                    Section {
                        Label(e, systemImage: "exclamationmark.triangle.fill")
                            .foregroundColor(.red).font(.footnote)
                    }
                }
                if !stocks.isEmpty {
                    Section("识别结果（已选 \(stocks.filter { $0.selected }.count) 项）") {
                        ForEach($stocks) { $s in
                            stockRow($s)
                        }
                        Button {
                            addSelected()
                        } label: {
                            Label("添加 \(stocks.filter { $0.selected }.count) 只到持仓", systemImage: "plus.circle.fill")
                        }
                        .disabled(stocks.filter { $0.selected }.isEmpty)
                    }
                }
            }
            .navigationTitle("截图识别")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .sheet(isPresented: $showPicker) {
                ImagePicker { img in scan(img) }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func stockRow(_ s: Binding<RecognizedStock>) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Toggle("", isOn: s.selected)
                .labelsHidden()
                .frame(width: 44)
            VStack(alignment: .leading, spacing: 6) {
                Text(s.wrappedValue.name.isEmpty
                     ? s.wrappedValue.code
                     : "\(s.wrappedValue.name)  \(s.wrappedValue.code)")
                    .font(.subheadline.weight(.medium))
                HStack(spacing: 10) {
                    TextField("数量(股)", text: s.qty)
                        .keyboardType(.numberPad)
                        .font(.caption)
                        .textFieldStyle(.roundedBorder)
                    TextField("成本价", text: s.cost)
                        .keyboardType(.decimalPad)
                        .font(.caption)
                        .textFieldStyle(.roundedBorder)
                }
                Text(MarketHelper.marketName(forCode: s.wrappedValue.code) + " · " + s.wrappedValue.code)
                    .font(.caption2).foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 2)
    }

    private func scan(_ image: UIImage) {
        scanning = true
        errorMsg = nil
        stocks = []
        StockOCR.recognize(in: image) { result in
            DispatchQueue.main.async {
                scanning = false
                switch result {
                case .success(let found):
                    let filtered = found.filter { s in
                        MarketHelper.symbol(forCode: s.code) != nil &&
                        !store.holdings.contains(where: { $0.code == s.code })
                    }
                    if filtered.isEmpty {
                        errorMsg = found.isEmpty
                            ? "没识别到股票代码，换张更清晰的截图试试"
                            : "识别到的代码无效或已在持仓中"
                    } else {
                        stocks = filtered
                    }
                case .failure(let e):
                    errorMsg = "识别失败：\(e.localizedDescription)"
                }
            }
        }
    }

    private func addSelected() {
        for s in stocks where s.selected {
            if let sym = MarketHelper.symbol(forCode: s.code) {
                let qty = Double(s.qty.filter { $0.isNumber }) ?? 0
                let cost = Double(s.cost) ?? 0
                store.add(Holding(code: s.code, symbol: sym, name: s.name,
                                  quantity: qty, cost: cost))
            }
        }
        dismiss()
        Task { await store.refreshAll() }
    }
}

// MARK: - Vision OCR + 行列结构解析

enum StockOCR {
    enum OCRError: LocalizedError {
        case noImage
        var errorDescription: String? { "图片无法解析" }
    }

    /// 行 token：文本 + 归一化坐标（top-down）
    private struct Token {
        let text: String
        let x: Double
        let y: Double
    }

    static func recognize(in image: UIImage,
                          completion: @escaping (Result<[RecognizedStock], Error>) -> Void) {
        guard let cg = image.cgImage else {
            completion(.failure(OCRError.noImage))
            return
        }
        let request = VNRecognizeTextRequest { req, _ in
            let results = req.results ?? []
            let observations = results as? [VNRecognizedTextObservation] ?? []

            // 1. token 化（Vision 坐标 origin 在左下，翻转成 top-down）
            var tokens: [Token] = []
            for obs in observations {
                guard let top = obs.topCandidates(1).first else { continue }
                let bb = obs.boundingBox
                let t = top.string.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !t.isEmpty else { continue }
                tokens.append(Token(text: t, x: Double(bb.minX), y: 1.0 - Double(bb.midY)))
            }

            // 2. 按 y 聚类成行，行内按 x 排序
            tokens.sort { $0.y < $1.y }
            var rows: [[Token]] = []
            var current: [Token] = []
            var lastY: Double = -1
            for tk in tokens {
                if lastY < 0 || abs(tk.y - lastY) > 0.03 {
                    if !current.isEmpty { rows.append(current) }
                    current = [tk]
                } else {
                    current.append(tk)
                }
                lastY = tk.y
            }
            if !current.isEmpty { rows.append(current) }

            // 3. 逐行解析
            var seen = Set<String>()
            var out: [RecognizedStock] = []
            for row in rows {
                let rowText = row.sorted { $0.x < $1.x }
                    .map { $0.text }
                    .joined(separator: " ")
                if let stock = parseRow(rowText, seen: &seen) {
                    out.append(stock)
                }
            }
            completion(.success(out))
        }
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["zh-Hans", "en-US"]
        request.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try handler.perform([request])
            } catch {
                completion(.failure(error))
            }
        }
    }

    /// 从一行文本解析：代码 + 名称 + 数量 + 成本（标签锚定 + 启发式）
    private static func parseRow(_ rowText: String, seen: inout Set<String>) -> RecognizedStock? {
        let ns = rowText as NSString
        guard let codeRe = try? NSRegularExpression(pattern: "(?<![0-9])[0-9]{6}(?![0-9])"),
              let codeMatch = codeRe.matches(in: rowText, range: NSRange(location: 0, length: ns.length)).first else { return nil }
        let code = ns.substring(with: codeMatch.range)
        guard MarketHelper.symbol(forCode: code) != nil, !seen.contains(code) else { return nil }
        seen.insert(code)
        let codeEnd = codeMatch.range.location + 6

        // 名称：代码前的中文；为空则代码后到第一个数字的中文（剔除字段词）
        var name = chineseChars(ns.substring(to: codeMatch.range.location))
        if name.isEmpty {
            let after = ns.substring(from: codeEnd)
            if let m = after.range(of: "^[^0-9]+", options: .regularExpression) {
                var cand = chineseChars(String(after[..<m.upperBound]))
                for kw in ["数量", "持仓", "持股", "可用", "股数", "成本", "买入", "现价", "最新", "市值", "盈亏", "参考"] {
                    cand = cand.replacingOccurrences(of: kw, with: "")
                }
                name = cand
            }
        }

        // 数字 token 分类
        guard let numRe = try? NSRegularExpression(pattern: "[-+]?[0-9][0-9,]*(?:\\.[0-9]+)?%?") else {
            return RecognizedStock(code: code, name: name)
        }
        var pcts: [NSTextCheckingResult] = []
        var decimals: [(NSTextCheckingResult, Double)] = []
        var ints: [(NSTextCheckingResult, Double)] = []
        var labeledCur = 0.0, labeledCost = 0.0, labeledQty = 0.0
        for m in numRe.matches(in: rowText, range: NSRange(location: 0, length: ns.length)) {
            if NSEqualRanges(m.range, codeMatch.range) { continue }
            var s = ns.substring(with: m.range)
            if s.hasSuffix("%") { pcts.append(m); continue }
            if m.range.location < codeEnd { continue }
            s = s.replacingOccurrences(of: ",", with: "")
            if s.hasPrefix("-") || s.hasPrefix("+") { continue } // 盈亏额
            guard let v = Double(s) else { continue }
            // 标签锚定：数字前10个字符里的字段词
            let ctxStart = max(0, m.range.location - 10)
            let ctx = ns.substring(with: NSRange(location: ctxStart, length: m.range.location - ctxStart))
            if ctx.contains("成本") || ctx.contains("买入") { labeledCost = v; continue }
            if ctx.contains("数量") || ctx.contains("持仓") || ctx.contains("持股")
                || ctx.contains("可用") || ctx.contains("股数") { labeledQty = v; continue }
            if ctx.contains("现价") || ctx.contains("最新") { labeledCur = v; continue }
            if s.contains(".") {
                decimals.append((m, v))
            } else if v >= 100 {
                ints.append((m, v))
            }
        }

        // 现价：标签 > 第一个百分号左侧最近的带小数数字 > 第一个带小数数字
        var cur = labeledCur
        if cur == 0 {
            if let firstPct = pcts.first {
                let candidates = decimals.filter { $0.0.range.location < firstPct.range.location }
                if let c = candidates.last { cur = c.1 }
            }
            if cur == 0, let d = decimals.first { cur = d.1 }
        }

        // 成本价：标签 > 其余小数数字中数值在现价 0.3~3 倍区间的第一个
        var cost = labeledCost
        if cost == 0 {
            for (_, v) in decimals {
                if v == cur { continue }
                if cur > 0, v >= cur * 0.3, v <= cur * 3.0 { cost = v; break }
            }
        }

        // 数量：标签 > 整数、>=100、整百或>=1000（持仓/可用取大值）
        var qty = labeledQty
        if qty == 0 {
            for (_, v) in ints {
                if v >= 100 && (v.truncatingRemainder(dividingBy: 100) == 0 || v >= 1000) {
                    qty = max(qty, v)
                }
            }
        }

        return RecognizedStock(
            code: code,
            name: name,
            qty: qty > 0 ? String(format: "%.0f", qty) : "",
            cost: cost > 0 ? String(format: "%.3f", cost) : "")
    }

    private static func chineseChars(_ s: String) -> String {
        String(s.filter { ("\u{4e00}"..."\u{9fff}").contains($0) })
    }
}
