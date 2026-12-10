import Foundation

struct Indicators {
    let ma5: Double, ma10: Double, ma20: Double, ma60: Double
    let volRatio: Double        // 今日量 / 20日均量
    let hi60: Double, lo60: Double
    let hi10: Double, lo10: Double
    let chg5: Double, chg20: Double, chg60: Double
    let posInRange: Double       // 60日区间位置 0~1
    let upDays20: Int

    static func compute(klines: [KLine]) -> Indicators? {
        guard klines.count >= 25 else { return nil }
        let closes = klines.map { $0.close }
        let vols = klines.map { $0.volume }
        func ma(_ a: [Double], _ n: Int) -> Double? {
            guard a.count >= n else { return nil }
            return Array(a.suffix(n)).reduce(0, +) / Double(n)
        }
        guard let m5 = ma(closes, 5), let m10 = ma(closes, 10),
              let m20 = ma(closes, 20), let m60 = ma(closes, 60) else { return nil }
        let v20 = Array(vols.suffix(20)).reduce(0, +) / 20
        let todayVol = vols.last ?? 0
        let tail60 = klines.suffix(60)
        let hi60 = tail60.map { $0.high }.max() ?? 0
        let lo60 = tail60.map { $0.low }.min() ?? 0
        let tail10 = klines.suffix(10)
        let hi10 = tail10.map { $0.high }.max() ?? 0
        let lo10 = tail10.map { $0.low }.min() ?? 0
        let c = closes.last ?? 0
        func chg(_ n: Int) -> Double {
            guard closes.count > n else { return 0 }
            let base = closes[closes.count - 1 - n]
            guard base > 0 else { return 0 }
            return c / base - 1
        }
        var up = 0
        if klines.count >= 21 {
            for i in (klines.count - 20)..<klines.count {
                if klines[i].close > klines[i - 1].close { up += 1 }
            }
        }
        let range = max(hi60 - lo60, 0.0001)
        return Indicators(ma5: m5, ma10: m10, ma20: m20, ma60: m60,
                          volRatio: v20 > 0 ? todayVol / v20 : 0,
                          hi60: hi60, lo60: lo60, hi10: hi10, lo10: lo10,
                          chg5: chg(5), chg20: chg(20), chg60: chg(60),
                          posInRange: min(max((c - lo60) / range, 0), 1),
                          upDays20: up)
    }
}

enum AnalysisEngine {

    static func fmt(_ v: Double) -> String { String(format: "%.2f", v) }
    static func pct(_ v: Double) -> String { String(format: "%+.1f%%", v * 100) }

