import Foundation

enum MarketHelper {
    /// 6位代码 -> 腾讯完整代码；无效返回 nil
    static func symbol(forCode code: String) -> String? {
        let c = code.trimmingCharacters(in: .whitespaces)
        guard c.count == 6, c.allSatisfy({ $0.isNumber }) else { return nil }
        if c.hasPrefix("6") { return "sh" + c }                      // 沪市
        if c.hasPrefix("0") || c.hasPrefix("3") { return "sz" + c }  // 深市主板/创业板
        if c.hasPrefix("4") || c.hasPrefix("8") || c.hasPrefix("9") { return "bj" + c } // 北交所
        return nil
    }

    static func marketName(forCode code: String) -> String {
        guard let s = symbol(forCode: code) else { return "" }
        if s.hasPrefix("sh") { return "上海" }
        if s.hasPrefix("sz") { return "深圳" }
        return "北京·北交所"
    }

    /// 涨停幅度判断阈值（%）
    static func limitPct(forCode code: String) -> Double {
        if code.hasPrefix("30") || code.hasPrefix("68") { return 19.8 }   // 创业板/科创板 20%
        if code.hasPrefix("4") || code.hasPrefix("8") || code.hasPrefix("92") { return 29.8 } // 北交所 30%
        return 9.8
    }
}

// MARK: - 东财 IP 直连的 TLS 校验（锚定原域名）

final class IPv4TLSPinnedDelegate: NSObject, URLSessionDelegate {
    let pinnedHost: String
    init(host: String) { pinnedHost = host }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        // URL 的 host 是 IP，证书按原域名校验
        let policy = SecPolicyCreateSSL(true, pinnedHost as CFString)
        SecTrustSetPolicies(trust, policy)
        var err: CFError?
        if SecTrustEvaluateWithError(trust, &err) {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.cancelAuthenticationChallenge, nil)
        }
    }
}

final class DataService {
    static let shared = DataService()
    private let session: URLSession
    // 东财专用：强制 IPv4（其 IPv6 后端是黑洞，iOS 默认走 v6 会挂）
    private let emSession: URLSession

