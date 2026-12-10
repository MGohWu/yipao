import SwiftUI
import UIKit

/// 控车按键的触感反馈。
///
/// 发指令的动作统一 `medium` 一档：这是「指令已发出」的确认，不是状态切换的庆祝，
/// 所有按钮轻重一致，才不会让人从震感里读出别的含义。非控车的辅助交互（展开/收起）
/// 用 `light`——它没有指令要发，只是告诉手指「点到了」。
enum ControlHaptic {
    static func tap() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

enum QuickControl: String, CaseIterable, Identifiable {
    /// 上锁。rawValue 沿用原来那个翻转式「车锁」的 `lock`，存过的排序不用迁移这一格。
    case lock
    /// 解锁（2026-11-19 从「车锁」拆出来）。
    case unlock
    case trunk
    case climate
    case horn
    case sentinel
    case sunshade
    case sunroof
    case frunk

    static let orderKey = "homeQuickControlOrder"

    var id: String { rawValue }

    static var savedOrder: [QuickControl] {
        let saved = UserDefaults.standard.stringArray(forKey: orderKey) ?? []
        return order(from: saved)
    }

    /// 把存下的排序还原成完整列表。
    ///
    /// 拆分之前存的排序里只有 `lock`（那时它是翻转式的「车锁」）。新出的「解锁」紧跟在它后面，
    /// 不是追加到末尾——车主原来把车锁放在哪儿，上锁 / 解锁这一对就还在哪儿。
    /// 其余没存过的照旧追加到末尾。
    static func order(from saved: [String]) -> [QuickControl] {
        var decoded = saved.compactMap(QuickControl.init(rawValue:))
        if !decoded.contains(.unlock), let index = decoded.firstIndex(of: .lock) {
            decoded.insert(.unlock, at: index + 1)
        }
        return decoded + allCases.filter { !decoded.contains($0) }
    }

    static func save(_ controls: [QuickControl]) {
        UserDefaults.standard.set(controls.map(\.rawValue), forKey: orderKey)
    }
}

/// 车辆舞台下方的横向遥控卡。它是当前车辆的操作面板，不承担页面导航，也不固定在
/// Tab Bar 上方。即时动作收在一张卡内，和底部一级导航形成明确的形态差异。
///
/// 按钮文案一律是名词（车锁 / 空调 / 尾门 / 鸣笛……），不写「关空调」这类动作词——
/// 它们和旁边的名词按钮并排时会被读成状态，看到「解锁」会以为车已经开着。
/// 当前状态由图标和文字的颜色表达，具体的动作在无障碍值里说。
///
/// **唯一的例外是「上锁」「解锁」**（2026-11-19 拆开）：翻转式的「车锁」要先看清
/// 现在是什么状态才知道点下去会发什么，车况一滞后就会发反。拆成两格后方向写在按钮上，
/// 点哪个发哪个；状态改由「解锁」那格在车没锁时亮琥珀色来表达，两格都始终能点
/// （车况可能滞后，重复上锁也无害，置灰反而可能把真正要按的那个灰掉）。
///
/// 只有「反常」的那一档才上色：车没锁、尾门开着、空调开着。锁好了是常态，
/// 天天给它亮一格颜色等于每天报告一件没发生的事。
///
/// 控制项超过一行（4 个）时收起成「前 4 个 + 行尾 chevron」，点 chevron 向下展开其余各行。
/// 哪 4 个在收起时可见不另做编辑界面——就是现有的长按拖拽排序：排在前面的就是常用的。
/// 车不支持的控制（判据见各 `Vehicle.supports*`）整格隐藏，项目不够一行就没有 chevron。
struct QuickControlBar: View {
    /// 一行摆几个。9 项全支持时收起 4 个、展开后再摆两行（4 + 1）。
    /// 宽屏（Duo 展开）会传 3，让控制条在右侧竖栏里排成方阵。
    private static let rowCapacity = 4
    /// 一行的高度。3.44 从 58 放到 62：图标与文字之间留了 7pt 的呼吸，
    /// 整格跟着长一点，两排之间才不会挤。
    private static let rowHeight: CGFloat = 62
    private static let rowSpacing: CGFloat = 8
    /// 展开状态存哪儿。**换过一次 key**：老 key 下默认值是「收起」，于是不充电时
    /// 第二排也一直藏着，只剩一颗「更多控制」——那本来只是给充电时腾地方用的。
    /// 新 key 默认展开，老用户升级后不充电就能看到整排。
    private static let expandedKey = "homeQuickControlExpandedV2"

