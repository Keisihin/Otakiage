import SwiftUI

enum FireFraming {
    static let hearthHeight: CGFloat = 210
    static let headroom: CGFloat = 84
    static let height = hearthHeight + headroom
}

struct FireView: View {
    let burn: FireEnvelope?
    let paused: Bool

    var body: some View {
        MetalFireView(burn: burn, paused: paused)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
