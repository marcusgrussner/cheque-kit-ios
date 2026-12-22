import AVFoundation
@_spi(Experimental) import ChequeKit
import Combine
import SwiftUI

/// The outcome of a camera scan: the accepted reading, how long it took and how many frames were read.
struct CameraScan {
    let reading: CMC7Reading
    let seconds: Double
    let framesRead: Int
}

/// Scans a cheque with the camera until two frames agree, to check the experimental capture engine on a device.
///
/// Nothing is saved or logged: frames stay in memory, and the reading is only shown on screen.
struct CameraScanView: View {
    let onFinish: (CameraScan?) -> Void

    @StateObject private var counter = FrameCounter()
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
                    Text("Frames read: \(counter.framesRead)").font(.body.monospacedDigit())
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

    /// Asks for the camera, then reads frames until two agree. Leaving the screen cancels the task, which stops the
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
        let reader = FrameReader { frame in
            await counter.count()
            return try await ChequeReader().read(frame)
        }
        let start = Date()
        guard let reading = await reader.agreedReading(from: camera) else { return }
        onFinish(
            CameraScan(reading: reading, seconds: Date().timeIntervalSince(start), framesRead: counter.framesRead))
    }
}

/// Counts the frames the reader reads, for the screen.
final class FrameCounter: ObservableObject {
    @Published private(set) var framesRead = 0

    func count() {
        framesRead += 1
    }
}
