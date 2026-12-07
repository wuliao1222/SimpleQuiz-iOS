import SwiftUI

/// 首页（刷题配置与快速开始）
struct PracticeHomeView: View {
    @EnvironmentObject private var storage: BankStorageManager

    @State private var showBankPicker = false
    @State private var showImportSheet = false
    @State private var activeSession: ActiveQuizPayload?
    @State private var customCountText: String = ""

    struct ActiveQuizPayload: Identifiable {
        let id = UUID()
        let items: [QuizQuestionItem]
        let revealMode: AnswerRevealMode
    }

    private var candidateItems: [QuizQuestionItem] {
        storage.availableQuizItems(selectedTypes: storage.quizConfig.selectedTypes)
    }

    private var effectiveQuestionCount: Int {
        guard !candidateItems.isEmpty else { return 0 }
        switch storage.quizConfig.drawMode {
        case .all:
            return candidateItems.count
        case .randomCount:
            return min(max(1, storage.quizConfig.drawCount), candidateItems.count)
        }
    }

    private var containsShortAnswers: Bool {
        candidateItems.contains(where: { $0.question.type == .shortAnswer })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    // 1. 当前启用的隔离题库卡片
                    enabledBanksCard

                    // 2. 刷题参数设置卡片（显示时机 + 全部/抽选指定数量 + 乱序 + 题型筛选）
                    quizSetupCard

                    // 3. AI 简答题状态微提示
                    if containsShortAnswers {
                        aiStatusHintRow
                    }

                    // 4. 开始答题主按钮
                    startButton

                    // 5. 最近答题记录
                    if !storage.records.isEmpty {
                        recentRecordsCard
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("简题")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        showImportSheet = true
                    } label: {
                        Label("导入题库", systemImage: "plus")
                    }
                }
            }
            .sheet(isPresented: $showBankPicker) {
                BankQuickPickerSheet()
            }
            .sheet(isPresented: $showImportSheet) {
                ImportBankView()
            }
            .fullScreenCover(item: $activeSession) { payload in
                QuizSessionView(items: payload.items, revealMode: payload.revealMode)
            }
            .onAppear {
                syncDrawCountBounds()
            }
            .onChange(of: candidateItems.count) { _ in
                syncDrawCountBounds()
            }
        }
    }

    // MARK: - 1. 启用题库摘要卡

    private var enabledBanksCard: some View {
        Button {
            showBankPicker = true
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("当前题库", systemImage: "books.vertical")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.secondary)
                    Spacer()
                    HStack(spacing: 4) {
                        Text("切换 / 多选")
                            .font(.caption.weight(.medium))
                            .foregroundColor(.accentColor)
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundColor(.accentColor)
                    }
                }

                if storage.enabledBanks.isEmpty {
                    Text("未启用任何题库")
                        .font(.headline)
                        .foregroundColor(.secondary)
                    Text("点击此处选择单个题库或多个题库同时刷题")
                        .font(.caption)
                        .foregroundColor(.secondary)
                } else {
                    Text(enabledTitleText)
                        .font(.headline)
                        .foregroundColor(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    let totalQuestions = storage.enabledBanks.reduce(0) { $0 + $1.questions.count }
                    let totalScore = storage.enabledBanks.reduce(0) { $0 + $1.totalScore }
                    Text("可用 \(totalQuestions) 题 · 共 \(Question.formatScore(totalScore)) 分")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var enabledTitleText: String {
        let enabled = storage.enabledBanks
        if enabled.count == 1 {
            return enabled[0].name
        }
        let preview = enabled.prefix(2).map(\.name).joined(separator: " + ")
        if enabled.count > 2 {
            return "\(preview) 等 \(enabled.count) 个题库"
        }
        return preview
    }

    // MARK: - 2. 答题设置卡片

    private var quizSetupCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            // 答案显示时机
            VStack(alignment: .leading, spacing: 8) {
                Text("答案与解析显示时机")
                    .font(.subheadline.weight(.medium))
                Picker("答案显示时机", selection: $storage.quizConfig.revealMode) {
                    ForEach(AnswerRevealMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                Text(storage.quizConfig.revealMode.detailDescription)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            Divider()

            // 出题数量：全部出现 或 随机抽选指定数量
            VStack(alignment: .leading, spacing: 10) {
                Text("出题数量")
                    .font(.subheadline.weight(.medium))

                Picker("出题数量模式", selection: $storage.quizConfig.drawMode) {
                    ForEach(QuestionDrawMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                if storage.quizConfig.drawMode == .randomCount {
                    let maxCount = max(1, candidateItems.count)
                    VStack(spacing: 10) {
                        HStack {
                            Text("抽选数量")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                            Spacer()
                            Stepper(
                                value: Binding(
                                    get: { min(max(1, storage.quizConfig.drawCount), maxCount) },
                                    set: { newVal in
                                        storage.quizConfig.drawCount = newVal
                                        customCountText = "\(newVal)"
                                    }
                                ),
                                in: 1...maxCount
                            ) {
                                HStack(spacing: 4) {
                                    TextField("数量", text: $customCountText)
                                        .keyboardType(.numberPad)
                                        .multilineTextAlignment(.center)
                                        .font(.subheadline.weight(.semibold).monospacedDigit())
                                        .frame(width: 56)
                                        .padding(.vertical, 5)
                                        .background(Color(.tertiarySystemFill))
                                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                        .onChange(of: customCountText) { text in
                                            if let parsed = Int(text), parsed >= 1 {
                                                storage.quizConfig.drawCount = min(parsed, maxCount)
                                            }
                                        }
                                    Text("/ \(candidateItems.count) 题")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }

                        // 快捷预设数量按钮
                        HStack(spacing: 8) {
                            ForEach([5, 10, 20, 50], id: \.self) { preset in
                                if preset <= candidateItems.count {
                                    let isActive = storage.quizConfig.drawCount == preset
                                    Button("\(preset) 题") {
                                        storage.quizConfig.drawCount = preset
                                        customCountText = "\(preset)"
                                    }
                                    .font(.caption.weight(.medium))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(isActive ? Color.accentColor : Color(.tertiarySystemFill))
                                    .foregroundColor(isActive ? .white : .primary)
                                    .clipShape(Capsule())
                                    .buttonStyle(.plain)
                                }
                            }
                            Spacer()
                        }
                    }
                    .padding(12)
                    .background(Color(.tertiarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }

            Divider()

            // 题型筛选
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("包含题型")
                        .font(.subheadline.weight(.medium))
                    Spacer()
                    if storage.quizConfig.selectedTypes.count < QuestionType.allCases.count {
                        Button("全选") {
                            storage.quizConfig.selectedTypes = Set(QuestionType.allCases)
                        }
                        .font(.caption.weight(.medium))
                    }
                }

                let allEnabledQuestions = storage.enabledBanks.flatMap(\.questions)
                HStack(spacing: 8) {
                    ForEach(QuestionType.allCases) { type in
                        let count = allEnabledQuestions.filter { $0.type == type }.count
                        let selected = storage.quizConfig.selectedTypes.contains(type)

                        Button {
                            toggleTypeFilter(type)
                        } label: {
                            VStack(spacing: 2) {
                                Text(type.shortName)
                                    .font(.caption.weight(.semibold))
                                Text("\(count)")
                                    .font(.caption2.monospacedDigit())
                                    .opacity(0.8)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(selected ? Color.accentColor.opacity(0.14) : Color(.tertiarySystemFill))
                            .foregroundColor(selected ? .accentColor : .secondary)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(selected ? Color.accentColor.opacity(0.4) : .clear, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            Divider()

            Toggle(isOn: $storage.quizConfig.shuffleOrder) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("随机打乱顺序")
                        .font(.subheadline.weight(.medium))
                    Text("关闭时按题库原始顺序依次出题")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - 3. AI 简答状态提示

    private var aiStatusHintRow: some View {
        HStack(spacing: 10) {
            Image(systemName: storage.isAIGradingReady ? "sparkles" : "key.fill")
                .font(.subheadline)
                .foregroundColor(storage.isAIGradingReady ? .accentColor : .secondary)

            if storage.isAIGradingReady {
                Text("简答题 AI 批改已启用（\(storage.aiConfig.provider.displayName) · \(storage.aiConfig.model)）")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            } else {
                Text("本次包含简答题，可在「设置」填入 AI API Key 开启自动判分")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            Spacer()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - 4. 开始答题按钮

    private var startButton: some View {
        Button {
            let items = storage.buildQuizItems()
            guard !items.isEmpty else { return }
            activeSession = ActiveQuizPayload(items: items, revealMode: storage.quizConfig.revealMode)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "play.fill")
                    .font(.subheadline)
                if effectiveQuestionCount > 0 {
                    Text("开始答题（\(effectiveQuestionCount) 题）")
                        .font(.headline)
                } else {
                    Text("请先启用包含题目的题库")
                        .font(.headline)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(effectiveQuestionCount > 0 ? Color.accentColor : Color(.tertiarySystemFill))
            .foregroundColor(effectiveQuestionCount > 0 ? .white : .secondary)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(effectiveQuestionCount == 0)
    }

    // MARK: - 5. 最近练习记录

    private var recentRecordsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("最近练习")
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(.secondary)
                Spacer()
                Text("共 \(storage.records.count) 次")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }

            VStack(spacing: 0) {
                ForEach(Array(storage.records.prefix(5).enumerated()), id: \.element.id) { idx, record in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(record.bankNames.joined(separator: "、"))
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                            Text("\(formattedDate(record.date)) · \(record.totalQuestions) 题 · \(record.revealMode.title)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("\(Question.formatScore(record.earnedScore))/\(Question.formatScore(record.totalScore))")
                                .font(.subheadline.weight(.semibold).monospacedDigit())
                            Text("\(record.accuracyPercent)%")
                                .font(.caption2.weight(.medium))
                                .foregroundColor(record.accuracyPercent >= 80 ? .green : (record.accuracyPercent >= 60 ? .orange : .red))
                        }
                    }
                    .padding(.vertical, 10)

                    if idx < min(4, storage.records.count - 1) {
                        Divider()
                    }
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Helpers

    private func toggleTypeFilter(_ type: QuestionType) {
        var types = storage.quizConfig.selectedTypes
        if types.contains(type) {
            if types.count > 1 {
                types.remove(type)
            }
        } else {
            types.insert(type)
        }
        storage.quizConfig.selectedTypes = types
    }

    private func syncDrawCountBounds() {
        let maxCount = max(1, candidateItems.count)
        if storage.quizConfig.drawCount > maxCount {
            storage.quizConfig.drawCount = maxCount
        }
        if storage.quizConfig.drawCount < 1 {
            storage.quizConfig.drawCount = 1
        }
        customCountText = "\(storage.quizConfig.drawCount)"
    }

    private func formattedDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }
}
