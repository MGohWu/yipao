import MapKit
import SwiftUI
import UIKit

/// 首页的地图缩略图。不可交互，点整张卡片进详情页。
struct LocationThumbnail: View {
    /// **GCJ-02**，`VehicleState.shareableCoordinate` 已经归一好了，这里（以及任何渲染层）
    /// 都不许再转——大陆的 MapKit 底图就是 GCJ-02（见 `CoordinateTransform`）。
    var coordinate: CLLocationCoordinate2D?

    var body: some View {
        Group {
            if let coordinate {
                Map(
                    initialPosition: .region(MKCoordinateRegion(
                        center: coordinate,
                        span: MKCoordinateSpan(latitudeDelta: 0.004, longitudeDelta: 0.004)
                    )),
                    interactionModes: []
                ) {
                    Annotation("", coordinate: coordinate) {
                        Image(systemName: "car.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(LeapStyle.cool))
                            .overlay(Circle().stroke(.white, lineWidth: 2))
                            .shadow(color: LeapStyle.cool.opacity(0.7), radius: 6)
                    }
                }
                .mapStyle(.standard(pointsOfInterest: .excludingAll))
                .allowsHitTesting(false)
            } else {
                ZStack {
                    Rectangle().fill(.quaternary)
                    Image(systemName: "location.slash")
                        .font(.system(size: 20))
                        .foregroundStyle(.tertiary)
                }
            }
        }
    }
}

struct HomeView: View {
    /// 电量卡 / 空调卡顶行的高度。
    ///
    /// 空调卡那行里挂着一个 34 的电源按钮，电量卡只有一行 caption 标题。两边都垫到这个高度，
    /// 标题和底下的大数字才落在同一条线上——不垫的话空调卡整块被按钮往下推大半行，
    /// 「电量」和「车内温度」、「91」和「29」全都错开。
    ///
    /// 用 `minHeight` 不用固定 `height`：无障碍字号下标题自己会超过 34，
    /// 那时候宁可两张卡各自长高，也不能把字裁掉。
    private static let tileHeaderHeight: CGFloat = 34
    /// 电量卡 / 空调卡末行的高度。电量条只有 10 高，「空调设置」那行是 17，
    /// 给两边同一个下限并各自居中，末行的底边才对得齐。
    private static let tileFooterHeight: CGFloat = 18

    @Environment(VehicleStore.self) private var store
    /// 首页那张「今日行程」卡片要今天的趟数和里程。
    @StateObject private var tripRecorder = TripRecorder.shared
    @State private var showWindows = false
    @State private var showTrunk = false
    @State private var showSunshade = false
    @State private var showSunroof = false
    @State private var showFrunk = false
    @State private var showTires = false
    /// 展开态「更多控制」弹层。车下只摆得下四个，其余在这里。
    @State private var showAllControls = false
    /// 尾门弹窗量出来的高度，给个接近真实值的初值，省得开合那一下高度先跳一次。
    @State private var trunkSheetHeight: CGFloat = 200
    /// 遮阳帘 / 天窗 / 前备箱三个弹层结构相同，共用一个量出来的高度。
    @State private var twoStateSheetHeight: CGFloat = 200
    /// 胎压弹窗量出来的高度。给个接近真实值的初值，省得开合那一下高度先跳一次。
    @State private var tireSheetHeight: CGFloat = 300
    /// 用 `NavigationPath` 而不是 `[HomeRoute]`。
    ///
    /// 同构路径（`[HomeRoute]`）下 SwiftUI 只认**根上**注册的 `navigationDestination`，
    /// 二级页自己注册的一概无效（日志里是那句「Only root-level navigation destinations
    /// are effective for a navigation stack with a homogeneous path.」）。异构路径下
    /// 二级页可以自己注册目的地。
    @State private var path = NavigationPath()
    @Namespace private var glassNamespace
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// iPhone Duo 适配：7.6 寸内屏宽约 650pt。
    /// 单列全宽布局在那种宽度上会显得稀散（卡片拉得老长），宽屏下要换构图。
    /// **具体切不切宽屏看下面的 `isWideLayout`（实测宽度），不再看这个尺寸类。**
    @Environment(\.horizontalSizeClass) private var hSizeClass

    /// 内容区实测宽度。**不能用尺寸类代替**：iPhone Duo 这类折叠机，
    /// 分屏 / 侧栏窗口可能只有 300pt 宽却还是 regular 尺寸类（宽屏排版硬塞进
    /// 窄窗口，卡片全挤一起），也可能窗口拉到 600pt 以上仍是 compact（该宽不宽）。
    @State private var containerWidth: CGFloat = 0
    @State private var containerHeight: CGFloat = 0

    /// 到了无障碍字号，横排的东西基本都放不下了，几处布局要换成竖排。
    private var isAccessibilitySize: Bool { dynamicTypeSize.isAccessibilitySize }

    /// 宽屏构图（iPhone Duo 内屏 / 将来任何足够宽的形态）。
    /// 无障碍字号下不启用——那套排版本来就要尽量竖着排。
    private var isWideLayout: Bool {
        guard !isAccessibilitySize else { return false }
        // 还没量到宽度时退回尺寸类，避免首帧抖一下。
        guard containerWidth > 0 else { return hSizeClass == .regular }
        if containerWidth >= 560 { return true }
        // 展开但不算宽：Duo 这类 1.4:1 的窗口横向只有 500 出头，可单列排下来
        // 右边会空掉半屏，一样该走两栏。判据用「比高明显更宽」而不是固定宽度。
        return containerWidth >= 470 && containerWidth > containerHeight * 1.12
    }

    private var state: VehicleState? { store.state }

    /// 控制条。两种形态都是 4 列纯图标 + 圆底（车下面那排），
    /// 差别只在宽度——展开态按舞台宽度收窄，竖屏吃满。
    private func quickControls(
        columns: Int,
        iconOnly: Bool = false,
        foreground: Color? = nil,
        alwaysCollapsed: Bool = false,
        alwaysExpanded: Bool = false,
        maxRows: Int? = nil,
        circleChrome: Bool = false
    ) -> some View {
        QuickControlBar(
            showTrunk: $showTrunk,
            showSunshade: $showSunshade,
            showSunroof: $showSunroof,
            showFrunk: $showFrunk,
            // 充电时收起第二排圆钮（给充电卡和状态卡让出首屏），拔枪后自动展回来。
            collapseWhileCharging: isChargingNow,
            columns: columns,
            iconOnly: iconOnly,
            chrome: !iconOnly,
            foreground: foreground,
            // 展开态只有一排：舞台高度本来就紧，第二排 + 「收起」会被屏幕切掉一半。
            alwaysCollapsed: alwaysCollapsed,
            alwaysExpanded: alwaysExpanded,
            limitRows: maxRows,
            circleChrome: circleChrome
        )
    }

    // MARK: - 展开态（Duo）：左边浮层 / 中间车 / 右侧导轨
    //
    // 3.57 整块照小米汽车 2.11 的 Duo 版重排（用户给了参考图，要「一模一样的布局」）：
    // 左栏 41%、中间车 + 一排圆钮 + 「更多控制」、最右一颗浮动导轨胶囊。

    /// 左栏宽度。参考图里左栏占窗口宽 41%，中间车那块落到 50% 出头。
    private var wideSideWidth: CGFloat {
        let base = containerWidth > 0 ? containerWidth : 650
        return min(400, max(240, base * 0.41))
    }

    /// 右侧让位宽度。
    ///
    /// **系统自己在右缘长了一条竖导航。** iOS 26 的 `TabView` 在 regular 宽度下
    /// 不再用底部 tab bar，而是浮一条玻璃胶囊贴在右缘（实机截图里那四个
    /// 车 / 功能 / 记录 / 设置 就是它）。3.57 又手写了一条五个入口的导轨，
    /// 于是右缘并排两条——一条比另一条高，看着像画重影。
    /// 这里只留出让位宽度（72 = 导轨 56 + 两侧留白），不再自绘。
    private var wideTrailingGutter: CGFloat { 72 }

    /// 车那块舞台的可用宽度：窗口减两侧页边距（各 20）、左栏、两条 16pt 间距、导轨。
    private var wideStageWidth: CGFloat {
        let base = containerWidth > 0 ? containerWidth : 650
        return max(200, base - 40 - wideSideWidth - 32 - wideTrailingGutter)
    }

    /// 读数卡高度。参考图里那张是 213×141（1.51:1）——比正方形扁一点，
    /// 两块横着摆刚好把左栏铺满，不会像正方形那样上下各留一条空。
    private var wideMetricCardHeight: CGFloat {
        max(86, (wideSideWidth - 12) / 2 / 1.51)
    }

    /// 功能条（充电 | 空调）的高度。
    private var wideAssistHeight: CGFloat { 56 }

    /// 清单行高。左栏高度减掉顶栏、两块卡、功能条之后六等分，夹在 44~62：
    /// 44 是还看得出「一行」的下限，62 再高就散架了。
    private var wideMenuRowHeight: CGFloat {
        let base = containerHeight > 0 ? containerHeight : 512
        let left = base - 40 - 52 - 12 - wideMetricCardHeight - 10 - wideAssistHeight - 10 - 8
        // 清单统一六行（位置 / 今日行程 / 里程 / 胎压 / 车门车窗 / 设置），
        // 按六等分算，仍夹在 44~62——两种形态用同一张清单，行数也一样。
        return min(62, max(44, left / 6))
    }

    private var wideContent: some View {
        VStack(spacing: 12) {
            stageTopBar(compact: false)
            HStack(alignment: .top, spacing: 16) {
                wideSidePanel
                wideStage
                // 右缘给系统侧栏留一条真空档。舞台本身是 `maxWidth: .infinity`，
                // 不显式占位的话它会一路铺到屏幕边，车下的圆钮就钻到玻璃胶囊底下。
                Color.clear
                    .frame(width: wideTrailingGutter)
            }
        }
    }

    /// 顶部：左边车名 + 一排车况小图标，右边续航当主角（大数字 + 电量细条 + 电池）。
    ///
    /// 参考图里**电量不是数字、续航才是**：开车时想知道的是「还能跑多远」。
    /// 电量收进那枚电池图形里，只用来看个大概。
    ///
    /// **两种形态共用这一条。** 竖屏（`compact`）只是把车名收到 19pt、
    /// 续航条收到 70pt、数字降到 28——同一个表头，主屏和展开态一眼是同一页。
    ///
    /// 竖屏也要让开右上角：Duo 内屏竖着拿时宽度仍算 regular，系统把状态栏
    /// 摆到右上角（时间 / 环形电量 / 5G），续航块不让位就直接叠上去
    /// （实机截图里「390 km」和 12:12 压在一起）。
    private func stageTopBar(compact: Bool) -> some View {
        HStack(alignment: .center, spacing: compact ? 10 : 14) {
            Text(store.vehicleName)
                .font(.system(size: compact ? 19 : 21, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .layoutPriority(1)

            wideStatusGlyphs

            Spacer(minLength: compact ? 6 : 12)

            rangeBlock(compact: compact, showsBattery: compact ? phoneSidebarGutter == 0 : true)
                // 让开系统状态栏（时间 / Wi-Fi / 电量）：横屏和 Duo 竖拿时它就挂在右上角，
                // 续航块再往右就会钻到它底下。普通手机竖屏状态栏在正中，不用让。
                .padding(.trailing, compact ? phoneSidebarGutter : 78)
        }
        .frame(height: 52)
    }

    /// 车名右边那排车况小图标：锁、空调、充电。参考图里是「风 / 锁 / 座椅 / P 05」，
    /// 我们没有座椅占用和电量小标，只留读得到的这三样。
    private var wideStatusGlyphs: some View {
        HStack(spacing: 13) {
            if let locked = state?.isLocked {
                Image(systemName: locked ? "lock.fill" : "lock.open.fill")
                    .foregroundStyle(.white.opacity(locked ? 0.55 : 0.85))
            }
            if store.climateOn {
                Image(systemName: "fan.fill")
                    .foregroundStyle(.white.opacity(0.72))
            }
            if isChargingNow {
                Image(systemName: "bolt.fill")
                    .foregroundStyle(LeapStyle.accent)
            }
        }
        .font(.system(size: 12, weight: .medium))
        .accessibilityHidden(true)
    }

    /// 续航块：大数字 + 一条电量细条，右边一枚电池。
    ///
    /// 竖屏的宽度是抢出来的：Duo 竖拿要留 72pt 给右缘侧栏、78pt 给状态栏，
    /// 343 的可用宽只剩 271，那枚电池图形只好先撤（电量百分比本来就印在
    /// `剩余电量` 卡上，这里省掉不丢信息）。
    private func rangeBlock(compact: Bool, showsBattery: Bool = true) -> some View {
        HStack(alignment: .center, spacing: compact ? 9 : 12) {
            VStack(alignment: .trailing, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(rangeValueText)
                        .font(.system(size: compact ? 28 : 32, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .contentTransition(.numericText())
                    Text("km")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                }

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.16))
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [
                                        LeapStyle.accent,
                                        Color(red: 0.36, green: 0.62, blue: 0.95)
                                    ],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(3, proxy.size.width * wideSocFraction))
                    }
                }
                .frame(width: compact ? 70 : 104, height: 3)
            }

