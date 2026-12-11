import Foundation

/// 行程耗电的折算口径。**纯函数，不碰网络/文件/UI，可单测。**
///
/// 口径来源：`jiulipuSource` 的 `TripEnergyPolicy`（PROJECT_HANDOVER 关键决策 #1，#1 标了「不可推翻」）。
/// 要点是**别用动态表显续航**：动态续航会随近期驾驶习惯、工况切换重新估算，
/// 它的差值里掺着「车觉得你之后会更费电」这种伪耗电，只能用来看，不能进账。
/// 标准续航（CLTC/WLTC，随车机口径，信号 3257/3260）≈ 满电标准续航 × SOC，是线性的，
/// 差值里只有能量差，所以 `Δ标准续航 × 系数` 才是一段路真正的耗电。
///
/// 系数 `k` 的取法（三种，逐层退回）：
/// 1. 同刻剩余能量 ÷ 同刻标准续航（有 `dumpEnergy` 时最准，且与 SOC 无关）；
/// 2. 有效容量 × SOC ÷ 同刻标准续航；
/// 3. 官方百公里电耗 ÷ 100，再退回 0.17 kWh/km 的经验值。
enum TripEnergyPolicy {
    /// 什么都不知道时用的经验值：17 kWh/100km。
    static let fallbackKwhPerKm = 0.17
    /// 合理区间：5~50 kWh/100km。超出就是车端续航口径异常了，宁可不出数。
    static let minKwhPerKm = 0.05
    static let maxKwhPerKm = 0.50
    /// 低续航时「能量÷续航」的比值会失真（分母太小），低于这个值不参与折算。
    static let minUsableRangeKm = 20

    /// 折算系数。任何一项不可信都返回 nil，**不要**退回一个看起来合理的数。
    static func kwhPerKm(
        remainingEnergyKwh: Double?,
        capacityKwh: Double?,
        socPercent: Double?,
        standardRangeKm: Int?,
        officialHundredKmKwh: Double?
    ) -> Double? {
        guard let range = standardRangeKm, range > minUsableRangeKm, range <= 2_000 else { return nil }
        var energy = remainingEnergyKwh
        if energy == nil, let capacity = capacityKwh, capacity > 0,
           let soc = socPercent, soc > 5 {
            energy = capacity * (soc / 100)
        }
        let k: Double
        if let energy, energy > 0, energy.isFinite {
            k = energy / Double(range)
        } else if let official = officialHundredKmKwh, official > 5 {
            k = official / 100
        } else {
            k = fallbackKwhPerKm
        }
        guard k.isFinite, (minKwhPerKm...maxKwhPerKm).contains(k) else { return nil }
        return k
    }

    /// 一段路的耗电（kWh）= 标准续航差 × 系数。
    ///
    /// 三类异常一律 nil：快照缺失、续航没降（在充电 / 信号没更新）、掉幅远超里程
    /// （阈值 = 里程 × 3 + 5km，挡住信号跳变和整包重刷）。
    static func energy(
        startRangeKm: Int?,
        endRangeKm: Int?,
        kwhPerKm: Double?,
        distanceKm: Double?
    ) -> Double? {
        guard let start = startRangeKm, let end = endRangeKm,
              start > minUsableRangeKm, end >= 0, start > end,
              let k = kwhPerKm, k.isFinite,
              (minKwhPerKm...maxKwhPerKm).contains(k) else { return nil }
        let drop = Double(start - end)
        if let distanceKm, distanceKm.isFinite, distanceKm > 0.5, drop > distanceKm * 3 + 5 {
            return nil
        }
        let kwh = drop * k
        return kwh > 0.01 ? kwh : nil
    }

    /// 百公里电耗。里程太短（<0.5km）算出来是噪声。
    static func per100km(energyKwh: Double?, distanceKm: Double) -> Double? {
        guard let energyKwh, energyKwh > 0, distanceKm > 0.5 else { return nil }
        return energyKwh / distanceKm * 100
    }
}

