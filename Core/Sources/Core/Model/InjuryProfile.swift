import Foundation

/// One injured joint and how far its recovery has come.
///
/// The phase is read-only outside the package. It starts at protect or rebuild, goes up only through
/// `GateKeeper.advance`, one phase at a time, and can always be stepped back.
public struct InjuryRegion: Codable, Hashable, Identifiable, Sendable {
    /// The phases a user may declare. Later phases are earned by passing gate tests.
    public enum StartingPhase: String, CaseIterable, Codable, Sendable {
        case protect, rebuild

        public var phase: Phase { self == .protect ? .protect : .rebuild }
    }

    public let joint: Joint
    /// Key into the cap tables, for example "ankle-lateral-ligament".
    public let injuryType: String
    /// The user's own words.
    public var label: String
    public private(set) var phase: Phase
    /// Gate evidence from before this moment does not count.
    public private(set) var phaseStarted: Date
    /// Limits the user set for themselves. They can only tighten what the phase allows.
    public private(set) var userCaps: [LoadKind: Int]
    public var clearedForImpactByClinician: Bool

    public var id: String { "\(joint.rawValue)/\(injuryType)" }

    public init(
        joint: Joint, injuryType: String, label: String, startingPhase: StartingPhase, on date: Date,
        clearedForImpactByClinician: Bool = false
    ) {
        self.init(
            joint: joint, injuryType: injuryType, label: label, phase: startingPhase.phase, phaseStarted: date,
            clearedForImpactByClinician: clearedForImpactByClinician)
    }

    /// Any phase. For this package's tests and debug tool only.
    package init(
        joint: Joint, injuryType: String, label: String = "", phase: Phase, phaseStarted: Date,
        userCaps: [LoadKind: Int] = [:], clearedForImpactByClinician: Bool = false
    ) {
        self.joint = joint
        self.injuryType = injuryType
        self.label = label
        self.phase = phase
        self.phaseStarted = phaseStarted
        self.userCaps = userCaps
        self.clearedForImpactByClinician = clearedForImpactByClinician
    }

    /// Sets a personal limit, or removes it with nil. A limit above the phase's own has no effect.
    public mutating func setUserCap(_ value: Int?, for load: LoadKind) {
        userCaps[load] = value.map { min(max($0, LoadKind.scale.lowerBound), LoadKind.scale.upperBound) }
    }

    /// Returns to an earlier phase, for example after a new sprain. Clinician clearance has to be given again.
    public mutating func stepBack(to earlier: Phase, on date: Date) {
        guard earlier < phase else { return }
        phase = earlier
        phaseStarted = date
        clearedForImpactByClinician = false
    }

    /// Only `GateKeeper` calls this, after every requirement of the gate is met.
    mutating func moveUpOnePhase(on date: Date) {
        guard let next = phase.next else { return }
        phase = next
        phaseStarted = date
    }
}

/// When the user's legs were injured and when they were healthy. Healthy means no ankle, knee or hip region below
/// return to sport.
public struct LegHistory: Codable, Hashable, Sendable {
    public struct Change: Codable, Hashable, Sendable {
        public var date: Date
        public var isHealthy: Bool
    }

    /// Oldest first. Before the first one the legs were healthy.
    public private(set) var changes: [Change]

    public init() { changes = [] }

    /// An injury with no known start: what the budget assumes when it is told nothing.
    public static let injured: LegHistory = {
        var legs = LegHistory()
        legs.changes = [Change(date: .distantPast, isHealthy: false)]
        return legs
    }()

    public var isHealthy: Bool { changes.last?.isHealthy ?? true }

    static func areHealthy(_ regions: [InjuryRegion]) -> Bool {
        !regions.contains { [.ankle, .knee, .hip].contains($0.joint.group) && $0.phase < .returnToSport }
    }

    mutating func follow(from old: [InjuryRegion], to new: [InjuryRegion]) {
        let changed = new.filter { !old.contains($0) && [.ankle, .knee, .hip].contains($0.joint.group) }
        guard !changed.isEmpty else { return }
        if LegHistory.areHealthy(new) {
            if !isHealthy { changes.append(Change(date: changed.map(\.phaseStarted).max()!, isHealthy: true)) }
            return
        }
        // Every new injury and every step back starts the allowance again, even while another leg is still healing.
        let setBacks = changed.filter { region in
            region.phase < .returnToSport && (old.first { $0.id == region.id }.map { region.phase < $0.phase } ?? true)
        }
        if let date = setBacks.map(\.phaseStarted).max() { changes.append(Change(date: date, isHealthy: false)) }
    }

