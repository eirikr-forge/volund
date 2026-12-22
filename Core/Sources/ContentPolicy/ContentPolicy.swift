import Foundation

/// Words the app must never show: other companies' names, people's names attached to methods, and medical claims.
/// Only the tests and the debug tool use this list; it never ships inside the app.
public enum ContentPolicy {
    public static func bannedTerms() throws -> [String] {
        guard let url = Bundle.module.url(forResource: "banned-terms", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try JSONDecoder().decode([String: [String]].self, from: Data(contentsOf: url)).values.flatMap { $0 }.sorted()
    }
}
