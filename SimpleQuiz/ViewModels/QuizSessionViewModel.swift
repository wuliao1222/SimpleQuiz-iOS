import Foundation
import SwiftUI

/// 单次刷题会话的状态机（管理立即显示 / 交卷后显示、四种题型判分与 AI 简答批改）
@MainActor
final class QuizSessionViewModel: ObservableObject {
    let items: [QuizQuestionItem]
    let revealMode: AnswerRevealMode

    @Published var currentIndex: Int = 0
    @Published var states: [UUID: QuizAnswerState] = [:]
    @Published var isFinished: Bool = false

    @Published var isBatchAIGrading: Bool = false
    @Published var batchAIGradingCompleted: Int = 0
    @Published var batchAIGradingTotal: Int = 0

    /// 记录提交到历史记录时的 ID，便于 AI 批改结束后同步更新历史成绩
    private(set) var savedRecordID: UUID?
    private var aiTasks: [UUID: Task<Void, Never>] = [:]

    init(items: [QuizQuestionItem], revealMode: AnswerRevealMode) {
        self.items = items
        self.revealMode = revealMode
        for item in items {
            states[item.id] = QuizAnswerState()
        }
    }

    deinit {
        for task in aiTasks.values {
            task.cancel()
        }
    }

    var currentItem: QuizQuestionItem? {
        guard currentIndex >= 0 && currentIndex < items.count else { return nil }
        return items[currentIndex]
    }

    func state(for id: UUID) -> QuizAnswerState {
        states[id] ?? QuizAnswerState()
    }

    var totalScore: Double {
        items.reduce(0) { $0 + $1.question.score }
    }

    var earnedScore: Double {
        items.reduce(0) { acc, item in
            let s = state(for: item.id)
            return acc + (s.earnedScore ?? 0)
        }
    }

    var answeredCount: Int {
        items.filter { state(for: $0.id).hasUserInput(for: $0.question.type) }.count
    }

    var hasMultipleBanks: Bool {
        Set(items.map(\.bankID)).count > 1
    }

    var sourceBankNames: [String] {
        var seen = Set<UUID>()
        var names: [String] = []
        for item in items {
            if seen.insert(item.bankID).inserted {
                names.append(item.bankName)
            }
        }
        return names
    }

    var wrongOrPartialItems: [QuizQuestionItem] {
        items.filter { item in
            let s = state(for: item.id)
            let earned = s.earnedScore ?? 0
            return earned + 0.001 < item.question.score
        }
    }

    var ungradedShortAnswerCount: Int {
        items.filter { item in
            item.question.type == .shortAnswer && state(for: item.id).earnedScore == nil
        }.count
    }

    // MARK: - 客观题判分（纯静态函数，便于单元测试）

    nonisolated static func evaluateObjectiveScore(question: Question, state: QuizAnswerState) -> Double {
        switch question.type {
        case .singleChoice:
            let expected = question.normalizedChoiceAnswerLetters
            guard !expected.isEmpty, state.selectedLetters == expected else { return 0 }
            return question.score
        case .multipleChoice:
            let expected = question.normalizedChoiceAnswerLetters
            guard !expected.isEmpty, state.selectedLetters == expected else { return 0 }
            return question.score
        case .trueFalse:
            guard let expected = question.normalizedTrueFalseAnswer,
                  let selected = state.selectedTrueFalse,
                  selected == expected else { return 0 }
            return question.score
        case .shortAnswer:
            return state.earnedScore ?? 0
        }
    }

    // MARK: - 作答交互

    func selectSingleOption(_ letter: String, for item: QuizQuestionItem) {
        var s = state(for: item.id)
        if revealMode == .immediate && s.isRevealed { return }
        if isFinished { return }

        s.selectedLetters = [letter]
        if revealMode == .immediate {
            s.isRevealed = true
            s.earnedScore = Self.evaluateObjectiveScore(question: item.question, state: s)
        }
        states[item.id] = s
    }

