import AVFoundation
import ComposableArchitecture
import PhotosUI
import SwiftUI
import Vision
import VisionKit

struct CodeScannerView: View {
    @State private var run = ToolRun()
    @State private var found: [ScannedCode] = []
    @State private var isScanning = false
    @State private var photo: PhotosPickerItem?
    @State private var note: String?
    @State private var products: [String: String] = [:]
    @State private var editing: ScannedCode?
    @Dependency(\.systemActions) private var system

    var body: some View {
        ToolPage(title: "Scan a QR or barcode", purpose: "Reads QR codes, product barcodes, Aztec, Data Matrix, PDF417 and more. You can read several in a row.", run: run) {
            if DataScannerViewController.isSupported {
                Button("Scan with the camera", systemImage: "qrcode.viewfinder") { startCamera() }.buttonStyle(.big(.filled))
            } else {
                Text("This device can’t scan live. Choose a photo with a code instead.").font(.title3)
            }
            PhotosPicker(selection: $photo, matching: .images) { Label("Read a code in a photo", systemImage: "photo") }.buttonStyle(.big(.outlined))
            if let note { Text(note).font(.title3.weight(.bold)) }
            ForEach(found, id: \.text) { card($0) }
            if found.count > 1 {
                ShareLink(item: found.map(\.text).joined(separator: "\n")) { Label("Share all \(found.count)", systemImage: "square.and.arrow.up") }
                    .buttonStyle(.big(.outlined))
            }
        }
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            read(item)
        }
        .fullScreenCover(isPresented: $isScanning) { LiveScanner(kind: .codes) { add($0) } }
        .sheet(item: $editing) { code in
            EditorView(store: Store(initialState: EditorFeature.State(
                tag: Tag(name: code.product.flatMap { products[$0] } ?? "", payload: code.payload), isNew: true
            )) { EditorFeature() })
        }
    }

    private func card(_ code: ScannedCode) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(code.action?.summary ?? code.text).font(.title2.weight(.bold)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            if let product = code.product, let name = products[product] { Text(name).font(.title3) }
            if let action = code.action {
                Button(action.buttonTitle, systemImage: action.symbol) { Task { note = await ActionRunner()(action) } }.buttonStyle(.big(.filled))
            }
            if let product = code.product, products[product] == nil {
                Button("Look up the product", systemImage: "magnifyingglass") { lookUp(product) }
                    .buttonStyle(.big(.filled))
                    .accessibilityHint("Sends the number to Open Food Facts, a free food database.")
            }
            HStack(spacing: 20) {
                Button("Copy", systemImage: "doc.on.doc") { Task { await system.copy(code.text); note = "Copied." } }
                Button("Put on a tag", systemImage: "square.and.pencil") { editing = code }
            }
            .buttonStyle(.words)
            Divider()
        }
    }

    private func add(_ code: ScannedCode) {
        guard !found.contains(where: { $0.text == code.text }) else { return }
        note = nil
        found.insert(code, at: 0)
    }

    private func startCamera() {
        Task {
            if await AVCaptureDevice.requestAccess(for: .video) { isScanning = true } else {
                note = "Labelo can’t use the camera. You can allow it in the Settings app, under Labelo."
            }
        }
    }

    private func read(_ item: PhotosPickerItem) {
        run {
            guard let data = try await item.loadTransferable(type: Data.self) else { return nil }
            let codes = try await Task.detached {
                let request = VNDetectBarcodesRequest()
                try VNImageRequestHandler(data: data).perform([request])
                return (request.results ?? []).compactMap { result in result.payloadStringValue.map { ScannedCode(text: $0, isProduct: result.symbology.isProduct) } }
            }.value
            guard !codes.isEmpty else {
                throw NFCProblem.other(title: "No code in that photo", advice: "Choose one where the whole code is sharp and has some space around it.")
            }
            codes.forEach(add)
            return codes.count == 1 ? "Code read." : "\(codes.count) codes read."
        }
    }

    private func lookUp(_ product: String) {
        run {
            struct Answer: Decodable {
                struct Product: Decodable { var product_name: String?, brands: String?, quantity: String? }
                var product: Product?
            }
            let url = URL(string: "https://world.openfoodfacts.org/api/v2/product/\(product).json?fields=product_name,brands,quantity")!
            guard let (data, _) = try? await URLSession.shared.data(from: url) else {
                throw NFCProblem.other(title: "No connection", advice: "Looking up a product needs the internet.")
            }
            let item = try? JSONDecoder().decode(Answer.self, from: data).product
            let words = [item?.product_name, item?.brands, item?.quantity].compactMap { $0?.nonEmpty }.joined(separator: ", ")
            guard !words.isEmpty else {
                throw NFCProblem.other(title: "That product isn’t listed", advice: "Open Food Facts mostly knows food and drinks.")
            }
            products[product] = words
            return words
        }
    }
}

