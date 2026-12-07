import Foundation
import SwiftUI

/// 题库隔离存储与全局配置管理
/// 每个题库作为独立 JSON 文件存储在 Documents/SimpleQuizData/Banks/<uuid>.json，彼此完全隔离
@MainActor
final class BankStorageManager: ObservableObject {
    @Published private(set) var banks: [QuestionBank] = []
    @Published var enabledBankIDs: Set<UUID> = [] {
        didSet { saveAppState() }
    }
    @Published var quizConfig: QuizConfig = QuizConfig() {
        didSet { saveAppState() }
    }
    @Published var aiConfig: AIConfig = AIConfig() {
        didSet { saveAppState() }
    }
    @Published private(set) var records: [QuizRecord] = []

    private let rootDirectory: URL
    private let banksDirectory: URL
    private let stateFileURL: URL
    private let recordsFileURL: URL
    private var isBootstrapping = false

    private struct PersistedAppState: Codable {
        var enabledBankIDs: [UUID]
        var quizConfig: QuizConfig
        var aiConfig: AIConfig
        var hasInitializedSamples: Bool
    }

    private var hasInitializedSamples = false

    init(baseDirectory: URL? = nil) {
        let base = baseDirectory ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        self.rootDirectory = base.appendingPathComponent("SimpleQuizData", isDirectory: true)
        self.banksDirectory = rootDirectory.appendingPathComponent("Banks", isDirectory: true)
        self.stateFileURL = rootDirectory.appendingPathComponent("app_state.json")
        self.recordsFileURL = rootDirectory.appendingPathComponent("quiz_records.json")

        ensureDirectoriesExist()
        loadAllData()
    }

    private func ensureDirectoriesExist() {
        let fm = FileManager.default
        try? fm.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        try? fm.createDirectory(at: banksDirectory, withIntermediateDirectories: true)
    }

    // MARK: - 加载与初始化

    private func loadAllData() {
        isBootstrapping = true
        defer { isBootstrapping = false }

        // 1. 加载隔离的题库文件
        let fm = FileManager.default
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        var loadedBanks: [QuestionBank] = []
        if let files = try? fm.contentsOfDirectory(at: banksDirectory, includingPropertiesForKeys: nil) {
            for fileURL in files where fileURL.pathExtension == "json" {
                if let data = try? Data(contentsOf: fileURL),
                   let bank = try? decoder.decode(QuestionBank.self, from: data) {
                    loadedBanks.append(bank)
                }
            }
        }
        banks = loadedBanks.sorted(by: { $0.createdAt > $1.createdAt })

        // 2. 加载应用状态
        if let stateData = try? Data(contentsOf: stateFileURL),
           let state = try? decoder.decode(PersistedAppState.self, from: stateData) {
            let existingIDs = Set(banks.map(\.id))
            enabledBankIDs = Set(state.enabledBankIDs).intersection(existingIDs)
            quizConfig = state.quizConfig
            aiConfig = state.aiConfig
            hasInitializedSamples = state.hasInitializedSamples
        }

        // 3. 首次启动载入两个隔离示例题库（仅默认启用第一个，方便用户即刻体验单选切换与多选合并）
        if !hasInitializedSamples && banks.isEmpty {
            let sample1 = TemplateGenerator.sampleComputerBank()
            let sample2 = TemplateGenerator.sampleGeneralKnowledgeBank()
            persistBankFile(sample1)
            persistBankFile(sample2)
            banks = [sample1, sample2]
            enabledBankIDs = [sample1.id]
            hasInitializedSamples = true
            saveAppStateForce()
        }

        // 4. 加载历史记录
        if let recData = try? Data(contentsOf: recordsFileURL),
           let loadedRecords = try? decoder.decode([QuizRecord].self, from: recData) {
            records = loadedRecords.sorted(by: { $0.date > $1.date })
        }
    }

    // MARK: - 题库隔离 CRUD

    private func bankFileURL(for id: UUID) -> URL {
        banksDirectory.appendingPathComponent("\(id.uuidString).json")
    }

    private func persistBankFile(_ bank: QuestionBank) {
        ensureDirectoriesExist()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(bank) {
            try? data.write(to: bankFileURL(for: bank.id), options: .atomic)
        }
    }

    func addBank(_ bank: QuestionBank, enableImmediately: Bool = true, exclusiveEnable: Bool = false) {
        persistBankFile(bank)
        banks.insert(bank, at: 0)
        if exclusiveEnable {
            enabledBankIDs = [bank.id]
        } else if enableImmediately {
            enabledBankIDs.insert(bank.id)
        }
        saveAppState()
    }