/// 充电电量的折算口径。**纯函数。**
///
/// 口径来源：`jiulipuSource` 的关键决策 #3/#4——主口径是「电压×电流梯形积分 + 空窗补估」，
/// SOC 差只作兜底；两条独立估计的**分歧本身就是证据**（>10% 就标出来，不静默取一个）。
///
/// 为什么不用矩形积分：`P(t)` 在充电末段是往下掉的（恒压阶段），按左端点乘步长会系统性高估，
/// 末段越长偏得越多。梯形只要前后两个采样点，代价一样，偏差小一个量级。
///
/// 为什么必须有空窗补估：手机被挂起、地库没信号，中间几十分钟没有采样。这段的功率积分是 0，
/// 但电确实充进去了。补估按「空窗两端的 SOC 差 × 每 1% 电量对应的度数」算——那个换算值
/// 是我们自己从有完整积分的会话里学出来的（`ChargeLogFile.kwhPerPercent`，含损耗），
/// 不是标称容量。
enum ChargeEnergyPolicy {
    /// 采样点。`powerKw == nil` 表示这一帧没拿到功率（断网/车没上报），
    /// 它把曲线切开，两边**不桥接**——桥接等于凭空造电。
    struct Sample: Equatable {
        var at: Date
        var powerKw: Double?
        var soc: Int?

        init(at: Date, powerKw: Double? = nil, soc: Int? = nil) {
            self.at = at
            self.powerKw = powerKw
            self.soc = soc
        }
    }

    struct Result: Equatable {
        /// 功率积分出来的电量（只算有采样的连续段）。
        var integratedKwh: Double
        /// 空窗靠 SOC 差补出来的电量（单列，便于披露「有多少是估的」）。
        var gapKwh: Double
        /// 两条口径的加权总电量（积分 + 补估）。
        var totalKwh: Double
        /// 积分覆盖的时长 / 会话时长。0~1。
        var coverage: Double
        /// 积分与 SOC 口径的偏差比例（|积分−SOC|/SOC）。两条都有才算得出来。
        var divergence: Double?
    }

    /// 两帧间隔超过这个数，中间就算「空窗」：不积分，改由 SOC 补估。
    static let gapThreshold: TimeInterval = 10 * 60
    /// 单步积分上限。等于空窗阈值：比它长的段本来就不积分、改走补估，
    /// 所以这里只需要挡住「异常长的一步」——设小了反而会把 10 分钟一帧的慢充采样截断，
    /// 少算一大截电量（慢充整场可能就靠这几步）。
    static let maxStep: TimeInterval = gapThreshold
    /// 偏差超过这个比例就在界面上标一句，不替用户选一个「对的」。
    static let divergenceWarning = 0.10

    /// 梯形积分 + 空窗补估。
    ///
    /// - `kwhPerPercent`：每 1% 电量 ≈ 多少度（含损耗），没有就不补估；
    /// - 空窗补估只在两端都有 SOC、且电量**上涨**时成立（充电中 SOC 不该跌）。
    static func evaluate(
        sessionStart: Date,
        sessionEnd: Date,
        samples: [Sample],
        kwhPerPercent: Double?
    ) -> Result {
        let ordered = samples
            .filter { $0.at >= sessionStart && $0.at <= sessionEnd }
            .sorted { $0.at < $1.at }

        var integrated = 0.0
        var gap = 0.0
        var covered: TimeInterval = 0

        for (left, right) in zip(ordered, ordered.dropFirst()) {
            let step = right.at.timeIntervalSince(left.at)
            guard step > 0 else { continue }
            if step > gapThreshold {
                // 空窗：先用 SOC 差补一段，再把这段时长记为「已解释」。
                if let k = kwhPerPercent,
                   let before = left.soc, let after = right.soc, after > before {
                    gap += Double(after - before) * k
                    covered += step
                }
                continue
            }
            guard let p0 = left.powerKw, let p1 = right.powerKw,
                  p0.isFinite, p1.isFinite, p0 >= 0, p1 >= 0 else { continue }
            // 梯形：末段恒压下降时，矩形（左端点）会系统性高估。
            let usable = min(step, maxStep)
            integrated += (p0 + p1) / 2 * usable / 3600
            covered += usable
        }

        let duration = max(0, sessionEnd.timeIntervalSince(sessionStart))
        let coverage = duration > 0 ? min(1, max(0, covered / duration)) : 0

        // SOC 口径独立算一遍，只用来比分歧，不参与总电量。
        var socKwh: Double?
        if let k = kwhPerPercent,
           let first = ordered.first(where: { $0.soc != nil })?.soc,
           let last = ordered.last(where: { $0.soc != nil })?.soc,
           last > first {
            socKwh = Double(last - first) * k
        }
        let divergence: Double? = {
            guard let socKwh, socKwh > 0.05, integrated > 0.05 else { return nil }
            return abs(integrated - socKwh) / socKwh
        }()

        return Result(integratedKwh: integrated,
                      gapKwh: gap,
                      totalKwh: integrated + gap,
                      coverage: coverage,
                      divergence: divergence)
    }
}