            if showsBattery {
                wideBatteryGlyph
            }
        }
    }

    /// 电量比例 0~1（续航条和电池图形共用，两种形态同一份）。
    private var wideSocFraction: CGFloat {
        CGFloat(min(100, max(0, state?.soc ?? 0))) / 100
    }

    /// 一枚电池：外框 + 按比例填充，下面一行百分比。
    private var wideBatteryGlyph: some View {
        VStack(spacing: 3) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                    .stroke(.white.opacity(0.42), lineWidth: 1)
                    .frame(width: 34, height: 16)
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(.white.opacity(0.82))
                    .frame(width: max(2, 30 * wideSocFraction), height: 12)
                    .padding(.leading, 2)
            }
            Text(state?.soc.map { "\($0)%" } ?? "--")
                .font(.system(size: 9, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.55))
        }
        .frame(width: 40)
    }

    /// 左栏：两块读数卡、一条功能条（充电 | 空调）、一整张入口清单。
    ///
    /// 外面套 `ScrollView`：Duo 内屏高度只有 512pt，插枪时那块充电卡一撑，
    /// 六行清单会溢出——宁可要一条能滑的栏，也不要一排被屏幕切掉一半的入口。
    private var wideSidePanel: some View {
        ScrollView(.vertical) {
            VStack(spacing: 10) {
                if showsChargeCard {
                    chargingMetricCard
                        .frame(height: wideMetricCardHeight)
                } else {
                    HStack(spacing: 12) {
                        wideMetricCard(
                            value: state?.soc.map(String.init) ?? "--",
                            unit: "%",
                            title: "剩余电量",
                            footer: "续航 \(rangeValueText) km",
                            icon: "bolt.fill",
                            iconTint: LeapStyle.accent
                        )
                        wideMetricCard(
                            value: displayedTemp.map { String(Int($0.rounded())) } ?? "--",
                            unit: "°",
                            title: "车内温度",
                            footer: store.climateOn ? "设定 \(store.climateTemperature)°C" : "空调已关闭",
                            icon: "fan.fill",
                            iconTint: nil
                        )
                    }
                    .frame(height: wideMetricCardHeight)
                }

                assistCard(height: wideAssistHeight)

                menuCard(rowHeight: wideMenuRowHeight)
            }
            .padding(.bottom, 6)
        }
        .scrollIndicators(.hidden)
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: wideSideWidth)
        .frame(maxHeight: .infinity, alignment: .top)
    }

    /// 一块读数卡：大数字 + 单位、说明、右上角圆形图标、底部一条信息带。
    ///
    /// 信息带是**卡片自己的下沿**：一条横贯整卡的分隔线 + 一行小字，
    /// 不是内嵌的胶囊（3.55 那版做成胶囊，和参考图对不上，圆角套圆角也脏）。
    private func wideMetricCard(
        value: String,
        unit: String,
        title: String,
        footer: String,
        icon: String,
        iconTint: Color?
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        Text(value)
                            .font(.system(size: 30, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.62)
                            .contentTransition(.numericText())
                        Text(unit)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    Text(title)
                        .font(.system(size: 11))
                        .foregroundStyle(.white.opacity(0.6))
                        .lineLimit(1)
                }

                Spacer(minLength: 0)

                Image(systemName: icon)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(iconTint ?? .white.opacity(0.85))
                    .frame(width: 28, height: 28)
                    .background(.white.opacity(0.12), in: .circle)
                    .overlay(Circle().stroke(.white.opacity(0.10), lineWidth: 1))
            }
            .padding(.horizontal, 12)
            .padding(.top, 11)

            Spacer(minLength: 6)

            VStack(spacing: 0) {
                Rectangle()
                    .fill(.white.opacity(0.10))
                    .frame(height: 1)
                Text(footer)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: 26)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.white.opacity(0.09), in: .rect(cornerRadius: 18, style: .continuous))
        .clipShape(.rect(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(.white.opacity(0.10), lineWidth: 1)
        )
    }

    /// 展开态的充电卡：和两块读数卡同高。
    ///
    /// 只回答三件事：充到哪了、枪还插着没有、点进去看细节。手机上那张
    /// `ChargingCard` 的解锁充电枪、功率曲线这些，点进充电页都能看到。
    private var chargingMetricCard: some View {
        let soc = state?.soc ?? 0
        let target = min(100, max(1, state?.chargeLimit ?? 100))
        let finished = !isChargingNow
        let fraction = min(1, max(0, Double(soc) / Double(target)))
        return Button {
            ControlHaptic.light()
            path.append(HomeRoute.charge)
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Image(systemName: finished ? "checkmark.circle.fill" : "bolt.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(LeapStyle.accent)
                    Text(finished ? "充电完成" : "充电中")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(LeapStyle.accent)
                    Spacer(minLength: 6)
                    if finished {
                        Text("已充满")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                    } else if let power = state?.chargePowerKW, power >= 0.5 {
                        Text(String(format: "%.1f kW", power))
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(.white.opacity(0.55))
                            .contentTransition(.numericText())
                    }
                }

                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(soc)")
                        .font(.system(size: 28, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                        .contentTransition(.numericText())
                    Text("%")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                    Spacer(minLength: 4)
                    Text("目标 \(target)%")
                        .font(.system(size: 10))
                        .foregroundStyle(.white.opacity(0.45))
                }

                GeometryReader { proxy in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.18))
                        Capsule()
                            .fill(LeapStyle.accent)
                            .frame(width: proxy.size.width * fraction)
                    }
                }
                .frame(height: 4)

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 13)
            .padding(.top, 11)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(.white.opacity(0.10), in: .rect(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(.white.opacity(0.10), lineWidth: 1)
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(finished ? "充电完成，\(soc)%，查看充电详情" : "充电中，\(soc)%，查看充电详情")
    }

    /// 功能条：充电 / 空调并排在一张卡里，中间一条竖分隔。
    ///
    /// 参考图里这两格是连着的（遥控泊车辅助 | 直线移车辅助），拆成两张小卡
    /// 会在左栏中间多出两条边、两个圆角，看着像两件不相干的东西。
    private func assistCard(height: CGFloat) -> some View {
        HStack(spacing: 0) {
            assistItem(title: "充电", icon: "bolt.fill", tint: LeapStyle.accent, height: height) {
                path.append(HomeRoute.charge)
            }
            Rectangle()
                .fill(.white.opacity(0.10))
                .frame(width: 1, height: height * 0.42)
            assistItem(title: "空调", icon: "fan.fill", tint: nil, height: height) {
                path.append(HomeRoute.climate)
            }
        }
        .frame(height: height)
        .background(.white.opacity(0.10), in: .rect(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(.white.opacity(0.10), lineWidth: 1)
        )
    }

    private func assistItem(
        title: String,
        icon: String,
        tint: Color?,
        height: CGFloat,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            ControlHaptic.light()
            action()
        } label: {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(tint ?? .white.opacity(0.9))
                Text(title)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.92))
            }
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    /// 入口清单。两种形态同一张：位置 / 今日行程 / 里程 / 胎压 / 车门车窗 / 设置。
    ///
    /// 「车门车窗」这一行是 3.60 才补的：展开态原先只有车下四颗圆钮和「更多控制」，
    /// 车门车窗根本点不到；主屏又有一张专门的状态卡。统一成一张清单后，
    /// 这行在两块屏上都能用，展开态缺的那扇门也补上了。
    private func menuCard(rowHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            menuRow(icon: "location.fill", title: "车辆位置", detail: store.locationName, height: rowHeight) {
                path.append(HomeRoute.location)
            }
            wideDivider
            menuRow(icon: "road.lanes", title: "今日行程", detail: todayTripSummary, height: rowHeight) {
                path.append(HomeRoute.tripHistory)
            }
            wideDivider
            menuRow(icon: "chart.line.uptrend.xyaxis", title: "里程统计", detail: nil, height: rowHeight) {
                path.append(HomeRoute.trips)
            }
            wideDivider
            menuRow(
                icon: "gauge.with.dots.needle.bottom.50percent",
                title: "胎压",
                detail: tireSummary,
                height: rowHeight,
                alert: state?.hasTireWarning == true
            ) {
                showTires = true
            }
            wideDivider
            menuRow(
                icon: "car.top.door.front.left.and.front.right.open",
                title: "车门车窗",
                detail: doorWindowSummary,
                height: rowHeight,
                alert: state?.anyDoorOpen == true
            ) {
                showWindows = true
            }
            wideDivider
            menuRow(icon: "gearshape.fill", title: "设置", detail: nil, height: rowHeight) {
                path.append(HomeRoute.settings)
            }
        }
        .padding(.vertical, 4)
        .background(.white.opacity(0.10), in: .rect(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(.white.opacity(0.10), lineWidth: 1)
        )
    }

    private var wideDivider: some View {
        Rectangle()
            .fill(.white.opacity(0.08))
            .frame(height: 1)
            .padding(.leading, 54)
    }

    private func menuRow(
        icon: String,
        title: String,
        detail: String?,
        height: CGFloat,
        alert: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            // 清单是整块的纯文字行，手指按下去没有系统高亮可看；给一下轻震当「按到了」。
            ControlHaptic.light()
            action()
        } label: {
            HStack(spacing: 12) {
                // 参考图里行首是**圆角方框**描边，不是圆圈：方框更「列表」，
                // 圆圈在六行里连起来像一排徽章。
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(alert ? LeapStyle.caution : Color.white.opacity(0.85))
                    .frame(width: 30, height: 30)
                    .background(.white.opacity(0.05), in: .rect(cornerRadius: 9, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .stroke(alert ? LeapStyle.caution.opacity(0.6) : Color.white.opacity(0.18), lineWidth: 1)
                    )
                Text(title)
                    .font(.system(size: 14.5))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 12))
                        .foregroundStyle(alert ? LeapStyle.caution.opacity(0.85) : Color.white.opacity(0.45))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.30))
            }
            .padding(.horizontal, 12)
            .frame(height: height)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    /// 中间舞台：车居中，车下一排圆形快捷钮，再往下一颗「更多控制」。
    ///
    /// **车是 3D 的，手指按住能转**（`prefers3D`）：这一屏是横着的大画布，
    /// 静态 2D 图放在中间就是一张贴纸；能转起来才像在看自己那台车——
    /// 想确认后翼子板有没有划痕、充电口在哪一侧，转半圈就看到了。
    /// 3D 资源缺失或 WebGL 起不来时自动退回内置实车图。
    ///
    /// **画布比例 1.42。** 3D 模型是按「整页取景」渲的，车四周自带一圈留白；
    /// 1.18 那点高度会把放大的画布上下切掉，车轮正好落在切线上。
    private var wideStage: some View {
        let carHeight = wideStageWidth / Self.heroImageAspect
        return VStack(spacing: 0) {
            Spacer(minLength: 0)

            VehicleHero(
                size: carHeight,
                badges: EmptyView(),
                canvasRatio: 1.36,
                carBoost: 1.10,
                prefers3D: true,
                // 3.65：车再放大一点点。半径是相机距离，车的大小大致和它成反比——
                // 13→12.5 约 +4%，画布内留白还够，转到底不会顶到边。
                threeDRadius: 12.5,
                spinnable: true
            )

            quickControls(
                columns: 4,
                iconOnly: true,
                foreground: .white,
                alwaysCollapsed: true,
                circleChrome: true
            )
            .frame(width: wideStageWidth * 0.74)
            .padding(.top, 4)

            moreControlsButton
                .padding(.top, 12)

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
        .frame(height: max(300, containerHeight - 120))
    }

    /// 「更多控制」那颗胶囊。两种形态同一颗（竖屏也只剩这一排四个圆钮）。
    private var moreControlsButton: some View {
        Button {
            ControlHaptic.light()
            showAllControls = true
        } label: {
            Text("更多控制")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.white.opacity(0.8))
                .padding(.horizontal, 20)
                .frame(height: 32)
                .background(.white.opacity(0.10), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityHint("打开全部车辆控制")
    }

    // MARK: - 竖屏：同一套构图，叠成一列
    //
    // 3.60 起主屏不再另起一套。手机上从上到下就是展开态那几块，顺序不变：
    // 表头（车名 + 车况 + 续航）→ 两张读数卡 → 功能条 → 车 + 圆钮 → 入口清单。
    // 展开态是「左栏 + 舞台」两列，手机是一列；卡片、字号、描边、背景全是同一份代码。

    /// 竖屏要让给系统侧栏的宽度。
    ///
    /// Duo 内屏竖着拿（约 375×500pt）时宽度仍算 regular，iOS 26 的 `TabView`
    /// 会把底部 tab bar 换成右缘一条玻璃胶囊——和横屏是同一个东西。
    /// 实机截图里车右侧、最右那颗空调圆钮都压在胶囊底下，所以竖屏也得让 72。
    private var phoneSidebarGutter: CGFloat {
        hSizeClass == .regular ? wideTrailingGutter : 0
    }

    /// 竖屏读数卡高度。宽 358 时两块各 173，按 1.51:1 得到 115；
    /// 小屏（Duo 外屏 320 宽）落到 96 的下限，数字仍然放得下。
    private var phoneMetricCardHeight: CGFloat {
        let base = containerWidth > 0 ? containerWidth : 390
        let usable = max(200, base - 32 - phoneSidebarGutter - 12)
        return max(88, usable / 2 / 1.51)
    }

    /// 竖屏清单行高。手机上手指近、屏也宽松，比展开态那档略矮一点；
    /// 无障碍字号下不加高，文字靠 `lineLimit(1)` + 缩放兜底。
    private var phoneMenuRowHeight: CGFloat { 56 }

    /// 竖屏车图的尺寸。
    ///
    /// 和展开态同一个算法（车图铺满可用宽度），只是这里的宽度是整屏减页边距。
    /// 3D 画布在 `VehicleHero` 里按它 ×1.95 撑开，所以不能给太小——
    /// 给到 1.25 倍是给旋转留余量：车转 90° 时车身投影会变长，画布太窄会被裁。
    private var phoneHeroSize: CGFloat {
        let base = containerWidth > 0 ? containerWidth : 390
        // 减页边距、再减侧栏让位：Duo 竖拿只剩 271，车按这个宽度算才不会顶出画面。
        let usable = max(220, base - 32 - phoneSidebarGutter)
        let widthDriven = min(210, max(120, usable / Self.heroImageAspect * 1.22))
        guard containerHeight > 0 else { return widthDriven }

        // **3.63：车高让位给两排圆钮。** 主屏现在把解锁/上锁那两排全摆出来，
        // 比原来多占 60pt；再按宽度算车，第二排和「更多控制」就被顶到首屏外面去了。
        // 先扣掉表头、读数卡、功能条、两排圆钮和「更多控制」，剩下的高度才给车。
        // 清单本来就在下面滚，不参与这份预算。
        let fixed: CGFloat = 52 + 12 + phoneMetricCardHeight + 12 + 52 + 12
        let controls: CGFloat = 52 * 2 + 8 + (supportedControlCount > 8 ? 8 + 32 : 0)
        let room = containerHeight - fixed - controls - 16
        return min(widthDriven, max(96, room / 1.95))
    }

    /// 这台车支持几项快捷控制。9 项（锁 / 解锁 / 尾门 / 空调 / 鸣笛 / 哨兵 /
    /// 遮阳帘 / 天窗 / 前备箱全支持）时两排只放得下 8 个，第 9 个得留个入口；
    /// 8 项以内两排正好摆完，「更多控制」那颗胶囊就不必再占一行。
    private var supportedControlCount: Int {
        5
            + (store.sentinelSupported ? 1 : 0)
            + (store.sunshadeSupported ? 1 : 0)
            + (store.sunroofSupported ? 1 : 0)
            + (store.frunkSupported ? 1 : 0)
    }

    private var phoneContent: some View {
        VStack(spacing: 12) {
            stageTopBar(compact: true)

            if showsChargeCard {
                chargingMetricCard
                    .frame(height: phoneMetricCardHeight)
            } else {
                HStack(spacing: 12) {
                    wideMetricCard(
                        value: state?.soc.map(String.init) ?? "--",
                        unit: "%",
                        title: "剩余电量",
                        footer: "续航 \(rangeValueText) km",
                        icon: "bolt.fill",
                        iconTint: LeapStyle.accent
                    )
                    wideMetricCard(
                        value: displayedTemp.map { String(Int($0.rounded())) } ?? "--",
                        unit: "°",
                        title: "车内温度",
                        footer: store.climateOn ? "设定 \(store.climateTemperature)°C" : "空调已关闭",
                        icon: "fan.fill",
                        iconTint: nil
                    )
                }
                .frame(height: phoneMetricCardHeight)
            }

            assistCard(height: 52)

            phoneStage

            menuCard(rowHeight: phoneMenuRowHeight)

            privacyNote
        }
        // 右缘玻璃胶囊是浮在内容上的，不占布局：不显式让出一条，
        // 车和圆钮会从它底下穿过去。
        .padding(.trailing, phoneSidebarGutter)
        // 系统那圈悬浮 tab bar 也压着内容底部，留一点缝给「更多控制」。
        .padding(.bottom, 8)
    }

    /// 竖屏舞台：车 + 一排四颗圆钮 + 「更多控制」。
    ///
    /// 和展开态一样是 3D 车模、手指能转。竖屏不给整屏高度（上面还有表头和卡片），
    /// 车按自身尺寸站住，剩下的高度留给清单——清单可以滚。
    private var phoneStage: some View {
        VStack(spacing: 0) {
            VehicleHero(
                size: phoneHeroSize,
                badges: EmptyView(),
                canvasRatio: 1.36,
                // 2D 兜底也不放大：画布只有 271 宽，1.10 同样会溢出被 mask 切。
                carBoost: 1,
                prefers3D: true,
                // 3.67：竖屏的车再单独放大一档。这里画布只有 271pt 宽（让掉侧栏那 72），
                // 同半径下比展开态显得小一圈，所以竖屏走 11.5、展开态留 12.5
                // （车的大小大致和半径成反比，≈ +8.7%）。
                // 边界：3.62 那次车头被切是 11 + `threeDScale 1.22` 叠出来的（位图溢出画布
                // 被 mask 裁掉），现在 scale 是 1、位图不溢出，只有转到接近 90° 才可能顶边。
                threeDRadius: 11.5,
                // 不再放大：271 的画布乘 1.22 会溢出屏幕，mask 顺手把车头切了。
                threeDScale: 1,
                spinnable: true
            )

            quickControls(
                columns: 4,
                iconOnly: true,
                foreground: .white,
                // 主屏把两排全摆出来：这两排是第一眼就要点的东西，
                // 收在「更多控制」后面等于每次多点一下。第 9 项起才进弹层。
                alwaysExpanded: true,
                maxRows: 2,
                circleChrome: true
            )
            .padding(.top, 0)

            // 两排摆完还有第 9 项（前备箱 / 天窗之类的长尾）时才给这颗胶囊。
            if supportedControlCount > 8 {
                moreControlsButton
                    .padding(.top, 8)
            }
        }
        .padding(.top, 2)
    }

    /// 「更多控制」弹层：展开态车下只放得下四个，剩下的在这里。
    private var controlSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("更多控制")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Button {
                    ControlHaptic.light()
                    showAllControls = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white.opacity(0.7))
                        .frame(width: 28, height: 28)
                        .background(.white.opacity(0.12), in: .circle)
                }
                .buttonStyle(.plain)
            }

            QuickControlBar(
                showTrunk: $showTrunk,
                showSunshade: $showSunshade,
                showSunroof: $showSunroof,
                showFrunk: $showFrunk,
                columns: 4,
                iconOnly: false,
                chrome: false,
                foreground: .white
            )

            Spacer(minLength: 0)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(red: 0.07, green: 0.08, blue: 0.15).ignoresSafeArea())
        .presentationDetents([.medium])
        .presentationBackground(Color(red: 0.07, green: 0.08, blue: 0.15))
    }

    /// 在不在充电。`1149` 偶尔不报，所以功率够大也算——不然插着枪却不显示卡片。
    private var isChargingNow: Bool {
        guard let state else { return false }
        if state.isCharging { return true }
        return (state.chargePowerKW ?? 0) >= 0.5 && state.chargeGunConnected != false
    }

    /// 充电卡什么时候出现：在充，**或者刚充完但枪还没拔**。
    /// 之前只看「在充」，一充满卡片整张凭空消失，车主反而以为数据丢了、
    /// 甚至以为充电出了岔子。车报 `chargeState == 2`（本次充电已结束）时，
    /// 卡片留在原地改画「充电完成」，枪拔掉（读到已拔）才彻底翻篇。
    private var showsChargeCard: Bool {
        guard let state else { return false }
        if isChargingNow { return true }
        if state.chargeState == 2 { return state.chargeGunConnected != false }
        return false
    }

    var body: some View {
        NavigationStack(path: $path) {
            ZStack {
                // 一块舞台，两种形态。主屏和展开态是同一台车的两块屏：
                // 一边黄昏一边白底，合上折叠屏就像换了个 App（见 `StageBackground`）。
                StageBackground()

                // 高频控车属于车辆内容，而不是第二层导航。它跟着车辆舞台一起滚动，
                // 底部只保留系统 Tab Bar，小屏或大字号则自然滚动查看其余车况。
                GeometryReader { proxy in
                    ScrollView {
                        VStack(spacing: 14) {
                            if isWideLayout {
                                // **3.54 展开态照小米汽车那套改。**
                                // 旧版是「左车右控」两栏：车在左、三列按钮方阵在右，
                                // 看起来像一个放大版的手机页。展开态的屏幕是横向的，
                                // 该像一块仪表台——左边一列浮层（读数、入口、列表），
                                // 右边整块留给车，车下只放一排图标。
                                wideContent
                            } else {
                                // 竖屏把这套构图叠成一列：同一块表头、同一对读数卡、
                                // 同一条功能条、同一排圆钮、同一张清单（见 `phoneContent`）。
                                phoneContent
                            }
                        }
                        .padding(.horizontal, isWideLayout ? 20 : 16)
                        .padding(.top, isWideLayout ? 18 : 8)
                        .padding(.bottom, 10)
                        // 手机上是 720；展开态放到 1100，让左右两栏都有呼吸，
                        // 再宽就收进居中主列，不让卡片无限摊开。
                        .frame(maxWidth: isWideLayout ? 1100 : 720)
                        // 展开/合上时整列重排（状态卡 2×2 ↔ 4 连排、主列宽度变化）
                        // 平滑过渡，和车的驶入动画同一拍。
                        .animation(.smooth(duration: 0.5), value: isWideLayout)
                        .frame(minHeight: proxy.size.height, alignment: .top)
                    }
                    .scrollIndicators(.hidden)
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                        if abs(size.width - containerWidth) > 1 { containerWidth = size.width }
                        if abs(size.height - containerHeight) > 1 { containerHeight = size.height }
                    }
                    .refreshable { await store.refresh(refreshConfig: true) }
                }
            }
            // 首页大标题在内容区里,系统那条空的内联导航栏只会占约 44pt 的死白——
            // 大屏尤其明显。直接隐藏它，顶部间距由下面那行 padding 自己给。
            // 只作用于根页,push 进去的子页各自带返回栏,不受影响。
            .toolbar(.hidden, for: .navigationBar)
            // 「更多控制」两形态共用一张弹层：竖屏也只剩一排四颗圆钮，
            // 后备箱 / 遮阳帘 / 天窗 / 前备箱都收在这里。
            .sheet(isPresented: $showAllControls) { controlSheet }
            .sheet(isPresented: $showWindows) {
                WindowControlSheet()
                    .presentationDetents([
                        .height(WindowControlSheet.sheetHeight(carType: store.session.selectedCarType))
                    ])
                    .presentationDragIndicator(.visible)
                    .presentationBackground(.regularMaterial)
            }
            .sheet(isPresented: $showTrunk) {
                TrunkControlSheet()
                    .fittedSheetHeight($trunkSheetHeight)
                    .presentationDragIndicator(.visible)
                    .presentationBackground(.regularMaterial)
            }
            .sheet(isPresented: $showSunshade) {
                TwoStateControlSheet(kind: .sunshade)
                    .fittedSheetHeight($twoStateSheetHeight)
                    .presentationDragIndicator(.visible)
                    .presentationBackground(.regularMaterial)
            }
            .sheet(isPresented: $showSunroof) {
                TwoStateControlSheet(kind: .sunroof)
                    .fittedSheetHeight($twoStateSheetHeight)
                    .presentationDragIndicator(.visible)
                    .presentationBackground(.regularMaterial)
            }
            .sheet(isPresented: $showFrunk) {
                TwoStateControlSheet(kind: .frunk)
                    .fittedSheetHeight($twoStateSheetHeight)
                    .presentationDragIndicator(.visible)
                    .presentationBackground(.regularMaterial)
            }
            .sheet(isPresented: $showTires) {
                TirePressureSheet()
                    .fittedSheetHeight($tireSheetHeight)
                    .presentationDragIndicator(.visible)
                    .presentationBackground(.regularMaterial)
            }
            .navigationDestination(for: HomeRoute.self) { route in
                Group {
                    switch route {
                    case .charge: ChargeView()
                    case .climate: ClimateView()
                    case .location: VehicleLocationView()
                    case .trips: MileageStatsView()
                    case .tripHistory: TripHistoryView(defaultRange: .today)
                    case .settings: SettingsView()
                    }
                }
                .toolbar(.hidden, for: .tabBar)
            }
        }
        .onChange(of: store.pendingDeepLink, initial: true) { _, link in
            guard let link, let route = HomeRoute(deepLink: link) else { return }
            path = NavigationPath([route])
            store.pendingDeepLink = nil
        }
    }

    /// 内置实车图的宽高比（1100×445）。换图要一起改。
    private static let heroImageAspect: CGFloat = 1100.0 / 445.0

    // MARK: - 续航与状态卡

    private var rangeValueText: String {
        guard let state else { return "--" }
        if state.hasFuel, let energy = state.energyRange { return "\(energy)" }
        return state.expectedMileage.map(String.init) ?? "--"
    }

    private var doorWindowSummary: String {
        guard let state else { return "--" }
        if state.anyDoorOpen { return "有车门未关" }
        if state.anyWindowOpen == true { return "车窗未关" }
        return "全部关闭"
    }

    private var todayTripSummary: String {
        let all = store.isDemo ? ReviewDemo.tripLog : tripRecorder.trips
        let today = all.filter { Calendar.current.isDateInToday($0.startAt) }
        guard !today.isEmpty else { return "今天还没跑" }
        let km = today.reduce(0) { $0 + $1.distanceKm }
        return "\(today.count) 趟 · \(Int(km.rounded())) km"
    }

    /// 车况新鲜度。
    ///
    /// 优先报车端自己采集这份数据的时刻：本机每 10 秒问一次服务端，但车休眠着不上报时，
    /// 服务端会把同一份旧数据一直发回来——按本机拉取时间算，屏幕上就永远写着「刚刚更新」，
    /// 而实际数据可能是半小时前的。这正是「刷新不及时」最常见的真身。
    ///
    /// 车端时间拿不到（某些车型不报 `collectTime`）时退回本机拉取时间，同时把措辞从
    /// 「更新」换成「读取」——那句话只能保证「几分钟前问过」，保证不了「车况就是那时候的」，
    /// 不能拿同一种说法混过去。
    ///
    /// 系统的相对时间会说出「2 秒钟前」这种别扭的说法，所以一分钟内直接说「刚刚」。
    static func freshnessText(reportedAt: Date?, fetchedAt: Date) -> String {
        let verb = reportedAt == nil ? "读取" : "更新"
        let moment = reportedAt ?? fetchedAt
        if elapsedSeconds(since: moment) < 60 { return "车况刚刚\(verb)" }
        return "车况\(verb)于 \(relativeText(moment))"
    }

    /// 「刚刚 / 12 分钟前 / 3 小时前」。不带主语，谁在什么时候发生由调用方自己说。
    static func relativeText(_ date: Date) -> String {
        let elapsed = elapsedSeconds(since: date)
        if elapsed < 60 { return "刚刚" }
        if elapsed < 3600 { return "\(elapsed / 60) 分钟前" }
        if elapsed < 86400 { return "\(elapsed / 3600) 小时前" }
        return "\(elapsed / 86400) 天前"
    }

    /// 时钟回拨或车端时间略微超前时会算出负数，一律当作 0，别说出「-2 分钟前」。
    private static func elapsedSeconds(since date: Date) -> Int {
        max(0, Int(Date.now.timeIntervalSince(date)))
    }

    /// 有任何一扇上报的车窗没关严。读不到就不算开着——不知道不等于有事。
    ///
    /// 判据在 `VehicleState.anyWindowOpen` 里：状态位优先、开度兜底。
    /// 只看开度的那版对不报开度的车（C11 增程版）永远是 false，窗开着也不出徽章。
    private var windowsOpen: Bool { state?.anyWindowOpen == true }

    // MARK: - 电量 / 空调

    private var summaryRow: some View {
        LeapGlassContainer(spacing: 12) {
            // 增程车的电量卡多一条油量条，比空调卡高。两张卡不等高时右边那张会浮在
            // 中间、底下露出一截背景，很显眼。让两边都撑满这一行的高度。
            HStack(spacing: 12) {
                NavigationLink(value: HomeRoute.charge) { batteryTile }
                    .buttonStyle(.plain)
                    .leapGlass(.regular.interactive(), in: .rect(cornerRadius: LeapStyle.tileRadius))
                    .leapGlassID("battery", in: glassNamespace)

                // 哨兵进了控制栏（栏内 toggle），这一格固定回空调卡，不再二选一。
                climateTile
                    .leapGlass(.regular, in: .rect(cornerRadius: LeapStyle.tileRadius))
                    .leapGlassID("climate", in: glassNamespace)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var batteryTile: some View {
        VStack(alignment: .leading, spacing: 8) {
            // 只有一行标题也要垫到 34：对面那行有个电源按钮撑着，见 ``tileHeaderHeight``。
            CardLabel(text:chargeLabel)
                .frame(minHeight: Self.tileHeaderHeight, alignment: .leading)
            // 无障碍字号下「76 %」和「312 km」并排放不下，续航会在数字和单位之间断行，
            // 变成「312」一行「km」一行。到那个字号就把续航挪到下面单独一行。
            //
            // 撑开中间这段而不是在末行前塞 Spacer：塞 Spacer 会连带多出两段 8 的行距，
            // 纯电车这张卡本来就刚好排满，多出来的间距会把电量条顶下去。
            socAndRange
                .frame(maxHeight: .infinity, alignment: .top)
            // 车端没报上限就不画那道刻度。原来这里回退到设置页滑杆的本地草稿值
            // （初值写死 90），于是在 90% 处画出一道车上根本没设过的刻度——同一台车
            // 充电页那行写的是 `--`，两处对不上。数字口径的车本来就不把上限当信号报，
            // 读不到是常态，不是异常。
            let battery = BatteryBar(
                soc: state?.soc ?? 0,
                limit: state?.chargeLimit,
                charging: state?.isCharging ?? false
            )
            // 增程车才有第二条。纯电车这一项恒缺，不会凭空多出一条空条。
            //
            // 两条一模一样的条并排着，看不出哪条是什么，只像同一个进度条画了两遍。
            // 各自左边给一个图标，一眼就分得开——纯电车只有一条，不需要这个区分，
            // 加了图标反而多一层缩进。
            if let fuel = state?.gasolinePercent {
                // 增程车两条并排，都改细到 4，比纯电单条的 6 清爽；电量条这里也重建成 4。
                let thinBattery = BatteryBar(
                    soc: state?.soc ?? 0,
                    limit: state?.chargeLimit,
                    charging: state?.isCharging ?? false,
                    height: 4
                )
                VStack(spacing: 5) {
                    labeledBar("bolt.fill", thinBattery)
                    labeledBar("fuelpump.fill", FuelBar(percent: fuel, height: 4))
                }
            } else {
                // 单条只有 10 高，垫到和空调卡「空调设置」那行一样并居中，两张卡的末行才共用一条底线。
                battery
                    .frame(minHeight: Self.tileFooterHeight)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(.rect)
    }

    /// 一条能量条加左边一个小图标。图标固定宽度，两条的起点才对得齐。
    private func labeledBar(_ systemImage: String, _ bar: some View) -> some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(size: 9))
                .foregroundStyle(.tertiary)
                .frame(width: 10)
            bar
        }
    }

    @ViewBuilder
    private var socAndRange: some View {
        let soc = MetricValue(value: state?.soc.map(String.init) ?? "--", unit: "%", size: 32)
        let range = rangeText.map {
            Text($0).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        // 增程那行「电 312 · 油 380 km」比纯电的「312 km」长一倍，
        // 和「76 %」并排就放不下了（实测被截成「油 380…」）。
        // 和无障碍字号一个办法：放不下就自己占一行。
        if isAccessibilitySize || state?.hasFuel == true {
            VStack(alignment: .leading, spacing: 2) { soc; range }
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 6) { soc; range }
        }
    }

    /// 续航那行。增程车把电和油分开写——官方也是分两个数，不给总续航。
    private var rangeText: String? {
        guard let state else { return nil }
        if state.hasFuel, let energy = state.energyRange, let fuel = state.gasolineRange {
            return "电 \(energy) · 油 \(fuel) km"
        }
        return state.expectedMileage.map { "\($0) km" }
    }

    private var chargeLabel: String {
        guard let state else { return "电量" }
        switch state.chargeState {
        case 1: return state.isFastCharging ? "充电中 · 直流快充" : "充电中"
        case 2: return "充电完成"
        case 3: return "充电故障"
        case 4: return "预约充电等待"
        case 6: return "充电暂停"
        // 不充电是常态，标题里天天挂着「未充电」等于每天报告一件没发生的事。
        // 有事才说，没事就只写「电量」。
        default: return "电量"
        }
    }

    /// 空调那行小字。读到哪项写哪项，一项都读不到就说清楚是没上报，不拿草稿凑数。
    private var climateDetail: String {
        var parts: [String] = []
        if let setting = state?.acSetting { parts.append("设定 \(setting) °C") }
        if let fan = state?.acFanLevel, fan > 0 { parts.append("\(fan) 档") }
        return parts.isEmpty ? "设定值未上报" : parts.joined(separator: " · ")
    }

    /// 大数字显示哪个温度。车内读不到就退车外——车外是**另一个真实的值**，
    /// 不是编出来的默认值，所以这不算「回退成假数据」；但标题必须跟着改口，
    /// 见 ``temperatureLabel``，绝不能让车外温度冒充车内温度。
    ///
    /// T03 实测（2026-08-10）整张表里没有 `indoorTemp`，只有 `outdoorTemp`——
    /// 这台车不上报车内温度，不是没读到。
    private var displayedTemp: Double? { state?.indoorTemp ?? state?.outdoorTemp }

    /// 空调卡的标题。
    ///
    /// 显示的是车外温度时，标题**必须**说车外，哪怕空调正开着——原来这里空调一开
    /// 就写「空调运行中」，那大数字是车内还是车外就没地方交代了。空调开没开
    /// 由下面那行小字（`climateDetail`，开着时是蓝色的「设定 x °C · x 档」）负责说。
    private var temperatureLabel: String {
        if state?.indoorTemp == nil, state?.outdoorTemp != nil { return "车外温度" }
        return store.climateOn ? "空调运行中" : "车内温度"
    }

    private var climateTile: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                CardLabel(text: temperatureLabel)
                    .lineLimit(1)
                Spacer(minLength: 0)
                // 开关，不是动作按钮：图标两态都是风扇，靠颜色和转不转表示"现在开着没有"。
                // 原来开着显示电源键、关着显示风扇，图标画的是"点下去会发生什么"，
                // 于是关着的时候是个蓝色风扇——看着比开着还像在吹。
                Button {
                    store.applyClimate(on: !store.climateOn)
                } label: {
                    FanGlyph(spinning: store.climateOn)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(store.climateOn ? Color.white : LeapStyle.mutedFill)
                        .frame(width: 34, height: 34)
                        .background {
                            Circle().fill(store.climateOn
                                          ? AnyShapeStyle(LeapStyle.cool)
                                          : AnyShapeStyle(.quaternary))
                        }
                }
                .leapGlass(
                    store.climateOn
                        ? .regular.tint(LeapStyle.cool.opacity(0.28)).interactive()
                        : .regular.interactive(),
                    in: .circle
                )
                .buttonStyle(.plain)
                .disabled(store.isSendingCommand)
                .accessibilityLabel(store.climateOn ? "关闭空调" : "开启空调")
                .sensoryFeedback(.impact(weight: .light), trigger: store.climateOn)
            }
            // 这行的高度本来就是那个 34 的按钮撑出来的，显式写上只是为了让电量卡照着垫平，
            // 见 ``tileHeaderHeight``。
            .frame(minHeight: Self.tileHeaderHeight)
            // 单位写「°C」而不是裸「°」：MetricValue 是按基线对齐的，
            // 而「°」这个字形本身就画在自己那一行的顶上，缩小后放到大数字的基线上
            // 会掉到数字的下半截去，和旁边电量卡的「%」明显对不齐。
            // 加个 C 就是个正常字母，基线对齐后位置才对。
            // 全 App 只有空调页那个大转盘用裸「°」——那里是手动定位的，位置本来就对。
            // 大数字始终是车里实际多少度。空调开不开都是同一件事，
            // 数字在「实测」和「设定」之间跳来跳去，看的人根本分不清眼前这个是哪个。
            // 设定温度和风量放到下面那行，本来就是一组。
            NavigationLink(value: HomeRoute.climate) {
                VStack(alignment: .leading, spacing: 8) {
                    // 大数字贴标题行、「空调设置」贴卡底，和电量卡分法一致：增程车的电量卡
                    // 比这张高，中间那段空白必须让给中间，两张卡的末行才共用一条底线。
                    MetricValue(
                        value: displayedTemp.map(LeapFormat.temperature) ?? "--",
                        unit: "°C",
                        size: 32
                    )
                    .frame(maxHeight: .infinity, alignment: .top)
                    HStack(spacing: 4) {
                        Text(store.climateOn ? climateDetail : "空调设置")
                            .font(.caption)
                            .foregroundStyle(store.climateOn ? LeapStyle.cool : Color.secondary)
                            .lineLimit(2)
                            .minimumScaleFactor(0.85)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.tertiary)
                    }
                    .frame(minHeight: Self.tileFooterHeight)
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(.rect)
        // 吹出来的风。挂在 background 上而不是 overlay：粒子要在温度数字后面飘，
        // 盖在字上会让本来就小的数字更难认。关着时整个不渲染——`TimelineView` 一挂上
        // 就是每帧唤醒，空调没开还转着纯属白烧电。
        .background {
            if store.climateOn {
                AirflowParticles()
                    .clipShape(.rect(cornerRadius: LeapStyle.tileRadius))
                    .allowsHitTesting(false)
            }
        }
    }

    // MARK: - 状态条

    /// 车门、车窗、胎压、里程压成一行四列。
    /// 原本这些占三张卡，首页要一屏放下就没有那个预算了。
    private var statusStrip: some View {
        GlassCard(radius: LeapStyle.tileRadius) {
            HStack(spacing: 0) {
                statusColumn(
                    title: "车门",
                    value: state?.anyDoorOpen == true ? "未关" : "已关",
                    systemImage: "car.top.door.front.left.and.front.right.open",
                    alert: state?.anyDoorOpen == true
                )
                columnDivider
                // 控不了车窗的车（部分 T03 没有电动升降窗）这一格退成纯状态显示，
                // 和左边「车门」那格一样不可点——开合状态位这些车照样报，看得到开没开，
                // 只是点进去也没有能下发的档位。判据见 `VehicleState.windowsRemoteSupported`。
                if store.windowsControllable {
                    Button { showWindows = true } label: {
                        statusColumn(
                            title: "车窗",
                            value: windowSummary,
                            systemImage: "car.window.right",
                            alert: false,
                            chevron: true
                        )
                    }
                    .buttonStyle(.plain)
                } else {
                    statusColumn(
                        title: "车窗",
                        value: windowSummary,
                        systemImage: "car.window.right",
                        alert: false
                    )
                }
                columnDivider
                Button { showTires = true } label: {
                    statusColumn(
                        title: "胎压",
                        value: tireSummary,
                        systemImage: "gauge.with.dots.needle.bottom.50percent",
                        alert: state?.hasTireWarning == true,
                        chevron: true
                    )
                }
                .buttonStyle(.plain)
                columnDivider
                NavigationLink(value: HomeRoute.trips) {
                    statusColumn(
                        title: "行程",
                        value: state?.totalMileage.map { "\($0) km" } ?? "--",
                        systemImage: "road.lanes",
                        alert: false,
                        chevron: true
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var columnDivider: some View {
        Rectangle()
            .fill(.quaternary)
            .frame(width: 1, height: 30)
    }

    /// 内容末尾的一行隐私说明。
    private var privacyNote: some View {
        Label("我们不会记录和上传零跑官方服务的会话信息，控车信息等其他信息。", systemImage: "lock.shield")
            .font(.caption2)
            .foregroundStyle(.tertiary)
            .labelStyle(.titleAndIcon)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, 2)
            .accessibilityElement(children: .combine)
    }

    private func statusColumn(
        title: String,
        value: String,
        systemImage: String,
        alert: Bool,
        chevron: Bool = false
    ) -> some View {
        VStack(spacing: 6) {
            // 四个符号的字形高矮不一（road.lanes 是扁的，车门那个带开门角要高出好几个点），
            // 高度交给字形自己定，下面的值和标题就跟着各差几个点，四列横着看全是错的。
            // 钉死这一行的高度，符号在里头居中，值和标题才从同一条线往下排。
            Image(systemName: systemImage)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(alert ? AnyShapeStyle(LeapStyle.caution) : AnyShapeStyle(.secondary))
                .frame(height: 18)
            // 四格里只有车窗和胎压点得进去，可它们和车门、里程长得一模一样，
            // 唯一的区别是一个 8pt 的三级色箭头，等于没有。
            // 给能点的那两格套个胶囊底，箭头也提到二级色——一眼就能看出哪两格是门。
            HStack(spacing: 3) {
                Text(value)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(alert ? AnyShapeStyle(LeapStyle.caution) : AnyShapeStyle(.primary))
                if chevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.75)
            .padding(.horizontal, chevron ? 9 : 0)
            // 纵向留白四格一律给，不然有胶囊的两格会比另外两格高出一截，
            // 底下那行标题就对不齐了。
            .padding(.vertical, 4)
            .background {
                if chevron {
                    Capsule().fill(.primary.opacity(0.1))
                }
            }
            Text(title)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
        // 一格三段（图标／值／标题）会被 VoiceOver 拆成三条分开念，
        // 而且顺序是「已关、车窗」这种倒的。合成一条，标题当 label、值当 value。
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(alert ? "\(value)，异常" : value)
        .accessibilityAddTraits(chevron ? .isButton : [])
    }

    private var windowSummary: String {
        guard let state, let open = state.anyWindowOpen else { return "--" }
        // 有开度就说得具体些：四扇里开得最大的那个概括这一格。
        if let openness = state.maxWindowOpenness, openness > 0 {
            return WindowPosition.describe(openness)
        }
        // 只有开合状态位的车（C11 增程版就是）只能说到这儿——
        // 开了多少车根本没报，编一个百分比出来就是撒谎。
        return open ? "已开" : "已关"
    }

    private var tireSummary: String {
        guard let state, state.hasTireData else { return "--" }
        if state.hasTireWarning { return "异常" }
        return "正常"
    }

    // MARK: - 位置

    private var locationCard: some View {
        NavigationLink(value: HomeRoute.location) {
            VStack(spacing: 0) {
                LocationThumbnail(coordinate: store.coordinate)
                    .frame(height: 132)

                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        CardLabel(text: "车辆位置")
                        Text(locationSummary)
                            .font(.subheadline.weight(.medium))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect(cornerRadius: LeapStyle.tileRadius))
        }
        .buttonStyle(.plain)
        .leapGlass(.regular.interactive(), in: .rect(cornerRadius: LeapStyle.tileRadius))
        .clipShape(.rect(cornerRadius: LeapStyle.tileRadius))
    }

    private var locationSummary: String {
        guard let state else { return "读取中" }
        guard state.privacyGPSAllowed else { return "隐私模式已开启" }
        guard store.coordinate != nil else { return "暂无定位" }
        return store.locationName ?? "正在解析位置"
    }

}

// MARK: - 车辆主视觉

private struct VehicleHero<Badge: View>: View {
    @Environment(VehicleStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme
    /// 车图跟着屏幕高度走，把上下多出来的空间吃掉。
    ///
    /// 原来车图是写死的 108，剩下的高度全被上下两个 Spacer 均分——
    /// 在 6.9 吋上就是车的上面空一块、下面空一块，各一百多点，
    /// 上半屏空荡荡，下半屏卡片挤成一团。让主视觉长大去占那块地方，
    /// 空白就不再是"没排满"，而是主视觉自己的呼吸。
    var size: CGFloat
    var badges: Badge

    /// 车图画布高度，相对 ``size`` 的倍数。
    ///
    /// 手机竖屏维持 1.8：官方图层是 1125×525（2.14:1），在 6.3 吋上内容区 370pt 宽，
    /// 铺满需要 173pt 高，1.35 那版只给到 142pt，图被卡到 305pt 宽、两侧各空 32pt。
    /// 1.8 放它铺满整行，同时给画布更方的车型留上限。
    ///
    /// **展开态传 1.05。** 那里车图在左栏里、宽度才是瓶颈，1.8 会在车上下各留近百点
    /// 空白（图只占中间一条），把状态卡整个推出首屏。收到 1.05 是下限——再小，
    /// `heroFeather` 从 80% 起的那道底部羽化就会啃到车轮。
    var canvasRatio: CGFloat = 1.8

    /// 车身的额外视觉放大。不改布局，只放大绘制（向两侧轻微出血）。
    ///
    /// 展开态用 1.08：左栏宽 230 出头，车宽正好顶着栏宽，再靠这一档把它撑到接近
    /// 「车占主视觉」的量感，同时 8% 的出血落在 16pt 页边距与 18pt 栏距里，不会压到按钮。
    var carBoost: CGFloat = 1

    /// 默认就以 3D 车模示人，手指可以直接转着看。
    ///
    /// 只在展开态打开。那里车是一整块舞台的主角，屏幕又横又大，静态 2D 图
    /// 撑不起「这是你的车」的感觉；手指按住左右拖能转着看车头/车侧/车尾，
    /// 是这一屏最该有的交互。竖屏不动——那里 2D 图跟状态卡绑在一起，
    /// 起 3D 会拖慢首屏，也抢走上下滑动的纵向手势。
    ///
    /// 3D 资源没下全（`store.carModelRoot == nil`）或 WebGL 起不来时自动退回 2D。
    var prefers3D = false

    /// 3D 相机距离。竖屏 13（渲染器默认 20 太远、车显得小），展开态传 13。
    /// 画布只有 250~280pt 宽，车转 90° 时车身长度的投影会超出画布，
    /// WebView 直接把车头切掉——录屏里那道竖直切线就是它。半径越大车越小、余量越多。
    var threeDRadius: Double = 11

    /// 3D 画布的视觉放大。
    ///
    /// **3.62 起竖屏单独给 1.0。** 3D 画布宽就是列宽（竖屏只有 271pt，
    /// 已经让掉 72pt 给右缘侧栏），1.22 硬放大后两侧各溢出 30pt；
    /// 而 `heroFeather` 的 mask 按视图 bounds 裁，溢出那截直接被切掉——
    /// 实机看到「车头（左前保险杠）齐刷刷少一块」就是这道 mask 切的，不是模型出界。
    /// 展开态舞台宽 310 上下，1.22 只溢出 34pt 但画布本身留白够，仍保留原档。
    var threeDScale: CGFloat = 1.22

    /// 没有 3D 模型时，2D 车图也接一个「转台」手势（只展开态）。
    ///
    /// C10、S01 这些车型在 `carpicture/3d/key` 里 `modelType != 3`，官方只给分层贴图，
    /// 没有可转的模型。展开态那么大一块舞台，车钉死在一个角度实在憋屈，
    /// 就用透视旋转做个近似：手指左右拖，车绕竖直轴转 ±26°，配合极轻的位移和明暗，
    /// 看起来像在转台上被拨了一下。有真 3D 时这条路不生效（由渲染器接管）。
    var spinnable = false

    /// 2D 车图的转角（度）。松手停住，不回正——用户拨到侧面就是想看侧面。
    @State private var spinAngle: Double = 0
    @State private var spinBase: Double = 0
    /// 转台触感的刻度：每转 7° 震一下，和 3D 那条手势的手感对齐。
    @State private var spinHapticStep = 0

    /// 3D **首帧渲染完、背景也抠干净了**没有。
    ///
    /// 注意不是「首帧一出来就算」：渲染器建好场景后还要跑一次
    /// `blendIntoBackground` 把自带的雪地和底色清掉，那之前画布是不透明的。
    /// 在那时报就绪，图层一亮出来就是白闪一下（渲染器那边已经改成等融合完成）。
    @State private var is3DReady = false
    /// 3D 渲不出来（车型资源不全、WebGL 挂了）就别再试，安心用 2D。
    @State private var is3DFailed = false
    /// 3D 迟迟不就绪时，2D 占位照片最多等多久再上台。
    @State private var placeholderDue = false
    /// 照片已经上过台就锁住。中途「确认是 3D 车了」不能把它抽走——
    /// 那会变成「照片闪一下消失，再干等模型」，比原来的闪还难看。
    @State private var placeholderLatched = false
    /// 3D 目录在、却一直不出首帧时的强上开关。渲染器自己的超时是 10~15 秒，
    /// 不能让人对着空画布等那么久。
    @State private var placeholderForced = false
    /// 入场动画是否已经播过。就绪是异步来的，`onChange` 可能连响几次。
    @State private var entrancePlayed = false

    /// 车是否已驶入画面。冷启动和「展开折叠屏」各播一次：车从画布右缘驶入、
    /// 轻微过冲刹停——正好落进原地等着的那两坨落影里（影子不跟车走，见 heroGlow）。
    @State private var heroArrived = false
    @Environment(\.horizontalSizeClass) private var hSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 入场弹簧：0.65 秒里带一点过冲，是「刹停」的手感，不是匀速滑轨。
    private static var entranceSpring: Animation {
        .spring(response: 0.65, dampingFraction: 0.72)
    }
    /// 入场起点：画布外右侧。900pt 保证从 375pt 的小屏到 650pt 的 Duo 内屏，
    /// 起始都完全在场外（小屏上多滑的距离换来的是更快的表观车速，方向一致）。
    private static var entranceDistance: CGFloat { 900 }

    /// 开着的门/窗/尾门——也是「值得切 3D」的判据。
    ///
    /// 3D 车模这一页的默认形态是 **2D 车图**（省电、起得快、按车况换图层）。
    /// 全部关着时 2D 已经把状态说清楚；有门窗没关才切 3D——开门动画比换图层直观，
    /// 相机还会转过去对着开着的那个（`CarModel3DView.focusPart`）。
    /// 优先级按「最想知道的」排：主驾门最先，然后副驾、后排、尾门，最后车窗。
    private var openFocusPart: String? {
        guard let state = store.state else { return nil }
        if state.bool(.driverDoor) == true { return "LeftFront_Door" }
        if state.bool(.passengerDoor) == true { return "RightFront_Door" }
        if state.bool(.leftRearDoor) == true { return "LeftRear_Door" }
        if state.bool(.rightRearDoor) == true { return "RightRear_Door" }
        if state.trunkOpen == true { return "Trunk" }
        if (state.leftFrontWindow ?? 0) > 0 { return "LeftFront_Window" }
        if (state.rightFrontWindow ?? 0) > 0 { return "RightFront_Window" }
        if (state.leftRearWindow ?? 0) > 0 { return "LeftRear_Window" }
        if (state.rightRearWindow ?? 0) > 0 { return "RightRear_Window" }
        return nil
    }

    /// 有门窗开着才亮 3D；全关着回到 2D。3D 没就绪/渲不出来时永远 2D。
    private var shows3D: Bool { prefers3D || openFocusPart != nil }

    /// 这台车到底走不走 3D。三态，不是 `Bool`——**「还不知道」和「不是」必须分开**。
    ///
    /// `prefers3D` 只是「这个布局想要 3D」；C10 那类只有分层贴图的车型没有可转的模型，
    /// 它们不该跟着一起等。判据是 `carModel.has3DPackages`，正常情况下由
    /// `CarModelCache` 在 `VehicleStore.init` 里同步补上，首页首帧就知道。
    /// 但缓存可能是空的（刚装完、换了账号、Caches 被系统清了），这时是「不知道」：
    /// 先按会等处理，等接口回来再分——按「不是 3D」处理的话，又会先亮一下照片。
    private enum ModelKind { case none, unknown, threeD }

    private var modelKind: ModelKind {
        guard prefers3D, !is3DFailed else { return .none }
        if is3DReady { return .threeD }
        guard let model = store.carModel else { return .unknown }
        return model.has3DPackages ? .threeD : .none
    }

    /// 2D 占位要不要亮。
    ///
    /// **3D 车在开幕那一刻不摆照片。** 原来是「照片先上台，模型好了再换掉」，
    /// 两次冷启动都是先闪一张实车照片再出来模型——两层完全是两种画风，
    /// 换的那一下就是用户说的「闪一下」。现在舞台先空着（光池和落影还在，
    /// 不显得空），3D 一到直接驶入。
    ///
    /// 兜底分两档，都是为了「别让首页空着」：
    /// - 2.5 秒还没拿到模型目录（网络慢、首次安装要解包）→ `placeholderDue` 放照片；
    /// - 目录拿到了、WebView 却一直不出首帧（渲染器挂了但它自己的超时要 10~15 秒）
    ///   → 再等 3.5 秒 `placeholderForced` 强上照片。
    private var showsPlaceholder: Bool {
        // 3D 好了就让位，不管照片之前亮没亮过。
        if is3DReady { return false }
        if placeholderLatched { return true }
        switch modelKind {
        case .none:
            // 2D 车型 / 3D 挂了：照片就是主画面，立刻亮。
            return true
        case .unknown:
            // 还没认出车型：先别亮。接口回来最多一两秒——是 3D 车就继续等模型，
            // 是 2D 车切换成 `.none` 照片马上上台。真等不到就看兜底计时。
            return placeholderDue
        case .threeD:
            // 目录在、加载中：这个节骨眼上亮照片，等模型来了又是一次「一亮一灭」。
            if store.carModelRoot != nil, !placeholderForced { return false }
            return placeholderDue || placeholderForced
        }
    }

    /// 第一位能上台的车出现了没有。入场动画等它，免得对着空画布先演一遍驶入。
    private var entranceReady: Bool { is3DReady || showsPlaceholder }

    /// 第一档兜底：还没拿到模型目录时的等待。
    private static var placeholderGraceMs: Int { 2500 }

    /// 第二档兜底：目录在、却一直不出首帧时的追加等待。
    private static var placeholderHardGraceMs: Int { 3500 }

    /// 要不要在实车图上画充电线：枪插着就画——充电中、充完没拔、预约等待都是。
    /// 判据兜底用 `isCharging`：充电中枪必然插着，即使这台车不报枪连接位。
    /// 只对实车图分支生效（分图层插画有自己的充电图层，3D 有自己的充电口）。
    private var showsChargeCable: Bool {
        guard let state = store.state else { return false }
        return state.chargeGunConnected == true || state.isCharging
    }

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                // 三层回退：2D 车图是默认形态，门窗开着时叠上 3D（渲不出来就退回 2D），
                // 两者都没有才是剪影。
                if let root = store.carModelRoot, let param = store.carModel?.modelParam, !is3DFailed {
                    CarModel3DView(
                        root: root, param: param, assetAlias: store.carAssetAlias, state: store.state,
                        cameraRadius: threeDRadius,
                        focusPart: openFocusPart,
                        onReady: { withAnimation(.easeOut(duration: 0.35)) { is3DReady = true } },
                        onFailure: { is3DFailed = true; is3DReady = false },
                        // 3D 车的桌面卡片车图只能从这里来，包里没有 2D 图层可叠。
                        onSnapshot: { store.adoptRenderedCarImage($0) }
                    )
                    // 资源目录一换（换车、换账号）就整个重建 WebView：
                    // scheme handler 的 root 只在 makeUIView 时捕获一次，
                    // 不重建的话它会一直从旧车的目录里取文件。
                    .id(root)
                    // 画布比 2D 图那套高出一截，给 3D 的取景余量留位置。
                    // 车本身的大小靠 `radius`（相机距离）调，不靠撑画布。
                    //
                    // 1.35 不够：模型转到某些角度（车头朝下那侧）下沿会顶出画布被切掉。
                    // 多出来的高度是从上下两个 Spacer 里拿的，卡片位置不受影响。
                    .frame(height: size * (prefers3D ? 1.95 : 1.62))
                    // H5 是按「整页取景」渲的，车四周留了一圈空白——画布本身不能缩小
                    // （WebGL 会按新尺寸重排，车反而更小），所以把画布整体放大一点，
                    // 多出来的部分被卡片裁掉。1.16 是量出来的：再大车头会顶到卡片上沿。
                    .scaleEffect(prefers3D ? threeDScale : 1.16)
                    .opacity(shows3D && is3DReady ? 1 : 0)
                    // 官方渲染器按「深色爱车页」调的光，转到背光面就黑成一团轮廓。
                    // 这里不做材质替换（会破坏车漆），只整体抬 9/255，把暗部细节找回来。
                    .brightness(prefers3D ? 0.035 : 0)
                    // 2D 形态下这层在底下藏着但还活着：不关手势的话，
                    // 手指划过 2D 车图会转那台看不见的 3D，等真切过去时角度已经飞了。
                    .allowsHitTesting(shows3D)
                    // 回调丢失的兜底在 CarModel3DView 里：从 newInit 真正调下去才计时。
                    // 原来这里从视图创建起算 8 秒，在设置页里刚打开开关时首页被盖着、
                    // 布局没跑，模型还没开始起就被判成失败了。
                }
                // 占位一直垫在底下：3D 渲不出来时（车型没适配、WebGL 挂了）
                // 它就是最终画面，而不是留一块空白。门窗开着且 3D 就绪时才让位。
                staticVehicle
                    .opacity(showsPlaceholder ? 1 : 0)
                    // 2D 车型的「转台」：绕竖直轴透视旋转。0.62 的透视值让远端
                    // 收得明显一点，像真的转过去，而不是整张图被压扁。
                    .rotation3DEffect(
                        .degrees(spinAngle),
                        axis: (x: 0, y: 1, z: 0),
                        anchor: .center,
                        perspective: 0.62
                    )
                    // 转到侧面时整辆车会略暗一点（背光面转过来），极轻，只为去掉「纸片」感。
                    .brightness(abs(spinAngle) / 26 * 0.035)
                    // 转角带来的横向位移：车头转向哪边，车就跟着往那边偏一点点。
                    .offset(x: CGFloat(sin(spinAngle * .pi / 180)) * size * 0.10)
                    .gesture(heroSpin, including: spinEnabled ? .all : .none)
                    // 视觉放大放在整块 2D 车图上（含充电线、含实车图/分层图/剪影三条分支）：
                    // 展开态左栏宽度就是车的上限，靠这一档把量感撑起来，且三条回退分支
                    // 大小一致，开门切图层时不会突然胀一圈。
                    .scaleEffect(carBoost)
            }
            // 门窗一开一关在 2D/3D 之间切换：两层交叉淡入淡出，
            // 别让哪一帧两层都半透明叠出「两辆车」。
            .animation(.smooth(duration: 0.45), value: shows3D)
            // 就绪那一下的交接：0.3 秒，比原来的 0.35 略快一点——
            // 空舞台上要的是「车到位」，不是「一层图淡进来」。
            .animation(.easeOut(duration: 0.30), value: is3DReady)
            // 驶入动画挂在 offset 上：offset 不改布局 frame，heroFeather 的 mask
            // 仍按原 bounds 裁剪——场外那部分天然被裁掉，车是「从画布右缘探进
            // 来」，不是整辆悬在页面外等出发。
            .offset(x: heroArrived ? 0 : Self.entranceDistance)
            // 3D 形态下的旋转手势由渲染器（Three.js 的 OrbitControls）自己接管，
            // 这里**不能**再叠一层 DragGesture——会把它的拖转吞掉，车就只剩平移。
            // 速度线挂在 overlay 上、不随 offset 走：车驶入时它们在画布右缘陪跑，
            // 车到位后原地渐隐、向右飘出——像被甩在车后。
            .overlay(alignment: .trailing) { speedLines }
            // 车直接站在画布上：没有卡片、没有描边。
            // 但**光有背景还不够**——3D 画布和 2D 图层都是矩形，边缘被硬切，
            // 叠在纯黑上就是一张「贴上去的图」。所以上下各羽化一段，让矩形边界消失，
            // 车底部化进落影里，看起来像站在那儿，而不是浮在那儿。
            .mask(heroFeather)
            .background { heroGlow }
            // 纯装饰。锁车状态由下面那排徽章负责播报，这里再念一遍「汽车」是噪音。
            .accessibilityHidden(true)
            // 3D 资源被撤走或换成另一台车的目录时必须把就绪/失败位清掉：
            // 撤走后 is3DReady 还是 true 的话，占位那层会一直保持全透明——
            // 剪影明明在层里却什么都看不见；换目录后 WebView 已按 .id(root)
            // 重建，旧的就绪位不清则新模型加载期间盖着一块空画布。
            .onChange(of: store.carModelRoot) { _, _ in
                is3DReady = false
                is3DFailed = false
            }
            // 开屏：每次冷启动播一次。纯视觉，0.65 秒，不挡任何交互。
            //
            // **等第一位能上台的车。** 3D 车开幕时舞台是空的（见 `showsPlaceholder`），
            // 车驶入必须等模型真的出来，否则 0.65 秒的驶入演给一块空画布看，
            // 车是「突然出现」而不是「开进来」的。
            .onAppear {
                if reduceMotion {
                    // 关动效时没有驶入，只有「在场」一个状态。
                    heroArrived = true
                    entrancePlayed = true
                    placeholderLatched = showsPlaceholder
                } else if entranceReady {
                    playEntrance()
                } else {
                    placeholderLatched = showsPlaceholder
                }
            }
            .onChange(of: entranceReady) { _, ready in
                guard ready else { return }
                playEntrance()
            }
            // 照片一旦上台就锁住，之后「确认是 3D 车」也不能把它撤走。
            .onChange(of: showsPlaceholder) { _, shown in
                if shown { placeholderLatched = true }
            }
            // 兜底：3D 一直不来就把照片亮出来，别让首页空着。
            // 2D 车型这条计时器空转，`showsPlaceholder` 那边本来就直接返回 true。
            .task {
                try? await Task.sleep(for: .milliseconds(Self.placeholderGraceMs))
                guard !is3DReady else { return }
                placeholderDue = true
                // 目录已经有了、却迟迟不出首帧（渲染器那边卡住）：再等一档就强上照片。
                try? await Task.sleep(for: .milliseconds(Self.placeholderHardGraceMs))
                guard !is3DReady else { return }
                placeholderForced = true
            }
            .onChange(of: hSizeClass) { old, new in
                // 小屏 → 大屏（展开）：车重新驶入一次——展开是「换了一块画布」，
                // 让主视觉重新登场，而不是把小屏的构图生硬拉宽。
                // 合上（regular→compact）不处理：系统自己的收合过渡已经够忙，
                // 再叠一段滑出只会乱。
                guard old == .compact, new == .regular, !reduceMotion else { return }
                // 先瞬移回场外再驶入。**不能同一渲染周期里连设两次**：
                // SwiftUI 会把中间的 false 合并掉，车根本回不去——必须跨一帧。
                heroArrived = false
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(60))
                    withAnimation(Self.entranceSpring) { heroArrived = true }
                }
            }

            badges
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 2)
        .padding(.bottom, 2)
    }

    /// 车驶入。只播一次：就绪是异步来的，`onChange` 可能连响几次。
    private func playEntrance() {
        guard !entrancePlayed else { return }
        entrancePlayed = true
        withAnimation(Self.entranceSpring) { heroArrived = true }
    }

    /// 2D 转台手势。横向位移每 6pt 转 1°，夹在 ±26°：
    /// 再大就开始露馅——分层贴图是按固定视角画的，转到 ±30° 以上车身比例会明显走样。
    /// 明显是竖着划的（纵向位移大于横向）就不接管，把手势让回给页面滚动。
    private var heroSpin: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                guard abs(value.translation.width) >= abs(value.translation.height) else { return }
                let delta = Double(value.translation.width) / 6
                spinAngle = min(26, max(-26, spinBase + delta))
                let step = Int(spinAngle / 7)
                if step != spinHapticStep {
                    spinHapticStep = step
                    ControlHaptic.light()
                }
            }
            .onEnded { _ in
                spinBase = spinAngle
            }
    }

    /// 转台只在不走真 3D 的时候接：真 3D 有自己的 OrbitControls，
    /// 两条手势叠在一起会互相抢。判据看**有没有 3D 资源**而不是「3D 好了没」——
    /// 否则资源正在加载的那半秒里，2D 图被拨歪了，3D 一出来又回正，像闪了一下。
    private var spinEnabled: Bool {
        guard spinnable else { return false }
        return store.carModelRoot == nil || store.carModel?.modelParam == nil || is3DFailed
    }

    /// 车到位前，画布右缘陪跑的三条速度线。全部中性色：纯动效，不带任何状态语义。
    private var speedLines: some View {
        VStack(alignment: .trailing, spacing: 12) {
            ForEach(0..<3, id: \.self) { row in
                Capsule()
                    .fill(LeapStyle.secondaryLabel.opacity(0.30 - Double(row) * 0.08))
                    .frame(width: CGFloat(46 - row * 13), height: 3)
            }
        }
        .padding(.trailing, 8)
        .opacity(heroArrived ? 0 : 1)
        .offset(x: heroArrived ? 60 : 0)
        .animation(.smooth(duration: 0.35), value: heroArrived)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 车模的上下羽化。
    ///
    /// 顶部 6%：3D 画布被放大 1.16 倍之后，上沿是被硬切掉的，不羽化就会露出一条直线。
    /// 底部从 **92%** 开始化开（3.52 从 80% 提上来）：实车图里的两块轮下阴影已经清掉，
    /// 80% 的起点会把车轮下沿一起啃掉，车看起来像悬浮。现在只软化最底那 8%，
    /// 3D 放大 1.16 后车轮落在 0.75~0.88，正好在起点之上。
    private var heroFeather: some View {
        // 展开态 3D 常显：画布比 2D 那套高，车轮落在 0.8~0.9，底部起点推到 0.96，
        // 只软化最底 4%。竖屏维持 0.92（2D 图占画布 86%，起点低了会啃轮子）。
        let bottom = prefers3D ? 0.96 : 0.92
        return LinearGradient(
            stops: [
                .init(color: .clear, location: 0),
                .init(color: .white, location: 0.06),
                .init(color: .white, location: bottom),
                .init(color: .clear, location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
    }

    /// 车模的那块「地面」。
    ///
    /// **3.52：从两层椭圆改成一条横向光带。** 原来远影 + 近影两个椭圆，配上实车图
    /// 自带的轮下阴影，截图里就是车轮下各挂一坨灰斑。现在图里的阴影已清掉，
    /// 这里也只剩一条极扁、极淡、模糊开的横向光带——只负责「车落在地上」，
    /// 不再有能被看成污渍的形状。
    ///
    /// 挂在 `.background` 里，不参与布局。
    private var heroGlow: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let height = proxy.size.height
            Ellipse()
                // 2D 车图自带轮下阴影，这里只要一道极淡的雾；
                // 3D 车（`prefers3D`）**完全没有接地影**，车像飘在地平线上，
                // 所以那档给得更实、更宽、位置更低，压在车轮与地面的接触处。
                .fill(Color.black.opacity(prefers3D ? 0.34 : (colorScheme == .dark ? 0.26 : 0.07)))
                .frame(
                    width: width * (prefers3D ? 0.78 : 0.95),
                    height: max(6, height * (prefers3D ? 0.045 : 0.018))
                )
                .blur(radius: max(14, height * (prefers3D ? 0.035 : 0.05)))
                // 接地线在画布 86% 左右（车轮底），光带压在这条线上。
                // 3D 常显时画布更高（`size * 1.95`），车底落到约 0.90。
                .position(x: width / 2, y: height * (prefers3D ? 0.90 : 0.86))
        }
        // 影子原地等车：入场前先淡淡地在，车驶入刹停时它跟着 spring 加深到正常值
        // ——「停进车位」的感觉主要靠这一下。
        .opacity(heroArrived ? 1 : 0.15)
        .allowsHitTesting(false)
    }

    /// 按车况叠出来的官方车图，没有就退回剪影。也充当 3D 加载期间的占位。
    @ViewBuilder
    private var staticVehicle: some View {
        if showsRealCarPhoto, let idle = Self.realCarPhotoIdle, let charging = Self.realCarPhotoCharging {
            // 用户点名要的形态：默认 2D 用**内置实车图**——26 款 C10 曦露紫的官方渲染，
            // 已抠掉背景。官方分层插画再准也是「示意图」的气质，实车图一眼就是「我的车」。
            // 顺带把冷启动体验也修了：不再等图层包下载，资源在包里，首屏就有车。
            //
            // **3.47：两种姿态。** 之前两张状态共用同一张左后 45° 图，用户的原话是
            // 「平时应该是左侧往我这边，充电时应该把充电口往我这边展示」——
            // 于是拆成：
            // - 平时：左前 3/4（`RealCarC10PurpleFront`），车头朝观众左前方，
            //   左侧身朝外、右侧身收进去；
            // - 插枪：左后 3/4（`RealCarC10Purple`），充电口所在的后翼子板转到正面，
            //   充电线就画在这张上。
            // 两张图之间做 0.45s 交叉淡入，看起来像车在原地转了个身。
            ZStack {
                layer(idle)
                    .scaleEffect(Self.idleCarScale)
                    .opacity(showsChargeCable ? 0 : 1)
                layer(charging)
                    .scaleEffect(Self.chargeCarScale)
                    .opacity(showsChargeCable ? 1 : 0)
            }
            // 高度给足（和 3D 画布同一档），而不是让它自适应内容：
            // C10 没有官方 3D 包，ZStack 里常常只有这一层，若高度塌到图本身那么高，
            // `heroFeather` 从 80% 起步的底部羽化就会把车轮吃掉。撑到 1.8 倍后
            // 车落在画布中间一条，和 3D 车一个待遇，羽化区只在真正的空白上。
            //
            // 展开态由 `canvasRatio` 收到 1.05：图宽已经顶着栏宽、图高只有 96pt 上下，
            // 再按 1.8 撑就是纯空白。1.05 是「车底刚好落在羽化起点上方」的下限。
            .frame(maxWidth: .infinity)
            .frame(height: size * canvasRatio)
            .animation(.smooth(duration: 0.45), value: showsChargeCable)
        } else if let composition = store.carComposition {
            // 三段是分开的：充电层夹在车身和充电口盖中间，充电中要逐帧换。
            // 每段都是同一张 1125×525 的画布，按同样规则缩放就自动对齐。
            ZStack {
                layer(composition.base)
                chargeLayer(composition)
                if let top = composition.top { layer(top) }
            }
            .frame(maxWidth: .infinity)
            .frame(maxHeight: size * canvasRatio)
        } else if let carImage = store.carImage {
            // 冷启动缓存的那张，图层还没叠好时先顶上。
            layer(carImage)
                .frame(maxWidth: .infinity)
                .frame(maxHeight: size * canvasRatio)
        } else {
            Image(systemName: "car.side.fill")
                .font(.system(size: size, weight: .thin))
                .foregroundStyle(LeapStyle.vehicleSilhouette)
                .symbolEffect(.bounce, value: store.state?.isLocked)
                // 剪影是纯色字形，没有自己的立体感，得靠投影撑起来。
                // 浅色下要轻得多，否则这辆车像贴在纸上的一张贴纸。
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.4 : 0.14), radius: 22, y: 14)
        }
    }

    /// 默认形态用内置实车图的条件：C10 系（c10 / b11）才有这张资源。
    ///
    /// 门窗有开着的例外：实车图是静态照片，说不出「哪扇门开着」——
    /// 分层图能（它有每扇门的 open/close 图层，3D 也能）。所以门一开就把位置
    /// 让回分层图；实在没有分层图（车型没适配）才继续用实车图。
    private var showsRealCarPhoto: Bool {
        guard CarTypeFamily.matches(store.session.selectedCarType, anyOf: ["c10", "b11"]) else {
            return false
        }
        if openFocusPart != nil, store.carComposition != nil || store.carImage != nil {
            return false
        }
        return true
    }

    /// 平时（未插枪）的左前 3/4 图。
    private static var realCarPhotoIdle: UIImage? { UIImage(named: "RealCarC10PurpleFront") }

    /// 插枪时的左后 3/4 图——充电口在这一侧，线也画在这张上。
    private static var realCarPhotoCharging: UIImage? { UIImage(named: "RealCarC10Purple") }

    /// 两张图的缩放。左前 3/4 的包围盒（950/1100）比左后那张（1094/1100）窄，
    /// 要放大一档才能在同一个画布上看着一样大；再大就比侧后视角还壮了。
    /// 与 `chargeCarScale` 严格对齐车高（像素实测）：两张图原图车身高度都是 436px，
    /// 之前 0.845 让平时态比插枪态高 11.2%，切换姿态时会「胀」一圈。
    /// 宽度差是视角造成的（左前 3/4 的车身横向投影本来就短），不跟着配。
    private static var idleCarScale: CGFloat { 0.76 }
    private static var chargeCarScale: CGFloat { 0.76 }

    /// 官方图层是透明背景的宽幅图（1125×525），车本身只占中间一条。
    /// 按高度约束会缩得很小，所以让它按宽度铺开，和官方 App 一样占满整行。
    /// 图层里自带渲染好的接地阴影，外面再叠 SwiftUI 阴影会沿着不透明像素
    /// 糊出一块灰白方块——所以这里不加任何阴影。
    private func layer(_ image: UIImage) -> some View {
        Image(uiImage: image)
            .resizable()
            .scaledToFit()
    }

    /// 充电层。充电中是 14–18 帧的循环动画（充电线一段段亮起来），
    /// 其余状态是一张静态图（插枪待机 / 已充满）。
    @ViewBuilder
    private func chargeLayer(_ composition: CarLayerComposer.ComposedCar) -> some View {
        if composition.isAnimated {
            let interval = CarLayerComposer.frameInterval
            let frames = composition.chargeFrames
            TimelineView(.periodic(from: .now, by: interval)) { context in
                // 用绝对时间取帧，视图重建（车况刷新）时动画不会跳回第一帧。
                let tick = Int(context.date.timeIntervalSinceReferenceDate / interval)
                layer(frames[((tick % frames.count) + frames.count) % frames.count])
            }
        } else if let single = composition.chargeFrames.first {
            layer(single)
        }
    }
}

