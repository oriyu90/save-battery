// SPDX-License-Identifier: MIT

import XCTest
@testable import SaveBattery

final class LogicTests: XCTestCase {
    // MARK: - pmset output parsing

    func testParseBattLimitUnset() {
        XCTAssertNil(ChargeLimitReader.parseBatteryChargeLimit(
            from: "No battery level limits set\n"
        ))
    }

    func testParseBattLimitEmpty() {
        XCTAssertNil(ChargeLimitReader.parseBatteryChargeLimit(from: ""))
        XCTAssertNil(ChargeLimitReader.parseBatteryChargeLimit(from: "   \n"))
    }

    func testParseBattLimitPercentValue() {
        XCTAssertEqual(
            ChargeLimitReader.parseBatteryChargeLimit(from: "Battery level limit: 80%\n"),
            80
        )
        XCTAssertEqual(
            ChargeLimitReader.parseBatteryChargeLimit(from: "chargeSocLimit = 85\n"),
            85
        )
        XCTAssertEqual(
            ChargeLimitReader.parseBatteryChargeLimit(from: "100"),
            100
        )
    }

    func testParseBattLimitIgnoresOutOfRangeNumbers() {
        // Timestamps or unrelated numbers below 80 must not become the limit.
        XCTAssertNil(ChargeLimitReader.parseBatteryChargeLimit(
            from: "reported at 12 34\nno limit found"
        ))
    }

    // MARK: - Backend selection

    func testNativeLimitOSDetection() {
        XCTAssertTrue(BackendSelector.isNativeLimitSupportedOS(major: 26, minor: 4, patch: 0))
        XCTAssertTrue(BackendSelector.isNativeLimitSupportedOS(major: 26, minor: 5, patch: 0))
        XCTAssertTrue(BackendSelector.isNativeLimitSupportedOS(major: 26, minor: 7, patch: 0))
        XCTAssertTrue(BackendSelector.isNativeLimitSupportedOS(major: 27, minor: 0, patch: 0))
        XCTAssertTrue(BackendSelector.isNativeLimitSupportedOS(major: 28, minor: 0, patch: 0))
        XCTAssertFalse(BackendSelector.isNativeLimitSupportedOS(major: 26, minor: 3, patch: 9))
        XCTAssertFalse(BackendSelector.isNativeLimitSupportedOS(major: 15, minor: 7, patch: 0))
    }

    func testSelectShortcutsBackend() {
        let probe = BackendProbe(
            osMajor: 27, osMinor: 0, osPatch: 0,
            nativeLimitSupportedOS: true,
            shortcutInstalled: true,
            shortcutName: "Save Battery"
        )
        let backend = BackendSelector.selectBackend(for: probe)
        XCTAssertTrue(backend is ShortcutsChargeLimitBackend)
        XCTAssertTrue(backend.supportsLimitSetting)
    }

    func testSelectReadOnlyWhenShortcutMissing() {
        let probe = BackendProbe(
            osMajor: 27, osMinor: 0, osPatch: 0,
            nativeLimitSupportedOS: true,
            shortcutInstalled: false,
            shortcutName: "Save Battery"
        )
        let backend = BackendSelector.selectBackend(for: probe)
        XCTAssertTrue(backend is ReadOnlyBackend)
        XCTAssertFalse(backend.supportsLimitSetting)
    }

    func testSelectReadOnlyOnOldOS() {
        let probe = BackendProbe(
            osMajor: 26, osMinor: 3, osPatch: 0,
            nativeLimitSupportedOS: false,
            shortcutInstalled: true,
            shortcutName: "Save Battery"
        )
        let backend = BackendSelector.selectBackend(for: probe)
        XCTAssertTrue(backend is ReadOnlyBackend)
    }

    func testReadOnlyBackendRejectsWrites() {
        let backend = ReadOnlyBackend(reason: "test")
        let result = backend.setLimit(80)
        guard case .failure(.notSupported) = result else {
            return XCTFail("expected notSupported")
        }
    }

    // MARK: - Charge limit options

    func testChargeLimitOptions() {
        XCTAssertEqual(ChargeLimitOption.allCases.map(\.rawValue), [80, 85, 90, 95, 100])
    }

    // MARK: - Battery status symbols

    func testBatterySymbolSelection() {
        XCTAssertEqual(BatteryStatus(percent: 100, isCharging: true, isCharged: false, source: .acPower).symbolName, "battery.100.bolt")
        XCTAssertEqual(BatteryStatus(percent: 90, isCharging: false, isCharged: true, source: .acPower).symbolName, "battery.100")
        XCTAssertEqual(BatteryStatus(percent: 60, isCharging: false, isCharged: false, source: .acPower).symbolName, "battery.75")
        XCTAssertEqual(BatteryStatus(percent: 30, isCharging: false, isCharged: false, source: .battery).symbolName, "battery.50")
        XCTAssertEqual(BatteryStatus(percent: 10, isCharging: false, isCharged: false, source: .battery).symbolName, "battery.25")
        XCTAssertEqual(BatteryStatus.unknown.symbolName, "battery.0")
    }

    // MARK: - Settings

    func testShortcutNameDefaults() {
        XCTAssertEqual(Settings.shortcutName, Settings.shortcutNameDefault)
    }

    // MARK: - ProcessRunner (real process, no privileged tools)

    func testProcessRunnerEcho() {
        let result = ProcessRunner.run(executablePath: "/bin/echo", arguments: ["hello"], timeout: 10)
        guard case .success(let output) = result else {
            return XCTFail("expected success")
        }
        XCTAssertEqual(output.stdout.trimmingCharacters(in: .whitespacesAndNewlines), "hello")
        XCTAssertEqual(output.exitCode, 0)
    }

    func testProcessRunnerStdin() {
        let result = ProcessRunner.run(executablePath: "/bin/cat", input: "80\n", timeout: 10)
        guard case .success(let output) = result else {
            return XCTFail("expected success")
        }
        XCTAssertEqual(output.stdout, "80\n")
    }

    func testProcessRunnerNonZeroExit() {
        // /usr/bin/false exits with status 1 without output.
        let result = ProcessRunner.run(executablePath: "/usr/bin/false", timeout: 10)
        guard case .failure(.nonZeroExit(1, _)) = result else {
            return XCTFail("expected nonZeroExit(1)")
        }
    }

    func testProcessRunnerTimeout() {
        let result = ProcessRunner.run(executablePath: "/bin/sleep", arguments: ["10"], timeout: 1)
        guard case .failure(.timedOut) = result else {
            return XCTFail("expected timedOut")
        }
    }

    func testProcessRunnerMissingExecutable() {
        let result = ProcessRunner.run(executablePath: "/nonexistent/tool-xyz", timeout: 5)
        guard case .failure(.launchFailed) = result else {
            return XCTFail("expected launchFailed")
        }
    }
}
