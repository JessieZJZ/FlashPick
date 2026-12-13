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

    init() {
        AppCheck.setAppCheckProviderFactory(FlashPickAppCheckFactory())
        if FirebaseApp.app() == nil,
           Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil {
            FirebaseApp.configure()
        }
    }

    var body: some Scene {
        WindowGroup {
            RootContentView(viewModel: viewModel)
                .preferredColorScheme(.dark)
        }
    }
}

private struct RootContentView: View {
    @Bindable var viewModel: DecisionViewModel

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
        }
        .animation(.easeInOut(duration: 0.22), value: viewModel.phase == .viewfinder)
    }
}