    func toggleMultipleOption(_ letter: String, for item: QuizQuestionItem) {
        var s = state(for: item.id)
        if revealMode == .immediate && s.isRevealed { return }
        if isFinished { return }

        if s.selectedLetters.contains(letter) {
            s.selectedLetters.remove(letter)
        } else {
            s.selectedLetters.insert(letter)
        }
        states[item.id] = s
    }

    func selectTrueFalse(_ value: Bool, for item: QuizQuestionItem) {
        var s = state(for: item.id)
        if revealMode == .immediate && s.isRevealed { return }
        if isFinished { return }

        s.selectedTrueFalse = value
        if revealMode == .immediate {
            s.isRevealed = true
            s.earnedScore = Self.evaluateObjectiveScore(question: item.question, state: s)
        }
        states[item.id] = s
    }

    func updateShortAnswer(_ text: String, for item: QuizQuestionItem) {
        var s = state(for: item.id)
        if revealMode == .immediate && s.isRevealed { return }
        if isFinished { return }

        s.shortAnswerText = text
        states[item.id] = s
    }

    /// 立即显示模式下提交当前多选题或简答题
    func submitInImmediateMode(
        for item: QuizQuestionItem,
        aiConfig: AIConfig,
        apiKey: String
    ) {
        var s = state(for: item.id)
        guard !s.isRevealed else { return }
        s.isRevealed = true

        switch item.question.type {
        case .singleChoice, .multipleChoice, .trueFalse:
            s.earnedScore = Self.evaluateObjectiveScore(question: item.question, state: s)
            states[item.id] = s
        case .shortAnswer:
            let trimmed = s.shortAnswerText.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty {
                s.earnedScore = 0
                s.aiFeedback = "未填写作答内容。"
                states[item.id] = s
            } else {
                states[item.id] = s
                if aiConfig.isEnabled && !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    triggerAIGrading(for: item, aiConfig: aiConfig, apiKey: apiKey)
                }
            }
        }
    }

    /// 对单道简答题发起 AI 批改（支持重评或交卷后补评）
    func triggerAIGrading(
        for item: QuizQuestionItem,
        aiConfig: AIConfig,
        apiKey: String,
        onComplete: (() -> Void)? = nil
    ) {
        guard item.question.type == .shortAnswer else { return }
        let answerText = state(for: item.id).shortAnswerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answerText.isEmpty else {
            var s = state(for: item.id)
            s.earnedScore = 0
            s.aiFeedback = "未作答。"
            s.aiError = nil
            states[item.id] = s
            onComplete?()
            return
        }

        aiTasks[item.id]?.cancel()

        var s = state(for: item.id)
        s.isAIGrading = true
        s.aiError = nil
        states[item.id] = s

        let task = Task { [weak self] in
            guard let self else { return }
            do {
                let result = try await AIGradingService.gradeShortAnswer(
                    question: item.question,
                    userAnswer: answerText,
                    config: aiConfig,
                    apiKey: apiKey
                )
                guard !Task.isCancelled else { return }
                var updated = self.state(for: item.id)
                updated.isAIGrading = false
                updated.aiFeedback = result.feedback
                updated.aiError = nil
                if !updated.isManuallyScored {
                    updated.earnedScore = result.score
                }
                self.states[item.id] = updated
            } catch {
                guard !Task.isCancelled else { return }
                var updated = self.state(for: item.id)
                updated.isAIGrading = false
                updated.aiError = error.localizedDescription
                self.states[item.id] = updated
            }
            onComplete?()
        }
        aiTasks[item.id] = task
    }

    /// 手动微调简答题得分
    func setManualScore(_ score: Double, for item: QuizQuestionItem) {
        var s = state(for: item.id)
        let clamped = min(max(0, score), item.question.score)
        s.earnedScore = (clamped * 10).rounded() / 10
        s.isManuallyScored = true
        states[item.id] = s
    }

    // MARK: - 导航与交卷

    func goNext() {
        if currentIndex + 1 < items.count {
            currentIndex += 1
        }
    }

    func goPrevious() {
        if currentIndex > 0 {
            currentIndex -= 1
        }
    }

    func jump(to index: Int) {
        guard index >= 0 && index < items.count else { return }
        currentIndex = index
    }

    /// 结束本次答题并统一公布所有答案（若配置了 AI 则批量批改尚未评分的已答简答题）
    func finishQuiz(storage: BankStorageManager) {
        guard !isFinished else { return }
        isFinished = true

        var pendingShortAnswers: [QuizQuestionItem] = []
        let aiConfig = storage.aiConfig
        let apiKey = storage.apiKey(for: aiConfig.provider)
        let canUseAI = aiConfig.isEnabled && !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        for item in items {
            var s = state(for: item.id)
            s.isRevealed = true

            switch item.question.type {
            case .singleChoice, .multipleChoice, .trueFalse:
                s.earnedScore = Self.evaluateObjectiveScore(question: item.question, state: s)
            case .shortAnswer:
                let trimmed = s.shortAnswerText.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    s.earnedScore = 0
                    s.aiFeedback = s.aiFeedback ?? "未作答。"
                } else if s.earnedScore == nil && !s.isAIGrading && canUseAI {
                    pendingShortAnswers.append(item)
                }
            }
            states[item.id] = s
        }

        // 先保存一条记录
        let record = makeRecord()
        savedRecordID = record.id
        storage.addRecord(record)

        // 如有待 AI 批改的简答题，启动顺序/受控批改
        if !pendingShortAnswers.isEmpty {
            isBatchAIGrading = true
            batchAIGradingCompleted = 0
            batchAIGradingTotal = pendingShortAnswers.count

            Task { [weak self] in
                guard let self else { return }
                for item in pendingShortAnswers {
                    await self.gradeOneInBatch(item: item, aiConfig: aiConfig, apiKey: apiKey)
                    self.batchAIGradingCompleted += 1
                }
                self.isBatchAIGrading = false
                self.syncRecordScore(to: storage)
            }
        }
    }

    private func gradeOneInBatch(item: QuizQuestionItem, aiConfig: AIConfig, apiKey: String) async {
        let answerText = state(for: item.id).shortAnswerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answerText.isEmpty else { return }

        var s = state(for: item.id)
        s.isAIGrading = true
        s.aiError = nil
        states[item.id] = s

        do {
            let result = try await AIGradingService.gradeShortAnswer(
                question: item.question,
                userAnswer: answerText,
                config: aiConfig,
                apiKey: apiKey
            )
            var updated = state(for: item.id)
            updated.isAIGrading = false
            updated.aiFeedback = result.feedback
            updated.aiError = nil
            if !updated.isManuallyScored {
                updated.earnedScore = result.score
            }
            states[item.id] = updated
        } catch {
            var updated = state(for: item.id)
            updated.isAIGrading = false
            updated.aiError = error.localizedDescription
            states[item.id] = updated
        }
    }

    func makeRecord() -> QuizRecord {
        QuizRecord(
            id: savedRecordID ?? UUID(),
            date: Date(),
            bankNames: sourceBankNames,
            revealMode: revealMode,
            totalQuestions: items.count,
            answeredQuestions: answeredCount,
            earnedScore: earnedScore,
            totalScore: totalScore
        )
    }

    /// 当 AI 批改或用户手动改分后同步更新历史记录里的得分
    func syncRecordScore(to storage: BankStorageManager) {
        guard let id = savedRecordID else { return }
        if let idx = storage.records.firstIndex(where: { $0.id == id }) {
            let existing = storage.records[idx]
            let updated = QuizRecord(
                id: existing.id,
                date: existing.date,
                bankNames: existing.bankNames,
                revealMode: existing.revealMode,
                totalQuestions: existing.totalQuestions,
                answeredQuestions: answeredCount,
                earnedScore: earnedScore,
                totalScore: totalScore
            )
            storage.deleteRecords(at: IndexSet(integer: idx))
            storage.addRecord(updated)
        }
    }
}
