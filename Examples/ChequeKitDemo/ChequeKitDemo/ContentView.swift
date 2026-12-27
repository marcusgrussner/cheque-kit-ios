@_spi(Experimental) import ChequeKit
import SwiftUI

struct ContentView: View {
    @State private var isPicking = false
    @State private var isReading = false
    @State private var reading: CMC7Reading?
    @State private var failure: String?
    @State private var isScanning = false
    @State private var scan: CameraScan?

    var body: some View {
        NavigationView {
            List {
                Section {
                    Button("Choose a photo of a cheque") { isPicking = true }
                        .disabled(isReading)
                    if isReading {
                        ProgressView("Reading…")
                    }
                }
                Section {
                    Button("Scan with the camera") { isScanning = true }
                        .disabled(isReading)
                } footer: {
                    Text("Experimental: scans the front, then the back. Needs 4K video.")
                }
                if let scan {
                    Section("Camera scan") {
                        side("Front", scan.front.image, seconds: scan.frontSeconds)
                        side("Back", scan.back.image, seconds: scan.backSeconds)
                    }
                    ReadingSection(reading: scan.front.reading)
                }
                if let reading {
                    ReadingSection(reading: reading)
                }
                if let failure {
                    Section {
                        Text(failure).foregroundColor(.red)
                    }
                }
            }
            .navigationTitle("ChequeKit")
        }
        .sheet(isPresented: $isPicking) {
            PhotoPicker(onSelect: startReading, onPick: read)
        }
        .fullScreenCover(isPresented: $isScanning) {
            CameraScanView { outcome in
                isScanning = false
                guard let outcome else { return }
                reading = nil
                failure = nil
                scan = outcome
            }
        }
    }

    @ViewBuilder
    private func side(_ name: String, _ image: CGImage, seconds: Double) -> some View {
        Text(String(format: "\(name): %.1f s, %d × %d pixels", seconds, image.width, image.height))
        Image(decorative: image, scale: 1).resizable().scaledToFit()
    }

    /// Marks the app busy from the moment a photo is chosen, so that no second photo can be chosen while the first
    /// one loads and is read.
    private func startReading() {
        reading = nil
        scan = nil
        failure = nil
        isReading = true
    }

    private func read(_ image: UIImage?) {
        guard let photo = image?.uprightCGImage() else {
            failure = "The photo could not be loaded."
            isReading = false
            return
        }
        Task {
            defer { isReading = false }
            do {
                reading = try await ChequeReader().read(photo)
            } catch ChequeReader.ReadError.chequeNotFound {
                failure = "No cheque found in the photo."
            } catch ChequeReader.ReadError.lineNotFound {
                failure = "No CMC-7 line could be read on the cheque."
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}

#Preview {
    ContentView()
}
