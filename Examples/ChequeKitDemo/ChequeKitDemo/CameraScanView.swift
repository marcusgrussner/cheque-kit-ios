import AVFoundation
@_spi(Experimental) import ChequeKit
import SwiftUI

/// The outcome of a camera scan: the front of the cheque and how long it took.
struct CameraScan {
    let front: ChequeScanner.FrontScan
    let seconds: Double
}

/// Scans the front of a cheque with the camera, to check the experimental capture engine on a device.
///
/// Nothing is saved or logged: frames and photos stay in memory, and the outcome is only shown on screen.
struct CameraScanView: View {
    let onFinish: (CameraScan?) -> Void

    @State private var scanner: ChequeScanner?
    @State private var failure: String?
    @State private var issues: Set<QualityIssue> = []

    private static let instruction =
        "Lay the cheque on a dark surface. Hold the phone sideways, top to the left, and fit the cheque in the outline."

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let scanner {
                CameraPreview(session: scanner.session).ignoresSafeArea()
                ChequeOutline().ignoresSafeArea()
            }
            VStack {
                Text(failure ?? Self.guidance(for: issues) ?? Self.instruction)
                    .padding(8)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
                Spacer()
                HStack {
                    Spacer()
                    Button("Cancel") { onFinish(nil) }
                }
                .padding(8)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
            }
            .padding()
        }
        .task { await scan() }
    }

    /// Asks for the camera, then scans the front of the cheque. Leaving the screen cancels the task, which stops the
    /// camera.
    private func scan() async {
        // Without access the scanner says so when it is created.
        _ = await AVCaptureDevice.requestAccess(for: .video)
        do {
            let scanner = try ChequeScanner()
            self.scanner = scanner
            let start = Date()
            let front = try await scanner.scanFront { @MainActor issues in
                self.issues = issues
            }
            onFinish(CameraScan(front: front, seconds: Date().timeIntervalSince(start)))
        } catch is CancellationError {
            // The screen is gone.
        } catch {
            failure = Self.message(for: error)
        }
    }

    /// What to ask for first, as one change at a time is easier to follow.
    private static func guidance(for issues: Set<QualityIssue>) -> String? {
        if issues.contains(.cutOff) { return "Fit the whole cheque in the outline." }
        if issues.contains(.tooFar) { return "Move closer to the cheque." }
        if issues.contains(.tooDark) { return "Find more light." }
        if issues.contains(.tooBright) { return "Find a place with less light." }
        if issues.contains(.moving) { return "Hold the phone still." }
        // Without a cheque in view, the instruction says what to do.
        return nil
    }

    private static func message(for error: any Error) -> String {
        switch error {
        case ChequeScanner.SetupError.cameraUnavailable:
            "This device has no back camera, as on the simulator."
        case ChequeScanner.SetupError.unsupported:
            "This device's camera cannot give frames large enough to read."
        case ChequeScanner.SetupError.accessNotGranted:
            "Camera access is off. Turn it on in Settings to scan."
        case ChequeScanner.ScanError.photosRejected:
            "The photos did not match what the camera read. Cancel and try again."
        case ChequeScanner.ScanError.cameraFailed:
            "The camera stopped working. Cancel and try again."
        default:
            "The camera could not be set up."
        }
    }
}
