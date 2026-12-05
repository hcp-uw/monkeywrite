import XCTest
@testable import MonkeyWrite

final class MatchSessionTests: XCTestCase {
    private let text = "the cat sat on the mat"

    func testWrongThenFixedCountsAsCorrectedNotFirstAttempt() {
        var session = MatchSession(passage: MT.passage(text))
        let settings = MT.settings()
        _ = session.evaluate(MT.snapshot(["the cta sat"]), settings: settings)   // "cta" locked, "sat" open
        XCTAssertEqual(session.firstAttempt[1], false)
        XCTAssertNil(session.firstAttempt[2], "open word is not recorded")
        // Fix line 0, then finish on line 1.
        _ = session.evaluate(MT.snapshot(["the cat sat"], active: .some(0)), settings: settings)
        let done = session.evaluate(MT.snapshot(["the cat sat", "on the mat"]), settings: settings)
        XCTAssertTrue(done.isComplete)
        XCTAssertEqual(session.firstAttempt[1], false, "never overwritten")
        let r = session.result(duration: 60, mode: .passage, settings: settings)
        XCTAssertEqual(r.correctWords, 6)
        XCTAssertEqual(r.wordsCorrected, 1)
        XCTAssertEqual(r.accuracy, 5.0 / 6.0, accuracy: 1e-9)
        XCTAssertEqual(r.totalWords, 6)
        XCTAssertEqual(r.missedWords, 0)
    }

    func testPendingLinesDoNotRecordFirstAttempts() {
        var session = MatchSession(passage: MT.passage(text))
        let settings = MT.settings()
        // Line 0 is being re-analyzed: its (stale) misreading must not record.
        _ = session.evaluate(MT.snapshot(["the cta", "sat on"], pending: [0]), settings: settings)
        XCTAssertNil(session.firstAttempt[0])
        XCTAssertNil(session.firstAttempt[1])
        XCTAssertEqual(session.firstAttempt[2], true)
        _ = session.evaluate(MT.snapshot(["the cat", "sat on"]), settings: settings)
        XCTAssertEqual(session.firstAttempt[1], true)
    }

    func testTransientSkipBehindOpenWordNotRecorded() {
        // Dissimilar words, so the skip is cheaper than a substitution.
        var session = MatchSession(passage: MT.passage("the dog sat on the mat"))
        let settings = MT.settings()
        // "sat" open after "the": dog is missed only transiently.
        let s = session.evaluate(MT.snapshot(["the sat"]), settings: settings)
        XCTAssertEqual(s.words[1].status, .missed)
        XCTAssertNil(session.firstAttempt[1])
        // Once a later word is locked, the skip is a failed first attempt.
        _ = session.evaluate(MT.snapshot(["the sat on"]), settings: settings)
        XCTAssertEqual(session.firstAttempt[1], false)
    }

    func testMissedThenWrittenIsCorrected() {
        var session = MatchSession(passage: MT.passage("the dog sat on the mat"))
        let settings = MT.settings()
        _ = session.evaluate(MT.snapshot(["the sat on"]), settings: settings)
        XCTAssertEqual(session.firstAttempt[1], false)
        _ = session.evaluate(MT.snapshot(["the dog sat on the mat"]), settings: settings)
        let r = session.result(duration: 30, mode: .passage, settings: settings)
        XCTAssertEqual(r.wordsCorrected, 1)
        XCTAssertEqual(r.accuracy, 5.0 / 6.0, accuracy: 1e-9)
    }

    func testCompletionRecordsOpenLastWord() {
        var session = MatchSession(passage: MT.passage("a b"))
        _ = session.evaluate(MT.snapshot(["a b"]), settings: MT.settings())
        XCTAssertEqual(session.firstAttempt, [true, true])
        XCTAssertEqual(session.result(duration: 10, mode: .passage, settings: MT.settings()).accuracy, 1)
    }

    func testLateVisionAlternativesUpgradeFirstAttempt() {
        let ids = [UUID()]
        var session = MatchSession(passage: MT.passage("the cat sat on"))
        let on = MT.settings(vision: true)
        let before = MT.snapshot(words: [[MT.word("the"), MT.word("cot", ids: ids), MT.word("sat"), MT.word("o")]], active: 0)
        let s = session.evaluate(before, settings: on)
        XCTAssertEqual(s.wordsNeedingVision, [ids])
        XCTAssertEqual(session.firstAttempt[1], false)
        let after = MT.snapshot(words: [[MT.word("the"), MT.word("cot", alternatives: ["cat"], ids: ids), MT.word("sat"), MT.word("o")]], active: 0)
        let t = session.evaluate(after, settings: on)
        XCTAssertTrue(t.words[1].assisted)
        XCTAssertEqual(session.firstAttempt[1], true)
        let r = session.result(duration: 60, mode: .passage, settings: on)
        XCTAssertEqual(r.assistedWords, 1)
        XCTAssertEqual(r.wordsCorrected, 0)
    }

