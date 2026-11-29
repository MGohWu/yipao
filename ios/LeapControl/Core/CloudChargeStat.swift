import Foundation

/// 官方「充电中心」的汇总口径。
///
/// 和 `CloudChargeRecord`（逐笔明细）是一对：明细回答「哪一次、充了多少度」，
/// 这里回答「今年一共充了多少、充了几次、快充占多少」。两个接口都只在**车主账号**
/// 下才有数据，子账号会回「成功但全 0」——那种响应解析出来是空，界面按「没有」处理，
/// 不拿 0 去覆盖本机记录。
///
/// 端点是 `POST {appCenter}/carownerservice/charge/statistic/year`
/// （周/月统计用 `charge/statistic/days`，字段形状一样，只是 `chargeStatisList`
/// 按天而不是按月）。字段：
/// - `totalChargeCounts`：充电次数
/// - `totalChargeInEnergy`：累计充入电量（kWh，车的结算口径）
/// - `fastChargePercent`：快充占比（%，按次数算）
/// - `chargeStatisList[]`：`statisDay` + `chargeInEnergy`，年度接口里是每月 1 日
struct CloudChargeStat: Equatable, Sendable {
    struct Point: Equatable, Sendable {
        var date: Date
        var energyKwh: Double
    }

    /// 充电次数。
    var count: Int
    /// 累计充入电量（kWh）。
    var energyKwh: Double
    /// 快充占比（0–100）。接口没给就是 nil。
    var fastPercent: Double?
    /// 逐月（年度接口）或逐日（区间接口）的电量，按时间升序。
    var points: [Point]
    /// 这份统计是年度口径还是区间口径。界面上的文案不一样。
    var isYearly: Bool

    /// 全 0 / 空列表：官方没给数据（多半是子账号），不要拿它当「今年没充过电」。
    var isEmpty: Bool {
        count <= 0 && energyKwh <= 0 && points.allSatisfy { $0.energyKwh <= 0 }
    }

    /// 单次平均充入电量。
    var averageEnergyKwh: Double? {
        count > 0 && energyKwh > 0 ? energyKwh / Double(count) : nil
    }
}

enum CloudChargeStatParser {

    /// 解析 `charge/statistic/year` 或 `charge/statistic/days` 的响应。
    static func statistic(from response: JSONValue, yearly: Bool) -> CloudChargeStat? {
        guard let data = response["data"]?.objectValue else { return nil }

        let count = max(0, data["totalChargeCounts"]?.intValue ?? 0)
        let energy = max(0, data["totalChargeInEnergy"]?.doubleValue ?? 0)
        // 有些账号/车型这一项是 null；没有就不显示，不编一个 0%。
        let fast = data["fastChargePercent"]?.doubleValue.flatMap { $0.isFinite ? max(0, min(100, $0)) : nil }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.timeZone = .current

        var points: [CloudChargeStat.Point] = []
        for raw in data["chargeStatisList"]?.arrayValue ?? [] {
            guard let object = raw.objectValue,
                  let day = object["statisDay"]?.stringValue,
                  let value = object["chargeInEnergy"]?.doubleValue,
                  value.isFinite
            else { continue }
            // `statisDay` 是 "2026-11-01 00:00:00"；取日期部分就够，月份/日期都不带时区。
            let key = String(day.prefix(10))
            guard let date = formatter.date(from: key) else { continue }
            points.append(.init(date: date, energyKwh: max(0, value)))
        }
        points.sort { $0.date < $1.date }

        let stat = CloudChargeStat(
            count: count,
            energyKwh: energy,
            fastPercent: fast,
            points: points,
            isYearly: yearly
        )
        return stat.isEmpty ? nil : stat
    }
}