    private init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 30
        session = URLSession(configuration: cfg)
        emSession = URLSession(configuration: cfg,
                               delegate: IPv4TLSPinnedDelegate(host: "push2.eastmoney.com"),
                               delegateQueue: nil)
    }

    /// 容错取数：腾讯接口的数字字段全是字符串
    static func dnum(_ x: [String: Any], _ k: String) -> Double {
        if let v = x[k] as? Double { return v }
        if let v = x[k] as? Int { return Double(v) }
        if let v = x[k] as? NSNumber { return v.doubleValue }
        if let s = x[k] as? String { return Double(s) ?? 0 }
        return 0
    }

    /// 域名 -> 第一个 IPv4（getaddrinfo 限定 AF_INET）
    static func resolveIPv4(_ host: String) -> String? {
        var hints = addrinfo(ai_flags: 0, ai_family: AF_INET, ai_socktype: SOCK_STREAM,
                            ai_protocol: IPPROTO_TCP, ai_addrlen: 0, ai_canonname: nil,
                            ai_addr: nil, ai_next: nil)
        var res: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, "443", &hints, &res) == 0, let first = res?.pointee else {
            return nil
        }
        defer { freeaddrinfo(res) }
        var buf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard let sa = first.ai_addr,
              inet_ntop(AF_INET, sa, &buf, socklen_t(INET_ADDRSTRLEN)) != nil else { return nil }
        return String(cString: buf)
    }

    // MARK: - GBK 解码（腾讯行情是 GBK 编码）

    private func gbkString(_ data: Data) -> String {
        let enc = CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        if let s = String(data: data, encoding: String.Encoding(rawValue: enc)) { return s }
        return String(data: data, encoding: .utf8) ?? ""
    }

    // MARK: - 实时行情（支持批量，也用于美股指数）

    func fetchQuotes(symbols: [String]) async -> [String: Quote] {
        guard !symbols.isEmpty else { return [:] }
        let urlStr = "https://qt.gtimg.cn/q=" + symbols.joined(separator: ",")
        guard let url = URL(string: urlStr) else { return [:] }
        do {
            let (data, _) = try await session.data(from: url)
            return Self.parseQuotes(gbkString(data))
        } catch {
            return [:]
        }
    }

    static func parseQuotes(_ text: String) -> [String: Quote] {
        var out: [String: Quote] = [:]
        for line in text.components(separatedBy: .newlines) {
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = String(line[line.startIndex..<eq])
                .replacingOccurrences(of: "v_", with: "")
                .trimmingCharacters(in: .whitespaces)
            guard key.count >= 2 else { continue }
            let value = String(line[line.index(after: eq)...])
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"; \r"))
            let f = value.components(separatedBy: "~")
            guard f.count > 38, let cur = Double(f[3]), cur > 0 else { continue }
            let q = Quote(
                symbol: key,
                name: f[1],
                current: cur,
                prevClose: Double(f[4]) ?? cur,
                open: Double(f[5]) ?? cur,
                high: Double(f[33]) ?? cur,
                low: Double(f[34]) ?? cur,
                volume: Double(f[6]) ?? 0,
                amount: Double(f[37]) ?? 0,
                turnover: Double(f[38]) ?? 0,
                changePct: Double(f[32]) ?? 0,
                time: f.count > 30 ? f[30] : "")
            out[key] = q
        }
        return out
    }

    // MARK: - 日K线（腾讯优先，北交所受限时切东财）

    func fetchKlines(symbol: String) async -> [KLine] {
        var kl = await fetchTencentKline(symbol: symbol)
        if kl.count < 30 {
            let em = await fetchEastmoneyKline(symbol: symbol)
            if em.count > kl.count { kl = em }
        }
        return kl
    }

    private func fetchTencentKline(symbol: String) async -> [KLine] {
        let urlStr = "https://web.ifzq.gtimg.cn/appstock/app/fqkline/get?param=\(symbol),day,,,120,qfq"
        guard let url = URL(string: urlStr) else { return [] }
        do {
            let (data, _) = try await session.data(from: url)
            guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let d = obj["data"] as? [String: Any],
                  let sub = d[symbol] as? [String: Any] else { return [] }
            let arr = (sub["qfqday"] as? [[Any]]) ?? (sub["day"] as? [[Any]]) ?? []
            return arr.compactMap(Self.parseKRow)
        } catch {
            return []
        }
    }

    static func parseKRow(_ row: [Any]) -> KLine? {
        guard row.count >= 6,
              let d = row[0] as? String,
              let o = Double(row[1] as? String ?? ""),
              let c = Double(row[2] as? String ?? ""),
              let h = Double(row[3] as? String ?? ""),
              let l = Double(row[4] as? String ?? ""),
              let v = Double(row[5] as? String ?? "") else { return nil }
        return KLine(date: d, open: o, close: c, high: h, low: l, volume: v)
    }

    private func fetchEastmoneyKline(symbol: String) async -> [KLine] {
        let market = symbol.hasPrefix("sh") ? "1" : "0"
        let code = String(symbol.dropFirst(2))
        let urlStr = "https://push2his.eastmoney.com/api/qt/stock/kline/get?secid=\(market).\(code)&klt=101&fqt=1&lmt=120&end=20500101&fields1=f1,f2,f3,f4,f5,f6&fields2=f51,f52,f53,f54,f55,f56,f57,f58,f59,f60,f61"
        guard let url = URL(string: urlStr) else { return [] }
        do {
            let (data, _) = try await session.data(from: url)
            guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let d = obj["data"] as? [String: Any],
                  let arr = d["klines"] as? [String] else { return [] }
            return arr.compactMap { line -> KLine? in
                let p = line.components(separatedBy: ",")
                guard p.count >= 6 else { return nil }
                return KLine(date: p[0],
                             open: Double(p[1]) ?? 0,
                             close: Double(p[2]) ?? 0,
                             high: Double(p[3]) ?? 0,
                             low: Double(p[4]) ?? 0,
                             volume: Double(p[5]) ?? 0)
            }
        } catch {
            return []
        }
    }

    // MARK: - 主力资金流向（腾讯榜单接口，zllr/zllc/zljlr 单位万元）

    func fetchFundFlows(symbols: [String]) async -> [String: FundFlow] {
        guard !symbols.isEmpty else { return [:] }
        // 一次拉40只价格靠前的全A榜单，从中取持仓的资金数据
        let urlStr = "https://proxy.finance.qq.com/cgi/cgi-bin/rank/hs/getBoardRankList?board_code=aStock&sort_type=Price&direct=down&offset=0&count=40"
        guard let url = URL(string: urlStr) else { return [:] }
        do {
            let (data, _) = try await session.data(from: url)
            guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let d = obj["data"] as? [String: Any],
                  let arr = d["rank_list"] as? [[String: Any]] else { return [:] }
            var out: [String: FundFlow] = [:]
            for x in arr {
                guard let sym = x["code"] as? String else { continue }
                if symbols.contains(sym) {
                    let f = FundFlow(
                        inflow: Self.dnum(x, "zllr"),
                        outflow: Self.dnum(x, "zllc"),
                        net: Self.dnum(x, "zljlr"))
                    out[sym] = f
                }
            }
            return out
        } catch {
            return [:]
        }
    }

    // MARK: - 盘面机会榜（主力净流入 + 涨幅综合）

    func fetchHotStocks() async -> [HotStock] {
        let urlStr = "https://proxy.finance.qq.com/cgi/cgi-bin/rank/hs/getBoardRankList?board_code=aStock&sort_type=Price&direct=down&offset=0&count=40"
        guard let url = URL(string: urlStr) else { return [] }
        do {
            let (data, _) = try await session.data(from: url)
            guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let d = obj["data"] as? [String: Any],
                  let arr = d["rank_list"] as? [[String: Any]] else { return [] }
            let stocks: [HotStock] = arr.compactMap { x in
                guard let sym = x["code"] as? String,
                      let name = x["name"] as? String,
                      Self.dnum(x, "zxj") > 0 else { return nil }
                // 过滤 ST 和北交所
                guard !name.contains("ST"), !sym.hasPrefix("bj") else { return nil }
                return HotStock(symbol: sym, name: name,
                                price: Self.dnum(x, "zxj"),
                                changePct: Self.dnum(x, "zdf"),
                                netInflow: Self.dnum(x, "zljlr"))
            }
            // 主力净流入降序 = 盘面机会榜
            return Array(stocks.sorted { $0.netInflow > $1.netInflow }.prefix(12))
        } catch {
            return []
        }
    }

    // MARK: - 行业板块资金流（东财，强制 IPv4 直连避开其死掉的 IPv6）

    func fetchSectorFlows() async -> [SectorFlow] {
        let query = "pn=1&pz=12&po=1&np=1&fltt=2&invt=2&fid=f62&fs=m:90+t:2+f:!2&fields=f12,f14,f3,f62,f207,f208"
        guard let ip = Self.resolveIPv4("push2.eastmoney.com"),
              let url = URL(string: "https://\(ip)/api/qt/clist/get?\(query)") else { return [] }
        var req = URLRequest(url: url)
        req.setValue("push2.eastmoney.com", forHTTPHeaderField: "Host")
        do {
            let (data, _) = try await emSession.data(for: req)
            guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let d = obj["data"] as? [String: Any],
                  let arr = d["diff"] as? [[String: Any]] else { return [] }
            return arr.compactMap { x in
                guard let code = x["f12"] as? String,
                      let name = x["f14"] as? String else { return nil }
                return SectorFlow(code: code, name: name,
                                  changePct: Self.dnum(x, "f3"),
                                  netInflow: Self.dnum(x, "f62"),
                                  leaderName: x["f207"] as? String ?? "-",
                                  leaderCode: x["f208"] as? String ?? "-")
            }
        } catch {
            return []
        }
    }
}
