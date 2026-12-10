import SwiftUI
import UIKit

/// 全局视觉语言。
///
/// **3.32 特斯拉化重做**：中性无彩画布 + 哑光实底卡片 + 大圆角，层次全靠明度差和
/// 一圈细描边；颜色只表达车在干什么（在充电 = 绿、异常 = 红、加热 = 橙）。
/// 这套口径来自特斯拉 App——界面本身越安静，车和状态越立得住。
enum LeapStyle {
    static let cardRadius: CGFloat = 28
    static let tileRadius: CGFloat = 24

    // MARK: - 配色
    //
    // 明暗两套都是**中性灰阶**，不带色相（特斯拉的特征：近黑画布 + 稍亮一档的
    // 哑光卡片；白画布 + 纯白卡片）。之前冷调科技白的蓝灰底、玻璃折射这套全部退役。

    /// 强调色：充电绿。**只表示「有电在流动」**——充电中、刚充满、电量健康。
    /// 浅色版压到 #0E8A4C 保 AA 对比度；深色版是特斯拉那种明快的能量绿。
    static let accent = adaptive(
        light: Color(red: 0.055, green: 0.541, blue: 0.298),
        dark: Color(red: 0.20, green: 0.78, blue: 0.36)
    )

    /// 卡片底色。深色 = #252528 哑光深灰（特斯拉卡片的明度）；浅色 = 纯白。
    static let surface = adaptive(
        light: Color.white,
        dark: Color(red: 0.145, green: 0.149, blue: 0.157)
    )

    /// 链接色：只给「能点进去」的那几处（位置、充电上限）。
    static let link = adaptive(
        light: Color(red: 0.11, green: 0.42, blue: 0.85),
        dark: Color(red: 0.28, green: 0.52, blue: 0.95)
    )

    /// 界面主色：墨。近纯黑 / 近纯白，不带蓝相。
    static let ink = adaptive(
        light: Color(red: 0.04, green: 0.04, blue: 0.05),
        dark: Color(red: 0.96, green: 0.96, blue: 0.97)
    )

    /// 警示：红。胎压异常、门没关、没锁车。
    static let alert = adaptive(
        light: Color(red: 0.72, green: 0.16, blue: 0.13),
        dark: Color(red: 1.0, green: 0.27, blue: 0.23)
    )

    /// 冷色：中性灰。位置、导航这类信息（特斯拉的次级文字就是这种无彩灰）。
    static let cool = adaptive(
        light: Color(red: 0.42, green: 0.43, blue: 0.45),
        dark: Color(red: 0.62, green: 0.62, blue: 0.64)
    )
    /// 暖色：橙。座椅/方向盘加热。
    static let warm = adaptive(
        light: Color(red: 0.69, green: 0.30, blue: 0.06),
        dark: Color(red: 0.90, green: 0.72, blue: 0.45)
    )
    /// 提醒：和告警同色系但轻一档——补记、暂不可用这类「知道就好」的状态。
    static let caution = adaptive(
        light: Color(red: 0.58, green: 0.38, blue: 0.02),
        dark: Color(red: 1.0, green: 0.82, blue: 0.58)
    )

    /// 除霜专用。
    static let frost = adaptive(
        light: Color(red: 0.055, green: 0.455, blue: 0.565),
        dark: Color(red: 0.42, green: 0.82, blue: 0.84)
    )

    /// 「有值但不是当前重点」的填充。
    static let mutedFill = adaptive(
        light: Color(red: 0.42, green: 0.43, blue: 0.45),
        dark: Color(white: 1.0).opacity(0.6)
    )

    /// 首页那辆车的填充（剪影兜底用）。中性深灰，不带蓝相。
    static let vehicleSilhouette = adaptive(
        light: Color(red: 0.16, green: 0.16, blue: 0.17),
        dark: Color(red: 0.95, green: 0.94, blue: 0.91)
    )

