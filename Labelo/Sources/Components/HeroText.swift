import SwiftUI
import UIKit

/// The name of a thing, as large as the screen allows without breaking a word.
struct HeroText: View {
    let text: String
    @ScaledMetric(relativeTo: .largeTitle) private var preferredSize = 64
    @State private var width: CGFloat = 0

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .heavy))
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
    }

    private var size: CGFloat {
        // Long text, such as a sentence from someone else's tag, starts smaller.
        let start = text.count > 60 ? preferredSize * 0.6 : preferredSize
        guard width > 0 else { return start }
        let font = UIFont.systemFont(ofSize: 100, weight: .heavy)
        let widest = text.split(whereSeparator: \.isWhitespace)
            .map { (String($0) as NSString).size(withAttributes: [.font: font]).width }
            .max() ?? 0
        guard widest > 0 else { return start }
        return max(28, min(start, (width - 4) / widest * 100))
    }
}
