import Foundation

/// 零第三方依赖的 Excel (.xlsx) 原生解析与生成工具
enum XLSXParser {
    enum XLSXError: LocalizedError {
        case worksheetNotFound
        case xmlParseFailed

        var errorDescription: String? {
            switch self {
            case .worksheetNotFound:
                return "未在 Excel 文件中找到有效的工作表"
            case .xmlParseFailed:
                return "解析 Excel XML 内容失败"
            }
        }
    }

    /// 读取 .xlsx 第一个工作表的二维表格数据
    static func parseRows(from data: Data) throws -> [[String]] {
        let entries = try MinimalZipArchive.extractEntries(from: data)

        // 大小写不敏感索引
        let lowerMap: [String: Data] = Dictionary(
            entries.map { ($0.key.lowercased(), $0.value) },
            uniquingKeysWith: { first, _ in first }
        )

        // 1. 解析共享字符串表 xl/sharedStrings.xml（若存在）
        var sharedStrings: [String] = []
        if let ssData = lowerMap["xl/sharedstrings.xml"] {
            let ssDelegate = SharedStringsXMLDelegate()
            let parser = XMLParser(data: ssData)
            parser.delegate = ssDelegate
            if parser.parse() {
                sharedStrings = ssDelegate.strings
            }
        }

        // 2. 查找第一个工作表路径
        let sheetPath = resolveFirstWorksheetPath(lowerMap: lowerMap)
        guard let sheetData = lowerMap[sheetPath.lowercased()]
                ?? lowerMap["xl/worksheets/sheet1.xml"]
                ?? lowerMap.first(where: { $0.key.hasPrefix("xl/worksheets/sheet") && $0.key.hasSuffix(".xml") })?.value else {
            throw XLSXError.worksheetNotFound
        }

        // 3. 解析工作表 XML
        let sheetDelegate = WorksheetXMLDelegate(sharedStrings: sharedStrings)
        let sheetParser = XMLParser(data: sheetData)
        sheetParser.delegate = sheetDelegate
        guard sheetParser.parse() else {
            throw XLSXError.xmlParseFailed
        }

        return sheetDelegate.rows
    }

    /// 生成标准 .xlsx 文件（兼容 Microsoft Excel、Apple Numbers、WPS Office）
    static func generateXLSX(sheetName: String = "题库模板", rows: [[String]]) -> Data {
        let safeSheetName = xmlEscape(sheetName)

        let contentTypes = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
          <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
          <Default Extension="xml" ContentType="application/xml"/>
          <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
          <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
        </Types>
        """

        let rootRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>
        </Relationships>
        """

        let workbook = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
          <sheets>
            <sheet name="\(safeSheetName)" sheetId="1" r:id="rId1"/>
          </sheets>
        </workbook>
        """

        let workbookRels = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
          <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
        </Relationships>
        """

        var sheetBody = """
        <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
        <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
          <sheetData>
        """

        for (rowIndex, row) in rows.enumerated() {
            let excelRow = rowIndex + 1
            sheetBody += "    <row r=\"\(excelRow)\">\n"
            for (colIndex, cellValue) in row.enumerated() {
                let colLetter = columnLetters(for: colIndex)
                let cellRef = "\(colLetter)\(excelRow)"
                if rowIndex > 0, let num = Double(cellValue.trimmingCharacters(in: .whitespaces)),
                   !cellValue.trimmingCharacters(in: .whitespaces).isEmpty,
                   !cellValue.hasPrefix("0") || cellValue == "0" || cellValue.hasPrefix("0.") {
                    let formattedNum = num.truncatingRemainder(dividingBy: 1) == 0 ? "\(Int(num))" : "\(num)"
                    sheetBody += "      <c r=\"\(cellRef)\" t=\"n\"><v>\(formattedNum)</v></c>\n"
                } else {
                    let escaped = xmlEscape(cellValue)
                    sheetBody += "      <c r=\"\(cellRef)\" t=\"inlineStr\"><is><t xml:space=\"preserve\">\(escaped)</t></is></c>\n"
                }
            }
            sheetBody += "    </row>\n"
        }

        sheetBody += """
          </sheetData>
        </worksheet>
        """

        let entries: [(path: String, data: Data)] = [
            ("[Content_Types].xml", Data(contentTypes.utf8)),
            ("_rels/.rels", Data(rootRels.utf8)),
            ("xl/workbook.xml", Data(workbook.utf8)),
            ("xl/_rels/workbook.xml.rels", Data(workbookRels.utf8)),
            ("xl/worksheets/sheet1.xml", Data(sheetBody.utf8))
        ]
        return MinimalZipArchive.createArchive(entries: entries)
    }

    // MARK: - Helpers

    private static func resolveFirstWorksheetPath(lowerMap: [String: Data]) -> String {
        guard let wbData = lowerMap["xl/workbook.xml"],
              let relsData = lowerMap["xl/_rels/workbook.xml.rels"] else {
            return "xl/worksheets/sheet1.xml"
        }

        let wbDelegate = WorkbookXMLDelegate()
        let wbParser = XMLParser(data: wbData)
        wbParser.delegate = wbDelegate
        _ = wbParser.parse()

        let relsDelegate = WorkbookRelsXMLDelegate()
        let relsParser = XMLParser(data: relsData)
        relsParser.delegate = relsDelegate
        _ = relsParser.parse()

        if let rId = wbDelegate.firstSheetRelID, let target = relsDelegate.targets[rId] {
            let cleaned = target.hasPrefix("/") ? String(target.dropFirst()) : target
            if cleaned.lowercased().hasPrefix("xl/") {
                return cleaned
            }
            return "xl/\(cleaned)"
        }
        return "xl/worksheets/sheet1.xml"
    }

