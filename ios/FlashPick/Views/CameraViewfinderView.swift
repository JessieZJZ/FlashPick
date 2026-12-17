import SwiftUI
import AVFoundation
import PhotosUI

final class CameraSessionController: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate {
    let session = AVCaptureSession()
    /// Owned here (not by the SwiftUI view) so the rotation coordinator can track it.
    let previewLayer = AVCaptureVideoPreviewLayer()

    private let photoOutput = AVCapturePhotoOutput()
    private let sessionQueue = DispatchQueue(label: "com.aistudio.flashpick.camera.queue")
    private var captureCompletion: ((UIImage?) -> Void)?
    private var rotationCoordinator: AVCaptureDevice.RotationCoordinator?
    private var rotationObservation: NSKeyValueObservation?

    @Published var authorizationStatus: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @Published var isCameraUnavailable: Bool = false
    /// The lens actually in use. It can differ from the requested one on a device with a
    /// single camera, and mirroring and flash must follow the real lens.
    @Published var activeIsFront: Bool = false
    @Published var canSwitchLens: Bool = false

    override init() {
        super.init()
        previewLayer.session = session
        previewLayer.videoGravity = .resizeAspectFill
    }

    func requestAndStart(isFront: Bool) {
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        authorizationStatus = status
        switch status {
        case .authorized:
            configureAndStart(isFront: isFront)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { granted in
                DispatchQueue.main.async {
                    self.authorizationStatus = granted ? .authorized : .denied
                    if granted {
                        self.configureAndStart(isFront: isFront)
                    }
                }
            }
        default:
            break
        }
    }

    func configureAndStart(isFront: Bool) {
        sessionQueue.async {
            self.session.beginConfiguration()
            self.session.sessionPreset = .photo
            self.session.inputs.forEach { self.session.removeInput($0) }

            // Same fallback order as Android: preferred lens, then back, then front.
            let preferred: AVCaptureDevice.Position = isFront ? .front : .back
            let candidates: [AVCaptureDevice.Position] = [preferred, .back, .front]
            let device = candidates.lazy
                .compactMap { AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: $0) }
                .first

            guard let device,
                  let input = try? AVCaptureDeviceInput(device: device),
                  self.session.canAddInput(input) else {
                self.session.commitConfiguration()
                DispatchQueue.main.async { self.isCameraUnavailable = true }
                return
            }

            self.session.addInput(input)
            if !self.session.outputs.contains(self.photoOutput), self.session.canAddOutput(self.photoOutput) {
                self.session.addOutput(self.photoOutput)
            }
            // Keep the captured photo un-mirrored; DecisionViewModel mirrors front shots in
            // software so the result matches the preview deterministically (Android parity).
            if let connection = self.photoOutput.connection(with: .video), connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = false
            }
            self.session.commitConfiguration()

