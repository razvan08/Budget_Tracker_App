import SwiftUI

/// Card Liquid Glass. Pentru grupuri de carduri, învelește-le într-un `GlassEffectContainer`.
struct GlassCard<Content: View>: View {
    var tint: Color?
    private let content: Content

    init(tint: Color? = nil, @ViewBuilder content: () -> Content) {
        self.tint = tint
        self.content = content()
    }

    var body: some View {
        let glass: Glass = tint.map { Glass.regular.tint($0.opacity(0.18)) } ?? Glass.regular
        content
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassEffect(glass, in: .rect(cornerRadius: Radius.card))
    }
}

#Preview("GlassCard") {
    ZStack {
        NeonBackground().ignoresSafeArea()
        GlassEffectContainer(spacing: Spacing.l) {
            VStack(spacing: Spacing.l) {
                GlassCard {
                    Text("Card simplu").font(.headline).foregroundStyle(.white)
                }
                GlassCard(tint: Neon.cyan) {
                    Text("Card cu tint").font(.headline).foregroundStyle(.white)
                }
            }
        }
        .padding(Spacing.l)
    }
}
