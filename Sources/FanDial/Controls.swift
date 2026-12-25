import SwiftUI

enum Theme {
    static let paper = dynamic(light: 0xFAF8F2, dark: 0x1B1A17)
    static let ink = dynamic(light: 0x1B1A17, dark: 0xECE8DE)
    static let heat = dynamic(light: 0xC8500F, dark: 0xF08A3C)

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            let channel = { (shift: UInt32) in CGFloat(hex >> shift & 0xFF) / 255 }
            return NSColor(srgbRed: channel(16), green: channel(8), blue: channel(0), alpha: 1)
        })
    }
}

/// Fills with a fan's measured speed. While the speed is adjustable, a handle marks the chosen one.
struct SpeedBar: View {
    let label: String
    let measured: Double
    let chosen: Double?
    let isHot: Bool
    let onChange: (Double) -> Void

    private let handleWidth = 6.0
    private let gap = 2.0

    var body: some View {
        GeometryReader { geometry in
            let travel = geometry.size.width - handleWidth
            ZStack(alignment: .leading) {
                Rectangle()
                    .fill(Theme.ink.opacity(0.14))
                    .frame(height: 8)
                Rectangle()
                    .fill(isHot ? Theme.heat : Theme.ink)
                    .frame(width: handleWidth / 2 + travel * measured, height: 8)
                    .animation(.linear(duration: 0.8), value: measured)
                if let chosen {
                    Rectangle()
                        .fill(Theme.ink)
                        .frame(width: handleWidth, height: 24)
                        .padding(.horizontal, gap)
                        .background(Theme.paper)
                        .offset(x: travel * chosen - gap)
                }
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0).onChanged { drag in
                    onChange((drag.location.x - handleWidth / 2) / travel)
                },
                isEnabled: chosen != nil
            )
        }
        .frame(height: 24)
        .accessibilityRepresentation {
            Slider(value: Binding(get: { chosen ?? measured }, set: { onChange($0) })) { Text(label) }
                .disabled(chosen == nil)
        }
    }
}

/// Flat button. Selected ones are inverted.
struct FlatButtonStyle: ButtonStyle {
    var isSelected = false

    func makeBody(configuration: Configuration) -> some View {
        FlatButtonBody(configuration: configuration, isSelected: isSelected)
    }

    private struct FlatButtonBody: View {
        let configuration: Configuration
        let isSelected: Bool
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .foregroundStyle(isSelected ? Theme.paper : Theme.ink)
                .background(isSelected ? Theme.ink : Theme.ink.opacity(tint))
                .contentShape(Rectangle())
                .onHover { isHovered = $0 }
        }

        private var tint: Double {
            configuration.isPressed ? 0.22 : isHovered ? 0.08 : 0
        }
    }
}

struct Checkbox: View {
    let label: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Rectangle()
                    .strokeBorder(Theme.ink, lineWidth: 1)
                    .overlay { if isOn { Rectangle().fill(Theme.ink).padding(3) } }
                    .frame(width: 13, height: 13)
                Text(label)
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.ink)
        .accessibilityRepresentation {
            Toggle(label, isOn: Binding(get: { isOn }, set: { _ in action() }))
        }
    }
}
