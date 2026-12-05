import Foundation

/// Stateful matcher for one test: evaluates snapshots and remembers each
/// passage word's first lock-in outcome (first-attempt accuracy).
///
/// The "passage" matched against is the words of `passages` in order: one
/// passage, or the passages a timed test went through so far (`append`
/// adds one; the history of the words already there is kept).
///
/// First-attempt rules:
/// - A passage word's first attempt is recorded the first time it is aligned
///   to written content that is locked and not on a pending line (or when the
///   test completes, which settles the open last word too). It is correct
///   when the word is correct then, Vision-assisted included.
/// - A missed (skipped) word records a failed first attempt only in an
///   evaluation where a later passage word is settled; a merely transient
///   skip (only the open word is past it) records nothing.
/// - Records are never overwritten, even if the alignment later shifts and
///   different written content lands on the word (an accepted approximation).
///   The one exception: with Vision leniency on, a first attempt that failed
///   while the written word had no alternatives yet is upgraded to correct if
///   the same written word (same non-empty strokeIDs) later becomes correct
///   through its alternatives. If its alternatives arrive and do not help,
///   the chance is gone. The upgraded record keeps its original time.
///
/// Each record also keeps when it happened, in pen time (`WrittenWord.penEnd`
/// of the snapshot's words, see `MatchEvaluation.penEnds`): for a written
/// word, when the content aligned to it was finished; for a missed word, when
/// the nearest later settled word was. The strokes of a wrong attempt are
/// often erased later, so this cannot be reconstructed at the end.
/// `wordRecords` turns the history and the latest evaluation into
/// `TestResult.words`.
struct MatchSession {
    /// A passage word's first attempt.
    struct FirstAttempt: Equatable, Sendable {
        var outcome: FirstAttemptOutcome
        /// Pen time of the record; nil if the snapshot had no times.
        var date: Date?
    }

    private(set) var passages: [Passage]
    private(set) var prepared: PreparedPassage
    /// Per passage: the end of its words in `prepared.words`.
    private(set) var passageEnds: [Int]

    /// Per passage word: nil until its first attempt is recorded.
    private(set) var firstAttempts: [FirstAttempt?]
    /// Per passage word: stroke IDs of a failed first attempt that Vision may
    /// still rescue.
    private var upgradeCandidate: [[UUID]?]
    private(set) var lastEvaluation: MatchEvaluation?
    private var cache: SubstitutionCache

    init(passage: Passage) {
        self.passages = [passage]
        self.prepared = PreparedPassage(passage: passage)
        self.passageEnds = [prepared.words.count]
        self.cache = SubstitutionCache(passage: prepared)
        self.firstAttempts = Array(repeating: nil, count: prepared.words.count)
        self.upgradeCandidate = Array(repeating: nil, count: prepared.words.count)
    }

    /// The passage the test started with.
    var passage: Passage { passages[0] }

    /// Per passage word: whether its first attempt was correct, nil until
    /// recorded.
    var firstAttempt: [Bool?] { firstAttempts.map { $0.map { $0.outcome == .correct } } }

    /// Back to the first passage with no history.
    mutating func reset() {
        if passages.count > 1 {
            self = MatchSession(passage: passage)
            return
        }
        firstAttempts = Array(repeating: nil, count: prepared.words.count)
        upgradeCandidate = Array(repeating: nil, count: prepared.words.count)
        lastEvaluation = nil
    }

    /// Continues the text with `next`. The words so far keep their history;
    /// the next evaluation covers the new words too. (Cached substitution
    /// rows span the whole text, so they are computed again, lazily.)
    mutating func append(_ next: Passage) {
        let words = next.words
        passages.append(next)
        prepared = PreparedPassage(words: prepared.words + words)
        passageEnds.append(prepared.words.count)
        cache = SubstitutionCache(passage: prepared)
        firstAttempts += Array(repeating: nil, count: words.count)
        upgradeCandidate += Array(repeating: nil, count: words.count)
        lastEvaluation = nil   // sized for the shorter text
    }

    /// The index in `passages` of the passage holding word `index`.
    func passageIndex(containing index: Int) -> Int {
        passageEnds.firstIndex { index < $0 } ?? passages.count - 1
    }