extension ScannedCode: Identifiable { var id: String { text } }

extension VNBarcodeSymbology {
    var isProduct: Bool { [.ean13, .ean8, .upce, .gs1DataBar].contains(self) }
}

/// The live camera. It reads codes until it is closed, or the lines at the bottom of a passport once.
struct LiveScanner: View {
    enum Kind { case codes, documentLines }
    let kind: Kind
    let found: (ScannedCode) -> Void
    @State private var last: String?
    @State private var hasLight = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Camera(kind: kind) { code in
            guard code.text != last else { return }
            last = code.text
            found(code)
            AccessibilityNotification.Announcement(kind == .codes ? code.text : "Lines read").post()
            if kind == .documentLines { dismiss() }
        }
        .ignoresSafeArea()
        .sensoryFeedback(.success, trigger: last)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 14) {
                Text(last ?? (kind == .codes ? "Point the camera at a code." : "Point the camera at the lines with < signs."))
                    .font(.title3.weight(.semibold))
                    .lineLimit(3)
                    .frame(maxWidth: .infinity)
                HStack(spacing: 12) {
                    Button(hasLight ? "Light off" : "Light on") { hasLight.toggle(); setLight(hasLight) }.buttonStyle(.big(.outlined))
                    Button("Done") { dismiss() }.buttonStyle(.big(.filled))
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(20)
            .background(Theme.paper)
        }
        .onDisappear { setLight(false) }
        .accessibilityAction(.escape) { dismiss() }
    }

    private func setLight(_ on: Bool) {
        guard let camera = AVCaptureDevice.default(for: .video), camera.hasTorch, (try? camera.lockForConfiguration()) != nil else { return }
        camera.torchMode = on ? .on : .off
        camera.unlockForConfiguration()
    }

    private struct Camera: UIViewControllerRepresentable {
        let kind: Kind
        let found: (ScannedCode) -> Void

        func makeCoordinator() -> Coordinator { Coordinator(found: found) }

        func makeUIViewController(context: Context) -> DataScannerViewController {
            let camera = DataScannerViewController(
                recognizedDataTypes: kind == .codes ? [.barcode()] : [.text(languages: ["en-US"])],
                qualityLevel: kind == .codes ? .balanced : .accurate,
                recognizesMultipleItems: kind == .documentLines, isHighlightingEnabled: true
            )
            camera.delegate = context.coordinator
            try? camera.startScanning()
            return camera
        }

        func updateUIViewController(_ camera: DataScannerViewController, context: Context) { context.coordinator.found = found }
        static func dismantleUIViewController(_ camera: DataScannerViewController, coordinator: Coordinator) { camera.stopScanning() }
    }

    private final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var found: (ScannedCode) -> Void
        init(found: @escaping (ScannedCode) -> Void) { self.found = found }

        func dataScanner(_ camera: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) { read(allItems) }
        func dataScanner(_ camera: DataScannerViewController, didUpdate items: [RecognizedItem], allItems: [RecognizedItem]) { read(allItems) }

        private func read(_ items: [RecognizedItem]) {
            var lines: [(y: CGFloat, text: String)] = []
            for item in items {
                switch item {
                case .barcode(let code):
                    if let text = code.payloadStringValue { found(ScannedCode(text: text, isProduct: code.observation.symbology.isProduct)) }
                case .text(let text): lines.append((item.bounds.topLeft.y, text.transcript))
                @unknown default: break
                }
            }
            let sorted = lines.sorted { $0.y < $1.y }.map(\.text)
            if let key = TravelDocumentKey(lines: sorted) { found(ScannedCode(text: [key.number, key.birth, key.expiry].joined(separator: "\n"))) }
        }
    }
}
