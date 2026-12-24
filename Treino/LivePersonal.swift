import Foundation

// MARK: - Personal ao vivo: intensidade do incentivo durante o treino
// Frases locais e instantâneas (sem gastar cota nem esperar a IA).
// A IA de verdade só entra na conversa por voz dentro da sessão.

enum PersonalIntensity: String, CaseIterable, Identifiable {
    case desligado
    case leve
    case raiz
    case insano

    var id: String { rawValue }

    var name: String {
        switch self {
        case .desligado: return "Desligado"
        case .leve: return "Leve"
        case .raiz: return "Raiz"
        case .insano: return "Insano"
        }
    }

    var note: String {
        switch self {
        case .desligado:
            return "Sem incentivo falado. Só apito e vibração no fim do descanso."
        case .leve:
            return "Só os marcos: início, exercício novo, metade, última série e fim."
        case .raiz:
            return "Personal do lado: reage a cada série, cobra no descanso e incentiva sempre."
        case .insano:
            return "Fala mais ainda: comentário em todo descanso e aviso de 10 segundos."
        }
    }

    // Marcos grandes (início, exercício novo, metade, fim do descanso...).
    var speaksMilestones: Bool { self != .desligado }
    // Reação a cada série concluída.
    var speaksEverySet: Bool { self == .raiz || self == .insano }
    // Comentário durante o descanso.
    var speaksDuringRest: Bool { self == .raiz || self == .insano }
    // Cobrança se o descanso esticar além do previsto.
    var chargesOvertime: Bool { self == .raiz || self == .insano }
}

final class PersonalSettings: ObservableObject {
    @Published var intensityId: String {
        didSet { UserDefaults.standard.set(intensityId, forKey: "personal.intensity") }
    }

    init() {
        intensityId = UserDefaults.standard.string(forKey: "personal.intensity")
            ?? PersonalIntensity.raiz.rawValue
    }

    var intensity: PersonalIntensity {
        PersonalIntensity(rawValue: intensityId) ?? .raiz
    }
}

// MARK: - Banco de frases (sem repetir a mesma em sequência)

enum LivePhrases {
    private static var lastPick: [String: String] = [:]

    static func pick(_ category: String, _ list: [String]) -> String {
        guard list.count > 1 else { return list.first ?? "" }
        var choice = list.randomElement() ?? list[0]
        var tries = 0
        while choice == lastPick[category] && tries < 6 {
            choice = list.randomElement() ?? list[0]
            tries += 1
        }
        lastPick[category] = choice
        return choice
    }

    static let start: [String] = [
        "Bora, Lucas! Sem mimimi e sem desculpa: hoje é dia de esmagar.",
        "Chegou a hora, monstro. Celular no bolso, cabeça no treino.",
        "Fala, guerreiro! Personal do teu lado o treino inteiro. Bora trabalhar.",
        "Sem conversinha, Lucas: técnica primeiro e raça em cada série.",
        "Treino começando, monstro. Shape não se constrói no sofá."
    ]

    static let setAboveGoal: [String] = [
        "Passou da meta, monstro! Isso é que é série de verdade.",
        "Acima do combinado, Lucas! Tá voando hoje, guerreiro.",
        "Boa demais! Meta era piso, não teto. Segue assim.",
        "Série forte, monstro. Sem roubar e ainda sobrou gás."
    ]

    static let setOnGoal: [String] = [
        "Meta batida, Lucas. Padrão de guerreiro.",
        "No alvo, monstro. Técnica limpa, série no bolso.",
        "Isso aí: bateu a meta sem ego. Continua.",
        "Série fechada do jeito certo, Lucas."
    ]

    static let setBelowGoal: [String] = [
        "Ficou abaixo da meta, mas série feita vale mais que desculpa. Próxima a gente busca.",
        "Não bateu, monstro, acontece. Respira, ajusta a técnica e volta mais forte.",
        "Abaixo hoje, guerreiro. Sem vergonha: mantém a técnica e briga na próxima.",
        "Faltou um pouco, Lucas. Se a carga pesou demais, a gente ajusta sem ego."
    ]

    static let newExercise: [String] = [
        "Exercício novo, Lucas. Ajusta a máquina, confere a postura e ataca.",
        "Próximo alvo na mira, monstro. Primeira série pra sentir a carga.",
        "Troca de exercício, guerreiro. Respira fundo e entra com técnica.",
        "Bora pro próximo, Lucas. Sem pressa na montagem, sem moleza na série."
    ]

    static let lastSet: [String] = [
        "Última série, monstro! Até perto da falha, mas com técnica. Não rouba!",
        "É a última, Lucas. Deixa tudo aí, sem perder a postura.",
        "Fecha esse exercício com raça, guerreiro. Última série, foco total.",
        "Última, monstro: controla a descida e briga em cada repetição."
    ]

    static let halfway: [String] = [
        "Metade do treino já foi, Lucas! Daqui pra frente é só manter a raça.",
        "Passou da metade, monstro. Quem chegou até aqui não afrouxa agora.",
        "Meio caminho andado, guerreiro. Respira e segue esmagando."
    ]

    static let lastExercise: [String] = [
        "Último exercício, Lucas! Fecha a conta com chave de ouro.",
        "Reta final, monstro. Só esse exercício entre você e a missão cumprida.",
        "Último da lista, guerreiro. Não guarda energia, usa tudo com técnica."
    ]

