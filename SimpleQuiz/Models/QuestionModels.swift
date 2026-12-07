import Foundation

/// 支持的四种题型
enum QuestionType: String, Codable, CaseIterable, Identifiable, Hashable {
    case singleChoice = "single_choice"
    case multipleChoice = "multiple_choice"
    case trueFalse = "true_false"
    case shortAnswer = "short_answer"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .singleChoice: return "单选题"
        case .multipleChoice: return "多选题"
        case .trueFalse: return "判断题"
        case .shortAnswer: return "简答题"
        }
    }

    var shortName: String {
        switch self {
        case .singleChoice: return "单选"
        case .multipleChoice: return "多选"
        case .trueFalse: return "判断"
        case .shortAnswer: return "简答"
        }
    }

    var symbolName: String {
        switch self {
        case .singleChoice: return "largecircle.fill.circle"
        case .multipleChoice: return "checkmark.square"
        case .trueFalse: return "checkmark.circle.trianglebadge.exclamationmark"
        case .shortAnswer: return "text.alignleft"
        }
    }

    /// 宽松解析中英文题型文本
    static func parse(_ raw: String) -> QuestionType? {
        let normalized = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "-", with: "_")

        switch normalized {
        case "单选", "单选题", "单项选择", "单项选择题", "选择", "选择题",
             "single", "singlechoice", "single_choice", "radio", "sc", "mcq":
            return .singleChoice
        case "多选", "多选题", "多项选择", "多项选择题", "不定项", "不定项选择题",
             "multiple", "multi", "multiplechoice", "multiple_choice", "checkbox", "mc":
            return .multipleChoice
        case "判断", "判断题", "是非", "是非题", "对错", "对错题",
             "truefalse", "true_false", "boolean", "bool", "tf", "judge", "judgment":
            return .trueFalse
        case "简答", "简答题", "问答", "问答题", "主观", "主观题", "论述", "论述题", "解答", "解答题", "填空", "填空题",
             "short", "shortanswer", "short_answer", "essay", "subjective", "qa", "text", "open":
            return .shortAnswer
        default:
            return nil
        }
    }
}

/// 单道题目模型
struct Question: Identifiable, Codable, Hashable {
    var id: UUID
    /// 必选参数：题目（题干）
    var stem: String
    /// 必选参数：题目类型
    var type: QuestionType
    /// 选项列表（单选题/多选题使用，按顺序对应 A, B, C...）
    var options: [String]
    /// 必选参数：参考答案（单选如 "A"，多选如 "AC"，判断如 "正确"/"错误"，简答为参考文本）
    var answer: String
    /// 必选参数：分值
    var score: Double
    /// 可选参数：题目解析
    var explanation: String?

    init(
        id: UUID = UUID(),
        stem: String,
        type: QuestionType,
        options: [String] = [],
        answer: String,
        score: Double,
        explanation: String? = nil
    ) {
        self.id = id
        self.stem = stem
        self.type = type
        self.options = options
        self.answer = answer
        self.score = score
        let trimmedExp = explanation?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.explanation = (trimmedExp?.isEmpty == false) ? trimmedExp : nil
    }

    /// 选项字母标签 A, B, C ...
    static func optionLetter(at index: Int) -> String {
        guard index >= 0 && index < 26 else { return "\(index + 1)" }
        let scalar = UnicodeScalar(65 + index)!
        return String(Character(scalar))
    }

