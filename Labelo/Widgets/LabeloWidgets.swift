import AppIntents
import SwiftUI
import WidgetKit

@main
struct LabeloWidgets: WidgetBundle {
    var body: some Widget {
        ScanWidget()
        ScanControl()
        MakeLabelControl()
    }
}

/// A button on the Home Screen or Lock Screen that starts a scan.
struct ScanWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "app.labelo.scan", provider: Provider()) { _ in ScanWidgetView() }
            .configurationDisplayName("Scan a tag")
            .description("Start a scan with one touch.")
            .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }

    struct Entry: TimelineEntry { let date: Date }

    struct Provider: TimelineProvider {
        func placeholder(in context: Context) -> Entry { Entry(date: .now) }
        func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry(date: .now)) }
        func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
            completion(Timeline(entries: [Entry(date: .now)], policy: .never))
        }
    }
}

struct ScanWidgetView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        content
            .containerBackground(for: .widget) {
                RadialGradient(
                    colors: [Color(red: 0.05, green: 0.27, blue: 0.75), Color(red: 0.02, green: 0.10, blue: 0.36)],
                    center: .center, startRadius: 10, endRadius: 160
                )
            }
            .widgetURL(AppRequest.scan.url)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Scan a tag")
            .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "wave.3.right").font(.title.weight(.bold))
            }
        case .accessoryRectangular:
            Label("Scan a tag", systemImage: "wave.3.right").font(.headline)
        default:
            Text("Scan")
                .font(.system(size: 40, weight: .heavy))
                .minimumScaleFactor(0.5)
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
        }
    }
}

struct ScanControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "app.labelo.control.scan") {
            ControlWidgetButton(action: ScanTagIntent()) { Label("Scan a tag", systemImage: "wave.3.right") }
        }
        .displayName("Scan a tag")
        .description("Scan a tag with Labelo.")
    }
}

struct MakeLabelControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "app.labelo.control.make") {
            ControlWidgetButton(action: MakeLabelIntent()) { Label("Write a tag", systemImage: "square.and.pencil") }
        }
        .displayName("Write a tag")
        .description("Start a new tag in Labelo.")
    }
}
