import Core
import Foundation

/// The answers to one test while the user fills them in: a result and the pain, for each side.
public struct TestForm: Hashable, Sendable {
    public let test: BaselineTest
    /// Nil for a side that is not done.
    public private(set) var values: [Side?: Double] = [:]
    public private(set) var pains: [Side?: Int] = [:]

    public init(_ test: BaselineTest, known: [TestResult] = []) {
        self.test = test
        for result in known where result.kind == test.kind && test.sides.contains(result.side) {
            values[result.side] = result.value
            pains[result.side] = result.pain
        }
    }

    /// Below the lowest result the side counts as not done, and its pain goes with it.
    public mutating func set(_ value: Double, for side: Side?) {
        guard value >= test.range.lowerBound else {
            values[side] = nil
            pains[side] = nil
            return
        }
        values[side] = test.fit(value)
    }

    public mutating func setPain(_ pain: Int, for side: Side?) { pains[side] = min(max(pain, 0), 10) }

    /// Pain is always asked, so it is never unknown.
    public var isComplete: Bool { test.sides.allSatisfy { values[$0] == nil || pains[$0] != nil } }

    public var hasResult: Bool { !values.isEmpty }

    /// More pain than any gate accepts.
    public var hurts: Bool { pains.values.contains { $0 > 2 } }
}

extension AppState {
    /// Today's result of a test can still be corrected, and a second try today takes its place. One from before the last change of a
    /// phase stays as it is: it belongs to the phase before.
    private func isOpen(_ result: TestResult, now: Date, timeZone: TimeZone) -> Bool {
        let started = record.profile.injuries.regions.map(\.phaseStarted).max() ?? .distantPast
        return LocalDay(result.date, in: timeZone) == LocalDay(now, in: timeZone) && result.date >= started && result.date <= now
    }

    public func form(for test: BaselineTest, now: Date, timeZone: TimeZone) -> TestForm {
        TestForm(test, known: record.tests.filter { isOpen($0, now: now, timeZone: timeZone) })
    }

    /// Writes the results down. Results of other days are never touched.
    public mutating func log(_ form: TestForm, now: Date, timeZone: TimeZone) {
        for side in form.test.sides {
            let old = record.tests.filter { $0.kind == form.test.kind && $0.side == side && isOpen($0, now: now, timeZone: timeZone) }
            record.tests.removeAll(where: old.contains)
            guard let value = form.values[side], let pain = form.pains[side] else { continue }
            record.tests.append(TestResult(kind: form.test.kind, side: side, value: value, pain: pain, date: old.map(\.date).min() ?? now))
        }
    }
}
