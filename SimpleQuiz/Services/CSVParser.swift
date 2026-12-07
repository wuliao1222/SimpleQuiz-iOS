import Foundation

/// RFC 4180 CSV 解析与导出工具（支持 UTF-8 / UTF-8 BOM / 中文 Windows GB18030 自动识别）
enum CSVParser {
    static func decodeString(from data: Data) -> String? {
        // 1. UTF-8（含 BOM 兼容）
        if var utf8 = String(data: data, encoding: .utf8) {
            if utf8.hasPrefix("\u{FEFF}") {
                utf8.removeFirst()
            }
            return utf8
        }

        // 2. 中文 Excel 常见编码 GB18030 / GBK
        let gb18030CF = CFStringEncodings.GB_18030_2000.rawValue
        let gb18030NS = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(gb18030CF))
        let gbEncoding = String.Encoding(rawValue: gb18030NS)
        if let gb = String(data: data, encoding: gbEncoding) {
            return gb
        }

        // 3. UTF-16 / Latin1 回退
        if let utf16 = String(data: data, encoding: .utf16) {
            return utf16
        }
        return String(data: data, encoding: .isoLatin1)
    }

    static func parseRows(from data: Data) -> [[String]] {
        guard let text = decodeString(from: data) else { return [] }
        return parseRows(from: text)
    }

    static func parseRows(from text: String) -> [[String]] {
        var cleaned = text
        if cleaned.hasPrefix("\u{FEFF}") {
            cleaned.removeFirst()
        }

        var rows: [[String]] = []
        var currentRow: [String] = []
        var currentField = ""
        var inQuotes = false

        let chars = Array(cleaned)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if inQuotes {
                if ch == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" {
                        currentField.append("\"")
                        i += 2
                        continue
                    } else {
                        inQuotes = false
                    }
                } else {
                    currentField.append(ch)
                }
            } else {
                switch ch {
                case "\"":
                    if currentField.isEmpty {
                        inQuotes = true
                    } else {
                        currentField.append(ch)
                    }
                case ",":
                    currentRow.append(currentField)
                    currentField = ""
                case "\r":
                    currentRow.append(currentField)
                    currentField = ""
                    if currentRow.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                        rows.append(currentRow)
                    }
                    currentRow = []
                    if i + 1 < chars.count && chars[i + 1] == "\n" {
                        i += 1
                    }
                case "\n":
                    currentRow.append(currentField)
                    currentField = ""
                    if currentRow.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                        rows.append(currentRow)
                    }
                    currentRow = []
                default:
                    currentField.append(ch)
                }
            }
            i += 1
        }

        // 处理最后一行
        if !currentField.isEmpty || !currentRow.isEmpty {
            currentRow.append(currentField)
            if currentRow.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) {
                rows.append(currentRow)
            }
        }

        return rows
    }

    /// 导出带 UTF-8 BOM 的标准 CSV（Excel 打开中文不乱码）
    static func generateCSV(rows: [[String]], includeUTF8BOM: Bool = true) -> Data {
        let content = rows.map { row in
            row.map { escapeField($0) }.joined(separator: ",")
        }.joined(separator: "\r\n")

        var data = Data()
        if includeUTF8BOM {
            data.append(contentsOf: [0xEF, 0xBB, 0xBF])
        }
        data.append(Data(content.utf8))
        return data
    }

    private static func escapeField(_ field: String) -> String {
        let needsQuotes = field.contains(",") || field.contains("\"") || field.contains("\n") || field.contains("\r")
        guard needsQuotes else { return field }
        let escaped = field.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }
}
