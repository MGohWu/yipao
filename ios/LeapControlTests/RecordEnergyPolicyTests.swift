import Foundation
import Testing

@testable import LeapControl

/// 耗电口径。
///
/// 这两套算法是照 `jiulipuSource` 的 `TripEnergyPolicy` / `ChargeEnergyPolicy` 搬过来的，
/// 每一条判据都对应一个真实的错数：动态续航污染、信号跳变、空窗补估、积分高估。
/// 测试的重点不是「算得对」，而是**什么情况下必须算不出来**——宁缺毋错。
@Suite("耗电口径")
struct RecordEnergyPolicyTests {

    // MARK: - 行程：折算系数

    @Test("有剩余能量时，系数 = 能量 ÷ 标准续航，与 SOC 无关")
    func kwhPerKmFromEnergy() {
        let k = TripEnergyPolicy.kwhPerKm(
            remainingEnergyKwh: 60, capacityKwh: 70, socPercent: 30,
            standardRangeKm: 500, officialHundredKmKwh: nil
        )
        #expect(k != nil)
        #expect(abs((k ?? 0) - 0.12) < 0.0001)
    }

    @Test("没有剩余能量才用容量×SOC 推算")
    func kwhPerKmFromCapacity() {
        let k = TripEnergyPolicy.kwhPerKm(
            remainingEnergyKwh: nil, capacityKwh: 100, socPercent: 60,
            standardRangeKm: 500, officialHundredKmKwh: nil
        )
        #expect(abs((k ?? 0) - 0.12) < 0.0001)
    }

    @Test("什么都没有时退回 0.17 的经验值")
    func kwhPerKmFallback() {
        let k = TripEnergyPolicy.kwhPerKm(
            remainingEnergyKwh: nil, capacityKwh: nil, socPercent: nil,
            standardRangeKm: 500, officialHundredKmKwh: nil
        )
        #expect(k == TripEnergyPolicy.fallbackKwhPerKm)
    }

