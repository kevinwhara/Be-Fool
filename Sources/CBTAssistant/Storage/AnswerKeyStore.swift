import Foundation
import Combine

/// Main actor-isolated store managing local answer key sets and items backed by SQLite.
@MainActor
public final class AnswerKeyStore: ObservableObject {
    public static let shared = AnswerKeyStore()

    @Published public private(set) var sets: [AnswerKeySet] = []
    @Published public private(set) var itemsBySet: [UUID: [AnswerKeyItem]] = [:]

    public let repository: (any AnswerKeyRepositoryProtocol)?

    public init(repository: (any AnswerKeyRepositoryProtocol)? = nil) {
        if let customRepo = repository {
            self.repository = customRepo
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            let directory = appSupport?.appendingPathComponent("CBTAssistant", isDirectory: true)
            if let dir = directory {
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let dbPath = dir.appendingPathComponent("cbt_assistant.sqlite3").path
                if let db = try? SQLiteDatabase(path: dbPath) {
                    try? DatabaseMigrations.applyAll(to: db)
                    self.repository = SQLiteAnswerKeyRepository(database: db)
                } else {
                    self.repository = nil
                }
            } else {
                self.repository = nil
            }
        }

        reload()
    }

    /// Reloads all sets and items from SQLite.
    public func reload() {
        guard let repo = repository else { return }
        do {
            let loadedSets = try repo.fetchAllSets()
            var loadedItems: [UUID: [AnswerKeyItem]] = [:]
            for set in loadedSets {
                loadedItems[set.id] = try repo.fetchItems(forSetId: set.id)
            }
            self.sets = loadedSets
            self.itemsBySet = loadedItems
        } catch {
            CBTLogger.shared.error(CBTLogger.shared.storage, "Failed to reload answer keys: \(error.localizedDescription)")
        }
    }

    @discardableResult
    public func createSet(name: String, isActive: Bool = true) -> AnswerKeySet {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let newSet = AnswerKeySet(name: trimmed.isEmpty ? "Untitled Key Set" : trimmed, isActive: isActive)
        sets.insert(newSet, at: 0)
        itemsBySet[newSet.id] = []
        try? repository?.upsertSet(newSet)
        return newSet
    }

    public func toggleSetActive(_ setId: UUID) {
        guard let idx = sets.firstIndex(where: { $0.id == setId }) else { return }
        sets[idx].isActive.toggle()
        sets[idx].updatedAt = Date()
        try? repository?.upsertSet(sets[idx])
    }

    public func renameSet(_ setId: UUID, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let idx = sets.firstIndex(where: { $0.id == setId }) else { return }
        sets[idx].name = trimmed
        sets[idx].updatedAt = Date()
        try? repository?.upsertSet(sets[idx])
    }

    public func deleteSet(_ setId: UUID) {
        sets.removeAll { $0.id == setId }
        itemsBySet.removeValue(forKey: setId)
        try? repository?.deleteSet(id: setId)
    }

