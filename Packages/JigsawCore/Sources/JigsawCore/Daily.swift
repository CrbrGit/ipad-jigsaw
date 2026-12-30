/// The picture of the day, chosen and remembered on the device, so that new pictures change nothing already decided.
public struct DailyChoice: Codable, Hashable, Sendable {
    public private(set) var day: Int
    public private(set) var picture: String
    /// Day each picture was last the one of the day.
    public private(set) var shown: [String: Int]
    /// The pictures there were at the very first choice. Any other is new until shown.
    public let known: Set<String>
    /// The pictures of the coming days, so that they can be on the device before they are needed.
    public private(set) var queue: [String] = []

    private init(day: Int, picture: String, shown: [String: Int], known: Set<String>, queue: [String] = []) {
        (self.day, self.picture, self.shown, self.known, self.queue) = (day, picture, shown, known, queue)
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(day: values.decode(Int.self, forKey: .day), picture: values.decode(String.self, forKey: .picture),
                      shown: values.decode([String: Int].self, forKey: .shown), known: values.decode(Set<String>.self, forKey: .known),
                      // Earlier versions planned nothing.
                      queue: values.decodeIfPresent([String].self, forKey: .queue) ?? [])
    }

    /// The choice for `day` as the app uses it: from the planned ones, with `length` more planned after it.
    /// Pictures in `stored`, those on the device, are preferred, so that a missing connection does not matter.
    public static func plan(after last: DailyChoice?, day: Int, pictures: [String], finished: Set<String>, stored: Set<String>,
                            length: Int, seed: UInt32) -> DailyChoice? {
        var choice = last
        choice?.fill(pictures: pictures, finished: finished, length: length, seed: seed)
        if choice?.day != day || !pictures.contains(choice?.picture ?? "") {
            if let last = choice, let planned = last.queue.first(where: stored.contains) ?? last.queue.first {
                choice = DailyChoice(day: day, picture: planned, shown: last.shown.merging([planned: day]) { $1 }, known: last.known, queue: last.queue)
            } else {
                choice = next(after: last, day: day, pictures: pictures, finished: finished, seed: seed)
            }
            choice?.fill(pictures: pictures, finished: finished, length: length, seed: seed)
        }
        return choice
    }

    /// Brings `queue` up to date, with the same order of preference as `next`. What is already planned stays, except that
    /// new pictures go first and finished ones give way.
    public mutating func fill(pictures: [String], finished: Set<String>, length: Int, seed: UInt32) {
        var random = SeededRandom(seed: seed)
        let all = Set(pictures), planned = queue.filter { all.contains($0) && $0 != picture }, isPlanned = Set(planned)
        let isNew = { [known, shown] (id: String) in !known.contains(id) && shown[id] == nil }
        let others = pictures.filter { !isPlanned.contains($0) && $0 != picture }, waiting = others.filter { shown[$0] == nil }
        let unplayed = waiting.filter { !finished.contains($0) && !isNew($0) }
        var spare = unplayed.count
        let kept = planned.filter { id in
            guard finished.contains(id) else { return true }
            spare -= 1
            return spare < 0
        }
        let oldest = others.enumerated().filter { shown[$1] != nil }
            .sorted { (shown[$0.element, default: 0], $0.offset) < (shown[$1.element, default: 0], $1.offset) }.map(\.element)
        var result = kept.filter(isNew)
        result += random.shuffled(waiting.filter(isNew))
        result += kept.filter { !isNew($0) }
        result += random.shuffled(unplayed)
        result += random.shuffled(waiting.filter { finished.contains($0) && !isNew($0) })
        result += oldest
        queue = Array(result.prefix(length))
    }

    /// The choice for `day`: `last` itself while it still holds, otherwise a new one. `nil` without pictures.
    /// New pictures come first, then those never shown, then those never shown but finished, then the one shown longest ago.
    public static func next(after last: DailyChoice?, day: Int, pictures: [String], finished: Set<String>, seed: UInt32) -> DailyChoice? {
        if let last, last.day == day, pictures.contains(last.picture) { return last }
        let known = last?.known ?? Set(pictures), shown = last?.shown ?? [:]
        let waiting = pictures.filter { shown[$0] == nil }
        var random = SeededRandom(seed: seed)
        let picture: String
        if let group = [waiting.filter { !known.contains($0) }, waiting.filter { !finished.contains($0) }, waiting].first(where: { !$0.isEmpty }) {
            picture = group[random.index(below: group.count)]
        } else if let oldest = pictures.min(by: { shown[$0, default: 0] < shown[$1, default: 0] }) {
            picture = oldest
        } else {
            return nil
        }
        return DailyChoice(day: day, picture: picture, shown: shown.merging([picture: day]) { $1 }, known: known, queue: last?.queue ?? [])
    }
}

public enum Daily {
    /// Days since 1 January 2001 in the proleptic Gregorian calendar.
    public static func dayNumber(year: Int, month: Int, day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let m = month <= 2 ? month + 9 : month - 3
        let era = 365 * y + y / 4 - y / 100 + y / 400
        return era + (153 * m + 2) / 5 + day - 1 - 730_791
    }

    public static func seed(day: Int) -> UInt32 { UInt32(truncatingIfNeeded: max(0, day)) ^ 0xDA11_0000 }
}
