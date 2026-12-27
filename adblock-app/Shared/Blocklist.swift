import Foundation

/// 宿主 App 与 PacketTunnel 扩展共享的配置与统计。
/// 通过 App Group 的 UserDefaults 共享；隧道启动时宿主还会把配置
/// 通过 providerConfiguration 传一份，双保险。
enum SharedConfig {
    static let appGroup = "group.com.muse.adblocktroll"

    /// 内置拦截后缀（按后缀匹配，子域名一并命中）。
    /// 只拦广告联盟专用域名，不整域拦 qq.com / baidu.com / kuaishou.com 这类混合域。
    static let builtinSuffixes: [String] = [
        "sigmob.cn",                    // Sigmob（含 dc.sigmob.cn）
        "gdt.qq.com",                   // 腾讯优量汇（含 v2mi.gdt.qq.com）
        "ugdtimg.com",                  // 优量汇素材
        "pangolin-sdk-toutiao.com",     // 穿山甲
        "pangolin-sdk-toutiao1.com",
        "pangolin-sdk-toutiao-b.com",
        "pglstatp-toutiao.com",         // 穿山甲素材
        "mobads.baidu.com",             // 百度联盟
        "anythinktech.com",             // AnyThink 聚合
        "open.e.kuaishou.com",          // 快手联盟
        "adukwai.com"
    ]

    static let upstreamOptions: [(label: String, address: String)] = [
        ("阿里 223.5.5.5", "223.5.5.5"),
        ("腾讯 119.29.29.29", "119.29.29.29"),
        ("Google 8.8.8.8", "8.8.8.8")
    ]

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroup) ?? .standard
    }

    private enum Key {
        static let customDomains = "customDomains"
        static let upstream = "upstreamDNS"
        static let totalBlocked = "totalBlocked"
        static let todayBlocked = "todayBlocked"
        static let todayDate = "todayDate"
        static let recentLog = "recentLog"
    }

    // MARK: - 自定义名单与上游

    static func customDomains() -> [String] {
        defaults.stringArray(forKey: Key.customDomains) ?? []
    }

    static func setCustomDomains(_ domains: [String]) {
        defaults.set(domains, forKey: Key.customDomains)
    }

    static func upstream() -> String {
        defaults.string(forKey: Key.upstream) ?? "223.5.5.5"
    }

    static func setUpstream(_ address: String) {
        defaults.set(address, forKey: Key.upstream)
    }

    static func allSuffixes() -> [String] {
        builtinSuffixes + customDomains()
    }

    // MARK: - 匹配

    static func normalizeDomain(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if s.isEmpty { return nil }
        for prefix in ["https://", "http://", "*.", "."] where s.hasPrefix(prefix) {
            s = String(s.dropFirst(prefix.count))
        }
        if let slash = s.firstIndex(of: "/") { s = String(s[..<slash]) }
        if let colon = s.firstIndex(of: ":") { s = String(s[..<colon]) }
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        guard s.contains("."), !s.contains(" "), s.count <= 253 else { return nil }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-.")
        guard s.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return s
    }

    static func isBlocked(_ domain: String, suffixes: [String]) -> Bool {
        let d = domain.lowercased()
        for suffix in suffixes {
            if d == suffix || d.hasSuffix("." + suffix) { return true }
        }
        return false
    }

    // MARK: - 统计与日志（扩展写入，宿主读取）

    private static func todayString() -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: Date())
    }

    static func recordBlocked(domain: String) {
        let d = defaults
        d.set(d.integer(forKey: Key.totalBlocked) + 1, forKey: Key.totalBlocked)
        let today = todayString()
        if d.string(forKey: Key.todayDate) != today {
            d.set(today, forKey: Key.todayDate)
            d.set(1, forKey: Key.todayBlocked)
        } else {
            d.set(d.integer(forKey: Key.todayBlocked) + 1, forKey: Key.todayBlocked)
        }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm:ss"
        var log = d.stringArray(forKey: Key.recentLog) ?? []
        log.insert("\(f.string(from: Date()))  \(domain)", at: 0)
        if log.count > 100 { log = Array(log.prefix(100)) }
        d.set(log, forKey: Key.recentLog)
    }

    static func stats() -> (today: Int, total: Int, log: [String]) {
        let d = defaults
        let today = d.string(forKey: Key.todayDate) == todayString()
            ? d.integer(forKey: Key.todayBlocked) : 0
        return (today,
                d.integer(forKey: Key.totalBlocked),
                d.stringArray(forKey: Key.recentLog) ?? [])
    }
}
