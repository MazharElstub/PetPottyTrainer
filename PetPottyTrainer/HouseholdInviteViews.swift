import AVFoundation
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

struct HouseholdInviteQRCodeSheet: View {
    @Environment(\.dismiss) private var dismiss

    let inviteeEmail: String
    let inviteCode: String?
    let shareURL: URL

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    qrCodeImage
                        .resizable()
                        .interpolation(.none)
                        .scaledToFit()
                        .frame(maxWidth: 240)
                        .padding(20)
                        .background(
                            RoundedRectangle(cornerRadius: 28, style: .continuous)
                                .fill(Color(.secondarySystemBackground))
                        )

                    VStack(spacing: 8) {
                        Text("Scan to join this household")
                            .font(.title3.weight(.semibold))
                            .multilineTextAlignment(.center)

                        Text("This invite is for \(inviteeEmail). The person joining should sign in with that same email first.")
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }

                    if let inviteCode, !inviteCode.isEmpty {
                        VStack(spacing: 8) {
                            Text("Invite code")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)

                            Text(inviteCode)
                                .font(.body.monospaced())
                                .textSelection(.enabled)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                                .frame(maxWidth: .infinity)
                                .background(
                                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                                        .fill(Color(.secondarySystemBackground))
                                )
                        }
                    }

                    Text(shareURL.absoluteString)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .textSelection(.enabled)
                }
                .padding(24)
            }
            .navigationTitle("Invite QR Code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }

    private var qrCodeImage: Image {
        Image(uiImage: QRCodeImageRenderer.makeImage(from: shareURL.absoluteString))
    }
}

struct InviteQRCodeScannerSheet: View {
    @Environment(\.dismiss) private var dismiss

    let onCodeScanned: (String) -> Void

    @State private var cameraAccessState: CameraAccessState = .checking
    @State private var scannerErrorMessage: String?

    var body: some View {
        NavigationStack {
            Group {
                switch cameraAccessState {
                case .checking:
                    ProgressView("Checking camera access...")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                case .ready:
                    ZStack(alignment: .bottom) {
                        InviteQRCodeScannerView { scannedValue in
                            onCodeScanned(scannedValue)
                        } onFailure: { message in
                            scannerErrorMessage = message
                            cameraAccessState = .unavailable
                        }
                        .ignoresSafeArea(edges: .bottom)

                        Text("Point the camera at the household invite QR code.")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 12)
                            .background(.black.opacity(0.65))
                            .clipShape(Capsule())
                            .padding(.bottom, 28)
                    }

                case .denied:
                    InviteScannerFallbackView(
                        title: "Camera access is off",
                        message: "Turn on camera access for Pet Manager in Settings, or paste the invite code instead.",
                        showsSettingsButton: true
                    )

                case .unavailable:
                    InviteScannerFallbackView(
                        title: "QR scanning isn't available here",
                        message: scannerErrorMessage ?? "You can still paste the invite link or code manually.",
                        showsSettingsButton: false
                    )
                }
            }
            .navigationTitle("Scan QR Code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") {
                        dismiss()
                    }
                }
            }
        }
        .task {
            await refreshCameraAccess()
        }
    }

    private func refreshCameraAccess() async {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            cameraAccessState = .ready
        case .notDetermined:
            let granted = await withCheckedContinuation { continuation in
                AVCaptureDevice.requestAccess(for: .video) { granted in
                    continuation.resume(returning: granted)
                }
            }
            cameraAccessState = granted ? .ready : .denied
        case .denied, .restricted:
            cameraAccessState = .denied
        @unknown default:
            cameraAccessState = .unavailable
        }
    }

    private enum CameraAccessState {
        case checking
        case ready
        case denied
        case unavailable
    }
}

struct JoinHouseholdSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var appState: AppState

    @State private var inviteInput = ""
    @State private var isShowingQRScanner = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Join Household") {
                    TextField("Paste invite link or code", text: $inviteInput, axis: .vertical)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Button {
                        isShowingQRScanner = true
                    } label: {
                        Label("Scan QR Code", systemImage: "qrcode.viewfinder")
                    }

                    Text("Use the same email address the invite was sent to. You can paste the full invite link or just the invite code.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section {
                    Button("Join Household") {
                        Task {
                            await appState.joinHousehold(inviteInput: inviteInput.trimmingCharacters(in: .whitespacesAndNewlines))
                            if appState.errorMessage == nil {
                                dismiss()
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                    .disabled(inviteInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .navigationTitle("Join Household")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Close") {
                        dismiss()
                    }
                }
            }
            .sheet(isPresented: $isShowingQRScanner) {
                InviteQRCodeScannerSheet { scannedValue in
                    inviteInput = scannedValue
                    isShowingQRScanner = false
                }
            }
        }
    }
}

