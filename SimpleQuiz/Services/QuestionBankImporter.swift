import Foundation

enum ImportFileFormat: String, CaseIterable, Identifiable {
    case xlsx = "Excel (.xlsx)"
    case csv = "CSV (.csv)"
    case json = "JSON (.json)"

    var id: String { rawValue }
}

/// 表格文件（Excel / CSV）的列映射配置
struct TabularColumnMapping: Equatable {
    var stemColumn: Int?
    var typeColumn: Int?
    var answerColumn: Int?
    var scoreColumn: Int?
    var explanationColumn: Int?
    /// 单列合并选项（如 “选项” 列，用 | 或 ; 或换行分隔）
    var combinedOptionsColumn: Int?
    /// 多列分拆选项（如 选项A / 选项B / 选项C / 选项D ...）
    var splitOptionColumns: [Int] = []
}

/// 表格原始预览数据（支持在 UI 中微调列映射）
struct TabularSourceData {
    let format: ImportFileFormat
    let suggestedName: String
    let headers: [String]
    let dataRows: [[String]]
}

/// 最终导入解析结果
struct ImportParseResult {
    let format: ImportFileFormat
    let suggestedName: String
    let questions: [Question]
    let warnings: [String]
}

enum ImportError: LocalizedError {
    case missingRequiredFieldSelection([String])
    case emptyFile
    case unsupportedFormat
    case missingRequiredColumns([String])
    case invalidJSON(String)
    case noValidQuestions([String])

    var errorDescription: String? {
        switch self {
        case .missingRequiredFieldSelection(let fields):
            return "请勾选所有必选参数：\(fields.joined(separator: "、"))"
        case .emptyFile:
            return "文件内容为空，未检测到题目数据"
        case .unsupportedFormat:
            return "暂不支持该文件格式，请使用 .xlsx、.csv 或 .json"
        case .missingRequiredColumns(let cols):
            return "未识别到必选列：\(cols.joined(separator: "、"))，请在下方手动指定列映射"
        case .invalidJSON(let detail):
            return "JSON 格式错误：\(detail)"
        case .noValidQuestions(let warnings):
            let first = warnings.first ?? "请检查必填字段格式"
            return "未解析出有效题目（\(first)）"
        }
    }
}

/// 统一题库导入解析引擎（支持 Excel .xlsx / CSV / JSON / 粘贴文本）
enum QuestionBankImporter {

    // MARK: - 1. 表格读取与自动列匹配

    static func readTabularSource(data: Data, fileName: String) throws -> TabularSourceData {
        let ext = (fileName as NSString).pathExtension.lowercased()
        let baseName = (fileName as NSString).deletingPathExtension
        let suggestedName = baseName.isEmpty ? "新建题库" : baseName

        let rows: [[String]]
        let format: ImportFileFormat

        if ext == "xlsx" {
            rows = try XLSXParser.parseRows(from: data)
            format = .xlsx
        } else if ext == "csv" || ext == "txt" {
            rows = CSVParser.parseRows(from: data)
            format = .csv
        } else {
            throw ImportError.unsupportedFormat
        }

        guard let rawHeaders = rows.first, !rawHeaders.isEmpty else {
            throw ImportError.emptyFile
        }

        let headers = rawHeaders.enumerated().map { idx, title in
            let cleaned = title.trimmingCharacters(in: .whitespacesAndNewlines)
            return cleaned.isEmpty ? "第 \(idx + 1) 列" : cleaned
        }
        let dataRows = Array(rows.dropFirst())
        guard !dataRows.isEmpty else {
            throw ImportError.emptyFile
        }

        return TabularSourceData(
            format: format,
            suggestedName: suggestedName,
            headers: headers,
            dataRows: dataRows
        )
    }

