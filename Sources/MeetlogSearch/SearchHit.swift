import Foundation

public struct SearchHit: Sendable, Equatable {
    public let path: String
    public let title: String
    public let date: Date
    public let company: String?
    let expression: String?
}

struct ScoredHit {
    static let countLimit = 200
    private static let bandLimits = [0.75, 0.55, 0.3]

    let hit: SearchHit
    let score: Double

    static func ranked(_ scoredHits: [ScoredHit]) -> [SearchHit] {
        let best = scoredHits.map(\.score).max() ?? 0
        let banded = scoredHits.map { (hit: $0.hit, band: band(of: $0.score, best: best)) }
        let sorted = banded.sorted { first, second in
            first.band == second.band ? first.hit.date > second.hit.date : first.band < second.band
        }
        return sorted.prefix(countLimit).map(\.hit)
    }

    static func band(of score: Double, best: Double) -> Int {
        bandLimits.firstIndex { score >= best * $0 } ?? bandLimits.count
    }
}