    func updateBank(_ updated: QuestionBank) {
        var bank = updated
        bank.updatedAt = Date()
        bank.hasExplanation = bank.questions.contains(where: { $0.explanation != nil })
        persistBankFile(bank)
        if let idx = banks.firstIndex(where: { $0.id == bank.id }) {
            banks[idx] = bank
        }
    }

    func renameBank(id: UUID, newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var bank = banks.first(where: { $0.id == id }) else { return }
        bank.name = trimmed
        updateBank(bank)
    }

    func deleteBank(id: UUID) {
        try? FileManager.default.removeItem(at: bankFileURL(for: id))
        banks.removeAll(where: { $0.id == id })
        enabledBankIDs.remove(id)
        saveAppState()
    }

    func loadSampleBanksAgain() {
        let s1 = TemplateGenerator.sampleComputerBank()
        let s2 = TemplateGenerator.sampleGeneralKnowledgeBank()
        addBank(s2, enableImmediately: false)
        addBank(s1, enableImmediately: true)
    }

    // MARK: - 按需切换 & 多选同时启用

    var enabledBanks: [QuestionBank] {
        banks.filter { enabledBankIDs.contains($0.id) }
    }

    func isBankEnabled(_ id: UUID) -> Bool {
        enabledBankIDs.contains(id)
    }

    /// 多选切换启用/关闭指定题库
    func toggleBankEnabled(_ id: UUID) {
        if enabledBankIDs.contains(id) {
            enabledBankIDs.remove(id)
        } else {
            enabledBankIDs.insert(id)
        }
    }

    /// 单选快速切换：仅启用当前题库（与其他题库完全隔离）
    func selectOnlyBank(_ id: UUID) {
        enabledBankIDs = [id]
    }

    func selectAllBanks() {
        enabledBankIDs = Set(banks.map(\.id))
    }

    func deselectAllBanks() {
        enabledBankIDs = []
    }

    // MARK: - 抽题与会话构建

    /// 获取当前已启用题库中符合题型筛选的所有候选题目
    func availableQuizItems(selectedTypes: Set<QuestionType>) -> [QuizQuestionItem] {
        let types = selectedTypes.isEmpty ? Set(QuestionType.allCases) : selectedTypes
        var items: [QuizQuestionItem] = []
        for bank in enabledBanks {
            for question in bank.questions where types.contains(question.type) {
                items.append(QuizQuestionItem(question: question, bankID: bank.id, bankName: bank.name))
            }
        }
        return items
    }

    /// 根据当前配置生成本次刷题列表（全部出现 或 随机抽选指定数量）
    func buildQuizItems(using config: QuizConfig? = nil) -> [QuizQuestionItem] {
        let cfg = config ?? quizConfig
        var pool = availableQuizItems(selectedTypes: cfg.selectedTypes)
        guard !pool.isEmpty else { return [] }

        switch cfg.drawMode {
        case .all:
            if cfg.shuffleOrder {
                pool.shuffle()
            }
            return pool
        case .randomCount:
            let count = min(max(1, cfg.drawCount), pool.count)
            pool.shuffle()
            return Array(pool.prefix(count))
        }
    }

    // MARK: - 答题历史记录

    func addRecord(_ record: QuizRecord) {
        records.insert(record, at: 0)
        if records.count > 100 {
            records = Array(records.prefix(100))
        }
        saveRecords()
    }

    func deleteRecords(at offsets: IndexSet) {
        records.remove(atOffsets: offsets)
        saveRecords()
    }

    func clearRecords() {
        records = []
        saveRecords()
    }

    // MARK: - AI API Key (Keychain)

    func apiKey(for provider: AIProviderPreset? = nil) -> String {
        KeychainHelper.load(for: provider ?? aiConfig.provider)
    }

    func saveAPIKey(_ key: String, for provider: AIProviderPreset? = nil) {
        KeychainHelper.save(apiKey: key, for: provider ?? aiConfig.provider)
        objectWillChange.send()
    }

    var isAIGradingReady: Bool {
        aiConfig.isEnabled && !apiKey(for: aiConfig.provider).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - 持久化辅助

    private func saveAppState() {
        guard !isBootstrapping else { return }
        saveAppStateForce()
    }

    private func saveAppStateForce() {
        ensureDirectoriesExist()
        let state = PersistedAppState(
            enabledBankIDs: Array(enabledBankIDs),
            quizConfig: quizConfig,
            aiConfig: aiConfig,
            hasInitializedSamples: hasInitializedSamples
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(state) {
            try? data.write(to: stateFileURL, options: .atomic)
        }
    }

    private func saveRecords() {
        ensureDirectoriesExist()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(records) {
            try? data.write(to: recordsFileURL, options: .atomic)
        }
    }
}
