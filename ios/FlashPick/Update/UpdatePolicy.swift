import Foundation

/// Dotted version strings such as "1.2", "1.2.0" or "1.2.0-beta" compared number by number.
/// Same rules as the Android app's `AppVersion`.
enum AppVersion {
    static func parse(_ version: String) -> [Int] {
        let trimmed = version.trimmingCharacters(in: .whitespaces)
        let core = trimmed.split(whereSeparator: { $0 == "-" || $0 == "+" || $0 == " " })
            .first.map(String.init) ?? ""
        guard !core.isEmpty, !trimmed.hasPrefix("-"), !trimmed.hasPrefix("+") else { return [] }
        return core.split(separator: ".", omittingEmptySubsequences: false).map { part in
            Int(String(part.prefix(while: { $0.isASCII && $0.isNumber }).prefix(9))) ?? 0
        }
    }

    /// Negative when `a` is older than `b`, 0 when equal, positive when newer.
    static func compare(_ a: String, _ b: String) -> Int {
        let left = parse(a), right = parse(b)
        for i in 0..<max(left.count, right.count) {
            let diff = (i < left.count ? left[i] : 0) - (i < right.count ? right[i] : 0)
            if diff != 0 { return diff }
        }
        return 0
    }

    /// Blank and all-zero values ("0", "0.0") mean "not set".
    static func isSet(_ version: String) -> Bool {
        parse(version).contains { $0 > 0 }
    }
}

/// The update gate values for iOS, read from Firebase Remote Config.
struct UpdateConfig: Equatable {
    /// Versions below this must update; the dialog cannot be dismissed. Blank or "0" turns it off.
    var minVersion: String = ""
    /// Versions below this are offered an update they can skip. Blank or "0" turns it off.
    var latestVersion: String = ""
    /// The App Store page, e.g. https://apps.apple.com/app/id1234567890
    var storeURL: String = ""
    /// Raw JSON of the dialog text, see `UpdateTexts.resolve`.
    var textsJSON: String = ""
}

struct UpdatePrompt: Equatable {
    var forced: Bool
    /// The version the user is asked to update to, for the dialog text.
    var targetVersion: String
    var storeURL: String
}

enum UpdatePolicy {
    static func evaluate(currentVersion: String, config: UpdateConfig) -> UpdatePrompt? {
        let min = config.minVersion.trimmingCharacters(in: .whitespaces)
        let latest = config.latestVersion.trimmingCharacters(in: .whitespaces)
        let url = config.storeURL.trimmingCharacters(in: .whitespaces)

        let minSet = AppVersion.isSet(min)
        let latestSet = AppVersion.isSet(latest)
        // Name the newest version we know of, so a forced update also shows the recommended one.
        let target: String
        if minSet && latestSet {
            target = AppVersion.compare(latest, min) >= 0 ? latest : min
        } else {
            target = latestSet ? latest : min
        }

        // Forced even without a store URL: it is the kill switch for this version.
        if minSet && AppVersion.compare(currentVersion, min) < 0 {
            return UpdatePrompt(forced: true, targetVersion: target, storeURL: url)
        }
        // An optional update the user has no way to get is not worth showing.
        if latestSet && !url.isEmpty && AppVersion.compare(currentVersion, latest) < 0 {
            return UpdatePrompt(forced: false, targetVersion: target, storeURL: url)
        }
        return nil
    }
}

/// All text shown by the update dialog, in one language.
///
/// Built-in Chinese and English defaults are used for anything the Remote Config parameter
/// `update_dialog_text` leaves out, so a missing, partial or broken value never leaves the
/// dialog empty. `{version}` and `{current}` are replaced with the target and installed versions.
struct UpdateTexts: Equatable {
    var forceTitle: String
    var forceMessage: String
    var optionalTitle: String
    var optionalMessage: String
    var updateButton: String
    var laterButton: String

    static let zh = UpdateTexts(
        forceTitle: "需要更新",
        forceMessage: "当前版本 {current} 已停止支持，请更新到 {version} 后继续使用。",
        optionalTitle: "发现新版本 {version}",
        optionalMessage: "新版本已发布，建议更新以获得更好的体验。",
        updateButton: "立即更新",
        laterButton: "稍后再说"
    )

    static let en = UpdateTexts(
        forceTitle: "Update required",
        forceMessage: "Version {current} is no longer supported. Please update to {version} to keep using the app.",
        optionalTitle: "Version {version} is available",
        optionalMessage: "A new version is out. Update now for the best experience.",
        updateButton: "Update now",
        laterButton: "Not now"
    )

    /// Chinese for any zh-* device language, English otherwise.
    static func languageKey(_ deviceLanguage: String) -> String {
        deviceLanguage.lowercased().hasPrefix("zh") ? "zh" : "en"
    }

    static func resolve(json: String, deviceLanguage: String, version: String, current: String) -> UpdateTexts {
        let key = languageKey(deviceLanguage)
        let base = key == "zh" ? zh : en
        let root = json.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
        let remote = root?[key] as? [String: Any]

        func pick(_ field: String, _ fallback: String) -> String {
            let value = (remote?[field] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return (value.isEmpty ? fallback : value)
                .replacingOccurrences(of: "{version}", with: version)
                .replacingOccurrences(of: "{current}", with: current)
        }

        return UpdateTexts(
            forceTitle: pick("force_title", base.forceTitle),
            forceMessage: pick("force_message", base.forceMessage),
            optionalTitle: pick("optional_title", base.optionalTitle),
            optionalMessage: pick("optional_message", base.optionalMessage),
            updateButton: pick("update_button", base.updateButton),
            laterButton: pick("later_button", base.laterButton)
        )
    }
}
