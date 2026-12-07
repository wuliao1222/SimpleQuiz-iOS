import Foundation

/// 标准模板生成、题库导出与内置示例题库
enum TemplateGenerator {

    /// 生成表格行（用于模板导出或现有题库导出）
    static func tableRows(for questions: [Question], includeExplanation: Bool) -> [[String]] {
        var headers = ["题目", "题目类型", "选项", "答案", "分值"]
        if includeExplanation {
            headers.append("题目解析")
        }

        var rows: [[String]] = [headers]
        for q in questions {
            let optionsCell: String
            if q.type == .singleChoice || q.type == .multipleChoice {
                optionsCell = q.options.enumerated().map { idx, text in
                    let letter = Question.optionLetter(at: idx)
                    let clean = Question.cleanedOptionText(text, letter: letter)
                    return "\(letter). \(clean)"
                }.joined(separator: "|")
            } else {
                optionsCell = ""
            }

            var row = [
                q.stem,
                q.type.displayName,
                optionsCell,
                q.displayAnswer,
                q.formattedScore
            ]
            if includeExplanation {
                row.append(q.explanation ?? "")
            }
            rows.append(row)
        }
        return rows
    }

    static func generateTemplateData(format: ImportFileFormat, includeExplanation: Bool) -> (fileName: String, data: Data) {
        let sample = sampleComputerBank().questions
        switch format {
        case .xlsx:
            let rows = tableRows(for: sample, includeExplanation: includeExplanation)
            return ("简题导入模板.xlsx", XLSXParser.generateXLSX(sheetName: "题库模板", rows: rows))
        case .csv:
            let rows = tableRows(for: sample, includeExplanation: includeExplanation)
            return ("简题导入模板.csv", CSVParser.generateCSV(rows: rows))
        case .json:
            let data = exportBankToJSON(
                name: "简题示例题库",
                questions: sample,
                includeExplanation: includeExplanation
            )
            return ("简题导入模板.json", data)
        }
    }

    static func exportBank(_ bank: QuestionBank, format: ImportFileFormat) -> (fileName: String, data: Data) {
        let safeName = bank.name
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        let includeExp = bank.hasExplanation || bank.questions.contains(where: { $0.explanation != nil })

        switch format {
        case .xlsx:
            let rows = tableRows(for: bank.questions, includeExplanation: includeExp)
            return ("\(safeName).xlsx", XLSXParser.generateXLSX(sheetName: String(safeName.prefix(28)), rows: rows))
        case .csv:
            let rows = tableRows(for: bank.questions, includeExplanation: includeExp)
            return ("\(safeName).csv", CSVParser.generateCSV(rows: rows))
        case .json:
            let data = exportBankToJSON(name: bank.name, questions: bank.questions, includeExplanation: includeExp)
            return ("\(safeName).json", data)
        }
    }

    private static func exportBankToJSON(name: String, questions: [Question], includeExplanation: Bool) -> Data {
        let questionDicts: [[String: Any]] = questions.map { q in
            var dict: [String: Any] = [
                "题目": q.stem,
                "题目类型": q.type.displayName,
                "答案": q.displayAnswer,
                "分值": q.score
            ]
            if q.type == .singleChoice || q.type == .multipleChoice {
                dict["选项"] = q.options.enumerated().map { idx, text in
                    let letter = Question.optionLetter(at: idx)
                    let clean = Question.cleanedOptionText(text, letter: letter)
                    return "\(letter). \(clean)"
                }
            }
            if includeExplanation {
                dict["题目解析"] = q.explanation ?? ""
            }
            return dict
        }

        let root: [String: Any] = [
            "题库名称": name,
            "题目列表": questionDicts
        ]

        let data = try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        return data ?? Data()
    }

    static func writeTemporaryFile(fileName: String, data: Data) -> URL? {
        let dir = FileManager.default.temporaryDirectory
        let url = dir.appendingPathComponent(fileName)
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }

    // MARK: - 内置示例题库（两个完全隔离的题库，方便开箱体验）

    static func sampleComputerBank() -> QuestionBank {
        QuestionBank(
            name: "计算机基础示例",
            hasExplanation: true,
            questions: [
                Question(
                    stem: "HTTPS 协议默认使用的传输层端口号是多少？",
                    type: .singleChoice,
                    options: ["A. 21", "B. 80", "C. 443", "D. 8080"],
                    answer: "C",
                    score: 2,
                    explanation: "HTTP 默认使用 80 端口，HTTPS 基于 TLS/SSL 加密传输，默认使用 443 端口。"
                ),
                Question(
                    stem: "以下哪些属于面向对象编程（OOP）的三大基本特征？",
                    type: .multipleChoice,
                    options: ["A. 封装", "B. 继承", "C. 多态", "D. 递归"],
                    answer: "ABC",
                    score: 3,
                    explanation: "面向对象编程的三大基本特征是封装、继承和多态；递归是一种算法/函数调用技巧。"
                ),
                Question(
                    stem: "TCP 是一种面向连接、提供可靠字节流传输的传输层协议。",
                    type: .trueFalse,
                    options: [],
                    answer: "正确",
                    score: 1,
                    explanation: "TCP 通过三次握手建立连接，并借助序列号、确认应答、重传和拥塞控制保证可靠性。"
                ),
                Question(
                    stem: "请简述进程（Process）与线程（Thread）的主要区别。",
                    type: .shortAnswer,
                    options: [],
                    answer: "进程是操作系统进行资源分配的基本单位，拥有独立的地址空间；线程是 CPU 调度的基本单位，同一进程内的多个线程共享该进程的内存和资源，线程切换开销更小。",
                    score: 5,
                    explanation: "核心得分点：1) 进程是资源分配基本单位，地址空间独立；2) 线程是调度执行基本单位，共享所属进程资源；3) 线程创建与上下文切换开销远小于进程。"
                )
            ]
        )
    }

    static func sampleGeneralKnowledgeBank() -> QuestionBank {
        QuestionBank(
            name: "通识常识示例",
            hasExplanation: true,
            questions: [
                Question(
                    stem: "太阳系中体积最大的行星是哪一颗？",
                    type: .singleChoice,
                    options: ["A. 土星", "B. 木星", "C. 天王星", "D. 海王星"],
                    answer: "B",
                    score: 2,
                    explanation: "木星是太阳系中体积和质量都最大的气态巨行星。"
                ),
                Question(
                    stem: "下列哪些城市属于中国四大古都？",
                    type: .multipleChoice,
                    options: ["A. 西安", "B. 洛阳", "C. 南京", "D. 深圳"],
                    answer: "ABC",
                    score: 3,
                    explanation: "中国传统四大古都指西安、洛阳、南京和北京。"
                ),
                Question(
                    stem: "声音在真空中可以以每秒 340 米的速度传播。",
                    type: .trueFalse,
                    options: [],
                    answer: "错误",
                    score: 1,
                    explanation: "声音属于机械波，传播需要介质，在真空中无法传播。"
                ),
                Question(
                    stem: "简述温室效应加剧对地球生态系统的主要影响。",
                    type: .shortAnswer,
                    options: [],
                    answer: "温室效应加剧会导致全球平均气温上升、极地冰川融化与海平面上升、极端天气事件（热浪、干旱、暴雨）频发，并威胁生物多样性与农业生产。",
                    score: 5,
                    explanation: "回答涵盖全球变暖、海平面上升、极端气候、生态与农业影响等要点即可得分。"
                )
            ]
        )
    }
}
