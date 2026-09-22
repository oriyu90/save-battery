// SPDX-License-Identifier: MIT

import Foundation

/// Localization helper. All user-facing strings go through this type so that
/// Japanese and English stay fully in sync via Localizable.strings.
enum L10n {
    /// The best-match lproj bundle for the user's preferred languages.
    /// Falls back to English, then to the main bundle.
    private static let bundle: Bundle = {
        let main = Bundle.main
        let preferred = Locale.preferredLanguages
        for language in preferred {
            let prefix = language.split(separator: "-").first.map(String.init) ?? language
            if prefix == "ja", let path = main.path(forResource: "ja", ofType: "lproj"),
               let lproj = Bundle(path: path) {
                return lproj
            }
        }
        if let path = main.path(forResource: "en", ofType: "lproj"),
           let lproj = Bundle(path: path) {
            return lproj
        }
        return main
    }()

    /// Returns the localized string for `key`, or the key itself when the
    /// table is missing (for example in unit test bundles).
    static func t(_ key: String) -> String {
        bundle.localizedString(forKey: key, value: key, table: nil)
    }

    /// Returns a localized, formatted string. Format specifiers use %ld for Int.
    static func f(_ key: String, _ args: CVarArg...) -> String {
        String(format: t(key), locale: Locale.current, arguments: args)
    }
}
