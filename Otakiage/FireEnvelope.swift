import Foundation

enum FireEnvelope {
    static func duration(papers: Int, photos: Int) -> TimeInterval {
        let total = Double(max(0, papers) * 10 + max(0, photos) * 15)
        return total > 25 ? total / 2 : total
    }
    static func intensity(elapsed: TimeInterval, duration: TimeInterval) -> Double {
        guard elapsed.isFinite, duration > 0, elapsed >= 0 else { return 0 }
        // Ignition happens immediately; settle gently after the full hold duration.
        return elapsed < duration ? 1 : max(0, 1 - (elapsed - duration) / 2)
    }
}