    @Test("续航读不到、或低到 20km 以下，不出系数")
    func kwhPerKmRejectsTinyRange() {
        #expect(TripEnergyPolicy.kwhPerKm(remainingEnergyKwh: 5, capacityKwh: nil, socPercent: nil,
                                          standardRangeKm: nil, officialHundredKmKwh: nil) == nil)
        #expect(TripEnergyPolicy.kwhPerKm(remainingEnergyKwh: 2, capacityKwh: nil, socPercent: nil,
                                          standardRangeKm: 15, officialHundredKmKwh: nil) == nil)
    }

    // MARK: - 行程：耗电

    @Test("耗电 = 标准续航差 × 系数")
    func energyFromRangeDrop() {
        let kwh = TripEnergyPolicy.energy(startRangeKm: 400, endRangeKm: 300,
                                          kwhPerKm: 0.131, distanceKm: 120)
        #expect(kwh != nil)
        #expect(abs((kwh ?? 0) - 13.1) < 0.0001)
    }

    @Test("续航没降（在充电 / 信号没更新）一律不给数")
    func energyRejectsNoDrop() {
        #expect(TripEnergyPolicy.energy(startRangeKm: 300, endRangeKm: 300,
                                        kwhPerKm: 0.131, distanceKm: 50) == nil)
        #expect(TripEnergyPolicy.energy(startRangeKm: 300, endRangeKm: 320,
                                        kwhPerKm: 0.131, distanceKm: 50) == nil)
    }

    @Test("掉幅远超里程（信号跳变 / 整包重刷）不给数：阈值 = 里程×3+5km")
    func energyRejectsImplausibleDrop() {
        // 跑 10 km 掉了 100 km 续航：明显是跳变。
        #expect(TripEnergyPolicy.energy(startRangeKm: 400, endRangeKm: 300,
                                        kwhPerKm: 0.131, distanceKm: 10) == nil)
        // 刚过阈值一点就算数：10.1 × 3 + 5 = 35.3 > 35。
        #expect(TripEnergyPolicy.energy(startRangeKm: 400, endRangeKm: 365,
                                        kwhPerKm: 0.131, distanceKm: 10.1) != nil)
    }

    @Test("百公里电耗：里程太短不算")
    func per100km() {
        let v = TripEnergyPolicy.per100km(energyKwh: 13.1, distanceKm: 120)
        #expect(v != nil)
        #expect(abs((v ?? 0) - 10.9166) < 0.01)
        #expect(TripEnergyPolicy.per100km(energyKwh: 13.1, distanceKm: 0.3) == nil)
    }

    // MARK: - 充电：梯形积分

    @Test("梯形积分：两端同功率时等于矩形，功率下降时比矩形小")
    func integrateTrapezoid() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let flat = ChargeEnergyPolicy.evaluate(
            sessionStart: start, sessionEnd: start.addingTimeInterval(600),
            samples: [
                .init(at: start, powerKw: 10, soc: 30),
                .init(at: start.addingTimeInterval(300), powerKw: 10, soc: 45),
                .init(at: start.addingTimeInterval(600), powerKw: 10, soc: 60),
            ],
            kwhPerPercent: nil
        )
        // 10kW × 10 分钟 = 1.667 kWh
        #expect(abs(flat.integratedKwh - 1.6667) < 0.001)

        let falling = ChargeEnergyPolicy.evaluate(
            sessionStart: start, sessionEnd: start.addingTimeInterval(600),
            samples: [
                .init(at: start, powerKw: 10, soc: 30),
                .init(at: start.addingTimeInterval(300), powerKw: 4, soc: 45),
                .init(at: start.addingTimeInterval(600), powerKw: 0.5, soc: 60),
            ],
            kwhPerPercent: nil
        )
        // (10+4)/2×5min + (4+0.5)/2×5min = 0.583 + 0.1875
        #expect(abs(falling.integratedKwh - 0.7708) < 0.001)
        #expect(falling.integratedKwh < flat.integratedKwh)
    }

    @Test("空窗按 SOC 差补估，且与积分分开记")
    func gapBackfill() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let result = ChargeEnergyPolicy.evaluate(
            sessionStart: start, sessionEnd: start.addingTimeInterval(2400),
            samples: [
                .init(at: start, powerKw: 7, soc: 30),
                .init(at: start.addingTimeInterval(600), powerKw: 7, soc: 40),
                // 1300 秒后才有下一帧 → 中间 20 分钟是空窗
                .init(at: start.addingTimeInterval(1900), powerKw: 7, soc: 56),
                .init(at: start.addingTimeInterval(2400), powerKw: 7, soc: 62),
            ],
            kwhPerPercent: 0.7
        )
        // 首段 10 分钟 × 7kW = 1.1667；尾段 500 秒 × 7kW = 0.9722；
        // 中间 20 分钟是空窗，40%→56% = 16 × 0.7 = 11.2 kWh 靠 SOC 补。
        #expect(abs(result.integratedKwh - 2.1389) < 0.01)
        #expect(abs(result.gapKwh - 11.2) < 0.01)
        #expect(abs(result.totalKwh - 13.3389) < 0.02)
    }

    @Test("没有 kwhPerPercent 就不补估——宁可少算，不凭空造电")
    func gapWithoutConversion() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let result = ChargeEnergyPolicy.evaluate(
            sessionStart: start, sessionEnd: start.addingTimeInterval(2000),
            samples: [
                .init(at: start, powerKw: 7, soc: 30),
                .init(at: start.addingTimeInterval(2000), powerKw: 7, soc: 70),
            ],
            kwhPerPercent: nil
        )
        #expect(result.integratedKwh == 0)
        #expect(result.gapKwh == 0)
    }

    @Test("两条口径偏差超过 10% 时给出比例，供界面提示")
    func divergence() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let result = ChargeEnergyPolicy.evaluate(
            sessionStart: start, sessionEnd: start.addingTimeInterval(600),
            samples: [
                .init(at: start, powerKw: 10, soc: 30),
                .init(at: start.addingTimeInterval(600), powerKw: 10, soc: 38),
            ],
            kwhPerPercent: 0.5   // SOC 口径 4 kWh，积分 1.667 kWh → 偏差 58%
        )
        #expect(result.divergence != nil)
        #expect((result.divergence ?? 0) > ChargeEnergyPolicy.divergenceWarning)
    }

    @Test("采样功率缺帧时不桥接：那一整段不计入积分")
    func missingPowerBreaksIntegration() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let result = ChargeEnergyPolicy.evaluate(
            sessionStart: start, sessionEnd: start.addingTimeInterval(600),
            samples: [
                .init(at: start, powerKw: 10, soc: 30),
                .init(at: start.addingTimeInterval(300), powerKw: nil, soc: 45),
                .init(at: start.addingTimeInterval(600), powerKw: 10, soc: 60),
            ],
            kwhPerPercent: nil
        )
        #expect(result.integratedKwh == 0)
    }
}
