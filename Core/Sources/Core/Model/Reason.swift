/// Why the engine did something, in words the screens show as they are.
public struct Reason: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case swap, lock, selection, progress, hold, adaptation, advice, gate, budget, filler, streak, trend
        case choice, lighterWeek, intervals, program, record, feeling, dose
    }

    public var kind: Kind
    public var text: String

    public init(_ kind: Kind, _ text: String) {
        self.kind = kind
        self.text = text
    }
}

extension Array where Element == String {
    /// "a", "a and b", "a, b and c".
    var spokenList: String {
        guard let last else { return "" }
        return count == 1 ? last : dropLast().joined(separator: ", ") + " and " + last
    }
}

extension Double {
    /// Whole numbers without a decimal point, everything else with one decimal.
    var plain: String {
        let tenths = (self * 10).rounded()
        guard tenths.magnitude < 1e15 else { return "\(self)" }
        let whole = Int(tenths)
        return whole % 10 == 0 ? "\(whole / 10)" : "\(whole < 0 ? "-" : "")\(abs(whole) / 10).\(abs(whole) % 10)"
    }
}