    /// Passages whose last word (with letters) is correct in the latest
    /// evaluation.
    var passagesCompleted: Int {
        guard let outcomes = lastEvaluation?.outcomes else { return 0 }
        var start = 0
        var done = 0
        for end in passageEnds {
            if let last = (start..<end).last(where: { !prepared.keys[$0].isEmpty }), outcomes[last].isCorrect { done += 1 }
            start = end
        }
        return done
    }

    var lastState: MatchState? { lastEvaluation?.state }

    mutating func evaluate(_ snapshot: WritingSnapshot, settings: SinglePlayerSettings) -> MatchState {
        let eval = MatchEvaluator.evaluate(snapshot, passage: prepared, settings: settings, cache: cache)
        record(eval, settings: settings)
        lastEvaluation = eval
        return eval.state
    }

    private mutating func record(_ eval: MatchEvaluation, settings: SinglePlayerSettings) {
        let count = prepared.words.count
        // Late Vision upgrades.
        for j in 0..<count {
            guard let ids = upgradeCandidate[j] else { continue }
            guard let written = eval.soleWritten[j], written.strokeIDs == ids,
                  !written.alternatives.isEmpty else { continue }
            if eval.outcomes[j] == .assisted && settings.visionLeniency { firstAttempts[j]?.outcome = .correct }
            upgradeCandidate[j] = nil   // Vision has answered either way
        }

        // Backwards, so whether some later passage word is settled (and the
        // pen time of the nearest one that has a time) is known.
        var laterSettled = false
        var laterEnd: Date?
        for j in stride(from: count - 1, through: 0, by: -1) {
            let outcome = eval.outcomes[j]
            let settled = eval.settled[j]
            if firstAttempts[j] == nil {
                if outcome == .missed {
                    if laterSettled { firstAttempts[j] = FirstAttempt(outcome: .missed, date: laterEnd) }
                } else if settled && outcome != .pending {
                    firstAttempts[j] = FirstAttempt(outcome: outcome.isCorrect ? .correct : .incorrect,
                                                    date: eval.penEnds[j])
                    if outcome == .incorrect, settings.visionLeniency, let w = eval.soleWritten[j],
                       w.alternatives.isEmpty, !w.strokeIDs.isEmpty {
                        upgradeCandidate[j] = w.strokeIDs
                    }
                }
            }
            if settled && outcome != .missed {
                laterSettled = true
                if let end = eval.penEnds[j] { laterEnd = end }
            }
        }
    }

    /// Results from the latest evaluation (see `WordTally` for the formulas).
    func result(duration: TimeInterval, mode: TestMode, settings: SinglePlayerSettings) -> TestResult {
        tally().result(passage: passage, mode: mode, duration: duration,
                       passagesCompleted: passagesCompleted, settings: settings)
    }

    /// Word counts of the latest evaluation. `reachedOnly` stops after the
    /// last word with an outcome: a timed test counts only as far as it was
    /// written, not the untouched rest of its last passage.
    func tally(reachedOnly: Bool = false) -> WordTally {
        let outcomes = self.outcomes
        let end = countedWords(outcomes, reachedOnly: reachedOnly)
        var t = WordTally(words: end)
        for j in 0..<end {
            let chars = self.chars(ofWord: j)
            let firstAttempt = firstAttempts[j]?.outcome
            switch outcomes[j] {
            case .correct, .assisted:
                t.correct += 1
                t.correctChars += chars
                t.rawChars += chars
                if outcomes[j] == .assisted { t.assisted += 1 }
                if firstAttempt != nil && firstAttempt != .correct { t.corrected += 1 }
            case .incorrect:
                t.rawChars += chars
            case .missed:
                t.missed += 1
            case .pending:
                break
            }
            if firstAttempt == .correct { t.firstAttemptCorrect += 1 }
        }
        return t
    }

    /// Outcomes of the latest evaluation (all pending before the first).
    private var outcomes: [WordOutcome] {
        lastEvaluation?.outcomes ?? Array(repeating: .pending, count: prepared.words.count)
    }

    /// How many words (from the first) results count; see `tally`.
    private func countedWords(_ outcomes: [WordOutcome], reachedOnly: Bool) -> Int {
        reachedOnly ? (outcomes.lastIndex { $0 != .pending } ?? -1) + 1 : outcomes.count
    }

