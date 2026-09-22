// SPDX-License-Identifier: MIT

import AppKit
import ServiceManagement

/// Owns the status bar item, the backend lifecycle, and the app's windows.
///
/// Everything runs in this single process: power state is watched with
/// event-driven IOKit notifications, and charge-limit changes are delegated to
/// the selected backend. All backend work happens on a serial background
/// queue; the main thread only renders state.
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private let monitor = PowerMonitor()
    private let workQueue = DispatchQueue(label: "dev.studiorizi.savebattery.backend")

    private var status = BatteryStatus.unknown
    private var backend: ChargeLimitBackend = ReadOnlyBackend(reason: "probing")
    private var probe: BackendProbe?
    private var currentLimit: Int?
    private var isApplyingLimit = false

    private var diagnosticsWindow: DiagnosticsWindowController?
    private var guideWindow: GuideWindowController?

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem = item

        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu

        monitor.onUpdate = { [weak self] newStatus in
            self?.status = newStatus
            self?.updateTitle()
        }
        monitor.start()

        updateTitle()
        probeBackend()
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor.stop()
    }

    // MARK: - Backend probing

    private func probeBackend() {
        workQueue.async { [weak self] in
            guard let self else { return }
            let name = Settings.shortcutName
            let installed = ShortcutsChargeLimitBackend.isShortcutInstalled(named: name)
            let newProbe = BackendSelector.probe(shortcutName: name, shortcutsInstalled: installed)
            let newBackend = BackendSelector.selectBackend(for: newProbe)
            let limit = newBackend.currentLimit()

            DispatchQueue.main.async {
                self.probe = newProbe
                self.backend = newBackend
                self.currentLimit = limit
                self.updateTitle()
            }
        }
    }

    // MARK: - Status item rendering

    private func updateTitle() {
        guard let item = statusItem else { return }

        var symbolName = status.symbolName
        var titleParts: [String] = []
        if let percent = status.percent {
            titleParts.append("\(percent)%")
        } else {
            titleParts.append("--%")
        }
        if backend.displayNameKey == "backend.readOnly" {
            titleParts.append("R")
        }

        let button = item.button
        button?.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
        if button?.image == nil {
            symbolName = "battery.50"
            button?.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)
        }
        button?.image?.size = NSSize(width: 18, height: 18)
        button?.title = " " + titleParts.joined(separator: " ")
        button?.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    }

    // MARK: - Menu construction

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        buildMenu(menu)
    }

    private func buildMenu(_ menu: NSMenu) {
        // Header: battery state.
        let header = NSMenuItem(title: statusText(), action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)

        let backendLine = NSMenuItem(
            title: L10n.f("menu.backendLine", L10n.t(backend.displayNameKey)),
            action: nil,
            keyEquivalent: ""
        )
        backendLine.isEnabled = false
        menu.addItem(backendLine)

        if let limit = currentLimit {
            let limitLine = NSMenuItem(
                title: L10n.f("menu.currentLimit", limit),
                action: nil,
                keyEquivalent: ""
            )
            limitLine.isEnabled = false
            menu.addItem(limitLine)
        }

        menu.addItem(.separator())

        // Charge limit section.
        let limitHeader = NSMenuItem(title: L10n.t("menu.chargeLimit"), action: nil, keyEquivalent: "")
        limitHeader.isEnabled = false
        menu.addItem(limitHeader)

        for option in ChargeLimitOption.allCases {
            let title = L10n.f("menu.limitPercent", option.rawValue)
            let item = NSMenuItem(title: title, action: #selector(setLimitAction(_:)), keyEquivalent: "")
            item.target = self
            item.tag = option.rawValue
            item.isEnabled = backend.supportsLimitSetting && !isApplyingLimit
            if currentLimit == option.rawValue {
                item.state = .on
            }
            menu.addItem(item)
        }

        let chargeToFull = NSMenuItem(
            title: L10n.t("menu.chargeToFull"),
            action: #selector(chargeToFullAction),
            keyEquivalent: ""
        )
        chargeToFull.target = self
        chargeToFull.isEnabled = backend.supportsLimitSetting && !isApplyingLimit
        menu.addItem(chargeToFull)

        menu.addItem(.separator())

        let diagnostics = NSMenuItem(
            title: L10n.t("menu.diagnostics"),
            action: #selector(openDiagnostics),
            keyEquivalent: ""
        )
        diagnostics.target = self
        menu.addItem(diagnostics)

        let guide = NSMenuItem(
            title: L10n.t("menu.setup"),
            action: #selector(openGuide),
            keyEquivalent: ""
        )
        guide.target = self
        menu.addItem(guide)

        let launchAtLogin = NSMenuItem(
            title: L10n.t("menu.launchAtLogin"),
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        launchAtLogin.target = self
        launchAtLogin.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(launchAtLogin)

        menu.addItem(.separator())

        let quit = NSMenuItem(
            title: L10n.t("menu.quit"),
            action: #selector(quitAction),
            keyEquivalent: "q"
        )
        quit.target = self
        menu.addItem(quit)
    }

    private func statusText() -> String {
        let percent = status.percent ?? -1
        if percent < 0 {
            return L10n.t("menu.status.unavailable")
        }
        if status.isCharging {
            return L10n.f("menu.status.charging", percent)
        }
        switch status.source {
        case .acPower:
            return status.isCharged
                ? L10n.f("menu.status.charged", percent)
                : L10n.f("menu.status.pluggedIn", percent)
        case .battery:
            return L10n.f("menu.status.onBattery", percent)
        case .unknown:
            return L10n.f("menu.status.percent", percent)
        }
    }

    // MARK: - Actions

    @objc private func setLimitAction(_ sender: NSMenuItem) {
        applyLimit(sender.tag)
    }

    @objc private func chargeToFullAction() {
        applyLimit(ChargeLimitOption.p100.rawValue)
    }

    private func applyLimit(_ percent: Int) {
        guard !isApplyingLimit else { return }
        guard backend.supportsLimitSetting else {
            presentError(L10n.t("error.controlUnavailable"))
            return
        }
        isApplyingLimit = true
        // Capture the backend reference on the main thread: the property is
        // replaced by probeBackend(), and reading it from the work queue
        // concurrently would be a data race.
        let backend = self.backend
        workQueue.async { [weak self] in
            let result = backend.setLimit(percent)
            let newLimit = backend.currentLimit()
            DispatchQueue.main.async {
                guard let self else { return }
                self.isApplyingLimit = false
                self.currentLimit = newLimit
                self.updateTitle()
                switch result {
                case .success:
                    break
                case .failure(.verificationFailed):
                    self.presentError(L10n.t("error.verificationFailed"))
                case .failure(.notSupported(let reason)):
                    self.presentError(L10n.f("error.notSupported", reason))
                case .failure(.processFailure(.timedOut)):
                    self.presentError(L10n.t("error.processTimedOut"))
                case .failure(.processFailure(.launchFailed(let message))):
                    self.presentError(L10n.f("error.processLaunchFailed", message))
                case .failure(.processFailure(.nonZeroExit(let code, let stderr))):
                    self.presentError(L10n.f("error.processFailed", Int(code), stderr))
                }
            }
        }
    }

    @objc private func openDiagnostics() {
        let window = diagnosticsWindow ?? DiagnosticsWindowController()
        diagnosticsWindow = window
        window.setRefreshHandler { [weak self] in
            self?.generateDiagnostics()
        }
        generateDiagnostics()
    }

    /// Builds the report off-main (it shells out to pmset and walks the IO
    /// registry) and hands the finished string to the window on main.
    private func generateDiagnostics() {
        let backend = self.backend
        let status = self.status
        let probe = self.probe
        workQueue.async { [weak self] in
            let report = DiagnosticsReport(
                backend: backend,
                status: status,
                health: PowerMonitor.readHealth(),
                probe: probe
            ).text()
            DispatchQueue.main.async {
                self?.diagnosticsWindow?.display(report: report)
            }
        }
    }

    @objc private func openGuide() {
        let window = guideWindow ?? GuideWindowController()
        guideWindow = window
        window.setOnNameChanged { [weak self] _ in
            self?.probeBackend()
        }
        window.showAndActivate()
    }

    @objc private func toggleLaunchAtLogin() {
        let service = SMAppService.mainApp
        switch service.status {
        case .enabled:
            try? service.unregister()
        case .notRegistered, .notFound, .requiresApproval:
            try? service.register()
        @unknown default:
            break
        }
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }

    private func presentError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = L10n.t("error.title")
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: L10n.t("button.ok"))
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
