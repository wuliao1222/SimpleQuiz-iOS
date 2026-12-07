import XCTest
import Compression
@testable import SimpleQuiz

final class ParserAndImporterTests: XCTestCase {

    func testRequiredFieldChecklistValidation() {
        var config = ImportFieldConfig()
        XCTAssertTrue(config.isRequiredSelectionValid)

        config.includeScore = false
        XCTAssertFalse(config.isRequiredSelectionValid)
        XCTAssertEqual(config.missingRequiredFields, ["分值"])

        let csv = "题目,题目类型,选项,答案,分值,题目解析\n1+1=?,单选题,A. 1|B. 2,B,2,基础加法"
        XCTAssertThrowsError(
            try QuestionBankImporter.parsePastedText(csv, bankName: "测试", fieldConfig: config)
        ) { error in
            guard case ImportError.missingRequiredFieldSelection(let missing) = error else {
                XCTFail("Expected missingRequiredFieldSelection, got \(error)")
                return
            }
            XCTAssertEqual(missing, ["分值"])
        }
    }

    func testCSVImportAllFourTypesAndOptionalExplanationToggle() throws {
        let csv = """
        题目,题目类型,选项,答案,分值,题目解析
        Swift 中用于声明常量的关键字是？,单选题,A. var|B. let|C. const|D. final,B,2,let 声明常量，var 声明变量。
        以下哪些属于集合类型？,多选题,A. Array|B. Set|C. Dictionary|D. Int,ABC,3,Int 是整数值类型。
        SwiftUI 是声明式 UI 框架。,判断题,,正确,1.5,SwiftUI 采用声明式语法构建界面。
        简述值类型与引用类型的区别。,简答题,,值类型赋值时拷贝副本，引用类型共享同一实例引用。,5,结构体和枚举是值类型，类是引用类型。
        """

        // 勾选题目解析
        var configWithExp = ImportFieldConfig()
        configWithExp.includeExplanation = true
        let withExp = try QuestionBankImporter.parsePastedText(csv, bankName: "Swift测试", fieldConfig: configWithExp)
        XCTAssertEqual(withExp.questions.count, 4)
        XCTAssertEqual(withExp.questions[0].type, .singleChoice)
        XCTAssertEqual(withExp.questions[1].type, .multipleChoice)
        XCTAssertEqual(withExp.questions[2].type, .trueFalse)
        XCTAssertEqual(withExp.questions[2].score, 1.5)
        XCTAssertEqual(withExp.questions[3].type, .shortAnswer)
        XCTAssertNotNil(withExp.questions[0].explanation)

        // 取消勾选题目解析
        var configWithoutExp = ImportFieldConfig()
        configWithoutExp.includeExplanation = false
        let withoutExp = try QuestionBankImporter.parsePastedText(csv, bankName: "Swift测试", fieldConfig: configWithoutExp)
        XCTAssertEqual(withoutExp.questions.count, 4)
        XCTAssertTrue(withoutExp.questions.allSatisfy { $0.explanation == nil })
    }

    func testSplitOptionColumnsAndInlineOptionsFallback() throws {
        let splitCSV = """
        题目,题型,选项A,选项B,选项C,选项D,答案,分值
        HTTP默认端口是？,单选,21,80,443,3306,B,2
        """
        let config = ImportFieldConfig()
        let splitResult = try QuestionBankImporter.parsePastedText(splitCSV, bankName: "分列", fieldConfig: config)
        XCTAssertEqual(splitResult.questions.count, 1)
        XCTAssertEqual(splitResult.questions[0].options.count, 4)
        XCTAssertEqual(splitResult.questions[0].normalizedChoiceAnswerLetters, ["B"])

        // 选项内嵌在题干多行中
        let inlineCSV = """
        题目,题目类型,答案,分值
        "哪个命令用于查看目录？
        A. ls
        B. rm
        C. mv",单选题,A,2
        """
        var inlineConfig = ImportFieldConfig()
        inlineConfig.includeOptionsColumn = false
        let inlineResult = try QuestionBankImporter.parsePastedText(inlineCSV, bankName: "内嵌", fieldConfig: inlineConfig)
        XCTAssertEqual(inlineResult.questions.count, 1)
        XCTAssertEqual(inlineResult.questions[0].stem, "哪个命令用于查看目录？")
        XCTAssertEqual(inlineResult.questions[0].options.count, 3)
    }

    func testJSONImportChineseAndEnglishKeys() throws {
        let jsonText = """
        {
          "name": "混合键名题库",
          "questions": [
            {
              "question": "地球是圆的吗？",
              "type": "true_false",
              "answer": true,
              "score": 1,
              "explanation": "地球近似球体。"
            },
            {
              "题目": "以下哪些是偶质数或奇数？",
              "题目类型": "多选题",
              "options": ["A. 2", "B. 3", "C. 4"],
              "answer": ["A", "B"],
              "分值": "3.5",
              "解析": "2是偶质数，3是奇数。"
            }
          ]
        }
        """
        var config = ImportFieldConfig()
        config.includeExplanation = true
        let result = try QuestionBankImporter.parseJSON(
            data: Data(jsonText.utf8),
            fileName: "test.json",
            fieldConfig: config
        )
        XCTAssertEqual(result.suggestedName, "混合键名题库")
        XCTAssertEqual(result.questions.count, 2)
        XCTAssertEqual(result.questions[0].normalizedTrueFalseAnswer, true)
        XCTAssertEqual(result.questions[1].normalizedChoiceAnswerLetters, ["A", "B"])
        XCTAssertEqual(result.questions[1].score, 3.5)
        XCTAssertEqual(result.questions[1].explanation, "2是偶质数，3是奇数。")
    }

