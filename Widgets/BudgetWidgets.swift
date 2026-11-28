import SwiftUI
import WidgetKit

@main
struct BudgetWidgetsBundle: WidgetBundle {
    var body: some Widget {
        ProbeWidget()
    }
}

struct ProbeEntry: TimelineEntry {
    let date: Date
    let counter: Int?
}

struct ProbeProvider: TimelineProvider {
    func placeholder(in context: Context) -> ProbeEntry { ProbeEntry(date: .now, counter: 0) }

    func getSnapshot(in context: Context, completion: @escaping (ProbeEntry) -> Void) {
        completion(ProbeEntry(date: .now, counter: ProbeStore.load()?.counter))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ProbeEntry>) -> Void) {
        let entry = ProbeEntry(date: .now, counter: ProbeStore.load()?.counter)
        completion(Timeline(entries: [entry], policy: .never))
    }
}

/// M0: arată contorul din App Group (verifică partajarea datelor app ↔ widget).
struct ProbeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ProbeWidget", provider: ProbeProvider()) { entry in
            VStack(spacing: 4) {
                Text("Buget").font(.caption.bold()).foregroundStyle(.cyan)
                Text(entry.counter.map(String.init) ?? "—")
                    .font(.system(size: 40, weight: .heavy, design: .rounded))
                    .contentTransition(.numericText())
            }
            .containerBackground(for: .widget) {
                LinearGradient(colors: [.black, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing)
            }
        }
        .configurationDisplayName("Contor test")
        .description("Verifică datele partajate din App Group.")
        .supportedFamilies([.systemSmall])
    }
}
