import SwiftUI
import UIKit

struct SessionView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var music: MusicManager
    @EnvironmentObject var voice: VoiceManager
    @Environment(\.dismiss) var dismiss

    let workout: Workout

    @State private var exerciseIndex: Int = 0
    @State private var setIndex: Int = 0
    @State private var logs: [[SetLog]] = []
    @State private var repsInput: Int = 10
    @State private var weightInput: Double = 0
    @State private var restRemaining: Int = 0
    @State private var resting: Bool = false
    @State private var startedAt: Date = Date()
    @State private var elapsed: Int = 0
    @State private var finished: Bool = false
    @StateObject private var listener = CommandListener()

    private let tick = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var currentExercise: ExerciseTemplate? {
        guard workout.exercises.indices.contains(exerciseIndex) else { return nil }
        return workout.exercises[exerciseIndex]
    }

    private var isLastSetOfExercise: Bool {
        guard let ex = currentExercise else { return true }
        return setIndex >= ex.sets - 1
    }

    private var isLastExercise: Bool {
        exerciseIndex >= workout.exercises.count - 1
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 16) {
                    header
                    if finished {
                        finishedCard
                    } else if let ex = currentExercise {
                        exerciseCard(ex)
                        if resting {
                            restCard
                        } else {
                            setCard(ex)
                        }
                        voiceCard
                        musicMiniCard
                    }
                    Button(role: .destructive) {
                        finish(save: !finished)
                    } label: {
                        Text(finished ? "Fechar" : "Finalizar treino")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Theme.grena)
                            .foregroundColor(.white)
                            .cornerRadius(14)
                    }
                    if !finished {
                        Button("Cancelar sem salvar") {
                            cleanup()
                            dismiss()
                        }
                        .foregroundColor(.white.opacity(0.6))
                    }
                }
                .padding()
            }
        }
        .onAppear { setup() }
        .onDisappear { cleanup() }
        .onReceive(tick) { _ in onTick() }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(workout.name).font(.title2.bold()).foregroundColor(.white)
                Text("Tempo: \(formatDuration(elapsed))")
                    .foregroundColor(.white.opacity(0.65))
            }
            Spacer()
            Image(systemName: "flame.fill").foregroundColor(.orange).font(.title)
        }
    }

    private func exerciseCard(_ ex: ExerciseTemplate) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Exercício \(exerciseIndex + 1) de \(workout.exercises.count)")
                .font(.footnote).foregroundColor(.white.opacity(0.6))
            Text(ex.name).font(.title.bold()).foregroundColor(.white)
            Text("Meta: \(ex.sets) séries de \(ex.repMin)-\(ex.repMax) reps · descanso \(ex.restSeconds)s")
                .foregroundColor(.white.opacity(0.75))
            if let last = store.lastPerformance(exerciseName: ex.name) {
                Text(last).font(.footnote).foregroundColor(Theme.green)
            }
            if logs.indices.contains(exerciseIndex) {
                ForEach(logs[exerciseIndex].indices, id: \.self) { i in
                    let log = logs[exerciseIndex][i]
                    HStack {
                        Image(systemName: log.done ? "checkmark.circle.fill" : "circle")
                            .foregroundColor(log.done ? Theme.green : .white.opacity(0.4))
                        Text("Série \(i + 1)").foregroundColor(.white)
                        Spacer()
                        if log.done {
                            Text("\(log.reps) reps · \(formatKg(log.weight))")
                                .foregroundColor(.white.opacity(0.7))
                        }
                    }
                    .font(.subheadline)
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card)
        .cornerRadius(18)
    }

    private func setCard(_ ex: ExerciseTemplate) -> some View {
        VStack(spacing: 14) {
            Text("Série \(setIndex + 1) de \(ex.sets)")
                .font(.headline).foregroundColor(.white)
            HStack(spacing: 20) {
                VStack {
                    Text("Reps feitas").font(.footnote).foregroundColor(.white.opacity(0.65))
                    Stepper("\(repsInput)", value: $repsInput, in: 0...100)
                        .foregroundColor(.white)
                        .frame(width: 150)
                }
                VStack {
                    Text("Carga (kg)").font(.footnote).foregroundColor(.white.opacity(0.65))
                    HStack {
                        Button { weightInput = max(0, weightInput - 2.5) } label: {
                            Image(systemName: "minus.circle.fill").font(.title2)
                        }
                        Text(formatKg(weightInput))
                            .font(.headline).foregroundColor(.white)
                            .frame(minWidth: 74)
                        Button { weightInput += 2.5 } label: {
                            Image(systemName: "plus.circle.fill").font(.title2)
                        }
                    }
                }
            }
            Button {
                completeSet()
            } label: {
                Text("FEITO — série no bolso")
                    .font(.title3.bold())
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 16)
                    .background(Theme.green.opacity(0.75))
                    .cornerRadius(14)
            }
        }
        .padding()
        .background(Theme.card)
        .cornerRadius(18)
    }

    private var restCard: some View {
        VStack(spacing: 12) {
            Text("DESCANSO").font(.headline).foregroundColor(.white.opacity(0.7))
            Text(formatDuration(restRemaining))
                .font(.system(size: 76, weight: .bold, design: .rounded))
                .foregroundColor(.white)
            Text(nextUpText)
                .foregroundColor(.white.opacity(0.75))
                .multilineTextAlignment(.center)
            HStack(spacing: 14) {
                Button("+15s") { restRemaining += 15 }
                    .buttonStyle(.bordered)
                Button("Pular descanso") { endRest(announce: false) }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(Theme.grena.opacity(0.45))
        .cornerRadius(18)
    }

    private var nextUpText: String {
        guard let ex = currentExercise else { return "" }
        if isLastSetOfExercise {
            if isLastExercise {
                return "Última série do treino depois do descanso. Fecha com raça!"
            }
            let next = workout.exercises[exerciseIndex + 1]
            return "Depois: \(next.name), série 1 de \(next.sets)."
        }
        return "Depois: \(ex.name), série \(setIndex + 2) de \(ex.sets)."
    }

    private var voiceCard: some View {
        VStack(spacing: 8) {
            Button {
                if listener.isListening {
                    listener.stop()
                } else {
                    listener.start()
                }
            } label: {
                Label(listener.isListening ? "Ouvindo... toca pra parar" : "Comando de voz: \"feito\"",
                      systemImage: listener.isListening ? "waveform" : "mic.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(listener.isListening ? Theme.grena : Theme.card)
                    .foregroundColor(.white)
                    .cornerRadius(14)
            }
            if !listener.statusMessage.isEmpty {
                Text(listener.statusMessage)
                    .font(.footnote).foregroundColor(.white.opacity(0.65))
                    .multilineTextAlignment(.center)
            }
            if !listener.lastHeard.isEmpty {
                Text("Ouvi: \"\(listener.lastHeard)\"")
                    .font(.footnote).foregroundColor(.white.opacity(0.5))
            }
        }
    }

    private var musicMiniCard: some View {
        HStack(spacing: 14) {
            Image(systemName: "music.note").foregroundColor(.white.opacity(0.7))
            VStack(alignment: .leading) {
                Text(music.nowTitle.isEmpty ? "Sem música tocando" : music.nowTitle)
                    .foregroundColor(.white).lineLimit(1)
                if !music.nowArtist.isEmpty {
                    Text(music.nowArtist).font(.footnote).foregroundColor(.white.opacity(0.6)).lineLimit(1)
                }
            }
            Spacer()
            Button { music.previous() } label: { Image(systemName: "backward.fill") }
            Button { music.togglePlayPause() } label: {
                Image(systemName: music.isPlaying ? "pause.fill" : "play.fill").font(.title2)
            }
            Button { music.next() } label: { Image(systemName: "forward.fill") }
        }
        .foregroundColor(.white)
        .padding()
        .background(Theme.card)
        .cornerRadius(14)
    }

    private var finishedCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "trophy.fill").font(.largeTitle).foregroundColor(.yellow)
            Text("Treino fechado, monstro!")
                .font(.title2.bold()).foregroundColor(.white)
            Text("Histórico salvo e cargas atualizadas pra próxima. Come, dorme e volta mais forte.")
                .foregroundColor(.white.opacity(0.75))
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(Theme.card)
        .cornerRadius(18)
    }

    // MARK: - Lógica

    private func setup() {
        UIApplication.shared.isIdleTimerDisabled = true
        startedAt = Date()
        logs = workout.exercises.map { ex in
            (0..<ex.sets).map { _ in SetLog(reps: ex.repMax, weight: ex.weight, done: false) }
        }
        if let ex = currentExercise {
            repsInput = ex.repMax
            weightInput = ex.weight
        }
        listener.onCommand = { command in
            handleCommand(command)
        }
        voice.speak("Bora, Lucas! \(workout.name) começando. Sem mimimi, primeira série com técnica.")
    }

    private func cleanup() {
        UIApplication.shared.isIdleTimerDisabled = false
        listener.stop()
    }

    private func handleCommand(_ command: String) {
        switch command {
        case "feito":
            if resting {
                endRest(announce: false)
            } else if !finished {
                completeSet()
            }
        case "pausa_musica":
            music.pause()
        case "continua_musica":
            music.resume()
        default:
            break
        }
    }

    private func completeSet() {
        guard let ex = currentExercise else { return }
        guard logs.indices.contains(exerciseIndex),
              logs[exerciseIndex].indices.contains(setIndex) else { return }
        logs[exerciseIndex][setIndex] = SetLog(reps: repsInput, weight: weightInput, done: true)

        let allDone = isLastSetOfExercise && isLastExercise
        if allDone {
            finish(save: true)
            return
        }
        resting = true
        restRemaining = ex.restSeconds
        voice.speak(PersonalPhrases.pick(PersonalPhrases.setDone)
                    + " Descansa \(ex.restSeconds) segundos.")
    }

    private func onTick() {
        if !finished {
            elapsed = Int(Date().timeIntervalSince(startedAt))
        }
        if resting {
            if restRemaining > 0 {
                restRemaining -= 1
            }
            if restRemaining <= 0 {
                endRest(announce: true)
            }
        }
    }

    private func endRest(announce: Bool) {
        guard resting else { return }
        resting = false
        advance()
        if announce {
            voice.beepAndVibrate()
            if let ex = currentExercise {
                voice.speak(PersonalPhrases.pick(PersonalPhrases.restOver)
                            + " \(ex.name), série \(setIndex + 1) de \(ex.sets).")
            }
        }
    }

    private func advance() {
        guard let ex = currentExercise else { return }
        if isLastSetOfExercise {
            exerciseIndex += 1
            setIndex = 0
        } else {
            setIndex += 1
        }
        if let next = currentExercise {
            repsInput = next.repMax
            // Mantém a carga da série anterior do mesmo exercício.
            if next.name == ex.name {
                weightInput = weightInput
            } else {
                weightInput = next.weight
            }
        }
    }

    private func finish(save: Bool) {
        if finished {
            cleanup()
            dismiss()
            return
        }
        if save {
            let entries: [SessionEntry] = workout.exercises.indices.map { i in
                let ex = workout.exercises[i]
                let sets = logs.indices.contains(i) ? logs[i] : []
                return SessionEntry(exerciseName: ex.name, repMin: ex.repMin, repMax: ex.repMax, sets: sets)
            }
            let session = WorkoutSession(
                workoutName: workout.name,
                date: startedAt,
                durationSeconds: max(elapsed, 1),
                entries: entries)
            store.addSession(session)
            finished = true
            resting = false
            voice.beepAndVibrate()
            voice.speak(PersonalPhrases.pick(PersonalPhrases.workoutDone))
        } else {
            cleanup()
            dismiss()
        }
    }
}
