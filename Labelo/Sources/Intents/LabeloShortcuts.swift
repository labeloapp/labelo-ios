import AppIntents

struct LabeloShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ScanTagIntent(),
            phrases: ["Scan with \(.applicationName)", "What is this with \(.applicationName)"],
            shortTitle: "Scan a tag",
            systemImageName: "wave.3.right"
        )
        AppShortcut(
            intent: MakeLabelIntent(),
            phrases: ["Write a tag with \(.applicationName)", "Make a label with \(.applicationName)"],
            shortTitle: "Write a tag",
            systemImageName: "square.and.pencil"
        )
        AppShortcut(
            intent: LastTagIntent(),
            phrases: ["Get the last scan from \(.applicationName)"],
            shortTitle: "Last scan",
            systemImageName: "clock.arrow.circlepath"
        )
    }
}
