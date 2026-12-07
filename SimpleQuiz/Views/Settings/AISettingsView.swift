import SwiftUI

/// 简答题 AI 判分配置页：支持主流大模型平台预设与自定义兼容接口，API Key 加密存入 iOS Keychain
struct AISettingsView: View {
    @EnvironmentObject private var storage: BankStorageManager

    @State private var apiKeyDraft: String = ""
    @State private var showKeyPlaintext: Bool = false
    @State private var isTesting: Bool = false
    @State private var testResultMessage: String?
    @State private var testSucceeded: Bool = false

    private var currentProvider: AIProviderPreset {
        storage.aiConfig.provider
    }

    var body: some View {
        Form {
            Section {
                Toggle("启用 AI 简答题批改", isOn: $storage.aiConfig.isEnabled)
            } footer: {
                Text("开启并填入 API Key 后，简答题将自动调用所选模型按参考答案和分值进行打分并给出评语；未启用或离线时仍可手动评分。")
            }

            Section {
                Picker("服务商", selection: Binding(
                    get: { storage.aiConfig.provider },
                    set: { newProvider in
                        // 先保存当前服务商的 Key
                        storage.saveAPIKey(apiKeyDraft, for: storage.aiConfig.provider)
                        storage.aiConfig.provider = newProvider
                        storage.aiConfig.baseURL = newProvider.defaultBaseURL
                        storage.aiConfig.model = newProvider.defaultModel
                        apiKeyDraft = storage.apiKey(for: newProvider)
                        testResultMessage = nil
                    }
                )) {
                    ForEach(AIProviderPreset.allCases) { preset in
                        Text(preset.displayName).tag(preset)
                    }
                }

                if currentProvider == .custom {
                    Picker("接口协议", selection: $storage.aiConfig.customProtocol) {
                        ForEach(AIAPIProtocol.allCases) { proto in
                            Text(proto.displayName).tag(proto)
                        }
                    }
                }

                // API Key 输入（加密保存在 Keychain）
                HStack(spacing: 8) {
                    if showKeyPlaintext {
                        TextField(currentProvider.keyPlaceholder, text: $apiKeyDraft)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(.subheadline, design: .monospaced))
                    } else {
                        SecureField(currentProvider.keyPlaceholder, text: $apiKeyDraft)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(.subheadline, design: .monospaced))
                    }

                    Button {
                        showKeyPlaintext.toggle()
                    } label: {
                        Image(systemName: showKeyPlaintext ? "eye.slash" : "eye")
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                // API Base URL
                VStack(alignment: .leading, spacing: 4) {
                    Text("接口地址 (Base URL)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    TextField("https://...", text: $storage.aiConfig.baseURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .font(.system(.caption, design: .monospaced))
                }

                // 模型名称 + 常用模型快捷选项
                VStack(alignment: .leading, spacing: 8) {
                    Text("模型名称 (Model)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    TextField(currentProvider.defaultModel, text: $storage.aiConfig.model)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.subheadline, design: .monospaced))

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(currentProvider.suggestedModels, id: \.self) { model in
                                let selected = storage.aiConfig.model == model
                                Button(model) {
                                    storage.aiConfig.model = model
                                }
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(selected ? Color.accentColor : Color(.tertiarySystemFill))
                                .foregroundColor(selected ? .white : .primary)
                                .clipShape(Capsule())
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(.vertical, 2)
            } header: {
                Text("模型与密钥配置")
            } footer: {
                Text(currentProvider.helperNote)
            }

            Section("批改偏好") {
                Picker("评分严格度", selection: $storage.aiConfig.strictness) {
                    ForEach(GradingStrictness.allCases) { level in
                        Text(level.displayName).tag(level)
                    }
                }
                .pickerStyle(.segmented)

                VStack(alignment: .leading, spacing: 4) {
                    Text("补充批改要求（可选）")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    TextField("例如：偏重核心公式，错别字不扣分", text: $storage.aiConfig.customGradingPrompt)
                        .font(.subheadline)
                }
            }

            Section {
                Button {
                    runConnectionTest()
                } label: {
                    HStack {
                        if isTesting {
                            ProgressView()
                                .padding(.trailing, 4)
                            Text("正在测试连接...")
                        } else {
                            Label("测试 API 连接", systemImage: "bolt.horizontal.circle")
                        }
                        Spacer()
                    }
                }
                .disabled(isTesting || apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                if let testResultMessage {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: testSucceeded ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundColor(testSucceeded ? .green : .red)
                        Text(testResultMessage)
                            .font(.caption)
                            .foregroundColor(testSucceeded ? .green : .red)
                    }
                }

                if !apiKeyDraft.isEmpty {
                    Button("清除当前服务商 API Key", role: .destructive) {
                        apiKeyDraft = ""
                        storage.saveAPIKey("", for: currentProvider)
                        testResultMessage = nil
                    }
                }
            } header: {
                Text("连通性校验")
            }
        }
        .navigationTitle("AI 批改配置")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            apiKeyDraft = storage.apiKey(for: currentProvider)
        }
        .onChange(of: apiKeyDraft) { newValue in
            storage.saveAPIKey(newValue, for: currentProvider)
        }
    }

    private func runConnectionTest() {
        storage.saveAPIKey(apiKeyDraft, for: currentProvider)
        isTesting = true
        testResultMessage = nil

        let cfg = storage.aiConfig
        let key = apiKeyDraft
        Task {
            do {
                let message = try await AIGradingService.testConnection(config: cfg, apiKey: key)
                await MainActor.run {
                    isTesting = false
                    testSucceeded = true
                    testResultMessage = message
                }
            } catch {
                await MainActor.run {
                    isTesting = false
                    testSucceeded = false
                    testResultMessage = error.localizedDescription
                }
            }
        }
    }
}
