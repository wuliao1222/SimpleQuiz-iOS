import Foundation

/// AI API 通信协议类型
enum AIAPIProtocol: String, Codable, CaseIterable, Identifiable {
    case openAICompatible = "openai_compatible"
    case anthropic = "anthropic"
    case gemini = "gemini"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .openAICompatible: return "OpenAI 兼容格式"
        case .anthropic: return "Anthropic Messages 格式"
        case .gemini: return "Google Gemini 原生格式"
        }
    }
}

/// 主流 AI 服务商预设
enum AIProviderPreset: String, Codable, CaseIterable, Identifiable {
    case deepSeek = "deepseek"
    case openAI = "openai"
    case qwen = "qwen"
    case zhipu = "zhipu"
    case kimi = "kimi"
    case doubao = "doubao"
    case gemini = "gemini"
    case claude = "claude"
    case custom = "custom"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .deepSeek: return "DeepSeek"
        case .openAI: return "OpenAI (ChatGPT)"
        case .qwen: return "通义千问 (阿里云百炼)"
        case .zhipu: return "智谱清言 (GLM)"
        case .kimi: return "Kimi (月之暗面)"
        case .doubao: return "豆包 (火山方舟)"
        case .gemini: return "Google Gemini"
        case .claude: return "Anthropic Claude"
        case .custom: return "自定义 OpenAI 兼容 API"
        }
    }

    var apiProtocol: AIAPIProtocol {
        switch self {
        case .claude: return .anthropic
        case .gemini: return .gemini
        default: return .openAICompatible
        }
    }

    var defaultBaseURL: String {
        switch self {
        case .deepSeek: return "https://api.deepseek.com/v1"
        case .openAI: return "https://api.openai.com/v1"
        case .qwen: return "https://dashscope.aliyuncs.com/compatible-mode/v1"
        case .zhipu: return "https://open.bigmodel.cn/api/paas/v4"
        case .kimi: return "https://api.moonshot.cn/v1"
        case .doubao: return "https://ark.cn-beijing.volces.com/api/v3"
        case .gemini: return "https://generativelanguage.googleapis.com/v1beta"
        case .claude: return "https://api.anthropic.com/v1/messages"
        case .custom: return "https://api.siliconflow.cn/v1"
        }
    }

    var defaultModel: String {
        switch self {
        case .deepSeek: return "deepseek-chat"
        case .openAI: return "gpt-4o-mini"
        case .qwen: return "qwen-plus"
        case .zhipu: return "glm-4-flash"
        case .kimi: return "moonshot-v1-8k"
        case .doubao: return "doubao-1-5-pro-32k-250115"
        case .gemini: return "gemini-2.5-flash"
        case .claude: return "claude-sonnet-4-20250514"
        case .custom: return "Qwen/Qwen2.5-7B-Instruct"
        }
    }

    var suggestedModels: [String] {
        switch self {
        case .deepSeek: return ["deepseek-chat", "deepseek-reasoner"]
        case .openAI: return ["gpt-4o-mini", "gpt-4o", "gpt-4.1-mini"]
        case .qwen: return ["qwen-plus", "qwen-turbo", "qwen-max"]
        case .zhipu: return ["glm-4-flash", "glm-4-plus", "glm-4-air"]
        case .kimi: return ["moonshot-v1-8k", "moonshot-v1-32k", "kimi-k2-0711-preview"]
        case .doubao: return ["doubao-1-5-pro-32k-250115", "doubao-seed-1-6-250615"]
        case .gemini: return ["gemini-2.5-flash", "gemini-2.5-pro", "gemini-2.0-flash"]
        case .claude: return ["claude-sonnet-4-20250514", "claude-3-5-haiku-latest"]
        case .custom: return ["deepseek-ai/DeepSeek-V3", "Qwen/Qwen2.5-7B-Instruct", "gpt-4o-mini"]
        }
    }

    var keyPlaceholder: String {
        switch self {
        case .claude: return "sk-ant-..."
        case .gemini: return "AIza..."
        default: return "sk-..."
        }
    }

    var helperNote: String {
        switch self {
        case .doubao:
            return "火山方舟可填写模型名或控制台创建的推理接入点 ID（ep-xxx）。"
        case .custom:
            return "支持硅基流动、OpenRouter、OneAPI、Ollama 等任意 OpenAI 兼容接口。"
        case .gemini:
            return "请在 Google AI Studio 获取 API Key。"
        default:
            return "API Key 仅加密保存在本机 iOS 钥匙串中，不会上传至第三方服务器。"
        }
    }
}

/// AI 批改严格度
enum GradingStrictness: String, Codable, CaseIterable, Identifiable {
    case strict = "strict"
    case balanced = "balanced"
    case lenient = "lenient"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .strict: return "严格"
        case .balanced: return "适中"
        case .lenient: return "宽松"
        }
    }

    var promptInstruction: String {
        switch self {
        case .strict:
            return "批改标准：严格。必须准确覆盖参考答案的关键要点与专业表述，缺少核心要点需明显扣分。"
        case .balanced:
            return "批改标准：适中。按参考答案的核心得分点给分，允许同义表达，部分答对按比例给分。"
        case .lenient:
            return "批改标准：宽松。只要考生理解核心思路且方向正确即可给较高分，对细节措辞不苛求。"
        }
    }
}

/// AI 批改配置（不含明文 Key，Key 存在 Keychain 中）
struct AIConfig: Codable, Equatable {
    var isEnabled: Bool = false
    var provider: AIProviderPreset = .deepSeek
    var baseURL: String = AIProviderPreset.deepSeek.defaultBaseURL
    var model: String = AIProviderPreset.deepSeek.defaultModel
    var customProtocol: AIAPIProtocol = .openAICompatible
    var strictness: GradingStrictness = .balanced
    var customGradingPrompt: String = ""

    var effectiveProtocol: AIAPIProtocol {
        provider == .custom ? customProtocol : provider.apiProtocol
    }
}

/// AI 简答题批改结果
struct AIGradeResult: Equatable, Codable {
    let score: Double
    let feedback: String
}