// MARK: - 空调开关

/// 空调开关里的风扇。开着就一直转——这张卡上没有别的地方说得出「正在吹」这件事，
/// 大数字写的是车内实测温度，开不开都是同一个数。
private struct FanGlyph: View {
    var spinning: Bool

    var body: some View {
        // 转速慢到能看清扇叶。真风扇当然比这快，但这里是个状态指示不是仪表，
        // 转快了在小圆钮里只剩一团糊。
        if spinning {
            // 用 TimelineView 而不是 `.repeatForever` 的隐式动画：车况每次刷新都会
            // 重建这颗按钮，隐式动画会跟着从 0° 重来，转起来一顿一顿的。
            // 按绝对时间算角度就没有这个问题——重建多少次，算出来都是同一个角度。
            TimelineView(.animation) { context in
                Image(systemName: "fan")
                    .rotationEffect(.degrees(context.date.timeIntervalSinceReferenceDate * 90))
            }
        } else {
            Image(systemName: "fan")
        }
    }
}

/// 空调开着时，从右上角那个开关往卡片左下方飘散的风。
///
/// 用 `Canvas` 画而不是堆一二十个 `View`：这层纯粹是气氛，一次绘制比让布局系统
/// 每帧去算十几个子视图的位置便宜得多。
private struct AirflowParticles: View {
    /// 粒子数。再多就从「有风」变成「下雪」了。
    private static let count = 18
    /// 一颗粒子从冒头到淡尽的秒数。
    private static let lifetime: Double = 3.4