    @Environment(VehicleStore.self) private var store
    @Binding var showTrunk: Bool
    @Binding var showSunshade: Bool
    @Binding var showSunroof: Bool
    @Binding var showFrunk: Bool
    /// 正在充电。充电时收起第二排（充电卡占了一大块），不充电时恢复展开——
    /// **双向跟随**，不是只收不回。之前只写了「收」，拔枪后第二排还藏着，
    /// 看起来就像上锁解锁这排被吃掉了。
    var collapseWhileCharging: Bool = false
    /// 一行摆几个。手机上是 4（四列一排，两行放下 8 项）；
    /// Duo 展开后控制条挪到右侧竖栏，那里只有 300pt 出头，摆 2~3 列才不挤。
    var columns: Int = QuickControlBar.rowCapacity
    /// 只画图标、不画文字。展开态（Duo）车下那排用这个形态：
    /// 屏幕够宽，图标本身就够认，文字省下来给车。
    var iconOnly: Bool = false
    /// 外层那张玻璃卡。展开态的图标排直接坐在天光背景上，不要底板。
    var chrome: Bool = true
    /// 前景色覆盖。展开态背景是深色天光，`LeapStyle.ink`（浅色模式下近黑）
    /// 在那上面看不见，由调用方传白色进来。
    var foreground: Color?
    /// 永远只显示第一排，且不给「更多控制」入口。
    ///
    /// 展开态（Duo）的舞台高度只有 360 出头，第二排加那颗胶囊按钮会被屏幕直接切掉；
    /// 那里的定位是「车下面一排快捷操作」，不是完整控制面板，更多的操作去功能页。
    /// **不写 `expanded`**：这是布局约束，不是用户的偏好，不能污染竖屏的记忆值。
    var alwaysCollapsed: Bool = false
    /// 全部行常显、**不给收起入口**。
    ///
    /// 主屏那两排是「一眼看全」的操作面板：解锁 / 上锁 / 尾门 / 空调 /
    /// 鸣笛 / 哨兵 / 遮阳帘 / 天窗，藏在「更多控制」后面等于每次多一次点击。
    /// 和 `alwaysCollapsed` 互斥，两者都传时以常显为准（布局约束 > 偏好）。
    var alwaysExpanded: Bool = false
    /// 最多渲染几排。竖屏给 2：再往下第三排会把车和「更多控制」顶出首屏，
    /// 多出来的项走 `moreControlsButton` 那张弹层。
    var limitRows: Int? = nil
    /// 纯图标形态下，每颗图标外面套一圈深色圆底。
    ///
    /// 小米汽车 Duo 版车下那排是「实心圆 + 白图标」，不是裸图标——裸图标在
    /// 大面积天光上会散、也没有按压面积的暗示。竖屏仍走裸图标（那排本来就有文字）。
    var circleChrome: Bool = false
    @State private var controls: [QuickControl]
    /// 展开状态记住：常用第二行的人不必每次进首页都点一下。默认展开。
    @AppStorage(Self.expandedKey) private var expanded = true
    /// 冷启动时就插着枪的话，`onChange` 不会触发（初值没有「变化」），
    /// 得在第一次出现时补收一次，否则一进 App 就是两排。
    @State private var didSyncInitialCharging = false
    @Namespace private var namespace

    init(
        showTrunk: Binding<Bool>,
        showSunshade: Binding<Bool>,
        showSunroof: Binding<Bool>,
        showFrunk: Binding<Bool>,
        collapseWhileCharging: Bool = false,
        columns: Int = QuickControlBar.rowCapacity,
        iconOnly: Bool = false,
        chrome: Bool = true,
        foreground: Color? = nil,
        alwaysCollapsed: Bool = false,
        alwaysExpanded: Bool = false,
        limitRows: Int? = nil,
        circleChrome: Bool = false
    ) {
        self.circleChrome = circleChrome
        self.alwaysCollapsed = alwaysCollapsed
        self.alwaysExpanded = alwaysExpanded
        self.limitRows = limitRows
        self.collapseWhileCharging = collapseWhileCharging
        self.columns = columns
        self.iconOnly = iconOnly
        self.chrome = chrome
        self.foreground = foreground
        _showTrunk = showTrunk
        _showSunshade = showSunshade
        _showSunroof = showSunroof
        _showFrunk = showFrunk
        _controls = State(initialValue: QuickControl.savedOrder)
    }

