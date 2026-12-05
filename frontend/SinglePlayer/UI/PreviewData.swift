#if DEBUG
import SwiftUI

enum PreviewData {
    static let passage = BundledPassages.all[0]

    /// First `correct` words correct, then one incorrect, one missed, one open, rest pending.
    static func match(words: [String], correct: Int, incorrect: Set<Int> = [], missed: Set<Int> = [],
                      assisted: Set<Int> = [], open: Int? = nil) -> MatchState {
        let ws: [WordMatch] = words.enumerated().map { i, w in
            let n = w.count
            if incorrect.contains(i) { return WordMatch(status: .incorrect, chars: Array(repeating: .incorrect, count: n)) }
            if missed.contains(i) { return WordMatch(status: .missed, chars: Array(repeating: .incorrect, count: n)) }
            if i == open {
                let half = n / 2
                return WordMatch(status: .open, chars: (0..<n).map { $0 < half ? .correct : .current })
            }
            if i < correct { return WordMatch(status: .correct, chars: Array(repeating: .correct, count: n), assisted: assisted.contains(i)) }
            return WordMatch(status: .pending, chars: Array(repeating: .pending, count: n))
        }
        return MatchState(words: ws, cursorWordIndex: open ?? correct, isComplete: false)
    }

    static var midRound: MatchState {
        match(words: passage.words, correct: 14, incorrect: [3], missed: [6], assisted: [9], open: 14)
    }

    static let result = TestResult(passage: passage, mode: .passage, duration: 42.7, wpm: 58.4, rawWPM: 63.1,
                                   accuracy: 0.93, correctWords: 26, totalWords: 28, wordsCorrected: 3,
                                   missedWords: 1, assistedWords: 2, passagesCompleted: 1,
                                   visionLeniencyEnabled: true)

    /// A ~45 s passage test with word records: two wrong first attempts (one
    /// fixed later), one missed word.
    static let passageResult = fixture(passages: [BundledPassages.all[0]], mode: .passage, duration: 44.6,
                                       incorrect: [8: 9.5, 24: nil], missed: [15], unreached: 0)

    /// A full 60 s timed test across two passages, the last word unfinished.
    static let timedResult = fixture(passages: [BundledPassages.all[0], BundledPassages.all[1]],
                                     mode: .oneMinute, duration: 60, wordCount: 58,
                                     incorrect: [5: 4.2, 19: 7.5, 33: nil, 47: nil], missed: [27, 52], unreached: 1,
                                     visionLeniency: true)

    /// Builds a consistent `TestResult` with plausible pen times. `incorrect`
    /// maps a word index to how long after its first attempt it was fixed
    /// (nil: never fixed); the last `unreached` words have no attempt.
    static func fixture(passages: [Passage], mode: TestMode, duration: TimeInterval, wordCount: Int? = nil,
                        incorrect: [Int: TimeInterval?], missed: Set<Int>, unreached: Int,
                        visionLeniency: Bool = false) -> TestResult {
        var texts: [(word: String, last: Bool)] = []
        for p in passages {
            let ws = p.words
            texts += ws.enumerated().map { ($1, $0 == ws.count - 1) }
        }
        texts = Array(texts.prefix(wordCount ?? texts.count))
        let reached = texts.count - unreached
        // Pen time per word: longer words take longer, with some wobble and
        // a slow start; scaled so the last reached word ends at `duration`
        // (a little before it in timed mode).
        var t: TimeInterval = 0
        var ends: [TimeInterval] = []
        for (i, w) in texts.prefix(reached).enumerated() {
            let warmUp = i < 4 ? 0.5 : 0
            t += 0.45 + 0.13 * Double(w.word.count) + 0.25 * sin(Double(i) * 1.7) + warmUp
            ends.append(t)
        }
        let end = mode == .passage ? duration : duration - 0.8
        let scale = end / (ends.last ?? 1)
        ends = ends.map { $0 * scale }

        var records: [WordRecord] = []
        for (i, w) in texts.enumerated() {
            let chars = w.word.count + (w.last && i == texts.count - 1 ? 0 : 1)
            var r = WordRecord(word: w.word, chars: chars, firstAttempt: nil, firstAttemptTime: nil,
                               finalStatus: .pending)
            if i < reached {
                if missed.contains(i) {
                    r.firstAttempt = .missed
                    r.firstAttemptTime = ends[min(i + 1, reached - 1)]
                    r.finalStatus = .missed
                } else if let fix = incorrect[i] {
                    r.firstAttempt = .incorrect
                    r.firstAttemptTime = ends[i]
                    if let fix {
                        r.finalStatus = .correct
                        r.correctTime = min(end, ends[i] + fix)
                    } else {
                        r.finalStatus = .incorrect
                    }
                } else {
                    r.firstAttempt = .correct
                    r.firstAttemptTime = ends[i]
                    r.finalStatus = .correct
                    r.correctTime = ends[i]
                    r.assisted = visionLeniency && i % 17 == 9
                }
            }
            records.append(r)
        }

        let minutes = duration / 60
        let correct = records.filter { $0.finalStatus == .correct }
        let attempted = records.filter { $0.finalStatus == .correct || $0.finalStatus == .incorrect }
        let firstAttempts = records.filter { $0.firstAttempt != nil }
        return TestResult(
            passage: passages[0], mode: mode, duration: duration,
            wpm: Double(correct.reduce(0) { $0 + $1.chars }) / 5 / minutes,
            rawWPM: Double(attempted.reduce(0) { $0 + $1.chars }) / 5 / minutes,
            accuracy: Double(firstAttempts.count { $0.firstAttempt == .correct }) / Double(max(1, firstAttempts.count)),
            correctWords: correct.count, totalWords: records.count,
            wordsCorrected: records.count { $0.firstAttempt == .incorrect && $0.finalStatus == .correct },
            missedWords: records.count { $0.finalStatus == .missed },
            assistedWords: records.count(where: \.assisted),
            passagesCompleted: mode == .passage ? 1 : passages.count - 1,
            visionLeniencyEnabled: visionLeniency, words: records)
    }
}

#Preview("Passage start") {
    PassageDisplayView(words: PreviewData.passage.words, match: nil, source: PreviewData.passage.source)
        .padding(40).background(Theme.background)
}
#Preview("Passage mid-round") {
    PassageDisplayView(words: PreviewData.passage.words, match: PreviewData.midRound, source: PreviewData.passage.source)
        .padding(40).background(Theme.background)
}
#Preview("Stats") {
    LiveStatsBar(time: 42, wordsDone: 12, totalWords: 40, wpm: 38).padding(40).background(Theme.background)
}
#Preview("Stats timed") {
    LiveStatsBar(time: 18, countsDown: true, wordsDone: 57, wpm: 41).padding(40).background(Theme.background)
}
#Preview("Toolbar") {
    @Previewable @State var tool = RoundTool.pen
    @Previewable @State var s = SinglePlayerSettings()
    RoundToolbar(tool: $tool, canUndo: true, canRedo: false, onUndo: {}, onRedo: {}, onReset: {}, onNewPassage: {}) {
        RoundSettingsMenu(settings: $s, linesApplyNextTest: true)
    }
    .padding(60).background(Theme.background)
}
#Preview("Settings") {
    @Previewable @State var s = SinglePlayerSettings()
    RoundSettingsMenu(settings: $s, linesApplyNextTest: true).background(Theme.surface)
}
#endif