    /// Every change either of the two knows of, and then what is true for `regions`.
    fileprivate func joined(with other: LegHistory, for regions: [InjuryRegion]) -> LegHistory {
        var both = LegHistory()
        both.changes = (changes + other.changes.filter { !changes.contains($0) }).sorted { ($0.date, $0.isHealthy ? 0 : 1) < ($1.date, $1.isHealthy ? 0 : 1) }
        let areHealthy = LegHistory.areHealthy(regions)
        if both.isHealthy != areHealthy {
            both.changes.append(Change(date: max(both.changes.last?.date ?? .distantPast, regions.map(\.phaseStarted).max() ?? .distantPast), isHealthy: areHealthy))
        }
        return both
    }
}

public struct InjuryProfile: Codable, Hashable, Sendable {
    /// However the regions change, the leg history follows by itself: no path can forget it.
    public internal(set) var regions: [InjuryRegion] {
        didSet { legs.follow(from: oldValue, to: regions) }
    }
    /// When the legs were healthy, for the foot-contact budget. It outlives a removed injury.
    public private(set) var legs = LegHistory()

    public init() { regions = [] }

    package init(regions: [InjuryRegion]) {
        self.regions = regions
        legs.follow(from: [], to: regions)
    }

    public var joints: Set<Joint> { Set(regions.map(\.joint)) }

    /// Two profiles of the same person in one. Of an injury both know, one stays, with the tightest of the user's own limits.
    ///
    /// Without a common past, that is the more careful one: the earlier phase, then the later start of it, because evidence from before
    /// does not count. When the two were one until `parted`, it is the one with the latest change, up or down, because that was decided
    /// knowing all the rest. Then an injury that is gone here has healed, unless the other profile got it only after that.
    func joined(with other: InjuryProfile, parted: Date?) -> InjuryProfile {
        var merged = self
        merged.regions = regions.map { mine in
            guard let theirs = other.regions.first(where: { $0.id == mine.id }) else { return mine }
            let isTheirs =
                parted != nil && mine.phaseStarted != theirs.phaseStarted
                ? theirs.phaseStarted > mine.phaseStarted : (theirs.phase, mine.phaseStarted) < (mine.phase, theirs.phaseStarted)
            let (kept, spare) = isTheirs ? (theirs, mine) : (mine, theirs)
            return InjuryRegion(
                joint: kept.joint, injuryType: kept.injuryType, label: kept.label.isEmpty ? spare.label : kept.label, phase: kept.phase,
                phaseStarted: kept.phaseStarted, userCaps: kept.userCaps.merging(spare.userCaps, uniquingKeysWith: min),
                clearedForImpactByClinician: kept.clearedForImpactByClinician)
        } + other.regions.filter { theirs in !regions.contains { $0.id == theirs.id } && parted.map { theirs.phaseStarted > $0 } ?? true }
        merged.legs = legs.joined(with: other.legs, for: merged.regions)
        return merged
    }

    public var hasAnkleBelowReturnToSport: Bool {
        regions.contains { $0.joint.group == .ankle && $0.phase < .returnToSport }
    }

    /// Adds an injury. False if that joint already has the same injury.
    @discardableResult
    public mutating func add(_ region: InjuryRegion) -> Bool {
        guard !regions.contains(where: { $0.id == region.id }) else { return false }
        regions.append(region)
        return true
    }

    /// Changes what the user may change about an injury. The phase cannot go up this way.
    public mutating func update(_ id: InjuryRegion.ID, _ change: (inout InjuryRegion) -> Void) {
        guard let index = regions.firstIndex(where: { $0.id == id }) else { return }
        var copy = regions[index]
        change(&copy)
        guard copy.id == id, copy.phase <= regions[index].phase else { return }
        regions[index] = copy
    }

    /// Removes an injury that has reached return to sport. Before that, removing it would skip its gates.
    @discardableResult
    public mutating func removeRecovered(_ id: InjuryRegion.ID) -> Bool {
        guard let index = regions.firstIndex(where: { $0.id == id }), regions[index].phase == .returnToSport else {
            return false
        }
        regions.remove(at: index)
        return true
    }
}
