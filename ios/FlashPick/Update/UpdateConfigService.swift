import Foundation
import FirebaseCore
import FirebaseRemoteConfig

/// Remote Config parameter names. Keep in sync with docs/remote-config-update.md and the Android app.
enum UpdateConfigKeys {
    static let minVersion = "ios_min_version"
    static let latestVersion = "ios_latest_version"
    static let storeURL = "ios_app_store_url"
    static let dialogText = "update_dialog_text"
}

/// Reads the update gate from Firebase Remote Config. Every read falls back to "no update",
/// so a missing Firebase setup, no network or a failed fetch never blocks the app.
@MainActor
final class UpdateConfigService {
    private let remoteConfig: RemoteConfig?

    init() {
        // FlashPickApp only configures Firebase when GoogleService-Info.plist is bundled.
        guard FirebaseApp.app() != nil else {
            remoteConfig = nil
            return
        }
        let rc = RemoteConfig.remoteConfig()
        let settings = RemoteConfigSettings()
        settings.fetchTimeout = 10
        #if DEBUG
        // Debug builds always hit the server so console changes show up at once.
        settings.minimumFetchInterval = 0
        #else
        // Release builds fetch at most every 5 minutes; launches in between use the cached values.
        settings.minimumFetchInterval = 300
        #endif
        rc.configSettings = settings
        rc.setDefaults([
            UpdateConfigKeys.minVersion: "" as NSString,
            UpdateConfigKeys.latestVersion: "" as NSString,
            UpdateConfigKeys.storeURL: "" as NSString,
            UpdateConfigKeys.dialogText: "" as NSString,
        ])
        remoteConfig = rc
    }

    /// Values activated by the last successful fetch (kept on disk), so a forced update also holds offline.
    func cached() -> UpdateConfig { read() }

    /// Fetches the latest values; nil when the fetch fails or times out.
    func refresh() async -> UpdateConfig? {
        guard let rc = remoteConfig else { return nil }
        do {
            _ = try await rc.fetchAndActivate()
            return read()
        } catch {
            print("[UpdateConfig] Remote Config fetch failed, keeping cached values: \(error)")
            return nil
        }
    }

    private func read() -> UpdateConfig {
        guard let rc = remoteConfig else { return UpdateConfig() }
        return UpdateConfig(
            minVersion: rc.configValue(forKey: UpdateConfigKeys.minVersion).stringValue,
            latestVersion: rc.configValue(forKey: UpdateConfigKeys.latestVersion).stringValue,
            storeURL: rc.configValue(forKey: UpdateConfigKeys.storeURL).stringValue,
            textsJSON: rc.configValue(forKey: UpdateConfigKeys.dialogText).stringValue
        )
    }
}
