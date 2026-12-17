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
        AppCheck.setAppCheckProviderFactory(FlashPickAppCheckFactory())
        Self.configureFirebase()
    }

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
