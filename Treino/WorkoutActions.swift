import Foundation

// Mudanças nos treinos propostas pela IA (voz ou texto).
// A IA devolve um bloco <acoes>[...]</acoes> no fim da resposta;
// nada é aplicado sem o Lucas confirmar ("aplica" por voz ou botão).

struct AIExercisePayload: Codable {
    var name: String?
    var sets: Int?
    var repMin: Int?
    var repMax: Int?
    var weight: Double?
    var restSeconds: Int?

    func makeExercise() -> ExerciseTemplate? {
        let clean = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        let rMin = min(max(repMin ?? 8, 1), 50)
        let rMax = min(max(repMax ?? max(rMin, 12), rMin), 60)
        return ExerciseTemplate(
            name: clean,
            sets: min(max(sets ?? 3, 1), 10),
            repMin: rMin,
            repMax: rMax,
            weight: min(max(weight ?? 0, 0), 500),
            restSeconds: min(max(restSeconds ?? 60, 15), 300))
    }
}

struct AIWorkoutAction: Codable {
    var type: String
    var workoutIndex: Int?
    var exerciseIndex: Int?
    var newName: String?
    var name: String?
    var exercise: AIExercisePayload?
    var exercises: [AIExercisePayload]?
    // Campos de update_exercise
    var sets: Int?
    var repMin: Int?
    var repMax: Int?
    var weight: Double?
    var restSeconds: Int?
}

struct PendingWorkoutChange {
    var summary: [String]
    var actions: [AIWorkoutAction]
}

