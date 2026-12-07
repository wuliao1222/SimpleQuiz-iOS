import SwiftUI

/// 导入格式规范说明与一键模板导出页
struct FormatGuideView: View {
    @State private var includeExplanation = true
    @State private var shareFileItem: ShareFileItem?

    var body: some View {
        List {
            Section("一键导出标准模板") {
                Toggle("模板包含「题目解析」列", isOn: $includeExplanation)

                Button {
                    exportTemplate(.xlsx)
                } label: {
                    Label("导出 Excel 模板 (.xlsx)", systemImage: "tablecells")
                }

                Button {
                    exportTemplate(.csv)
                } label: {
                    Label("导出 CSV 模板 (.csv)", systemImage: "doc.plaintext")
                }

                Button {
                    exportTemplate(.json)
                } label: {
                    Label("导出 JSON 模板 (.json)", systemImage: "curlybraces")
                }
            }

            Section("字段规范") {
                fieldSpecRow(name: "题目", tag: "必选", desc: "题干内容，支持换行。")
                fieldSpecRow(name: "题目类型", tag: "必选", desc: "填写：单选题 / 多选题 / 判断题 / 简答题（也兼容 单选/多选/判断/简答 及英文）。")
                fieldSpecRow(name: "答案", tag: "必选", desc: "单选填字母（如 A）；多选填多字母（如 ABC 或 A,B,C）；判断填 正确/错误（或 对/错/True/False）；简答填参考答案文本。")
                fieldSpecRow(name: "分值", tag: "必选", desc: "大于 0 的数字，如 2 或 2.5。")
                fieldSpecRow(name: "选项", tag: "选择题", desc: "支持单列用 | 分隔（如 A. 苹果|B. 香蕉|C. 橙子），也支持拆分为「选项A」「选项B」「选项C」「选项D」多列；若省略则自动尝试从题干提取。")
                fieldSpecRow(name: "题目解析", tag: "可选", desc: "导入时可按需勾选是否导入解析。")
            }

            Section("JSON 示例片段") {
                Text(sampleJSONPreview)
                    .font(.system(.caption2, design: .monospaced))
                    .foregroundColor(.secondary)
                    .textSelection(.enabled)
            }
        }
        .navigationTitle("导入格式说明")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $shareFileItem) { item in
            ShareSheet(items: [item.url])
        }
    }

    private func fieldSpecRow(name: String, tag: String, desc: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(name)
                    .font(.subheadline.weight(.semibold))
                Text(tag)
                    .font(.caption2.weight(.medium))
                    .foregroundColor(tag == "必选" ? .accentColor : .secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background((tag == "必选" ? Color.accentColor : Color.secondary).opacity(0.12))
                    .clipShape(Capsule())
            }
            Text(desc)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .padding(.vertical, 2)
    }

    private func exportTemplate(_ format: ImportFileFormat) {
        let generated = TemplateGenerator.generateTemplateData(format: format, includeExplanation: includeExplanation)
        if let url = TemplateGenerator.writeTemporaryFile(fileName: generated.fileName, data: generated.data) {
            shareFileItem = ShareFileItem(url: url)
        }
    }

    private var sampleJSONPreview: String {
        """
        {
          "题库名称": "示例题库",
          "题目列表": [
            {
              "题目": "HTTPS 默认端口是多少？",
              "题目类型": "单选题",
              "选项": ["A. 80", "B. 443", "C. 8080"],
              "答案": "B",
              "分值": 2,
              "题目解析": "HTTPS 默认使用 443 端口。"
            }
          ]
        }
        """
    }
}
