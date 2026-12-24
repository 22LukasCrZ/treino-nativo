import Foundation
import SwiftUI

// MARK: - Controle por voz local (instantâneo, sem IA nem cota)
// Parser tolerante a variações em pt-BR e números falados
// ("quarenta", "42 e meio", "dois e meio", "90 segundos").
// O que não casar aqui cai pra conversa com a IA.

enum VoiceCommand: Equatable {
    case skipRest
    case addRestTime(seconds: Double)
    case pauseRest
    case resumeRest
    case completeSet(reps: Int?)
    case undoSet
    case skipExercise
    case finishWorkout
    case status
    case nextSetInfo
    case increaseWeight(amount: Double?)
    case decreaseWeight(amount: Double?)
    case setWeight(Double)
    case increaseReps(amount: Int)
    case decreaseReps(amount: Int)
    case setReps(Int)
    case addSet
    case removeSet
    case setRestSeconds(Int)
    case musicPause
    case musicResume
    case musicNext
    case musicPrevious
    case volumeUp
    case volumeDown
    case mutePersonal
    case unmutePersonal
    case moreEncouragement
    case lessEncouragement
    case startWorkout(query: String)
    case playPlaylist(query: String?)
    case help
}

enum VoiceCommandParser {

    static func normalize(_ text: String) -> String {
        var n = text.folding(options: [.diacriticInsensitive, .caseInsensitive],
                             locale: Locale(identifier: "pt-BR")).lowercased()
        n = n.replacingOccurrences(of: ",", with: " ")
        n = n.replacingOccurrences(of: ".", with: " ")
        n = n.replacingOccurrences(of: "!", with: " ")
        n = n.replacingOccurrences(of: "?", with: " ")
        n = n.replacingOccurrences(of: "+", with: " mais ")
        n = n.replacingOccurrences(of: "-", with: " ")
        let parts = n.split(separator: " ").map(String.init)
        return parts.joined(separator: " ")
    }

    // MARK: Números em pt-BR

    private static let units: [String: Double] = [
        "zero": 0, "um": 1, "uma": 1, "dois": 2, "duas": 2, "tres": 3,
        "quatro": 4, "cinco": 5, "seis": 6, "sete": 7, "oito": 8,
        "nove": 9, "dez": 10, "onze": 11, "doze": 12, "treze": 13,
        "catorze": 14, "quatorze": 14, "quinze": 15, "dezesseis": 16,
        "dezessete": 17, "dezoito": 18, "dezenove": 19, "vinte": 20,
        "trinta": 30, "quarenta": 40, "cinquenta": 50, "sessenta": 60,
        "setenta": 70, "oitenta": 80, "noventa": 90, "cem": 100,
        "cento": 100, "duzentos": 200, "trezentos": 300
    ]

    // Extrai o primeiro número falado/digitado, incluindo "e meio"
    // (42 e meio = 42,5) e decimal digitado com vírgula/ponto já
    // normalizado como "42 5" após palavra de carga — tratado no uso.
    static func extractNumber(from normalized: String) -> Double? {
        let tokens = normalized.split(separator: " ").map(String.init)
        var i = 0
        while i < tokens.count {
            let token = tokens[i]
            if let value = Double(token.replacingOccurrences(of: ",", with: ".")) {
                var result = value
                // "42 e meio"
                if i + 2 < tokens.count, tokens[i + 1] == "e", tokens[i + 2] == "meio" {
                    result += 0.5
                }
                return result
            }
            if let base = units[token] {
                var result = base
                var j = i + 1
                // "quarenta e dois", "cento e vinte e cinco"
                while j + 1 < tokens.count, tokens[j] == "e",
                      let add = units[tokens[j + 1]] {
                    result += add
                    j += 2
                }
                // "... e meio"
                if j + 1 < tokens.count, tokens[j] == "e", tokens[j + 1] == "meio" {
                    result += 0.5
                }
                // "meio" sozinho não entra aqui (sem base).
                return result
            }
            if token == "meio" {
                return 0.5
            }
            i += 1
        }
        return nil
    }

    private static func has(_ n: String, _ phrases: [String]) -> Bool {
        phrases.contains { n.contains($0) }
    }

