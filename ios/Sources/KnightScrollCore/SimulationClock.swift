public struct SimulationClock: Sendable {
    public static let stepDuration = GameSession.tickDuration

    private var previousTime: Double?
    private var accumulatedTime = 0.0

    /// The position between the last two states for an additional display refresh.
    public var fraction: Double { min(1, accumulatedTime / Self.stepDuration) }

    public init() {}

    public mutating func reset() {
        previousTime = nil
        accumulatedTime = 0
    }

    public mutating func steps(at timestamp: Double, slowMotion: Bool = false) -> Int {
        let previous = previousTime
        previousTime = timestamp
        guard let previous, timestamp >= previous else {
            accumulatedTime = 0
            return 0
        }

        // Bound the work per display frame after a stall.
        let delta = min(timestamp - previous, Self.stepDuration * 5)
        // Time the practice demonstration without changing the size of a
        // simulation tick or accumulating a backlog when normal play resumes.
        accumulatedTime += slowMotion ? delta * 0.25 : delta
        let steps = Int((accumulatedTime + 1e-9) / Self.stepDuration)
        accumulatedTime = max(0, accumulatedTime - Double(steps) * Self.stepDuration)
        return steps
    }
}