    /// 去除选项文本中已有的前缀（如 "A. " / "A、" / "A)"）
    static func cleanedOptionText(_ raw: String, letter: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefixes = [
            "\(letter).", "\(letter)、", "\(letter))", "\(letter)）", "\(letter):", "\(letter)：", "\(letter) ",
            "\(letter.lowercased()).", "\(letter.lowercased())、", "\(letter.lowercased()))", "\(letter.lowercased())）"
        ]
        for prefix in prefixes {
            if trimmed.hasPrefix(prefix) {
                return String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return trimmed
    }

    /// 解析单选/多选答案字母集合
    var normalizedChoiceAnswerLetters: Set<String> {
        let trimmed = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return [] }

        // 先尝试提取纯字母序列（支持 "A", "ABC", "A,B,C", "A、C", "A B", "A|B"）
        let upper = trimmed.uppercased()
        let separators = CharacterSet(charactersIn: ",，、;；|/\t\n ")
        let tokens = upper.components(separatedBy: separators).filter { !$0.isEmpty }

        // 如果所有 token 都是 A-Z 字母组成
        let allLettersOnly = !tokens.isEmpty && tokens.allSatisfy { token in
            token.unicodeScalars.allSatisfy { $0.value >= 65 && $0.value <= 90 }
        }
        if allLettersOnly {
            var result = Set<String>()
            for token in tokens {
                for ch in token {
                    result.insert(String(ch))
                }
            }
            return result
        }

        // 回退：匹配选项文本内容
        var matched = Set<String>()
        for (idx, opt) in options.enumerated() {
            let letter = Question.optionLetter(at: idx)
            let cleaned = Question.cleanedOptionText(opt, letter: letter)
            if cleaned.caseInsensitiveCompare(trimmed) == .orderedSame ||
               opt.caseInsensitiveCompare(trimmed) == .orderedSame {
                matched.insert(letter)
            }
        }
        return matched
    }

    /// 解析判断题答案（true = 正确，false = 错误）
    var normalizedTrueFalseAnswer: Bool? {
        Question.parseTrueFalse(answer)
    }

    static func parseTrueFalse(_ raw: String) -> Bool? {
        let normalized = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        switch normalized {
        case "正确", "对", "是", "√", "✓", "true", "t", "yes", "y", "1", "right", "correct", "a":
            return true
        case "错误", "错", "否", "×", "✗", "✕", "false", "f", "no", "n", "0", "wrong", "incorrect", "b":
            return false
        default:
            return nil
        }
    }

    /// 展示用的规范化答案文本
    var displayAnswer: String {
        switch type {
        case .singleChoice:
            let letters = normalizedChoiceAnswerLetters.sorted()
            return letters.isEmpty ? answer : letters.joined()
        case .multipleChoice:
            let letters = normalizedChoiceAnswerLetters.sorted()
            return letters.isEmpty ? answer : letters.joined(separator: "、")
        case .trueFalse:
            if let boolVal = normalizedTrueFalseAnswer {
                return boolVal ? "正确" : "错误"
            }
            return answer
        case .shortAnswer:
            return answer
        }
    }

    /// 格式化分值显示（去除多余 .0）
    var formattedScore: String {
        Question.formatScore(score)
    }

    static func formatScore(_ value: Double) -> String {
        let rounded = (value * 100).rounded() / 100
        if abs(rounded.truncatingRemainder(dividingBy: 1)) < 0.001 {
            return "\(Int(rounded.rounded()))"
        }
        return String(format: "%.1f", rounded)
    }
}

/// 隔离存储的独立题库
struct QuestionBank: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var createdAt: Date
    var updatedAt: Date
    var hasExplanation: Bool
    var questions: [Question]

    init(
        id: UUID = UUID(),
        name: String,
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        hasExplanation: Bool = false,
        questions: [Question] = []
    ) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.hasExplanation = hasExplanation || questions.contains(where: { $0.explanation != nil })
        self.questions = questions
    }

    var totalScore: Double {
        questions.reduce(0) { $0 + $1.score }
    }

    func count(of type: QuestionType) -> Int {
        questions.filter { $0.type == type }.count
    }

    var typeSummary: String {
        let parts = QuestionType.allCases.compactMap { type -> String? in
            let c = count(of: type)
            return c > 0 ? "\(type.shortName) \(c)" : nil
        }
        return parts.isEmpty ? "暂无题目" : parts.joined(separator: " · ")
    }
}

/// 题库索引元信息（用于轻量级列表加载，各题库内容文件完全隔离）
struct QuestionBankIndexEntry: Identifiable, Codable, Hashable {
    var id: UUID
    var name: String
    var questionCount: Int
    var totalScore: Double
    var hasExplanation: Bool
    var createdAt: Date
    var updatedAt: Date
}

/// 导入题库时的参数勾选配置
/// 必定：题目、题目类型、答案、分值
/// 可选：题目解析（及独立选项列）
struct ImportFieldConfig: Equatable {
    var includeStem: Bool = true
    var includeType: Bool = true
    var includeAnswer: Bool = true
    var includeScore: Bool = true

    /// 可选参数：是否包含题目解析
    var includeExplanation: Bool = true
    /// 辅助选项：选择题选项是否位于独立列（若关闭则自动尝试从题干内解析）
    var includeOptionsColumn: Bool = true

    var missingRequiredFields: [String] {
        var missing: [String] = []
        if !includeStem { missing.append("题目") }
        if !includeType { missing.append("题目类型") }
        if !includeAnswer { missing.append("答案") }
        if !includeScore { missing.append("分值") }
        return missing
    }

    var isRequiredSelectionValid: Bool {
        missingRequiredFields.isEmpty
    }
}