    /// 实际每行容量。传进来的 `columns` 兜个底，别让 0 或负数把布局算崩。
    private var capacity: Int { max(1, columns) }

    /// 一行的高度。纯图标排没有文字那一行，收一到 46；套圆底时是圆的直径。
    private var rowHeight: CGFloat {
        if iconOnly { return circleChrome ? 52 : 46 }
        return Self.rowHeight
    }

    /// 套不套外层玻璃卡。展开态的图标排要「浮在天光上」，不要再加一层底板。
    @ViewBuilder
    private func chromeContainer<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        if chrome {
            LeapGlassContainer(spacing: 10) { content() }
        } else {
            content()
        }
    }

    private var isDriving: Bool { store.state?.isDriving == true }

    /// 「上锁」亮不亮：**驻车且锁着**才亮。行驶中不亮——行驶中门锁随挡位走，
    /// 远程上锁没有意义，再亮着只会让人以为车停着没动。
    private var lockLit: Bool { store.state?.isLocked == true && !isDriving }
    /// 「解锁」亮不亮：车没锁，或者正在行驶（行驶中锁态不表达「锁没锁」，按解锁画，
    /// 和车上那颗「行驶中」徽章的说法一致）。读不到锁状态时两格都不亮。
    private var unlockLit: Bool { store.state?.isLocked == false || isDriving }
    /// 两格的无障碍值都报当前状态：按钮名已经是动作，状态得另外说。
    private var lockStateDescription: String {
        switch store.state?.isLocked {
        case true?: "当前已锁车"
        case false?: "当前已解锁"
        case nil: "锁状态未上报"
        }
    }
    /// 尾门读不到就按关着画。开着是要提醒的异常，猜一个「开着」出来天天报警更糟。
    private var trunkOpen: Bool { store.state?.trunkOpen ?? false }
    /// 前备箱同尾门：读不到按关着画。
    private var frunkOpen: Bool { store.state?.frontTrunkOpen ?? false }

    /// 车不支持的控制整格隐藏（不是置灰：摆一个永远点不了的按钮等于承诺了做不到的事）。
    private func isSupported(_ control: QuickControl) -> Bool {
        switch control {
        case .lock, .unlock, .trunk, .climate, .horn: true
        case .sentinel: store.sentinelSupported
        case .sunshade: store.sunshadeSupported
        case .sunroof: store.sunroofSupported
        case .frunk: store.frunkSupported
        }
    }