    // inSession: comandos de sessão só valem dentro do treino;
    // fora, "feito" etc. caem pra IA conversar.
    static func parse(_ raw: String, inSession: Bool) -> VoiceCommand? {
        let n = normalize(raw)
        guard !n.isEmpty else { return nil }
        let number = extractNumber(from: n)
        let words = n.split(separator: " ").count

        // Ajuda
        if has(n, ["comandos de voz", "quais comandos", "o que voce entende",
                   "me ajuda com os comandos"]) {
            return .help
        }

        // Personal
        if has(n, ["mais incentivo", "incentiva mais", "fala mais comigo",
                   "aumenta o incentivo"]) {
            return .moreEncouragement
        }
        if has(n, ["menos incentivo", "incentiva menos", "fala menos",
                   "diminui o incentivo"]) {
            return .lessEncouragement
        }
        if has(n, ["silencia", "fica quieto", "para de falar", "cala a boca",
                   "sem incentivo"]) {
            return .mutePersonal
        }
        if has(n, ["volta a falar", "pode falar", "volta o incentivo"]) {
            return .unmutePersonal
        }

        // Música (antes de "próxima série/exercício")
        if has(n, ["proxima musica", "pula a musica", "troca a musica",
                   "passa a musica", "outra musica"]) {
            return .musicNext
        }
        if has(n, ["musica anterior", "volta a musica anterior",
                   "musica de antes"]) {
            return .musicPrevious
        }
        if has(n, ["pausa a musica", "para a musica", "pausar a musica",
                   "para com a musica"]) {
            return .musicPause
        }
        if has(n, ["continua a musica", "volta a musica", "toca a musica",
                   "solta a musica", "play na musica"]) {
            return .musicResume
        }
        if has(n, ["aumenta o volume", "sobe o volume", "mais volume",
                   "volume pra cima"]) {
            return .volumeUp
        }
        if has(n, ["diminui o volume", "abaixa o volume", "menos volume",
                   "volume pra baixo"]) {
            return .volumeDown
        }
        if has(n, ["toca minha playlist", "toca a playlist", "poe a playlist",
                   "coloca a playlist", "abre a musica", "toca a minha playlist"]) {
            // "toca minha playlist Treino" -> query "treino"
            var query: String? = nil
            if let range = n.range(of: "playlist") {
                let tail = String(n[range.upperBound...])
                    .trimmingCharacters(in: .whitespaces)
                if !tail.isEmpty { query = tail }
            }
            return .playPlaylist(query: query)
        }

        // Começar treino pelo nome (fora da sessão)
        if !inSession, has(n, ["comeca o treino", "comecar o treino",
                                "inicia o treino", "iniciar o treino",
                                "bora treinar", "comeca treino"]) {
            var query = n
            for prefix in ["comeca o treino de ", "comeca o treino ",
                           "comecar o treino de ", "inicia o treino de ",
                           "inicia o treino ", "iniciar o treino de ",
                           "comeca treino de ", "comeca treino "] {
                if query.hasPrefix(prefix) {
                    query = String(query.dropFirst(prefix.count))
                    break
                }
            }
            return .startWorkout(query: query.trimmingCharacters(in: .whitespaces))
        }

        guard inSession else { return nil }

        // Encerrar (confirmação é pedida na execução)
        if has(n, ["encerra o treino", "encerrar o treino", "termina o treino",
                   "terminar o treino", "finaliza o treino", "finalizar o treino",
                   "acabou o treino", "para o treino", "encerrar treino",
                   "terminar treino", "finalizar treino"]) {
            return .finishWorkout
        }

        // Desfazer série (antes de "feito")
        if has(n, ["desfazer", "desfaz", "volta a serie", "volta uma serie",
                   "errei", "cancela a serie", "apaga a serie"]) {
            return .undoSet
        }

        // Pular exercício (antes de pular descanso)
        if has(n, ["pula o exercicio", "pular o exercicio", "pula esse exercicio",
                   "proximo exercicio", "troca de exercicio", "passa o exercicio",
                   "pula pra proximo exercicio"]) {
            return .skipExercise
        }

        // Descanso: definir duração ("descanso de 90 segundos")
        if n.contains("descanso"), has(n, ["descanso de", "descanso pra",
                                            "descanso para", "muda o descanso",
                                            "coloca o descanso"]),
           let value = number, value >= 5, value <= 600 {
            return .setRestSeconds(Int(value.rounded()))
        }
        // Pular descanso
        if has(n, ["pula o descanso", "pular o descanso", "pula descanso",
                   "acabou o descanso", "sem descanso", "corta o descanso",
                   "termina o descanso", "encerra o descanso", "pular descanso",
                   "pula descanso agora"]) {
            return .skipRest
        }
        // Pausar/continuar descanso
        if has(n, ["pausa o descanso", "pausar o descanso", "segura o descanso",
                   "congela o descanso"]) {
            return .pauseRest
        }
        if has(n, ["continua o descanso", "continuar o descanso",
                   "retoma o descanso", "volta o descanso"]) {
            return .resumeRest
        }
        // Mais/menos tempo de descanso
        if has(n, ["mais tempo", "aumenta o descanso", "estende o descanso"])
            || (n.contains("segundos") && has(n, ["mais", "adiciona", "soma"]))
            || (words <= 4 && n.hasPrefix("mais ") && number != nil
                && !has(n, ["repeticao", "repeticoes", "serie", "quilos",
                            "carga", "peso", "musica", "incentivo"])) {
            return .addRestTime(seconds: number ?? 15)
        }
        if has(n, ["menos tempo", "diminui o descanso", "encurta o descanso"])
            || (n.contains("segundos") && has(n, ["tira", "menos", "reduz"])) {
            return .addRestTime(seconds: -(number ?? 15))
        }

        // Carga: definir valor ("coloca 40 quilos", "carga pra 42 e meio")
        let mentionsWeight = has(n, ["carga", "quilos", "quilo", "kg", "peso"])
        if mentionsWeight, let value = number, value > 0, value <= 500,
           has(n, ["coloca", "colocar", "poe", "carga pra", "carga para", "peso pra",
                   "peso para", "muda pra", "muda para", "deixa em",
                   "vai pra", "vai para", "sobe pra", "sobe para",
                   "desce pra", "desce para"]) {
            return .setWeight(value)
        }
        // Carga: aumentar/diminuir (com ou sem valor)
        if has(n, ["aumenta a carga", "aumentar a carga", "aumentar carga",
                   "sobe a carga", "subir a carga", "aumenta o peso",
                   "sobe o peso", "mais carga", "mais peso", "poe mais carga",
                   "coloca mais carga", "aumenta carga"]) {
            return .increaseWeight(amount: number)
        }
        if has(n, ["aumenta", "aumentar", "sobe", "subir", "adiciona",
                   "poe mais", "coloca mais"]),
           mentionsWeight, let value = number, value > 0, value <= 200 {
            return .increaseWeight(amount: value)
        }
        if has(n, ["diminui a carga", "diminuir a carga", "diminuir carga",
                   "tira carga", "abaixa a carga",
                   "diminui o peso", "tira peso", "menos carga", "menos peso",
                   "reduz a carga"]) {
            return .decreaseWeight(amount: number)
        }
        if has(n, ["diminui", "diminuir", "tira", "tirar", "abaixa", "reduz"]),
           mentionsWeight, let value = number, value > 0, value <= 200 {
            return .decreaseWeight(amount: value)
        }

        // Séries: adicionar/remover (antes de reps, "uma série" ≠ reps)
        if has(n, ["adiciona uma serie", "mais uma serie", "coloca mais uma serie",
                   "adiciona serie", "poe mais uma serie"]) {
            return .addSet
        }
        if has(n, ["tira uma serie", "remove uma serie", "menos uma serie",
                   "apaga uma serie", "tira serie"]) {
            return .removeSet
        }

        // Repetições (sem "feito": isso é concluir a série)
        if !n.contains("feito") {
            if has(n, ["mais uma repeticao", "mais uma rep", "aumenta uma repeticao"]) {
                return .increaseReps(amount: 1)
            }
            if has(n, ["menos uma repeticao", "tira uma repeticao"]) {
                return .decreaseReps(amount: 1)
            }
            if has(n, ["repeticoes", "repeticao", "reps"]),
               has(n, ["coloca", "poe", "muda pra", "muda para", "deixa em"]),
               let value = number, value >= 1, value <= 100 {
                return .setReps(Int(value.rounded()))
            }
            if has(n, ["aumenta as repeticoes", "mais repeticoes"]),
               let value = number, value >= 1, value <= 50 {
                return .increaseReps(amount: Int(value.rounded()))
            }
        }

        // Informações
        if has(n, ["qual a proxima serie", "qual e a proxima serie",
                   "o que vem depois", "qual o proximo exercicio"]) {
            return .nextSetInfo
        }
        if has(n, ["quanto falta", "quantas series faltam", "o que falta",
                   "como ta o treino", "como esta o treino", "quantas faltam"]) {
            return .status
        }

        // Concluir série (com reps opcionais: "feito, 12 repetições")
        if has(n, ["feito", "terminei a serie", "serie feita", "acabei a serie",
                   "fechei a serie", "serie no bolso", "pronto a serie"])
            || (words <= 3 && has(n, ["acabei", "terminei", "fechei"])) {
            var reps: Int? = nil
            if has(n, ["repeticoes", "repeticao", "reps"]),
               let value = number, value >= 1, value <= 100 {
                reps = Int(value.rounded())
            }
            return .completeSet(reps: reps)
        }

        return nil
    }
}