    static func autoDetectMapping(headers: [String]) -> TabularColumnMapping {
        var mapping = TabularColumnMapping()
        var splitCandidates: [(letterRank: Int, index: Int)] = []

        for (index, rawHeader) in headers.enumerated() {
            let h = normalizeHeader(rawHeader)

            if mapping.stemColumn == nil && isStemHeader(h) {
                mapping.stemColumn = index
            } else if mapping.typeColumn == nil && isTypeHeader(h) {
                mapping.typeColumn = index
            } else if mapping.answerColumn == nil && isAnswerHeader(h) {
                mapping.answerColumn = index
            } else if mapping.scoreColumn == nil && isScoreHeader(h) {
                mapping.scoreColumn = index
            } else if mapping.explanationColumn == nil && isExplanationHeader(h) {
                mapping.explanationColumn = index
            } else if let optionRank = splitOptionHeaderRank(h) {
                splitCandidates.append((optionRank, index))
            } else if mapping.combinedOptionsColumn == nil && isCombinedOptionsHeader(h) {
                mapping.combinedOptionsColumn = index
            }
        }

        if !splitCandidates.isEmpty {
            mapping.splitOptionColumns = splitCandidates
                .sorted(by: { $0.letterRank < $1.letterRank })
                .map(\.index)
        }

        return mapping
    }

    static func parseTabular(
        source: TabularSourceData,
        fieldConfig: ImportFieldConfig,
        mapping: TabularColumnMapping
    ) throws -> ImportParseResult {
        guard fieldConfig.isRequiredSelectionValid else {
            throw ImportError.missingRequiredFieldSelection(fieldConfig.missingRequiredFields)
        }

        var missingCols: [String] = []
        if mapping.stemColumn == nil { missingCols.append("题目") }
        if mapping.typeColumn == nil { missingCols.append("题目类型") }
        if mapping.answerColumn == nil { missingCols.append("答案") }
        if mapping.scoreColumn == nil { missingCols.append("分值") }
        if !missingCols.isEmpty {
            throw ImportError.missingRequiredColumns(missingCols)
        }

        let stemIdx = mapping.stemColumn!
        let typeIdx = mapping.typeColumn!
        let answerIdx = mapping.answerColumn!
        let scoreIdx = mapping.scoreColumn!

        var questions: [Question] = []
        var warnings: [String] = []

        if fieldConfig.includeExplanation && mapping.explanationColumn == nil {
            warnings.append("已勾选「题目解析」，但表格中未匹配到解析列，解析将留空")
        }

        for (offset, row) in source.dataRows.enumerated() {
            let rowNumber = offset + 2 // Excel / CSV 含表头的行号

            let rawStem = cell(row, at: stemIdx).trimmingCharacters(in: .whitespacesAndNewlines)
            let rawType = cell(row, at: typeIdx).trimmingCharacters(in: .whitespacesAndNewlines)
            let rawAnswer = cell(row, at: answerIdx).trimmingCharacters(in: .whitespacesAndNewlines)
            let rawScore = cell(row, at: scoreIdx).trimmingCharacters(in: .whitespacesAndNewlines)

            // 跳过完全空白行
            if rawStem.isEmpty && rawType.isEmpty && rawAnswer.isEmpty && rawScore.isEmpty {
                continue
            }

            if rawStem.isEmpty {
                warnings.append("第 \(rowNumber) 行：题目为空，已跳过")
                continue
            }

            guard let questionType = QuestionType.parse(rawType) else {
                warnings.append("第 \(rowNumber) 行：无法识别题目类型「\(rawType)」，已跳过")
                continue
            }

            if rawAnswer.isEmpty {
                warnings.append("第 \(rowNumber) 行：答案为空，已跳过")
                continue
            }

            guard let score = parseScore(rawScore), score > 0 else {
                warnings.append("第 \(rowNumber) 行：分值「\(rawScore)」无效，已跳过")
                continue
            }

            // 读取选项（仅单选/多选需要）
            var finalStem = rawStem
            var options: [String] = []
            if questionType == .singleChoice || questionType == .multipleChoice {
                if fieldConfig.includeOptionsColumn {
                    if !mapping.splitOptionColumns.isEmpty {
                        options = mapping.splitOptionColumns
                            .map { cell(row, at: $0).trimmingCharacters(in: .whitespacesAndNewlines) }
                            .filter { !$0.isEmpty }
                    } else if let optIdx = mapping.combinedOptionsColumn {
                        options = splitCombinedOptions(cell(row, at: optIdx))
                    }
                }
                // 回退：若选项为空，尝试从题干多行文本中提取 A. / B. / C. / D.
                if options.isEmpty {
                    let extracted = extractInlineOptions(from: rawStem)
                    if !extracted.options.isEmpty {
                        finalStem = extracted.stem
                        options = extracted.options
                    }
                }
                if options.count < 2 {
                    warnings.append("第 \(rowNumber) 行：\(questionType.displayName)选项少于 2 个，已跳过")
                    continue
                }
            }

            // 校验判断题答案
            var normalizedAnswer = rawAnswer
            if questionType == .trueFalse {
                guard let tf = Question.parseTrueFalse(rawAnswer) else {
                    warnings.append("第 \(rowNumber) 行：判断题答案「\(rawAnswer)」无效（应为 正确/错误/对/错/True/False），已跳过")
                    continue
                }
                normalizedAnswer = tf ? "正确" : "错误"
            }

            // 可选：题目解析
            var explanation: String? = nil
            if fieldConfig.includeExplanation, let expIdx = mapping.explanationColumn {
                let rawExp = cell(row, at: expIdx).trimmingCharacters(in: .whitespacesAndNewlines)
                if !rawExp.isEmpty {
                    explanation = rawExp
                }
            }

            let question = Question(
                stem: finalStem,
                type: questionType,
                options: options,
                answer: normalizedAnswer,
                score: score,
                explanation: explanation
            )

            // 校验选择题答案是否有效
            if (questionType == .singleChoice || questionType == .multipleChoice),
               question.normalizedChoiceAnswerLetters.isEmpty {
                warnings.append("第 \(rowNumber) 行：选择题答案「\(rawAnswer)」未能匹配到任何选项，已跳过")
                continue
            }

            questions.append(question)
        }

        guard !questions.isEmpty else {
            throw ImportError.noValidQuestions(warnings)
        }

        return ImportParseResult(
            format: source.format,
            suggestedName: source.suggestedName,
            questions: questions,
            warnings: warnings
        )
    }

