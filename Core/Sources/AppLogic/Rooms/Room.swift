/// The five rooms of the app, each behind one sign in the bar at the foot.
public enum Room: String, CaseIterable, Hashable, Identifiable, Sendable {
    case today, train, body, progress, calm

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .today: "Today"
        case .train: "Train"
        case .body: "Body"
        case .progress: "Progress"
        case .calm: "Calm"
        }
    }

    public var symbol: String {
        switch self {
        case .today: "flame.fill"
        case .train: "dumbbell.fill"
        case .body: "figure.stand"
        case .progress: "mountain.2.fill"
        case .calm: "wind"
        }
    }
}