            if !self.session.isRunning {
                self.session.startRunning()
            }
            let isFrontLens = device.position == .front
            let hasBoth = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil
                && AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) != nil
            DispatchQueue.main.async {
                self.isCameraUnavailable = false
                self.activeIsFront = isFrontLens
                self.canSwitchLens = hasBoth
                self.attachRotationCoordinator(to: device)
            }
        }
    }

    /// Keeps preview and captured photos upright in any interface orientation.
    private func attachRotationCoordinator(to device: AVCaptureDevice) {
        rotationObservation = nil
        let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
        rotationCoordinator = coordinator
        applyPreviewRotation(coordinator.videoRotationAngleForHorizonLevelPreview)
        rotationObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) { [weak self] coordinator, _ in
            let angle = coordinator.videoRotationAngleForHorizonLevelPreview
            DispatchQueue.main.async { self?.applyPreviewRotation(angle) }
        }
    }

    private func applyPreviewRotation(_ angle: CGFloat) {
        guard let connection = previewLayer.connection, connection.isVideoRotationAngleSupported(angle) else { return }
        connection.videoRotationAngle = angle
    }

    func stop() {
        sessionQueue.async {
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    func capturePhoto(flashEnabled: Bool, completion: @escaping (UIImage?) -> Void) {
        let captureAngle = rotationCoordinator?.videoRotationAngleForHorizonLevelCapture ?? 90
        sessionQueue.async {
            self.captureCompletion = completion
            if let connection = self.photoOutput.connection(with: .video),
               connection.isVideoRotationAngleSupported(captureAngle) {
                connection.videoRotationAngle = captureAngle
            }
            let settings = AVCapturePhotoSettings()
            if self.photoOutput.supportedFlashModes.contains(.on) {
                settings.flashMode = flashEnabled ? .on : .off
            }
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        var image: UIImage? = nil
        if error == nil, let data = photo.fileDataRepresentation() {
            image = UIImage(data: data)
        } else if let error {
            print("[CameraViewfinder] Photo capture failed: \(error)")
        }
        DispatchQueue.main.async {
            self.captureCompletion?(image)
            self.captureCompletion = nil
        }
    }
}

private struct CameraPreviewLayerView: UIViewRepresentable {
    let previewLayer: AVCaptureVideoPreviewLayer

    func makeUIView(context: Context) -> PreviewUIView {
        let view = PreviewUIView()
        view.backgroundColor = .black
        view.hostedLayer = previewLayer
        return view
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {
        uiView.hostedLayer = previewLayer
    }

    final class PreviewUIView: UIView {
        var hostedLayer: CALayer? {
            didSet {
                guard hostedLayer !== oldValue else { return }
                oldValue?.removeFromSuperlayer()
                if let hostedLayer { layer.addSublayer(hostedLayer) }
                setNeedsLayout()
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            hostedLayer?.frame = bounds
            CATransaction.commit()
        }
    }
}

struct CameraViewfinderView: View {
    @Bindable var viewModel: DecisionViewModel
    @StateObject private var camera = CameraSessionController()
    @State private var selectedPhotoItem: PhotosPickerItem? = nil

    private var cameraReady: Bool {
        camera.authorizationStatus == .authorized && !camera.isCameraUnavailable
    }

    var body: some View {
        ZStack {
            if cameraReady {
                CameraPreviewLayerView(previewLayer: camera.previewLayer)
                    .ignoresSafeArea()
            } else {
                RadialGradient(
                    colors: [FlashPickColors.obsidianSurfaceContainer, FlashPickColors.obsidianBlack],
                    center: .center,
                    startRadius: 20,
                    endRadius: 480
                )
                .ignoresSafeArea()
            }

            // Atmospheric top/bottom gradients
            VStack {
                LinearGradient(
                    colors: [Color.black.opacity(0.78), .clear],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 150)
                Spacer()
                LinearGradient(
                    colors: [.clear, Color.black.opacity(0.88), Color.black.opacity(0.96)],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: 270)
            }
            .ignoresSafeArea()

            // Neon tactical corner brackets
            ViewfinderReticleShape()
                .padding(.top, 80)
                .padding(.bottom, 216)
                .padding(.horizontal, 24)

            // Inline permission/unavailable prompt (no separate home landing page)
            if !cameraReady {
                permissionCard
            }

            // HUD Overlay
            VStack {
                HStack {
                    ViewfinderBrandBadge(hudCode: viewModel.selectedScenario.hudCode)

                    Spacer()

                    if cameraReady && !camera.activeIsFront {
                        Button {
                            viewModel.toggleFlash()
                        } label: {
                            Image(systemName: viewModel.isFlashEnabled ? "bolt.fill" : "bolt.slash.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(viewModel.isFlashEnabled ? FlashPickColors.neonVolt : FlashPickColors.textPrimary)
                                .frame(width: 48, height: 48)
                                .background(FlashPickColors.obsidianSurfaceContainer.opacity(0.78), in: Circle())
                                .overlay(Circle().stroke(viewModel.isFlashEnabled ? FlashPickColors.neonVolt : FlashPickColors.obsidianBorder, lineWidth: 1))
                        }
                        .accessibilityLabel("闪光灯")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                Spacer()

                VStack(spacing: 0) {
                    Text(viewModel.selectedScenario.hint)
                        .font(FlashPickFont.grotesk(13))
                        .foregroundStyle(FlashPickColors.textPrimary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(FlashPickColors.obsidianSurfaceContainer.opacity(0.75), in: Capsule())
                        .overlay(Capsule().stroke(FlashPickColors.obsidianBorder.opacity(0.6), lineWidth: 1))
                        .padding(.horizontal, 20)

                    ScenarioRibbonView(selectedScenario: viewModel.selectedScenario) { preset in
                        viewModel.selectScenario(preset)
                    }
                    .padding(.top, 12)

                    HStack {
                        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 22))
                                .foregroundStyle(FlashPickColors.textPrimary)
                                .frame(width: 56, height: 56)
                                .background(FlashPickColors.obsidianSurfaceContainer.opacity(0.88), in: RoundedRectangle(cornerRadius: 18))
                                .overlay(RoundedRectangle(cornerRadius: 18).stroke(FlashPickColors.obsidianBorder, lineWidth: 1))
                        }
                        .accessibilityLabel("相册")

                        Spacer()

                        shutterButton

                        Spacer()

                        Button {
                            guard cameraReady, camera.canSwitchLens else { return }
                            viewModel.toggleCameraLens()
                            camera.configureAndStart(isFront: viewModel.isFrontCamera)
                        } label: {
                            Image(systemName: "arrow.triangle.2.circlepath.camera")
                                .font(.system(size: 22))
                                .foregroundStyle(cameraReady && camera.canSwitchLens ? FlashPickColors.textPrimary : FlashPickColors.textSecondary.opacity(0.45))
                                .frame(width: 56, height: 56)
                                .background(FlashPickColors.obsidianSurfaceContainer.opacity(0.88), in: RoundedRectangle(cornerRadius: 18))
                                .overlay(RoundedRectangle(cornerRadius: 18).stroke(FlashPickColors.obsidianBorder, lineWidth: 1))
                        }
                        .disabled(!cameraReady || !camera.canSwitchLens)
                        .accessibilityLabel("切换镜头")
                    }
                    .frame(maxWidth: 460)
                    .padding(.horizontal, 32)
                    .padding(.top, 18)
                    .padding(.bottom, 16)
                }
            }

            // Error banner (gallery load failure, etc.) — tap to dismiss, like Android.
            if let message = viewModel.aiErrorMessage, !message.isEmpty {
                VStack {
                    Button {
                        viewModel.dismissError()
                    } label: {
                        Text(message)
                            .font(FlashPickFont.grotesk(13))
                            .foregroundStyle(FlashPickColors.textPrimary)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 10)
                            .background(FlashPickColors.errorContainerDark.opacity(0.94), in: RoundedRectangle(cornerRadius: 14))
                            .overlay(RoundedRectangle(cornerRadius: 14).stroke(FlashPickColors.errorNeonRed, lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 64)
                    .padding(.horizontal, 16)
                    Spacer()
                }
                .transition(.opacity)
            }
        }
        .onAppear {
            camera.requestAndStart(isFront: viewModel.isFrontCamera)
        }
        .onDisappear {
            camera.stop()
        }
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem else { return }
            viewModel.beginGalleryImageLoad()
            Task {
                var loaded: UIImage? = nil
                if let data = try? await newItem.loadTransferable(type: Data.self) {
                    loaded = UIImage(data: data)
                }
                viewModel.onGalleryImageLoaded(loaded)
                selectedPhotoItem = nil
            }
        }
    }

    private var shutterButton: some View {
        Button {
            guard cameraReady, !viewModel.isCapturingPhoto else { return }
            viewModel.setCapturingPhoto(true)
            let isFront = camera.activeIsFront
            camera.capturePhoto(flashEnabled: viewModel.isFlashEnabled && !isFront) { image in
                if let image {
                    UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                    viewModel.onPhotoCaptured(image, isFrontCamera: isFront)
                } else {
                    viewModel.setCapturingPhoto(false)
                }
            }
        } label: {
            ZStack {
                Circle()
                    .stroke(cameraReady ? FlashPickColors.neonVolt : FlashPickColors.obsidianBorder, lineWidth: 3)
                    .frame(width: 80, height: 80)
                Circle()
                    .fill(cameraReady ? FlashPickColors.neonVolt : FlashPickColors.obsidianBorder)
                    .frame(width: 62, height: 62)
                if viewModel.isCapturingPhoto {
                    ProgressView().tint(FlashPickColors.onNeonVolt)
                } else {
                    Image(systemName: "camera.fill")
                        .font(.system(size: 24))
                        .foregroundStyle(cameraReady ? FlashPickColors.onNeonVolt : FlashPickColors.textSecondary)
                }
            }
        }
        .disabled(!cameraReady || viewModel.isCapturingPhoto)
        .accessibilityLabel("拍照识别")
    }

    private var permissionCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "camera.fill")
                .font(.system(size: 30))
                .foregroundStyle(FlashPickColors.electricCyan)
            Text(camera.isCameraUnavailable
                 ? "当前设备暂未检测到可用摄像头，可直接从相册选图开始抽选。"
                 : "需要相机权限以开启取景器")
                .font(FlashPickFont.grotesk(16, weight: .bold))
                .foregroundStyle(FlashPickColors.textPrimary)
                .multilineTextAlignment(.center)
            if !camera.isCameraUnavailable {
                Text("授权后即可直接拍照识别，也可以直接从相册选图。")
                    .font(FlashPickFont.grotesk(13))
                    .foregroundStyle(FlashPickColors.textSecondary)
                    .multilineTextAlignment(.center)
                Button {
                    if camera.authorizationStatus == .denied || camera.authorizationStatus == .restricted,
                       let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    } else {
                        camera.requestAndStart(isFront: viewModel.isFrontCamera)
                    }
                } label: {
                    Text("授权开启相机")
                        .font(FlashPickFont.grotesk(15, weight: .bold))
                        .foregroundStyle(FlashPickColors.onNeonVolt)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(FlashPickColors.neonVolt, in: RoundedRectangle(cornerRadius: 14))
                }
            }
            PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                Label("从相册上传图片", systemImage: "photo.on.rectangle")
                    .font(FlashPickFont.grotesk(15, weight: .semibold))
                    .foregroundStyle(FlashPickColors.electricCyan)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                    .overlay(
                        RoundedRectangle(cornerRadius: 14)
                            .stroke(FlashPickColors.electricCyan, lineWidth: 1)
                    )
            }
        }
        .padding(20)
        .frame(maxWidth: 380)
        .background(FlashPickColors.obsidianSurfaceContainer.opacity(0.92), in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(FlashPickColors.obsidianBorder, lineWidth: 1))
        .padding(.horizontal, 32)
    }
}