    // MARK: - 2. JSON 解析

    static func parseJSON(
        data: Data,
        fileName: String,
        fieldConfig: ImportFieldConfig
    ) throws -> ImportParseResult {
        guard fieldConfig.isRequiredSelectionValid else {
            throw ImportError.missingRequiredFieldSelection(fieldConfig.missingRequiredFields)
        }

        let baseName = (fileName as NSString).deletingPathExtension
        var suggestedName = baseName.isEmpty ? "新建题库" : baseName

        let jsonObj: Any
        do {
            jsonObj = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        } catch {
            throw ImportError.invalidJSON(error.localizedDescription)
        }

        let rawItems: [[String: Any]]
        if let array = jsonObj as? [[String: Any]] {
            rawItems = array
        } else if let dict = jsonObj as? [String: Any] {
            if let nameVal = firstString(in: dict, keys: ["name", "title", "题库名称", "名称", "题库"]), !nameVal.isEmpty {
                suggestedName = nameVal
            }
            if let arr = (dict["questions"] ?? dict["items"] ?? dict["题目列表"] ?? dict["题目"] ?? dict["data"]) as? [[String: Any]] {
                rawItems = arr
            } else {
                throw ImportError.invalidJSON("对象中未找到 questions / 题目列表 数组")
            }
        } else {
            throw ImportError.invalidJSON("根节点应为题目数组 [...] 或包含 questions 字段的对象")
        }

        guard !rawItems.isEmpty else {
            throw ImportError.emptyFile
        }

        var questions: [Question] = []
        var warnings: [String] = []

        for (index, item) in rawItems.enumerated() {
            let itemNumber = index + 1

            let rawStem = firstString(in: item, keys: ["题目", "题干", "问题", "question", "stem", "title", "content"]) ?? ""
            let rawType = firstString(in: item, keys: ["题目类型", "题型", "类型", "type", "questionType", "question_type"]) ?? ""
            let rawAnswer = extractJSONAnswer(from: item) ?? ""
            let rawScore = extractJSONScore(from: item)

            if rawStem.isEmpty {
                warnings.append("第 \(itemNumber) 题：缺少「题目」字段，已跳过")
                continue
            }
            guard let questionType = QuestionType.parse(rawType) else {
                warnings.append("第 \(itemNumber) 题：无法识别题目类型「\(rawType)」，已跳过")
                continue
            }
            if rawAnswer.isEmpty {
                warnings.append("第 \(itemNumber) 题：缺少「答案」字段，已跳过")
                continue
            }
            guard let score = rawScore, score > 0 else {
                warnings.append("第 \(itemNumber) 题：缺少有效「分值」字段，已跳过")
                continue
            }

            var finalStem = rawStem
            var options = extractJSONOptions(from: item)
            if questionType == .singleChoice || questionType == .multipleChoice {
                if options.isEmpty {
                    let extracted = extractInlineOptions(from: rawStem)
                    if !extracted.options.isEmpty {
                        finalStem = extracted.stem
                        options = extracted.options
                    }
                }
                if options.count < 2 {
                    warnings.append("第 \(itemNumber) 题：\(questionType.displayName)选项少于 2 个，已跳过")
                    continue
                }
            }

            var normalizedAnswer = rawAnswer
            if questionType == .trueFalse {
                guard let tf = Question.parseTrueFalse(rawAnswer) else {
                    warnings.append("第 \(itemNumber) 题：判断题答案「\(rawAnswer)」无效，已跳过")
                    continue
                }
                normalizedAnswer = tf ? "正确" : "错误"
            }

            var explanation: String? = nil
            if fieldConfig.includeExplanation {
                let rawExp = firstString(in: item, keys: ["题目解析", "解析", "答案解析", "explanation", "analysis", "note"])
                if let e = rawExp, !e.isEmpty {
                    explanation = e
                }
            }

            let question = Question(
                stem: finalStem,
                type: questionType,
                options: options,
                answer: normalizedAnswer,
                score: score,
                explanation: explanation
            )

            if (questionType == .singleChoice || questionType == .multipleChoice),
               question.normalizedChoiceAnswerLetters.isEmpty {
                warnings.append("第 \(itemNumber) 题：选择题答案「\(rawAnswer)」未匹配到选项，已跳过")
                continue
            }

            questions.append(question)
        }

        guard !questions.isEmpty else {
            throw ImportError.noValidQuestions(warnings)
        }

        return ImportParseResult(
            format: .json,
            suggestedName: suggestedName,
            questions: questions,
            warnings: warnings
        )
    }

