import SwiftUI

/// Finite, native animations shared only by the Minimal launcher.
enum MinimalMotion {
    static let iconStagger = 0.065
    static let entrance = Animation.easeOut(duration: 0.27)
    static let settleSpring = Animation.spring(response: 0.40, dampingFraction: 0.77, blendDuration: 0)
    static let pressDown = Animation.easeOut(duration: 0.10)
    static let pressUp = Animation.spring(response: 0.33, dampingFraction: 0.56, blendDuration: 0)

    // Predictable timing with no injected velocity or overshoot on fast release.
    static let flickSettle = Animation.easeInOut(duration: 0.27)

    static func unit(_ value: CGFloat) -> CGFloat { min(1, max(0, value)) }

    static func boundedTravel(_ travel: CGFloat, range: CGFloat) -> CGFloat {
        guard range > 1 else { return 0 }
        return min(range + 16, max(-8, travel))
    }

    static func resistedTravel(_ travel: CGFloat, range: CGFloat) -> CGFloat {
        guard range > 1 else { return 0 }
        // Continuous at both edges, with a softer response as the pull grows.
        if travel < 0 { return -rubber(-travel, limit: 8) }
        if travel > range { return range + rubber(travel - range, limit: 16) }
        return travel
    }

    private static func rubber(_ excess: CGFloat, limit: CGFloat) -> CGFloat {
        let pull = excess * 0.32
        return limit * pull / (limit + pull)
    }

    // A reversal can finish with very little net displacement. A decisive
    // vertical release wins over the direction at the start of the drag.
    static func flickDestination(range: CGFloat, translation: CGFloat, predicted: CGFloat,
                                 velocity: CGFloat? = nil) -> Bool? {
        guard range > 1, translation.isFinite, predicted.isFinite else { return nil }
        if let velocity, velocity.isFinite, abs(velocity) >= 500 { return velocity > 0 }
        guard abs(translation) >= min(18, max(12, range * 0.025)) else { return nil }
        let projectedTravel = predicted - translation
        guard abs(projectedTravel) >= min(84, max(48, range * 0.14)),
              (projectedTravel > 0) == (translation > 0) else { return nil }
        return projectedTravel > 0
    }

    static func shouldOpen(wasOpen: Bool, start: CGFloat, range: CGFloat,
                           translation: CGFloat, predicted: CGFloat) -> Bool {
        guard range > 1 else { return wasOpen }
        // Blend a bounded projection with the real displacement. A slow pull
        // gets the original thresholds; a quick flick still has momentum.
        let momentum = min(70, max(-70, (predicted - translation) * 0.30))
        let destination = start + (translation + momentum) / range
        return destination > (wasOpen ? 0.75 : 0.25)
    }

    static func iconReveal(index: Int, panelProgress: CGFloat, gridHeight: CGFloat,
                           tileHeight: CGFloat, rowSpacing: CGFloat, topInset: CGFloat) -> CGFloat {
        let row = index / 4
        guard row > 0, panelProgress < 1 else { return 1 }
        let y = topInset + CGFloat(row) * (tileHeight + rowSpacing)
        let room = unit((gridHeight - y + 8) / tileHeight)
        let delay = CGFloat(Double(index % 4) * iconStagger / 0.32)
        let phased = unit((room - delay) / (1 - delay))
        // A compact screen may finish with only a partial row in view. Never
        // leave the rest hidden when the user starts to scroll the open drawer.
        let nearFull = unit((panelProgress - 0.87) / 0.13)
        let visible = max(phased, nearFull)
        return visible * visible * (3 - 2 * visible)
    }
}

struct MinimalDrawerDrag {
    let start: CGFloat
    let range: CGFloat
}

/// Only the drawer driver observes drag samples; the launcher keeps app data
/// outside that invalidation boundary.
final class MinimalDrawerMotionState: ObservableObject {
    @Published var progress: CGFloat = 0
    var presentedProgress: CGFloat = 0
}

struct MinimalDrawerDriver<Content: View>: View {
    @ObservedObject var state: MinimalDrawerMotionState
    @ViewBuilder var content: (CGFloat) -> Content

    var body: some View {
        MinimalDrawerSurface(progress: state.progress, content: content)
            .onPreferenceChange(MinimalDrawerProgressKey.self) { state.presentedProgress = $0 }
    }
}

private struct MinimalDrawerProgressKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

/// The drawer and feed use the same animated value, including spring overshoot.
private struct MinimalDrawerSurface<Content: View>: View, Animatable {
    var progress: CGFloat
    @ViewBuilder var content: (CGFloat) -> Content

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        content(progress).preference(key: MinimalDrawerProgressKey.self, value: progress)
    }
}

struct MinimalDrawerTileMotion {
    var progress: CGFloat
    var gridHeight: CGFloat
    var open: Bool

    // Fixed environment value: the changing viewport reveals already laid-out tiles.
    static let flick = Self(progress: 1, gridHeight: 0, open: false)
}

