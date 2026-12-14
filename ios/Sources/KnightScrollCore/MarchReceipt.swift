/// Rewards earned on the road, independent of what the player spends in Town.
/// Revivals use the same starting kingdom and include earnings from both lives.
public struct MarchReceipt: Equatable, Sendable {
    public let supplies: Int
    public let seals: Int
    public let stars: Int
    public let rescuedCrew: Bool

    public init(from start: Kingdom, to finish: Kingdom) {
        supplies = max(0, finish.lifetimeSupplies - start.lifetimeSupplies)
        stars = max(0, finish.stars - start.stars)
        // An opened seal remains an earned seal. The wallet already enforces the
        // collection limit, so milestones after completion never inflate the receipt.
        seals = max(0, (finish.seals + finish.openings) - (start.seals + start.openings))
        rescuedCrew = finish.crewRescued && !start.crewRescued
    }
}
