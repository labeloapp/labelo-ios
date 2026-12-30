import SwiftUI

struct UseByLine: View {
    let status: UseByStatus
    /// On the blue label the warning is a yellow plate. On paper it is coloured words.
    var isOnLabel = false

    var body: some View {
        // Not a Label, which lists lay out in their own way.
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: status.symbol)
            Text(status.headline).fixedSize(horizontal: false, vertical: true)
        }
            .fontWeight(.bold)
            .padding(.horizontal, isPlate ? 14 : 0)
            .padding(.vertical, isPlate ? 10 : 0)
            .foregroundStyle(color)
            .background { if isPlate { RoundedRectangle(cornerRadius: 14).fill(Theme.warning) } }
    }

    private var isPlate: Bool { isOnLabel && status.urgency != .later }

    private var color: Color {
        if isPlate { return .black }
        if isOnLabel { return .white }
        return status.urgency == .later ? Theme.ink : Theme.warningText
    }
}