private struct MinimalDrawerMotionKey: EnvironmentKey {
    static let defaultValue = MinimalDrawerTileMotion(progress: 1, gridHeight: 0, open: false)
}

private struct MinimalMotionControlsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var minimalDrawerMotion: MinimalDrawerTileMotion {
        get { self[MinimalDrawerMotionKey.self] }
        set { self[MinimalDrawerMotionKey.self] = newValue }
    }

    var minimalMotionControls: Bool {
        get { self[MinimalMotionControlsKey.self] }
        set { self[MinimalMotionControlsKey.self] = newValue }
    }
}

struct MinimalEntrance: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let entered: Bool
    let delay: Double
    var distance: CGFloat = 9

    func body(content: Content) -> some View {
        let show = entered || reduceMotion
        content
            .offset(y: show ? 0 : distance)
            .opacity(show ? 1 : 0)
            .animation(reduceMotion ? nil : MinimalMotion.entrance.delay(delay), value: show)
    }
}

struct MinimalDrawerTileReveal: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let index: Int
    let entered: Bool
    let tileHeight: CGFloat
    let rowSpacing: CGFloat
    let topInset: CGFloat

    @ViewBuilder func body(content: Content) -> some View {
        if index < 4 {
            // The first row never reveals progressively. Keep its initial stagger
            // and let the parent scale the row without observing each drag sample.
            content.modifier(BloomBoxAliveEntrance(
                entranceEnabled: !reduceMotion, revealed: entered || reduceMotion,
                delay: 0.04 + Double(index % 4) * MinimalMotion.iconStagger,
                playfulStyle: nil, playfulActive: false))
        } else {
            content.modifier(MinimalRevealingTile(index: index, tileHeight: tileHeight,
                rowSpacing: rowSpacing, topInset: topInset))
        }
    }
}

private struct MinimalRevealingTile: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.minimalDrawerMotion) private var drawer
    let index: Int
    let tileHeight: CGFloat
    let rowSpacing: CGFloat
    let topInset: CGFloat

    func body(content: Content) -> some View {
        let reveal: CGFloat = reduceMotion || drawer.open ? 1 : MinimalMotion.iconReveal(
            index: index, panelProgress: drawer.progress, gridHeight: drawer.gridHeight,
            tileHeight: tileHeight, rowSpacing: rowSpacing, topInset: topInset)
        let slotDelay = Double(index % 4) * MinimalMotion.iconStagger
        let opening = drawer.open && !reduceMotion ?
            Animation.easeOut(duration: 0.18).delay(slotDelay) : nil
        return content
            .scaleEffect(0.93 + 0.07 * reveal, anchor: .top)
            .offset(y: 7 * (1 - reveal))
            .opacity(reveal)
            .animation(opening, value: drawer.open)
            .allowsHitTesting(reveal > 0.55)
    }
}

struct MinimalElasticPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var highlight = false
    var systemTint = false

    func makeBody(configuration: Configuration) -> some View {
        let squeezed = configuration.isPressed && !reduceMotion
        let style = squeezed ? MinimalMotion.pressDown : MinimalMotion.pressUp
        return Group {
            if systemTint { configuration.label.foregroundStyle(.tint) }
            else { configuration.label }
        }
        .overlay {
            if highlight {
                Circle()
                    .fill(LinearGradient(colors: [.white.opacity(0.26), .clear],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay { Circle().strokeBorder(.black.opacity(0.09), lineWidth: 1) }
                    .frame(width: 34, height: 34)
                    .opacity(configuration.isPressed ? 1 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .scaleEffect(x: squeezed ? 1.018 : 1, y: squeezed ? 0.935 : 1)
        .animation(reduceMotion ? nil : style, value: configuration.isPressed)
    }
}

struct MinimalDrawerHandleStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let tint: Color
    let dragging: Bool

    func makeBody(configuration: Configuration) -> some View {
        let held = !reduceMotion && (dragging || configuration.isPressed)
        return configuration.label
            .frame(width: 68, height: 30)
            .background {
                RoundedEdge(radius: 16, corners: [.bottomLeft, .bottomRight]).fill(tint)
                    .scaleEffect(x: held ? 1.13 : 1, y: 1)
                    .animation(reduceMotion ? nil : (held ? MinimalMotion.pressDown : MinimalMotion.pressUp),
                               value: held)
            }
            .contentShape(Rectangle())
    }
}

struct MinimalOptionalPress: ViewModifier {
    @Environment(\.minimalMotionControls) private var enabled
    var systemTint = false

    @ViewBuilder func body(content: Content) -> some View {
        if enabled {
            content.buttonStyle(MinimalElasticPress(systemTint: systemTint))
        } else if systemTint {
            content
        } else {
            content.buttonStyle(.plain)
        }
    }
}

struct MinimalHighlightEdges: ViewModifier {
    @Environment(\.minimalMotionControls) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 16.4, *), enabled && !reduceMotion {
            // Let UIScrollView own horizontal tracking/deceleration and bounce.
            content.scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        } else {
            content
        }
    }
}
