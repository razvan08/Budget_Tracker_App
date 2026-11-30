import SwiftUI
import WidgetKit

@main
struct BudgetWidgetsBundle: WidgetBundle {
    var body: some Widget {
        BudgetSummaryWidget()
        BudgetLockScreenWidget()
    }
}

/// Ecranul principal: mic („rămas azi”) și mediu (inel + ultimele 3 cheltuieli).
struct BudgetSummaryWidget: Widget {
    let kind = "BudgetSummaryWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BudgetProvider()) { entry in
            BudgetWidgetView(entry: entry)
        }
        .configurationDisplayName("Buget")
        .description("Cât mai poți cheltui azi și cum stai cu bugetul lunii.")
        .supportedFamilies([.systemSmall, .systemMedium])
    }
}

/// Ecranul blocat și StandBy: cerc, dreptunghi, rând.
struct BudgetLockScreenWidget: Widget {
    let kind = "BudgetLockScreenWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BudgetProvider()) { entry in
            BudgetWidgetView(entry: entry)
        }
        .configurationDisplayName("Buget pe ecranul blocat")
        .description("Rezumat scurt al bugetului pentru ecranul blocat.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}
