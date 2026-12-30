/// The picture of the day, chosen and remembered on the device, so that new pictures change nothing already decided.
public struct DailyChoice: Codable, Hashable, Sendable {
    public private(set) var day: Int
    public private(set) var picture: String
    /// Day each picture was last the one of the day.
    public private(set) var shown: [String: Int]
    /// The pictures there were at the very first choice. Any other is new until shown.
    public let known: Set<String>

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
        return DailyChoice(day: day, picture: picture, shown: shown.merging([picture: day]) { $1 }, known: known)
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
