import Foundation

final class Store: ObservableObject {
    @Published var workouts: [Workout] = []
    @Published var sessions: [WorkoutSession] = []

    private var fileURL: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return dir.appendingPathComponent("treino-dados.json")
    }

    private struct Payload: Codable {
        var workouts: [Workout]
        var sessions: [WorkoutSession]
    }

    init() {
        load()
    }

    func load() {
        if let data = try? Data(contentsOf: fileURL),
           let payload = try? JSONDecoder().decode(Payload.self, from: data) {
            workouts = payload.workouts
            sessions = payload.sessions
        } else {
            workouts = Templates.all
            sessions = []
            save()
        }
    }

    func save() {
        let payload = Payload(workouts: workouts, sessions: sessions)
        if let data = try? JSONEncoder().encode(payload) {
            try? data.write(to: fileURL, options: [.atomic])
        }
    }

    func addWorkout(_ workout: Workout) {
        workouts.append(workout)
        save()
    }

    func updateWorkout(_ workout: Workout) {
        if let i = workouts.firstIndex(where: { $0.id == workout.id }) {
            workouts[i] = workout
        } else {
            workouts.append(workout)
        }
        save()
    }

    func deleteWorkout(_ workout: Workout) {
        workouts.removeAll { $0.id == workout.id }
        save()
    }

    func addSession(_ session: WorkoutSession) {
        sessions.insert(session, at: 0)
        applyProgression(from: session)
        save()
    }

    func deleteSession(_ session: WorkoutSession) {
        sessions.removeAll { $0.id == session.id }
        save()
    }

    // Dupla progressão: bateu o topo das reps em TODAS as séries feitas
    // -> sugere +2,5 kg (ou +5 kg se carga alta) no modelo do treino.
    private func applyProgression(from session: WorkoutSession) {
        for entry in session.entries {
            let done = entry.sets.filter { $0.done }
            guard !done.isEmpty else { continue }
            let hitTop = done.allSatisfy { $0.reps >= entry.repMax }
            let lastWeight = done.map { $0.weight }.max() ?? 0
            for wi in workouts.indices {
                for ei in workouts[wi].exercises.indices
                where workouts[wi].exercises[ei].name == entry.exerciseName {
                    if hitTop && lastWeight > 0 {
                        let bump = lastWeight >= 60 ? 5.0 : 2.5
                        workouts[wi].exercises[ei].weight = lastWeight + bump
                    } else if lastWeight > 0 {
                        workouts[wi].exercises[ei].weight = lastWeight
                    }
                }
            }
        }
    }

    // Sugestões locais do "personal" a partir do histórico.
    func progressionTips() -> [String] {
        var tips: [String] = []
        if sessions.isEmpty {
            return ["Zero treino concluído ainda, Lucas. Sem anotar carga eu não faço milagre, monstro. Fecha o primeiro treino e eu começo a cobrar evolução de verdade."]
        }
        var seen: Set<String> = []
        for session in sessions {
            for entry in session.entries where !seen.contains(entry.exerciseName) {
                seen.insert(entry.exerciseName)
                let done = entry.sets.filter { $0.done }
                guard !done.isEmpty else { continue }
                let lastWeight = done.map { $0.weight }.max() ?? 0
                let hitTop = done.allSatisfy { $0.reps >= entry.repMax }
                let hitMin = done.allSatisfy { $0.reps >= entry.repMin }
                if hitTop && lastWeight > 0 {
                    let bump = lastWeight >= 60 ? 5.0 : 2.5
                    tips.append("\(entry.exerciseName): bateu o topo (\(entry.repMax) reps) em todas as séries. Sobe pra \(formatKg(lastWeight + bump)) no próximo treino, sem ego e sem roubar.")
                } else if hitMin && lastWeight > 0 {
                    tips.append("\(entry.exerciseName): mantém \(formatKg(lastWeight)) e busca mais 1 repetição por série até fechar \(entry.repMax) em todas.")
                } else if lastWeight > 0 {
                    tips.append("\(entry.exerciseName): ainda não fechou o mínimo de \(entry.repMin) reps. Mantém ou tira um pouco da carga e domina a técnica primeiro.")
                } else {
                    tips.append("\(entry.exerciseName): anota a carga usada, monstro. Sem número não tem progressão.")
                }
            }
            if tips.count >= 8 { break }
        }
        return tips
    }

    func lastPerformance(exerciseName: String) -> String? {
        for session in sessions {
            if let entry = session.entries.first(where: { $0.exerciseName == exerciseName }) {
                let done = entry.sets.filter { $0.done }
                guard !done.isEmpty else { continue }
                let reps = done.map { String($0.reps) }.joined(separator: "/")
                let w = done.map { $0.weight }.max() ?? 0
                return "Última vez: \(reps) reps com \(formatKg(w))"
            }
        }
        return nil
    }
}

func formatKg(_ value: Double) -> String {
    if value == value.rounded() {
        return "\(Int(value)) kg"
    }
    let s = String(format: "%.1f", value).replacingOccurrences(of: ".", with: ",")
    return "\(s) kg"
}

func formatDuration(_ seconds: Int) -> String {
    let m = seconds / 60
    let s = seconds % 60
    if m >= 60 {
        return "\(m / 60)h \(m % 60)min"
    }
    return String(format: "%d:%02d", m, s)
}
