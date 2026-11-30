import SwiftUI

extension View {
    /// Sursa animației zoom (rândul din listă). Inofensiv și când zoom-ul e dezactivat.
    func zoomSource<ID: Hashable>(id: ID, in namespace: Namespace.ID) -> some View {
        matchedTransitionSource(id: id, in: namespace)
    }

    /// Destinația zoom (detaliu/sheet). Cu `reduceMotion` rămâne tranziția implicită (fade).
    @ViewBuilder
    func zoomDestination<ID: Hashable>(
        sourceID: ID, in namespace: Namespace.ID, reduceMotion: Bool
    ) -> some View {
        if reduceMotion {
            self
        } else {
            navigationTransition(.zoom(sourceID: sourceID, in: namespace))
        }
    }
}