    var body: some View {
        TimelineView(.animation) { context in
            Canvas { ctx, size in
                let time = context.date.timeIntervalSinceReferenceDate
                // 出风口就是右上角那颗开关的圆心：卡片内边距 16/14 加上 34 圆钮的半径 17。
                let origin = CGPoint(x: size.width - 33, y: 31)
                let travel = hypot(size.width, size.height) * 0.95

                for index in 0..<Self.count {
                    // 每颗粒子的相位、角度、大小只跟序号有关，不用 `random()`：
                    // Canvas 每帧都会重算全部粒子，用随机数的话每帧都是重新撒一把点，
                    // 看到的是噪声不是飘动。三个无理数取小数部分，散得够开又完全可复现。
                    let phaseSeed = (Double(index) * 0.618_033_988_7).truncatingRemainder(dividingBy: 1)
                    let angleSeed = (Double(index) * 0.754_877_666_2).truncatingRemainder(dividingBy: 1)
                    let sizeSeed = (Double(index) * 0.414_213_562_4).truncatingRemainder(dividingBy: 1)

                    let phase = (time / Self.lifetime + phaseSeed).truncatingRemainder(dividingBy: 1)
                    // 135° 是屏幕坐标下的左下方（y 轴朝下），±23° 让这股风有点散。
                    let angle = .pi * 0.75 + (angleSeed - 0.5) * 0.8
                    let dx = cos(angle)
                    let dy = sin(angle)
                    // 从圆钮的边缘起步，不是圆心：圆心那一片被按钮自己盖着（粒子画在
                    // 卡片背景上，按钮在内容层），从中心出发的话前半程根本看不见，
                    // 看上去就成了卡片中间凭空冒点，而不是从出风口吹出来。
                    // 走得远近还不一样，否则十八颗粒子会排成一条整齐的直线一起冲出去。
                    let distance = 17 + phase * travel * (0.75 + sizeSeed * 0.5)
                    // 侧向摆一下，风才不像激光。摆动加在垂直于飞行方向上。
                    let sway = sin(phase * .pi * 2.4 + angleSeed * 6.283) * (4 + sizeSeed * 8)
                    let x = origin.x + dx * distance - dy * sway
                    let y = origin.y + dy * distance + dx * sway
                    let radius = 1.3 + sizeSeed * 2.0
                    // 两头淡、中间实，但淡入比淡出快得多：刚出风口就得看得见，
                    // 慢慢浮现的话最亮的一段已经飘到卡片中间了，风就不像从按钮来的。
                    let alpha = min(1, phase * 6) * min(1, (1 - phase) * 2.2) * 0.5

                    ctx.fill(
                        Path(ellipseIn: CGRect(
                            x: x - radius, y: y - radius,
                            width: radius * 2, height: radius * 2
                        )),
                        with: .color(LeapStyle.cool.opacity(alpha))
                    )
                }
            }
        }
    }
}

