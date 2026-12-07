import SwiftUI

/// 首页快速切换题库弹窗（支持单选隔离切换或多选同时启用）
struct BankQuickPickerSheet: View {
    @EnvironmentObject private var storage: BankStorageManager
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if storage.banks.isEmpty {
                    MinimalEmptyStateView(
                        icon: "books.vertical",
                        title: "暂无题库",
                        message: "请先在「题库」页面导入 Excel / CSV / JSON 题库。"
                    )
                    .listRowBackground(Color.clear)
                } else {
                    Section {
                        ForEach(storage.banks) { bank in
                            let isEnabled = storage.isBankEnabled(bank.id)
                            let isOnly = isEnabled && storage.enabledBankIDs.count == 1

                            HStack(spacing: 12) {
                                Button {
                                    withAnimation(.easeInOut(duration: 0.15)) {
                                        storage.toggleBankEnabled(bank.id)
                                    }
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: isEnabled ? "checkmark.circle.fill" : "circle")
                                            .font(.title3)
                                            .foregroundColor(isEnabled ? .accentColor : .secondary.opacity(0.6))

                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(bank.name)
                                                .font(.body.weight(.medium))
                                                .foregroundColor(.primary)
                                            Text("\(bank.questions.count) 题 · \(bank.typeSummary)")
                                                .font(.caption)
                                                .foregroundColor(.secondary)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if !isOnly {
                                    Button {
                                        storage.selectOnlyBank(bank.id)
                                        dismiss()
                                    } label: {
                                        Text("仅用此库")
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
                            .padding(.vertical, 2)
                        }
                    } header: {
                        Text("勾选可多题库同时启用，点击「仅用此库」单库切换")
                    }

                    Section {
                        HStack {
                            Button("全选所有题库") {
                                storage.selectAllBanks()
                            }
                            Spacer()
                            Button("清空选择", role: .destructive) {
                                storage.deselectAllBanks()
                            }
                        }
                        .font(.subheadline)
                    }
                }
            }
            .navigationTitle("选择启用题库")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
    }
}
