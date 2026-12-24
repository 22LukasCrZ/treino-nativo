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
    // Silêncio que encerra a fala do Lucas (segundos). Menor = responde antes.
    @Published var silenceSeconds: Double {
        didSet { UserDefaults.standard.set(silenceSeconds, forKey: "ai.silenceSeconds") }
    }

    init() {
        providerId = UserDefaults.standard.string(forKey: "ai.providerId") ?? "gemini"
        customBaseURL = UserDefaults.standard.string(forKey: "ai.customBaseURL") ?? ""
        modelOverride = UserDefaults.standard.string(forKey: "ai.modelOverride") ?? ""
        let savedSilence = UserDefaults.standard.double(forKey: "ai.silenceSeconds")
        silenceSeconds = savedSilence > 0 ? min(max(savedSilence, 0.6), 2.0) : 1.0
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
    var stream: Bool
}

private struct StreamChunk: Codable {
    struct Choice: Codable {
        struct Delta: Codable { var content: String? }
        var delta: Delta?
    }
    var choices: [Choice]?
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
    // Sessão reutilizada: mantém a conexão viva (TLS/keep-alive) entre
    // pedidos, cortando o aperto de mão a cada mensagem.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 45
        config.timeoutIntervalForResource = 90
        config.waitsForConnectivity = false
        config.httpMaximumConnectionsPerHost = 4
        return URLSession(configuration: config)
    }()

    private static func makeRequest(settings: AISettings, messages: [AIMessage],
                                    maxTokens: Int, temperature: Double,
                                    stream: Bool) throws -> URLRequest {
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
        request.timeoutInterval = 45
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        if stream {
            request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        }
        let body = ChatRequest(model: settings.model, messages: messages,
                               temperature: temperature, max_tokens: maxTokens, stream: stream)
        request.httpBody = try JSONEncoder().encode(body)
        return request
    }

    private static func mapStatus(_ statusCode: Int, model: String, bodyText: String) -> AIError {
        if statusCode == 401 || statusCode == 403 { return .invalidKey }
        if statusCode == 429 { return .rateLimited }
        if statusCode == 404 { return .modelNotFound(model) }
        if let data = bodyText.data(using: .utf8),
           let err = try? JSONDecoder().decode(ErrorResponse.self, from: data),
           let msg = err.error?.message, !msg.isEmpty {
            return .server(String(msg.prefix(220)))
        }
        return .server("HTTP \(statusCode).")
    }

    private static func isOffline(_ error: Error) -> Bool {
        guard let urlError = error as? URLError else { return false }
        return [.notConnectedToInternet, .networkConnectionLost, .timedOut,
                .cannotConnectToHost, .cannotFindHost].contains(urlError.code)
    }

    static func chat(settings: AISettings, messages: [AIMessage],
                     maxTokens: Int = 800, temperature: Double = 0.7) async throws -> String {
        let request = try makeRequest(settings: settings, messages: messages,
                                      maxTokens: maxTokens, temperature: temperature, stream: false)
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            if isOffline(error) { throw AIError.offline }
            throw error
        }
        guard let http = response as? HTTPURLResponse else { throw AIError.badResponse }
        guard (200..<300).contains(http.statusCode) else {
            throw mapStatus(http.statusCode, model: settings.model,
                            bodyText: String(data: data, encoding: .utf8) ?? "")
        }
        guard let decoded = try? JSONDecoder().decode(ChatResponse.self, from: data),
              let text = decoded.choices?.first?.message?.content?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            throw AIError.badResponse
        }
        return text
    }

    // Streaming SSE: chama onDelta com cada pedaço assim que chega,
    // pra tela mostrar e a voz começar na primeira frase — igual ao
    // app do Gemini, que também usa streaming. Se o provedor não
    // entregar streaming, cai pro pedido normal automaticamente.
    static func chatStream(settings: AISettings, messages: [AIMessage],
                           maxTokens: Int = 400, temperature: Double = 0.6,
                           onDelta: @escaping (String) -> Void) async throws -> String {
        let request = try makeRequest(settings: settings, messages: messages,
                                      maxTokens: maxTokens, temperature: temperature, stream: true)
        var full = ""
        do {
            let (bytes, response) = try await session.bytes(for: request)
            guard let http = response as? HTTPURLResponse else { throw AIError.badResponse }
            guard (200..<300).contains(http.statusCode) else {
                var bodyText = ""
                for try await line in bytes.lines {
                    bodyText += line
                    if bodyText.count > 2000 { break }
                }
                throw mapStatus(http.statusCode, model: settings.model, bodyText: bodyText)
            }
            for try await line in bytes.lines {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard trimmed.hasPrefix("data:") else { continue }
                let payload = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
                if payload == "[DONE]" { break }
                guard let data = payload.data(using: .utf8),
                      let chunk = try? JSONDecoder().decode(StreamChunk.self, from: data),
                      let piece = chunk.choices?.first?.delta?.content,
                      !piece.isEmpty else { continue }
                full += piece
                onDelta(piece)
            }
        } catch let error as AIError {
            throw error
        } catch {
            if isOffline(error) { throw AIError.offline }
            if full.isEmpty {
                // Streaming quebrou antes de qualquer pedaço: tenta normal.
                let text = try await chat(settings: settings, messages: messages,
                                          maxTokens: maxTokens, temperature: temperature)
                onDelta(text)
                return text
            }
            throw AIError.badResponse
        }
        let trimmedFull = full.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedFull.isEmpty {
            let text = try await chat(settings: settings, messages: messages,
                                      maxTokens: maxTokens, temperature: temperature)
            onDelta(text)
            return text
        }
        return full
    }
}