// MARK: - 电量条

struct BatteryBar: View {
    var soc: Int
    /// 读不到就不画那道刻度。画一个猜出来的位置，等于告诉用户车设的就是那个数。
    var limit: Int?
    var charging: Bool
    /// 条的粗细。增程车电量、油量两条并排，改细一点（4）更清爽；纯电车单条保持 6。
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(.quaternary)

                Capsule()
                    .fill(charging
                          ? AnyShapeStyle(LinearGradient(
                                colors: [LeapStyle.accent, LeapStyle.accent.opacity(0.65)],
                                startPoint: .leading, endPoint: .trailing))
                          : AnyShapeStyle(LeapStyle.accent))
                    .frame(width: proxy.size.width * CGFloat(min(100, max(0, soc))) / 100)
                    .animation(.smooth(duration: 0.6), value: soc)
            }
            // 条自己的高度必须在这里定死。刻度要比条高，从前它和这两个 Capsule 同在
            // 一个 ZStack 里，ZStack 就按最高的那个（height + 4）算尺寸，而底槽和填充
            // 都是柔性的，跟着一起长高——外层那个 `.frame(height:)` 只管得住
            // GeometryReader 自己，管不住溢出来的 ZStack。结果是：报了充电上限的车
            // 电量条被撑成 8，旁边没有刻度的油量条还是 4，看着就成了「电粗油细」，
            // 而两条明明传的是同一个 4。
            .frame(height: height)
            // 充电上限刻度。比条略高一点（上下各多 2）才看得出是刻度而不是填充的一段。
            // 放 overlay 里画：overlay 不参与本体布局，刻度想多高都不会再顶宽条子。
            .overlay(alignment: .leading) {
                if let limit {
                    Capsule()
                        .fill(.primary.opacity(0.55))
                        .frame(width: 2, height: height + 4)
                        .offset(x: proxy.size.width * CGFloat(min(100, max(0, limit))) / 100 - 1)
                }
            }
        }
        .frame(height: height)
        // 纯装饰。电量百分比和充电上限旁边都有文字，这条只是把同一个数画出来，
        // 让 VoiceOver 再念一遍是重复。
        .accessibilityHidden(true)
    }
}

