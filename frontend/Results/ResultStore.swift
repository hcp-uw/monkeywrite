import Foundation
import SwiftData

/// A finished test, kept on device for personal bests (and a history page
/// later). Only the summary: no word records.
@Model
final class SavedResult {
    var date: Date
    /// `TestMode.rawValue` ("passage", "timed:60").
    var mode: String
    /// `PassageSubject.rawValue`; nil for an uncategorized passage.
    var subject: String?
    var wpm: Double
    var rawWPM: Double
    var accuracy: Double
    var duration: TimeInterval
    var correctWords: Int
    var totalWords: Int

    init(_ result: TestResult, date: Date = .now) {
        self.date = date
        self.mode = result.mode.rawValue
        self.subject = result.passage.subject?.rawValue
        self.wpm = result.wpm
        self.rawWPM = result.rawWPM
        self.accuracy = result.accuracy
        self.duration = result.duration
        self.correctWords = result.correctWords
        self.totalWords = result.totalWords
    }
}

/// How a result compares to the earlier ones in its bucket (same mode and
/// subject).
struct PersonalBest: Equatable, Sendable {
    /// Strictly faster than every earlier result in the bucket. The first
    /// result in a bucket is not a new best: there is nothing to beat.
    var isNewBest: Bool
    /// The best WPM before this result; nil if this was the first.
    var previousBest: Double?
}

/// Saves finished results and answers "is this a personal best?".
@MainActor
struct ResultStore {
    let context: ModelContext

    /// Saves `result` and compares it with the earlier results in its
    /// bucket. Results with no correct words are not saved (nil).
    @discardableResult
    func record(_ result: TestResult, date: Date = .now) -> PersonalBest? {
        guard result.correctWords > 0 else { return nil }
        let previous = best(mode: result.mode, subject: result.passage.subject)
        context.insert(SavedResult(result, date: date))
        try? context.save()
        return PersonalBest(isNewBest: previous.map { result.wpm > $0 } ?? false, previousBest: previous)
    }

    /// The highest WPM saved for this mode and subject.
    func best(mode: TestMode, subject: PassageSubject?) -> Double? {
        let mode = mode.rawValue
        let subject = subject?.rawValue
        var descriptor = FetchDescriptor<SavedResult>(
            predicate: #Predicate { $0.mode == mode && $0.subject == subject },
            sortBy: [SortDescriptor(\.wpm, order: .reverse)])
        descriptor.fetchLimit = 1
        return (try? context.fetch(descriptor))?.first?.wpm
    }

    func count() -> Int {
        (try? context.fetchCount(FetchDescriptor<SavedResult>())) ?? 0
    }

    /// For tests and previews.
    static func inMemoryContainer() -> ModelContainer {
        // An in-memory store cannot fail to open.
        try! ModelContainer(for: SavedResult.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }
}
