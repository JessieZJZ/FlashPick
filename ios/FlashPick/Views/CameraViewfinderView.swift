import SwiftUI
import AVFoundation
import PhotosUI

final class CameraSessionController: NSObject, ObservableObject, AVCapturePhotoCaptureDelegate {
    let session = AVCaptureSession()
    private let photoOutput = AVCapturePhotoOutput()
    private let sessionQueue = DispatchQueue(label: "com.aistudio.flashpick.camera.queue")
    private var captureCompletion: ((UIImage?) -> Void)?

    @Published var authorizationStatus: AVAuthorizationStatus = AVCaptureDevice.authorizationStatus(for: .video)
    @Published var isCameraUnavailable: Bool = false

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

            let preferredPosition: AVCaptureDevice.Position = isFront ? .front : .back
            guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: preferredPosition)
                    ?? AVCaptureDevice.default(for: .video),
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
            self.session.commitConfiguration()

            if !self.session.isRunning {
                self.session.startRunning()
            }
            DispatchQueue.main.async { self.isCameraUnavailable = false }
        }
    }

    func stop() {
        sessionQueue.async {
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    func capturePhoto(flashEnabled: Bool, completion: @escaping (UIImage?) -> Void) {
        self.captureCompletion = completion
        let settings = AVCapturePhotoSettings()
        if photoOutput.supportedFlashModes.contains(.on) {
            settings.flashMode = flashEnabled ? .on : .off
        }
        photoOutput.capturePhoto(with: settings, delegate: self)
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let image: UIImage?
        if let data = photo.fileDataRepresentation(), let uiImg = UIImage(data: data) {
            image = uiImg
        } else {
            image = nil
        }
        DispatchQueue.main.async {
            self.captureCompletion?(image)
            self.captureCompletion = nil
        }
    }
}

private struct CameraPreviewLayerView: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewUIView {
        let view = PreviewUIView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {
        uiView.previewLayer.session = session
    }

    final class PreviewUIView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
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
                CameraPreviewLayerView(session: camera.session)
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
                .padding(.top, 96)
                .padding(.bottom, 224)
                .padding(.horizontal, 24)

            // Inline permission/unavailable prompt (no separate home landing page)
            if !cameraReady {
                VStack(spacing: 12) {
                    Image(systemName: "camera.viewfinder")
                        .font(.system(size: 34))
                        .foregroundStyle(FlashPickColors.electricCyan)
                    Text(camera.isCameraUnavailable ? "当前设备未检测到可用摄像头" : "需要相机权限以开启取景器")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(FlashPickColors.textPrimary)
                        .multilineTextAlignment(.center)
                    if !camera.isCameraUnavailable {
                        Button("授权开启相机") {
                            if camera.authorizationStatus == .denied,
                               let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            } else {
                                camera.requestAndStart(isFront: viewModel.isFrontCamera)
                            }
                        }
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(FlashPickColors.onNeonVolt)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(FlashPickColors.neonVolt, in: RoundedRectangle(cornerRadius: 14))
                    }
                    PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                        Label("从相册上传图片", systemImage: "photo.on.rectangle")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(FlashPickColors.electricCyan)
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .overlay(
                                RoundedRectangle(cornerRadius: 14)
                                    .stroke(FlashPickColors.electricCyan, lineWidth: 1.2)
                            )
                    }
                }
                .padding(20)
                .frame(maxWidth: 340)
                .background(FlashPickColors.obsidianSurfaceContainer.opacity(0.94), in: RoundedRectangle(cornerRadius: 22))
                .overlay(RoundedRectangle(cornerRadius: 22).stroke(FlashPickColors.obsidianBorder, lineWidth: 1))
                .padding(.horizontal, 28)
            }

            // HUD Overlay
            VStack {
                HStack {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(FlashPickColors.neonVolt)
                            .frame(width: 8, height: 8)
                        Text("闪选")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(FlashPickColors.textPrimary)
                        Text("// \(viewModel.selectedScenario.hudCode)")
                            .font(.system(size: 12, weight: .medium, design: .monospaced))
                            .foregroundStyle(FlashPickColors.electricCyan)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(FlashPickColors.obsidianSurfaceContainer.opacity(0.84), in: Capsule())
                    .overlay(Capsule().stroke(FlashPickColors.obsidianBorder, lineWidth: 1))

                    Spacer()

                    if cameraReady && !viewModel.isFrontCamera {
                        Button {
                            viewModel.isFlashEnabled.toggle()
                        } label: {
                            Image(systemName: viewModel.isFlashEnabled ? "bolt.fill" : "bolt.slash.fill")
                                .font(.system(size: 18))
                                .foregroundStyle(viewModel.isFlashEnabled ? FlashPickColors.neonVolt : FlashPickColors.textPrimary)
                                .frame(width: 48, height: 48)
                                .background(FlashPickColors.obsidianSurfaceContainer.opacity(0.8), in: Circle())
                                .overlay(Circle().stroke(viewModel.isFlashEnabled ? FlashPickColors.neonVolt : FlashPickColors.obsidianBorder, lineWidth: 1))
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)

                Spacer()

                VStack(spacing: 14) {
                    Text(viewModel.selectedScenario.hint)
                        .font(.system(size: 13))
                        .foregroundStyle(FlashPickColors.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(FlashPickColors.obsidianSurfaceContainer.opacity(0.78), in: Capsule())
                        .overlay(Capsule().stroke(FlashPickColors.obsidianBorder.opacity(0.7), lineWidth: 1))

                    ScenarioRibbonView(selectedScenario: viewModel.selectedScenario) { preset in
                        viewModel.selectScenario(preset)
                    }

                    HStack {
                        PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 22))
                                .foregroundStyle(FlashPickColors.textPrimary)
                                .frame(width: 56, height: 56)
                                .background(FlashPickColors.obsidianSurfaceContainer.opacity(0.9), in: RoundedRectangle(cornerRadius: 18))
                                .overlay(RoundedRectangle(cornerRadius: 18).stroke(FlashPickColors.obsidianBorder, lineWidth: 1))
                        }

                        Spacer()

                        Button {
                            guard cameraReady, !viewModel.isCapturingPhoto else { return }
                            viewModel.isCapturingPhoto = true
                            camera.capturePhoto(flashEnabled: viewModel.isFlashEnabled && !viewModel.isFrontCamera) { image in
                                if let image {
                                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                    viewModel.onPhotoReady(image)
                                } else {
                                    viewModel.isCapturingPhoto = false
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

                        Spacer()

                        Button {
                            guard cameraReady else { return }
                            viewModel.isFrontCamera.toggle()
                            viewModel.isFlashEnabled = false
                            camera.configureAndStart(isFront: viewModel.isFrontCamera)
                        } label: {
                            Image(systemName: "arrow.triangle.2.circlepath.camera")
                                .font(.system(size: 22))
                                .foregroundStyle(cameraReady ? FlashPickColors.textPrimary : FlashPickColors.textSecondary.opacity(0.45))
                                .frame(width: 56, height: 56)
                                .background(FlashPickColors.obsidianSurfaceContainer.opacity(0.9), in: RoundedRectangle(cornerRadius: 18))
                                .overlay(RoundedRectangle(cornerRadius: 18).stroke(FlashPickColors.obsidianBorder, lineWidth: 1))
                        }
                        .disabled(!cameraReady)
                    }
                    .padding(.horizontal, 32)
                    .padding(.bottom, 12)
                }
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
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self),
                   let uiImage = UIImage(data: data) {
                    viewModel.onPhotoReady(uiImage)
                }
                selectedPhotoItem = nil
            }
        }
    }
}

private struct ViewfinderReticleShape: View {
    var body: some View {
        Canvas { ctx, size in
            let len: CGFloat = 28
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