// MARK: - 油量条

/// 增程车的油量。和电量条同宽同高并排叠着，一眼能比出「电还剩多少、油还剩多少」。
struct FuelBar: View {
    var percent: Int
    /// 和电量条一致的粗细。增程车两条并排时传 4，比默认 6 细。
    var height: CGFloat = 6

    /// 官方小组件按 ≤5 / 5–10 / >10 三档换图标来警示低油量，我们改成换颜色。
    ///
    /// 但**油量正常时和电量条同色**：两条颜色一深绿一深橙并排着，卡片会变得很吵，
    /// 而且"橙色"本身就是个警示信号，天天亮着等于每天警示一件没发生的事。
    /// 颜色留给真的低油量用，平时靠左边那个油枪图标区分就够了。
    private var tint: Color {
        switch percent {
        case ...5: return .red
        case ...10: return LeapStyle.warm
        default: return LeapStyle.accent
        }
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule()
                    .fill(tint)
                    .frame(width: proxy.size.width * CGFloat(min(100, max(0, percent))) / 100)
                    .animation(.smooth(duration: 0.6), value: percent)
            }
        }
        .frame(height: height)
        // 电量条是纯装饰（数字就在旁边），油量条不是——油量百分比在首页没有别处写，
        // 不念一遍 VoiceOver 用户就完全拿不到这个数。
        .accessibilityLabel("油量 \(percent)%")
    }
}

