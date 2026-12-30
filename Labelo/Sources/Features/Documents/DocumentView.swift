import ComposableArchitecture
import SwiftUI
import Vision
import VisionKit

struct DocumentView: View {
    @State private var run = ToolRun()
    @State private var isScanning = false
    @State private var file: URL?
    @State private var words = ""
    @Dependency(\.systemActions) private var system

    var body: some View {
        ToolPage(title: "Scan a document", purpose: "Turns paper into a PDF you can search and copy from. Everything happens on your iPhone.", run: run) {
            if let file {
                ShareLink(item: file) { Label("Save or share the PDF", systemImage: "square.and.arrow.up") }.buttonStyle(.big(.filled))
                if !words.isEmpty {
                    Button("Copy the words", systemImage: "doc.on.doc") { Task { await system.copy(words) } }.buttonStyle(.big(.outlined))
                    Text(words).font(.body).textSelection(.enabled)
                }
            }
            if VNDocumentCameraViewController.isSupported {
                Button(file == nil ? "Start scanning" : "Scan another", systemImage: "doc.viewfinder") { isScanning = true }
                    .buttonStyle(.big(file == nil ? .filled : .outlined))
                    .disabled(run.isWorking)
            } else {
                Text("This device has no camera that can scan documents.").font(.title3)
            }
        }
        .fullScreenCover(isPresented: $isScanning) {
            Camera { pages in
                isScanning = false
                guard !pages.isEmpty else { return }
                run {
                    let result = try await Task.detached { try Self.pdf(pages) }.value
                    (file, words) = result
                    return pages.count == 1 ? "1 page scanned." : "\(pages.count) pages scanned."
                }
            }
            .ignoresSafeArea()
        }
    }

    /// Draws each page, with its words on top where nobody sees them but every PDF reader finds them.
    nonisolated static func pdf(_ pages: [UIImage]) throws -> (URL, String) {
        let url = URL.temporaryDirectory.appending(path: "Scan \(Date.now.formatted(.iso8601.year().month().day())).pdf")
        var all: [String] = []
        var problem: Error?
        try UIGraphicsPDFRenderer(bounds: .zero).writePDF(to: url) { context in
            for page in pages {
                let width = 595.0, bounds = CGRect(x: 0, y: 0, width: width, height: width * page.size.height / page.size.width)
                context.beginPage(withBounds: bounds, pageInfo: [:])
                (page.jpegData(compressionQuality: 0.7).flatMap(UIImage.init) ?? page).draw(in: bounds)
                let request = VNRecognizeTextRequest()
                request.automaticallyDetectsLanguage = true
                guard let picture = page.cgImage else { continue }
                do {
                    try VNImageRequestHandler(cgImage: picture, orientation: CGImagePropertyOrientation(page.imageOrientation)).perform([request])
                } catch { problem = error }
                var lines: [String] = []
                context.cgContext.setTextDrawingMode(.invisible)
                for result in request.results ?? [] {
                    guard let line = result.topCandidates(1).first?.string else { continue }
                    lines.append(line)
                    let box = result.boundingBox
                    let place = CGRect(x: box.minX * bounds.width, y: (1 - box.maxY) * bounds.height, width: box.width * bounds.width, height: box.height * bounds.height)
                    let font = UIFont.systemFont(ofSize: max(1, place.height * 0.8))
                    let natural = (line as NSString).size(withAttributes: [.font: font]).width
                    (line as NSString).draw(at: place.origin, withAttributes: [.font: font.withSize(font.pointSize * min(1, place.width / max(1, natural)))])
                }
                context.cgContext.setTextDrawingMode(.fill)
                all.append(lines.joined(separator: "\n"))
            }
        }
        if let problem, all.allSatisfy(\.isEmpty) { throw problem }
        return (url, all.filter { !$0.isEmpty }.joined(separator: "\n\n"))
    }

    private struct Camera: UIViewControllerRepresentable {
        let finished: ([UIImage]) -> Void
        func makeCoordinator() -> Coordinator { Coordinator(finished: finished) }
        func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
            let camera = VNDocumentCameraViewController()
            camera.delegate = context.coordinator
            return camera
        }
        func updateUIViewController(_ camera: VNDocumentCameraViewController, context: Context) {}
    }

    private final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let finished: ([UIImage]) -> Void
        init(finished: @escaping ([UIImage]) -> Void) { self.finished = finished }
        func documentCameraViewController(_ camera: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            finished((0..<scan.pageCount).map(scan.imageOfPage))
        }
        func documentCameraViewControllerDidCancel(_ camera: VNDocumentCameraViewController) { finished([]) }
        func documentCameraViewController(_ camera: VNDocumentCameraViewController, didFailWithError error: Error) { finished([]) }
    }
}

private extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        self = switch orientation {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .upMirrored: .upMirrored
        case .downMirrored: .downMirrored
        case .leftMirrored: .leftMirrored
        case .rightMirrored: .rightMirrored
        @unknown default: .up
        }
    }
}
