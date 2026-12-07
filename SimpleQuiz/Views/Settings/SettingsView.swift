import SwiftUI

/// 设置页
struct SettingsView: View {
    @EnvironmentObject private var storage: BankStorageManager

    @State private var showClearRecordsAlert = false

    private var totalQuestionsAcrossAllBanks: Int {
        storage.banks.reduce(0) { $0 + $1.questions.count }
    }

    var body: some View {
        NavigationStack {
            Form {
                // 1. AI 简答题批改入口
                Section("简答题 AI 批改") {
                    NavigationLink {
                        AISettingsView()
                    } label: {
                        HStack {
                            Label("AI 接口与密钥配置", systemImage: "sparkles")
                            Spacer()
                            if storage.isAIGradingReady {
                                Text(storage.aiConfig.provider.displayName)
                                    .font(.caption)
                                    .foregroundColor(.green)
                            } else {
                                Text("未启用")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                }

                // 2. 格式说明与模板
                Section("题库导入") {
                    NavigationLink {
                        FormatGuideView()
                    } label: {
                        Label("导入格式说明与模板导出", systemImage: "doc.text")
                    }
                }

                // 3. 数据统计与管理
                Section("本地数据") {
                    HStack {
                        Text("隔离题库数量")
                        Spacer()
                        Text("\(storage.banks.count) 个")
                            .foregroundColor(.secondary)
                    }

                    HStack {
                        Text("累计题目总数")
                        Spacer()
                        Text("\(totalQuestionsAcrossAllBanks) 题")
                            .foregroundColor(.secondary)
                    }

                    HStack {
                        Text("历史练习记录")
                        Spacer()
                        Text("\(storage.records.count) 条")
                            .foregroundColor(.secondary)
                    }

                    if !storage.records.isEmpty {
                        Button("清空历史练习记录", role: .destructive) {
                            showClearRecordsAlert = true
                        }
                    }
                }

                // 4. 关于
                Section("关于") {
                    HStack {
                        Text("应用名称")
                        Spacer()
                        Text("简题 SimpleQuiz")
                            .foregroundColor(.secondary)
                    }
                    HStack {
                        Text("版本")
                        Spacer()
                        Text("1.0.0")
                            .foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle("设置")
            .alert("清空历史记录？", isPresented: $showClearRecordsAlert) {
                Button("取消", role: .cancel) {}
                Button("确认清空", role: .destructive) {
                    storage.clearRecords()
                }
            } message: {
                Text("仅清空答题历史记录，不会删除已导入的题库。")
            }
        }
    }
}
