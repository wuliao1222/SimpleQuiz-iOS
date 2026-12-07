import SwiftUI

/// 新增或编辑单道题目
struct QuestionEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let existingQuestion: Question?
    let onSave: (Question) -> Void

    @State private var stem: String
    @State private var type: QuestionType
    @State private var options: [String]
    @State private var selectedChoiceAnswers: Set<String>
    @State private var trueFalseAnswer: Bool
    @State private var shortAnswerText: String
    @State private var scoreText: String
    @State private var explanation: String

    init(existingQuestion: Question? = nil, onSave: @escaping (Question) -> Void) {
        self.existingQuestion = existingQuestion
        self.onSave = onSave

        let q = existingQuestion
        _stem = State(initialValue: q?.stem ?? "")
        let initialType = q?.type ?? .singleChoice
        _type = State(initialValue: initialType)

        if let q, !q.options.isEmpty {
            _options = State(initialValue: q.options.enumerated().map { idx, text in
                Question.cleanedOptionText(text, letter: Question.optionLetter(at: idx))
            })
        } else {
            _options = State(initialValue: ["", "", "", ""])
        }

        _selectedChoiceAnswers = State(initialValue: q?.normalizedChoiceAnswerLetters ?? ["A"])
        _trueFalseAnswer = State(initialValue: q?.normalizedTrueFalseAnswer ?? true)
        _shortAnswerText = State(initialValue: initialType == .shortAnswer ? (q?.answer ?? "") : "")
        _scoreText = State(initialValue: q.map { $0.formattedScore } ?? "2")
        _explanation = State(initialValue: q?.explanation ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("基本参数（必选）") {
                    Picker("题目类型", selection: $type) {
                        ForEach(QuestionType.allCases) { item in
                            Text(item.displayName).tag(item)
                        }
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("题目")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        TextEditor(text: $stem)
                            .frame(minHeight: 80)
                    }

                    HStack {
                        Text("分值")
                        Spacer()
                        TextField("如 2", text: $scoreText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 90)
                        Text("分")
                            .foregroundColor(.secondary)
                    }
                }

                // 选项与答案区
                switch type {
                case .singleChoice, .multipleChoice:
                    Section {
                        ForEach(options.indices, id: \.self) { idx in
                            let letter = Question.optionLetter(at: idx)
                            let isSelected = selectedChoiceAnswers.contains(letter)
                            HStack(spacing: 10) {
                                Button {
                                    toggleAnswerLetter(letter)
                                } label: {
                                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundColor(isSelected ? .green : .secondary)
                                }
                                .buttonStyle(.plain)

                                Text("\(letter).")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(.secondary)
                                    .frame(width: 22, alignment: .leading)

                                TextField("输入选项 \(letter) 内容", text: $options[idx])
                            }
                        }
                        .onDelete { offsets in
                            if options.count > 2 {
                                options.remove(atOffsets: offsets)
                                normalizeSelectedAnswers()
                            }
                        }

                        if options.count < 8 {
                            Button {
                                options.append("")
                            } label: {
                                Label("添加选项", systemImage: "plus.circle")
                            }
                        }
                    } header: {
                        Text(type == .singleChoice ? "选项与正确答案（点击左侧圆圈设答案）" : "选项与正确答案（可多选左侧圆圈）")
                    }

                case .trueFalse:
                    Section("正确答案") {
                        Picker("判断题答案", selection: $trueFalseAnswer) {
                            Text("正确").tag(true)
                            Text("错误").tag(false)
                        }
                        .pickerStyle(.segmented)
                    }

                case .shortAnswer:
                    Section("参考答案") {
                        TextEditor(text: $shortAnswerText)
                            .frame(minHeight: 90)
                    }
                }

                Section("题目解析（可选）") {
                    TextEditor(text: $explanation)
                        .frame(minHeight: 70)
                }
            }
            .navigationTitle(existingQuestion == nil ? "新增题目" : "编辑题目")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        saveQuestion()
                    }
                    .fontWeight(.semibold)
                    .disabled(!isValid)
                }
            }
            .onChange(of: type) { newType in
                if newType == .singleChoice, selectedChoiceAnswers.count > 1, let first = selectedChoiceAnswers.sorted().first {
                    selectedChoiceAnswers = [first]
                }
            }
        }
    }

    private var isValid: Bool {
        let trimmedStem = stem.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedStem.isEmpty else { return false }
        guard let score = Double(scoreText.trimmingCharacters(in: .whitespaces)), score > 0 else { return false }

        switch type {
        case .singleChoice, .multipleChoice:
            let nonEmpty = options.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            return nonEmpty.count >= 2 && !selectedChoiceAnswers.isEmpty
        case .trueFalse:
            return true
        case .shortAnswer:
            return !shortAnswerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    private func toggleAnswerLetter(_ letter: String) {
        if type == .singleChoice {
            selectedChoiceAnswers = [letter]
        } else {
            if selectedChoiceAnswers.contains(letter) {
                selectedChoiceAnswers.remove(letter)
            } else {
                selectedChoiceAnswers.insert(letter)
            }
        }
    }

    private func normalizeSelectedAnswers() {
        let validLetters = Set(options.indices.map { Question.optionLetter(at: $0) })
        selectedChoiceAnswers = selectedChoiceAnswers.intersection(validLetters)
    }

    private func saveQuestion() {
        let trimmedStem = stem.trimmingCharacters(in: .whitespacesAndNewlines)
        let score = Double(scoreText.trimmingCharacters(in: .whitespaces)) ?? 2
        let trimmedExp = explanation.trimmingCharacters(in: .whitespacesAndNewlines)

        let finalOptions: [String]
        let finalAnswer: String

        switch type {
        case .singleChoice, .multipleChoice:
            var keptOptions: [String] = []
            var remappedAnswers: [String] = []
            for (idx, raw) in options.enumerated() {
                let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                let oldLetter = Question.optionLetter(at: idx)
                let newLetter = Question.optionLetter(at: keptOptions.count)
                keptOptions.append("\(newLetter). \(text)")
                if selectedChoiceAnswers.contains(oldLetter) {
                    remappedAnswers.append(newLetter)
                }
            }
            finalOptions = keptOptions
            finalAnswer = remappedAnswers.isEmpty ? "A" : remappedAnswers.joined()
        case .trueFalse:
            finalOptions = []
            finalAnswer = trueFalseAnswer ? "正确" : "错误"
        case .shortAnswer:
            finalOptions = []
            finalAnswer = shortAnswerText.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let question = Question(
            id: existingQuestion?.id ?? UUID(),
            stem: trimmedStem,
            type: type,
            options: finalOptions,
            answer: finalAnswer,
            score: score,
            explanation: trimmedExp.isEmpty ? nil : trimmedExp
        )
        onSave(question)
        dismiss()
    }
}
