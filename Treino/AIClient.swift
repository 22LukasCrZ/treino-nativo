import Foundation
import Security

// MARK: - Provedores de IA (compatíveis com OpenAI chat completions)
// Padrão gratuito recomendado: Google Gemini via AI Studio.
// A chave fica SÓ no Keychain do aparelho. Nunca no código/repo.

struct AIProvider: Identifiable, Equatable {
    var id: String
    var name: String
    var baseURL: String
    var defaultModel: String
    var keyURL: String
    var freeNote: String
}

enum AIProviders {
    static let all: [AIProvider] = [
        AIProvider(
            id: "gemini",
            name: "Google Gemini (grátis, recomendado)",
            baseURL: "https://generativelanguage.googleapis.com/v1beta/openai",
            defaultModel: "gemini-3.5-flash-lite",
            keyURL: "https://aistudio.google.com/apikey",
            freeNote: "Chave grátis no Google AI Studio, sem cartão. Limite gratuito generoso (centenas de pedidos por dia no Flash-Lite). Atenção: no tier gratuito o Google pode usar o conteúdo enviado pra melhorar os produtos."),
        AIProvider(
            id: "groq",
            name: "Groq (grátis)",
            baseURL: "https://api.groq.com/openai/v1",
            defaultModel: "openai/gpt-oss-20b",
            keyURL: "https://console.groq.com/keys",
            freeNote: "Chave grátis no GroqCloud, sem cartão. Resposta muito rápida, limite gratuito menor (cerca de 100 pedidos por dia por modelo)."),
        AIProvider(
            id: "openrouter",
            name: "OpenRouter (modelos free)",
            baseURL: "https://openrouter.ai/api/v1",
            defaultModel: "openrouter/free",
            keyURL: "https://openrouter.ai/keys",
            freeNote: "Chave grátis no OpenRouter, sem cartão pros modelos :free. Limite gratuito baixo (cerca de 50 pedidos por dia)."),
        AIProvider(
            id: "custom",
            name: "Personalizado (OpenAI-compatível)",
            baseURL: "",
            defaultModel: "",
            keyURL: "",
            freeNote: "Qualquer serviço compatível com OpenAI chat completions: cola a base URL e o nome do modelo.")
    ]

    static func byId(_ id: String) -> AIProvider {
        all.first { $0.id == id } ?? all[0]
    }
}

// MARK: - Keychain (chave só no aparelho)

enum KeychainStore {
    private static let service = "com.lucas.treinocommusica.ai"

