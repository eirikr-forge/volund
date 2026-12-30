import Core
import Foundation

/// Changes the setup answers later. Every change goes through the model's own rules, so nothing here can loosen a
/// limit that a gate or a test is meant to open.
public struct SetupEditor: Sendable {
    public enum Topic: String, CaseIterable, Hashable, Identifiable, Sendable {
        case injuries, equipment, goals, days, reminder, rope, look, figure

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .injuries: "Injuries"
            case .equipment: "Tools"
            case .goals: "Goals"
            case .days: "Your week"
            case .reminder: "Reminder"
            case .rope: "Skipping rope"
            case .look: "Theme"
            case .figure: "Trainer"
            }
        }

        public var detail: String {
            switch self {
            case .injuries: "A change counts from your next session. To move up a phase, pass its tests."
            case .equipment: "What you have at home."
            case .goals: "They come up more often. Keep at least one."
            case .days: "Every day knows what it is for. A change counts from today, and your past days stay as they were."
            case .reminder: "One quiet reminder on each training day, and nothing else. A day with its own time is reminded then."
            case .rope: "How much you skipped in a normal week before you started with Völund."
            case .look: "Colours change. Their meaning stays: amber is work, red is pain."
            case .figure: "Who trains with you. Both move the same, and wear something new every day."
            }
        }
    }

    let engine: Engine
    let now: Date
    let today: LocalDay

    public init(engine: Engine, now: Date, timeZone: TimeZone) {
        (self.engine, self.now, today) = (engine, now, LocalDay(now, in: timeZone))
    }

    // MARK: What it is now

    public func answer(_ topic: Topic, in state: AppState) -> String {
        let profile = state.record.profile
        switch topic {
        case .injuries:
            let regions = profile.injuries.regions.sorted { $0.joint < $1.joint }
            return regions.isEmpty ? "Nothing hurts" : regions.map { "\($0.joint.title) (\($0.phase.title.lowercased()))" }.joined(separator: ", ")
        case .equipment:
            let own = OnboardingDraft.equipmentChoices.filter(profile.equipment.contains)
            return own.isEmpty ? "The floor and a wall" : own.map(\.title).joined(separator: ", ")
        case .goals: return Track.allCases.filter(profile.goals.contains).map(\.title).joined(separator: ", ")
        case .days:
            if let week = profile.schedule.week { return week.summary }
            let days = SetupEditor.days(of: profile)
            return days.count == 7 ? "Every day" : Weekday.allCases.filter(days.contains).map(\.short).joined(separator: ", ")
        case .reminder: return state.settings.reminder?.text() ?? "None"
        case .rope: return mayChangeRope(state) ? OnboardingDraft.ropeWords(profile.usualRopeWeek?.minutes ?? 0) : "Follows what you do"
        case .look:
            let theme = state.settings.isThemeAuto == true ? "Auto" : (state.settings.theme ?? .midnight).title
            return switch state.settings.appearance ?? .automatic {
            case .automatic: theme
            case .dark: "\(theme), dark"
            case .light: "\(theme), light"
            }
        case .figure: return state.settings.takesTurns ? "Auto" : (state.settings.skin ?? .standard).title
        }
    }

    public static func days(of profile: UserProfile) -> Set<Weekday> { profile.schedule.entries.last?.days ?? [] }

    // MARK: Goals, tools, days and the reminder

    /// False when it would leave no goal.
    @discardableResult
    public func toggle(_ goal: Track, in state: inout AppState) -> Bool {
        var goals = state.record.profile.goals
        if goals.remove(goal) == nil { goals.insert(goal) }
        guard !goals.isEmpty else { return false }
        state.record.profile.goals = goals
        return true
    }

    public func toggle(_ tool: Equipment, in state: inout AppState) {
        guard OnboardingDraft.equipmentChoices.contains(tool) else { return }
        state.record.profile.equipment.toggle(tool)
    }

    /// False when it would leave no training day.
    @discardableResult
    public func toggle(_ day: Weekday, in state: inout AppState) -> Bool {
        var days = SetupEditor.days(of: state.record.profile)
        if days.remove(day) == nil { days.insert(day) }
        guard !days.isEmpty else { return false }
        state.record.profile.schedule.change(to: days, from: today)
        return true
    }

    public func setReminder(_ time: ReminderTime?, in state: inout AppState) { state.settings.reminder = time }

    /// The same one again takes it away.
    public func toggle(_ cue: DayCue, in state: inout AppState) { state.settings.cue = state.settings.cue == cue ? nil : cue }

    // MARK: Skipping

    public func mayChangeRope(_ state: AppState) -> Bool {
        state.record.profile.equipment.contains(.rope) && engine.mayChangeUsualRopeWeek(in: state.record)
    }

    /// Why the usual rope week is closed. Nil while it can be changed.
    public func ropeLock(in state: AppState) -> String? {
        if mayChangeRope(state) { return nil }
        if !state.record.profile.equipment.contains(.rope) { return "Add a skipping rope to your tools first." }
        return state.record.profile.injuries.legs.changes.isEmpty
            ? "You have already jumped with Völund. From now on your landings build on what you really do."
            : "After a leg injury, landings start low and build on what you really do."
    }

    @discardableResult
    public func setRope(minutes: Int, in state: inout AppState) -> Bool {
        guard mayChangeRope(state) else { return false }
        let range = OnboardingDraft.ropeMinutesRange
        let fit = min(max(minutes, range.lowerBound), range.upperBound)
        state.record.profile.usualRopeWeek = fit == 0 ? nil : UsualRopeWeek(minutes: fit, enteredOn: today)
        return true
    }

    // MARK: Injuries

    public func injury(at joint: Joint, in state: AppState) -> InjuryRegion? { state.record.profile.injuries.regions.first { $0.joint == joint } }

    /// The phases the user may choose for a joint now: both starting phases for a new injury, and only earlier ones for a known one.
    public func phases(for joint: Joint, in state: AppState) -> [Phase] {
        guard let region = injury(at: joint, in: state) else { return InjuryRegion.StartingPhase.allCases.map(\.phase) }
        return Phase.allCases.filter { $0 < region.phase }
    }

    /// The ways back for a known injury, the nearest first. Each says what it does, with the phase in the small line.
    public func waysBack(for joint: Joint, in state: AppState) -> [WayBack] {
        guard injury(at: joint, in: state) != nil else { return [] }
        let earlier = phases(for: joint, in: state).sorted(by: >)
        return earlier.enumerated().map { index, phase in
            let title =
                earlier.count == 1 ? "Yes, make training gentler again"
                : index == 0 ? "Yes, a little: one step gentler"
                : phase == earlier.last ? "Yes, a lot: start gently again" : "Yes: two steps gentler"
            return WayBack(phase: phase, title: title, detail: "Back to \(phase.title.lowercased()): \(phase.meaning)")
        }
    }

    public struct WayBack: Hashable, Sendable {
        public let phase: Phase
        public let title: String
        public let detail: String
    }

    /// Adds an injury in one of the two starting phases.
    @discardableResult
    public func add(_ joint: Joint, _ phase: InjuryRegion.StartingPhase, label: String, in state: inout AppState) -> Bool {
        guard injury(at: joint, in: state) == nil, let table = engine.tables.tables.first(where: { $0.group == joint.group }) else { return false }
        return state.record.profile.injuries.add(
            InjuryRegion(joint: joint, injuryType: table.injuryType, label: SetupEditor.trimmed(label), startingPhase: phase, on: now))
    }

    public func rename(_ joint: Joint, _ label: String, in state: inout AppState) {
        guard let region = injury(at: joint, in: state) else { return }
        state.record.profile.injuries.update(region.id) { $0.label = SetupEditor.trimmed(label) }
    }

    /// Back to an earlier phase. There is no way up here.
    @discardableResult
    public func stepBack(_ joint: Joint, to phase: Phase, in state: inout AppState) -> Bool {
        guard let region = injury(at: joint, in: state), phase < region.phase else { return false }
        state.record.profile.injuries.update(region.id) { $0.stepBack(to: phase, on: now) }
        return true
    }

    /// Only an injury that has passed every gate can go.
    @discardableResult
    public func remove(_ joint: Joint, in state: inout AppState) -> Bool {
        guard let region = injury(at: joint, in: state) else { return false }
        return state.record.profile.injuries.removeRecovered(region.id)
    }

    public func mayRemove(_ joint: Joint, in state: AppState) -> Bool { injury(at: joint, in: state)?.phase == .returnToSport }

    /// What the gate to the next phase still asks for.
    public func gate(for joint: Joint, in state: AppState) -> [RequirementStatus] {
        guard let region = injury(at: joint, in: state) else { return [] }
        return engine.gates.status(of: region, tests: state.record.tests, sessions: state.record.sessions, now: now)?.requirements ?? []
    }

    private static func trimmed(_ label: String) -> String { label.trimmingCharacters(in: .whitespacesAndNewlines) }
}
