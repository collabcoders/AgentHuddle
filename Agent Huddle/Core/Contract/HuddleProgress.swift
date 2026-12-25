import Foundation

/// An agent's progress bar: either a fraction with a unit label (`5/7 Animations`), a bare
/// percent (`NN%`), or indeterminate (no numbers — just an animated bar), matching the video.
public struct HuddleProgress: Codable, Equatable, Sendable {
    /// Set together with `total` when the feed knows a concrete count (steps done, videos scored).
    public let completed: Int?
    /// Set together with `completed`. Nil when only `percent` (or nothing) is known.
    public let total: Int?
    /// The unit word shown after `N/M` (e.g. "Animations", "Scoring"). Only meaningful when
    /// `completed`/`total` are both set.
    public let label: String?
    /// Set when the feed only knows a percentage, not a fraction (e.g. a single long-running step).
    public let percent: Int?

    public init(completed: Int?, total: Int?, label: String?, percent: Int?) {
        self.completed = completed
        self.total = total
        self.label = label
        self.percent = percent
    }

    /// `"N/M label"` when both `completed` and `total` are set, else `"NN%"` when `percent` is
    /// set, else nil (the caller shows an indeterminate bar instead of text).
    public var displayString: String? {
        if let completed, let total {
            if let label, !label.isEmpty {
                return "\(completed)/\(total) \(label)"
            }
            return "\(completed)/\(total)"
        }
        if let percent {
            return "\(percent)%"
        }
        return nil
    }
}
