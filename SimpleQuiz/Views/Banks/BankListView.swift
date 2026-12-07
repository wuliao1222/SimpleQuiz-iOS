import SwiftUI

/// 题库管理页：每个题库完全隔离存储，支持单选按需切换与多选同时启用
struct BankListView: View {
    @EnvironmentObject private var storage: BankStorageManager

    @State private var showImportSheet = false
    @State private var showCreateEmptyAlert = false
    @State private var newEmptyBankName = ""
    @State private var renamingBank: QuestionBank?
    @State private var renameDraft = ""
    @State private var shareFileItem: ShareFileItem?

    private var enabledQuestionCount: Int {
        storage.enabledBanks.reduce(0) { $0 + $1.questions.count }
    }

    var body: some View {
        NavigationStack {
            List {
                // 顶部启用状态栏
                if !storage.banks.isEmpty {
                    Section {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(enabledSummaryTitle)
                                    .font(.subheadline.weight(.semibold))
                                Text("点击左侧圆圈可多选同时启用；点击「仅用」可单独切换至该库")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            Spacer()
                            if storage.enabledBankIDs.count == storage.banks.count {
                                Button("清空") {
                                    storage.deselectAllBanks()
                                }
                                .font(.caption.weight(.medium))
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            } else {
                                Button("全选") {
                                    storage.selectAllBanks()
                                }
                                .font(.caption.weight(.medium))
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                // 隔离题库列表
                if storage.banks.isEmpty {
                    Section {
                        MinimalEmptyStateView(
                            icon: "books.vertical",
                            title: "还没有题库",
                            message: "导入 Excel (.xlsx)、CSV 或 JSON 文件，即可开始刷题。",
                            actionTitle: "导入题库"
                        ) {
                            showImportSheet = true
                        }
                        .listRowBackground(Color.clear)
                    }
                } else {
                    Section("隔离题库（\(storage.banks.count)）") {
                        ForEach(storage.banks) { bank in
                            bankRow(bank)
                        }
                    }
                }
            }
            .navigationTitle("题库")
            .toolbar {
                ToolbarItemGroup(placement: .navigationBarTrailing) {
                    Button {
                        showImportSheet = true
                    } label: {
                        Label("导入", systemImage: "plus")
                    }

                    Menu {
                        Button {
                            newEmptyBankName = ""
                            showCreateEmptyAlert = true
                        } label: {
                            Label("新建空白题库", systemImage: "folder.badge.plus")
                        }

                        Menu {
                            Button("Excel 模板 (.xlsx)") { exportTemplate(.xlsx) }
                            Button("CSV 模板 (.csv)") { exportTemplate(.csv) }
                            Button("JSON 模板 (.json)") { exportTemplate(.json) }
                        } label: {
                            Label("导出标准导入模板", systemImage: "square.and.arrow.up")
                        }

                        Divider()

                        Button {
                            storage.loadSampleBanksAgain()
                        } label: {
                            Label("载入内置示例题库", systemImage: "sparkles")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .sheet(isPresented: $showImportSheet) {
                ImportBankView()
            }
            .sheet(item: $shareFileItem) { item in
                ShareSheet(items: [item.url])
            }
            .alert("新建空白题库", isPresented: $showCreateEmptyAlert) {
                TextField("输入题库名称", text: $newEmptyBankName)
                Button("取消", role: .cancel) {}
                Button("创建") {
                    let trimmed = newEmptyBankName.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    storage.addBank(QuestionBank(name: trimmed), enableImmediately: true)
                }
            }
            .alert("重命名题库", isPresented: Binding(
                get: { renamingBank != nil },
                set: { if !$0 { renamingBank = nil } }
            )) {
                TextField("题库名称", text: $renameDraft)
                Button("取消", role: .cancel) { renamingBank = nil }
                Button("保存") {
                    if let bank = renamingBank {
                        storage.renameBank(id: bank.id, newName: renameDraft)
                    }
                    renamingBank = nil
                }
            }
        }
    }

    private var enabledSummaryTitle: String {
        let count = storage.enabledBanks.count
        if count == 0 {
            return "尚未启用任何题库"
        } else if count == 1, let only = storage.enabledBanks.first {
            return "当前启用：\(only.name)（\(only.questions.count) 题）"
        } else {
            return "已同时启用 \(count) 个题库（共 \(enabledQuestionCount) 题）"
        }
    }

    private func bankRow(_ bank: QuestionBank) -> some View {
        let isEnabled = storage.isBankEnabled(bank.id)
        let isOnlyEnabled = isEnabled && storage.enabledBankIDs.count == 1

        return HStack(spacing: 12) {
            // 多选勾选按钮
            Button {
                withAnimation(.easeInOut(duration: 0.15)) {
                    storage.toggleBankEnabled(bank.id)
                }
            } label: {
                Image(systemName: isEnabled ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundColor(isEnabled ? .accentColor : .secondary.opacity(0.6))
            }
            .buttonStyle(.plain)

            // 点击题库主体进入隔离详情页
            NavigationLink {
                BankDetailView(bankID: bank.id)
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(bank.name)
                            .font(.body.weight(.medium))
                            .foregroundColor(.primary)
                            .lineLimit(1)
                        if bank.hasExplanation {
                            Text("含解析")
                                .font(.caption2)
                                .foregroundColor(.accentColor)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.1))
                                .clipShape(Capsule())
                        }
                    }

                    Text("\(bank.questions.count) 题 · \(Question.formatScore(bank.totalScore)) 分 · \(bank.typeSummary)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }

            // 单选快速切换按钮
            if !isOnlyEnabled {
                Button {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        storage.selectOnlyBank(bank.id)
                    }
                } label: {
                    Text("仅用")
                        .font(.caption.weight(.medium))
                        .foregroundColor(.accentColor)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Color.accentColor.opacity(0.12))
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 4)
        .contextMenu {
            Button {
                storage.selectOnlyBank(bank.id)
            } label: {
                Label("仅启用此题库", systemImage: "checkmark.circle")
            }

            Button {
                storage.toggleBankEnabled(bank.id)
            } label: {
                Label(isEnabled ? "取消启用" : "加入多选启用", systemImage: isEnabled ? "minus.circle" : "plus.circle")
            }

            Button {
                renamingBank = bank
                renameDraft = bank.name
            } label: {
                Label("重命名", systemImage: "pencil")
            }

            Menu("导出题库") {
                Button("Excel (.xlsx)") { exportBank(bank, format: .xlsx) }
                Button("CSV (.csv)") { exportBank(bank, format: .csv) }
                Button("JSON (.json)") { exportBank(bank, format: .json) }
            }

            Divider()

            Button(role: .destructive) {
                storage.deleteBank(id: bank.id)
            } label: {
                Label("删除题库", systemImage: "trash")
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                storage.deleteBank(id: bank.id)
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    private func exportTemplate(_ format: ImportFileFormat) {
        let generated = TemplateGenerator.generateTemplateData(format: format, includeExplanation: true)
        if let url = TemplateGenerator.writeTemporaryFile(fileName: generated.fileName, data: generated.data) {
            shareFileItem = ShareFileItem(url: url)
        }
    }

    private func exportBank(_ bank: QuestionBank, format: ImportFileFormat) {
        let exported = TemplateGenerator.exportBank(bank, format: format)
        if let url = TemplateGenerator.writeTemporaryFile(fileName: exported.fileName, data: exported.data) {
            shareFileItem = ShareFileItem(url: url)
        }
    }
}
