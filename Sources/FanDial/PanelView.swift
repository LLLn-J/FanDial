import FanCore
import SwiftUI

struct PanelView: View {
    static let width = 300.0
    let model: FanModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                TemperatureView(label: "CPU", value: model.temperatures?.cpu)
                TemperatureView(label: "GPU", value: model.temperatures?.gpu)
            }
            .padding(.bottom, 20)

            ForEach(model.fans, id: \.index) { fan in
                FanRow(model: model, fan: fan).padding(.bottom, 12)
            }

            Group {
                if model.helper == .ready { ModePicker(model: model) } else { InstallButton(model: model) }
            }
            .padding(.top, 8)
            .padding(.bottom, 16)

            HStack(spacing: 16) {
                Checkbox(label: "Linked", isOn: model.isLinked, action: model.toggleLinked)
                    .disabled(model.mode != .manual)
                    .opacity(model.mode == .manual ? 1 : 0.35)
                Checkbox(label: "Open at login", isOn: model.opensAtLogin, action: model.toggleOpensAtLogin)
                Spacer()
                Button { NSApp.terminate(nil) } label: {
                    Text("Quit").padding(.horizontal, 6).padding(.vertical, 3)
                }
                .buttonStyle(FlatButtonStyle())
                .padding(.trailing, -6)
            }
            .font(.system(size: 12))
        }
        .font(.system(size: 13))
        .foregroundStyle(Theme.ink)
        .padding(20)
        .frame(width: Self.width)
        .background(Theme.paper)
        .border(Theme.ink)
    }
}

private struct TemperatureView: View {
    let label: String
    let value: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(label)
            Text(value.map { "\(Int($0.rounded()))°" } ?? "–")
                .font(.system(size: 34, weight: .medium).monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct FanRow: View {
    let model: FanModel
    let fan: Fan

    var body: some View {
        let requested = model.requestedSpeed(of: fan)
        let isBoosted = model.isBoosted(fan)
        VStack(spacing: 2) {
            HStack {
                Text(name)
                Spacer()
                Text(speed(requested: isBoosted ? nil : requested))
                    .monospacedDigit()
                    .fontWeight(.medium)
                    .foregroundStyle(isBoosted ? Theme.heat : Theme.ink)
            }
            SpeedBar(
                label: name,
                measured: share(fan.speed),
                chosen: model.mode == .manual ? requested.map(share) : nil,
                isHot: isBoosted,
                onChange: { model.setLevel($0, of: fan) }
            )
        }
    }

    private var name: String {
        switch (model.fans.count, fan.index) {
        case (2, 0): "Left"
        case (2, 1): "Right"
        case (1, _): "Fan"
        default: "Fan \(fan.index + 1)"
        }
    }

    /// Shows where the fan is heading until it gets there.
    private func speed(requested: Double?) -> String {
        let measured = format((fan.speed / 10).rounded() * 10)
        guard let requested, abs(fan.speed - requested) > 150 else { return "\(measured) rpm" }
        return "\(measured) → \(format(requested)) rpm"
    }

    private func format(_ rpm: Double) -> String {
        rpm.formatted(.number.precision(.fractionLength(0)))
    }

    private func share(_ rpm: Double) -> Double {
        let range = fan.range
        return min(max((rpm - range.lowerBound) / (range.upperBound - range.lowerBound), 0), 1)
    }
}

private struct ModePicker: View {
    let model: FanModel

    var body: some View {
        HStack(spacing: 0) {
            ForEach(FanModel.Mode.allCases, id: \.self) { mode in
                let isSelected = model.activeMode == mode
                Button { model.select(mode) } label: {
                    Text(model.failed == mode ? "Failed" : name(mode))
                        .foregroundStyle(model.failed == mode ? Theme.heat : isSelected ? Theme.paper : Theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(FlatButtonStyle(isSelected: isSelected))
                .overlay(alignment: .leading) {
                    if mode != .auto { Rectangle().fill(Theme.ink).frame(width: 1) }
                }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .fontWeight(.medium)
        .border(Theme.ink)
    }

    private func name(_ mode: FanModel.Mode) -> String {
        switch mode {
        case .auto: "Auto"
        case .manual: "Manual"
        case .full: "Full"
        }
    }
}

private struct InstallButton: View {
    let model: FanModel

    var body: some View {
        Button(action: model.installHelper) {
            Text(title)
                .fontWeight(.medium)
                .foregroundStyle(model.helper == .failed ? Theme.heat : Theme.paper)
                .frame(maxWidth: .infinity, minHeight: 32)
        }
        .buttonStyle(FlatButtonStyle(isSelected: model.helper != .failed))
        .border(Theme.ink)
        .disabled(model.helper == .installing)
        .opacity(model.helper == .installing ? 0.5 : 1)
    }

    private var title: String {
        switch model.helper {
        case .installing: "Enabling…"
        case .failed: "Enabling failed"
        case .missing, .ready: "Enable fan control"
        }
    }
}
