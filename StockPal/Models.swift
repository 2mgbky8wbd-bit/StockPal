import Foundation

struct Holding: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var code: String        // 6位代码，如 688981
    var symbol: String      // 完整代码，如 sh688981 / sz300300 / bj920748
    var name: String = ""
    var quantity: Double = 0   // 持仓数量（股），可选
    var cost: Double = 0       // 成本价，可选

    var displayName: String { name.isEmpty ? code : name }
}

/// 主力资金流向（万元）
struct FundFlow: Codable {
    var inflow: Double       // 主力流入（万）
    var outflow: Double      // 主力流出（万）
    var net: Double          // 主力净流入（万）
}

/// 盘面机会榜条目
struct HotStock: Codable, Identifiable {
    var code: String { symbol }
    var id: String { symbol }
    var symbol: String       // sz300502
    var name: String
    var price: Double
    var changePct: Double
    var netInflow: Double    // 主力净流入（万）
}

/// 行业板块资金流条目（东财）
struct SectorFlow: Codable, Identifiable {
    var id: String { code }
    var code: String         // BK1201
    var name: String         // 电子
    var changePct: Double    // 板块涨幅 %
    var netInflow: Double    // 主力净流入（元）
    var leaderName: String   // 领涨股名
    var leaderCode: String   // 领涨股代码
}

struct Quote: Codable {
    var symbol: String
    var name: String
    var current: Double
    var prevClose: Double
    var open: Double
    var high: Double
    var low: Double
    var volume: Double       // 手
    var amount: Double       // 万元
    var turnover: Double     // 换手率 %
    var changePct: Double     // 涨跌幅 %
    var time: String
}

struct KLine: Codable {
    var date: String
    var open: Double
    var close: Double
    var high: Double
    var low: Double
    var volume: Double
}

struct Advice {
    let headline: String       // 一句话定性
    let trendLine: String      // 均线状态
    let volumeLine: String     // 量能
    let positionLine: String   // 位置
    let support: Double?
    let resistance: Double?
    let actionLines: [String]  // 具体操作
    let score: Int             // 形态分 0-100
    let state: String          // 状态标签
}

struct StockSnapshot {
    var holding: Holding
    var quote: Quote?
    var klines: [KLine]
    var advice: Advice?
}

/// 自定义买卖提醒（用户手工设定的低吸区/减仓区价位）
struct CustomAlert: Codable, Identifiable {
    var id: String { symbol }
    var symbol: String       // sh600797
    var name: String = ""
    var buyLow: Double?      // 低吸区下沿
    var buyHigh: Double?     // 低吸区上沿
    var sellLow: Double?     // 减仓区下沿
    var sellHigh: Double?    // 减仓区上沿
}
