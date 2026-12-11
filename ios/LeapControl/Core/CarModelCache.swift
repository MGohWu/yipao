import Foundation

/// 车模型描述（`carpicture/3d/key` 那份）的本地缓存。
///
/// **为什么要有它。** 冷启动时 `loadCarModel()` 排在车况刷新之后，还要多一次网络往返
/// 才知道「这台车是不是 3D、资源在哪个目录」。这段时间首页只能拿 2D 照片顶着，
/// 等 3D 起来再换掉——看到的就是「先闪一张照片，再出来模型」。
/// 把上次解析好的描述存一份，启动第一帧就能把 WebView 挂上去，
/// 3D 首帧提前 1~3 秒，首页也就用不着先摆那张照片。
///
/// 只缓存**解析结果**，不缓存资源包（资源包按 VIN 落在 Caches 里，归 `CarModelAssets` 管）。
/// 网络拉到新的就覆盖；拉不到就继续用旧的——旧参数至少能把车渲出来，
/// 颜色差一版也比空白强。
enum CarModelCache {
    /// 存盘用的镜像。
    ///
    /// 不直接 Codable 化 `CarModel`：那是业务模型，字段增删不该和磁盘格式绑死。
    /// 这里多一层，旧文件读不懂就当没有，不至于让首页开不了。
    private struct Stored: Codable {
        var modelType: Int
        var modelVersion: String
        var srcKey: String
        var h5Key: String
        var srcWhole: String
        var h5Whole: String
        var param: Param?

        struct Param: Codable {
            var carType: String
            var year: Int
            var carTypeCode: String
            var colorCode: Int
            var roofColorCode: Int?
            var seat: Int?
            var rudder: Int
        }
    }

    private static var directory: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("CarModel", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// VIN 里的斜杠等一律换成下划线，避免拼出子路径。
    private static func fileURL(vin: String) -> URL {
        let safe = String(vin.map { $0.isLetter || $0.isNumber ? $0 : "_" })
        return directory.appendingPathComponent("model-\(safe).json")
    }

    static func save(_ model: CarModel, vin: String) {
        let stored = Stored(
            modelType: model.modelType,
            modelVersion: model.modelVersion,
            srcKey: model.srcKey,
            h5Key: model.h5Key,
            srcWhole: model.srcWhole,
            h5Whole: model.h5Whole,
            param: model.modelParam.map {
                Stored.Param(carType: $0.carType, year: $0.year, carTypeCode: $0.carTypeCode,
                             colorCode: $0.colorCode, roofColorCode: $0.roofColorCode,
                             seat: $0.seat, rudder: $0.rudder)
            }
        )
        guard let data = try? JSONEncoder().encode(stored) else { return }
        try? data.write(to: fileURL(vin: vin), options: .atomic)
    }

    static func load(vin: String) -> CarModel? {
        guard let data = try? Data(contentsOf: fileURL(vin: vin)),
              let stored = try? JSONDecoder().decode(Stored.self, from: data),
              !stored.srcKey.isEmpty
        else { return nil }
        return CarModel(
            modelType: stored.modelType,
            modelVersion: stored.modelVersion,
            srcKey: stored.srcKey,
            h5Key: stored.h5Key,
            srcWhole: stored.srcWhole,
            h5Whole: stored.h5Whole,
            modelParam: stored.param.map {
                CarModelParam(carType: $0.carType, year: $0.year, carTypeCode: $0.carTypeCode,
                              colorCode: $0.colorCode, roofColorCode: $0.roofColorCode,
                              seat: $0.seat, rudder: $0.rudder)
            }
        )
    }

    /// 换车、换账号、关掉「显示车模型」时清掉——否则新车上来的第一帧
    /// 会按上一台车的参数起模型，颜色、车型全错。
    static func clear(vin: String) {
        try? FileManager.default.removeItem(at: fileURL(vin: vin))
    }
}
