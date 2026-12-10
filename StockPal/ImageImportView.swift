import SwiftUI
import Vision
import UIKit

struct RecognizedStock: Identifiable {
    let id = UUID()
    let code: String
    var name: String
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
                    Text("从相册选一张持仓截图，自动识别股票代码。券商App、同花顺、东方财富等持仓页截图均可。")
                }
                if scanning {
                    Section {
                        HStack {
                            ProgressView()
                            Text("正在识别股票代码…").font(.subheadline).foregroundColor(.secondary)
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
                            Toggle(isOn: $s.selected) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(s.name.isEmpty ? s.code : "\(s.name)  \(s.code)")
                                        .font(.subheadline)
                                    Text(MarketHelper.marketName(forCode: s.code) + " · " + s.code)
                                        .font(.caption).foregroundColor(.secondary)
                                }
                            }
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
                store.add(Holding(code: s.code, symbol: sym, name: s.name))
            }
        }
        dismiss()
        Task { await store.refreshAll() }
    }
}

// MARK: - Vision OCR

enum StockOCR {
    enum OCRError: LocalizedError {
        case noImage
        var errorDescription: String? { "图片无法解析" }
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
            var seen = Set<String>()
            var out: [RecognizedStock] = []
            for obs in observations {
                guard let top = obs.topCandidates(1).first else { continue }
                let line = top.string
                guard let r = line.range(of: "(?<![0-9])[0-9]{6}(?![0-9])",
                                         options: .regularExpression) else { continue }
                let code = String(line[r.lowerBound..<r.upperBound])
                guard MarketHelper.symbol(forCode: code) != nil, !seen.contains(code) else { continue }
                seen.insert(code)
                var name = ""
                let before = String(line[..<r.lowerBound])
                let chinese = before.filter { ("\u{4e00}"..."\u{9fff}").contains($0) }
                if !chinese.isEmpty { name = chinese }
                out.append(RecognizedStock(code: code, name: name))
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
}
