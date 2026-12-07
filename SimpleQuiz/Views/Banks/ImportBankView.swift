import SwiftUI
import UniformTypeIdentifiers

/// 题库导入页面：支持参数勾选校验（必选：题目/题目类型/答案/分值；可选：题目解析）、Excel(.xlsx)/CSV/JSON 文件与粘贴导入
struct ImportBankView: View {
    @EnvironmentObject private var storage: BankStorageManager
    @Environment(\.dismiss) private var dismiss

    enum SourceTab: String, CaseIterable, Identifiable {
        case file = "本地文件"
        case paste = "粘贴文本"
        var id: String { rawValue }
    }

    @State private var bankName: String = ""
    @State private var fieldConfig = ImportFieldConfig()
    @State private var sourceTab: SourceTab = .file
    @State private var enableModeExclusive: Bool = false

    // 文件导入状态
    @State private var showFileImporter = false
    @State private var selectedFileName: String?
    @State private var rawFileData: Data?
    @State private var tabularSource: TabularSourceData?
    @State private var columnMapping = TabularColumnMapping()

    // 粘贴文本状态
    @State private var pastedText: String = ""

    // 解析结果与提示
    @State private var parseResult: ImportParseResult?
    @State private var errorMessage: String?
    @State private var showColumnMapper = false
    @State private var showAllWarnings = false
    @State private var shareFileItem: ShareFileItem?

