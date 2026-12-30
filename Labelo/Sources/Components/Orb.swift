import SwiftUI

/// The blurred light from the app icon. It stands for a thing nobody has named yet.
///
/// It behaves a little like something living: it breathes, its currents never repeat, it looks around,
/// it feels a touch where it lands, and it gathers itself while it searches.
struct Orb: View {
    /// While scanning, the light gathers and quickens.
    var isSearching = false
    var isPressed = false
    /// Where it was last touched, in its own space.
    var touch: Touch?
    /// Something covers it, so there is nobody to move for.
    var isCovered = false

    struct Touch: Equatable {
        let place: CGPoint
        let time = Date.now
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast
    @State private var life = Life()
    @State private var isVisible = false
    @State private var isSavingPower = ProcessInfo.processInfo.isLowPowerModeEnabled

    private var isStill: Bool { reduceMotion || isSavingPower }

    var body: some View {
        Group {
            if contrast == .increased {
                GeometryReader { geometry in
                    Circle()
                        .fill(Theme.focus)
                        .frame(width: min(geometry.size.width, geometry.size.height) * 0.84)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                TimelineView(.animation(minimumInterval: 1 / 60, paused: isStill || isCovered || !isVisible)) { timeline in
                    light(at: timeline.date)
                }
            }
        }
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
        .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)) { _ in
            isSavingPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        .accessibilityHidden(true)
    }

    /// Room around the sphere for the light it gives off.
    private static let margin: CGFloat = 60

    private func light(at date: Date) -> some View {
        GeometryReader { geometry in
            let size = geometry.size
            let radius = min(size.width, size.height) * 0.42
            let now = life.moment(at: date, isSearching: isSearching, isPressed: isPressed, isStill: isStill)
            let felt: (x: Double, y: Double, age: Double) = touch.map { touch in
                (x: (touch.place.x - size.width / 2) / radius, y: (touch.place.y - size.height / 2) / radius,
                 age: isStill ? -1 : date.timeIntervalSince(touch.time))
            } ?? (x: 0, y: 0, age: -1)
            Rectangle()
                .fill(.white)
                .padding(-Self.margin)
                .colorEffect(ShaderLibrary.orb(
                    .float2(size.width / 2, size.height / 2),
                    .float(radius * now.scale),
                    .float(now.phase),
                    .float(now.focus),
                    .float2(now.gaze),
                    .float3(felt.x, felt.y, felt.age),
                    .color(Theme.focus), .color(Theme.glow), .color(Theme.ember)
                ))
        }
        .allowsHitTesting(false)
    }
}

extension Orb {
    /// Carries the sphere from one frame to the next, so a change of mood never makes it jump.
    @MainActor
    final class Life {
        struct Moment: Equatable {
            var phase = 3.0
            var focus = 0.0
            var gaze = CGPoint.zero
            var scale = 1.0
        }

        private(set) var moment = Moment()
        private var last: Date?
        private var breath = 0.0
        private var target = CGPoint.zero
        private var nextLook = 0.0
        private var age = 0.0

        func moment(at date: Date, isSearching: Bool, isPressed: Bool, isStill: Bool) -> Moment {
            let focus = isPressed ? 1 : isSearching ? 0.85 : 0.0
            guard !isStill else { return Moment(focus: focus) }
            // After a pause it carries on from where it was.
            let step = min(max(date.timeIntervalSince(last ?? date), 0), 0.05)
            last = date
            age += step

            func approach(_ value: Double, _ goal: Double, _ speed: Double) -> Double { value + (goal - value) * (1 - exp(-speed * step)) }
            moment.focus = approach(moment.focus, focus, isPressed ? 14 : 4)
            moment.phase += step * (0.55 + moment.focus * 1.5)

            // Now and then something else catches its attention. While searching it looks ahead.
            if age >= nextLook {
                nextLook = age + .random(in: 1.8...4.5)
                let angle = Double.random(in: 0...(2 * .pi)), distance = Double.random(in: 0.03...0.17)
                target = CGPoint(x: cos(angle) * distance, y: sin(angle) * distance)
            }
            let look = isSearching ? CGPoint(x: 0, y: -0.12) : target
            moment.gaze = CGPoint(x: approach(moment.gaze.x, look.x, 1.6), y: approach(moment.gaze.y, look.y, 1.6))

            // In a little faster than out, and faster when it is busy.
            breath += step * (0.22 + moment.focus * 0.55)
            let wave = sin(2 * .pi * breath)
            moment.scale = 0.965 + 0.03 * sin(2 * .pi * breath + 0.35 * wave) - 0.035 * moment.focus
            return moment
        }
    }
}

/// A button that is the sphere, with words on it.
struct OrbButton<Words: View>: View {
    var isSearching = false
    var isCovered = false
    let action: () -> Void
    @ViewBuilder let words: Words
    @State private var touch: Orb.Touch?

    var body: some View {
        Button(action: action) { words }
            .buttonStyle(Style(isSearching: isSearching, isCovered: isCovered, touch: touch))
            .simultaneousGesture(SpatialTapGesture().onEnded { touch = .init(place: $0.location) })
    }

    private struct Style: ButtonStyle {
        let isSearching: Bool
        let isCovered: Bool
        let touch: Orb.Touch?

        func makeBody(configuration: Configuration) -> some View {
            ZStack {
                Orb(isSearching: isSearching, isPressed: configuration.isPressed, touch: touch, isCovered: isCovered)
                configuration.label
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(.rect)
            .sensoryFeedback(.impact(flexibility: .soft), trigger: configuration.isPressed) { _, isPressed in isPressed }
        }
    }
}

/// Clears from a blur when it first appears, or fades with Reduce Motion on.
private struct ComesIntoFocus: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isSharp = false

    func body(content: Content) -> some View {
        content
            .blur(radius: isSharp || reduceMotion ? 0 : 28)
            .opacity(isSharp ? 1 : 0.2)
            .onAppear { withAnimation(Theme.focusing) { isSharp = true } }
    }
}

extension View {
    func comesIntoFocus() -> some View { modifier(ComesIntoFocus()) }
}
