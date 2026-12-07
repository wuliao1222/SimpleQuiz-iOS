import Foundation

/// 答案显示时机设置
enum AnswerRevealMode: String, Codable, CaseIterable, Identifiable {
    /// 选择/提交答案后立即显示答案和解析
    case immediate = "immediate"
    /// 全部题目答题完成后统一显示答案和解析
    case afterAllCompleted = "after_all_completed"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .immediate: return "立即显示"
        case .afterAllCompleted: return "交卷后显示"
        }
    }

    var detailDescription: String {
        switch self {
        case .immediate: return "每题选择/提交后立即出现正确答案与解析"
        case .afterAllCompleted: return "全部题目作答完成后统一公布答案、解析与成绩"
        }
    }
}

/// 出题数量模式设置
enum QuestionDrawMode: String, Codable, CaseIterable, Identifiable {
    /// 题库全部题目出现
    case all = "all"
    /// 抽选指定数量的题目
    case randomCount = "random_count"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: return "全部题目"
        case .randomCount: return "随机抽题"
        }
    }
}

/// 一次刷题会话的配置
struct QuizConfig: Codable, Equatable {
    var revealMode: AnswerRevealMode = .immediate
    var drawMode: QuestionDrawMode = .all
    var drawCount: Int = 20
    var shuffleOrder: Bool = true
    var selectedTypes: Set<QuestionType> = Set(QuestionType.allCases)
}

/// 会话中的一道题（附带来源题库信息，用于多题库同时启用时区分来源）
struct QuizQuestionItem: Identifiable, Hashable {
    var id: UUID { question.id }
    let question: Question
    let bankID: UUID
    let bankName: String
}

/// 单题作答状态
struct QuizAnswerState: Equatable {
    /// 单选/多选已选字母（如 ["A"] 或 ["A", "C"]）
    var selectedLetters: Set<String> = []
    /// 判断题已选值
    var selectedTrueFalse: Bool? = nil
    /// 简答题作答文本
    var shortAnswerText: String = ""
    /// 是否已锁定/提交（立即显示模式下单题提交后为 true；交卷模式下交卷后为 true）
    var isRevealed: Bool = false
    /// 实际得分（客观题自动计算，简答题可由 AI 批改或手动调整）
    var earnedScore: Double? = nil
    /// AI 批改评语
    var aiFeedback: String? = nil
    /// AI 正在批改标志
    var isAIGrading: Bool = false
    /// AI 批改错误信息
    var aiError: String? = nil
    /// 是否由用户手动调整过得分
    var isManuallyScored: Bool = false

    func hasUserInput(for type: QuestionType) -> Bool {
        switch type {
        case .singleChoice, .multipleChoice:
            return !selectedLetters.isEmpty
        case .trueFalse:
            return selectedTrueFalse != nil
        case .shortAnswer:
            return !shortAnswerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }
}

/// 历史答题记录摘要
struct QuizRecord: Identifiable, Codable, Hashable {
    var id: UUID
    var date: Date
    var bankNames: [String]
    var revealMode: AnswerRevealMode
    var totalQuestions: Int
    var answeredQuestions: Int
    var earnedScore: Double
    var totalScore: Double

    init(
        id: UUID = UUID(),
        date: Date = Date(),
        bankNames: [String],
        revealMode: AnswerRevealMode,
        totalQuestions: Int,
        answeredQuestions: Int,
        earnedScore: Double,
        totalScore: Double
    ) {
        self.id = id
        self.date = date
        self.bankNames = bankNames
        self.revealMode = revealMode
        self.totalQuestions = totalQuestions
        self.answeredQuestions = answeredQuestions
        self.earnedScore = earnedScore
        self.totalScore = totalScore
    }

    var accuracyPercent: Int {
        guard totalScore > 0 else { return 0 }
        return Int(((earnedScore / totalScore) * 100).rounded())
    }
}
