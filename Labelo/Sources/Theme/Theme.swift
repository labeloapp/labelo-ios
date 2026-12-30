import SwiftUI
import UIKit

/// One idea runs through the app: an unknown thing is a blur, and touching it brings it into focus.
///
/// Each colour has one meaning.
/// - `focus` is the label itself and the thing you touch to get one.
/// - `ink` and `paper` are words and background.
/// - `warning` is a use-by date that needs attention, and always comes with a symbol and words.
enum Theme {
    static let focus = adaptive(light: 0x0B459C, dark: 0x0B459C, highContrast: 0x002C73)
    static let glow = adaptive(light: 0x2F7BDB, dark: 0x2F7BDB, highContrast: 0x002C73)
    static let ember = Color(hex: 0xF0A35E)
    static let paper = adaptive(light: 0xFFFFFF, dark: 0x000000)
    static let ink = adaptive(light: 0x0A0F1A, dark: 0xFFFFFF)
    /// A place to go, set apart from the paper only a little.
    static let tile = adaptive(light: 0xEEF2F9, dark: 0x1B212C)
    static let action = adaptive(light: 0x0B459C, dark: 0x8FBEFF, highContrast: nil)
    static let warning = Color(hex: 0xFFD23F)
    static let warningText = adaptive(light: 0x8A3B00, dark: 0xFFD23F)

    /// Removing something for good.
    static let danger = adaptive(light: 0xA3141E, dark: 0xFF9A9A)

    static let cornerRadius: CGFloat = 22
    static let buttonHeight: CGFloat = 64

    /// The blur clearing. Short, so it never holds up the answer.
    static let focusing = Animation.easeOut(duration: 0.35)

    private static func adaptive(light: UInt32, dark: UInt32, highContrast: UInt32? = nil) -> Color {
        Color(UIColor { traits in
            if traits.accessibilityContrast == .high, let highContrast { return UIColor(hex: highContrast) }
            return UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1
        )
    }
}

extension Color {
    init(hex: UInt32) { self.init(UIColor(hex: hex)) }
}

/// The big, plain buttons used everywhere in Labelo.
struct BigButtonStyle: ButtonStyle {
    enum Kind { case filled, outlined, onLabel, onLabelQuiet }

    let kind: Kind
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title3.weight(.bold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: Theme.buttonHeight)
            .foregroundStyle(foreground)
            .background(background, in: .rect(cornerRadius: Theme.cornerRadius))
            .overlay {
                RoundedRectangle(cornerRadius: Theme.cornerRadius).strokeBorder(border, lineWidth: 2)
            }
            .contentShape(.rect(cornerRadius: Theme.cornerRadius))
            .opacity(configuration.isPressed ? 0.7 : isEnabled ? 1 : 0.5)
    }

    private var foreground: Color {
        switch kind {
        case .filled, .onLabelQuiet: .white
        case .outlined: Theme.ink
        case .onLabel: Color(hex: 0x06255A)
        }
    }

    private var background: Color {
        switch kind {
        case .filled: Theme.focus
        case .onLabel: .white
        case .outlined, .onLabelQuiet: .clear
        }
    }

    private var border: Color {
        switch kind {
        case .outlined: Theme.ink
        case .onLabelQuiet: .white
        case .filled, .onLabel: .clear
        }
    }
}

/// A switch that works wherever the row is touched, not only on the switch itself.
struct WholeRowToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 16) {
                configuration.label.frame(maxWidth: .infinity, alignment: .leading)
                Toggle(isOn: configuration.$isOn) { configuration.label }
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .allowsHitTesting(false)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch)
        }
    }
}

extension ToggleStyle where Self == WholeRowToggleStyle {
    static var wholeRow: WholeRowToggleStyle { WholeRowToggleStyle() }
}

/// A quieter choice shown as words alone, with a full-size touch area.
struct TextButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title3.weight(.semibold))
            .underline()
            .multilineTextAlignment(.center)
            .foregroundStyle(configuration.role == .destructive ? Theme.danger : Theme.action)
            .frame(maxWidth: .infinity, minHeight: 52)
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

extension ButtonStyle where Self == TextButtonStyle {
    static var words: TextButtonStyle { TextButtonStyle() }
}

extension ButtonStyle where Self == BigButtonStyle {
    static func big(_ kind: BigButtonStyle.Kind) -> BigButtonStyle { BigButtonStyle(kind: kind) }
}