    static func columnIndex(fromCellReference ref: String) -> Int? {
        var result = 0
        var hasLetters = false
        for scalar in ref.uppercased().unicodeScalars {
            if scalar.value >= 65 && scalar.value <= 90 {
                hasLetters = true
                result = result * 26 + Int(scalar.value - 64)
            } else {
                break
            }
        }
        return hasLetters ? (result - 1) : nil
    }

    static func columnLetters(for index: Int) -> String {
        var n = index + 1
        var letters = ""
        while n > 0 {
            let rem = (n - 1) % 26
            letters = String(UnicodeScalar(65 + rem)!) + letters
            n = (n - 1) / 26
        }
        return letters
    }

    private static func xmlEscape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }
}

// MARK: - XML Delegates

private final class SharedStringsXMLDelegate: NSObject, XMLParserDelegate {
    var strings: [String] = []
    private var inSI = false
    private var inT = false
    private var currentSI = ""

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let local = stripNamespace(elementName)
        if local == "si" {
            inSI = true
            currentSI = ""
        } else if inSI && local == "t" {
            inT = true
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inSI && inT {
            currentSI += string
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let local = stripNamespace(elementName)
        if local == "t" {
            inT = false
        } else if local == "si" {
            strings.append(currentSI)
            inSI = false
            currentSI = ""
        }
    }
}

private final class WorkbookXMLDelegate: NSObject, XMLParserDelegate {
    var firstSheetRelID: String?

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if firstSheetRelID == nil && stripNamespace(elementName) == "sheet" {
            firstSheetRelID = attributeDict["r:id"] ?? attributeDict["id"]
        }
    }
}

private final class WorkbookRelsXMLDelegate: NSObject, XMLParserDelegate {
    var targets: [String: String] = [:]

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        if stripNamespace(elementName) == "Relationship",
           let id = attributeDict["Id"],
           let target = attributeDict["Target"] {
            targets[id] = target
        }
    }
}

private final class WorksheetXMLDelegate: NSObject, XMLParserDelegate {
    let sharedStrings: [String]
    var rows: [[String]] = []

    private var currentRowCells: [Int: String] = [:]
    private var nextFallbackColIndex = 0
    private var currentCellColIndex: Int?
    private var currentCellType: String = ""
    private var inValue = false
    private var inInlineString = false
    private var inInlineText = false
    private var currentBuffer = ""

    init(sharedStrings: [String]) {
        self.sharedStrings = sharedStrings
    }

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
        let local = stripNamespace(elementName)
        switch local {
        case "row":
            currentRowCells = [:]
            nextFallbackColIndex = 0
        case "c":
            if let ref = attributeDict["r"], let idx = XLSXParser.columnIndex(fromCellReference: ref) {
                currentCellColIndex = idx
                nextFallbackColIndex = idx + 1
            } else {
                currentCellColIndex = nextFallbackColIndex
                nextFallbackColIndex += 1
            }
            currentCellType = attributeDict["t"] ?? ""
            currentBuffer = ""
            inValue = false
            inInlineString = false
            inInlineText = false
        case "v":
            inValue = true
            currentBuffer = ""
        case "is":
            inInlineString = true
            currentBuffer = ""
        case "t":
            if inInlineString {
                inInlineText = true
            }
        default:
            break
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if inValue || (inInlineString && inInlineText) {
            currentBuffer += string
        }
    }

    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
        let local = stripNamespace(elementName)
        switch local {
        case "t":
            inInlineText = false
        case "v":
            inValue = false
        case "is":
            inInlineString = false
        case "c":
            if let colIdx = currentCellColIndex {
                let resolved: String
                switch currentCellType {
                case "s":
                    if let ssIndex = Int(currentBuffer.trimmingCharacters(in: .whitespacesAndNewlines)),
                       ssIndex >= 0 && ssIndex < sharedStrings.count {
                        resolved = sharedStrings[ssIndex]
                    } else {
                        resolved = ""
                    }
                case "b":
                    resolved = currentBuffer.trimmingCharacters(in: .whitespacesAndNewlines) == "1" ? "TRUE" : "FALSE"
                case "inlineStr", "str":
                    resolved = currentBuffer
                default:
                    resolved = normalizeExcelNumber(currentBuffer)
                }
                currentRowCells[colIdx] = resolved
            }
            currentCellColIndex = nil
            currentBuffer = ""
        case "row":
            if let maxCol = currentRowCells.keys.max() {
                var row = Array(repeating: "", count: maxCol + 1)
                for (idx, val) in currentRowCells {
                    row[idx] = val
                }
                // 跳过整行全空的空行
                if row.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                    rows.append(row)
                }
            }
        default:
            break
        }
    }

    private func normalizeExcelNumber(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let num = Double(trimmed) else { return raw }
        if abs(num.truncatingRemainder(dividingBy: 1)) < 1e-9 && abs(num) < 1e15 {
            return String(Int64(num.rounded()))
        }
        return trimmed
    }
}

private func stripNamespace(_ elementName: String) -> String {
    if let colon = elementName.lastIndex(of: ":") {
        return String(elementName[elementName.index(after: colon)...])
    }
    return elementName
}
