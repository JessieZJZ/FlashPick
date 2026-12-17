import SwiftUI
import FirebaseCore
import FirebaseAppCheck

private final class FlashPickAppCheckFactory: NSObject, AppCheckProviderFactory {
    func createProvider(with app: FirebaseApp) -> AppCheckProvider? {
        #if DEBUG
        return AppCheckDebugProvider(app: app)
        #else
        return AppAttestProvider(app: app)
        #endif
    }
}

@main
struct FlashPickApp: App {
    @State private var viewModel = DecisionViewModel()
    @State private var updateViewModel = UpdateViewModel()

    init() {
        #if DEBUG
        Self.applyBundledAppCheckDebugToken()
        #endif
        AppCheck.setAppCheckProviderFactory(FlashPickAppCheckFactory())
        Self.configureFirebase()
    }

    #if DEBUG
    /// Without this, a Debug build launched from the home screen (no FIRAAppCheckDebugToken
    /// environment variable from Xcode/devicectl) uses a random per-install debug token that isn't
    /// registered in the console, so every AI request fails App Check. When the gitignored
    /// AppCheckDebugToken.txt is bundled, use the registered token it holds instead.
    /// See docs/firebase-test-vs-prod.md.
    private static func applyBundledAppCheckDebugToken() {
        let envKey = "FIRAAppCheckDebugToken"
        guard ProcessInfo.processInfo.environment[envKey]?.isEmpty ?? true,
              let path = Bundle.main.path(forResource: "AppCheckDebugToken", ofType: "txt"),
              let raw = try? String(contentsOfFile: path, encoding: .utf8) else { return }
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { return }
        setenv(envKey, token, 1)
        // AppCheckDebugProvider falls back to the token it stores under this key, so keep that in
        // step too (same idea as Android's AppCheckInitializer writing the SDK's debug store).
        UserDefaults.standard.set(token, forKey: "GACAppCheckDebugToken")
        print("[AppCheck] using bundled debug token from AppCheckDebugToken.txt")
    }
    #endif

    /// Debug builds use the free-tier test project (GoogleService-Info-Dev.plist) when it is
    /// bundled, Release builds the paid production project (GoogleService-Info.plist).
    /// See docs/firebase-test-vs-prod.md.
    private static func configureFirebase() {
        guard FirebaseApp.app() == nil else { return }
        #if DEBUG
        if let path = Bundle.main.path(forResource: "GoogleService-Info-Dev", ofType: "plist"),
           let options = FirebaseOptions(contentsOfFile: path) {
            FirebaseApp.configure(options: options)
            print("[Firebase] project: \(options.projectID ?? "?") (test config)")
            return
        }
        print("[Firebase] GoogleService-Info-Dev.plist not bundled: Debug build uses the production project (paid Gemini quota).")
        #endif
        if Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil {
            FirebaseApp.configure()
        }
    }

    var body: some Scene {
        WindowGroup {
            RootContentView(viewModel: viewModel, updateViewModel: updateViewModel)
                .preferredColorScheme(.dark)
                // Forced / suggested update check, once per launch (Firebase Remote Config).
                .task { updateViewModel.checkOnLaunch() }
        }
    }
}

private struct RootContentView: View {
    @Bindable var viewModel: DecisionViewModel
    let updateViewModel: UpdateViewModel

    var body: some View {
        ZStack {
            FlashPickColors.obsidianBlack.ignoresSafeArea()

            if viewModel.capturedImage != nil, viewModel.phase != .viewfinder {
                DecisionCanvasScreen(viewModel: viewModel)
                    .transition(.opacity)
            } else {
                CameraViewfinderView(viewModel: viewModel)
                    .transition(.opacity)
            }

            if let prompt = updateViewModel.prompt {
                UpdateGateView(
                    prompt: prompt,
                    texts: updateViewModel.texts,
                    onUpdate: updateViewModel.openStore,
                    onLater: updateViewModel.later
                )
                .zIndex(10)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: viewModel.phase == .viewfinder)
        .animation(.easeInOut(duration: 0.2), value: updateViewModel.prompt)
    }
}
