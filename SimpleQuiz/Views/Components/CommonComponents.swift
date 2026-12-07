import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let simpleQuizXLSX: UTType =
        UTType(filenameExtension: "xlsx")
        ?? UTType("org.openxmlformats.spreadsheetml.sheet")
        ?? .data

    static var simpleQuizImportTypes: [UTType] {
        [.simpleQuizXLSX, .commaSeparatedText, .json, .plainText]
    }
}

/// 极简题型胶囊标签
struct QuestionTypeBadge: View {
    let type: QuestionType

    private var tintColor: Color {
        switch type {
        case .singleChoice: return .accentColor
        case .multipleChoice: return .purple
        case .trueFalse: return .teal
        case .shortAnswer: return .orange
        }
    }

    var body: some View {
        Text(type.displayName)
            .font(.caption.weight(.medium))
            .foregroundColor(tintColor)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(tintColor.opacity(0.12))
            .clipShape(Capsule())
    }
}

/// 极简分值标签
struct ScoreBadge: View {
    let score: Double

    var body: some View {
        Text("\(Question.formatScore(score)) 分")
            .font(.caption.weight(.medium))
            .foregroundColor(.secondary)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color(.tertiarySystemFill))
            .clipShape(Capsule())
    }
}

/// 简洁 Apple 风格空状态视图（兼容 iOS 16+）
struct MinimalEmptyStateView: View {
    let icon: String
    let title: String
    let message: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 40, weight: .light))
                .foregroundColor(.secondary.opacity(0.75))

            Text(title)
                .font(.headline)
                .foregroundColor(.primary)

            Text(message)
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)

            if let actionTitle, let action {
                Button(action: action) {
                    Text(actionTitle)
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Color.accentColor)
                        .foregroundColor(.white)
                        .clipShape(Capsule())
                }
                .padding(.top, 4)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 44)
    }
}
