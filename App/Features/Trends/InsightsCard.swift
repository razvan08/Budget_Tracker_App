import SwiftUI

/// Card „Insights luna asta”: observații narate despre luna aleasă.
/// Ascuns complet când nu există date în lună și nu se calculează nimic.
struct InsightsCard: View {
    var insights: [NarratedInsight]
    var isNarrating: Bool
    var monthHasData: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isVisible: Bool { !insights.isEmpty || isNarrating || monthHasData }

    var body: some View {
        if isVisible {
            GlassCard {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    Text("Insights luna asta").font(.headline).foregroundStyle(.white)
                    rows
                }
            }
            .animation(reduceMotion ? nil : Motion.standard, value: insights)
        }
    }

    @ViewBuilder
    private var rows: some View {
        if !insights.isEmpty {
            ForEach(insights) { InsightRow(insight: $0) }
        } else if isNarrating {
            ForEach(Self.placeholders) { InsightRow(insight: $0) }
                .redacted(reason: .placeholder)
                .accessibilityLabel(Text("Se calculează insight-urile"))
        } else {
            Text("Încă nu sunt destule date luna asta")
                .font(.subheadline).foregroundStyle(.white.opacity(0.75))
        }
    }

    private static let placeholders: [NarratedInsight] = (0..<3).map {
        NarratedInsight(
            id: "placeholder-\($0)", symbol: "sparkles", title: "Titlu insight",
            text: "Text de umplere pentru observația lunii, pe două rânduri.", tone: .neutral)
    }
}

private struct InsightRow: View {
    var insight: NarratedInsight

    var body: some View {
        HStack(alignment: .top, spacing: Spacing.m) {
            Image(systemName: insight.symbol)
                .font(.title3)
                .foregroundStyle(Self.color(insight.tone))
                .frame(width: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Spacing.xs) {
                Text(insight.title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                Text(insight.text).font(.footnote).foregroundStyle(.white.opacity(0.8))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    private static func color(_ tone: NarratedInsight.Tone) -> Color {
        switch tone {
        case .positive: Neon.lime
        case .warning: Neon.amber
        case .neutral: Neon.cyan
        }
    }
}

#Preview("InsightsCard") {
    ZStack {
        NeonBackground().ignoresSafeArea()
        VStack(spacing: Spacing.l) {
            InsightsCard(
                insights: [
                    NarratedInsight(id: "a", symbol: "exclamationmark.triangle.fill", title: "Peste buget",
                                    text: "La ritmul actual depășești bugetul cu aproximativ 300 lei.", tone: .warning),
                    NarratedInsight(id: "b", symbol: "arrow.down.right", title: "Mâncare Test în scădere",
                                    text: "Cu 25% mai puțin decât luna trecută.", tone: .positive),
                    NarratedInsight(id: "c", symbol: "storefront", title: "Magazin Test",
                                    text: "Cel mai des vizitat: 4 cumpărături.", tone: .neutral),
                ], isNarrating: false, monthHasData: true)
            InsightsCard(insights: [], isNarrating: true, monthHasData: true)
            InsightsCard(insights: [], isNarrating: false, monthHasData: true)
        }
        .padding(Spacing.l)
    }
}
