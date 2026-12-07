import SwiftUI

/// 单个隔离题库的详情页（查看、搜索、按题型筛选、增删改题目、导出）
struct BankDetailView: View {
    @EnvironmentObject private var storage: BankStorageManager

    let bankID: UUID

    @State private var searchText = ""
    @State private var filterType: QuestionType? = nil
    @State private var showAddQuestion = false
    @State private var editingQuestion: Question? = nil
    @State private var showRenameAlert = false
    @State private var renameDraft = ""
    @State private var shareFileItem: ShareFileItem?

    private var bank: QuestionBank? {
        storage.banks.first(where: { $0.id == bankID })
    }

    var body: some View {
        Group {
            if let bank {
                let filtered = filteredQuestions(in: bank)
                List {
                    // 题库摘要卡片
                    Section {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("共 \(bank.questions.count) 题 · 总分 \(Question.formatScore(bank.totalScore)) 分")
                                        .font(.subheadline.weight(.medium))
                                    Text(bank.typeSummary)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Spacer()
                                statusPill(isEnabled: storage.isBankEnabled(bank.id))
                            }

                            HStack(spacing: 10) {
                                Button {
                                    storage.selectOnlyBank(bank.id)
                                } label: {
                                    Text("仅启用此库")
                                        .font(.caption.weight(.medium))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 7)
                                        .background(Color.accentColor.opacity(0.12))
                                        .foregroundColor(.accentColor)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                                .buttonStyle(.plain)

                                Button {
                                    storage.toggleBankEnabled(bank.id)
                                } label: {
                                    Text(storage.isBankEnabled(bank.id) ? "取消启用" : "加入多选启用")
                                        .font(.caption.weight(.medium))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 7)
                                        .background(Color(.tertiarySystemFill))
                                        .foregroundColor(.primary)
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    // 题型快速筛选条
                    Section {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                filterChip(title: "全部 (\(bank.questions.count))", isSelected: filterType == nil) {
                                    filterType = nil
                                }
                                ForEach(QuestionType.allCases) { type in
                                    let count = bank.count(of: type)
                                    if count > 0 {
                                        filterChip(title: "\(type.shortName) (\(count))", isSelected: filterType == type) {
                                            filterType = (filterType == type) ? nil : type
                                        }
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                        .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    }

                    // 题目列表
                    Section("题目列表（\(filtered.count)）") {
                        if filtered.isEmpty {
                            MinimalEmptyStateView(
                                icon: "doc.text.magnifyingglass",
                                title: "暂无匹配题目",
                                message: "可点击右上角 + 手动添加题目，或切换筛选条件。"
                            )
                            .listRowBackground(Color.clear)
                        } else {
                            ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, question in
                                Button {
                                    editingQuestion = question
                                } label: {
                                    VStack(alignment: .leading, spacing: 6) {
                                        HStack(spacing: 6) {
                                            Text("#\(idx + 1)")
                                                .font(.caption.monospacedDigit())
                                                .foregroundColor(.secondary)
                                            QuestionTypeBadge(type: question.type)
                                            ScoreBadge(score: question.score)
                                            Spacer()
                                            if question.explanation != nil {
                                                Text("有解析")
                                                    .font(.caption2)
                                                    .foregroundColor(.secondary)
                                            }
                                        }

                                        Text(question.stem)
                                            .font(.subheadline)
                                            .foregroundColor(.primary)
                                            .lineLimit(3)

                                        Text("答案：\(question.displayAnswer)")
                                            .font(.caption)
                                            .foregroundColor(.secondary)
                                            .lineLimit(2)
                                    }
                                    .padding(.vertical, 4)
                                }
                                .buttonStyle(.plain)
                                .swipeActions(edge: .trailing) {
                                    Button(role: .destructive) {
                                        deleteQuestion(question.id, from: bank)
                                    } label: {
                                        Label("删除", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                }
                .searchable(text: $searchText, prompt: "搜索题干或答案")
                .navigationTitle(bank.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItemGroup(placement: .navigationBarTrailing) {
                        Button {
                            showAddQuestion = true
                        } label: {
                            Image(systemName: "plus")
                        }

                        Menu {
                            Button {
                                renameDraft = bank.name
                                showRenameAlert = true
                            } label: {
                                Label("重命名题库", systemImage: "pencil")
                            }
                            Divider()
                            Button {
                                exportBank(bank, format: .xlsx)
                            } label: {
                                Label("导出为 Excel (.xlsx)", systemImage: "tablecells")
                            }
                            Button {
                                exportBank(bank, format: .csv)
                            } label: {
                                Label("导出为 CSV (.csv)", systemImage: "doc.plaintext")
                            }
                            Button {
                                exportBank(bank, format: .json)
                            } label: {
                                Label("导出为 JSON (.json)", systemImage: "curlybraces")
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle")
                        }
                    }
                }
                .sheet(isPresented: $showAddQuestion) {
                    QuestionEditorSheet { newQuestion in
                        var updated = bank
                        updated.questions.append(newQuestion)
                        storage.updateBank(updated)
                    }
                }
                .sheet(item: $editingQuestion) { q in
                    QuestionEditorSheet(existingQuestion: q) { edited in
                        var updated = bank
                        if let i = updated.questions.firstIndex(where: { $0.id == edited.id }) {
                            updated.questions[i] = edited
                            storage.updateBank(updated)
                        }
                    }
                }
                .sheet(item: $shareFileItem) { item in
                    ShareSheet(items: [item.url])
                }
                .alert("重命名题库", isPresented: $showRenameAlert) {
                    TextField("题库名称", text: $renameDraft)
                    Button("取消", role: .cancel) {}
                    Button("保存") {
                        storage.renameBank(id: bank.id, newName: renameDraft)
                    }
                }
            } else {
                MinimalEmptyStateView(
                    icon: "tray",
                    title: "题库不存在",
                    message: "该题库可能已被删除。"
                )
            }
        }
    }

    private func filteredQuestions(in bank: QuestionBank) -> [Question] {
        bank.questions.filter { q in
            if let filterType, q.type != filterType { return false }
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            if query.isEmpty { return true }
            return q.stem.localizedCaseInsensitiveContains(query)
                || q.answer.localizedCaseInsensitiveContains(query)
                || (q.explanation?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    private func statusPill(isEnabled: Bool) -> some View {
        Text(isEnabled ? "已启用" : "未启用")
            .font(.caption.weight(.medium))
            .foregroundColor(isEnabled ? .green : .secondary)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background((isEnabled ? Color.green : Color.secondary).opacity(0.14))
            .clipShape(Capsule())
    }

    private func filterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(isSelected ? Color.accentColor : Color(.tertiarySystemFill))
                .foregroundColor(isSelected ? .white : .primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func deleteQuestion(_ id: UUID, from bank: QuestionBank) {
        var updated = bank
        updated.questions.removeAll(where: { $0.id == id })
        storage.updateBank(updated)
    }

    private func exportBank(_ bank: QuestionBank, format: ImportFileFormat) {
        let exported = TemplateGenerator.exportBank(bank, format: format)
        if let url = TemplateGenerator.writeTemporaryFile(fileName: exported.fileName, data: exported.data) {
            shareFileItem = ShareFileItem(url: url)
        }
    }
}
