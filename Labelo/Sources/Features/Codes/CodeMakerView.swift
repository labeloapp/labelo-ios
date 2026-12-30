import CoreImage.CIFilterBuiltins
import PhotosUI
import SwiftUI

struct CodeMakerView: View {
    private enum Kind: String, CaseIterable, Identifiable {
        case link = "Link or text", wiFi = "Wi-Fi", contact = "Contact"
        var id: Self { self }
    }

    @State private var run = ToolRun()
    @State private var kind = Kind.link
    @State private var first = ""
    @State private var second = ""
    @State private var third = ""
    @State private var ink = Color.black
    @State private var paper = Color.white
    @State private var picked: PhotosPickerItem?
    @State private var logo: UIImage?

    var body: some View {
        ToolPage(title: "Make a QR code", purpose: "For people whose phone can’t read tags, or to print next to one.", run: run) {
            Picker("Kind", selection: $kind) { ForEach(Kind.allCases) { Text($0.rawValue) } }
                .pickerStyle(.menu)
                .font(.title3)
                .frame(minHeight: 44)
            switch kind {
            case .link: EntryField(title: "Link or text", text: $first, sample: "example.com", keyboard: .URL)
            case .wiFi:
                EntryField(title: "Network name", text: $first, keyboard: .asciiCapable)
                EntryField(title: "Password", text: $second, keyboard: .asciiCapable)
            case .contact:
                EntryField(title: "Name", text: $first)
                EntryField(title: "Phone", text: $second, keyboard: .phonePad)
                EntryField(title: "Email", text: $third, keyboard: .emailAddress)
            }
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.none)
                    .scaledToFit()
                    .frame(maxWidth: 320)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("QR code")
                if !Self.isReadable(image, as: text) {
                    Label("Phones can’t read it like this. Choose a darker color for the code or a lighter background.", systemImage: "exclamationmark.triangle.fill")
                        .font(.title3.weight(.semibold))
                }
                ShareLink(item: Image(uiImage: image), preview: SharePreview("QR code", image: Image(uiImage: image))) {
                    Label("Save or share", systemImage: "square.and.arrow.up")
                }
                .buttonStyle(.big(.filled))
            }
            ColorPicker("Color of the code", selection: $ink, supportsOpacity: false).font(.title3).frame(minHeight: 44)
            ColorPicker("Background", selection: $paper, supportsOpacity: false).font(.title3).frame(minHeight: 44)
            PhotosPicker(selection: $picked, matching: .images) { Label(logo == nil ? "Add a logo" : "Change the logo", systemImage: "photo") }
                .buttonStyle(.big(.outlined))
            if logo != nil { Button("Remove the logo") { logo = nil }.buttonStyle(.words) }
        }
        .onChange(of: kind) { (first, second, third) = ("", "", "") }
        .onChange(of: picked) { _, item in
            Task { if let data = try? await item?.loadTransferable(type: Data.self) { logo = UIImage(data: data) } }
        }
    }

    private var text: String {
        let first = self.first.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !first.isEmpty else { return "" }
        switch kind {
        case .link:
            // "example.com" on its own isn't a link to most cameras.
            if !first.contains("://"), !first.contains("@"), case .url(let url) = Tag.payload(fromDetails: "https://" + first) { return url.absoluteString }
            return first
        case .wiFi: return WiFiNetwork(name: first, password: second).code
        case .contact: return ContactCard(name: first, phone: second, email: third).vCard.map { String(decoding: $0, as: UTF8.self) } ?? ""
        }
    }

    private var image: UIImage? { Self.draw(text, ink: UIColor(ink), paper: UIColor(paper), logo: logo) }

    static func draw(_ text: String, ink: UIColor, paper: UIColor, logo: UIImage?) -> UIImage? {
        guard !text.isEmpty else { return nil }
        let code = CIFilter.qrCodeGenerator()
        code.message = Data(text.utf8)
        // A logo hides part of the code, so there has to be enough left to repair it.
        code.correctionLevel = logo == nil ? "M" : "H"
        let colors = CIFilter.falseColor()
        colors.inputImage = code.outputImage
        colors.color0 = CIColor(color: ink)
        colors.color1 = CIColor(color: paper)
        guard let small = colors.outputImage, let picture = CIContext().createCGImage(small, from: small.extent) else { return nil }
        let size = CGSize(width: 1024, height: 1024), format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            paper.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            // Four empty squares all round, which readers need to find the edge.
            let margin = 1024 * 4 / (small.extent.width + 8)
            context.cgContext.interpolationQuality = .none
            UIImage(cgImage: picture).draw(in: CGRect(origin: .zero, size: size).insetBy(dx: margin, dy: margin))
            guard let logo else { return }
            let box = CGRect(x: 412, y: 412, width: 200, height: 200)
            UIBezierPath(roundedRect: box.insetBy(dx: -16, dy: -16), cornerRadius: 32).fill()
            context.cgContext.interpolationQuality = .high
            let scale = min(200 / logo.size.width, 200 / logo.size.height)
            let fitted = CGSize(width: logo.size.width * scale, height: logo.size.height * scale)
            logo.draw(in: CGRect(x: 512 - fitted.width / 2, y: 512 - fitted.height / 2, width: fitted.width, height: fitted.height))
        }
    }

    static func isReadable(_ image: UIImage, as text: String) -> Bool {
        guard let picture = CIImage(image: image) else { return false }
        let reader = CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        return reader?.features(in: picture).contains { ($0 as? CIQRCodeFeature)?.messageString == text } == true
    }
}