    /// `.primary` / `.secondary` 的**具体颜色**版本，专门给 `.tint(...)` 用。
    ///
    /// 这两个语义值本身是 `HierarchicalShapeStyle`，不是 `Color`。把它们喂给 tint，
    /// 在 iOS 26 的液态玻璃上会绕成死循环（要解析 tint → 要算 fallbackColor → 又回头问材质），
    /// 主线程两千多帧后栈溢出。走 UIKit 的 label 色拿一个实打实的动态颜色，明暗两套和
    /// `.primary` 一模一样，只是不再是层次样式。
    static let primaryLabel = Color(uiColor: .label)
    static let secondaryLabel = Color(uiColor: .secondaryLabel)

    /// 实底卡片的描边。深色 = 比卡片亮 8% 的白（哑光卡片靠这道边和画布分开）；
    /// 浅色 = 中性浅灰。
    static let glassEdge = adaptive(
        light: Color(red: 0.90, green: 0.90, blue: 0.92),
        dark: Color.white.opacity(0.08)
    )

    /// 卡片里那条分隔线。
    static let hairline = adaptive(
        light: Color(red: 0.91, green: 0.91, blue: 0.92),
        dark: Color(red: 0.20, green: 0.20, blue: 0.21)
    )

    /// SwiftUI 没有直接声明明暗两套颜色的写法，绕一下 UIKit。
    private static func adaptive(light: Color, dark: Color) -> Color {
        Color(uiColor: UIColor { traits in
            UIColor(traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

/// 车辆主视觉背景。
///
/// **3.32 特斯拉化**：一块安静的哑光画布——深色是近黑（顶部一丝极淡的中性光），
/// 浅色是近白微降。状态光晕（充电绿氛围）和暗角一并退役：特斯拉的界面里
/// 背景从不表态，颜色全部让给卡片和车。
struct LeapBackground: View {
    /// 历史上是状态光晕的染色（充电绿/制热橙）。3.32 起不再渲染，参数保留
    /// 是为了调用点不必改；将来想恢复氛围时在这里接回去即可。
    var tint: Color
    @Environment(\.colorScheme) private var colorScheme

    private var isDark: Bool { colorScheme == .dark }

    var body: some View {
        ZStack {
            if isDark { darkLayers } else { lightLayers }
        }
        .ignoresSafeArea()
    }

    // MARK: - 深色：近黑 + 一丝顶光

    private var darkLayers: some View {
        ZStack {
            Color(red: 0.055, green: 0.055, blue: 0.063)

            // 顶部一片极淡的中性光，让近黑不至于死平。透明度刻意压到 4%：
            // 特斯拉的深色背景基本是平的，这里只求「有空气」不求「有光」。
            RadialGradient(
                colors: [Color.white.opacity(0.04), .clear],
                center: .init(x: 0.5, y: 0.04),
                startRadius: 10,
                endRadius: 420
            )
        }
    }

    // MARK: - 浅色：近白微降

    private var lightLayers: some View {
        ZStack {
            LinearGradient(
                colors: [
                    Color(red: 0.988, green: 0.988, blue: 0.992),
                    Color(red: 0.953, green: 0.953, blue: 0.961)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
    }
}

/// 首页的舞台背景：黄昏天光。
///
/// 3.57 先在展开态（Duo 横向）立起来：白画布会让左边的浮层卡片没有依托，
/// 换成一片天光——顶部偏蓝紫、接近地平线转暖、底部收回深蓝，车像停在这块光里。
///
/// **3.60 起主屏（竖屏）也用它。** 主屏和展开态是同一台车的两块屏，
/// 一块是黄昏、一块是白底，合上折叠屏就像换了个 App；两边共用一个舞台，
/// 卡片的白描边、白字、白分隔线也才是同一套（浅色底下那些全得重做一遍）。
struct StageBackground: View {
    /// 星星的位置是写死的伪随机（不用随机数）：每次重建视图都是同一片天空，
    /// 切页面回来星星不会「跳」一遍。x/y 都是画布的比例值。
    private static let stars: [(x: CGFloat, y: CGFloat, r: CGFloat, o: Double)] = [
        (0.06, 0.08, 0.9, 0.55), (0.13, 0.19, 0.7, 0.35), (0.21, 0.05, 1.1, 0.6),
        (0.28, 0.14, 0.6, 0.3), (0.35, 0.09, 0.8, 0.45), (0.42, 0.21, 1.0, 0.5),
        (0.49, 0.04, 0.7, 0.35), (0.56, 0.13, 0.9, 0.55), (0.63, 0.07, 0.6, 0.3),
        (0.71, 0.17, 1.2, 0.62), (0.78, 0.05, 0.8, 0.4), (0.85, 0.12, 0.7, 0.35),
        (0.92, 0.09, 1.0, 0.5), (0.97, 0.20, 0.6, 0.3), (0.10, 0.30, 0.7, 0.28),
        (0.24, 0.34, 0.9, 0.36), (0.38, 0.28, 0.6, 0.24), (0.52, 0.33, 1.1, 0.4),
        (0.66, 0.27, 0.7, 0.28), (0.80, 0.31, 0.9, 0.34), (0.90, 0.36, 0.6, 0.22),
        (0.16, 0.42, 0.8, 0.26), (0.45, 0.44, 0.7, 0.2), (0.74, 0.41, 0.8, 0.24),
        (0.03, 0.22, 0.6, 0.3), (0.59, 0.22, 0.6, 0.22), (0.87, 0.25, 0.7, 0.26)
    ]

    var body: some View {
        GeometryReader { proxy in
            let h = proxy.size.height
            let w = proxy.size.width
            ZStack {
                // 从上往下的天光：深夜蓝 → 紫 → 地平线暖橙 → 地面近黑。
                // 3.57 照小米汽车 Duo 版那套重调：原来太「蓝」，中间缺一段紫红，
                // 地平线也不够暖，车看起来是浮在蓝色背景上，不像停在黄昏里。
                LinearGradient(
                    stops: [
                        .init(color: Color(red: 0.043, green: 0.055, blue: 0.145), location: 0.00),
                        .init(color: Color(red: 0.098, green: 0.090, blue: 0.235), location: 0.26),
                        .init(color: Color(red: 0.235, green: 0.180, blue: 0.310), location: 0.44),
                        .init(color: Color(red: 0.545, green: 0.310, blue: 0.270), location: 0.518),
                        .init(color: Color(red: 0.180, green: 0.130, blue: 0.165), location: 0.560),
                        .init(color: Color(red: 0.070, green: 0.065, blue: 0.110), location: 0.78),
                        .init(color: Color(red: 0.035, green: 0.033, blue: 0.062), location: 1.00)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )

                // 星星只落在天光段（地平线以上），到了暖橙那一段就淡没了。
                Canvas { context, size in
                    for star in Self.stars {
                        let rect = CGRect(
                            x: star.x * size.width,
                            y: star.y * size.height,
                            width: star.r * 2,
                            height: star.r * 2
                        )
                        context.fill(
                            Path(ellipseIn: rect),
                            with: .color(.white.opacity(star.o * 0.85))
                        )
                    }
                }
                .mask(
                    LinearGradient(
                        stops: [
                            .init(color: .white, location: 0),
                            .init(color: .white, location: 0.36),
                            .init(color: .clear, location: 0.50)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .allowsHitTesting(false)

                // 地平线那一道暖光：落日压在地平线上，比原来那团径向光更「平」，
                // 车底才有承接。
                RadialGradient(
                    colors: [Color(red: 1.0, green: 0.72, blue: 0.48).opacity(0.55), .clear],
                    center: .init(x: 0.60, y: 0.53),
                    startRadius: 2,
                    endRadius: max(w, h) * 0.46
                )

                // 地平线亮带：一条极窄极亮的横带，落在车底那一线。
                LinearGradient(
                    colors: [.clear, Color(red: 1.0, green: 0.85, blue: 0.66).opacity(0.35), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: max(26, h * 0.05))
                .blur(radius: 14)
                .position(x: w * 0.6, y: h * 0.52)

                // 四周压暗，视线收到中间。
                RadialGradient(
                    colors: [.clear, Color.black.opacity(0.34)],
                    center: .center,
                    startRadius: min(w, h) * 0.28,
                    endRadius: max(w, h) * 0.80
                )
            }
        }
        .ignoresSafeArea()
    }
}

/// 玻璃卡片：内容 + 统一圆角 + 液态玻璃材质。
struct GlassCard<Content: View>: View {
    var radius: CGFloat = LeapStyle.cardRadius
    var tint: Color?
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .leapGlass(
                tint.map { LeapGlass.regular.tint($0.opacity(0.5)) } ?? .regular,
                in: .rect(cornerRadius: radius)
            )
    }
}

/// 可点按的玻璃卡片，按下时有交互式高光。
struct GlassActionCard<Content: View>: View {
    var radius: CGFloat = LeapStyle.cardRadius
    var tint: Color?
    var action: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        Button(action: action) {
            content
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect(cornerRadius: radius))
        }
        .buttonStyle(.plain)
        .leapGlass(
            (tint.map { LeapGlass.regular.tint($0.opacity(0.5)) } ?? .regular).interactive(),
            in: .rect(cornerRadius: radius)
        )
    }
}

/// 卡片里的标题小字。
struct CardLabel: View {
    var text: String

    var body: some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
    }
}

/// 数值 + 单位的排版，统一用等宽数字避免刷新时跳动。
struct MetricValue: View {
    var value: String
    var unit: String?
    var size: CGFloat = 30
    var weight: Font.Weight = .medium

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(value)
                .font(.system(size: size, weight: weight, design: .rounded))
                .monospacedDigit()
                .tracking(-0.5)
                .contentTransition(.numericText())
            if let unit {
                Text(unit)
                    .font(.system(size: max(11, size * 0.38), weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// 顶部状态胶囊，比如"已锁车""充电中"。
struct StatusPill: View {
    var text: String
    var systemImage: String
    var tint: Color

    /// 高度得定死，不能交给 `Label` 撑。撑出来的是 max(符号占位, 文字行高)，
    /// 而 SF Symbol 在同一字号下高矮并不齐：几颗并排一行，底边就参差。
    /// 跟着 caption 缩放，动态字号调大时胶囊照样长高。
    @ScaledMetric(relativeTo: .caption) private var height: CGFloat = 28

    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.caption.weight(.medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 11)
            .frame(height: height)
            .leapGlass(.regular.tint(tint.opacity(0.22)), in: .capsule)
    }
}

/// 按行摆放、放不下就换行。
///
/// SwiftUI 到 iOS 18 都没有自带的流式布局：`LazyVGrid` 的列宽是固定的，
/// 五个长短不一的标签排进去会留出大片空当。
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    /// 每行水平居中（首页车图下那排徽章用；反馈页的分类签保持默认左对齐）。
    var centersRows = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = layout(subviews: subviews, width: width)
        let height = rows.reduce(CGFloat.zero) { $0 + $1.height + spacing }
        return CGSize(width: width == .infinity ? rows.map(\.width).max() ?? 0 : width,
                      height: max(0, height - spacing))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in layout(subviews: subviews, width: bounds.width) {
            var x = centersRows ? bounds.minX + (bounds.width - row.width) / 2 : bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                // 行内垂直居中。放在行顶的话，同一行里高矮不一的标签会底边错位——
                // 那正是眼睛最先看出来的地方。
                let dy = (row.height - size.height) / 2
                subviews[index].place(at: CGPoint(x: x, y: y + dy), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func layout(subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var current = Row()

        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width, !current.indices.isEmpty {
                rows.append(current)
                current = Row()
            }
            current.width = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            current.height = max(current.height, size.height)
            current.indices.append(index)
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

extension View {
    /// `navigationSubtitle` 是 iOS 26 才有的槽位，但首页副标题承载的是「等待车辆响应」
    /// 「有车门未关闭」这类必须看见的状态，不能在低版本上悄悄丢掉。
    @ViewBuilder
    func leapNavigationSubtitle(_ subtitle: String, title: String) -> some View {
        if #available(iOS 26.0, *) {
            navigationSubtitle(subtitle)
        } else {
            toolbar {
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 1) {
                        Text(title)
                            .font(.headline)
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    /// 指令下发中时压暗并禁用，避免重复点击。
    func commandBusy(_ busy: Bool) -> some View {
        disabled(busy)
            .opacity(busy ? 0.55 : 1)
            .animation(.easeOut(duration: 0.2), value: busy)
    }
}
