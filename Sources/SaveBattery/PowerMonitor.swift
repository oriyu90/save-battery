// SPDX-License-Identifier: MIT

import Foundation
import IOKit
import IOKit.ps

/// A snapshot of the battery/power state shown in the menu bar.
struct BatteryStatus: Equatable {
    enum Source: Equatable {
        case acPower
        case battery
        case unknown
    }

    static let unknown = BatteryStatus(
        percent: nil, isCharging: false, isCharged: false, source: .unknown
    )

    /// Remaining charge in percent (0...100), nil when unreadable.
    let percent: Int?
    let isCharging: Bool
    let isCharged: Bool
    let source: Source

    var symbolName: String {
        if isCharging {
            return "battery.100.bolt"
        }
        guard let percent else {
            return "battery.0"
        }
        if percent <= 0 {
            return "battery.0"
        }
        if percent <= 25 {
            return "battery.25"
        }
        if percent <= 50 {
            return "battery.50"
        }
        if percent <= 75 {
            return "battery.75"
        }
        return "battery.100"
    }
}

/// Read-only battery health information sourced from the AppleSmartBattery
/// IORegistry entry. All fields are optional; absence never blocks the UI.
struct BatteryHealth: Equatable {
    let cycleCount: Int?
    let maxCapacityPercent: Int?
    let externalChargeCapable: Bool?
}

/// Event-driven power source monitor.
///
/// Battery state changes arrive through an IOKit run loop source; a slow
/// fallback timer (once a minute) guards against missed notifications so the
/// app stays correct even if the notification path ever misbehaves. No
/// high-frequency polling happens anywhere in this type.
final class PowerMonitor {
    var onUpdate: ((BatteryStatus) -> Void)?

    private var notificationSource: CFRunLoopSource?
    private var fallbackTimer: Timer?

    func start() {
        poll()
        installNotification()
        installFallbackTimer()
    }

    func stop() {
        if let source = notificationSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
        }
        notificationSource = nil
        fallbackTimer?.invalidate()
        fallbackTimer = nil
    }

    private func installNotification() {
        // The C callback receives a context pointer; hand it an unretained
        // reference to self. PowerMonitor lives for the app's lifetime, and
        // stop() removes the source before teardown.
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { rawContext in
            guard let rawContext else { return }
            let monitor = Unmanaged<PowerMonitor>.fromOpaque(rawContext).takeUnretainedValue()
            DispatchQueue.main.async { monitor.poll() }
        }
        guard let unmanaged = IOPSNotificationCreateRunLoopSource(callback, context) else {
            installFallbackTimer()
            return
        }
        let source = unmanaged.takeRetainedValue()
        notificationSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
    }

    private func installFallbackTimer() {
        guard fallbackTimer == nil else { return }
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            self?.poll()
        }
        fallbackTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    func poll() {
        let status = Self.readStatus() ?? .unknown
        onUpdate?(status)
    }

    // MARK: - IOPS reading

    static func readStatus() -> BatteryStatus? {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue()
        else { return nil }

        let sources = list as [AnyObject]
        for source in sources {
            guard let descriptionUnmanaged = IOPSGetPowerSourceDescription(snapshot, source) else {
                continue
            }
            guard let description = descriptionUnmanaged.takeUnretainedValue() as? [String: Any] else {
                continue
            }

            // IOPS keys are C macros and not visible to Swift. The literals
            // below match IOKit/ps/IOPowerSources.h; macOS 27 reports the
            // internal battery type as "InternalBattery".
            let type = description["Type"] as? String ?? ""
            guard type == "InternalBattery" || type == "IOPSInternalBatteryType" else {
                continue
            }

            let percentValue = (description["Current Capacity"] as? Double)
                ?? (description["Current Capacity"] as? Int).map(Double.init)
            let percent = percentValue.map { Int($0.rounded()) }
            let state = description["Power Source State"] as? String
            // "Battery Power" = discharging, "AC Power" = connected.
            let onAC = state == "Battery Power" ? false : true
            let isCharged = boolValue(description["Is Charged"])
            let isCharging = boolValue(description["Is Charging"])

            return BatteryStatus(
                percent: percent,
                isCharging: isCharging,
                isCharged: isCharged,
                source: onAC ? .acPower : .battery
            )
        }
        return nil
    }

    /// CFNumber/CFBoolean values bridge inconsistently across OS versions;
    /// accept both shapes.
    private static func boolValue(_ any: Any?) -> Bool {
        if let bool = any as? Bool { return bool }
        if let number = any as? Int { return number != 0 }
        return false
    }

    static func readHealth() -> BatteryHealth {
        var iterator: io_iterator_t = 0
        let matching = IOServiceMatching("AppleSmartBattery")
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return BatteryHealth(cycleCount: nil, maxCapacityPercent: nil, externalChargeCapable: nil)
        }
        defer { IOObjectRelease(iterator) }

        let service = IOIteratorNext(iterator)
        guard service != 0 else {
            return BatteryHealth(cycleCount: nil, maxCapacityPercent: nil, externalChargeCapable: nil)
        }
        defer { IOObjectRelease(service) }

        var propsUnmanaged: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &propsUnmanaged, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let props = propsUnmanaged?.takeRetainedValue() as? [String: Any]
        else {
            return BatteryHealth(cycleCount: nil, maxCapacityPercent: nil, externalChargeCapable: nil)
        }

        let cycleCount = props["CycleCount"] as? Int

        // macOS 27 nests capacities inside "BatteryData"; older releases put
        // them at the top level. Handle both, preferring BatteryData.
        var maxPercent: Int?
        if let batteryData = props["BatteryData"] as? [String: Any],
           let nominal = (batteryData["NominalChargeCapacity"] as? Int)
               ?? (batteryData["FullChargeCapacity"] as? Int),
           let design = batteryData["DesignCapacity"] as? Int, design > 0 {
            maxPercent = Self.capacityPercent(nominal, design)
        }
        if maxPercent == nil, let design = props["DesignCapacity"] as? Int, design > 0,
           let maxCapacity = props["MaxCapacity"] as? Int {
            maxPercent = Self.capacityPercent(maxCapacity, design)
        }
        if maxPercent == nil, let maxCapacity = props["MaxCapacity"] as? Int,
           (0...100).contains(maxCapacity) {
            // Some firmware reports MaxCapacity directly as a percentage.
            maxPercent = maxCapacity
        }

        let externalCapable = (props["ExternalChargeCapable"] as? Int).map { $0 != 0 }
            ?? (props["ExternalChargeCapable"] as? Bool)

        return BatteryHealth(
            cycleCount: cycleCount,
            maxCapacityPercent: maxPercent,
            externalChargeCapable: externalCapable
        )
    }

    private static func capacityPercent(_ current: Int, _ design: Int) -> Int {
        guard design > 0 else { return 0 }
        return min(100, max(0, Int((Double(current) / Double(design) * 100).rounded())))
    }
}
