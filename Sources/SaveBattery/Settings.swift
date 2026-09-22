// SPDX-License-Identifier: MIT

import Foundation

/// UserDefaults-backed settings.
enum Settings {
    static let shortcutNameKey = "shortcutName"
    static let shortcutNameDefault = "Save Battery"

    static var shortcutName: String {
        let value = UserDefaults.standard.string(forKey: shortcutNameKey)
        let trimmed = value?.trimmingCharacters(in: .whitespaces) ?? ""
        return trimmed.isEmpty ? shortcutNameDefault : trimmed
    }

    static func setShortcutName(_ name: String) {
        UserDefaults.standard.set(name, forKey: shortcutNameKey)
    }
}
