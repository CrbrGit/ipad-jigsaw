/// sfc32: small, fast, and only needs 32-bit integer arithmetic, so a JavaScript port gives the same sequence.
/// See shared/SPEC.md, "Random numbers".
public struct SeededRandom: RandomNumberGenerator, Sendable {
    private var a: UInt32
    private var b: UInt32 = 0x9E37_79B9
    private var c: UInt32 = 0x243F_6A88
    private var counter: UInt32 = 1

    public init(seed: UInt32) {
        a = seed
        for _ in 0..<12 { _ = nextUInt32() }
    }

    public mutating func nextUInt32() -> UInt32 {
        let t = a &+ b &+ counter
        counter = counter &+ 1
        a = b ^ (b >> 9)
        b = c &+ (c << 3)
        c = ((c << 21) | (c >> 11)) &+ t
        return t
    }

    public mutating func next() -> UInt64 {
        let high = UInt64(nextUInt32())
        return high << 32 | UInt64(nextUInt32())
    }

    /// In [0, 1).
    public mutating func unit() -> Double { Double(nextUInt32()) / 4_294_967_296 }

    /// In [-amount, amount).
    public mutating func jitter(_ amount: Double) -> Double { (unit() * 2 - 1) * amount }

    /// In 0..<bound. The tiny modulo bias is irrelevant here and keeps ports simple.
    public mutating func index(below bound: Int) -> Int { Int(nextUInt32() % UInt32(bound)) }

    /// Fisher-Yates from the end, spelled out because the standard library's algorithm is not guaranteed stable.
    public mutating func shuffled<T>(_ items: [T]) -> [T] {
        var result = items
        var i = result.count - 1
        while i > 0 {
            result.swapAt(i, index(below: i + 1))
            i -= 1
        }
        return result
    }
}
