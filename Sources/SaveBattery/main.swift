// SPDX-License-Identifier: MIT

import AppKit

// CLI mode: print the same diagnostics report the UI shows and exit.
// Useful for issue reports and automated verification.
let arguments = CommandLine.arguments
if arguments.contains("--print-diagnostics") {
    let probe = BackendSelector.probe(
        shortcutName: Settings.shortcutName,
        shortcutsInstalled: ShortcutsChargeLimitBackend.isShortcutInstalled(
            named: Settings.shortcutName
        )
    )
    let backend = BackendSelector.selectBackend(for: probe)
    let report = DiagnosticsReport(
        backend: backend,
        status: PowerMonitor.readStatus() ?? .unknown,
        health: PowerMonitor.readHealth(),
        probe: probe
    )
    print(report.text())
    exit(0)
}

// Menu bar resident app. The accessory policy keeps the app out of the Dock
// before any window is created, so the user never sees a Dock icon at all.
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
