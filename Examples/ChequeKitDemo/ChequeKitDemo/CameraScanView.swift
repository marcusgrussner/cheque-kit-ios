import AVFoundation
@_spi(Experimental) import ChequeKit
import SwiftUI

/// The outcome of a camera scan: both sides of the cheque and how long each took.
struct CameraScan {
    let front: ChequeScanner.FrontScan
    let frontSeconds: Double
    let back: ChequeScanner.BackScan
    let backSeconds: Double
}

/// Scans both sides of a cheque with the camera, to check the experimental capture engine on a device.
///
/// Nothing is saved or logged: frames and photos stay in memory, and the outcome is only shown on screen.
struct CameraScanView: View {
    let onFinish: (CameraScan?) -> Void

    @State private var scanner: ChequeScanner?
    @State private var front: ChequeScanner.FrontScan?
    @State private var frontSeconds = 0.0
    /// Counts the attempts, as a new one starts a new task.
    @State private var attempt = 0
    @State private var failure: String?
    @State private var issues: Set<QualityIssue> = []

    private static let instruction =
        "Lay the cheque on a dark surface. Hold the phone sideways, top to the left, and fit the cheque in the outline."

    private static let backInstruction = "Now turn the cheque over, and fit it in the outline."

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let scanner {
                CameraPreview(session: scanner.session).ignoresSafeArea()
                ChequeOutline().ignoresSafeArea()
            }
            VStack {
                Text(failure ?? Self.guidance(for: issues) ?? (front == nil ? Self.instruction : Self.backInstruction))
                    .padding(8)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
                Spacer()
                HStack {
                    if scanner != nil, failure != nil {
                        Button("Try again") { attempt += 1 }
                    }
                    Spacer()
                    Button("Cancel") { onFinish(nil) }
                }
                .padding(8)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
            }
            .padding()
        }
        .task(id: attempt) { await scan() }
    }

    /// Asks for the camera, then scans the front of the cheque and the back. Another attempt goes on from the front, if
    /// it was scanned already. Leaving the screen cancels the task, which stops the camera.
    private func scan() async {
        failure = nil
        issues = []
        // Without access the scanner says so when it is created.
        _ = await AVCaptureDevice.requestAccess(for: .video)
        do {
            let scanner = try self.scanner ?? ChequeScanner()
            self.scanner = scanner
            let front: ChequeScanner.FrontScan
            if let scanned = self.front {
                front = scanned
            } else {
                let start = Date()
                front = try await scanner.scanFront { @MainActor issues in self.issues = issues }
                frontSeconds = Date().timeIntervalSince(start)
                self.front = front
                issues = []
            }
            let start = Date()
            let back = try await scanner.scanBack(after: front) { @MainActor issues in self.issues = issues }
            onFinish(
                CameraScan(
                    front: front, frontSeconds: frontSeconds, back: back,
                    backSeconds: Date().timeIntervalSince(start)))
        } catch is CancellationError {
            // The screen is gone.
        } catch {
            failure = Self.message(for: error)
        }
    }

    /// What to ask for first, as one change at a time is easier to follow.
    private static func guidance(for issues: Set<QualityIssue>) -> String? {
        if issues.contains(.notTurnedOver) { return "Turn the cheque over." }
        if issues.contains(.cutOff) { return "Fit the whole cheque in the outline." }
        if issues.contains(.tooFar) { return "Move closer to the cheque." }
        if issues.contains(.tooDark) { return "Find more light." }
        if issues.contains(.tooBright) { return "Find a place with less light." }
        if issues.contains(.moving) { return "Hold the phone still." }
        if issues.contains(.blurred) { return "The picture is blurred. Move back a little." }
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
            "The photos were not good enough. Try again."
        case ChequeScanner.ScanError.cameraFailed:
            "The camera stopped working. Try again."
        default:
            "The camera could not be set up."
        }
    }
}
