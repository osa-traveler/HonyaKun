import SwiftUI

/// Dark by default so the screen does not disturb a lecture hall. Blue listens; orange speaks.
enum Theme {
    static let background = Color(red: 0.071, green: 0.086, blue: 0.106)
    static let panel = Color(red: 0.114, green: 0.137, blue: 0.165)
    static let line = Color(red: 0.29, green: 0.333, blue: 0.38)
    static let text = Color(red: 0.953, green: 0.961, blue: 0.969)
    static let muted = Color(red: 0.663, green: 0.702, blue: 0.741)
    static let listen = Color(red: 0.549, green: 0.784, blue: 1)
    static let speak = Color(red: 1, green: 0.722, blue: 0.4)
}

extension Mode {
    var number: String {
        switch self {
        case .recordEnglish: "①"
        case .hearJapanese: "②"
        case .sayEnglish: "③"
        case .japaneseMemo: "④"
        }
    }

    var title: String {
        switch self {
        case .recordEnglish: String(localized: "Record English")
        case .hearJapanese: String(localized: "Hear in Japanese")
        case .sayEnglish: String(localized: "Say in English")
        case .japaneseMemo: String(localized: "Japanese memo")
        }
    }

    var detail: String {
        switch self {
        case .recordEnglish: String(localized: "English captions only")
        case .hearJapanese: String(localized: "Translate and read aloud")
        case .sayEnglish: String(localized: "Speak, then show English")
        case .japaneseMemo: String(localized: "Your own thoughts")
        }
    }

    var activity: String {
        switch self {
        case .recordEnglish: String(localized: "Recording English")
        case .hearJapanese: String(localized: "Translating into Japanese")
        case .sayEnglish: String(localized: "Listening to your Japanese")
        case .japaneseMemo: String(localized: "Taking a Japanese memo")
        }
    }

    var color: Color { isListening ? Theme.listen : Theme.speak }
}

struct ModeButton: View {
    let mode: Mode
    var isSelected = false
    var title: String?
    var detail: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: "\(mode.number) \(title ?? mode.title)")
                    .font(.headline)
                    .foregroundStyle(mode.color)
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: detail ?? mode.detail)
                        .font(.caption)
                        .foregroundStyle(isSelected ? Theme.text : Theme.muted)
                    Spacer(minLength: 0)
                    if isSelected {
                        Image(systemName: "checkmark").font(.headline).foregroundStyle(mode.color)
                    }
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 84, maxHeight: .infinity, alignment: .leading)
            .background(isSelected ? mode.color.opacity(0.2) : Theme.panel, in: .rect(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(isSelected ? mode.color : Theme.line, lineWidth: isSelected ? 3 : 1)
            }
            .contentShape(.rect(cornerRadius: 16))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityIdentifier("mode.\(mode.rawValue)")
    }
}

/// The 2×2 layout. Rows share a height, and labels wrap instead of being cut off.
struct ModeGrid<Content: View>: View {
    @ViewBuilder let button: (Mode) -> Content

    var body: some View {
        Grid(horizontalSpacing: 8, verticalSpacing: 8) {
            GridRow { button(.recordEnglish); button(.hearJapanese) }
            GridRow { button(.sayEnglish); button(.japaneseMemo) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct OutlineButtonStyle: ButtonStyle {
    var fill = Color.clear
    var foreground = Theme.text
    var border = Theme.line
    var minHeight: CGFloat = 46
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(foreground)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: minHeight)
            .background(fill, in: .rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(border) }
            .contentShape(.rect(cornerRadius: 12))
            .opacity(!isEnabled ? 0.45 : configuration.isPressed ? 0.7 : 1)
    }
}