    public func addItem(
        to setId: UUID,
        questionNumber: Int? = nil,
        questionText: String,
        options: [String] = [],
        correctOptionLabel: String? = nil,
        correctAnswerText: String = "",
        explanation: String = ""
    ) {
        let item = AnswerKeyItem(
            setId: setId,
            questionNumber: questionNumber,
            questionText: questionText.trimmingCharacters(in: .whitespacesAndNewlines),
            options: options,
            correctOptionLabel: correctOptionLabel,
            correctAnswerText: correctAnswerText.trimmingCharacters(in: .whitespacesAndNewlines),
            explanation: explanation.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        itemsBySet[setId, default: []].append(item)
        touchSet(setId)
        try? repository?.insertItem(item)
    }

    public func insertItems(_ items: [AnswerKeyItem], into setId: UUID) {
        guard !items.isEmpty else { return }
        itemsBySet[setId, default: []].append(contentsOf: items)
        touchSet(setId)
        try? repository?.insertItems(items)
    }

    public func updateItem(_ updated: AnswerKeyItem) {
        guard var list = itemsBySet[updated.setId],
              let idx = list.firstIndex(where: { $0.id == updated.id }) else { return }
        let normalized = AnswerKeyItem(
            id: updated.id,
            setId: updated.setId,
            questionNumber: updated.questionNumber,
            questionText: updated.questionText,
            options: updated.options,
            correctOptionLabel: updated.correctOptionLabel,
            correctAnswerText: updated.correctAnswerText,
            explanation: updated.explanation,
            createdAt: updated.createdAt
        )
        list[idx] = normalized
        itemsBySet[updated.setId] = list
        touchSet(updated.setId)
        try? repository?.updateItem(normalized)
    }

    public func pendingItems(in setId: UUID) -> [AnswerKeyItem] {
        (itemsBySet[setId] ?? []).filter { !$0.hasAnswer }
    }

    public func deleteItem(id: UUID, from setId: UUID) {
        itemsBySet[setId]?.removeAll { $0.id == id }
        touchSet(setId)
        try? repository?.deleteItem(id: id)
    }

    /// Returns all items belonging to currently active answer key sets.
    public func activeItemsWithSetName() -> [(setName: String, item: AnswerKeyItem)] {
        var result: [(setName: String, item: AnswerKeyItem)] = []
        for set in sets where set.isActive {
            for item in itemsBySet[set.id] ?? [] {
                result.append((setName: set.name, item: item))
            }
        }
        return result
    }

    /// Parses bulk pasted text into AnswerKeyItems and inserts them into the target set.
    /// Supports:
    /// - `Question | Answer | Optional Explanation`
    /// - `Question \t Answer \t Optional Explanation` (TSV)
    /// - `1. A` or `1) Photosynthesis` (numbered shorthand)
    @discardableResult
    public func importBulkText(_ rawText: String, into setId: UUID) -> Int {
        let lines = rawText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var newItems: [AnswerKeyItem] = []

        for line in lines {
            // 1. Delimited format: "|" or tab
            let delimiter: Character? = line.contains("|") ? "|" : (line.contains("\t") ? "\t" : nil)
            if let sep = delimiter {
                let parts = line.split(separator: sep, omittingEmptySubsequences: false)
                    .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                guard parts.count >= 2, !parts[0].isEmpty else { continue }

                let qNum = AnswerKeyMatcher.extractLeadingQuestionNumber(from: parts[0])
                let answerRaw = parts[1]
                let explanation = parts.count >= 3 ? parts[2] : ""

                // If answer is a single letter A-E, treat as option label; otherwise as answer text
                let isSingleLetter = answerRaw.count == 1 && answerRaw.rangeOfCharacter(from: .letters) != nil
                newItems.append(AnswerKeyItem(
                    setId: setId,
                    questionNumber: qNum,
                    questionText: parts[0],
                    correctOptionLabel: isSingleLetter ? answerRaw.uppercased() : nil,
                    correctAnswerText: isSingleLetter ? "" : answerRaw,
                    explanation: explanation
                ))
                continue
            }

            // 2. Numbered shorthand: "1. A" or "12) B" or "5. Soekarno"
            if let regex = try? NSRegularExpression(pattern: #"^(\d{1,4})[\.\)\:]\s+(.+)$"#),
               let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..<line.endIndex, in: line)),
               let numRange = Range(match.range(at: 1), in: line),
               let ansRange = Range(match.range(at: 2), in: line),
               let num = Int(line[numRange]) {
                let ans = String(line[ansRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                let isSingleLetter = ans.count == 1 && ans.rangeOfCharacter(from: .letters) != nil
                if isSingleLetter || ans.count <= 25 {
                    newItems.append(AnswerKeyItem(
                        setId: setId,
                        questionNumber: num,
                        questionText: "Question #\(num)",
                        correctOptionLabel: isSingleLetter ? ans.uppercased() : nil,
                        correctAnswerText: isSingleLetter ? "" : ans
                    ))
                    continue
                }
            }

            // 3. Unanswered question line (pending)
            let qNum = AnswerKeyMatcher.extractLeadingQuestionNumber(from: line)
            newItems.append(AnswerKeyItem(
                setId: setId,
                questionNumber: qNum,
                questionText: line
            ))
        }

        guard !newItems.isEmpty else { return 0 }
        itemsBySet[setId, default: []].append(contentsOf: newItems)
        touchSet(setId)
        try? repository?.insertItems(newItems)
        return newItems.count
    }

    /// Ready-to-use JSON template string supporting both answered (Ready) and unanswered (Pending) questions.
    public static let jsonTemplateString: String = """
    [
      {
        "number": 1,
        "question": "Proses tumbuhan hijau membuat makanan sendiri dengan bantuan cahaya matahari disebut?",
        "options": ["Respirasi", "Fotosintesis", "Transpirasi", "Fermentasi"],
        "answer": "Fotosintesis",
        "label": "B",
        "explanation": "Fotosintesis berlangsung di kloroplas dengan bantuan klorofil dan cahaya matahari."
      },
      {
        "number": 2,
        "question": "Siapakah proklamator sekaligus presiden pertama Republik Indonesia?",
        "options": ["Ir. Soekarno", "Mohammad Hatta", "Sutan Sjahrir", "Ki Hajar Dewantara"],
        "answer": "Ir. Soekarno",
        "label": "A",
        "explanation": "Ir. Soekarno membacakan teks proklamasi pada 17 Agustus 1945."
      },
      {
        "number": 3,
        "question": "Ibu kota negara Australia adalah?",
        "options": ["Sydney", "Melbourne", "Canberra", "Perth"]
      }
    ]
    """

    /// Imports AnswerKeyItems from JSON data (`[{"question": "...", "options": [...], "answer": "...", "label": "A", "explanation": "..."}]`).
    @discardableResult
    public func importJSONData(_ data: Data, into setId: UUID) throws -> Int {
        struct JSONEntry: Decodable {
            let number: Int?
            let question: String
            let options: [String]?
            let answer: String?
            let label: String?
            let explanation: String?
        }

        let entries = try JSONDecoder().decode([JSONEntry].self, from: data)
        let newItems = entries.compactMap { entry -> AnswerKeyItem? in
            let q = entry.question.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !q.isEmpty else { return nil }
            return AnswerKeyItem(
                setId: setId,
                questionNumber: entry.number ?? AnswerKeyMatcher.extractLeadingQuestionNumber(from: q),
                questionText: q,
                options: entry.options?.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } ?? [],
                correctOptionLabel: entry.label,
                correctAnswerText: entry.answer ?? "",
                explanation: entry.explanation ?? ""
            )
        }

        guard !newItems.isEmpty else { return 0 }
        itemsBySet[setId, default: []].append(contentsOf: newItems)
        touchSet(setId)
        try? repository?.insertItems(newItems)
        return newItems.count
    }

    private func touchSet(_ setId: UUID) {
        if let idx = sets.firstIndex(where: { $0.id == setId }) {
            sets[idx].updatedAt = Date()
            try? repository?.upsertSet(sets[idx])
        }
    }
}
