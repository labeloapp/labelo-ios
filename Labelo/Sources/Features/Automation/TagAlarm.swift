import ActivityKit
import AlarmKit
import AppIntents
import ComposableArchitecture
import SwiftUI

/// An alarm that comes back every minute until its tag is scanned.
struct TagAlarm: Codable, Equatable, Sendable {
    var hour = 7
    var minute = 0
    /// Counted like Calendar does, from 1 for Sunday. Empty rings once.
    var days: Set<Int> = [2, 3, 4, 5, 6]
    var isOn = false
    /// The serial number of the tag that stops it.
    var tag: String?
    var id = UUID()
    /// The one that rings again when somebody only presses Stop.
    var again = UUID()
    /// It went off, and the tag hasn't been scanned yet.
    var isWaiting = false
}

extension SharedKey where Self == FileStorageKey<TagAlarm>.Default {
    static var tagAlarm: Self { Self[.fileStorage(.applicationSupportDirectory.appending(path: "TagAlarm.json")), default: TagAlarm()] }
}

@available(iOS 26.1, *)
enum AlarmClock {
    struct Details: AlarmMetadata {}

    static func set(_ alarm: TagAlarm) async throws {
        guard try await AlarmManager.shared.requestAuthorization() == .authorized else {
            throw NFCProblem.other(title: "Labelo can’t set alarms", advice: "You can allow it in the Settings app, under Labelo.")
        }
        cancel(alarm)
        let time = Alarm.Schedule.Relative.Time(hour: alarm.hour, minute: alarm.minute)
        let all: [Locale.Weekday] = [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday]
        let days = alarm.days.sorted().compactMap { all.indices.contains($0 - 1) ? all[$0 - 1] : nil }
        try await schedule(alarm.id, .relative(.init(time: time, repeats: days.isEmpty ? .never : .weekly(days))))
    }

    static func ringAgain(_ alarm: TagAlarm) async throws {
        try? AlarmManager.shared.cancel(id: alarm.again)
        try await schedule(alarm.again, .fixed(.now.addingTimeInterval(60)))
    }

    static func cancel(_ alarm: TagAlarm) {
        try? AlarmManager.shared.cancel(id: alarm.id)
        try? AlarmManager.shared.cancel(id: alarm.again)
    }

    /// The tag was scanned: quiet now, and the next day rings as usual.
    static func silence(_ alarm: TagAlarm) {
        try? AlarmManager.shared.stop(id: alarm.id)
        try? AlarmManager.shared.cancel(id: alarm.again)
    }

    private static func schedule(_ id: UUID, _ schedule: Alarm.Schedule) async throws {
        let alert = AlarmPresentation.Alert(
            title: "Scan your tag to stop this alarm",
            secondaryButton: AlarmButton(text: "Scan", textColor: .white, systemImageName: "wave.3.right"), secondaryButtonBehavior: .custom
        )
        let attributes = AlarmAttributes<Details>(presentation: .init(alert: alert), tintColor: .blue)
        _ = try await AlarmManager.shared.schedule(id: id, configuration: .alarm(
            schedule: schedule, attributes: attributes, stopIntent: AlarmPausedIntent(), secondaryIntent: AlarmOpenIntent()
        ))
    }
}

/// Stop only buys a minute.
@available(iOS 26.1, *)
struct AlarmPausedIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Quiet for a minute"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        @Shared(.tagAlarm) var alarm
        guard alarm.isOn else { return .result() }
        $alarm.withLock { $0.isWaiting = true }
        try await AlarmClock.ringAgain(alarm)
        return .result()
    }
}

@available(iOS 26.1, *)
struct AlarmOpenIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Scan the alarm’s tag"
    static let isDiscoverable = false
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        @Shared(.tagAlarm) var alarm
        guard alarm.isOn else { return .result() }
        $alarm.withLock { $0.isWaiting = true }
        // Whoever opens Labelo and goes back to sleep hears it again.
        try await AlarmClock.ringAgain(alarm)
        return .result()
    }
}

struct TagAlarmView: View {
    @State private var run = ToolRun()
    @Shared(.tagAlarm) private var alarm
    @Dependency(\.nfcSession) private var nfc

