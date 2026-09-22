// SPDX-License-Identifier: MIT

import Foundation

/// Static machine information shown in diagnostics.
enum SystemInfo {
    static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }

    static var modelIdentifier: String {
        sysctlString("hw.model") ?? "unknown"
    }

    static var chipName: String {
        sysctlString("machdep.cpu.brand_string") ?? "unknown"
    }

    static var osVersionString: String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        var text = "macOS \(v.majorVersion).\(v.minorVersion)"
        if v.patchVersion > 0 {
            text += ".\(v.patchVersion)"
        }
        return text
    }

    static var osBuild: String {
        var size = 0
        guard sysctlbyname("kern.osbuild", nil, &size, nil, 0) == 0, size > 0 else { return "unknown" }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname("kern.osbuild", &buffer, &size, nil, 0) == 0 else { return "unknown" }
        return String(cString: buffer)
    }

    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "-"
        let build = info?["CFBundleVersion"] as? String ?? "-"
        return "\(version) (build \(build))"
    }
}