    /// Characters word `j` counts for in WPM: its length plus the following
    /// space, except after the last word of the text.
    private func chars(ofWord j: Int) -> Int {
        prepared.words[j].count + (j < prepared.words.count - 1 ? 1 : 0)
    }

    /// The words of `tally(reachedOnly:)`, one record each, from the history
    /// and the latest evaluation. Times are seconds since `start`, clamped to
    /// `0...duration`.
    ///
    /// `correctTime` is the pen time of the written content aligned to the
    /// word in the latest evaluation (several written words: the latest of
    /// them). When that is unknown it falls back to the first-attempt time,
    /// then to the latest time known for an earlier word, then to 0; a
    /// first-attempt record without a time falls back the same way. (Only
    /// snapshots without pen times leave times unknown; the app always has
    /// them.)
    func wordRecords(start: Date, duration: TimeInterval, reachedOnly: Bool = false) -> [WordRecord] {
        let outcomes = self.outcomes
        let end = countedWords(outcomes, reachedOnly: reachedOnly)
        let penEnds = lastEvaluation?.penEnds ?? []
        let duration = max(0, duration)
        func seconds(_ date: Date) -> TimeInterval { min(max(date.timeIntervalSince(start), 0), duration) }

        var latestKnown: TimeInterval?   // latest time of the words so far
        var records: [WordRecord] = []
        records.reserveCapacity(end)
        for j in 0..<end {
            let outcome = outcomes[j]
            let first = firstAttempts[j]
            let fallback = latestKnown ?? 0
            let firstTime = first.map { $0.date.map(seconds) ?? fallback }
            let status: WordStatus
            switch outcome {
            case .correct, .assisted: status = .correct
            case .incorrect: status = .incorrect
            case .missed: status = .missed
            case .pending: status = .pending
            }
            var correctTime: TimeInterval?
            if outcome.isCorrect {
                correctTime = (j < penEnds.count ? penEnds[j] : nil).map(seconds) ?? firstTime ?? fallback
            }
            if let t = firstTime { latestKnown = max(latestKnown ?? t, t) }
            if let t = correctTime { latestKnown = max(latestKnown ?? t, t) }
            records.append(WordRecord(
                word: prepared.words[j], chars: chars(ofWord: j), firstAttempt: first?.outcome,
                firstAttemptTime: firstTime, finalStatus: status, assisted: outcome == .assisted,
                correctTime: correctTime))
        }
        return records
    }
}

/// The word counts behind a `TestResult`.
///
/// - wpm: characters (passage word length incl. punctuation, plus one for
///   the following space except after the last word of the text) of
///   currently correct words / 5 per minute.
/// - rawWPM: same over correct + incorrect (attempted) words.
/// - accuracy: words whose first attempt was correct / words counted.
struct WordTally: Equatable, Sendable {
    /// Passage words counted (the accuracy denominator).
    var words = 0
    var correctChars = 0
    var rawChars = 0
    var correct = 0
    var firstAttemptCorrect = 0
    var corrected = 0
    var missed = 0
    var assisted = 0

    func wpm(duration: TimeInterval) -> Double { Self.perMinute(correctChars, duration) }

    func result(passage: Passage, mode: TestMode, duration: TimeInterval, passagesCompleted: Int,
                settings: SinglePlayerSettings) -> TestResult {
        TestResult(
            passage: passage, mode: mode, duration: max(0, duration),
            wpm: wpm(duration: duration), rawWPM: Self.perMinute(rawChars, duration),
            accuracy: words > 0 ? Double(firstAttemptCorrect) / Double(words) : 0,
            correctWords: correct, totalWords: words, wordsCorrected: corrected,
            missedWords: missed, assistedWords: assisted, passagesCompleted: passagesCompleted,
            visionLeniencyEnabled: settings.visionLeniency)
    }

    /// Monkeytype words per minute: characters / 5 per minute.
    private static func perMinute(_ chars: Int, _ duration: TimeInterval) -> Double {
        let minutes = duration / 60
        return minutes > 0 ? Double(chars) / 5 / minutes : 0
    }
}