    var body: some View {
        let supported = controls.filter(isSupported)
        let visible = limitRows.map { Array(supported.prefix(capacity * $0)) } ?? supported
        let overflow = visible.count > capacity
        let firstRow = overflow ? Array(visible.prefix(capacity)) : visible
        let rest = overflow ? Array(visible.dropFirst(capacity)) : []
        let extraRows = stride(from: 0, to: rest.count, by: capacity).map {
            Array(rest[$0..<min($0 + capacity, rest.count)])
        }
        let showExtraRows = overflow && (alwaysExpanded || (expanded && !alwaysCollapsed))
        let rowCount = 1 + (showExtraRows ? extraRows.count : 0)

        // 3.42 外层是特斯拉那条横向长条玻璃卡：全宽、大圆角，里面一排
        // 「圆钮 + 右侧名称」（见 `QuickControlButton`）。
        // 展开态（`chrome == false`）不套卡：那排图标直接坐在天光背景上。
        chromeContainer {
            VStack(spacing: 6) {
                GeometryReader { proxy in
                    let slotWidth = proxy.size.width / CGFloat(capacity)
                    VStack(spacing: Self.rowSpacing) {
                        row(firstRow, slotWidth: slotWidth)
                        if showExtraRows {
                            ForEach(extraRows, id: \.first) { row($0, slotWidth: slotWidth) }
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                }
                .frame(height: rowHeight * CGFloat(rowCount) + Self.rowSpacing * CGFloat(rowCount - 1))

                // chevron 不再挤在格子行尾：那里本来就只有 24pt，塞进去既不对称、
                // 也让人以为它是第五个控制项。改成一条居中的小胶囊，写清「更多控制」。
                if overflow, !alwaysCollapsed, !alwaysExpanded { expandToggle }
            }
        }
        .environment(\.quickControlIconOnly, iconOnly)
        .environment(\.quickControlForeground, foreground)
        .environment(\.quickControlCircleChrome, circleChrome && iconOnly)
        .commandBusy(store.isSendingCommand)
        // 充电时收起第二排（充电卡占了一大块，圆钮少一排，状态卡才不至于被顶出首屏），
        // 不充电时恢复展开。**两个方向都要走**：只收不放的话，拔了枪第二排还藏着，
        // 上锁解锁这一排看起来就像少了一半。
        //
        // 只在「充电状态翻转」那一下动，用户充电中手动展开、或者平时手动收起，
        // 都不会被反复压回去。
        .onChange(of: collapseWhileCharging) { _, charging in
            guard !alwaysCollapsed, !alwaysExpanded else { return }
            withAnimation(.smooth(duration: 0.28)) { expanded = !charging }
        }
        // 冷启动就在充电：上面那个 onChange 等不到，这里补收一次。
        // 只做第一次，之后切 Tab 回来不再干预用户的手动展开。
        .onAppear {
            guard !alwaysCollapsed, !alwaysExpanded, !didSyncInitialCharging else { return }
            didSyncInitialCharging = true
            if collapseWhileCharging, expanded {
                withAnimation(.smooth(duration: 0.28)) { expanded = false }
            }
        }
        // 不再套一层玻璃卡：按钮直接坐在画布上，和车、续航块共用同一个背景。
        // 一页里只允许有两类面——画布、和窄卡片。
        .padding(.horizontal, 2)
        .padding(.vertical, 2)
    }

    /// 摆一行控制格。格子宽度固定，列才对得齐；**不满一行时整行居中**。
    ///
    /// 展开态是 3 列、7 项，最后一行只剩「遮阳帘」一个——靠左排会空出两格，
    /// 看着像漏了两个按钮，居中后才是「收尾」的读法。
    private func row(_ items: [QuickControl], slotWidth: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(items) { slot($0, width: slotWidth) }
        }
        .frame(
            width: slotWidth * CGFloat(capacity),
            alignment: items.count < capacity ? .center : .leading
        )
    }

    private var expandToggle: some View {
        Button {
            ControlHaptic.light()
            withAnimation(.smooth(duration: 0.28)) { expanded.toggle() }
        } label: {
            HStack(spacing: 4) {
                Text(expanded ? "收起" : "更多控制")
                Image(systemName: "chevron.down")
                    .rotationEffect(.degrees(expanded ? 180 : 0))
            }
            .font(.caption2.weight(.medium))
            .foregroundStyle(foreground?.opacity(0.7) ?? Color.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(
                (foreground?.opacity(0.12) ?? LeapStyle.primaryLabel.opacity(0.05)),
                in: .capsule
            )
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(expanded ? "收起更多控制" : "展开更多控制")
    }

    private func slot(_ control: QuickControl, width: CGFloat) -> some View {
        controlButton(control)
            .frame(width: width, height: rowHeight)
            .contentShape(
                .dragPreview,
                RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .draggable(control.rawValue) {
                dragPreview(control)
            }
            .dropDestination(for: String.self) { items, _ in
                guard let rawValue = items.first,
                      let dragged = QuickControl(rawValue: rawValue) else {
                    return false
                }
                reorder(dragged, before: control)
                return true
            }
    }

    @ViewBuilder
    private func controlButton(_ control: QuickControl) -> some View {
        switch control {
        case .lock:
            // 驻车且锁着才亮（见 `lockLit`）。读不到锁状态时不亮：猜一个「已锁」亮起来，
            // 等于向车主保证了一件我们并不知道的事。
            // 3.41 图标随特斯拉换成门锁符号：lock.fill / lock.open.fill 成对，
            // 语义最直白（锁车=上锁），原来那对 car.side.lock 太小、辨识度弱。
            QuickControlButton(
                title: "上锁",
                systemImage: "lock.fill",
                highlighted: lockLit,
                accessibilityValue: lockStateDescription,
                action: store.lockCar
            )
            .leapGlassID(control.rawValue, in: namespace)
        case .unlock:
            // 和「上锁」成对：车没锁、或者行驶中，这一格亮。读不到状态时两格都不亮。
            QuickControlButton(
                title: "解锁",
                systemImage: "lock.open.fill",
                highlighted: unlockLit,
                accessibilityValue: lockStateDescription,
                action: store.unlockCar
            )
            .leapGlassID(control.rawValue, in: namespace)
        case .trunk:
            QuickControlButton(
                title: "尾门",
                // 车尾特写的一对：同一段车尾，关着是描边、开着填实并上色。
                systemImage: trunkOpen ? "car.side.rear.open.crop.fill" : "car.side.rear.open.crop",
                highlighted: trunkOpen,
                accessibilityValue: store.state?.trunkOpen == nil
                    ? "状态未上报"
                    : (trunkOpen ? "已打开" : "已关闭"),
                action: { showTrunk = true },
                disabled: isDriving
            )
            .leapGlassID(control.rawValue, in: namespace)
        case .climate:
            QuickControlButton(
                title: "空调",
                systemImage: store.climateOn ? "fan.fill" : "fan",
                highlighted: store.climateOn,
                accessibilityValue: store.climateOn ? "运行中" : "已关闭",
                action: { store.applyClimate(on: !store.climateOn) }
            )
            .leapGlassID(control.rawValue, in: namespace)
        case .horn:
            QuickControlButton(
                title: "鸣笛",
                systemImage: "speaker.wave.2.fill",
                action: store.honk
            )
            .leapGlassID(control.rawValue, in: namespace)
        case .sentinel:
            // 和另外三个新按钮不同，哨兵有状态回读（信号 3636）也没有物理风险，
            // 就地 toggle（原哨兵卡就是这个交互），不弹层。
            QuickControlButton(
                title: "哨兵",
                systemImage: store.sentinelOn ? "shield.fill" : "shield",
                highlighted: store.sentinelOn,
                accessibilityValue: store.sentinelOn ? "已开启" : "已关闭",
                action: { store.applySentinel(!store.sentinelOn) }
            )
            .leapGlassID(control.rawValue, in: namespace)
        case .sunshade:
            // 车况里没有遮阳帘状态，图标不做两态、不上色；方向在弹层里由用户明确点。
            QuickControlButton(
                title: "遮阳帘",
                systemImage: "curtains.closed",
                action: { showSunshade = true }
            )
            .leapGlassID(control.rawValue, in: namespace)
        case .sunroof:
            // 3.41 换成 window.ceiling：天窗就是「车顶那扇窗」，和侧窗/遮阳帘拉开辨识度。
            QuickControlButton(
                title: "天窗",
                systemImage: "window.ceiling",
                action: { showSunroof = true }
            )
            .leapGlassID(control.rawValue, in: namespace)
        case .frunk:
            // 车头特写的一对，和尾门那对同一个语言：关着是描边、开着填实并上色。
            QuickControlButton(
                title: "前备箱",
                systemImage: frunkOpen ? "car.side.front.open.crop.fill" : "car.side.front.open.crop",
                highlighted: frunkOpen,
                accessibilityValue: store.state?.frontTrunkOpen == nil
                    ? "状态未上报"
                    : (frunkOpen ? "已打开" : "已关闭"),
                action: { showFrunk = true },
                disabled: isDriving
            )
            .leapGlassID(control.rawValue, in: namespace)
        }
    }

    @ViewBuilder
    private func dragPreview(_ control: QuickControl) -> some View {
        controlButton(control)
            .frame(width: 76, height: 64)
            .padding(.horizontal, 6)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
            .contentShape(
                .dragPreview,
                RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
    }

    private func reorder(_ dragged: QuickControl, before target: QuickControl) {
        guard let sourceIndex = controls.firstIndex(of: dragged),
              let targetIndex = controls.firstIndex(of: target),
              sourceIndex != targetIndex else { return }

        withAnimation(.smooth) {
            controls.move(
                fromOffsets: IndexSet(integer: sourceIndex),
                toOffset: targetIndex > sourceIndex ? targetIndex + 1 : targetIndex
            )
        }
        QuickControl.save(controls)
    }
}

/// 控车条里的一个动作。
///
/// **3.43 重写：扁平图标 + 下方文字，去掉大圆底板。**
/// 3.42 做成了 92pt 的大圆钮 + 右侧名称——真机上（用户实测截图）整行被撑满、
/// 名称被挤到圆与导航条之间、比例完全失衡。教训：参考图的控件是**小图标**，
/// 不是小卡片，照像素量出来的「直径 100px」是原图 1280 宽的尺度，换算到 iPhone
/// 390pt 宽只剩约 30pt，不是 92pt。
///
/// 新形态照特斯拉真实 App（参考图底部那排闪灯/鸣笛/启动/通风）：
/// **纯图标，没有底板**，图标 25pt、名称 11pt 在下，一格 44pt 触控区起步。
/// 依据 Apple HIG（`dickwu/apple-design-skill`）：移动端控件默认 44×44pt、
/// 最小 28×28pt；**控件间距和尺寸同等重要**；图标要和相邻文字同字重、
/// 同一套视觉语言；小字不低于 11pt、不用 light/thin 字重。
///
/// 激活态只换颜色：图标与名称一起变品牌绿——这是特斯拉的做法，也是 HIG
/// 「用样式而不是尺寸区分状态」的意思。
///
/// **3.44 柔化**：3.43 上机后用户反馈「按键看上去有点生硬」。生硬不是尺寸问题，
/// 是四件小事叠起来：① 25pt + `medium` + 近墨色实心，没有底板托着，一个个像
/// 贴在画布上的黑块；② 图标与文字只隔 5pt，挤成一体；③ 激活时颜色是瞬变，
/// 绿一下子砸上去；④ 按压 0.94 + 快弹簧，弹得太脆。
/// 对应收成：24pt + `regular` + 0.85 透明 + 单色渲染（不叠多层灰阶），
/// 图标文字间距 7pt、整格 62pt，**颜色切换补 0.24s 平滑过渡**，
/// 按压改 0.96 + 更软的弹簧。原则：柔和来自「渐变和留白」，不是「变细变淡」。
///
/// `.leapGlassID` 保留：拖拽排序、玻璃联动不受影响。
struct QuickControlButton: View {
    var title: String
    var systemImage: String
    /// 激活态：整颗圆被品牌绿填满、图标变白。常态：中性实底 + 描边。
    var highlighted: Bool = false
    var accessibilityValue: String?
    var action: () -> Void
    var disabled: Bool = false

    @Environment(\.quickControlIconOnly) private var iconOnly
    @Environment(\.quickControlForeground) private var foregroundOverride
    @Environment(\.quickControlCircleChrome) private var circleChrome

    /// 每按一次加一，喂给 `.symbolEffect(.bounce)`。用计数而不是 Bool：
    /// Bool 从 false 翻到 true 之后，第二次按就没有「变化」可触发了。
    @State private var taps = 0

    /// 图标颜色。常态是近墨色但压到 0.85——0.92 太接近纯黑，没有底板托着时
    /// 一排看过去像贴上去的黑块；压淡一点才「坐」进画布里。激活是品牌绿。
    /// 深色模式下 `LeapStyle.ink` 已经是近白，0.85 仍远高于 HIG 的 3:1（非文本元素）。
    private var glyphColor: Color {
        if highlighted { return LeapStyle.accent }
        // 展开态在深色天光上，由调用方传白；竖屏仍读墨色。
        if let foregroundOverride { return foregroundOverride.opacity(0.92) }
        return LeapStyle.ink.opacity(0.85)
    }

    /// 名称颜色。激活跟着变绿、字重加一档；常态次要灰。
    private var labelColor: Color {
        if highlighted { return LeapStyle.accent }
        if let foregroundOverride { return foregroundOverride.opacity(0.68) }
        return LeapStyle.secondaryLabel
    }

    /// 图标光学尺寸。24pt：3.43 的 25pt 配上 `medium` 字重在无底板形态下偏重，
    /// 收到 24、字重降到 `regular`，和 11pt 文字是同一档视觉重量（HIG：
    /// 图标与相邻文字同字重、同一套视觉语言）。
    private static var glyphSize: CGFloat { 24 }

    /// 图标本体。裸图标 / 圆底图标两种形态，其余（着色、弹跳、替换过渡）共用。
    @ViewBuilder
    private var iconGlyph: some View {
        if circleChrome {
            ZStack {
                Circle()
                    .fill(highlighted ? LeapStyle.accent.opacity(0.92) : (foregroundOverride?.opacity(0.12) ?? Color.black.opacity(0.06)))
                    .overlay(
                        Circle().stroke(
                            highlighted ? .clear : (foregroundOverride?.opacity(0.10) ?? Color.clear),
                            lineWidth: 1
                        )
                    )
                Image(systemName: systemImage)
                    .font(.system(size: 21, weight: .regular))
                    .symbolRenderingMode(.monochrome)
                    .foregroundStyle(highlighted ? Color.white : glyphColor)
                    .symbolEffect(.bounce, value: taps)
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(width: 52, height: 52)
        } else {
            Image(systemName: systemImage)
                .font(.system(size: iconOnly ? 22 : Self.glyphSize, weight: .regular))
                // 单色渲染：`hierarchical` 会给实心符号叠好几层灰阶，一排
                // 混在一起显得脏；特斯拉那排也是单色。
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(glyphColor)
                .symbolEffect(.bounce, value: taps)
                .contentTransition(.symbolEffect(.replace))
                .frame(height: iconOnly ? 26 : 28)
        }
    }

    var body: some View {
        Button {
            taps += 1
            // 车要 5-10 秒才动作，震动是按下那一瞬唯一的确认，没有它会让人
            // 以为没点到而连按。缩放动画在屏幕上，这颗在手指上，两头都要有。
            ControlHaptic.tap()
            action()
        } label: {
            // 图标在上、名称在下，全部居中。整格 62pt（≥44pt 触控下限）。
            // 间距 7pt：5pt 时图标和文字挤成一体，看着硬；留一点空气才「有呼吸」。
            VStack(spacing: 7) {
                iconGlyph

                if !iconOnly {
                    Text(title)
                        .font(.system(size: 11, weight: highlighted ? .medium : .regular))
                        .tracking(0.2)
                        .foregroundStyle(labelColor)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            // 状态色平滑过渡。3.43 缺这条：车况一翻，绿色是瞬变的，像开关硬切；
            // 0.24s 的渐入和这排的按压动画同一档手感。
            .animation(.smooth(duration: 0.24), value: highlighted)
            .frame(maxWidth: .infinity)
            .frame(height: iconOnly ? 46 : 62)
            .contentShape(.rect)
        }
        .disabled(disabled)
        .buttonStyle(QuickControlPressStyle())
        .accessibilityLabel(title)
        .accessibilityValue(accessibilityValue ?? "")
        .accessibilityHint("长按并拖动可调整位置")
    }
}

/// 按下时的反馈：整格缩一下（弹簧），圆底上再浮一层淡色。
///
/// 首页这些按钮很多是「按一下、等车响应」的，没有即时反馈会让人以为没点到，
/// 于是连按三四下。缩放 + 底色是给手指的确认，不是装饰。
/// 按下反馈：整格轻微缩小 + 一层极淡的品牌色，抬手即散。
///
/// **只在按压时出现**，常态一格底板都没有——3.42 那版常驻大圆底正是用户实测
/// 反馈的「太大、比例不合理」的来源。反馈靠力度和瞬间性，不靠占地。
private struct QuickControlPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LeapStyle.accent.opacity(configuration.isPressed ? 0.10 : 0))
            }
            // 0.96 / 阻尼 0.82：3.43 的 0.94 + 快弹簧弹得太脆，像塑料按键。
            // 幅度收小、回弹拉长一点，是「按进去了」而不是「弹了一下」。
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.34, dampingFraction: 0.82), value: configuration.isPressed)
    }
}

// MARK: - 纯图标形态（展开态）

/// 只画图标、不画文字。
///
/// 展开态的屏幕够宽，车下面那排用纯图标（小米汽车 / 特斯拉都是这个做法）：
/// 图标本身就是通行符号，文字省下来给车。竖屏仍走带文字的形态。
private struct QuickControlIconOnlyKey: EnvironmentKey {
    static let defaultValue = false
}

/// 纯图标形态下要不要套一圈圆底（展开态那排）。
private struct QuickControlCircleChromeKey: EnvironmentKey {
    static let defaultValue = false
}

/// 前景色覆盖。展开态背景是深色天光，墨色在那上面看不见。
private struct QuickControlForegroundKey: EnvironmentKey {
    static let defaultValue: Color? = nil
}

extension EnvironmentValues {
    var quickControlIconOnly: Bool {
        get { self[QuickControlIconOnlyKey.self] }
        set { self[QuickControlIconOnlyKey.self] = newValue }
    }

    var quickControlForeground: Color? {
        get { self[QuickControlForegroundKey.self] }
        set { self[QuickControlForegroundKey.self] = newValue }
    }

    var quickControlCircleChrome: Bool {
        get { self[QuickControlCircleChromeKey.self] }
        set { self[QuickControlCircleChromeKey.self] = newValue }
    }
}