    var body: some View {
        NavigationStack {
            Form {
                // 1. 题库名称与启用方式
                Section {
                    TextField("输入题库名称（选文件后自动填入）", text: $bankName)
                    Toggle("导入后仅启用此题库（隔离切换）", isOn: $enableModeExclusive)
                } header: {
                    Text("题库信息")
                } footer: {
                    Text("每个题库独立隔离保存。关闭上方开关时，新题库会加入当前启用列表，支持多题库同时刷题。")
                }

                // 2. 参数勾选（严格落实：必定[题目、题目类型、答案、分值] + 可选[题目解析]）
                Section {
                    parameterCheckRow(
                        title: "题目",
                        subtitle: "题干内容",
                        isRequired: true,
                        isChecked: $fieldConfig.includeStem
                    )
                    parameterCheckRow(
                        title: "题目类型",
                        subtitle: "单选 / 多选 / 判断 / 简答",
                        isRequired: true,
                        isChecked: $fieldConfig.includeType
                    )
                    parameterCheckRow(
                        title: "答案",
                        subtitle: "标准答案或简答参考答案",
                        isRequired: true,
                        isChecked: $fieldConfig.includeAnswer
                    )
                    parameterCheckRow(
                        title: "分值",
                        subtitle: "单题分值（支持小数）",
                        isRequired: true,
                        isChecked: $fieldConfig.includeScore
                    )

                    parameterCheckRow(
                        title: "题目解析",
                        subtitle: "答后显示的详细解析说明",
                        isRequired: false,
                        isChecked: $fieldConfig.includeExplanation
                    )

                    parameterCheckRow(
                        title: "独立选项列",
                        subtitle: "选择题选项位于「选项」或「选项A~D」列",
                        isRequired: false,
                        isChecked: $fieldConfig.includeOptionsColumn
                    )

                    if !fieldConfig.isRequiredSelectionValid {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundColor(.red)
                                .font(.subheadline)
                            Text("缺少必选参数：\(fieldConfig.missingRequiredFields.joined(separator: "、"))。请确保题库包含并勾选全部必选参数。")
                                .font(.caption)
                                .foregroundColor(.red)
                        }
                        .padding(.vertical, 2)
                    }
                } header: {
                    Text("勾选题目包含的参数")
                } footer: {
                    Text("必选参数（题目、题目类型、答案、分值）必须全部勾选；「题目解析」可按需勾选，取消勾选时将不导入解析。")
                }

                // 3. 导入来源
                Section {
                    Picker("导入方式", selection: $sourceTab) {
                        ForEach(SourceTab.allCases) { tab in
                            Text(tab.rawValue).tag(tab)
                        }
                    }
                    .pickerStyle(.segmented)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 4, leading: 0, bottom: 4, trailing: 0))

                    if sourceTab == .file {
                        Button {
                            showFileImporter = true
                        } label: {
                            HStack {
                                Image(systemName: "doc.badge.plus")
                                    .foregroundColor(.accentColor)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(selectedFileName ?? "选择 Excel (.xlsx) / CSV / JSON 文件")
                                        .foregroundColor(.primary)
                                        .lineLimit(1)
                                    Text("支持从「文件」App 或 iCloud 云盘导入")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                Text(selectedFileName == nil ? "选择" : "更换")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundColor(.accentColor)
                            }
                        }

                        Menu {
                            Button("导出 Excel 模板 (.xlsx)") { exportTemplate(.xlsx) }
                            Button("导出 CSV 模板 (.csv)") { exportTemplate(.csv) }
                            Button("导出 JSON 模板 (.json)") { exportTemplate(.json) }
                        } label: {
                            Label("导出标准导入模板（按当前勾选参数生成）", systemImage: "square.and.arrow.up")
                                .font(.subheadline)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("粘贴 CSV（含表头）或 JSON 内容：")
                                .font(.caption)
                                .foregroundColor(.secondary)
                            TextEditor(text: $pastedText)
                                .frame(minHeight: 130)
                                .font(.system(.caption, design: .monospaced))
                                .padding(6)
                                .background(Color(.tertiarySystemGroupedBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                            HStack {
                                Button("从剪贴板粘贴") {
                                    if let clip = UIPasteboard.general.string {
                                        pastedText = clip
                                        reparseCurrentSource()
                                    }
                                }
                                .font(.subheadline)
                                Spacer()
                                Button("解析预览") {
                                    reparseCurrentSource()
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                                .disabled(pastedText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !fieldConfig.isRequiredSelectionValid)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    Text("导入来源")
                }

                // 4. 表格列映射（仅当选择 .xlsx / .csv 时显示，支持自定义表头）
                if let source = tabularSource {
                    Section {
                        DisclosureGroup(isExpanded: $showColumnMapper) {
                            columnPicker(title: "题目 *", selection: $columnMapping.stemColumn, headers: source.headers)
                            columnPicker(title: "题目类型 *", selection: $columnMapping.typeColumn, headers: source.headers)
                            columnPicker(title: "答案 *", selection: $columnMapping.answerColumn, headers: source.headers)
                            columnPicker(title: "分值 *", selection: $columnMapping.scoreColumn, headers: source.headers)

                            if fieldConfig.includeExplanation {
                                columnPicker(title: "题目解析（可选）", selection: $columnMapping.explanationColumn, headers: source.headers)
                            }

                            if fieldConfig.includeOptionsColumn {
                                if !columnMapping.splitOptionColumns.isEmpty {
                                    HStack {
                                        Text("分列选项")
                                        Spacer()
                                        Text(columnMapping.splitOptionColumns.map { source.headers[$0] }.joined(separator: " / "))
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                    }
                                } else {
                                    columnPicker(title: "选项列（单列分隔）", selection: $columnMapping.combinedOptionsColumn, headers: source.headers)
                                }
                            }
                        } label: {
                            HStack {
                                Label("列映射配置", systemImage: "tablecells")
                                Spacer()
                                Text("已识别 \(source.headers.count) 列")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    } header: {
                        Text("表头匹配")
                    }
                }

                // 5. 错误提示
                if let errorMessage {
                    Section {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.red)
                            Text(errorMessage)
                                .font(.subheadline)
                                .foregroundColor(.red)
                        }
                    }
                }

                // 6. 解析预览
                if let result = parseResult {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.green)
                                Text("成功识别 \(result.questions.count) 道题目")
                                    .font(.headline)
                                Spacer()
                                Text("共 \(Question.formatScore(result.questions.reduce(0) { $0 + $1.score })) 分")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundColor(.secondary)
                            }

                            let summary = QuestionType.allCases.compactMap { t -> String? in
                                let c = result.questions.filter { $0.type == t }.count
                                return c > 0 ? "\(t.shortName) \(c)" : nil
                            }.joined(separator: " · ")

                            Text("\(result.format.rawValue)  ·  \(summary)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 2)

                        if !result.warnings.isEmpty {
                            DisclosureGroup(isExpanded: $showAllWarnings) {
                                ForEach(Array(result.warnings.enumerated()), id: \.offset) { _, warn in
                                    Text("• \(warn)")
                                        .font(.caption)
                                        .foregroundColor(.orange)
                                }
                            } label: {
                                Label("有 \(result.warnings.count) 条提示 / 跳过行", systemImage: "exclamationmark.triangle")
                                    .font(.subheadline)
                                    .foregroundColor(.orange)
                            }
                        }

                        ForEach(result.questions.prefix(5)) { q in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 6) {
                                    QuestionTypeBadge(type: q.type)
                                    ScoreBadge(score: q.score)
                                    Spacer()
                                    if q.explanation != nil {
                                        Text("含解析")
                                            .font(.caption2)
                                            .foregroundColor(.accentColor)
                                    }
                                }
                                Text(q.stem)
                                    .font(.subheadline)
                                    .lineLimit(2)
                                Text("答案：\(q.displayAnswer)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                            }
                            .padding(.vertical, 3)
                        }

                        if result.questions.count > 5 {
                            Text("仅预览前 5 题，导入后可在题库详情查看全部 \(result.questions.count) 题。")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                    } header: {
                        Text("导入预览")
                    }
                }
            }
            .navigationTitle("导入题库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确认导入") {
                        commitImport()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canCommitImport)
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: UTType.simpleQuizImportTypes,
                allowsMultipleSelection: false
            ) { result in
                handleFileSelection(result)
            }
            .sheet(item: $shareFileItem) { item in
                ShareSheet(items: [item.url])
            }
            .onChange(of: fieldConfig) { _ in
                reparseCurrentSource()
            }
            .onChange(of: columnMapping) { _ in
                if tabularSource != nil {
                    reparseCurrentSource()
                }
            }
        }
    }

    private var canCommitImport: Bool {
        fieldConfig.isRequiredSelectionValid && (parseResult?.questions.isEmpty == false)
    }

    // MARK: - Subviews

    private func parameterCheckRow(
        title: String,
        subtitle: String,
        isRequired: Bool,
        isChecked: Binding<Bool>
    ) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.15)) {
                isChecked.wrappedValue.toggle()
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: isChecked.wrappedValue ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundColor(
                        isChecked.wrappedValue
                            ? (isRequired ? .accentColor : .green)
                            : (isRequired ? .red : .secondary)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.body)
                            .foregroundColor(.primary)
                        Text(isRequired ? "必选" : "可选")
                            .font(.caption2.weight(.medium))
                            .foregroundColor(isRequired ? .accentColor : .secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                (isRequired ? Color.accentColor : Color.secondary).opacity(0.12)
                            )
                            .clipShape(Capsule())
                    }
                    Text(subtitle)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func columnPicker(title: String, selection: Binding<Int?>, headers: [String]) -> some View {
        Picker(title, selection: selection) {
            Text("未匹配").tag(Optional<Int>.none)
            ForEach(Array(headers.enumerated()), id: \.offset) { idx, header in
                Text("列 \(XLSXParser.columnLetters(for: idx))：\(header)").tag(Optional(idx))
            }
        }
    }

    // MARK: - 文件处理与解析

    private func handleFileSelection(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            errorMessage = "打开文件失败：\(error.localizedDescription)"
        case .success(let urls):
            guard let url = urls.first else { return }
            let didStart = url.startAccessingSecurityScopedResource()
            defer {
                if didStart { url.stopAccessingSecurityScopedResource() }
            }

            do {
                let data = try Data(contentsOf: url)
                let fileName = url.lastPathComponent
                selectedFileName = fileName
                rawFileData = data

                let ext = url.pathExtension.lowercased()
                if ext == "json" {
                    tabularSource = nil
                    showColumnMapper = false
                } else {
                    let source = try QuestionBankImporter.readTabularSource(data: data, fileName: fileName)
                    tabularSource = source
                    columnMapping = QuestionBankImporter.autoDetectMapping(headers: source.headers)
                    if bankName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        bankName = source.suggestedName
                    }
                }
                reparseCurrentSource()
            } catch {
                tabularSource = nil
                parseResult = nil
                errorMessage = error.localizedDescription
            }
        }
    }

    private func reparseCurrentSource() {
        errorMessage = nil

        guard fieldConfig.isRequiredSelectionValid else {
            parseResult = nil
            return
        }

        do {
            if sourceTab == .paste {
                let trimmed = pastedText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else {
                    parseResult = nil
                    return
                }
                let result = try QuestionBankImporter.parsePastedText(
                    trimmed,
                    bankName: bankName,
                    fieldConfig: fieldConfig
                )
                parseResult = result
                if bankName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    bankName = result.suggestedName
                }
                return
            }

            if let source = tabularSource {
                let result = try QuestionBankImporter.parseTabular(
                    source: source,
                    fieldConfig: fieldConfig,
                    mapping: columnMapping
                )
                parseResult = result
                if bankName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    bankName = result.suggestedName
                }
            } else if let data = rawFileData, let fileName = selectedFileName {
                let result = try QuestionBankImporter.parseJSON(
                    data: data,
                    fileName: fileName,
                    fieldConfig: fieldConfig
                )
                parseResult = result
                if bankName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    bankName = result.suggestedName
                }
            }
        } catch {
            parseResult = nil
            errorMessage = error.localizedDescription
            if case ImportError.missingRequiredColumns = error {
                showColumnMapper = true
            }
        }
    }

    private func exportTemplate(_ format: ImportFileFormat) {
        let generated = TemplateGenerator.generateTemplateData(
            format: format,
            includeExplanation: fieldConfig.includeExplanation
        )
        if let url = TemplateGenerator.writeTemporaryFile(fileName: generated.fileName, data: generated.data) {
            shareFileItem = ShareFileItem(url: url)
        }
    }

    private func commitImport() {
        guard let result = parseResult, !result.questions.isEmpty else { return }
        let trimmedName = bankName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmedName.isEmpty ? result.suggestedName : trimmedName

        let newBank = QuestionBank(
            name: finalName,
            hasExplanation: fieldConfig.includeExplanation && result.questions.contains(where: { $0.explanation != nil }),
            questions: result.questions
        )
        storage.addBank(newBank, enableImmediately: true, exclusiveEnable: enableModeExclusive)
        dismiss()
    }
}