    // MARK: - 3. 粘贴文本智能识别（自动判断 JSON 或 CSV）

    static func parsePastedText(
        _ text: String,
        bankName: String,
        fieldConfig: ImportFieldConfig
    ) throws -> ImportParseResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else {
            throw ImportError.emptyFile
        }

        let name = bankName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "粘贴导入题库" : bankName
        if trimmed.hasPrefix("[") || trimmed.hasPrefix("{") {
            return try parseJSON(data: data, fileName: "\(name).json", fieldConfig: fieldConfig)
        } else {
            let source = try readTabularSource(data: data, fileName: "\(name).csv")
            let mapping = autoDetectMapping(headers: source.headers)
            return try parseTabular(source: source, fieldConfig: fieldConfig, mapping: mapping)
        }
    }

    // MARK: - 4. 辅助工具方法

    static func parseScore(_ raw: String) -> Double? {
        let cleaned = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "分", with: "")
            .replacingOccurrences(of: "pts", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "pt", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return Double(cleaned)
    }

    static func splitCombinedOptions(_ raw: String) -> [String] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return [] }

        // 优先按 | 或 换行 或 分号切分
        if trimmed.contains("|") {
            return trimmed.components(separatedBy: "|")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        if trimmed.contains("\n") {
            return trimmed.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        if trimmed.contains("；") || trimmed.contains(";") {
            return trimmed.components(separatedBy: CharacterSet(charactersIn: ";；"))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        return [trimmed]
    }

    /// 当未提供独立选项列时，尝试从多行题干中拆分出 A. / B. / C. / D.
    static func extractInlineOptions(from rawStem: String) -> (stem: String, options: [String]) {
        let lines = rawStem.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard lines.count >= 3 else { return (rawStem, []) }

        var stemLines: [String] = []
        var optionLines: [String] = []
        let pattern = #"^[A-Ha-h][\.\、\)\）\:：\s]\s*.+$"#

        for line in lines {
            if line.range(of: pattern, options: .regularExpression) != nil {
                optionLines.append(line)
            } else if optionLines.isEmpty {
                stemLines.append(line)
            } else {
                optionLines[optionLines.count - 1] += " " + line
            }
        }

        if optionLines.count >= 2 && !stemLines.isEmpty {
            return (stemLines.joined(separator: "\n"), optionLines)
        }
        return (rawStem, [])
    }

    private static func cell(_ row: [String], at index: Int) -> String {
        guard index >= 0 && index < row.count else { return "" }
        return row[index]
    }

    private static func normalizeHeader(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: "-", with: "")
            .replacingOccurrences(of: "*", with: "")
            .replacingOccurrences(of: "（", with: "(")
            .replacingOccurrences(of: "）", with: ")")
    }

    private static func isStemHeader(_ h: String) -> Bool {
        ["题目", "题干", "问题", "题目内容", "试题", "question", "stem", "title", "content", "题目(必填)"].contains(h)
            || (h.contains("题目") && !h.contains("类型") && !h.contains("解析"))
            || h.contains("题干")
    }

    private static func isTypeHeader(_ h: String) -> Bool {
        ["题目类型", "题型", "类型", "type", "questiontype", "题目类型(必填)"].contains(h)
            || h.contains("题型") || h.contains("题目类型")
    }

    private static func isAnswerHeader(_ h: String) -> Bool {
        ["答案", "正确答案", "参考答案", "标准答案", "answer", "correctanswer", "答案(必填)"].contains(h)
            || (h.contains("答案") && !h.contains("解析"))
    }

    private static func isScoreHeader(_ h: String) -> Bool {
        ["分值", "分数", "得分", "满分", "score", "points", "point", "分值(必填)"].contains(h)
            || h.contains("分值") || h.contains("分数")
    }

    private static func isExplanationHeader(_ h: String) -> Bool {
        ["题目解析", "解析", "答案解析", "详解", "说明", "explanation", "analysis", "note", "题目解析(可选)"].contains(h)
            || h.contains("解析")
    }

    private static func isCombinedOptionsHeader(_ h: String) -> Bool {
        ["选项", "备选项", "options", "choices", "选项(选择题)"].contains(h)
            || (h.contains("选项") && splitOptionHeaderRank(h) == nil)
    }

    private static func splitOptionHeaderRank(_ h: String) -> Int? {
        let letters = ["a", "b", "c", "d", "e", "f", "g", "h"]
        for (idx, letter) in letters.enumerated() {
            if h == letter || h == "选项\(letter)" || h == "option\(letter)" || h == "choice\(letter)" {
                return idx
            }
        }
        return nil
    }

    private static func firstString(in dict: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let value = dict[key] {
                if let str = value as? String {
                    let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { return trimmed }
                } else if let num = value as? NSNumber {
                    return num.stringValue
                }
            }
        }
        return nil
    }

    private static func extractJSONAnswer(from dict: [String: Any]) -> String? {
        let keys = ["答案", "正确答案", "参考答案", "标准答案", "answer", "correctAnswer", "correct_answer"]
        for key in keys {
            guard let val = dict[key] else { continue }
            if let str = val as? String {
                let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            } else if let arr = val as? [String] {
                let joined = arr.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .joined(separator: ",")
                if !joined.isEmpty { return joined }
            } else if CFGetTypeID(val as CFTypeRef) == CFBooleanGetTypeID(), let boolVal = val as? Bool {
                return boolVal ? "正确" : "错误"
            } else if let num = val as? NSNumber {
                return num.stringValue
            }
        }
        return nil
    }

    private static func extractJSONScore(from dict: [String: Any]) -> Double? {
        let keys = ["分值", "分数", "score", "points", "point"]
        for key in keys {
            guard let val = dict[key] else { continue }
            if let num = val as? Double {
                return num
            } else if let num = val as? Int {
                return Double(num)
            } else if let num = val as? NSNumber {
                return num.doubleValue
            } else if let str = val as? String, let parsed = parseScore(str) {
                return parsed
            }
        }
        return nil
    }

    private static func extractJSONOptions(from dict: [String: Any]) -> [String] {
        let keys = ["选项", "options", "choices"]
        for key in keys {
            guard let val = dict[key] else { continue }
            if let arr = val as? [String] {
                return arr.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            } else if let str = val as? String {
                return splitCombinedOptions(str)
            } else if let obj = val as? [String: String] {
                return obj.keys.sorted().compactMap { k in
                    let v = obj[k]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    return v.isEmpty ? nil : "\(k). \(v)"
                }
            }
        }

        // 支持扁平的 选项A / optionA 字段
        let letters = ["A", "B", "C", "D", "E", "F", "G", "H"]
        var splitOpts: [String] = []
        for letter in letters {
            if let val = firstString(in: dict, keys: ["选项\(letter)", "option\(letter)", "option_\(letter.lowercased())", letter]) {
                splitOpts.append(val)
            }
        }
        return splitOpts
    }
}
