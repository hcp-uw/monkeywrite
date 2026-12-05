import Foundation

/// One sample of the results graph.
struct TimelinePoint: Equatable, Sendable {
    /// Seconds since the test's start.
    var time: TimeInterval
    /// Running average WPM: correct words' characters up to `time`.
    var wpm: Double
    /// Speed of attempts over the last `ResultTimeline.rawWindow` seconds.
    var raw: Double
    /// Words whose first attempt failed (incorrect or missed) in the second
    /// ending at `time`.
    var errors: Int
}

/// Turns a finished test's word records into the per-second series the
/// results graph plots. Pure, so it is unit-tested on its own.
enum ResultTimeline {
    /// Raw speed is measured over this many trailing seconds.
    static let rawWindow: TimeInterval = 5

    /// Samples at t = 1, 2, … floor(duration), plus `duration` itself when
    /// it is not a whole second. No points for a non-positive duration.
    static func points(words: [WordRecord], duration: TimeInterval) -> [TimelinePoint] {
        guard duration > 0, duration.isFinite else { return [] }
        var times = Array(stride(from: 1.0, through: duration, by: 1.0))
        if duration.rounded(.down) != duration { times.append(duration) }

        // (time, chars) of every correct word, by when it became correct.
        let correct = words.compactMap { w in w.correctTime.map { ($0, w.chars) } }
        // Attempt events: each first attempt that was written, plus the fix
        // of a word whose first attempt failed but which ended up correct.
        var attempts: [(TimeInterval, Int)] = []
        var errors: [TimeInterval] = []
        for w in words {
            if let outcome = w.firstAttempt, let t = w.firstAttemptTime {
                if outcome != .missed { attempts.append((t, w.chars)) }
                if outcome != .correct { errors.append(t) }
            }
            if w.firstAttempt != .correct, let fixed = w.correctTime {
                attempts.append((fixed, w.chars))
            }
        }

        var previous: TimeInterval = 0
        return times.map { t in
            defer { previous = t }
            let typed = correct.reduce(0) { $1.0 <= t ? $0 + $1.1 : $0 }
            let windowStart = t - rawWindow
            let recent = attempts.reduce(0) { $1.0 > windowStart && $1.0 <= t ? $0 + $1.1 : $0 }
            let bucketStart = max(previous, t - 1)
            let failed = errors.count { $0 > bucketStart && $0 <= t }
            return TimelinePoint(time: t,
                                 wpm: Double(typed) / 5 / (t / 60),
                                 raw: Double(recent) / 5 / (min(rawWindow, t) / 60),
                                 errors: failed)
        }
    }
}
