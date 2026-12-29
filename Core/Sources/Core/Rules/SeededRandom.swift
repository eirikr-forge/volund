/// SplitMix64. The same seed gives the same session on every device and every Swift version, which the standard
/// library's shuffles do not promise.
package struct SeededRandom {
    private var state: UInt64

    package init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// 0..<bound. The tiny bias of the remainder does not matter for picking exercises.
    mutating func below(_ bound: Int) -> Int { Int(next() % UInt64(bound)) }

    package mutating func shuffled<T>(_ items: [T]) -> [T] {
        var items = items
        for index in stride(from: items.count - 1, to: 0, by: -1) { items.swapAt(index, below(index + 1)) }
        return items
    }

    /// Picks an index with chances in proportion to the weights.
    mutating func pick(weights: [Int]) -> Int {
        var ticket = below(max(1, weights.reduce(0, +)))
        for (index, weight) in weights.enumerated() {
            ticket -= weight
            if ticket < 0 { return index }
        }
        return weights.count - 1
    }
}