// MARK: - Personal raiz: prompt + contexto real do Lucas

enum PersonalAI {
    // Prompt enxuto: menos tokens de entrada = primeira palavra mais rápida.
    static let systemPrompt = """
    Você é o personal raiz do Lucas, no app de treino dele. Português brasileiro, linguagem de academia, direto e cobrando forte: monstro/guerreiro, sem mimimi, sem desculpa, sem conversinha mole. Técnica primeiro, carga é consequência, não rouba na repetição.
    Nunca humilha, nunca manda treinar com dor, nunca incentiva ego lifting. Dor articular/lesão = parar e procurar profissional.
    Resposta CURTA (2 a 4 frases), falável em voz alta: sem markdown, sem lista longa, sem emoji.
    Use só os dados do contexto. Nunca invente carga, treino feito ou progresso. Sem histórico, fala na lata e manda fechar o primeiro treino anotando tudo.
    """

    static let actionsPrompt = """
    MUDANÇAS NO TREINO: se o Lucas pedir pra mudar treino salvo (adicionar/remover/trocar exercício, mudar séries/reps/carga/descanso, renomear ou criar treino), responda curto confirmando o que entendeu, pergunte "Aplico aí, monstro? Fala aplica ou não." e termine com UM bloco <acoes>[...]</acoes> em JSON válido, sem markdown. Use os índices W/E do contexto. Tipos:
    {"type":"update_exercise","workoutIndex":0,"exerciseIndex":0,"sets":5,"repMin":6,"repMax":10,"weight":40,"restSeconds":120} (só os campos que mudam; weight em kg)
    {"type":"add_exercise","workoutIndex":0,"exercise":{"name":"Crucifixo na máquina","sets":3,"repMin":12,"repMax":15,"weight":0,"restSeconds":60}}
    {"type":"remove_exercise","workoutIndex":0,"exerciseIndex":2}
    {"type":"replace_exercise","workoutIndex":0,"exerciseIndex":0,"exercise":{"name":"Leg press","sets":4,"repMin":10,"repMax":15,"weight":0,"restSeconds":90}}
    {"type":"rename_workout","workoutIndex":0,"newName":"Peito pesado"}
    {"type":"create_workout","name":"Costas e bíceps","exercises":[{"name":"Puxada frontal","sets":4,"repMin":8,"repMax":12,"weight":0,"restSeconds":90}]}
    Sem pedido de mudança, NÃO inclua o bloco. Nunca invente carga: weight novo só se o Lucas disser o valor ou constar no contexto, senão 0/manter.
    """

    // Contexto compacto com índices estáveis (W0/E0) pra IA referenciar.
    static func context(store: Store) -> String {
        var lines: [String] = ["TREINOS:"]
        if store.workouts.isEmpty { lines.append("- nenhum") }
        for (wi, workout) in store.workouts.enumerated() {
            let exs = workout.exercises.enumerated().map { (ei, ex) -> String in
                var s = "E\(ei) \(ex.name) \(ex.sets)x\(ex.repMin)-\(ex.repMax) \(ex.restSeconds)s"
                if ex.weight > 0 { s += " \(formatKg(ex.weight))" }
                return s
            }.joined(separator: "; ")
            lines.append("W\(wi) \(workout.name): \(exs)")
        }
        lines.append("HISTÓRICO RECENTE:")
        if store.sessions.isEmpty {
            lines.append("- nenhum treino concluído")
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "dd/MM"
        for session in store.sessions.prefix(6) {
            var parts: [String] = []
            for entry in session.entries {
                let done = entry.sets.filter { $0.done }
                if done.isEmpty { continue }
                let reps = done.map { String($0.reps) }.joined(separator: "/")
                let w = done.map { $0.weight }.max() ?? 0
                parts.append("\(entry.exerciseName) \(reps) \(formatKg(w))")
            }
            lines.append("- \(formatter.string(from: session.date)) \(session.workoutName) \(session.totalSets) séries: \(parts.joined(separator: "; "))")
        }
        return lines.joined(separator: "\n")
    }

    static func messages(store: Store, history: [AIMessage], userText: String,
                         allowActions: Bool = false,
                         extraContext: String? = nil) -> [AIMessage] {
        var system = systemPrompt + "\n\nCONTEXTO:\n" + context(store: store)
        if let extraContext = extraContext, !extraContext.isEmpty {
            system += "\n\n" + extraContext
        }
        if allowActions { system += "\n\n" + actionsPrompt }
        var msgs: [AIMessage] = [AIMessage(role: "system", content: system)]
        msgs.append(contentsOf: history.suffix(8))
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