// MARK: - 车窗开度指示

/// 只画两个前窗。后窗在该车型上恒报 0，那不是"全开"而是占位值，画出来会误导。
struct WindowLevelIndicator: View {
    var leftFront: Int
    var rightFront: Int

    var body: some View {
        HStack(alignment: .bottom, spacing: 6) {
            bar(leftFront)
            bar(rightFront)
        }
        .frame(height: 26)
    }

    /// 值是开度百分比：0 关闭（最矮），100 全开（最高）。
    private func bar(_ value: Int) -> some View {
        let openness = CGFloat(min(100, max(0, value))) / 100
        return Capsule()
            .fill(openness > 0 ? LeapStyle.cool.opacity(0.85) : Color.primary.opacity(0.35))
            .frame(width: 8, height: 9 + openness * 17)
            .animation(.smooth, value: value)
    }
}

enum WindowPosition {
    /// 值是开度百分比：0 关闭、100 全开。各车型的原始刻度已经在 `WindowScale` 里换算过了。
    static func describe(_ value: Int) -> String {
        switch value {
        case ...0: return "已关"
        case 100...: return "全开"
        default: return "开 \(value)%"
        }
    }
}

/// 首页的导航目的地。用值驱动，桌面卡片的深链和手动点击才能走同一条路径。
enum HomeRoute: Hashable {
    case charge
    case climate
    case location
    /// 行程页：零跑官方的里程能耗（见 `MileageStatsView`）。
    /// 老深链 `mileage` / `mileageStats` 继续认，桌面上已经建好的快捷方式不能失效。
    case trips
    /// 逐趟行程记录（`TripHistoryView`），默认停在「今日」。首页那张「今日行程」卡走这里——
    /// 卡上写的是今天的趟数和里程，跳去累计页等于答非所问；累计入口在下面那排车况栏里。
    case tripHistory
    case settings

    init?(deepLink: String) {
        switch deepLink {
        case "charge": self = .charge
        case "climate": self = .climate
        case "location": self = .location
        case "triplog": self = .tripHistory
        case "trips", "mileage", "mileageStats": self = .trips
        case "settings": self = .settings
        default: return nil
        }
    }
}