// MARK: - Tela de ajuda: Comandos de voz

struct VoiceCommandsHelpView: View {
    @Environment(\.dismiss) var dismiss

    private let groups: [(String, [String])] = [
        ("Descanso", [
            "\"Pula o descanso\"",
            "\"Mais 15 segundos\" / \"mais quinze\"",
            "\"Tira 15 segundos\"",
            "\"Pausa o descanso\" / \"continua o descanso\"",
            "\"Descanso de 90 segundos\""
        ]),
        ("Série", [
            "\"Feito\" (marca a série)",
            "\"Feito, 12 repetições\"",
            "\"Desfazer\" / \"volta a série\"",
            "\"Pula o exercício\" / \"próximo exercício\"",
            "\"Adiciona uma série\" / \"tira uma série\"",
            "\"Mais uma repetição\" / \"coloca 12 repetições\""
        ]),
        ("Carga", [
            "\"Aumenta a carga\" (+2,5 kg)",
            "\"Aumenta 5 quilos\"",
            "\"Diminui a carga\"",
            "\"Coloca 40 quilos\"",
            "\"Carga pra 42 e meio\""
        ]),
        ("Treino", [
            "\"Quanto falta?\" / \"qual a próxima série?\"",
            "\"Encerra o treino\" (ele confirma antes)",
            "\"Começa o treino de peito\" (na aba Personal IA)"
        ]),
        ("Música", [
            "\"Pausa a música\" / \"continua a música\"",
            "\"Próxima música\" / \"música anterior\"",
            "\"Aumenta o volume\" / \"diminui o volume\"",
            "\"Toca minha playlist Treino\""
        ]),
        ("Personal", [
            "\"Silencia\" / \"volta a falar\"",
            "\"Mais incentivo\" / \"menos incentivo\""
        ])
    ]

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text("Fala com o personal na sessão (botão de conversa ou Comando rápido). Comando reconhecido executa na hora e ele confirma falando. O que não for comando, a IA responde conversando.")
                            .appFont(.subheadline)
                            .foregroundColor(.white.opacity(0.85))
                        ForEach(groups, id: \.0) { group in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(group.0)
                                    .appFont(.headline).foregroundColor(.orange)
                                ForEach(group.1, id: \.self) { example in
                                    HStack(alignment: .top, spacing: 8) {
                                        Image(systemName: "mic.fill")
                                            .foregroundColor(Theme.green)
                                            .appFont(.footnote)
                                        Text(example)
                                            .foregroundColor(.white.opacity(0.92))
                                            .appFont(.subheadline)
                                    }
                                }
                            }
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.card)
                            .cornerRadius(14)
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle("Comandos de voz")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fechar") { dismiss() }
                }
            }
        }
    }
}
