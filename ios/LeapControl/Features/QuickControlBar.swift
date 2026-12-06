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
    private static let rowCapacity = 4
    /// 圆钮从 44 放大到 52 之后，一行按 80 算才装得下。
    private static let rowHeight: CGFloat = 80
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
        collapseWhileCharging: Bool = false
    ) {
        self.collapseWhileCharging = collapseWhileCharging
        _showTrunk = showTrunk
        _showSunshade = showSunshade
        _showSunroof = showSunroof
        _showFrunk = showFrunk
        _controls = State(initialValue: QuickControl.savedOrder)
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
        let visible = controls.filter(isSupported)
        let overflow = visible.count > Self.rowCapacity
        let firstRow = overflow ? Array(visible.prefix(Self.rowCapacity)) : visible
        let rest = overflow ? Array(visible.dropFirst(Self.rowCapacity)) : []
        let extraRows = stride(from: 0, to: rest.count, by: Self.rowCapacity).map {
            Array(rest[$0..<min($0 + Self.rowCapacity, rest.count)])
        }
        let showExtraRows = overflow && expanded
        let rowCount = 1 + (showExtraRows ? extraRows.count : 0)

        LeapGlassContainer(spacing: 10) {
            VStack(spacing: 6) {
                GeometryReader { proxy in
                    let slotWidth = proxy.size.width / CGFloat(Self.rowCapacity)
                    VStack(spacing: Self.rowSpacing) {
                        row(firstRow, slotWidth: slotWidth)
                        if showExtraRows {
                            ForEach(extraRows, id: \.first) { row($0, slotWidth: slotWidth) }
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                }
                .frame(height: Self.rowHeight * CGFloat(rowCount) + Self.rowSpacing * CGFloat(rowCount - 1))

                // chevron 不再挤在格子行尾：那里本来就只有 24pt，塞进去既不对称、
                // 也让人以为它是第五个控制项。改成一条居中的小胶囊，写清「更多控制」。
                if overflow { expandToggle }
            }
        }
        .commandBusy(store.isSendingCommand)
        // 充电时收起第二排（充电卡占了一大块，圆钮少一排，状态卡才不至于被顶出首屏），
        // 不充电时恢复展开。**两个方向都要走**：只收不放的话，拔了枪第二排还藏着，
        // 上锁解锁这一排看起来就像少了一半。
        //
        // 只在「充电状态翻转」那一下动，用户充电中手动展开、或者平时手动收起，
        // 都不会被反复压回去。
        .onChange(of: collapseWhileCharging) { _, charging in
            withAnimation(.smooth(duration: 0.28)) { expanded = !charging }
        }
        // 冷启动就在充电：上面那个 onChange 等不到，这里补收一次。
        // 只做第一次，之后切 Tab 回来不再干预用户的手动展开。
        .onAppear {
            guard !didSyncInitialCharging else { return }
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

    /// 摆一行控制格。不足一行时补空，格子宽度不变，列才对得齐。
    private func row(_ items: [QuickControl], slotWidth: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(items) { slot($0, width: slotWidth) }
            if items.count < Self.rowCapacity {
                ForEach(0..<(Self.rowCapacity - items.count), id: \.self) { _ in
                    Color.clear.frame(width: slotWidth, height: 1)
                }
            }
        }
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
            .foregroundStyle(.secondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background(LeapStyle.primaryLabel.opacity(0.05), in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(expanded ? "收起更多控制" : "展开更多控制")
    }

    private func slot(_ control: QuickControl, width: CGFloat) -> some View {
        controlButton(control)
            .frame(width: width, height: 76)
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
/// **3.41 重写：照特斯拉控车 App 的方形圆角卡片形态。**
/// 原来是「一枚圆形图标 + 下面一行小字」——圆钮阵列，激活时实心绿底、白图标。
/// 一排 4 颗圆球并排，扫过去分不出谁开着，而且圆底和玻璃卡之间没有边界，整块发虚。
///
/// 特斯拉那套是**方形圆角卡片**：每项一个独立的卡片格，图标在上、名称在下，
/// 卡片本身就是边界——常态是实底+描边，激活时整卡被品牌色填满、图标变白。
/// 这套比圆钮好读两件事：一是「这是一项功能」（方格比圆钮更像一个条目），
/// 二是「哪几项开着」（填满的方格比填满的圆更容易数）。而且方格铺满一行时
/// 宽度是整数倍，没有圆钮那种「4 颗球 + 4 段空隙」的碎节奏。
///
/// 圆钮时代留下的 `.leapGlassID` 迁移保留：拖拽排序、玻璃联动不受影响。
struct QuickControlButton: View {
    var title: String
    var systemImage: String
    /// 激活态：整卡被品牌色填满、图标变白。常态：实底 + 描边。
    var highlighted: Bool = false
    var accessibilityValue: String?
    var action: () -> Void
    var disabled: Bool = false

    /// 每按一次加一，喂给 `.symbolEffect(.bounce)`。用计数而不是 Bool：
    /// Bool 从 false 翻到 true 之后，第二次按就没有「变化」可触发了。
    @State private var taps = 0

    private var glyphColor: Color {
        highlighted ? .white : LeapStyle.ink
    }

    /// 方格卡片的底色。常态是实底（不是玻璃）+ 一圈 hairline 描边；
    /// 激活时整格被品牌绿填满——「这项开着」由卡片本身说，不再靠图标颜色。
    ///
    /// 3.27 回退过一次玻璃圆（真机上常态圆渲染成发白的面、图标对比度垮了），
    /// 3.41 换方格后这个教训更该记：**底必须是实的**。这排是全页点得最多的控件，
    /// 沉浸化交给背景光晕和玻璃卡，不往这排上放。
    private var cardFill: Color {
        highlighted ? LeapStyle.accent : LeapStyle.surface
    }

    private var cardStroke: Color {
        highlighted ? .clear : LeapStyle.hairline
    }

    /// 激活时卡片压一层品牌色的投影——填满的方格要「浮」在背景上，
    /// 光靠颜色区分不够，尤其在深色模式下绿底和深色背景对比不明显。
    private var cardShadow: Color {
        highlighted ? LeapStyle.accent.opacity(0.30) : .clear
    }

    var body: some View {
        Button {
            taps += 1
            // 车要 5-10 秒才动作，震动是按下那一瞬唯一的确认，没有它会让人
            // 以为没点到而连按。缩放动画在屏幕上，这颗在手指上，两头都要有。
            ControlHaptic.tap()
            action()
        } label: {
            VStack(spacing: 7) {
                // 方格卡片：图标在上、名称在下。**宽度由 slot 给**，这里只给高。
                ZStack {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(cardFill)
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .stroke(cardStroke, lineWidth: 1)
                        }
                        .shadow(color: cardShadow, radius: 8, y: 3)

                    Image(systemName: systemImage)
                        .font(.system(size: 20, weight: .semibold))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(glyphColor)
                        .symbolEffect(.bounce, value: taps)
                        .contentTransition(.symbolEffect(.replace))
                }
                .frame(maxWidth: .infinity)
                .frame(height: 52)

                Text(title)
                    .font(.system(size: 11, weight: highlighted ? .semibold : .regular))
                    .tracking(0.3)
                    .foregroundStyle(highlighted ? .white : LeapStyle.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 2)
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
private struct QuickControlPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LeapStyle.accent.opacity(configuration.isPressed ? 0.14 : 0))
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                    .offset(y: -8)
            }
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.62), value: configuration.isPressed)
    }
}
