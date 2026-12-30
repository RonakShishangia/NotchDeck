@preconcurrency import AVFoundation
import SwiftUI

struct CameraView: View {
    @EnvironmentObject var camera: CameraController

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            preview
                .frame(width: 320, height: 196)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(camera.isRunning ? Color.green : Theme.tertiary)
                        .frame(width: 7, height: 7)
                    Text(statusText)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(Theme.secondary)
                }
                Text("Mirror").font(.system(size: 18, weight: .semibold))
                Text("A quick look before a call. The camera turns off the moment you leave this tab or the notch closes.")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack {
                    Text("Mirror image").font(.system(size: 12, weight: .medium))
                    Spacer()
                    Toggle("Mirror image", isOn: $camera.mirrored)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .tint(Theme.accent)
                }

                if camera.devices.count > 1 {
                    HStack {
                        Text("Camera").font(.system(size: 12, weight: .medium))
                        Spacer()
                        Picker("Camera", selection: $camera.selectedDeviceID) {
                            ForEach(camera.devices, id: \.uniqueID) { device in
                                Text(device.localizedName).tag(Optional(device.uniqueID))
                            }
                        }
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: 168)
                    }
                }

                Spacer(minLength: 0)
                PillButton(title: String(localized: "Open Photo Booth"), symbol: "camera") { camera.openPhotoBooth() }
            }
            .padding(.top, 4)
        }
    }

    private var statusText: String {
        switch camera.status {
        case .authorized: return camera.isRunning ? String(localized: "Camera on") : String(localized: "Starting camera…")
        case .notDetermined: return String(localized: "Waiting for permission")
        default: return String(localized: "Camera access is off")
        }
    }

    @ViewBuilder private var preview: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(Color.white.opacity(0.05))
            switch camera.status {
            case .authorized:
                CameraPreview(session: camera.session, mirrored: camera.mirrored, isRunning: camera.isRunning)
                    .opacity(camera.isRunning ? 1 : 0)
                if camera.isRunning {
                    HStack(spacing: 5) {
                        Circle().fill(Color.green).frame(width: 6, height: 6)
                        Text("LIVE").font(.system(size: 9.5, weight: .bold)).tracking(0.5)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.black.opacity(0.55)))
                    .padding(10)
                } else {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            case .notDetermined:
                placeholder(symbol: "camera", text: String(localized: "Allow camera access in the prompt to see yourself."))
            default:
                VStack(spacing: 10) {
                    placeholder(symbol: "video.slash.fill", text: String(localized: "Camera access is turned off for NotchDeck."))
                    PillButton(title: String(localized: "Open Privacy Settings"), symbol: "gearshape") { camera.openPrivacySettings() }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func placeholder(symbol: String, text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.secondary)
            Text(text)
                .font(.system(size: 11))
                .foregroundStyle(Theme.secondary)
                .multilineTextAlignment(.center)
                .frame(width: 220)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct CameraPreview: NSViewRepresentable {
    let session: AVCaptureSession
    let mirrored: Bool
    let isRunning: Bool

    func makeNSView(context: Context) -> CameraPreviewNSView {
        CameraPreviewNSView(session: session)
    }

    func updateNSView(_ view: CameraPreviewNSView, context: Context) {
        view.mirrored = mirrored
        view.refresh()
    }
}

final class CameraPreviewNSView: NSView {
    private let previewLayer: AVCaptureVideoPreviewLayer
    var mirrored = true

    init(session: AVCaptureSession) {
        previewLayer = AVCaptureVideoPreviewLayer(session: session)
        super.init(frame: .zero)
        layer = CALayer()
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        previewLayer.videoGravity = .resizeAspectFill
        layer?.addSublayer(previewLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layout() {
        super.layout()
        refresh()
    }

    func refresh() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Keep the connection unmirrored and flip the layer ourselves, so the result is deterministic.
        if let connection = previewLayer.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = false
        }
        previewLayer.bounds = bounds
        previewLayer.position = CGPoint(x: bounds.midX, y: bounds.midY)
        previewLayer.setAffineTransform(mirrored ? CGAffineTransform(scaleX: -1, y: 1) : .identity)
        CATransaction.commit()
    }
}
