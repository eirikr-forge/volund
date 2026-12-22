import Foundation

/// Reads when the free signature runs out, and decides when to say so.
public struct SignatureWatch: Hashable, Sendable {
    public enum Status: Hashable, Sendable {
        /// No profile in the app: the Simulator, or the App Store. Nothing can run out.
        case notNeeded
        /// There is a profile, but it cannot be read. Say so rather than stay silent.
        case unreadable
        case valid(until: Date)
        /// Two days or less are left.
        case runsOutSoon(Date)
        case ranOut(Date)
    }

    public static let warningTime: TimeInterval = 2 * 86_400
    /// The one step, as the banner shows it.
    public static let step = "Connect the iPhone to your PC and install Völund again with the same Apple ID. Your training stays."

    public let status: Status

    /// - Parameter profile: the contents of `embedded.mobileprovision`, or nil when the app has none.
    public init(profile: Data?, now: Date) {
        guard let profile else { status = .notNeeded; return }
        guard let expiry = SignatureWatch.expiry(in: profile) else { status = .unreadable; return }
        status = expiry <= now ? .ranOut(expiry) : expiry.timeIntervalSince(now) <= SignatureWatch.warningTime ? .runsOutSoon(expiry) : .valid(until: expiry)
    }

    /// The file is a signed envelope around a property list. The list itself is plain text inside it.
    static func expiry(in profile: Data) -> Date? {
        guard let start = profile.range(of: Data("<?xml".utf8)),
            let end = profile.range(of: Data("</plist>".utf8), in: start.lowerBound..<profile.endIndex),
            let list = try? PropertyListSerialization.propertyList(
                from: Data(profile[start.lowerBound..<end.upperBound]), format: nil) as? [String: Any]
        else { return nil }
        return list["ExpirationDate"] as? Date
    }

    /// The banner's headline. Nil when there is nothing to say.
    public func headline(now: Date) -> String? {
        switch status {
        case .notNeeded, .valid: return nil
        case .unreadable: return "Völund cannot see when its signature runs out"
        case .ranOut: return "The signature has run out"
        case .runsOutSoon(let expiry):
            let hours = Int((expiry.timeIntervalSince(now) / 3_600).rounded(.down))
            if hours < 1 { return "The signature runs out within the hour" }
            return hours == 1 ? "The signature runs out in 1 hour" : "The signature runs out in \(hours) hours"
        }
    }
}
