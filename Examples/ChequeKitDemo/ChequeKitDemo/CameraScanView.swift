import AVFoundation
@_spi(Experimental) import ChequeKit
import Combine
import SwiftUI

/// The outcome of a camera scan: the accepted cheque and reading, how long it took and how many images were read.
struct CameraScan {
    let cheque: CGImage
    let reading: CMC7Reading
    let seconds: Double
    let imagesRead: Int
}

/// Scans a cheque with the camera until two frames and a photo agree, to check the experimental capture engine on a device.
///
/// Nothing is saved or logged: frames and photos stay in memory, and the outcome is only shown on screen.
struct CameraScanView: View {
    let onFinish: (CameraScan?) -> Void

    @StateObject private var counter = ImageCounter()
    @State private var source: CameraFrameSource?
    @State private var failure: String?

    private static let instruction =
        "Lay the cheque on a dark surface. Hold the phone sideways, top to the left, and fit the cheque in the outline."

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let source {
                CameraPreview(session: source.session).ignoresSafeArea()
                ChequeOutline().ignoresSafeArea()
            }
            VStack {
                Text(failure ?? Self.instruction)
                    .padding(8)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 8))
                Spacer()
                HStack {
                    Text("Images read: \(counter.imagesRead)").font(.body.monospacedDigit())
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
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            failure = "Camera access is off. Turn it on in Settings to scan."
            return
        }
        let camera: CameraFrameSource
        do {
            camera = try CameraFrameSource()
        } catch .cameraUnavailable {
            failure = "This device has no back camera, as on the simulator."
            return
        } catch .unsupported {
            failure = "This device's camera cannot give frames large enough to read."
            return
        } catch {
            failure = "The camera could not be set up."
            return
        }
        source = camera

        let counter = counter
        let scanner = FrontScanner { image in
            await counter.count()
            return try await ChequeReader().readCheque(in: image)
        }
        let start = Date()
        do {
            let result = try await scanner.scan(from: camera)
            onFinish(
                CameraScan(
                    cheque: result.image, reading: result.reading, seconds: Date().timeIntervalSince(start),
                    imagesRead: counter.imagesRead))
        } catch FrontScanner.ScanError.photosRejected {
            failure = "The photos did not match what the camera read. Cancel and try again."
        } catch {
            // The scan was cancelled: the screen is gone.
        }
    }
}

/// Counts the frames and photos the reader reads, for the screen.
final class ImageCounter: ObservableObject {
    @Published private(set) var imagesRead = 0

    func count() {
        imagesRead += 1
    }
}