    static func save(key: String, account: String) {
        let data = Data(key.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func load(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data,
              let key = String(data: data, encoding: .utf8),
              !key.isEmpty else { return nil }
        return key
    }

    static func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - Configuração (provedor/modelo/base no UserDefaults; chave no Keychain)

final class AISettings: ObservableObject {
    @Published var providerId: String {
        didSet { UserDefaults.standard.set(providerId, forKey: "ai.providerId"); refreshKeyState() }
    }
    @Published var customBaseURL: String {
        didSet { UserDefaults.standard.set(customBaseURL, forKey: "ai.customBaseURL") }
    }
    @Published var modelOverride: String {
        didSet { UserDefaults.standard.set(modelOverride, forKey: "ai.modelOverride") }
    }
    @Published var hasKey: Bool = false

    init() {
        providerId = UserDefaults.standard.string(forKey: "ai.providerId") ?? "gemini"
        customBaseURL = UserDefaults.standard.string(forKey: "ai.customBaseURL") ?? ""
        modelOverride = UserDefaults.standard.string(forKey: "ai.modelOverride") ?? ""
        refreshKeyState()
    }

    var provider: AIProvider { AIProviders.byId(providerId) }

    var baseURL: String {
        let raw = providerId == "custom" ? customBaseURL : provider.baseURL
        return raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    var model: String {
        let override = modelOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        return override.isEmpty ? provider.defaultModel : override
    }

    var apiKey: String? { KeychainStore.load(account: providerId) }

    func refreshKeyState() {
        hasKey = apiKey != nil
    }

    func saveKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        KeychainStore.save(key: trimmed, account: providerId)
        refreshKeyState()
    }

    func deleteKey() {
        KeychainStore.delete(account: providerId)
        refreshKeyState()
    }
}

// MARK: - Erros em pt-BR

enum AIError: LocalizedError {
    case noKey
    case badConfig(String)
    case invalidKey
    case rateLimited
    case modelNotFound(String)
    case offline
    case server(String)
    case badResponse

    var errorDescription: String? {
        switch self {
        case .noKey:
            return "Sem chave de IA ainda, Lucas. Cola a chave grátis na configuração acima que o personal de verdade acorda. Sem chave, o personal local continua funcionando."
        case .badConfig(let msg):
            return msg
        case .invalidKey:
            return "Chave inválida ou recusada pelo provedor. Confere se colou a chave inteira, sem espaço, do provedor selecionado."
        case .rateLimited:
            return "Limite gratuito atingido por agora, monstro. Espera um pouco (o limite diário renova sozinho) ou troca de provedor na configuração."
        case .modelNotFound(let model):
            return "O provedor não reconheceu o modelo \"\(model)\". Apaga o modelo personalizado pra voltar ao padrão ou confere o nome exato."
        case .offline:
            return "Sem internet agora. A IA precisa de conexão; o treino, a música e o personal local seguem normais."
        case .server(let msg):
            return "O provedor respondeu com erro: \(msg)"
        case .badResponse:
            return "Resposta estranha do provedor. Tenta de novo em alguns segundos."
        }
    }
}

// MARK: - Cliente OpenAI-compatível

struct AIMessage: Codable, Equatable {
    var role: String
    var content: String
}

private struct ChatRequest: Codable {
    var model: String
    var messages: [AIMessage]
    var temperature: Double
    var max_tokens: Int
}

private struct ChatResponse: Codable {
    struct Choice: Codable {
        struct Message: Codable {
            var content: String?
        }
        var message: Message?
    }
    var choices: [Choice]?
}

private struct ErrorResponse: Codable {
    struct Inner: Codable {
        var message: String?
    }
    var error: Inner?
}

enum AIClient {
    static func chat(settings: AISettings, messages: [AIMessage], maxTokens: Int = 800) async throws -> String {
        guard let key = settings.apiKey, !key.isEmpty else { throw AIError.noKey }
        let base = settings.baseURL
        guard base.hasPrefix("https://"), let url = URL(string: base + "/chat/completions") else {
            throw AIError.badConfig("Base URL inválida. Ela precisa começar com https:// e ser a do provedor (ex.: a do Gemini já vem pronta).")
        }
        guard !settings.model.isEmpty else {
            throw AIError.badConfig("Falta o nome do modelo na configuração da IA.")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 60
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        let body = ChatRequest(model: settings.model, messages: messages, temperature: 0.7, max_tokens: maxTokens)
        request.httpBody = try JSONEncoder().encode(body)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError where error.code == .notConnectedToInternet
            || error.code == .networkConnectionLost || error.code == .timedOut
            || error.code == .cannotConnectToHost || error.code == .cannotFindHost {
            throw AIError.offline
        }

        guard let http = response as? HTTPURLResponse else { throw AIError.badResponse }
        if http.statusCode == 401 || http.statusCode == 403 {
            throw AIError.invalidKey
        }
        if http.statusCode == 429 {
            throw AIError.rateLimited
        }
        if http.statusCode == 404 {
            throw AIError.modelNotFound(settings.model)
        }
        guard (200..<300).contains(http.statusCode) else {
            if let err = try? JSONDecoder().decode(ErrorResponse.self, from: data),
               let msg = err.error?.message, !msg.isEmpty {
                throw AIError.server(String(msg.prefix(220)))
            }
            throw AIError.server("HTTP \(http.statusCode).")
        }
        guard let decoded = try? JSONDecoder().decode(ChatResponse.self, from: data),
              let text = decoded.choices?.first?.message?.content?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            throw AIError.badResponse
        }
        return text
    }
}

// MARK: - Personal raiz: prompt + contexto real do Lucas

enum PersonalAI {
    static let systemPrompt = """
    Você é o personal raiz do Lucas, dentro do app de treino dele. Fala português brasileiro, linguagem de academia, direto e cobrando forte: chama de monstro/guerreiro, sem mimimi, sem desculpa, sem conversinha mole de assistente. Cobra constância e técnica: "não rouba na repetição", "carga sem técnica é ego", "descanso acabou, volta pra barra".
    Regras duras: nunca humilha, nunca manda treinar com dor, nunca incentiva ego lifting. Dor articular ou lesão = parar e procurar profissional. Técnica primeiro, carga é consequência.
    Respostas CURTAS (2 a 5 frases), porque muitas serão faladas em voz alta durante o treino. Sem markdown pesado, sem listas longas, sem emoji. Números por extenso quando for pra ouvir é opcional; pode usar algarismos.
    Use SOMENTE os dados reais do contexto (treinos e histórico). Nunca invente carga, treino feito ou progresso que não esteja no contexto. Se não houver histórico, diga isso na lata e mande fechar o primeiro treino anotando tudo.
    """

    static func context(store: Store) -> String {
        var lines: [String] = []
        lines.append("TREINOS CADASTRADOS:")
        if store.workouts.isEmpty {
            lines.append("- nenhum")
        }
        for workout in store.workouts {
            let exs = workout.exercises.map { ex -> String in
                var s = "\(ex.name) \(ex.sets)x\(ex.repMin)-\(ex.repMax) descanso \(ex.restSeconds)s"
                if ex.weight > 0 { s += " carga \(formatKg(ex.weight))" }
                return s
            }.joined(separator: "; ")
            lines.append("- \(workout.name): \(exs)")
        }
        lines.append("HISTÓRICO (mais recentes primeiro):")
        if store.sessions.isEmpty {
            lines.append("- nenhum treino concluído ainda")
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "dd/MM/yyyy"
        for session in store.sessions.prefix(12) {
            var parts: [String] = []
            for entry in session.entries {
                let done = entry.sets.filter { $0.done }
                if done.isEmpty { continue }
                let reps = done.map { String($0.reps) }.joined(separator: "/")
                let w = done.map { $0.weight }.max() ?? 0
                parts.append("\(entry.exerciseName) \(reps) reps \(formatKg(w))")
            }
            lines.append("- \(formatter.string(from: session.date)) \(session.workoutName), \(session.totalSets) séries, volume \(Int(session.volume)) kg: \(parts.joined(separator: "; "))")
        }
        return lines.joined(separator: "\n")
    }

    static func messages(store: Store, history: [AIMessage], userText: String) -> [AIMessage] {
        var msgs: [AIMessage] = [
            AIMessage(role: "system", content: systemPrompt + "\n\nCONTEXTO REAL DO LUCAS:\n" + context(store: store))
        ]
        msgs.append(contentsOf: history.suffix(12))
        msgs.append(AIMessage(role: "user", content: userText))
        return msgs
    }
}

// MARK: - Montar treino: proposta JSON defensiva

struct WorkoutProposal {
    var workout: Workout
    var tips: [String]
}

private struct ProposalJSON: Codable {
    struct Ex: Codable {
        var name: String
        var sets: Int?
        var repMin: Int?
        var repMax: Int?
        var weight: Double?
        var restSeconds: Int?
        var tip: String?
    }
    var name: String
    var exercises: [Ex]
}

enum ProposalParser {
    static func parse(_ text: String) -> WorkoutProposal? {
        var cleaned = text
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
        if let start = cleaned.firstIndex(of: "{"), let end = cleaned.lastIndex(of: "}") {
            cleaned = String(cleaned[start...end])
        }
        guard let data = cleaned.data(using: .utf8),
              let decoded = try? JSONDecoder().decode(ProposalJSON.self, from: data),
              !decoded.exercises.isEmpty else { return nil }

        var exercises: [ExerciseTemplate] = []
        var tips: [String] = []
        for ex in decoded.exercises.prefix(10) {
            let name = ex.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty { continue }
            let repMin = min(max(ex.repMin ?? 8, 1), 50)
            let repMax = min(max(ex.repMax ?? max(repMin, 12), repMin), 60)
            exercises.append(ExerciseTemplate(
                name: name,
                sets: min(max(ex.sets ?? 3, 1), 10),
                repMin: repMin,
                repMax: repMax,
                weight: max(ex.weight ?? 0, 0),
                restSeconds: min(max(ex.restSeconds ?? 60, 15), 300)))
            if let tip = ex.tip, !tip.isEmpty {
                tips.append("\(name): \(tip)")
            }
        }
        guard !exercises.isEmpty else { return nil }
        let name = decoded.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return WorkoutProposal(
            workout: Workout(name: name.isEmpty ? "Treino do personal" : name, exercises: exercises),
            tips: tips)
    }
}