private struct InviteScannerFallbackView: View {
    let title: String
    let message: String
    let showsSettingsButton: Bool

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "qrcode.viewfinder")
                .font(.system(size: 40))
                .foregroundStyle(.orange)

            Text(title)
                .font(.title3.weight(.semibold))

            Text(message)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if showsSettingsButton {
                Button("Open Settings") {
                    guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
                    UIApplication.shared.open(url)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct InviteQRCodeScannerView: UIViewControllerRepresentable {
    let onCodeScanned: (String) -> Void
    let onFailure: (String) -> Void

    func makeUIViewController(context: Context) -> InviteQRCodeScannerViewController {
        let controller = InviteQRCodeScannerViewController()
        controller.onCodeScanned = onCodeScanned
        controller.onFailure = onFailure
        return controller
    }

    func updateUIViewController(_ uiViewController: InviteQRCodeScannerViewController, context: Context) {
        uiViewController.onCodeScanned = onCodeScanned
        uiViewController.onFailure = onFailure
    }
}

private final class InviteQRCodeScannerViewController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCodeScanned: ((String) -> Void)?
    var onFailure: ((String) -> Void)?

    private let captureSession = AVCaptureSession()
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var hasCompletedScan = false

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        configureCaptureSession()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        hasCompletedScan = false
        if !captureSession.isRunning {
            DispatchQueue.global(qos: .userInitiated).async { [captureSession] in
                captureSession.startRunning()
            }
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if captureSession.isRunning {
            DispatchQueue.global(qos: .userInitiated).async { [captureSession] in
                captureSession.stopRunning()
            }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    func metadataOutput(
        _ output: AVCaptureMetadataOutput,
        didOutput metadataObjects: [AVMetadataObject],
        from connection: AVCaptureConnection
    ) {
        guard !hasCompletedScan,
              let object = metadataObjects.first as? AVMetadataMachineReadableCodeObject,
              object.type == .qr,
              let scannedValue = object.stringValue
        else {
            return
        }

        hasCompletedScan = true
        captureSession.stopRunning()
        DispatchQueue.main.async { [onCodeScanned] in
            onCodeScanned?(scannedValue)
        }
    }

    private func configureCaptureSession() {
        guard let videoDevice = AVCaptureDevice.default(for: .video) else {
            onFailure?("This device doesn't have an available camera for QR scanning.")
            return
        }

        do {
            let videoInput = try AVCaptureDeviceInput(device: videoDevice)
            guard captureSession.canAddInput(videoInput) else {
                onFailure?("The camera input couldn't be prepared for QR scanning.")
                return
            }
            captureSession.addInput(videoInput)

            let metadataOutput = AVCaptureMetadataOutput()
            guard captureSession.canAddOutput(metadataOutput) else {
                onFailure?("The QR scanner output couldn't be configured.")
                return
            }
            captureSession.addOutput(metadataOutput)
            metadataOutput.setMetadataObjectsDelegate(self, queue: .main)
            metadataOutput.metadataObjectTypes = [.qr]

            let previewLayer = AVCaptureVideoPreviewLayer(session: captureSession)
            previewLayer.videoGravity = .resizeAspectFill
            previewLayer.frame = view.bounds
            view.layer.addSublayer(previewLayer)
            self.previewLayer = previewLayer
        } catch {
            onFailure?("The camera couldn't be started for QR scanning.")
        }
    }
}

private enum QRCodeImageRenderer {
    static func makeImage(from string: String) -> UIImage {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"

        let transform = CGAffineTransform(scaleX: 12, y: 12)
        let outputImage = filter.outputImage?.transformed(by: transform)
        let colored = outputImage.flatMap { image -> CIImage? in
            let colorFilter = CIFilter.falseColor()
            colorFilter.inputImage = image
            colorFilter.color0 = CIColor(color: .black)
            colorFilter.color1 = CIColor(color: .white)
            return colorFilter.outputImage
        }

        guard let finalImage = colored,
              let cgImage = context.createCGImage(finalImage, from: finalImage.extent)
        else {
            return UIImage()
        }

        return UIImage(cgImage: cgImage)
    }
}
