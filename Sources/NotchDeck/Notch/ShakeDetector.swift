import Foundation

/// Notices a file being shaken from side to side while it's dragged.
struct ShakeDetector {
    /// Quick turns needed, each after moving at least this far.
    static let turns = 4
    static let distance: Double = 30
    static let window: TimeInterval = 1.1

    private var turnedAt: [TimeInterval] = []
    private var extreme: Double?
    private var direction = 0.0

    mutating func reset() { self = ShakeDetector() }

    /// Returns true once for each shake.
    mutating func update(x: Double, at time: TimeInterval) -> Bool {
        guard let extreme else {
            self.extreme = x
            return false
        }
        let moved = x - extreme
        if direction == 0 {
            guard abs(moved) >= Self.distance else { return false }
            direction = moved.sign == .minus ? -1 : 1
            self.extreme = x
        } else if moved * direction > 0 {
            self.extreme = x
        } else if abs(moved) >= Self.distance {
            direction = -direction
            self.extreme = x
            turnedAt.append(time)
            turnedAt.removeAll { time - $0 > Self.window }
            if turnedAt.count >= Self.turns {
                reset()
                return true
            }
        }
        return false
    }
}