enum WorkoutActionParser {
    // Separa o texto falável do bloco de ações.
    static func split(_ reply: String) -> (text: String, actions: [AIWorkoutAction]) {
        guard let start = reply.range(of: "<acoes>"),
              let end = reply.range(of: "</acoes>"),
              start.upperBound <= end.lowerBound else {
            return (reply.trimmingCharacters(in: .whitespacesAndNewlines), [])
        }
        let json = String(reply[start.upperBound..<end.lowerBound])
        var text = String(reply[..<start.lowerBound])
        let tail = String(reply[end.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        if !tail.isEmpty { text += "\n" + tail }
        let cleaned = json
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
        var actions: [AIWorkoutAction] = []
        if let data = cleaned.data(using: .utf8),
           let decoded = try? JSONDecoder().decode([AIWorkoutAction].self, from: data) {
            actions = Array(decoded.prefix(12))
        }
        return (text.trimmingCharacters(in: .whitespacesAndNewlines), actions)
    }

    // Esconde o bloco de ações (inclusive parcial) durante o streaming.
    static func displayText(from partial: String) -> String {
        if let start = partial.range(of: "<acoes>") {
            return String(partial[..<start.lowerBound])
        }
        // Sufixo que pode ser o começo da tag: segura até confirmar.
        let tag = "<acoes>"
        for len in stride(from: min(tag.count - 1, partial.count), through: 1, by: -1) {
            if partial.hasSuffix(String(tag.prefix(len))) {
                return String(partial.dropLast(len))
            }
        }
        return partial
    }
}

enum WorkoutChangeEngine {
    // Valida contra os treinos atuais e monta o resumo em pt-BR.
    // Retorna nil se nenhuma ação for válida.
    static func validate(actions: [AIWorkoutAction], store: Store) -> PendingWorkoutChange? {
        var valid: [AIWorkoutAction] = []
        var summary: [String] = []

        for action in actions {
            switch action.type {
            case "create_workout":
                let name = (action.name ?? action.newName ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let exs = (action.exercises ?? []).compactMap { $0.makeExercise() }
                guard !name.isEmpty, !exs.isEmpty else { continue }
                valid.append(action)
                summary.append("Criar treino \"\(name)\" com \(exs.count) exercícios: "
                               + exs.map { $0.name }.joined(separator: ", ") + ".")
            case "rename_workout":
                guard let wi = action.workoutIndex, store.workouts.indices.contains(wi) else { continue }
                let newName = (action.newName ?? action.name ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !newName.isEmpty else { continue }
                valid.append(action)
                summary.append("Renomear \"\(store.workouts[wi].name)\" pra \"\(newName)\".")
            case "add_exercise":
                guard let wi = action.workoutIndex, store.workouts.indices.contains(wi),
                      let ex = action.exercise?.makeExercise() else { continue }
                valid.append(action)
                summary.append("Adicionar \(ex.name) (\(describe(ex))) em \"\(store.workouts[wi].name)\".")
            case "remove_exercise":
                guard let wi = action.workoutIndex, store.workouts.indices.contains(wi),
                      let ei = action.exerciseIndex,
                      store.workouts[wi].exercises.indices.contains(ei) else { continue }
                valid.append(action)
                summary.append("Remover \(store.workouts[wi].exercises[ei].name) de \"\(store.workouts[wi].name)\".")
            case "replace_exercise":
                guard let wi = action.workoutIndex, store.workouts.indices.contains(wi),
                      let ei = action.exerciseIndex,
                      store.workouts[wi].exercises.indices.contains(ei),
                      let ex = action.exercise?.makeExercise() else { continue }
                valid.append(action)
                summary.append("Trocar \(store.workouts[wi].exercises[ei].name) por \(ex.name) (\(describe(ex))) em \"\(store.workouts[wi].name)\".")
            case "update_exercise":
                guard let wi = action.workoutIndex, store.workouts.indices.contains(wi),
                      let ei = action.exerciseIndex,
                      store.workouts[wi].exercises.indices.contains(ei) else { continue }
                let changes = updateSummary(action: action, current: store.workouts[wi].exercises[ei])
                guard !changes.isEmpty else { continue }
                valid.append(action)
                summary.append("\(store.workouts[wi].exercises[ei].name) em \"\(store.workouts[wi].name)\": "
                               + changes.joined(separator: ", ") + ".")
            default:
                continue
            }
        }
        guard !valid.isEmpty else { return nil }
        return PendingWorkoutChange(summary: summary, actions: valid)
    }

    private static func describe(_ ex: ExerciseTemplate) -> String {
        var s = "\(ex.sets)x\(ex.repMin)-\(ex.repMax), descanso \(ex.restSeconds)s"
        if ex.weight > 0 { s += ", \(formatKg(ex.weight))" }
        return s
    }

    private static func updateSummary(action: AIWorkoutAction, current: ExerciseTemplate) -> [String] {
        var parts: [String] = []
        if let v = action.sets { parts.append("séries \(current.sets) → \(min(max(v, 1), 10))") }
        if let v = action.repMin { parts.append("reps mín. \(current.repMin) → \(min(max(v, 1), 50))") }
        if let v = action.repMax { parts.append("reps máx. \(current.repMax) → \(min(max(v, 1), 60))") }
        if let v = action.weight { parts.append("carga \(formatKg(current.weight)) → \(formatKg(min(max(v, 0), 500)))") }
        if let v = action.restSeconds { parts.append("descanso \(current.restSeconds)s → \(min(max(v, 15), 300))s") }
        if let n = action.newName?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty {
            parts.append("nome → \(n)")
        }
        return parts
    }

    // Aplica numa cópia e salva. Remoções por último (índices de trás
    // pra frente) pra não deslocar os índices das outras ações.
    static func apply(_ change: PendingWorkoutChange, to store: Store) {
        var workouts = store.workouts
        let removals = change.actions.filter { $0.type == "remove_exercise" }
        let others = change.actions.filter { $0.type != "remove_exercise" }

        for action in others {
            switch action.type {
            case "create_workout":
                let name = (action.name ?? action.newName ?? "Treino do personal")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let exs = (action.exercises ?? []).compactMap { $0.makeExercise() }
                if !name.isEmpty, !exs.isEmpty {
                    workouts.append(Workout(name: name, exercises: Array(exs.prefix(12))))
                }
            case "rename_workout":
                guard let wi = action.workoutIndex, workouts.indices.contains(wi) else { continue }
                let newName = (action.newName ?? action.name ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !newName.isEmpty { workouts[wi].name = newName }
            case "add_exercise":
                guard let wi = action.workoutIndex, workouts.indices.contains(wi),
                      let ex = action.exercise?.makeExercise() else { continue }
                workouts[wi].exercises.append(ex)
            case "replace_exercise":
                guard let wi = action.workoutIndex, workouts.indices.contains(wi),
                      let ei = action.exerciseIndex,
                      workouts[wi].exercises.indices.contains(ei),
                      let ex = action.exercise?.makeExercise() else { continue }
                var replacement = ex
                replacement.id = workouts[wi].exercises[ei].id
                workouts[wi].exercises[ei] = replacement
            case "update_exercise":
                guard let wi = action.workoutIndex, workouts.indices.contains(wi),
                      let ei = action.exerciseIndex,
                      workouts[wi].exercises.indices.contains(ei) else { continue }
                if let v = action.sets { workouts[wi].exercises[ei].sets = min(max(v, 1), 10) }
                if let v = action.repMin { workouts[wi].exercises[ei].repMin = min(max(v, 1), 50) }
                if let v = action.repMax { workouts[wi].exercises[ei].repMax = min(max(v, 1), 60) }
                if workouts[wi].exercises[ei].repMax < workouts[wi].exercises[ei].repMin {
                    workouts[wi].exercises[ei].repMax = workouts[wi].exercises[ei].repMin
                }
                if let v = action.weight { workouts[wi].exercises[ei].weight = min(max(v, 0), 500) }
                if let v = action.restSeconds {
                    workouts[wi].exercises[ei].restSeconds = min(max(v, 15), 300)
                }
                if let n = action.newName?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !n.isEmpty {
                    workouts[wi].exercises[ei].name = n
                }
            default:
                continue
            }
        }

        let sortedRemovals = removals.sorted {
            ($0.workoutIndex ?? 0, $0.exerciseIndex ?? 0) > ($1.workoutIndex ?? 0, $1.exerciseIndex ?? 0)
        }
        for action in sortedRemovals {
            guard let wi = action.workoutIndex, workouts.indices.contains(wi),
                  let ei = action.exerciseIndex,
                  workouts[wi].exercises.indices.contains(ei) else { continue }
            workouts[wi].exercises.remove(at: ei)
        }

        store.workouts = workouts
        store.save()
    }
}