private struct ViewfinderBrandBadge: View {
    let hudCode: String
    @State private var dimmed = false

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(FlashPickColors.neonVolt.opacity(dimmed ? 0.25 : 1))
                .frame(width: 8, height: 8)
            Text("闪选")
                .font(FlashPickFont.grotesk(16, weight: .bold))
                .foregroundStyle(FlashPickColors.textPrimary)
            Text("// \(hudCode)")
                .font(FlashPickFont.mono(12))
                .foregroundStyle(FlashPickColors.electricCyan)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(FlashPickColors.obsidianSurfaceContainer.opacity(0.84), in: Capsule())
        .overlay(Capsule().stroke(FlashPickColors.obsidianBorder, lineWidth: 1))
        .onAppear {
            withAnimation(.linear(duration: 0.9).repeatForever(autoreverses: true)) {
                dimmed = true
            }
        }
    }
}

private struct ViewfinderReticleShape: View {
    var body: some View {
        Canvas { ctx, size in
            let len: CGFloat = 30
            let w = size.width
            let h = size.height
            var path = Path()

            // Top-left
            path.move(to: CGPoint(x: 0, y: len))
            path.addLine(to: .zero)
            path.addLine(to: CGPoint(x: len, y: 0))
            // Top-right
            path.move(to: CGPoint(x: w - len, y: 0))
            path.addLine(to: CGPoint(x: w, y: 0))
            path.addLine(to: CGPoint(x: w, y: len))
            // Bottom-left
            path.move(to: CGPoint(x: 0, y: h - len))
            path.addLine(to: CGPoint(x: 0, y: h))
            path.addLine(to: CGPoint(x: len, y: h))
            // Bottom-right
            path.move(to: CGPoint(x: w - len, y: h))
            path.addLine(to: CGPoint(x: w, y: h))
            path.addLine(to: CGPoint(x: w, y: h - len))

            ctx.stroke(path, with: .color(FlashPickColors.neonVolt), style: StrokeStyle(lineWidth: 3, lineCap: .round))

            // Center crosshair
            var cross = Path()
            let cx = w * 0.5
            let cy = h * 0.5
            cross.move(to: CGPoint(x: cx - 10, y: cy))
            cross.addLine(to: CGPoint(x: cx + 10, y: cy))
            cross.move(to: CGPoint(x: cx, y: cy - 10))
            cross.addLine(to: CGPoint(x: cx, y: cy + 10))
            ctx.stroke(cross, with: .color(FlashPickColors.electricCyan.opacity(0.5)), lineWidth: 1.5)
        }
        .allowsHitTesting(false)
    }
}