    /// 核心：输入行情+K线，输出操作建议
    static func analyze(quote: Quote?, klines: [KLine], code: String) -> Advice? {
        guard let q = quote else { return nil }
        guard q.current > 0 else { return nil }

        guard let ind = Indicators.compute(klines: klines) else {
            return Advice(
                headline: "数据不足 · 历史K线受限",
                trendLine: "—",
                volumeLine: "当日涨跌 \(String(format: "%+.2f%%", q.changePct))",
                positionLine: "—",
                support: nil, resistance: nil,
                actionLines: [
                    "该股历史K线获取受限（北交所常见），仅能看当日行情",
                    "盘中细节以券商App为准，形态判断暂缺"
                ],
                score: 30, state: "受限")
        }

        let c = q.current
        let hasMa60 = klines.count >= 60
        let allBull = ind.ma5 > ind.ma10 && ind.ma10 > ind.ma20 && (!hasMa60 || ind.ma20 > ind.ma60)
        let allBear = ind.ma5 < ind.ma10 && ind.ma10 < ind.ma20 && (!hasMa60 || ind.ma20 < ind.ma60)
        let isLimitUp = q.changePct >= MarketHelper.limitPct(forCode: code)
        let trendState = allBull ? "多头排列" : (allBear ? "空头排列" : "均线纠缠")

        var headline = ""
        var state = ""
        var actions: [String] = []
        var support: Double? = nil
        var resistance: Double? = nil
        var score = 50

        if isLimitUp {
            headline = "涨停封板 · 看明日承接"
            state = "涨停"
            actions = [
                "持有为主，盯明日竞价：高开有承接可继续拿",
                "若明日冲高回落或炸板，果断兑现一部分",
                "分时跌破均价线且拉不回，先落袋为安"
            ]
            support = max(ind.ma5, ind.lo10)
            resistance = ind.hi60 > c * 1.001 ? ind.hi60 : nil
            score = allBull ? 85 : 70
        } else if allBull {
            let overbought = ind.chg20 > 0.5
            if overbought && c < ind.ma5 {
                headline = "主升浪后高位震荡 · 逢强减仓"
                state = "高位震荡"
                actions = [
                    "趋势没坏但短线过热，冲高就是减仓窗口，别追涨",
                    "守住MA10（\(fmt(ind.ma10))）：放量跌破减半",
                    "跌破MA20（\(fmt(ind.ma20))）清仓认错"
                ]
                support = ind.ma10
                resistance = ind.hi60 > c ? ind.hi60 : nil
                score = 60
            } else if overbought {
                headline = "主升浪进行中 · 持有为主"
                state = "主升浪"
                actions = [
                    "持有为主，回踩MA10（\(fmt(ind.ma10))）不破可低吸",
                    "放量跌破MA10（\(fmt(ind.ma10))）减半",
                    "跌破MA20（\(fmt(ind.ma20))）离场"
                ]
                support = ind.ma10
                resistance = ind.hi60 > c ? ind.hi60 : nil
                score = 82
            } else {
                headline = "多头排列 · 回踩低吸区"
                state = "多头"
                actions = [
                    "趋势健康，回踩MA5/MA10（\(fmt(ind.ma10))）缩量企稳可低吸",
                    "跌破MA20（\(fmt(ind.ma20))）趋势破坏离场"
                ]
                support = ind.ma10
                resistance = ind.hi60 > c ? ind.hi60 : nil
                score = 75
            }
        } else if allBear {
            if q.changePct >= 5 {
                headline = "超跌反弹 · 勿当趋势票"
                state = "超跌反弹"
                actions = [
                    "反弹冲压力位（\(fmt(ind.ma20))附近）是减仓窗口",
                    "明日低开或冲高回落说明反弹一日游，及时兑现"
                ]
                support = ind.lo10
                resistance = ind.hi10 > c ? ind.hi10 : ind.ma20
                score = 35
            } else if c > ind.ma5 {
                headline = "下降趋势中的反抽 · 反弹减仓"
                state = "弱势反抽"
                actions = [
                    "反弹目标MA10/MA20（\(fmt(ind.ma10))~\(fmt(ind.ma20))），到位减仓",
                    "反弹无量别恋战，破\(fmt(ind.lo10))再降仓"
                ]
                support = ind.lo10
                resistance = ind.ma20 > c ? ind.ma20 : ind.hi10
                score = 30
            } else {
                headline = "下降趋势 · 观望"
                state = "弱势"
                actions = [
                    "均线空头排列，反弹减仓为主",
                    "不站上MA20（\(fmt(ind.ma20))）不谈反转"
                ]
                support = ind.lo10
                resistance = ind.ma20 > c ? ind.ma20 : ind.hi10
                score = 15
            }
        } else {
            if ind.chg20 > 0.3 {
                headline = "拉升后整理 · 待方向选择"
                state = "拉升整理"
                actions = [
                    "向上放量过\(fmt(ind.hi10))看二波，向下跌破\(fmt(ind.lo10))离场",
                    "横盘缩量不坏，破位放量才走"
                ]
                support = ind.lo10
                resistance = ind.hi10
                score = 55
            } else if ind.chg20 < -0.15 {
                headline = "弱势整理 · 反弹减仓"
                state = "弱势"
                actions = [
                    "反弹到MA20（\(fmt(ind.ma20))）附近减仓",
                    "缩量止跌前不抄底"
                ]
                support = ind.lo10
                resistance = ind.ma20 > c ? ind.ma20 : ind.hi10
                score = 25
            } else {
                headline = "箱体整理 · 突破再动"
                state = "整理"
                actions = [
                    "方向未明，等放量突破\(fmt(ind.hi10))或跌破\(fmt(ind.lo10))再动作",
                    "区间内不追不割，仓位保持机动"
                ]
                support = ind.lo10
                resistance = ind.hi10
                score = 40
            }
        }

        // 量能分微调
        if ind.volRatio > 2.5 && ind.chg20 > 0.3 { score = max(0, score - 8) } // 高位放巨量警惕出货
        if ind.upDays20 >= 13 { score = min(100, score + 5) }

        return Advice(
            headline: headline,
            trendLine: "均线\(trendState)：MA5 \(fmt(ind.ma5)) / MA10 \(fmt(ind.ma10)) / MA20 \(fmt(ind.ma20)) / MA60 \(fmt(ind.ma60))",
            volumeLine: "量能：今日 \(String(format: "%.2f", ind.volRatio)) 倍20日均量（\(ind.volRatio > 1.5 ? "放量" : (ind.volRatio < 0.8 ? "缩量" : "平量"))）",
            positionLine: "位置：距60日高点 \(pct(c / ind.hi60 - 1))，20日涨幅 \(pct(ind.chg20))，区间位置 \(Int(ind.posInRange * 100))%",
            support: support,
            resistance: resistance,
            actionLines: actions,
            score: score,
            state: state)
    }
}
