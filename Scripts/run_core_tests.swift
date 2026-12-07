import Foundation
import Compression

/// 轻量级核心逻辑测试入口（可在 macOS 主机直接秒级运行，覆盖所有解析、隔离存储、抽题与 AI 批改逻辑）
@main
struct CoreTestRunner {
    static var passed = 0

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String, file: StaticString = #file, line: UInt = #line) {
        if !condition() {
            fputs("FAIL [\(file):\(line)]: \(message)\n", stderr)
            exit(1)
        }
        passed += 1
    }

    static func main() async {
        do {
            try testRequiredFieldChecklist()
            try testCSVImportAllFourTypesAndOptionalExplanation()
            try testSplitOptionsAndInlineOptions()
            try testJSONImportChineseAndEnglish()
            try testXLSXRoundTrip()
            try testDeflatedXLSXWithSharedStringsAndSparseCells()
            testObjectiveGrading()
            try await testBankIsolationMultiSelectAndDrawCount()
            await testImmediateVsAfterAllRevealMode()
            try testAIGradingJSONParserAndEndpoints()
            print("ALL CORE TESTS PASSED (\(passed) assertions verified)!")
        } catch {
            fputs("UNEXPECTED ERROR: \(error)\n", stderr)
            exit(1)
        }
    }

    static func testRequiredFieldChecklist() throws {
        var config = ImportFieldConfig()
        expect(config.isRequiredSelectionValid, "Default required fields must be valid")

        config.includeScore = false
        expect(!config.isRequiredSelectionValid, "Unchecking score must invalidate config")
        expect(config.missingRequiredFields == ["分值"], "Missing field should report 分值")

        let csv = "题目,题目类型,选项,答案,分值,题目解析\n1+1=?,单选题,A. 1|B. 2,B,2,基础加法"
        var threwExpected = false
        do {
            _ = try QuestionBankImporter.parsePastedText(csv, bankName: "测试", fieldConfig: config)
        } catch ImportError.missingRequiredFieldSelection(let missing) {
            threwExpected = (missing == ["分值"])
        }
        expect(threwExpected, "Importer must reject when required field is unchecked")
    }

    static func testCSVImportAllFourTypesAndOptionalExplanation() throws {
        let csv = """
        题目,题目类型,选项,答案,分值,题目解析
        Swift 中用于声明常量的关键字是？,单选题,A. var|B. let|C. const|D. final,B,2,let 声明常量，var 声明变量。
        以下哪些属于集合类型？,多选题,A. Array|B. Set|C. Dictionary|D. Int,ABC,3,Int 是整数值类型。
        SwiftUI 是声明式 UI 框架。,判断题,,正确,1.5,SwiftUI 采用声明式语法构建界面。
        简述值类型与引用类型的区别。,简答题,,值类型赋值时拷贝副本，引用类型共享同一实例引用。,5,结构体和枚举是值类型，类是引用类型。
        """

        var withExpCfg = ImportFieldConfig()
        withExpCfg.includeExplanation = true
        let withExp = try QuestionBankImporter.parsePastedText(csv, bankName: "Swift测试", fieldConfig: withExpCfg)
        expect(withExp.questions.count == 4, "Should import all 4 question types")
        expect(withExp.questions[0].type == .singleChoice, "First should be singleChoice")
        expect(withExp.questions[1].type == .multipleChoice, "Second should be multipleChoice")
        expect(withExp.questions[2].type == .trueFalse, "Third should be trueFalse")
        expect(withExp.questions[2].score == 1.5, "Decimal score 1.5 should be preserved")
        expect(withExp.questions[3].type == .shortAnswer, "Fourth should be shortAnswer")
        expect(withExp.questions[0].explanation != nil, "Explanation should be imported when checked")

        var withoutExpCfg = ImportFieldConfig()
        withoutExpCfg.includeExplanation = false
        let withoutExp = try QuestionBankImporter.parsePastedText(csv, bankName: "Swift测试", fieldConfig: withoutExpCfg)
        expect(withoutExp.questions.allSatisfy { $0.explanation == nil }, "Explanations must be omitted when unchecked")
    }

    static func testSplitOptionsAndInlineOptions() throws {
        let splitCSV = "题目,题型,选项A,选项B,选项C,选项D,答案,分值\nHTTP默认端口是？,单选,21,80,443,3306,B,2"
        let splitRes = try QuestionBankImporter.parsePastedText(splitCSV, bankName: "分列", fieldConfig: ImportFieldConfig())
        expect(splitRes.questions.count == 1, "Split option CSV should parse 1 question")
        expect(splitRes.questions[0].options.count == 4, "Should detect 4 split option columns")

        let inlineCSV = "题目,题目类型,答案,分值\n\"哪个命令查看目录？\nA. ls\nB. rm\nC. mv\",单选题,A,2"
        var inlineCfg = ImportFieldConfig()
        inlineCfg.includeOptionsColumn = false
        let inlineRes = try QuestionBankImporter.parsePastedText(inlineCSV, bankName: "内嵌", fieldConfig: inlineCfg)
        expect(inlineRes.questions.count == 1, "Inline option fallback should parse 1 question")
        expect(inlineRes.questions[0].options.count == 3, "Inline option fallback should extract 3 options")
    }

    static func testJSONImportChineseAndEnglish() throws {
        let jsonText = """
        {
          "name": "混合键名题库",
          "questions": [
            { "question": "地球近似球体。", "type": "true_false", "answer": true, "score": 1, "explanation": "常识。" },
            { "题目": "偶质数与奇数？", "题目类型": "多选题", "options": ["A. 2", "B. 3", "C. 4"], "answer": ["A", "B"], "分值": "3.5", "解析": "2和3。" }
          ]
        }
        """
        let res = try QuestionBankImporter.parseJSON(data: Data(jsonText.utf8), fileName: "t.json", fieldConfig: ImportFieldConfig())
        expect(res.suggestedName == "混合键名题库", "JSON bank name should be extracted")
        expect(res.questions.count == 2, "JSON should import 2 questions")
        expect(res.questions[0].normalizedTrueFalseAnswer == true, "JSON bool answer true should parse")
        expect(res.questions[1].normalizedChoiceAnswerLetters == ["A", "B"], "JSON array answer should parse")
        expect(res.questions[1].score == 3.5, "JSON string score 3.5 should parse")
    }

    static func testXLSXRoundTrip() throws {
        let generated = TemplateGenerator.generateTemplateData(format: .xlsx, includeExplanation: true)
        let source = try QuestionBankImporter.readTabularSource(data: generated.data, fileName: generated.fileName)
        let mapping = QuestionBankImporter.autoDetectMapping(headers: source.headers)
        let res = try QuestionBankImporter.parseTabular(source: source, fieldConfig: ImportFieldConfig(), mapping: mapping)
        expect(res.format == .xlsx, "Format should be xlsx")
        expect(res.questions.count == 4, "Roundtrip xlsx template should parse all 4 sample questions")
    }

    static func testDeflatedXLSXWithSharedStringsAndSparseCells() throws {
        let ssXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="7" uniqueCount="7">
          <si><t>题目</t></si><si><t>题目类型</t></si><si><t>答案</t></si><si><t>分值</t></si>
          <si><t>TCP 可靠吗？</t></si><si><t>判断题</t></si><si><t>正确</t></si>
        </sst>
        """
        let sheetXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
          <sheetData>
            <row r="1"><c r="A1" t="s"><v>0</v></c><c r="C1" t="s"><v>1</v></c><c r="D1" t="s"><v>2</v></c><c r="E1" t="s"><v>3</v></c></row>
            <row r="2"><c r="A2" t="s"><v>4</v></c><c r="C2" t="s"><v>5</v></c><c r="D2" t="s"><v>6</v></c><c r="E2"><v>2</v></c></row>
          </sheetData>
        </worksheet>
        """
        let deflated = makeDeflatedZip(entries: [
            ("xl/sharedStrings.xml", Data(ssXML.utf8)),
            ("xl/worksheets/sheet1.xml", Data(sheetXML.utf8))
        ])
        let rows = try XLSXParser.parseRows(from: deflated)
        expect(rows.count == 2, "Deflated xlsx should yield 2 rows")
        expect(rows[0][1] == "" && rows[0][2] == "题目类型", "Sparse column B must remain empty without shifting C")
        expect(rows[1][0] == "TCP 可靠吗？" && rows[1][4] == "2", "Shared string & numeric cell must decode accurately")

        // 也验证仓库中的真实 Samples/sample_bank.xlsx（Python ZIP_DEFLATED 生成）
        let sampleURL = URL(fileURLWithPath: "Samples/sample_bank.xlsx")
        if let sampleData = try? Data(contentsOf: sampleURL) {
            let sampleSource = try QuestionBankImporter.readTabularSource(data: sampleData, fileName: "sample_bank.xlsx")
            let sampleMapping = QuestionBankImporter.autoDetectMapping(headers: sampleSource.headers)
            let sampleRes = try QuestionBankImporter.parseTabular(source: sampleSource, fieldConfig: ImportFieldConfig(), mapping: sampleMapping)
            expect(sampleRes.questions.count == 4, "Samples/sample_bank.xlsx must parse all 4 questions")
        }
    }

    static func testObjectiveGrading() {
        let single = Question(stem: "单选", type: .singleChoice, options: ["A. 1", "B. 2"], answer: "B", score: 2)
        var s = QuizAnswerState()
        s.selectedLetters = ["B"]
        expect(QuizSessionViewModel.evaluateObjectiveScore(question: single, state: s) == 2, "Single choice right")
        s.selectedLetters = ["A"]
        expect(QuizSessionViewModel.evaluateObjectiveScore(question: single, state: s) == 0, "Single choice wrong")

        let multi = Question(stem: "多选", type: .multipleChoice, options: ["A. 1", "B. 2", "C. 3"], answer: "A,C", score: 3)
        s.selectedLetters = ["C", "A"]
        expect(QuizSessionViewModel.evaluateObjectiveScore(question: multi, state: s) == 3, "Multi choice exact match")
        s.selectedLetters = ["A"]
        expect(QuizSessionViewModel.evaluateObjectiveScore(question: multi, state: s) == 0, "Multi choice incomplete")

        let tf = Question(stem: "判断", type: .trueFalse, answer: "错误", score: 1.5)
        s.selectedTrueFalse = false
        expect(QuizSessionViewModel.evaluateObjectiveScore(question: tf, state: s) == 1.5, "True/False right")
    }

    @MainActor
    static func testBankIsolationMultiSelectAndDrawCount() async throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("SimpleQuizCoreTest_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let storage = BankStorageManager(baseDirectory: tempDir)
        for b in storage.banks { storage.deleteBank(id: b.id) }

        let b1 = TemplateGenerator.sampleComputerBank()
        let b2 = TemplateGenerator.sampleGeneralKnowledgeBank()
        storage.addBank(b1, enableImmediately: true, exclusiveEnable: true)
        storage.addBank(b2, enableImmediately: false)

        let banksDir = tempDir.appendingPathComponent("SimpleQuizData/Banks", isDirectory: true)
        let jsonFiles = try FileManager.default.contentsOfDirectory(atPath: banksDir.path).filter { $0.hasSuffix(".json") }
        expect(jsonFiles.count == 2, "Each bank must be isolated in its own JSON file")
        expect(storage.buildQuizItems().count == 4, "Single enabled bank should provide 4 questions")

        storage.toggleBankEnabled(b2.id)
        expect(storage.enabledBanks.count == 2, "Multi-select should enable both banks")
        storage.quizConfig.drawMode = .all
        expect(storage.buildQuizItems().count == 8, "All mode across 2 banks should yield 8 questions")

        storage.quizConfig.drawMode = .randomCount
        storage.quizConfig.drawCount = 3
        let drawn = storage.buildQuizItems()
        expect(drawn.count == 3 && Set(drawn.map(\.id)).count == 3, "Random draw should return 3 unique questions")

        storage.deleteBank(id: b1.id)
        expect(storage.banks.count == 1 && storage.banks.first?.id == b2.id, "Deleting bank 1 must not affect bank 2")
    }

    @MainActor
    static func testImmediateVsAfterAllRevealMode() async {
        let item = QuizQuestionItem(
            question: Question(stem: "测试", type: .singleChoice, options: ["A. 对", "B. 错"], answer: "A", score: 2, explanation: "解析"),
            bankID: UUID(),
            bankName: "测试库"
        )

        let immediateVM = QuizSessionViewModel(items: [item], revealMode: .immediate)
        immediateVM.selectSingleOption("A", for: item)
        expect(immediateVM.state(for: item.id).isRevealed && immediateVM.state(for: item.id).earnedScore == 2, "Immediate mode must reveal immediately")

        let examVM = QuizSessionViewModel(items: [item], revealMode: .afterAllCompleted)
        examVM.selectSingleOption("B", for: item)
        expect(!examVM.state(for: item.id).isRevealed && examVM.state(for: item.id).earnedScore == nil, "Exam mode must hide answer before completion")
        examVM.selectSingleOption("A", for: item)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("SimpleQuizExamTest_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let storage = BankStorageManager(baseDirectory: tempDir)
        examVM.finishQuiz(storage: storage)
        expect(examVM.isFinished && examVM.state(for: item.id).isRevealed && examVM.earnedScore == 2, "Exam mode must reveal & score after finishing")
    }

    static func testAIGradingJSONParserAndEndpoints() throws {
        let raw = "<think>reasoning</think>\n```json\n{\"score\": 6.5, \"feedback\": \"准确清晰。\"}\n```"
        let parsed = try AIGradingService.parseGradeResult(from: raw, maxScore: 5.0)
        expect(parsed.score == 5.0 && parsed.feedback == "准确清晰。", "AI grade parser should strip tags/fences and clamp score")

        let openAIURL = try AIGradingService.resolveOpenAIEndpoint("https://api.deepseek.com/v1/")
        expect(openAIURL.absoluteString == "https://api.deepseek.com/v1/chat/completions", "OpenAI URL normalization")
        let anthropicURL = try AIGradingService.resolveAnthropicEndpoint("https://api.anthropic.com")
        expect(anthropicURL.absoluteString == "https://api.anthropic.com/v1/messages", "Anthropic URL normalization")
        let geminiURL = try AIGradingService.resolveGeminiEndpoint(baseURL: "https://generativelanguage.googleapis.com/v1beta", model: "gemini-2.5-flash")
        expect(geminiURL.absoluteString == "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent", "Gemini URL normalization")
    }

    static func makeDeflatedZip(entries: [(String, Data)]) -> Data {
        var archive = Data()
        var cd = Data()
        for (path, raw) in entries {
            let capacity = max(1024, raw.count * 2)
            let dst = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
            defer { dst.deallocate() }
            let written: Int = raw.withUnsafeBytes { rawBuf in
                guard let src = rawBuf.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_encode_buffer(dst, capacity, src, raw.count, nil, COMPRESSION_ZLIB)
            }
            let compressed = Data(bytes: dst, count: written)
            let nameData = Data(path.utf8)
            let crc = MinimalZipArchive.crc32(raw)
            let localOffset = UInt32(archive.count)

            append32(&archive, 0x04034b50); append16(&archive, 20); append16(&archive, 0x0800); append16(&archive, 8)
            append16(&archive, 0); append16(&archive, 0); append32(&archive, crc)
            append32(&archive, UInt32(compressed.count)); append32(&archive, UInt32(raw.count))
            append16(&archive, UInt16(nameData.count)); append16(&archive, 0)
            archive.append(nameData); archive.append(compressed)

            append32(&cd, 0x02014b50); append16(&cd, 20); append16(&cd, 20); append16(&cd, 0x0800); append16(&cd, 8)
            append16(&cd, 0); append16(&cd, 0); append32(&cd, crc)
            append32(&cd, UInt32(compressed.count)); append32(&cd, UInt32(raw.count))
            append16(&cd, UInt16(nameData.count)); append16(&cd, 0); append16(&cd, 0)
            append16(&cd, 0); append16(&cd, 0); append32(&cd, 0); append32(&cd, localOffset)
            cd.append(nameData)
        }
        let cdOffset = UInt32(archive.count); let cdSize = UInt32(cd.count)
        archive.append(cd)
        append32(&archive, 0x06054b50); append16(&archive, 0); append16(&archive, 0)
        append16(&archive, UInt16(entries.count)); append16(&archive, UInt16(entries.count))
        append32(&archive, cdSize); append32(&archive, cdOffset); append16(&archive, 0)
        return archive
    }

    static func append16(_ d: inout Data, _ v: UInt16) {
        d.append(UInt8(v & 0xFF)); d.append(UInt8((v >> 8) & 0xFF))
    }
    static func append32(_ d: inout Data, _ v: UInt32) {
        d.append(UInt8(v & 0xFF)); d.append(UInt8((v >> 8) & 0xFF))
        d.append(UInt8((v >> 16) & 0xFF)); d.append(UInt8((v >> 24) & 0xFF))
    }
}
