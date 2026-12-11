import Foundation
import Testing

@testable import LeapControl

/// 车模型描述缓存。
///
/// 这份缓存决定首页开幕时「等 3D 还是先摆照片」：读得回来，3D 车就能在第一帧
/// 把 WebView 挂上，不用闪一张 2D 照片；读错一个字，渲染器会按错车型/错颜色起模型。
/// 所以这里逐字段核对一遍，尤其是**可为空的那几项**（`roofColor`、`seat`）：
/// 存成 0 和存成 nil 对渲染器是两回事。
@Suite("车模型缓存")
struct CarModelCacheTests {

    private var vin: String { "TESTVIN3DCACHE0001" }

    @Test("存进去再读出来，字段一个不差")
    func roundTrip() {
        let model = CarModel(
            modelType: 3, modelVersion: "1.2.3",
            srcKey: "src-key", h5Key: "h5-key", srcWhole: "src-whole", h5Whole: "h5-whole",
            modelParam: CarModelParam(
                carType: "C11", year: 2026, carTypeCode: "c11_ultra_ev",
                colorCode: 4, roofColorCode: 1, seat: 5, rudder: 0
            )
        )
        CarModelCache.save(model, vin: vin)
        let back = CarModelCache.load(vin: vin)
        #expect(back == model)
        CarModelCache.clear(vin: vin)
        #expect(CarModelCache.load(vin: vin) == nil)
    }

    @Test("可选字段为空也要能原样还原")
    func roundTripWithoutOptionals() {
        let model = CarModel(
            modelType: 3, modelVersion: "", srcKey: "k1", h5Key: "k2",
            modelParam: CarModelParam(carType: "B10", year: 2025, carTypeCode: "b10", colorCode: 0)
        )
        CarModelCache.save(model, vin: vin)
        let back = CarModelCache.load(vin: vin)
        #expect(back?.modelParam?.roofColorCode == nil)
        #expect(back?.modelParam?.seat == nil)
        #expect(back?.modelParam?.rudder == 0)
        CarModelCache.clear(vin: vin)
    }

    @Test("没有资源 key 的记录不算数——读回来当没有")
    func rejectsEmptyKey() {
        let model = CarModel(modelType: 3, modelVersion: "", srcKey: "", h5Key: "k2")
        CarModelCache.save(model, vin: vin)
        #expect(CarModelCache.load(vin: vin) == nil)
        CarModelCache.clear(vin: vin)
    }

    @Test("清掉之后就真的没了")
    func clearIsIdempotent() {
        CarModelCache.clear(vin: vin)
        #expect(CarModelCache.load(vin: vin) == nil)
        CarModelCache.clear(vin: vin)
    }
}