    func testLateVisionWithoutStrokeIDsDoesNotUpgrade() {
        var session = MatchSession(passage: MT.passage("the cat sat on"))
        let on = MT.settings(vision: true)
        let before = MT.snapshot(words: [[MT.word("the"), MT.word("cot", ids: []), MT.word("sat"), MT.word("o")]], active: 0)
        XCTAssertTrue(session.evaluate(before, settings: on).wordsNeedingVision.isEmpty)
        let after = MT.snapshot(words: [[MT.word("the"), MT.word("cot", alternatives: ["cat"], ids: []), MT.word("sat"), MT.word("o")]], active: 0)
        _ = session.evaluate(after, settings: on)
        XCTAssertEqual(session.firstAttempt[1], false)
        XCTAssertEqual(session.result(duration: 60, mode: .passage, settings: on).wordsCorrected, 1)
    }

    func testWPMMath() {
        // "Hello, world foo" : lengths 6 ("Hello,"), 5, 3.
        var session = MatchSession(passage: MT.passage("Hello, world foo"))
        let settings = MT.settings()
        _ = session.evaluate(MT.snapshot(["hello wrold foo"]), settings: settings)
        let r = session.result(duration: 60, mode: .passage, settings: settings)
        // correct: "Hello," (6+1) + "foo" (3, last word, no space) = 10 chars -> 2 wpm
        XCTAssertEqual(r.wpm, 2, accuracy: 1e-9)
        // raw adds "world" (5+1): 16 chars -> 3.2 wpm
        XCTAssertEqual(r.rawWPM, 3.2, accuracy: 1e-9)
        XCTAssertEqual(r.correctWords, 2)
        XCTAssertTrue(r.wpm <= r.rawWPM)
        let half = session.result(duration: 30, mode: .passage, settings: settings)
        XCTAssertEqual(half.wpm, 4, accuracy: 1e-9)
    }

    func testMissedAndPendingNotInRawWPM() {
        var session = MatchSession(passage: MT.passage("aaaa bbbb cccc dddd"))
        _ = session.evaluate(MT.snapshot(["aaaa cccc"], active: .some(nil)), settings: MT.settings())
        let r = session.result(duration: 60, mode: .passage, settings: MT.settings())
        XCTAssertEqual(r.rawWPM, 2, accuracy: 1e-9)   // (5 + 5) / 5
        XCTAssertEqual(r.missedWords, 1)
    }

    func testZeroDurationGuarded() {
        var session = MatchSession(passage: MT.passage("a b"))
        _ = session.evaluate(MT.snapshot(["a b"]), settings: MT.settings())
        for d in [0.0, -5.0] {
            let r = session.result(duration: d, mode: .passage, settings: MT.settings())
            XCTAssertEqual(r.wpm, 0)
            XCTAssertEqual(r.rawWPM, 0)
            XCTAssertFalse(r.wpm.isNaN || r.wpm.isInfinite)
        }
    }

    func testResetClearsHistory() {
        var session = MatchSession(passage: MT.passage("a b"))
        _ = session.evaluate(MT.snapshot(["x b"]), settings: MT.settings())
        session.reset()
        XCTAssertEqual(session.firstAttempt, [nil, nil])
        XCTAssertNil(session.lastState)
        let r = session.result(duration: 60, mode: .passage, settings: MT.settings())
        XCTAssertEqual(r.correctWords, 0)
        XCTAssertEqual(r.accuracy, 0)
    }