    var body: some View {
        ToolPage(title: "Alarm", purpose: "Put a tag in the kitchen or bathroom. The alarm rings again every minute until you get up and scan it.", run: run) {
            if #available(iOS 26.1, *) {
                if alarm.isWaiting { StopAlarm(run: run) }
                DatePicker("Time", selection: time, displayedComponents: .hourAndMinute).font(.title3).frame(minHeight: 44)
                Text("Days").font(.headline)
                ForEach(orderedDays, id: \.self) { day in
                    Toggle(Calendar.current.weekdaySymbols[day - 1], isOn: Binding { alarm.days.contains(day) } set: { isOn in
                        $alarm.withLock { if isOn { $0.days.insert(day) } else { $0.days.remove(day) } }
                        update()
                    })
                    .toggleStyle(.wholeRow)
                }
                ScanButton(title: alarm.tag == nil ? "Choose the tag" : "Choose a different tag", run: run, kind: alarm.tag == nil ? .filled : .outlined) {
                    run {
                        let serial = try await nfc.use { $0.serialText }
                        $alarm.withLock { $0.tag = serial }
                        return "That tag stops the alarm."
                    }
                }
                Button(alarm.isOn ? "Turn the alarm off" : "Turn the alarm on") {
                    let isOn = !alarm.isOn
                    run {
                        if isOn { try await AlarmClock.set(alarm) } else { AlarmClock.cancel(alarm) }
                        $alarm.withLock { ($0.isOn, $0.isWaiting) = (isOn, false) }
                        return isOn ? "The alarm is on." : "The alarm is off."
                    }
                }
                .buttonStyle(.big(alarm.isOn ? .outlined : .filled))
                .disabled(alarm.tag == nil || run.isWorking)
                Text("iPhone always shows a Stop button. Here it only gives you a minute of quiet. If the tag gets lost, turn the alarm off on this page.").font(.body)
            } else {
                Text("This needs iOS 26.1 or later.").font(.title3)
            }
        }
    }

    private var orderedDays: [Int] { (0..<7).map { ($0 + Calendar.current.firstWeekday - 1) % 7 + 1 } }

    private var time: Binding<Date> {
        Binding {
            Calendar.current.date(bySettingHour: alarm.hour, minute: alarm.minute, second: 0, of: .now) ?? .now
        } set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            $alarm.withLock { ($0.hour, $0.minute) = (parts.hour ?? 7, parts.minute ?? 0) }
            update()
        }
    }

    private func update() {
        guard alarm.isOn, #available(iOS 26.1, *) else { return }
        run { try await AlarmClock.set(alarm); return nil }
    }
}

/// Shown over everything while the alarm waits for its tag.
@available(iOS 26.1, *)
struct StopAlarm: View {
    let run: ToolRun
    @Shared(.tagAlarm) private var alarm
    @Dependency(\.nfcSession) private var nfc

    var body: some View {
        ScanButton(title: "Scan the tag to stop the alarm", run: run) {
            run {
                let wanted = alarm.tag
                try await nfc.open("Hold the top of your iPhone on the alarm’s tag.") { link in
                    guard link.serialText == wanted else {
                        throw NFCProblem.other(title: "That’s a different tag", advice: "Scan the one you chose for the alarm.")
                    }
                }
                AlarmClock.silence(alarm)
                $alarm.withLock {
                    $0.isWaiting = false
                    if $0.days.isEmpty { $0.isOn = false }
                }
                return "Good morning."
            }
        }
    }
}

/// Opens by itself when the alarm brought the person here.
struct AlarmWaiting: ViewModifier {
    @Shared(.tagAlarm) private var alarm
    @State private var isShown = false
    @Environment(\.scenePhase) private var phase

    func body(content: Content) -> some View {
        content
            .onChange(of: [phase == .active, alarm.isWaiting], initial: true) { isShown = phase == .active ? alarm.isWaiting : isShown }
            .sheet(isPresented: $isShown) {
                NavigationStack { TagAlarmView().toolbar { Button("Close") { isShown = false } } }
            }
    }
}