    static let restOver: [String] = [
        "Descanso acabou, Lucas! Volta pra barra, sem migué.",
        "Bora, monstro! Acabou o descanso, próxima série agora.",
        "Chega de moleza, guerreiro. Respira e ataca a próxima série.",
        "Tempo esgotado, Lucas. Shape não se constrói sentado.",
        "Levanta, monstro! A barra tá te esperando."
    ]

    static let restComment: [String] = [
        "Respira fundo, Lucas: puxa o ar, solta devagar. Recupera pra próxima.",
        "Aproveita e confere a postura mentalmente: peito aberto, abdômen firme.",
        "Descanso também é treino, monstro. Nada de ficar mexendo no celular.",
        "Solta os ombros, guerreiro. Tensão só na hora da série.",
        "Visualiza a próxima série, Lucas: técnica limpa do começo ao fim.",
        "Bebe um gole d'água se precisar, monstro. Hidratação também conta."
    ]

    static let overtime: [String] = [
        "Descanso acabou faz tempo, monstro! Bora pra série, sem enrolar.",
        "Tá descansando ou morando aí, Lucas? Próxima série, agora!",
        "Passou do tempo, guerreiro. Shape não espera ninguém: volta pra barra.",
        "Chega de descanso estendido, monstro. Foco e série!"
    ]

    static let recordWeight: [String] = [
        "Recorde de carga, Lucas! Nunca tinha levantado isso aqui. Monstro!",
        "Carga nova no bolso, guerreiro! Evolução de verdade, com técnica.",
        "Isso é progresso, monstro: maior carga da sua história nesse exercício!"
    ]

    static let recordVolume: [String] = [
        "Volume recorde nesse exercício, Lucas! Trabalho acumulado vencendo.",
        "Nunca tinha somado tanto aqui, monstro. Constância pagando.",
        "Recorde de volume, guerreiro! É assim que o shape vem."
    ]

    static let setCheckIn: [String] = [
        "Tá vivo aí, Lucas? Foco na série, monstro, sem distrair.",
        "Bora, guerreiro: respira, firma a postura e ataca a série.",
        "Sem enrolar, monstro. Série boa é série com técnica e raça."
    ]

    static let workoutDone: [String] = [
        "Treino fechado, monstro! Hoje você venceu a preguiça.",
        "Missão cumprida, Lucas. Sem mimimi, só resultado.",
        "Acabou, guerreiro. Come, dorme e volta mais forte."
    ]

    // Dica de técnica curta por exercício (casamento por palavra-chave).
    static func techniqueTip(for exerciseName: String) -> String? {
        let n = exerciseName.folding(options: [.diacriticInsensitive, .caseInsensitive],
                                     locale: Locale(identifier: "pt-BR")).lowercased()
        let tips: [(String, String)] = [
            ("supino", "Pés firmes no chão, escápulas juntas e barra descendo controlada até perto do peito."),
            ("crucifixo", "Cotovelos levemente flexionados e abre sentindo o peito, sem bater os pesos no topo."),
            ("puxada", "Peito pra cima, puxa com as costas e cotovelos pra baixo, sem balançar o tronco."),
            ("barra fixa", "Sobe com o peito em direção à barra e desce controlando, sem despencar."),
            ("remada", "Coluna neutra, puxa o cotovelo pra trás e aperta as costas no final."),
            ("agachamento", "Joelhos na linha dos pés, desce controlando e sobe empurrando o chão."),
            ("leg press", "Pés firmes na plataforma e não trava o joelho no topo."),
            ("extensora", "Sobe controlando, segura um instante no topo e desce devagar."),
            ("flexora", "Quadril colado no banco e desce o peso sem deixar cair."),
            ("panturrilha", "Amplitude completa: desce bem, sobe na ponta e segura um segundo."),
            ("terra", "Barra colada nas pernas, costas neutras e sobe empurrando o chão."),
            ("desenvolvimento", "Abdômen firme, sem arquear a lombar, e sobe sem bater os halteres."),
            ("elevacao lateral", "Sobe até a linha dos ombros, cotovelo levemente flexionado, sem balançar."),
            ("elevacao frontal", "Sobe controlando até a linha dos olhos, sem usar o tronco de impulso."),
            ("encolhimento", "Sobe os ombros em direção às orelhas e desce devagar, sem girar."),
            ("rosca", "Cotovelos colados no corpo e nada de balançar o tronco pra ajudar."),
            ("triceps", "Cotovelos firmes e parados; só o antebraço se mexe."),
            ("flexao", "Corpo reto da cabeça ao calcanhar, desce controlando e sobe firme.")
        ]
        for (key, tip) in tips where n.contains(key) {
            return tip
        }
        return nil
    }
}

// Tira frases completas do buffer de streaming pra falar já,
// sem esperar a resposta inteira da IA.
enum SentenceSplitter {
    static func extract(from buffer: inout String) -> [String] {
        var sentences: [String] = []
        var searchFrom = buffer.startIndex
        while searchFrom < buffer.endIndex,
              let idx = buffer[searchFrom...].firstIndex(where: { ".!?".contains($0) }) {
            let end = buffer.index(after: idx)
            let sentence = String(buffer[..<end])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let nextIsDigit = end < buffer.endIndex && buffer[end].isNumber
            if nextIsDigit || sentence.count < 12 {
                if end >= buffer.endIndex { break }
                searchFrom = end
                continue
            }
            sentences.append(sentence)
            buffer = String(buffer[end...])
            searchFrom = buffer.startIndex
        }
        return sentences
    }
}
