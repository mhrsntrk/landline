import AVFoundation
import SwiftUI

/// Reads the code `landlined` prints. Nothing is recorded: frames go to the
/// system's code reader and the only thing that comes out is a computer's name.
struct CodeScannerSheet: View {
    let onFound: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var access: Access = .asking
    @State private var wrongCode = false

    private enum Access { case asking, ready, denied, noCamera }

    var body: some View {
        VStack(spacing: 0) {
            SettingHeader(title: "SCAN THE CODE", annotation: "ON YOUR COMPUTER'S SCREEN", leading: .close)
            switch access {
            case .asking:
                Spacer()
            case .ready:
                CodeCamera { text in
                    guard let name = SetupLink.hostname(from: text) else {
                        wrongCode = true
                        return
                    }
                    onFound(name)
                    dismiss()
                }
                .ignoresSafeArea(edges: .bottom)
                .overlay(alignment: .bottom) {
                    Text(wrongCode
                         ? "That is a different code. Scan the one Landline printed."
                         : "Point the camera at the code in the terminal.")
                        .llProse(Theme.inkBright)
                        .padding(Theme.Metric.gutter)
                        .frame(maxWidth: .infinity)
                        .background(Theme.panel)
                }
            case .denied:
                message("The camera is off for Landline. Turn it on in Settings, or type the address instead.") {
                    Button("OPEN SETTINGS") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .buttonStyle(InstrumentButtonStyle(emphasis: .primary))
                }
            case .noCamera:
                message("There is no camera here. Type the address instead.") { EmptyView() }
            }
        }
        .background(Theme.ground.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .task {
            guard AVCaptureDevice.default(for: .video) != nil else { access = .noCamera; return }
            access = await AVCaptureDevice.requestAccess(for: .video) ? .ready : .denied
        }
    }

    private func message<Action: View>(_ text: String, @ViewBuilder action: () -> Action) -> some View {
        VStack(alignment: .leading, spacing: Theme.Metric.grid * 4) {
            Text(text).llProse().fixedSize(horizontal: false, vertical: true)
            action()
            Spacer()
        }
        .padding(Theme.Metric.gutter)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct CodeCamera: UIViewRepresentable {
    let onCode: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onCode: onCode) }

    func makeUIView(context: Context) -> Preview {
        let view = Preview()
        view.preview.session = context.coordinator.session
        view.preview.videoGravity = .resizeAspectFill
        context.coordinator.start()
        return view
    }

    func updateUIView(_ view: Preview, context: Context) { context.coordinator.onCode = onCode }

    static func dismantleUIView(_ view: Preview, coordinator: Coordinator) { coordinator.stop() }

    final class Preview: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

        override func layoutSubviews() {
            super.layoutSubviews()
            // The preview does not follow the interface by itself.
            let angle: CGFloat = switch window?.windowScene?.interfaceOrientation {
            case .landscapeRight: 0
            case .landscapeLeft: 180
            case .portraitUpsideDown: 270
            default: 90
            }
            if let connection = preview.connection, connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
            }
        }
    }

    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        let session = AVCaptureSession()
        var onCode: (String) -> Void
        /// The camera reads the same code many times a second.
        private var lastCode: String?
        private let queue = DispatchQueue(label: "landline.code-scanner")

        init(onCode: @escaping (String) -> Void) { self.onCode = onCode }

        func start() {
            queue.async { [self] in
                guard let camera = AVCaptureDevice.default(for: .video),
                      let input = try? AVCaptureDeviceInput(device: camera), session.canAddInput(input) else { return }
                session.addInput(input)
                let output = AVCaptureMetadataOutput()
                guard session.canAddOutput(output) else { return }
                session.addOutput(output)
                guard output.availableMetadataObjectTypes.contains(.qr) else { return }
                output.metadataObjectTypes = [.qr]
                output.setMetadataObjectsDelegate(self, queue: .main)
                session.startRunning()
            }
        }

        func stop() { queue.async { [session] in session.stopRunning() } }

        func metadataOutput(_ output: AVCaptureMetadataOutput,
                            didOutput objects: [AVMetadataObject], from connection: AVCaptureConnection) {
            guard let text = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue,
                  text != lastCode else { return }
            lastCode = text
            onCode(text)
        }
    }
}
