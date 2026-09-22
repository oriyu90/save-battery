// SPDX-License-Identifier: MIT

import Foundation

/// Charge limit options match the Apple native charge limit feature
/// (macOS 26.4+), which supports 80–100 % in 5 % steps.
enum ChargeLimitOption: Int, CaseIterable {
    case p80 = 80
    case p85 = 85
    case p90 = 90
    case p95 = 95
    case p100 = 100
}

enum BackendError: Error {
    case notSupported(reason: String)
    case processFailure(ProcessError)
    case verificationFailed
}

/// Abstraction over the actual charging-control mechanism.
///
/// Per the project plan, the backend is chosen by capability probing rather
/// than by OS version alone, so a future point release that changes the
/// control path only changes this layer.
protocol ChargeLimitBackend {
    /// Localization key describing the backend, shown in menus/diagnostics.
    var displayNameKey: String { get }
    /// True when the backend can actually apply a charge limit.
    var supportsLimitSetting: Bool { get }
    /// A short human-readable detail line (raw, untranslated).
    var detail: String { get }
    /// Current active limit in percent, or nil when the OS reports none set
    /// (no limit set means the battery charges to 100 %).
    func currentLimit() -> Int?
    /// Applies a new charge limit. Called on a background queue.
    func setLimit(_ percent: Int) -> Swift.Result<Int, BackendError>
}

/// Fallback backend used when no controllable path is available. The app
/// keeps running in a read-only monitoring state instead of breaking.
struct ReadOnlyBackend: ChargeLimitBackend {
    let displayNameKey = "backend.readOnly"
    let supportsLimitSetting = false
    let detail: String

    init(reason: String) {
        detail = reason
    }

    func currentLimit() -> Int? {
        ChargeLimitReader.currentLimit()
    }

    func setLimit(_ percent: Int) -> Swift.Result<Int, BackendError> {
        .failure(.notSupported(reason: detail))
    }
}

/// Primary backend on macOS 26.4+: drives Apple's native charge limit through
/// the user's Shortcuts automation. Apple's Shortcuts action holds the
/// (private) entitlement for the SOC-limit mechanism, so this app itself never
/// touches private APIs or privileged helpers.
final class ShortcutsChargeLimitBackend: ChargeLimitBackend {
    let displayNameKey = "backend.shortcuts"
    let supportsLimitSetting = true

    /// Name of the user-created shortcut that wraps the
    /// "Set Battery Charge Limit" action.
    let shortcutName: String
    private(set) var detail: String

    init(shortcutName: String) {
        self.shortcutName = shortcutName
        self.detail = "shortcuts run \"\(shortcutName)\""
    }

    func currentLimit() -> Int? {
        ChargeLimitReader.currentLimit()
    }

    func setLimit(_ percent: Int) -> Swift.Result<Int, BackendError> {
        let runResult = ProcessRunner.run(
            executablePath: Self.shortcutsPath,
            arguments: ["run", shortcutName, "--input-path", "-"],
            input: "\(percent)",
            timeout: 30
        )
        switch runResult {
        case .failure(let error):
            return .failure(.processFailure(error))
        case .success:
            // Best-effort verification via the public pmset read path.
            Thread.sleep(forTimeInterval: 0.5)
            if let applied = ChargeLimitReader.currentLimit() {
                if applied != percent {
                    return .failure(.verificationFailed)
                }
                return .success(percent)
            }
            // Output could not be parsed; assume success but leave a note.
            detail = "applied (unverified): \(percent)"
            return .success(percent)
        }
    }

    static let shortcutsPath = "/usr/bin/shortcuts"

    /// Returns true when a shortcut with the configured name is installed.
    static func isShortcutInstalled(named name: String) -> Bool {
        let result = ProcessRunner.run(
            executablePath: shortcutsPath,
            arguments: ["list"],
            timeout: 10
        )
        guard case .success(let output) = result else { return false }
        return output.stdout.split(separator: "\n").contains {
            $0.trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(name) == .orderedSame
        }
    }
}

/// Reads the active battery charge limit via the public `pmset` CLI.
enum ChargeLimitReader {
    static let pmsetPath = "/usr/bin/pmset"

    /// Returns the limit in percent, or nil when no limit is set / output is
    /// unreadable. "No limit set" is reported as nil; the UI treats nil as 100.
    static func currentLimit() -> Int? {
        let result = ProcessRunner.run(
            executablePath: pmsetPath,
            arguments: ["-g", "battlimit"],
            timeout: 10
        )
        guard case .success(let output) = result else { return nil }
        return parseBatteryChargeLimit(from: output.stdout)
    }

    /// Pure parser, unit-tested. Handles the observed "No battery level
    /// limits set" output plus limit lines that carry a percentage value.
    static func parseBatteryChargeLimit(from text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.range(of: "no battery level limit", options: .caseInsensitive) != nil {
            return nil
        }
        // Extract the first plausible limit percentage (80...100) from the
        // output. Restricting the range avoids picking up unrelated numbers
        // such as timestamps or serials.
        let scanner = Scanner(string: trimmed)
        scanner.charactersToBeSkipped = CharacterSet.decimalDigits.inverted
        while !scanner.isAtEnd {
            if let value = scanner.scanInt(), (80...100).contains(value) {
                return value
            }
            _ = scanner.scanInt()
        }
        return nil
    }
}

// MARK: - Backend selection

/// Capability probe results used by `BackendSelector`.
struct BackendProbe {
    let osMajor: Int
    let osMinor: Int
    let osPatch: Int
    let nativeLimitSupportedOS: Bool
    let shortcutInstalled: Bool
    let shortcutName: String
}

enum BackendSelector {
    /// The native charge limit feature requires macOS 26.4 or later on
    /// Apple Silicon Macs.
    static func isNativeLimitSupportedOS(major: Int, minor: Int, patch: Int) -> Bool {
        if major > 26 { return true }
        if major == 26 {
            if minor > 4 { return true }
            return minor == 4
        }
        return false
    }

    static func probe(shortcutName: String, shortcutsInstalled: Bool) -> BackendProbe {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        return BackendProbe(
            osMajor: version.majorVersion,
            osMinor: version.minorVersion,
            osPatch: version.patchVersion,
            nativeLimitSupportedOS: isNativeLimitSupportedOS(
                major: version.majorVersion,
                minor: version.minorVersion,
                patch: version.patchVersion
            ),
            shortcutInstalled: shortcutsInstalled,
            shortcutName: shortcutName
        )
    }

    static func selectBackend(for probe: BackendProbe) -> ChargeLimitBackend {
        if probe.nativeLimitSupportedOS && probe.shortcutInstalled {
            return ShortcutsChargeLimitBackend(shortcutName: probe.shortcutName)
        }
        var reason = ""
        if !probe.nativeLimitSupportedOS {
            reason = "macOS < 26.4"
        } else if !probe.shortcutInstalled {
            reason = "shortcut not found: \(probe.shortcutName)"
        }
        return ReadOnlyBackend(reason: reason)
    }
}
