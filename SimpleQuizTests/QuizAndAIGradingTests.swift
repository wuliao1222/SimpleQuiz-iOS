import XCTest
@testable import SimpleQuiz

final class QuizAndAIGradingTests: XCTestCase {

    func testObjectiveGradingLogic() {
        let singleQ = Question(
            stem: "单选",
            type: .singleChoice,
            options: ["A. 1", "B. 2"],
            answer: "B",
            score: 2
        )
        var state = QuizAnswerState()
        state.selectedLetters = ["B"]
        XCTAssertEqual(QuizSessionViewModel.evaluateObjectiveScore(question: singleQ, state: state), 2)
        state.selectedLetters = ["A"]
        XCTAssertEqual(QuizSessionViewModel.evaluateObjectiveScore(question: singleQ, state: state), 0)

        let multiQ = Question(
            stem: "多选",
            type: .multipleChoice,
            options: ["A. 1", "B. 2", "C. 3"],
            answer: "A,C",
            score: 3
        )
        state.selectedLetters = ["C", "A"]
        XCTAssertEqual(QuizSessionViewModel.evaluateObjectiveScore(question: multiQ, state: state), 3)
        state.selectedLetters = ["A"]
        XCTAssertEqual(QuizSessionViewModel.evaluateObjectiveScore(question: multiQ, state: state), 0)

        let tfQ = Question(
            stem: "判断",
            type: .trueFalse,
            answer: "错误",
            score: 1.5
        )
        state.selectedTrueFalse = false
        XCTAssertEqual(QuizSessionViewModel.evaluateObjectiveScore(question: tfQ, state: state), 1.5)
        state.selectedTrueFalse = true
        XCTAssertEqual(QuizSessionViewModel.evaluateObjectiveScore(question: tfQ, state: state), 0)
    }

    @MainActor
    func testBankIsolationMultiSelectAndDrawCount() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SimpleQuizTest_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let storage = BankStorageManager(baseDirectory: tempDir)
        // 清空初始示例库以便精准断言
        for b in storage.banks {
            storage.deleteBank(id: b.id)
        }

        let bank1 = TemplateGenerator.sampleComputerBank()
        let bank2 = TemplateGenerator.sampleGeneralKnowledgeBank()
        storage.addBank(bank1, enableImmediately: true, exclusiveEnable: true)
        storage.addBank(bank2, enableImmediately: false)

        // 验证两库文件物理隔离
        let banksDir = tempDir.appendingPathComponent("SimpleQuizData/Banks", isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(atPath: banksDir.path)
        XCTAssertEqual(files.filter { $0.hasSuffix(".json") }.count, 2)

        // 单库启用
        XCTAssertEqual(storage.enabledBanks.count, 1)
        XCTAssertEqual(storage.buildQuizItems().count, 4)

        // 多选同时启用两个题库
        storage.toggleBankEnabled(bank2.id)
        XCTAssertEqual(storage.enabledBanks.count, 2)
        storage.quizConfig.drawMode = .all
        XCTAssertEqual(storage.buildQuizItems().count, 8)

        // 抽选指定数量
        storage.quizConfig.drawMode = .randomCount
        storage.quizConfig.drawCount = 3
        let drawn = storage.buildQuizItems()
        XCTAssertEqual(drawn.count, 3)
        XCTAssertEqual(Set(drawn.map(\.id)).count, 3)

        // 删除 bank1 不影响 bank2
        storage.deleteBank(id: bank1.id)
        XCTAssertEqual(storage.banks.count, 1)
        XCTAssertEqual(storage.banks.first?.id, bank2.id)
    }

    @MainActor
    func testImmediateVsAfterAllRevealBehavior() {
        let item = QuizQuestionItem(
            question: Question(
                stem: "测试",
                type: .singleChoice,
                options: ["A. 对", "B. 错"],
                answer: "A",
                score: 2,
                explanation: "解析"
            ),
            bankID: UUID(),
            bankName: "测试库"
        )

        // 1. 立即显示模式
        let immediateVM = QuizSessionViewModel(items: [item], revealMode: .immediate)
        immediateVM.selectSingleOption("A", for: item)
        XCTAssertTrue(immediateVM.state(for: item.id).isRevealed)
        XCTAssertEqual(immediateVM.state(for: item.id).earnedScore, 2)

        // 2. 全部完成后显示模式
        let examVM = QuizSessionViewModel(items: [item], revealMode: .afterAllCompleted)
        examVM.selectSingleOption("B", for: item)
        XCTAssertFalse(examVM.state(for: item.id).isRevealed)
        XCTAssertNil(examVM.state(for: item.id).earnedScore)
        // 交卷前允许改选
        examVM.selectSingleOption("A", for: item)
        XCTAssertEqual(examVM.state(for: item.id).selectedLetters, ["A"])

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("SimpleQuizExam_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let storage = BankStorageManager(baseDirectory: tempDir)

        examVM.finishQuiz(storage: storage)
        XCTAssertTrue(examVM.isFinished)
        XCTAssertTrue(examVM.state(for: item.id).isRevealed)
        XCTAssertEqual(examVM.earnedScore, 2)
    }

    func testAIGradingJSONParserAndEndpointResolution() throws {
        // 标准 JSON + Markdown 代码块 + 推理标签 + 超上限截断
        let raw = """
        <think>分析答案要点...</think>
        ```json
        {"score": 6.5, "feedback": "核心概念准确，表述清晰。"}
        ```
        """
        let result = try AIGradingService.parseGradeResult(from: raw, maxScore: 5.0)
        XCTAssertEqual(result.score, 5.0)
        XCTAssertEqual(result.feedback, "核心概念准确，表述清晰。")

        let openAIURL = try AIGradingService.resolveOpenAIEndpoint("https://api.deepseek.com/v1/")
        XCTAssertEqual(openAIURL.absoluteString, "https://api.deepseek.com/v1/chat/completions")

        let alreadyFullURL = try AIGradingService.resolveOpenAIEndpoint("https://api.openai.com/v1/chat/completions")
        XCTAssertEqual(alreadyFullURL.absoluteString, "https://api.openai.com/v1/chat/completions")

        let claudeURL = try AIGradingService.resolveAnthropicEndpoint("https://api.anthropic.com")
        XCTAssertEqual(claudeURL.absoluteString, "https://api.anthropic.com/v1/messages")

        let geminiURL = try AIGradingService.resolveGeminiEndpoint(
            baseURL: "https://generativelanguage.googleapis.com/v1beta",
            model: "gemini-2.5-flash"
        )
        XCTAssertEqual(
            geminiURL.absoluteString,
            "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent"
        )
    }
}
