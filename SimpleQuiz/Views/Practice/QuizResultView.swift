import SwiftUI

/// 全部题目作答完成后的统一结果与解析复盘页
struct QuizResultView: View {
    @EnvironmentObject private var storage: BankStorageManager
    @ObservedObject var viewModel: QuizSessionViewModel

    let onClose: () -> Void
    let onRetryWrong: ([QuizQuestionItem]) -> Void

    enum ResultFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case wrong = "错题/扣分"
        case shortAnswer = "简答题"
        var id: String { rawValue }
    }

    @State private var filter: ResultFilter = .all

    private var filteredItems: [(index: Int, item: QuizQuestionItem)] {
        viewModel.items.enumerated().compactMap { idx, item in
            switch filter {
            case .all:
                return (idx, item)
            case .wrong:
                let earned = viewModel.state(for: item.id).earnedScore ?? 0
                return (earned + 0.001 < item.question.score) ? (idx, item) : nil
            case .shortAnswer:
                return item.question.type == .shortAnswer ? (idx, item) : nil
            }
        }
    }

    private var accuracyPercent: Int {
        guard viewModel.totalScore > 0 else { return 0 }
        return Int(((viewModel.earnedScore / viewModel.totalScore) * 100).rounded())
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // 1. 总分概览卡
                summaryCard

                // 2. AI 批量批改进度条（若正在批改简答题）
                if viewModel.isBatchAIGrading {
                    HStack(spacing: 12) {
                        ProgressView()
                        VStack(alignment: .leading, spacing: 2) {
                            Text("AI 正在批改简答题（\(viewModel.batchAIGradingCompleted)/\(viewModel.batchAIGradingTotal)）")
                                .font(.subheadline.weight(.medium))
                            Text("批改完成后总分将自动更新")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }
                        Spacer()
                    }
                    .padding(14)
                    .background(Color.accentColor.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                } else if viewModel.ungradedShortAnswerCount > 0 {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "info.circle.fill")
                            .foregroundColor(.orange)
                        Text("尚有 \(viewModel.ungradedShortAnswerCount) 道简答题未评分，可在下方对照参考答案手动打分，或前往「设置」配置 AI Key 后点击 AI 批改。")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                // 3. 操作按钮区
                HStack(spacing: 12) {
                    let wrongs = viewModel.wrongOrPartialItems
                    if !wrongs.isEmpty {
                        Button {
                            onRetryWrong(wrongs)
                        } label: {
                            Label("重练错题 (\(wrongs.count))", systemImage: "arrow.counterclockwise")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Color.accentColor.opacity(0.12))
                                .foregroundColor(.accentColor)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        onClose()
                    } label: {
                        Text("完成并返回")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.accentColor)
                            .foregroundColor(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }

                // 4. 筛选栏
                Picker("筛选题目", selection: $filter) {
                    ForEach(ResultFilter.allCases) { f in
                        Text(f.rawValue).tag(f)
                    }
                }
                .pickerStyle(.segmented)

                // 5. 逐题答案与解析卡片
                if filteredItems.isEmpty {
                    MinimalEmptyStateView(
                        icon: "checkmark.seal",
                        title: filter == .wrong ? "全部满分，太棒了！" : "暂无符合条件的题目",
                        message: filter == .wrong ? "本次答题没有错题或扣分项。" : "可切换到「全部」查看所有题目解析。"
                    )
                } else {
                    LazyVStack(spacing: 12) {
                        ForEach(filteredItems, id: \.item.id) { pair in
                            questionReviewCard(index: pair.index, item: pair.item)
                        }
                    }
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("答题结果")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var summaryCard: some View {
        VStack(spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(Question.formatScore(viewModel.earnedScore))
                    .font(.system(size: 46, weight: .bold, design: .rounded))
                    .foregroundColor(.primary)
                Text("/ \(Question.formatScore(viewModel.totalScore)) 分")
                    .font(.title3.weight(.medium))
                    .foregroundColor(.secondary)
            }

            HStack(spacing: 20) {
                metricBlock(title: "得分率", value: "\(accuracyPercent)%")
                Divider().frame(height: 26)
                metricBlock(title: "已作答", value: "\(viewModel.answeredCount)/\(viewModel.items.count)")
                Divider().frame(height: 26)
                metricBlock(title: "显示模式", value: viewModel.revealMode.title)
            }

            if !viewModel.sourceBankNames.isEmpty {
                Text("题库来源：\(viewModel.sourceBankNames.joined(separator: "、"))")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func metricBlock(title: String, value: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.subheadline.weight(.semibold))
                .foregroundColor(.primary)
            Text(title)
                .font(.caption2)
                .foregroundColor(.secondary)
        }
    }

    private func questionReviewCard(index: Int, item: QuizQuestionItem) -> some View {
        let q = item.question
        let state = viewModel.state(for: item.id)

        return VStack(alignment: .leading, spacing: 10) {
            // 顶部元信息
            HStack(spacing: 6) {
                Text("第 \(index + 1) 题")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundColor(.secondary)
                QuestionTypeBadge(type: q.type)
                if viewModel.hasMultipleBanks {
                    Text(item.bankName)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color(.tertiarySystemFill))
                        .clipShape(Capsule())
                        .lineLimit(1)
                }
                Spacer()
                earnedBadge(earned: state.earnedScore, maxScore: q.score)
            }

            // 题干
            Text(q.stem)
                .font(.subheadline.weight(.medium))
                .foregroundColor(.primary)
                .fixedSize(horizontal: false, vertical: true)

            // 选择题选项预览
            if q.type == .singleChoice || q.type == .multipleChoice {
                let correctLetters = q.normalizedChoiceAnswerLetters
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(q.options.enumerated()), id: \.offset) { idx, rawOpt in
                        let letter = Question.optionLetter(at: idx)
                        let clean = Question.cleanedOptionText(rawOpt, letter: letter)
                        let isCorrectOpt = correctLetters.contains(letter)
                        let isPicked = state.selectedLetters.contains(letter)

                        HStack(alignment: .top, spacing: 8) {
                            Text("\(letter).")
                                .font(.caption.weight(.semibold))
                                .foregroundColor(isCorrectOpt ? .green : (isPicked ? .red : .secondary))
                            Text(clean)
                                .font(.caption)
                                .foregroundColor(isCorrectOpt ? .green : (isPicked ? .red : .primary))
                            Spacer()
                            if isCorrectOpt {
                                Image(systemName: "checkmark")
                                    .font(.caption2.weight(.bold))
                                    .foregroundColor(.green)
                            } else if isPicked {
                                Image(systemName: "xmark")
                                    .font(.caption2.weight(.bold))
                                    .foregroundColor(.red)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            isCorrectOpt
                                ? Color.green.opacity(0.09)
                                : (isPicked ? Color.red.opacity(0.08) : Color(.tertiarySystemGroupedBackground))
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
            }

            // 你的作答 & 参考答案
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 6) {
                    Text("你的作答：")
                        .font(.caption.weight(.medium))
                        .foregroundColor(.secondary)
                    Text(userAnswerDisplay(question: q, state: state))
                        .font(.caption)
                        .foregroundColor(.primary)
                }

                HStack(alignment: .top, spacing: 6) {
                    Text("参考答案：")
                        .font(.caption.weight(.medium))
                        .foregroundColor(.green)
                    Text(q.displayAnswer)
                        .font(.caption.weight(.medium))
                        .foregroundColor(.green)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.tertiarySystemGroupedBackground))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

            // 简答题 AI 批改评语与手动调分
            if q.type == .shortAnswer {
                shortAnswerGradingBlock(item: item, state: state)
            }

            // 题目解析（有则展示）
            if let exp = q.explanation, !exp.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("题目解析")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.accentColor)
                    Text(exp)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 2)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func shortAnswerGradingBlock(item: QuizQuestionItem, state: QuizAnswerState) -> some View {
        let q = item.question
        return VStack(alignment: .leading, spacing: 8) {
            if state.isAIGrading {
                HStack(spacing: 8) {
                    ProgressView().scaleEffect(0.85)
                    Text("AI 正在批改本题...")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            } else if let err = state.aiError {
                Text("AI 批改失败：\(err)")
                    .font(.caption)
                    .foregroundColor(.red)
            } else if let feedback = state.aiFeedback, !feedback.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    Label("AI 批改评语", systemImage: "sparkles")
                        .font(.caption.weight(.semibold))
                        .foregroundColor(.accentColor)
                    Text(feedback)
                        .font(.caption)
                        .foregroundColor(.primary)
                }
            }

            HStack(spacing: 8) {
                Button("0分") {
                    viewModel.setManualScore(0, for: item)
                    viewModel.syncRecordScore(to: storage)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Button("半分") {
                    viewModel.setManualScore(q.score / 2.0, for: item)
                    viewModel.syncRecordScore(to: storage)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Button("满分") {
                    viewModel.setManualScore(q.score, for: item)
                    viewModel.syncRecordScore(to: storage)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Spacer()

                if storage.isAIGradingReady && !state.shortAnswerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Button {
                        viewModel.triggerAIGrading(
                            for: item,
                            aiConfig: storage.aiConfig,
                            apiKey: storage.apiKey(for: storage.aiConfig.provider)
                        ) {
                            viewModel.syncRecordScore(to: storage)
                        }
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
        .padding(10)
        .background(Color.accentColor.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func earnedBadge(earned: Double?, maxScore: Double) -> some View {
        Group {
            if let earned {
                let isFull = earned + 0.001 >= maxScore
                let color: Color = isFull ? .green : (earned > 0 ? .orange : .red)
                Text("\(Question.formatScore(earned)) / \(Question.formatScore(maxScore)) 分")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundColor(color)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(color.opacity(0.13))
                    .clipShape(Capsule())
            } else {
                Text("待评分 · \(Question.formatScore(maxScore)) 分")
                    .font(.caption.weight(.medium))
                    .foregroundColor(.orange)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.orange.opacity(0.14))
                    .clipShape(Capsule())
            }
        }
    }

    private func userAnswerDisplay(question: Question, state: QuizAnswerState) -> String {
        switch question.type {
        case .singleChoice:
            return state.selectedLetters.sorted().first ?? "未作答"
        case .multipleChoice:
            let sorted = state.selectedLetters.sorted()
            return sorted.isEmpty ? "未作答" : sorted.joined(separator: "、")
        case .trueFalse:
            guard let val = state.selectedTrueFalse else { return "未作答" }
            return val ? "正确" : "错误"
        case .shortAnswer:
            let trimmed = state.shortAnswerText.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "未作答" : trimmed
        }
    }
}
