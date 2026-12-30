import SwiftUI

/// One of a few choices, all in view. The mark shows which is chosen without relying on colour.
struct ChoiceButton: View {
    let title: String
    let isChosen: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            Label(title, systemImage: isChosen ? "checkmark.circle.fill" : "circle")
        }
        .buttonStyle(.big(.outlined))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
