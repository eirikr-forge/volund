import Foundation

/// One thing a user must show before a region moves up a phase.
public enum GateRequirement: Hashable, Sendable {
    /// The latest result must reach `minimum` with pain at most `maximumPain`, on the injured side.
    case test(TestKind, minimum: Double, maximumPain: Int)
    /// The last `count` sessions in this phase, each with pain at most `maximumPain` through the next morning.
    case calmSessions(count: Int, maximumPain: Int)
    case clinicianClearance
}

extension GateRequirement: Codable {
    private enum CodingKeys: String, CodingKey { case kind, test, minimum, maximumPain, count }
    private enum Kind: String, Codable { case test, calmSessions, clinicianClearance }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Kind.self, forKey: .kind) {
        case .test:
            self = .test(
                try container.decode(TestKind.self, forKey: .test),
                minimum: try container.decode(Double.self, forKey: .minimum),
                maximumPain: try container.decode(Int.self, forKey: .maximumPain))
        case .calmSessions:
            self = .calmSessions(
                count: try container.decode(Int.self, forKey: .count),
                maximumPain: try container.decode(Int.self, forKey: .maximumPain))
        case .clinicianClearance:
            self = .clinicianClearance
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .test(let test, let minimum, let maximumPain):
            try container.encode(Kind.test, forKey: .kind)
            try container.encode(test, forKey: .test)
            try container.encode(minimum, forKey: .minimum)
            try container.encode(maximumPain, forKey: .maximumPain)
        case .calmSessions(let count, let maximumPain):
            try container.encode(Kind.calmSessions, forKey: .kind)
            try container.encode(count, forKey: .count)
            try container.encode(maximumPain, forKey: .maximumPain)
        case .clinicianClearance:
            try container.encode(Kind.clinicianClearance, forKey: .kind)
        }
    }
}

/// The caps and gates of one injury type.
public struct CapTable: Codable, Hashable, Sendable {
    public enum Basis: String, Codable, Sendable {
        /// Set by hand for this injury.
        case specified
        /// A cautious default. The app must label it as a training default, never as clinical advice.
        case trainingDefault
    }

    public var injuryType: String
    public var title: String
    public var group: JointGroup
    public var basis: Basis
    /// A load that is not listed is not limited by this injury.
    public var caps: [Phase: [LoadKind: Int]]
    /// Requirements for entering each phase after protect.
    public var gates: [Phase: [GateRequirement]]
}

public struct CapTables: Hashable, Sendable {
    public let tables: [CapTable]
    /// The lowest protect cap of every table: what applies when an injury type is unknown.
    public let strictest: [LoadKind: Int]

    private struct File: Codable {
        var version: Int
        var tables: [CapTable]
    }

    public init(data: Data) throws {
        try self.init(tables: try JSONDecoder().decode(File.self, from: data).tables)
    }

    init(tables: [CapTable]) throws {
        let problems = CapTables.problems(in: tables)
        guard problems.isEmpty else { throw DataError.refused(file: "injury-caps.json", problems) }
        self.tables = tables
        strictest = tables.reduce(into: [:]) { lowest, table in
            for (load, cap) in table.caps[.protect]! { lowest[load] = min(lowest[load] ?? cap, cap) }
        }
    }

    public func table(for injuryType: String) -> CapTable? { tables.first { $0.injuryType == injuryType } }

    /// The caps a phase sets for a region. An unknown or mismatched injury type gets the strictest caps
    /// there are, in every phase: a damaged record must never open a lock.
    public func phaseCaps(for region: InjuryRegion) -> [LoadKind: Int] { caps(for: region, in: region.phase) }

    func caps(for region: InjuryRegion, in phase: Phase) -> [LoadKind: Int] {
        guard let table = table(for: region.injuryType), table.group == region.joint.group, let caps = table.caps[phase]
        else { return strictest }
        return caps
    }

    /// The requirements for leaving the region's current phase. Nil when there is no phase to move to.
    public func gate(for region: InjuryRegion) -> (to: Phase, requirements: [GateRequirement])? {
        guard let next = region.phase.next, let table = table(for: region.injuryType), table.group == region.joint.group,
            let requirements = table.gates[next]
        else { return nil }
        return (next, requirements)
    }

    private static func problems(in tables: [CapTable]) -> [String] {
        var found: [String] = []
        if tables.isEmpty { found.append("There are no cap tables") }
        if Set(tables.map(\.injuryType)).count != tables.count { found.append("Two tables share an injury type") }
        for table in tables {
            let name = table.injuryType
            for phase in Phase.allCases {
                guard let caps = table.caps[phase], !caps.isEmpty else {
                    found.append("\(name): no caps for \(phase.rawValue)")
                    continue
                }
                for (load, cap) in caps where !LoadKind.scale.contains(cap) {
                    found.append("\(name): \(phase.rawValue) \(load.rawValue) is outside 0...3")
                }
                guard let next = phase.next else { continue }
                if Set(caps.keys) != Set((table.caps[next] ?? [:]).keys) {
                    found.append("\(name): \(phase.rawValue) and \(next.rawValue) cap different loads")
                }
                for (load, cap) in caps where cap > (table.caps[next]?[load] ?? 3) {
                    found.append("\(name): \(load.rawValue) is stricter in \(next.rawValue) than in \(phase.rawValue)")
                }
                let gate = table.gates[next] ?? []
                if gate.isEmpty { found.append("\(name): no gate into \(next.rawValue)") }
                for requirement in gate where !requirement.isMeaningful {
                    found.append("\(name): a requirement into \(next.rawValue) can never fail")
                }
            }
            if table.caps[.protect]?[.impact] == nil { found.append("\(name): impact is not capped") }
            if table.gates[.returnToSport]?.contains(.clinicianClearance) != true {
                found.append("\(name): return to sport does not ask for clinician clearance")
            }
        }
        return found
    }
}

extension GateRequirement {
    fileprivate var isMeaningful: Bool {
        switch self {
        case .test(_, let minimum, let maximumPain): minimum > 0 && (0...9).contains(maximumPain)
        case .calmSessions(let count, let maximumPain): count > 0 && (0...9).contains(maximumPain)
        case .clinicianClearance: true
        }
    }
}
