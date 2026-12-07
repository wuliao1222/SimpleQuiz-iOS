import SwiftUI

/// 专注极简的刷题界面（支持单选、多选、判断、简答；支持立即显示答案与解析 / 全部完成后显示）
struct QuizSessionView: View {
    @EnvironmentObject private var storage: BankStorageManager
    @Environment(\.dismiss) private var dismiss

    @StateObject private var viewModel: QuizSessionViewModel
    @State private var showAnswerCard = false
    @State private var showExitConfirm = false
    @State private var showFinishConfirm = false
    @State private var retrySessionPayload: RetryPayload?
    @FocusState private var isShortAnswerFocused: Bool

    struct RetryPayload: Identifiable {
        let id = UUID()
        let items: [QuizQuestionItem]
        let revealMode: AnswerRevealMode
    }

    init(items: [QuizQuestionItem], revealMode: AnswerRevealMode) {
        _viewModel = StateObject(wrappedValue: QuizSessionViewModel(items: items, revealMode: revealMode))
    }

    var body: some View {
        NavigationStack {
            Group {
                if viewModel.isFinished {
                    QuizResultView(
                        viewModel: viewModel,
                        onClose: { dismiss() },
                        onRetryWrong: { wrongItems in
                            retrySessionPayload = RetryPayload(items: wrongItems, revealMode: viewModel.revealMode)
                        }
                    )
                } else if let item = viewModel.currentItem {
                    activeQuestionContent(for: item)
                } else {
                    MinimalEmptyStateView(
                        icon: "doc.questionmark",
                        title: "没有可作答的题目",
                        message: "请返回选择包含题目的题库。"
                    )
                }
            }
            .toolbar {
                if !viewModel.isFinished {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button {
                            if viewModel.answeredCount > 0 {
                                showExitConfirm = true
                            } else {
                                dismiss()
                            }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.subheadline.weight(.semibold))
                        }
                    }

                    ToolbarItem(placement: .principal) {
                        Text("\(viewModel.currentIndex + 1) / \(viewModel.items.count)")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                    }

                    ToolbarItemGroup(placement: .navigationBarTrailing) {
                        Button {
                            isShortAnswerFocused = false
                            showAnswerCard = true
                        } label: {
                            Image(systemName: "square.grid.2x2")
                        }

                        Button("交卷") {
                            isShortAnswerFocused = false
                            handleFinishTapped()
                        }
                        .font(.subheadline.weight(.semibold))
                    }
                }
            }
            .sheet(isPresented: $showAnswerCard) {
                QuizAnswerCardSheet(viewModel: viewModel)
            }
            .fullScreenCover(item: $retrySessionPayload) { payload in
                QuizSessionView(items: payload.items, revealMode: payload.revealMode)
            }
            .confirmationDialog("退出本次刷题？", isPresented: $showExitConfirm, titleVisibility: .visible) {
                Button("放弃并退出", role: .destructive) { dismiss() }
                Button("直接交卷看结果") {
                    viewModel.finishQuiz(storage: storage)
                }
                Button("继续答题", role: .cancel) {}
            } message: {
                Text("当前已作答 \(viewModel.answeredCount)/\(viewModel.items.count) 题。")
            }
            .confirmationDialog("确认提交全部答案？", isPresented: $showFinishConfirm, titleVisibility: .visible) {
                Button("确认交卷") {
                    viewModel.finishQuiz(storage: storage)
                }
                Button("继续检查", role: .cancel) {}
            } message: {
                let remaining = viewModel.items.count - viewModel.answeredCount
                if remaining > 0 {
                    Text("还有 \(remaining) 题未作答，交卷后将统一显示全部答案与解析。")
                } else {
                    Text("所有题目已作答，交卷后将统一公布答案、解析与成绩。")
                }
            }
        }
    }

    // MARK: - 主答题区

    private func activeQuestionContent(for item: QuizQuestionItem) -> some View {
        let q = item.question
        let state = viewModel.state(for: item.id)

        return VStack(spacing: 0) {
            // 极简顶部进度条
            ProgressView(value: Double(viewModel.currentIndex + 1), total: Double(max(1, viewModel.items.count)))
                .tint(.accentColor)
                .scaleEffect(y: 0.65)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // 题型、分值与来源题库标签
                    HStack(spacing: 8) {
                        QuestionTypeBadge(type: q.type)
                        ScoreBadge(score: q.score)
                        if viewModel.hasMultipleBanks {
                            Text(item.bankName)
                                .font(.caption2)
                                .foregroundColor(.secondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color(.tertiarySystemFill))
                                .clipShape(Capsule())
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(viewModel.revealMode.title)
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }

                    // 题干
                    Text(q.stem)
                        .font(.title3.weight(.medium))
                        .foregroundColor(.primary)
                        .lineSpacing(5)
                        .fixedSize(horizontal: false, vertical: true)

                    // 按题型渲染作答控件
                    switch q.type {
                    case .singleChoice:
                        choiceOptionsView(item: item, state: state, isMultiple: false)
                    case .multipleChoice:
                        choiceOptionsView(item: item, state: state, isMultiple: true)
                    case .trueFalse:
                        trueFalseView(item: item, state: state)
                    case .shortAnswer:
                        shortAnswerView(item: item, state: state)
                    }

                    // 立即显示模式下的单题确认按钮（多选题 & 简答题）
                    if viewModel.revealMode == .immediate && !state.isRevealed {
                        if q.type == .multipleChoice {
                            Button {
                                viewModel.submitInImmediateMode(
                                    for: item,
                                    aiConfig: storage.aiConfig,
                                    apiKey: storage.apiKey(for: storage.aiConfig.provider)
                                )
                            } label: {
                                Text("确认答案并查看解析")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(state.selectedLetters.isEmpty ? Color(.tertiarySystemFill) : Color.accentColor)
                                    .foregroundColor(state.selectedLetters.isEmpty ? .secondary : .white)
                                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .disabled(state.selectedLetters.isEmpty)
                        } else if q.type == .shortAnswer {
                            Button {
                                isShortAnswerFocused = false
                                viewModel.submitInImmediateMode(
                                    for: item,
                                    aiConfig: storage.aiConfig,
                                    apiKey: storage.apiKey(for: storage.aiConfig.provider)
                                )
                            } label: {
                                Text(storage.isAIGradingReady ? "提交作答（AI 批改并显示答案）" : "提交作答并查看参考答案")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(Color.accentColor)
                                    .foregroundColor(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // 立即揭示的答案与解析卡片
                    if viewModel.revealMode == .immediate && state.isRevealed {
                        immediateFeedbackCard(item: item, state: state)
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }
                }
                .padding(18)
            }
            .scrollDismissesKeyboard(.interactively)

            // 底部极简导航栏
            Divider()
            HStack(spacing: 12) {
                Button {
                    isShortAnswerFocused = false
                    viewModel.goPrevious()
                } label: {
                    Label("上一题", systemImage: "chevron.left")
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color(.secondarySystemGroupedBackground))
                        .foregroundColor(viewModel.currentIndex == 0 ? .secondary.opacity(0.45) : .primary)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(viewModel.currentIndex == 0)

                if viewModel.currentIndex + 1 < viewModel.items.count {
                    Button {
                        isShortAnswerFocused = false
                        viewModel.goNext()
                    } label: {
                        HStack(spacing: 4) {
                            Text("下一题")
                            Image(systemName: "chevron.right")
                        }
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Color.accentColor)
                        .foregroundColor(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        isShortAnswerFocused = false
                        handleFinishTapped()
                    } label: {
                        Text("完成并交卷")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.green)
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Color(.systemBackground))
        }
        .background(Color(.systemGroupedBackground))
    }

    // MARK: - 1. 单选 / 多选选项区

    private func choiceOptionsView(item: QuizQuestionItem, state: QuizAnswerState, isMultiple: Bool) -> some View {
        let q = item.question
        let correctLetters = q.normalizedChoiceAnswerLetters
        let reveal = viewModel.revealMode == .immediate && state.isRevealed

        return VStack(spacing: 10) {
            ForEach(Array(q.options.enumerated()), id: \.offset) { idx, rawOption in
                let letter = Question.optionLetter(at: idx)
                let cleanedText = Question.cleanedOptionText(rawOption, letter: letter)
                let isSelected = state.selectedLetters.contains(letter)
                let isCorrect = correctLetters.contains(letter)

                let appearance = optionAppearance(
                    isSelected: isSelected,
                    isCorrect: isCorrect,
                    reveal: reveal
                )

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        if isMultiple {
                            viewModel.toggleMultipleOption(letter, for: item)
                        } else {
                            viewModel.selectSingleOption(letter, for: item)
                        }
                    }
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        ZStack {
                            if isMultiple {
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(appearance.badgeFill)
                                    .frame(width: 28, height: 28)
                            } else {
                                Circle()
                                    .fill(appearance.badgeFill)
                                    .frame(width: 28, height: 28)
                            }
                            Text(letter)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(appearance.badgeForeground)
                        }

                        Text(cleanedText)
                            .font(.body)
                            .foregroundColor(.primary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 3)

                        Spacer(minLength: 4)

                        if reveal && isCorrect {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundColor(.green)
                                .padding(.top, 3)
                        } else if reveal && isSelected && !isCorrect {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundColor(.red)
                                .padding(.top, 3)
                        }
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(appearance.cardBackground)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .stroke(appearance.borderColor, lineWidth: appearance.borderWidth)
                    )
                }
                .buttonStyle(.plain)
                .disabled(reveal)
            }
        }
    }

    private func optionAppearance(
        isSelected: Bool,
        isCorrect: Bool,
        reveal: Bool
    ) -> (cardBackground: Color, borderColor: Color, borderWidth: CGFloat, badgeFill: Color, badgeForeground: Color) {
        if reveal {
            if isCorrect {
                return (Color.green.opacity(0.1), .green, 1.5, .green, .white)
            }
            if isSelected && !isCorrect {
                return (Color.red.opacity(0.09), .red, 1.5, .red, .white)
            }
            return (Color(.secondarySystemGroupedBackground), .clear, 0, Color(.tertiarySystemFill), .secondary)
        } else {
            if isSelected {
                return (Color.accentColor.opacity(0.1), .accentColor, 1.5, .accentColor, .white)
            }
            return (Color(.secondarySystemGroupedBackground), .clear, 0, Color(.tertiarySystemFill), .primary)
        }
    }

    // MARK: - 2. 判断题选项区

    private func trueFalseView(item: QuizQuestionItem, state: QuizAnswerState) -> some View {
        let reveal = viewModel.revealMode == .immediate && state.isRevealed
        let expected = item.question.normalizedTrueFalseAnswer

        return HStack(spacing: 12) {
            trueFalseButton(
                title: "正确",
                icon: "checkmark",
                value: true,
                selectedValue: state.selectedTrueFalse,
                expectedValue: expected,
                reveal: reveal
            ) {
                withAnimation(.easeInOut(duration: 0.18)) {
                    viewModel.selectTrueFalse(true, for: item)
                }
            }

            trueFalseButton(
                title: "错误",
                icon: "xmark",
                value: false,
                selectedValue: state.selectedTrueFalse,
                expectedValue: expected,
                reveal: reveal
            ) {
                withAnimation(.easeInOut(duration: 0.18)) {
                    viewModel.selectTrueFalse(false, for: item)
                }
            }
        }
    }

    private func trueFalseButton(
        title: String,
        icon: String,
        value: Bool,
        selectedValue: Bool?,
        expectedValue: Bool?,
        reveal: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let isSelected = selectedValue == value
        let isCorrect = expectedValue == value
        let appearance = optionAppearance(isSelected: isSelected, isCorrect: isCorrect, reveal: reveal)

        return Button(action: action) {
            VStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.title2.weight(.semibold))
                    .foregroundColor(appearance.badgeForeground)
                    .frame(width: 44, height: 44)
                    .background(appearance.badgeFill)
                    .clipShape(Circle())

                Text(title)
                    .font(.headline)
                    .foregroundColor(.primary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 22)
            .background(appearance.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(appearance.borderColor, lineWidth: appearance.borderWidth)
            )
        }
        .buttonStyle(.plain)
        .disabled(reveal)
    }

    // MARK: - 3. 简答题作答区

    private func shortAnswerView(item: QuizQuestionItem, state: QuizAnswerState) -> some View {
        let locked = viewModel.revealMode == .immediate && state.isRevealed
        let binding = Binding<String>(
            get: { viewModel.state(for: item.id).shortAnswerText },
            set: { viewModel.updateShortAnswer($0, for: item) }
        )

        return VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topLeading) {
                if binding.wrappedValue.isEmpty {
                    Text("在此输入你的简答题作答内容...")
                        .font(.body)
                        .foregroundColor(.secondary.opacity(0.6))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 14)
                        .allowsHitTesting(false)
                }

                TextEditor(text: binding)
                    .focused($isShortAnswerFocused)
                    .disabled(locked)
                    .font(.body)
                    .frame(minHeight: 145)
                    .padding(8)
                    .scrollContentBackground(.hidden)
            }
            .background(Color(.secondarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(isShortAnswerFocused ? Color.accentColor.opacity(0.6) : Color(.separator).opacity(0.25), lineWidth: 1)
            )

            HStack {
                Text("已输入 \(binding.wrappedValue.count) 字")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                if isShortAnswerFocused {
                    Button("收起键盘") {
                        isShortAnswerFocused = false
                    }
                    .font(.caption.weight(.medium))
                }
            }
        }
    }

    // MARK: - 4. 立即显示模式：答案与解析反馈卡片

    private func immediateFeedbackCard(item: QuizQuestionItem, state: QuizAnswerState) -> some View {
        let q = item.question

        return VStack(alignment: .leading, spacing: 12) {
            // 判定头
            HStack {
                if q.type == .shortAnswer {
                    if state.isAIGrading {
                        HStack(spacing: 8) {
                            ProgressView().scaleEffect(0.85)
                            Text("AI 正在批改...")
                                .font(.subheadline.weight(.semibold))
                        }
                    } else if let earned = state.earnedScore {
                        Label(
                            "得分：\(Question.formatScore(earned)) / \(q.formattedScore) 分",
                            systemImage: earned + 0.001 >= q.score ? "checkmark.circle.fill" : "sparkles"
                        )
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(earned + 0.001 >= q.score ? .green : .accentColor)
                    } else {
                        Label("已提交，可对照参考答案评分", systemImage: "doc.text.magnifyingglass")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(.orange)
                    }
                } else {
                    let isCorrect = (state.earnedScore ?? 0) + 0.001 >= q.score
                    Label(
                        isCorrect ? "回答正确（+\(q.formattedScore) 分）" : "回答错误（0 / \(q.formattedScore) 分）",
                        systemImage: isCorrect ? "checkmark.circle.fill" : "xmark.circle.fill"
                    )
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(isCorrect ? .green : .red)
                }
                Spacer()
            }

            // 标准/参考答案
            VStack(alignment: .leading, spacing: 4) {
                Text(q.type == .shortAnswer ? "参考答案" : "正确答案")
                    .font(.caption.weight(.semibold))
                    .foregroundColor(.secondary)
                Text(q.displayAnswer)
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // 简答题 AI 评语 & 手动打分条
            if q.type == .shortAnswer {
                if let err = state.aiError {
                    Text("AI 批改失败：\(err)")
                        .font(.caption)
                        .foregroundColor(.red)
                } else if let feedback = state.aiFeedback, !feedback.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("AI 批改评语", systemImage: "sparkles")
                            .font(.caption.weight(.semibold))
                            .foregroundColor(.accentColor)
                        Text(feedback)
                            .font(.subheadline)
                            .foregroundColor(.primary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                HStack(spacing: 8) {
                    Text("评分：")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Button("0分") { viewModel.setManualScore(0, for: item) }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    Button("半分") { viewModel.setManualScore(q.score / 2.0, for: item) }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    Button("满分") { viewModel.setManualScore(q.score, for: item) }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)

                    Spacer()

                    if storage.isAIGradingReady && !state.shortAnswerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button {
                            viewModel.triggerAIGrading(
                                for: item,
                                aiConfig: storage.aiConfig,
                                apiKey: storage.apiKey(for: storage.aiConfig.provider)
                            )
                        } label: {
                            Label(state.aiFeedback == nil ? "AI 批改" : "重评", systemImage: "sparkles")
                                .font(.caption.weight(.medium))
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                        .disabled(state.isAIGrading)
                    }
                }
            }

            // 题目解析（可选参数，有则展示）
            if let explanation = q.explanation, !explanation.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Text("题目解析")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.accentColor)
                    Text(explanation)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func handleFinishTapped() {
        if viewModel.revealMode == .afterAllCompleted {
            showFinishConfirm = true
        } else {
            viewModel.finishQuiz(storage: storage)
        }
    }
}
