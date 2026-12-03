import SwiftUI

/// 液态玻璃的兼容层。
///
/// `glassEffect` / `GlassEffectContainer` / `.buttonStyle(.glass)` 这一整套都是 iOS 26 起才有的，
/// 而 app 的部署目标是 iOS 18。直接写在各个页面里会到处散落 `if #available`，
/// 所以把分支收在这一个文件里：调用点只认 `leapGlass` 系列，跑在哪个系统上由这里决定。
///
/// 降级方案是毛玻璃（`.ultraThinMaterial`）+ 手描边缘线。它换不来折射和形变，
/// 但保住了"底下的内容能透上来"这一条——`LeapBackground` 的光晕正是给这个用的。

// MARK: - 玻璃材质描述

/// `Glass` 本身带 iOS 26 标注，没法出现在跨版本的函数签名里，这里做一份等价的描述，
/// 到了 iOS 26 再翻译成真的 `Glass`。
struct LeapGlass {
    var tintColor: Color?
    var isInteractive = false

    static let regular = LeapGlass()

    func tint(_ color: Color) -> LeapGlass {
        var copy = self
        copy.tintColor = color
        return copy
    }

    func interactive() -> LeapGlass {
        var copy = self
        copy.isInteractive = true
        return copy
    }

    @available(iOS 26.0, *)
    fileprivate var system: Glass {
        var glass = Glass.regular
        if let tintColor { glass = glass.tint(tintColor) }
        if isInteractive { glass = glass.interactive() }
        return glass
    }
}

// MARK: - 视图修饰

extension View {
    /// 卡片底。**3.32 特斯拉化：玻璃全面退役，一律实底。**
    ///
    /// 特斯拉 App 的卡片是哑光的深灰/纯白实底 + 大圆角，靠**明度差**和一圈极细描边
    /// 立层次，不靠折射。玻璃那套「透出背景光」的前提（背景有光晕）也一并拆掉了
    /// （见 `LeapBackground`），留着玻璃只会让卡片和画布糊成一片。
    ///
    /// 函数名不改：全 App 二十多处调用点都认这个名字，改名的收益配不上风险。
    /// `tint` 保留——状态胶囊还要用它给实底染一层淡淡的状态色。
    func leapGlass(_ glass: LeapGlass = .regular, in shape: some Shape) -> some View {
        background {
            ZStack {
                shape.fill(LeapStyle.surface)
                if let tintColor = glass.tintColor {
                    shape.fill(tintColor)
                }
            }
        }
        .overlay {
            shape.stroke(LeapStyle.glassEdge, lineWidth: 0.8)
        }
    }

    /// 历史上是 `glassEffectID`（玻璃融合时标识谁跟谁是一块）。
    /// 3.32 玻璃退役后没有意义了，原样透传，调用点不用动。
    func leapGlassID(_ id: some Hashable & Sendable, in namespace: Namespace.ID) -> some View {
        self
    }

    /// 主按钮 / 次按钮。3.32 起也是实底：主按钮 = 强调色胶囊白字，
    /// 次按钮 = 卡片底胶囊 + 描边。两个系统版本同一套，不再分 iOS 26 与否。
    /// 调用点的 `.tint(...)` 照旧生效。
    func leapGlassButton(prominent: Bool = false) -> some View {
        buttonStyle(LeapFlatButtonStyle(prominent: prominent))
    }
}

// MARK: - 容器

/// 历史上是 `GlassEffectContainer` 的跨版本版本（把多块玻璃融成一条）。
/// 3.32 玻璃退役后不再有融合可言，纯透传；保留类型是为了调用点不用动。
struct LeapGlassContainer<Content: View>: View {
    var spacing: CGFloat
    @ViewBuilder var content: Content

    var body: some View {
        content
    }
}

// MARK: - 实底按钮样式

/// 3.32 特斯拉化后的统一按钮样式。形状固定胶囊，和旧版保持一致。
private struct LeapFlatButtonStyle: ButtonStyle {
    var prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        LeapFlatButtonBody(
            prominent: prominent,
            isPressed: configuration.isPressed,
            label: configuration.label
        )
    }
}

/// 单拎一层 View 是为了读 `isEnabled`：`ButtonStyle` 本身不是 View，拿不到环境值。
private struct LeapFlatButtonBody<Label: View>: View {
    @Environment(\.isEnabled) private var isEnabled
    var prominent: Bool
    var isPressed: Bool
    var label: Label

    var body: some View {
        label
            .foregroundStyle(prominent ? AnyShapeStyle(.white) : AnyShapeStyle(.tint))
            .background {
                if prominent {
                    Capsule().fill(.tint)
                } else {
                    ZStack {
                        Capsule().fill(LeapStyle.surface)
                    }
                }
            }
            .overlay {
                if !prominent {
                    Capsule().stroke(LeapStyle.glassEdge, lineWidth: 0.8)
                }
            }
            .contentShape(.capsule)
            .opacity(isEnabled ? (isPressed ? 0.72 : 1) : 0.4)
            .animation(.easeOut(duration: 0.15), value: isPressed)
    }
}
