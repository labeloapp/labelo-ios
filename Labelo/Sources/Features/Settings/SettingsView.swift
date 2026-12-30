import ComposableArchitecture
import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var store: StoreOf<SettingsFeature>

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Read tags aloud", isOn: Binding(store.$isAutoSpeechEnabled))
                    Picker("Speaking speed", selection: Binding(store.$speakingSpeed)) {
                        ForEach(SpeakingSpeed.allCases, id: \.self) { Text($0.title) }
                    }
                    Button("Hear a sample") { store.send(.sampleTapped) }
                } header: {
                    heading("Voice")
                } footer: {
                    Text("With VoiceOver on, VoiceOver reads the tag and Labelo stays quiet, apart from your own recordings.")
                        .font(.body)
                        .foregroundStyle(Theme.ink)
                }

                Section {
                    Toggle("Scan when Labelo opens", isOn: Binding(store.$scansOnOpen))
                } header: {
                    heading("Scanning")
                }

                Section {
                    NavigationLink("After every scan") { AfterScanView() }
                    NavigationLink("Back up or restore tags") {
                        BackupView(store: store.scope(state: \.backup, action: \.backup))
                    }
                } header: {
                    heading("Your tags")
                }

                Section {
                    NavigationLink("Getting started") { HelpText() }
                    Button("See the introduction again") { store.send(.introductionTapped) }
                    Button("Ask a question or report a problem") {
                        store.send(.openURL(URL(string: "https://t.me/labeloapp")!))
                    }
                    .accessibilityHint("Opens the Labelo chat in Telegram.")
                    // The system question may not show, so a button opens the page itself.
                    Button("Rate Labelo") { store.send(.openURL(ReviewMoment.page)) }
                        .accessibilityHint("Opens the App Store.")
                    Button("Privacy policy") { store.send(.openURL(URL(string: "https://labelo.supersonicbyte.com/privacy")!)) }
                        .accessibilityHint("Opens a web page outside Labelo.")
                    if store.canChangeAdChoices {
                        Button("Ad privacy choices") { store.send(.adChoicesTapped) }
                    }
                } header: {
                    heading("Help")
                }
            }
            .font(.title3)
            .toggleStyle(.wholeRow)
            .tint(Theme.action)
            .navigationTitle("Settings")
            .toolbar { Button("Done") { dismiss() } }
            .onAppear { store.send(.onAppear) }
        }
    }

    private func heading(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.headline)
            .foregroundStyle(Theme.ink)
    }
}
