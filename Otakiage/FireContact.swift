import CoreGraphics
import Foundation

enum FireContact {
    static func intersects(card: CGRect, flame: CGRect) -> Bool {
        guard flame.width > 0, flame.height > 0 else { return false }
        let x = min(max(flame.midX, card.minX), card.maxX)
        let y = min(max(flame.midY, card.minY), card.maxY)
        let dx = (x - flame.midX) / (flame.width / 2)
        let dy = (y - flame.midY) / (flame.height / 2)
        return dx * dx + dy * dy <= 1
    }
}
