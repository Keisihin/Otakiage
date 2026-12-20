import SwiftUI

struct FireView: View {
    let burnStarted: Date?
    let duration: TimeInterval
    let paused: Bool

    var body: some View {
        MetalFireView(burnStarted: burnStarted, duration: duration, paused: paused)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
