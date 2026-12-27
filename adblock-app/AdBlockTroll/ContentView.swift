import SwiftUI
import NetworkExtension

struct ContentView: View {
    @StateObject private var tunnel = TunnelManager()
    @State private var today = 0
    @State private var total = 0
    @State private var log: [String] = []
    @State private var customDomains: [String] = SharedConfig.customDomains()
    @State private var upstream: String = SharedConfig.upstream()
    @State private var newDomain = ""
    @State private var inputHint: String?

    private let cream = Color(red: 1.0, green: 0.973, blue: 0.929)
    private let accent = Color(red: 0.898, green: 0.494, blue: 0.133)

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 16) {
                    switchCard
                    statsCard
                    upstreamCard
                    customCard
                    builtinCard
                    logCard
                    footer
                }
                .padding(16)
            }
            .background(cream.ignoresSafeArea())
            .navigationTitle("去广告")
            .navigationBarTitleDisplayMode(.inline)
        }
        .navigationViewStyle(.stack)
        .onAppear { refresh() }
        .onReceive(Timer.publish(every: 2, on: .main, in: .common).autoconnect()) { _ in
            refresh()
        }
        .alert(item: Binding(
            get: { tunnel.errorMessage.map { AlertItem(text: $0) } },
            set: { tunnel.errorMessage = $0?.text }
        )) { item in
            Alert(title: Text("出错了"), message: Text(item.text),
                  dismissButton: .default(Text("好")))
        }
    }

    private struct AlertItem: Identifiable {
        var id: String { text }
        var text: String
    }

    // MARK: - 卡片

    private var switchCard: some View {
        card {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(statusText).font(.headline)
                    Text("本地 DNS 过滤，不经过任何服务器")
                        .font(.caption).foregroundColor(.secondary)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { tunnel.isOn },
                    set: { _ in tunnel.toggle() }
                ))
                .labelsHidden()
                .tint(accent)
            }
        }
    }

    private var statusText: String {
        switch tunnel.status {
        case .connected: return "已开启，正在拦截"
        case .connecting, .reasserting: return "正在开启…"
        case .disconnecting: return "正在关闭…"
        default: return "已关闭"
        }
    }

    private var statsCard: some View {
        card {
            HStack {
                statItem(title: "今日拦截", value: today)
                Divider().frame(height: 36)
                statItem(title: "累计拦截", value: total)
            }
        }
    }

    private func statItem(title: String, value: Int) -> some View {
        VStack(spacing: 2) {
            Text("\(value)").font(.title2.bold()).foregroundColor(accent)
            Text(title).font(.caption).foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
    }

    private var upstreamCard: some View {
        card {
            VStack(alignment: .leading, spacing: 8) {
                Text("上游 DNS").font(.headline)
                Text("没被拦的域名用它解析，国内选阿里/腾讯更快")
                    .font(.caption).foregroundColor(.secondary)
                Picker("上游 DNS", selection: $upstream) {
                    ForEach(SharedConfig.upstreamOptions, id: \.address) { option in
                        Text(option.label).tag(option.address)
                    }
                }
                .pickerStyle(.segmented)
                .onChange(of: upstream) { value in
                    SharedConfig.setUpstream(value)
                    tunnel.syncConfig()
                }
            }
        }
    }

    private var customCard: some View {
        card {
            VStack(alignment: .leading, spacing: 8) {
                Text("自定义拦截域名").font(.headline)
                HStack {
                    TextField("比如 ads.example.com", text: $newDomain)
                        .textFieldStyle(.roundedBorder)
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .keyboardType(.URL)
                    Button("添加") { addDomain() }
                        .buttonStyle(.borderedProminent)
                        .tint(accent)
                }
                if let inputHint {
                    Text(inputHint).font(.caption).foregroundColor(.red)
                }
                if customDomains.isEmpty {
                    Text("还没有自定义的，内置名单已经覆盖常见广告联盟")
                        .font(.caption).foregroundColor(.secondary)
                } else {
                    ForEach(customDomains, id: \.self) { domain in
                        HStack {
                            Text(domain).font(.callout)
                            Spacer()
                            Button {
                                customDomains.removeAll { $0 == domain }
                                saveCustom()
                            } label: {
                                Image(systemName: "trash").foregroundColor(.red)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
    }

    private var builtinCard: some View {
        card {
            VStack(alignment: .leading, spacing: 6) {
                Text("内置拦截名单").font(.headline)
                ForEach(SharedConfig.builtinSuffixes, id: \.self) { suffix in
                    Text(suffix).font(.callout).foregroundColor(.secondary)
                }
            }
        }
    }

    private var logCard: some View {
        card {
            VStack(alignment: .leading, spacing: 6) {
                Text("最近拦截").font(.headline)
                if log.isEmpty {
                    Text("暂无记录，开着它打开带开屏广告的 App 试试")
                        .font(.caption).foregroundColor(.secondary)
                } else {
                    ForEach(Array(log.prefix(20)), id: \.self) { entry in
                        Text(entry).font(.system(.caption, design: .monospaced)).foregroundColor(.secondary)
                    }
                }
            }
        }
    }

    private var footer: some View {
        Text("提醒：iOS 同一时间只能开一个 VPN，开这个时机场代理会断开，反过来也一样。第一次开启会弹「添加 VPN 配置」，点允许。")
            .font(.caption)
            .foregroundColor(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white)
            .cornerRadius(14)
            .shadow(color: Color.black.opacity(0.05), radius: 4, y: 2)
    }

    // MARK: - 动作

    private func refresh() {
        let s = SharedConfig.stats()
        today = s.today
        total = s.total
        log = s.log
    }

    private func addDomain() {
        guard let domain = SharedConfig.normalizeDomain(newDomain) else {
            inputHint = "格式不对，填完整域名，比如 ads.example.com"
            return
        }
        inputHint = nil
        if !customDomains.contains(domain),
           !SharedConfig.builtinSuffixes.contains(domain) {
            customDomains.append(domain)
            saveCustom()
        }
        newDomain = ""
    }

    private func saveCustom() {
        SharedConfig.setCustomDomains(customDomains)
        tunnel.syncConfig()
    }
}
