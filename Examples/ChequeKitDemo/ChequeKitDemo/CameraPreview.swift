import AVFoundation
import SwiftUI

/// Shows what a capture session sees, turned to match the screen's orientation.
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspect
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {}
}

/// A view backed by a preview layer, which turns the preview whenever the screen rotates.
final class PreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    var previewLayer: AVCaptureVideoPreviewLayer {
        // The layer class above makes this cast always succeed.
        // swift-format-ignore: NeverForceUnwrap
        layer as! AVCaptureVideoPreviewLayer
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let connection = previewLayer.connection, let orientation = window?.windowScene?.interfaceOrientation
        else { return }
        let degrees: CGFloat =
            switch orientation {
            case .landscapeRight: 0
            case .portraitUpsideDown: 270
            case .landscapeLeft: 180
            default: 90
            }
        if #available(iOS 17, *) {
            if connection.isVideoRotationAngleSupported(degrees) {
                connection.videoRotationAngle = degrees
            }
        } else if connection.isVideoOrientationSupported {
            connection.videoOrientation =
                switch orientation {
                case .landscapeRight: .landscapeRight
                case .portraitUpsideDown: .portraitUpsideDown
                case .landscapeLeft: .landscapeLeft
                default: .portrait
                }
        }
    }
}