    func testAppendKeepsHistoryAndEarlierWords() {
        var session = MatchSession(passage: MT.passage("the cat sat"))
        let settings = MT.settings()
        _ = session.evaluate(MT.snapshot(["the cta sat"], active: .some(nil)), settings: settings)
        _ = session.evaluate(MT.snapshot(["the cat sat"]), settings: settings)
        XCTAssertEqual(session.firstAttempt, [true, false, true])
        XCTAssertEqual(session.passagesCompleted, 1)

        // Repeated words across the boundary.
        session.append(Passage(id: "next", text: "the cat ran off", source: "Next"))
        XCTAssertEqual(session.passageEnds, [3, 7])
        XCTAssertEqual(session.firstAttempt, [true, false, true, nil, nil, nil, nil], "History kept, new words fresh")
        XCTAssertEqual(session.passageIndex(containing: 2), 0)
        XCTAssertEqual(session.passageIndex(containing: 3), 1)
        let full = ["the cat sat", "the cat"]
        let s = session.evaluate(MT.snapshot(full), settings: settings)
        XCTAssertEqual(MT.statuses(s), [.correct, .correct, .correct, .correct, .open, .pending, .pending])
        XCTAssertFalse(s.isComplete)
        // Edits on the new line never recolor the earlier one.
        for edited in [["the cat sat", "cat"], ["the cat sat", "the ca"], ["the cat sat", "the"]] {
            let t = session.evaluate(MT.snapshot(edited), settings: settings)
            XCTAssertEqual(Array(t.words.prefix(3)), Array(s.words.prefix(3)), "\(edited)")
        }
        XCTAssertEqual(session.passagesCompleted, 1)
        let done = session.evaluate(MT.snapshot(["the cat sat", "the cat ran off"]), settings: settings)
        XCTAssertTrue(done.isComplete)
        XCTAssertEqual(session.passagesCompleted, 2)
        XCTAssertEqual(session.result(duration: 60, mode: .oneMinute, settings: settings).totalWords, 7)

        session.reset()
        XCTAssertEqual(session.passages.map(\.id), ["test"], "Reset goes back to the first passage")
        XCTAssertEqual(session.firstAttempt, [nil, nil, nil])
    }

    // MARK: Word records (results graph)

    private let start = Date(timeIntervalSinceReferenceDate: 500_000)

    /// A written word finished `seconds` after `start`.
    private func w(_ text: String, _ seconds: TimeInterval, ids: [UUID]? = nil, alternatives: [String] = []) -> WrittenWord {
        var word = MT.word(text, alternatives: alternatives, ids: ids)
        word.penEnd = start.addingTimeInterval(seconds)
        return word
    }

    private func line(_ words: [WrittenWord], active: Int? = 0) -> WritingSnapshot {
        MT.snapshot(words: [words], active: active)
    }

    /// The sum of `chars` over correct words is the correct chars behind wpm.
    private func assertCharsInvariant(_ records: [WordRecord], _ session: MatchSession, reachedOnly: Bool = false,
                                      file: StaticString = #filePath, line: UInt = #line) {
        let correct = records.filter { $0.finalStatus == .correct }.map(\.chars).reduce(0, +)
        XCTAssertEqual(correct, session.tally(reachedOnly: reachedOnly).correctChars, file: file, line: line)
    }

    func testWordRecordsKeepFirstAttemptTimesAndFixTimes() {
        var session = MatchSession(passage: MT.passage("the dog sat on the mat"))
        let settings = MT.settings()
        _ = session.evaluate(line([w("the", 1), w("sat", 2)]), settings: settings)
        XCTAssertNil(session.firstAttempts[1], "A transient skip records nothing")
        _ = session.evaluate(line([w("the", 1), w("sat", 2), w("on", 3)]), settings: settings)
        XCTAssertEqual(session.firstAttempts[1], .init(outcome: .missed, date: start.addingTimeInterval(2)),
                       "The skip is dated by the settled word that showed it")
        let done = session.evaluate(line([w("the", 1), w("sat", 2), w("on", 3), w("tha", 4), w("mat", 5)]), settings: settings)
        XCTAssertTrue(done.isComplete)

        var records = session.wordRecords(start: start, duration: 20)
        XCTAssertEqual(records.map(\.word), ["the", "dog", "sat", "on", "the", "mat"])
        XCTAssertEqual(records.map(\.chars), [4, 4, 4, 3, 4, 3])
        XCTAssertEqual(records.map(\.firstAttempt), [.correct, .missed, .correct, .correct, .incorrect, .correct])
        XCTAssertEqual(records.map(\.firstAttemptTime), [1, 2, 2, 3, 4, 5])
        XCTAssertEqual(records.map(\.finalStatus), [.correct, .missed, .correct, .correct, .incorrect, .correct])
        XCTAssertEqual(records.map(\.correctTime), [1, nil, 2, 3, nil, 5])
        assertCharsInvariant(records, session)

        // Both mistakes fixed later: first attempts keep their times.
        _ = session.evaluate(line([w("the", 1), w("dog", 10), w("sat", 2), w("on", 3), w("the", 11), w("mat", 5)]),
                             settings: settings)
        records = session.wordRecords(start: start, duration: 20)
        XCTAssertEqual(records.map(\.firstAttempt), [.correct, .missed, .correct, .correct, .incorrect, .correct])
        XCTAssertEqual(records.map(\.firstAttemptTime), [1, 2, 2, 3, 4, 5])
        XCTAssertEqual(records.map(\.finalStatus), Array(repeating: .correct, count: 6))
        XCTAssertEqual(records.map(\.correctTime), [1, 10, 2, 3, 11, 5])
        assertCharsInvariant(records, session)

        // Clamped to the test.
        records = session.wordRecords(start: start.addingTimeInterval(2), duration: 5)
        XCTAssertEqual(records.map(\.firstAttemptTime), [0, 0, 0, 1, 2, 3])
        XCTAssertEqual(records.map(\.correctTime), [0, 5, 0, 1, 5, 3])
    }

