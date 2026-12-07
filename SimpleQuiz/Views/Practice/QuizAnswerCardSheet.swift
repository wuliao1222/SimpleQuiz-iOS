import SwiftUI

/// 答题卡弹窗：快速查看作答进度并跳转到任意题目
struct QuizAnswerCardSheet: View {
    @ObservedObject var viewModel: QuizSessionViewModel
    @Environment(\.dismiss) private var dismiss

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 5)

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // 状态图例
                    HStack(spacing: 16) {
                        if viewModel.revealMode == .immediate {
                            legendDot(color: .green, title: "满分")
                            legendDot(color: .orange, title: "部分/待评")
                            legendDot(color: .red, title: "答错")
                            legendDot(color: Color(.tertiarySystemFill), title: "未答")
                        } else {
                            legendDot(color: .accentColor, title: "已作答")
                            legendDot(color: Color(.tertiarySystemFill), title: "未作答")
                        }
                    }
                    .font(.caption)
                    .foregroundColor(.secondary)

                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(Array(viewModel.items.enumerated()), id: \.element.id) { index, item in
                            let style = cellStyle(for: item)
                            let isCurrent = index == viewModel.currentIndex

                            Button {
                                viewModel.jump(to: index)
                                dismiss()
                            } label: {
                                Text("\(index + 1)")
                                    .font(.subheadline.weight(.semibold).monospacedDigit())
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 44)
                                    .background(style.background)
                                    .foregroundColor(style.foreground)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .stroke(isCurrent ? Color.accentColor : Color.clear, lineWidth: 2)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .padding()
            }
            .navigationTitle("答题卡（\(viewModel.answeredCount)/\(viewModel.items.count)）")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }

    private func legendDot(color: Color, title: String) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 9, height: 9)
            Text(title)
        }
    }

    private func cellStyle(for item: QuizQuestionItem) -> (background: Color, foreground: Color) {
        let state = viewModel.state(for: item.id)

        if viewModel.revealMode == .immediate && state.isRevealed {
            if let score = state.earnedScore {
                if score + 0.001 >= item.question.score {
                    return (Color.green.opacity(0.18), .green)
                } else if score > 0 {
                    return (Color.orange.opacity(0.2), .orange)
                } else {
                    return (Color.red.opacity(0.16), .red)
                }
            } else {
                return (Color.orange.opacity(0.16), .orange)
            }
        }

        if state.hasUserInput(for: item.question.type) {
            return (Color.accentColor.opacity(0.16), .accentColor)
        }

        return (Color(.tertiarySystemFill), .secondary)
    }
}
