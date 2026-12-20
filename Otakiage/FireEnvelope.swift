import Foundation

struct FireEnvelope {
    private static let rise = 0.35, fade = 1.1
    private let start: Date
    private let initial, peak, hold: Double
    private let count: Int

    static func adding(_ count: Int, at now: Date, to previous: Self?) -> Self {
        let initial = previous?.intensity(at: now) ?? 0
        let active = initial > 0 || previous?.start == now
        let total = count + (active ? previous?.count ?? 0 : 0)
        let remaining = active ? max(0, previous!.start.timeIntervalSince(now) + rise + previous!.hold) : 0
        let hold = remaining + (active ? 2.5 * Double(count) : 1.3 + 2.5 * Double(count - 1))
        let peak = min(1.6, 1 + 0.4 * Double(min(total - 1, 1)) + 0.1 * Double(max(0, total - 2)))
        return Self(start: now, initial: initial, peak: peak, hold: hold, count: total)
    }

    func intensity(at date: Date) -> Double {
        let age = date.timeIntervalSince(start)
        func smooth(_ value: Double) -> Double {
            let t = min(1, max(0, value))
            return t * t * (3 - 2 * t)
        }
        if age < Self.rise { return initial + (peak - initial) * smooth(age / Self.rise) }
        return peak * (1 - smooth((age - Self.rise - hold) / Self.fade))
    }
}
