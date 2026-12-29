/// The picture of the day, chosen offline: every picture comes up once before any repeats.
public enum Daily {
    /// Days since 1 January 2001 in the proleptic Gregorian calendar.
    public static func dayNumber(year: Int, month: Int, day: Int) -> Int {
        let y = month <= 2 ? year - 1 : year
        let m = month <= 2 ? month + 9 : month - 3
        let era = 365 * y + y / 4 - y / 100 + y / 400
        return era + (153 * m + 2) / 5 + day - 1 - 730_791
    }

    public static func index(day: Int, count: Int) -> Int {
        let safeDay = max(0, day)
        var random = SeededRandom(seed: UInt32(truncatingIfNeeded: safeDay / count))
        return random.shuffled(Array(0..<count))[safeDay % count]
    }

    public static func seed(day: Int) -> UInt32 { UInt32(truncatingIfNeeded: max(0, day)) ^ 0xDA11_0000 }
}