    func testWordRecordTimesOfMergedAndSplitWords() {
        var session = MatchSession(passage: MT.passage("see you today end of the day"))
        let s = session.evaluate(line([w("see", 1), w("you", 2), w("to", 3), w("day", 4), w("end", 5), w("ofthe", 6), w("day", 7)],
                                      active: nil), settings: MT.settings())
        XCTAssertTrue(s.isComplete)
        let records = session.wordRecords(start: start, duration: 7)
        XCTAssertEqual(records.map(\.finalStatus), Array(repeating: .correct, count: 7))
        XCTAssertEqual(records.map(\.firstAttemptTime), [1, 2, 4, 5, 6, 6, 7], "A merge takes its later part's time")
        XCTAssertEqual(records.map(\.correctTime), [1, 2, 4, 5, 6, 6, 7])
    }

    func testWordRecordsWithoutPenTimesFallBack() {
        var session = MatchSession(passage: MT.passage("a b c"))
        _ = session.evaluate(line([w("a", 1), MT.word("b"), MT.word("c")], active: nil), settings: MT.settings())
        let records = session.wordRecords(start: start, duration: 3)
        XCTAssertEqual(records.map(\.firstAttemptTime), [1, 1, 1], "Latest earlier known time")
        XCTAssertEqual(records.map(\.correctTime), [1, 1, 1])
    }

    func testVisionUpgradeKeepsTheFirstAttemptTime() {
        let ids = [UUID()]
        var session = MatchSession(passage: MT.passage("the cat sat on"))
        let on = MT.settings(vision: true)
        _ = session.evaluate(line([w("the", 1), w("cot", 2, ids: ids), w("sat", 3), w("o", 4)]), settings: on)
        XCTAssertEqual(session.firstAttempts[1], .init(outcome: .incorrect, date: start.addingTimeInterval(2)))
        _ = session.evaluate(line([w("the", 1), w("cot", 2, ids: ids, alternatives: ["cat"]), w("sat", 3), w("o", 4)]),
                             settings: on)
        XCTAssertEqual(session.firstAttempts[1], .init(outcome: .correct, date: start.addingTimeInterval(2)))
        let record = session.wordRecords(start: start, duration: 10)[1]
        XCTAssertEqual(record.firstAttempt, .correct)
        XCTAssertEqual(record.firstAttemptTime, 2)
        XCTAssertTrue(record.assisted)
        XCTAssertEqual(record.finalStatus, .correct)
        XCTAssertEqual(record.correctTime, 2)
    }

    func testWordRecordsAcrossAppendAndReset() {
        var session = MatchSession(passage: MT.passage("the cat"))
        let settings = MT.settings()
        _ = session.evaluate(line([w("the", 1), w("cta", 2)], active: nil), settings: settings)
        _ = session.evaluate(line([w("the", 1), w("cat", 3)]), settings: settings)
        session.append(Passage(id: "next", text: "ran off now", source: "Next"))
        _ = session.evaluate(MT.snapshot(words: [[w("the", 1), w("cat", 3)], [w("ran", 4), w("of", 5), w("no", 6)]],
                                         active: 1), settings: settings)
        let records = session.wordRecords(start: start, duration: 60, reachedOnly: true)
        XCTAssertEqual(records.map(\.word), ["the", "cat", "ran", "off", "now"])
        XCTAssertEqual(records.map(\.chars), [4, 4, 4, 4, 3], "\"cat\" is followed by a space once a passage follows")
        XCTAssertEqual(records.map(\.firstAttempt), [.correct, .incorrect, .correct, .incorrect, nil])
        XCTAssertEqual(records.map(\.firstAttemptTime), [1, 2, 4, 5, nil])
        XCTAssertEqual(records.map(\.finalStatus), [.correct, .correct, .correct, .incorrect, .incorrect],
                       "The open word counts as written")
        XCTAssertEqual(records.map(\.correctTime), [1, 3, 4, nil, nil])
        assertCharsInvariant(records, session, reachedOnly: true)

        let saved = session
        session.reset()
        XCTAssertEqual(session.firstAttempts, [nil, nil])
        XCTAssertEqual(session.wordRecords(start: start, duration: 60).map(\.firstAttempt), [nil, nil])
        XCTAssertEqual(saved.wordRecords(start: start, duration: 60, reachedOnly: true), records,
                       "A saved copy keeps its history")
    }
}