    func testXLSXRoundTripGenerationAndParsing() throws {
        let generated = TemplateGenerator.generateTemplateData(format: .xlsx, includeExplanation: true)
        let source = try QuestionBankImporter.readTabularSource(data: generated.data, fileName: generated.fileName)
        let mapping = QuestionBankImporter.autoDetectMapping(headers: source.headers)
        let result = try QuestionBankImporter.parseTabular(
            source: source,
            fieldConfig: ImportFieldConfig(),
            mapping: mapping
        )
        XCTAssertEqual(result.format, .xlsx)
        XCTAssertEqual(result.questions.count, 4)
        XCTAssertEqual(result.questions.filter { $0.type == .singleChoice }.count, 1)
        XCTAssertEqual(result.questions.filter { $0.type == .multipleChoice }.count, 1)
        XCTAssertEqual(result.questions.filter { $0.type == .trueFalse }.count, 1)
        XCTAssertEqual(result.questions.filter { $0.type == .shortAnswer }.count, 1)
    }

    func testDeflatedXLSXWithSharedStringsAndSparseCells() throws {
        // 构造真实 Excel 风格的共享字符串 + 稀疏单元格 + Raw Deflate (method=8) ZIP
        let sharedStringsXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="6" uniqueCount="6">
          <si><t>题目</t></si>
          <si><t>题目类型</t></si>
          <si><t>答案</t></si>
          <si><t>分值</t></si>
          <si><t>TCP 是否可靠？</t></si>
          <si><t>判断题</t></si>
          <si><t>正确</t></si>
        </sst>
        """
        // 故意跳过 B 列（只写 A, C, D, E）验证稀疏列不会错位
        let sheetXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
          <sheetData>
            <row r="1">
              <c r="A1" t="s"><v>0</v></c>
              <c r="C1" t="s"><v>1</v></c>
              <c r="D1" t="s"><v>2</v></c>
              <c r="E1" t="s"><v>3</v></c>
            </row>
            <row r="2">
              <c r="A2" t="s"><v>4</v></c>
              <c r="C2" t="s"><v>5</v></c>
              <c r="D2" t="s"><v>6</v></c>
              <c r="E2"><v>2</v></c>
            </row>
          </sheetData>
        </worksheet>
        """

        let deflatedZip = makeDeflatedZip(entries: [
            ("xl/sharedStrings.xml", Data(sharedStringsXML.utf8)),
            ("xl/worksheets/sheet1.xml", Data(sheetXML.utf8))
        ])

        let rows = try XLSXParser.parseRows(from: deflatedZip)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows[0][0], "题目")
        XCTAssertEqual(rows[0][1], "")
        XCTAssertEqual(rows[0][2], "题目类型")
        XCTAssertEqual(rows[1][0], "TCP 是否可靠？")
        XCTAssertEqual(rows[1][4], "2")
    }

    // 辅助：用 Apple Compression 构造 method=8 的 Deflate ZIP 以验证解压路径
    private func makeDeflatedZip(entries: [(String, Data)]) -> Data {
        var archive = Data()
        var cd = Data()
        for (path, raw) in entries {
            let compressed = rawDeflate(raw)
            let nameData = Data(path.utf8)
            let crc = MinimalZipArchive.crc32(raw)
            let localOffset = UInt32(archive.count)

            append32(&archive, 0x04034b50)
            append16(&archive, 20)
            append16(&archive, 0x0800)
            append16(&archive, 8) // Deflate
            append16(&archive, 0)
            append16(&archive, 0)
            append32(&archive, crc)
            append32(&archive, UInt32(compressed.count))
            append32(&archive, UInt32(raw.count))
            append16(&archive, UInt16(nameData.count))
            append16(&archive, 0)
            archive.append(nameData)
            archive.append(compressed)

            append32(&cd, 0x02014b50)
            append16(&cd, 20)
            append16(&cd, 20)
            append16(&cd, 0x0800)
            append16(&cd, 8)
            append16(&cd, 0)
            append16(&cd, 0)
            append32(&cd, crc)
            append32(&cd, UInt32(compressed.count))
            append32(&cd, UInt32(raw.count))
            append16(&cd, UInt16(nameData.count))
            append16(&cd, 0)
            append16(&cd, 0)
            append16(&cd, 0)
            append16(&cd, 0)
            append32(&cd, 0)
            append32(&cd, localOffset)
            cd.append(nameData)
        }

        let cdOffset = UInt32(archive.count)
        let cdSize = UInt32(cd.count)
        archive.append(cd)
        append32(&archive, 0x06054b50)
        append16(&archive, 0)
        append16(&archive, 0)
        append16(&archive, UInt16(entries.count))
        append16(&archive, UInt16(entries.count))
        append32(&archive, cdSize)
        append32(&archive, cdOffset)
        append16(&archive, 0)
        return archive
    }

    private func rawDeflate(_ data: Data) -> Data {
        let capacity = max(1024, data.count * 2)
        let dst = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        defer { dst.deallocate() }
        let written: Int = data.withUnsafeBytes { rawBuf in
            guard let src = rawBuf.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return compression_encode_buffer(dst, capacity, src, data.count, nil, COMPRESSION_ZLIB)
        }
        return Data(bytes: dst, count: written)
    }

    private func append16(_ d: inout Data, _ v: UInt16) {
        d.append(UInt8(v & 0xFF))
        d.append(UInt8((v >> 8) & 0xFF))
    }

    private func append32(_ d: inout Data, _ v: UInt32) {
        d.append(UInt8(v & 0xFF))
        d.append(UInt8((v >> 8) & 0xFF))
        d.append(UInt8((v >> 16) & 0xFF))
        d.append(UInt8((v >> 24) & 0xFF))
    }
}
