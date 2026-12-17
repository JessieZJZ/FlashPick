import Foundation
import Observation
import UIKit

/// Checks the update gate once per app launch: first with the values cached by the last fetch,
/// then again once a fresh fetch finishes. Neither step blocks the UI.
@MainActor
@Observable
final class UpdateViewModel {
    /// The update to show, or nil when there is no dialog.
    private(set) var prompt: UpdatePrompt?
    private(set) var texts: UpdateTexts = .zh

    @ObservationIgnored private var service: UpdateConfigService?
    @ObservationIgnored private var skippedOptionalUpdate = false
    @ObservationIgnored private var started = false

    private var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// Call once Firebase is configured.
    func checkOnLaunch() {
        guard !started else { return }
        started = true
        let service = UpdateConfigService()
        self.service = service
        apply(service.cached())
        Task { [weak self] in
            if let fresh = await service.refresh() {
                self?.apply(fresh)
            }
        }
    }

    func apply(_ config: UpdateConfig) {
        var shown = UpdatePolicy.evaluate(currentVersion: currentVersion, config: config)
        if let candidate = shown, !candidate.forced, skippedOptionalUpdate {
            shown = nil
        }
        texts = UpdateTexts.resolve(
            json: config.textsJSON,
            deviceLanguage: Locale.preferredLanguages.first ?? "en",
            version: shown?.targetVersion ?? "",
            current: currentVersion
        )
        prompt = shown
    }

    func openStore() {
        guard let raw = prompt?.storeURL, let url = URL(string: raw) else { return }
        UIApplication.shared.open(url)
    }

    func later() {
        guard let prompt, !prompt.forced else { return }
        skippedOptionalUpdate = true
        self.prompt = nil
    }
}
