// SPDX-License-Identifier: MIT

import Foundation

/// Assembles the diagnostics report shown in the diagnostics window and
/// copied to the clipboard for issue reports.
struct DiagnosticsReport {
    let backend: ChargeLimitBackend
    let status: BatteryStatus
    let health: BatteryHealth
    let probe: BackendProbe?

    func text() -> String {
        var lines: [String] = []
        lines.append("Save battery Diagnostics")
        lines.append(String(repeating: "-", count: 32))
        lines.append("App version: \(SystemInfo.appVersion)")
        lines.append("OS: \(SystemInfo.osVersionString) (\(SystemInfo.osBuild))")
        lines.append("Chip: \(SystemInfo.chipName)")
        lines.append("Model: \(SystemInfo.modelIdentifier)")
        lines.append(String(repeating: "-", count: 32))
        lines.append("Backend: \(L10n.t(backend.displayNameKey))")
        lines.append("Backend detail: \(backend.detail)")
        lines.append("Limit setting: \(backend.supportsLimitSetting ? "available" : "unavailable")")

        let limit = backend.currentLimit()
        let limitText: String
        if let limit {
            limitText = "\(limit)%"
        } else {
            limitText = "not set (=100%)"
        }
        lines.append("Active charge limit: \(limitText)")

        if let probe {
            lines.append("Native limit OS support: \(probe.nativeLimitSupportedOS ? "yes" : "no")")
            lines.append("Shortcut installed: \(probe.shortcutInstalled ? "yes" : "no") (\"\(probe.shortcutName)\")")
        }

        lines.append(String(repeating: "-", count: 32))
        if let percent = status.percent {
            lines.append("Battery: \(percent)%")
        } else {
            lines.append("Battery: n/a")
        }
        switch status.source {
        case .acPower:
            lines.append("Power: AC connected")
        case .battery:
            lines.append("Power: on battery")
        case .unknown:
            lines.append("Power: unknown")
        }
        if let cycle = health.cycleCount {
            lines.append("Cycle count: \(cycle)")
        }
        if let maxPercent = health.maxCapacityPercent {
            lines.append("Battery capacity: \(maxPercent)% of design")
        }
        if let external = health.externalChargeCapable {
            lines.append("External charge capable: \(external ? "yes" : "no")")
        }
        return lines.joined(separator: "\n")
    }
}
