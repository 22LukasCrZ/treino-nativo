import SwiftUI
import UIKit

// Sessão de treino com o Personal ao vivo: incentivo falado automático
// (frases locais, sem gastar cota) + conversa por voz com a IA de
// verdade sem sair do treino. Intensidade em Aparência > Personal ao
// vivo; botão de silenciar rápido no topo e no cartão do personal.
struct SessionView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var music: MusicManager
    @EnvironmentObject var voice: VoiceManager
    @EnvironmentObject var personalSettings: PersonalSettings
    @Environment(\.dismiss) var dismiss

    let workout: Workout

    // Cópia viva do treino: mudanças pedidas por voz na sessão
    // (trocar exercício/carga) refletem aqui na hora.
    @State private var activeWorkout: Workout?
    @State private var didSetup: Bool = false
    @State private var exerciseIndex: Int = 0
    @State private var setIndex: Int = 0
    @State private var logs: [[SetLog]] = []
    @State private var repsInput: Int = 10
    @State private var weightInput: Double = 0

    // Descanso por timestamp: data final + total; pausa guarda o resto.
    @State private var restEndDate: Date?
    @State private var restTotal: Double = 60
    @State private var restPaused: Bool = false
    @State private var restPausedRemaining: Double = 0
    @State private var restPausedSince: Date?
    @State private var restNow: Date = Date()
    @State private var resting: Bool = false
    @State private var restStartedAt: Date?
    @State private var restCount: Int = 0
    @State private var restId: Int = 0
    @State private var restWillComment: Bool = false
    @State private var restCommentDelay: Double = 20
    @State private var restCommentSpoken: Bool = false
    @State private var restTenWarned: Bool = false
    @State private var restOvertimeSpoken: Bool = false
    @State private var aiRestTask: Task<Void, Never>?

    @State private var selectedExercise: ExerciseSelection?
    @State private var startedAt: Date = Date()
    @State private var elapsed: Int = 0
    @State private var finished: Bool = false
    @State private var finishSummary: String = ""

    // Personal ao vivo
    @State private var muted: Bool = false
    @State private var setReadySince: Date?
    @State private var setGraceSeconds: Double = 60
    @State private var setCheckInSpoken: Bool = false
    @State private var halfwayAnnounced: Bool = false
    @State private var lastExerciseAnnounced: Bool = false
    @State private var bestWeightByExercise: [String: Double] = [:]
    @State private var bestVolumeByExercise: [String: Double] = [:]
    @State private var bestSessionVolume: Double = 0
    @State private var announcedWeightRecords: Set<String> = []
    @State private var announcedVolumeRecords: Set<String> = []
    @State private var announcedTotalVolume: Bool = false

    // Conversa por voz dentro da sessão
    @StateObject private var listener = ContinuousListener()
    @StateObject private var aiSettings = AISettings()
    @State private var conversationActive: Bool = false
    @State private var chatHistory: [AIMessage] = []
    @State private var aiBusy: Bool = false
    @State private var aiTask: Task<Void, Never>?
    @State private var pendingChange: PendingWorkoutChange?
    @State private var conversationStatus: String = ""
    @State private var lastReply: String = ""
    @State private var showAIConfig: Bool = false

    private let tick = Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()

    private var liveWorkout: Workout { activeWorkout ?? workout }

    private var restRemaining: Double {
        if restPaused { return restPausedRemaining }
        guard let end = restEndDate else { return 0 }
        return max(0, end.timeIntervalSince(restNow))
    }

    private var currentExercise: ExerciseTemplate? {
        guard liveWorkout.exercises.indices.contains(exerciseIndex) else { return nil }
        return liveWorkout.exercises[exerciseIndex]
    }

    private var isLastSetOfExercise: Bool {
        guard let ex = currentExercise else { return true }
        return setIndex >= ex.sets - 1
    }

    private var isLastExercise: Bool {
        exerciseIndex >= liveWorkout.exercises.count - 1
    }

    private var totalSets: Int {
        liveWorkout.exercises.reduce(0) { $0 + $1.sets }
    }

    private var doneSets: Int {
        logs.reduce(0) { $0 + $1.filter { $0.done }.count }
    }

    private var sessionVolume: Double {
        logs.reduce(0) { acc, sets in
            acc + sets.filter { $0.done }.reduce(0) { $0 + Double($1.reps) * $1.weight }
        }
    }

    private var intensity: PersonalIntensity { personalSettings.intensity }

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
                        personalCard
                        musicMiniCard
                    }
                    Button(role: .destructive) {
                        finish(save: !finished)
                    } label: {
                        Text(finished ? "Fechar" : "Finalizar treino")
                            .appFont(.headline)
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
        .sheet(item: $selectedExercise) { selection in
            ExerciseImageDetailView(selection: selection)
        }
        .sheet(isPresented: $showAIConfig) {
            AIConfigView(settings: aiSettings)
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading) {
                Text(liveWorkout.name).appFont(.title2, weight: .bold).foregroundColor(.white)
                Text("Tempo: \(formatDuration(elapsed)) · \(doneSets)/\(totalSets) séries")
                    .foregroundColor(.white.opacity(0.65))
            }
            Spacer()
            if !finished {
                Button {
                    toggleMute()
                } label: {
                    Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .foregroundColor(muted ? .red : .white.opacity(0.85))
                        .appFont(size: 22)
                        .padding(10)
                        .background(Theme.card)
                        .cornerRadius(12)
                }
                .accessibilityLabel(muted ? "Voltar a ouvir o personal" : "Silenciar o personal")
            }
            Image(systemName: "flame.fill").foregroundColor(.orange).appFont(.title)
        }
    }

    private func exerciseCard(_ ex: ExerciseTemplate) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Exercício \(exerciseIndex + 1) de \(liveWorkout.exercises.count)")
                .appFont(.footnote).foregroundColor(.white.opacity(0.6))
            Button {
                selectedExercise = ExerciseSelection(
                    name: ex.name,
                    detail: "\(ex.sets) séries de \(ex.repMin)-\(ex.repMax) reps · descanso \(ex.restSeconds)s"
                        + (ex.weight > 0 ? " · \(formatKg(ex.weight))" : ""))
            } label: {
                Image(ExerciseImages.assetName(for: ex.name))
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: 190)
                    .clipped()
                    .cornerRadius(14)
            }
            .buttonStyle(.plain)
            Text(ex.name).appFont(.title, weight: .bold).foregroundColor(.white)
            Text("Meta: \(ex.sets) séries de \(ex.repMin)-\(ex.repMax) reps · descanso \(ex.restSeconds)s")
                .foregroundColor(.white.opacity(0.75))
            if let last = store.lastPerformance(exerciseName: ex.name) {
                Text(last).appFont(.footnote).foregroundColor(Theme.green)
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
                    .appFont(.subheadline)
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
                .appFont(.headline).foregroundColor(.white)
            HStack(spacing: 20) {
                VStack {
                    Text("Reps feitas").appFont(.footnote).foregroundColor(.white.opacity(0.65))
                    Stepper("\(repsInput)", value: $repsInput, in: 0...100)
                        .foregroundColor(.white)
                        .frame(width: 150)
                }
                VStack {
                    Text("Carga (kg)").appFont(.footnote).foregroundColor(.white.opacity(0.65))
                    HStack {
                        Button { weightInput = max(0, weightInput - 2.5) } label: {
                            Image(systemName: "minus.circle.fill").appFont(.title2)
                        }
                        Text(formatKg(weightInput))
                            .appFont(.headline).foregroundColor(.white)
                            .frame(minWidth: 74)
                        Button { weightInput += 2.5 } label: {
                            Image(systemName: "plus.circle.fill").appFont(.title2)
                        }
                    }
                }
            }
            Button {
                completeSet()
            } label: {
                Text("FEITO — série no bolso")
                    .appFont(.title3, weight: .bold)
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
        RestTimerView(
            remaining: restRemaining,
            total: restTotal,
            paused: restPaused,
            nextText: nextUpText,
            onPauseToggle: { toggleRestPause() },
            onSkip: { endRest(announce: false) },
            onAdd15: { addRestTime(15) })
    }

    private func toggleRestPause() {
        if restPaused {
            restEndDate = Date().addingTimeInterval(restPausedRemaining)
            restPaused = false
            restPausedSince = nil
            restOvertimeSpoken = false
        } else {
            restPausedRemaining = restRemaining
            restPaused = true
            restPausedSince = Date()
        }
        restNow = Date()
    }

    private func addRestTime(_ seconds: Double) {
        restTotal += seconds
        if restPaused {
            restPausedRemaining += seconds
        } else if let end = restEndDate {
            restEndDate = end.addingTimeInterval(seconds)
        }
        restNow = Date()
    }

    private var nextUpText: String {
        guard let ex = currentExercise else { return "" }
        if isLastSetOfExercise {
            if isLastExercise {
                return "Última série do treino depois do descanso. Fecha com raça!"
            }
            let next = liveWorkout.exercises[exerciseIndex + 1]
            return "Depois: \(next.name), série 1 de \(next.sets)."
        }
        return "Depois: \(ex.name), série \(setIndex + 2) de \(ex.sets)."
    }

    // Próximo exercício/série depois do descanso atual.
    private var nextExercise: ExerciseTemplate? {
        if isLastSetOfExercise {
            guard !isLastExercise else { return nil }
            return liveWorkout.exercises[exerciseIndex + 1]
        }
        return currentExercise
    }

    // MARK: Cartão do Personal ao vivo + conversa na sessão

    private var personalCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Personal ao vivo", systemImage: "flame.fill")
                    .appFont(.headline).foregroundColor(.orange)
                Spacer()
                Text(muted ? "silenciado" : intensity.name.lowercased())
                    .appFont(.footnote, weight: .bold)
                    .foregroundColor(.white.opacity(0.75))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Theme.background.opacity(0.6))
                    .cornerRadius(10)
                Button {
                    toggleMute()
                } label: {
                    Image(systemName: muted ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .foregroundColor(muted ? .red : .white.opacity(0.85))
                }
                .accessibilityLabel(muted ? "Voltar a ouvir o personal" : "Silenciar o personal")
            }

            Button {
                toggleConversation()
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: conversationActive ? "stop.circle.fill" : "mic.circle.fill")
                        .appFont(size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(conversationActive
                             ? (aiBusy ? "Personal pensando..." : "Conversando — toca pra parar")
                             : "Conversar com o personal")
                            .appFont(.headline)
                        Text(conversationActive
                             ? "Fala e para de falar: ele responde e volta a ouvir."
                             : "Técnica, trocar exercício, subir carga ou fala \"feito\".")
                            .appFont(.footnote)
                            .foregroundColor(.white.opacity(0.75))
                            .multilineTextAlignment(.leading)
                    }
                    Spacer()
                }
                .foregroundColor(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .background(conversationActive ? Color.red.opacity(0.85) : Theme.grena)
                .cornerRadius(16)
            }

            if listener.isListening {
                Text(listener.transcript.isEmpty ? "Ouvindo... fala aí, monstro." : listener.transcript)
                    .foregroundColor(Theme.green)
                    .appFont(.subheadline)
            }
            if aiBusy {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Personal pensando... segura aí, monstro.")
                        .foregroundColor(.white.opacity(0.8))
                        .appFont(.subheadline)
                }
            }
            if !lastReply.isEmpty {
                Text(lastReply)
                    .foregroundColor(.white.opacity(0.92))
                    .appFont(.subheadline)
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.background.opacity(0.55))
                    .cornerRadius(12)
            }
            if let pending = pendingChange {
                pendingChangeCard(pending)
            }
            if !conversationStatus.isEmpty {
                Text(conversationStatus)
                    .appFont(.footnote).foregroundColor(.orange)
            }
            if !aiSettings.hasKey {
                HStack(spacing: 10) {
                    Text("Sem chave de IA: o incentivo e o \"feito\" funcionam; pra conversar de verdade, cola a chave grátis.")
                        .appFont(.footnote).foregroundColor(.white.opacity(0.65))
                    Spacer()
                    Button("Configurar") { showAIConfig = true }
                        .appFont(.footnote, weight: .bold)
                }
            }
            Text("Intensidade do incentivo: Aparência > Personal ao vivo (Desligado, Leve, Raiz ou Insano).")
                .appFont(.footnote).foregroundColor(.white.opacity(0.5))
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card)
        .cornerRadius(18)
    }

    private func pendingChangeCard(_ pending: PendingWorkoutChange) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Mudança proposta — confirma aí, monstro?", systemImage: "wand.and.stars")
                .appFont(.headline).foregroundColor(.orange)
            ForEach(pending.summary, id: \.self) { line in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "arrow.right.circle.fill").foregroundColor(Theme.green)
                    Text(line).foregroundColor(.white.opacity(0.92)).appFont(.subheadline)
                }
            }
            HStack(spacing: 10) {
                Button {
                    resolvePending(apply: true, speak: conversationActive)
                } label: {
                    Text("Aplicar")
                        .appFont(.headline).foregroundColor(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Theme.green.opacity(0.75)).cornerRadius(12)
                }
                Button {
                    resolvePending(apply: false, speak: conversationActive)
                } label: {
                    Text("Não aplicar")
                        .appFont(.headline).foregroundColor(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Color.red.opacity(0.7)).cornerRadius(12)
                }
            }
            Text("Por voz é só falar \"aplica\" ou \"não\". Nada muda sem sua confirmação.")
                .appFont(.footnote).foregroundColor(.white.opacity(0.6))
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.background.opacity(0.55))
        .cornerRadius(14)
    }

    private var musicMiniCard: some View {
        HStack(spacing: 14) {
            Image(systemName: "music.note").foregroundColor(.white.opacity(0.7))
            VStack(alignment: .leading) {
                Text(music.nowTitle.isEmpty ? "Sem música tocando" : music.nowTitle)
                    .foregroundColor(.white).lineLimit(1)
                if !music.nowArtist.isEmpty {
                    Text(music.nowArtist).appFont(.footnote).foregroundColor(.white.opacity(0.6)).lineLimit(1)
                }
            }
            Spacer()
            Button { music.previous() } label: { Image(systemName: "backward.fill") }
            Button { music.togglePlayPause() } label: {
                Image(systemName: music.isPlaying ? "pause.fill" : "play.fill").appFont(.title2)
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
            Image(systemName: "trophy.fill").appFont(.largeTitle).foregroundColor(.yellow)
            Text("Treino fechado, monstro!")
                .appFont(.title2, weight: .bold).foregroundColor(.white)
            if !finishSummary.isEmpty {
                Text(finishSummary)
                    .foregroundColor(.white.opacity(0.9))
                    .multilineTextAlignment(.center)
            }
            Text("Histórico salvo e cargas atualizadas pra próxima. Come, dorme e volta mais forte.")
                .foregroundColor(.white.opacity(0.75))
                .multilineTextAlignment(.center)
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(Theme.card)
        .cornerRadius(18)
    }

    // MARK: - Setup / limpeza

    private func setup() {
        guard !didSetup else { return }
        didSetup = true
        UIApplication.shared.isIdleTimerDisabled = true
        startedAt = Date()
        activeWorkout = workout
        logs = workout.exercises.map { ex in
            (0..<ex.sets).map { _ in SetLog(reps: ex.repMax, weight: ex.weight, done: false) }
        }
        if let ex = currentExercise {
            repsInput = ex.repMax
            weightInput = ex.weight
        }
        computeRecords()
        setReadySince = Date()
        setGraceSeconds = 60
        listener.silenceInterval = aiSettings.silenceSeconds
        listener.onFinishedSpeaking = { text in
            handleConversationSpeech(text)
        }
        listener.onError = { message in
            if conversationActive {
                conversationActive = false
                conversationStatus = message
            }
        }
        announceStart()
    }

    private func computeRecords() {
        bestWeightByExercise = [:]
        bestVolumeByExercise = [:]
        bestSessionVolume = 0
        for session in store.sessions {
            if session.workoutName == workout.name {
                bestSessionVolume = max(bestSessionVolume, session.volume)
            }
            for entry in session.entries {
                let done = entry.sets.filter { $0.done }
                guard !done.isEmpty else { continue }
                let w = done.map { $0.weight }.max() ?? 0
                let vol = done.reduce(0) { $0 + Double($1.reps) * $1.weight }
                bestWeightByExercise[entry.exerciseName] =
                    max(bestWeightByExercise[entry.exerciseName] ?? 0, w)
                bestVolumeByExercise[entry.exerciseName] =
                    max(bestVolumeByExercise[entry.exerciseName] ?? 0, vol)
            }
        }
    }

    private func cleanup() {
        // Folha aberta por cima (imagem/config) não encerra a sessão.
        if selectedExercise != nil || showAIConfig { return }
        UIApplication.shared.isIdleTimerDisabled = false
        aiRestTask?.cancel()
        aiRestTask = nil
        stopConversation()
        voice.stop()
    }

    private func toggleMute() {
        muted.toggle()
        if muted {
            voice.stopEncouragement()
        }
    }

    // MARK: - Falas automáticas (incentivo local, instantâneo)

    private var autoSpeechAllowed: Bool {
        !muted && !conversationActive && !finished
    }

    private func speakMilestone(_ text: String, priority: SpeechPriority = .normal) {
        guard autoSpeechAllowed, intensity.speaksMilestones else { return }
        voice.speakQueued(text, priority: priority)
    }

    private func speakEncouragement(_ text: String) {
        guard autoSpeechAllowed, intensity.speaksDuringRest else { return }
        voice.speakEncouragement(text)
    }

    private func announceStart() {
        guard let ex = currentExercise else { return }
        var parts = [LivePhrases.pick("start", LivePhrases.start)]
        var first = "\(liveWorkout.name): \(totalSets) séries no total. "
        first += "Começa com \(ex.name), série 1 de \(ex.sets), meta \(ex.repMin) a \(ex.repMax) reps"
        if ex.weight > 0 { first += " com \(formatKg(ex.weight))" }
        first += "."
        parts.append(first)
        if intensity == .raiz || intensity == .insano,
           let tip = LivePhrases.techniqueTip(for: ex.name) {
            parts.append(tip)
        }
        speakMilestone(parts.joined(separator: " "))
        if liveWorkout.exercises.count == 1 {
            lastExerciseAnnounced = true
        }
    }

    // MARK: - Série concluída

    private func completeSet() {
        guard let ex = currentExercise else { return }
        guard logs.indices.contains(exerciseIndex),
              logs[exerciseIndex].indices.contains(setIndex) else { return }
        let reps = repsInput
        let weight = weightInput
        let wasLastSet = isLastSetOfExercise
        let wasLastExercise = isLastExercise
        logs[exerciseIndex][setIndex] = SetLog(reps: reps, weight: weight, done: true)

        if wasLastSet && wasLastExercise {
            finish(save: true)
            return
        }

        let done = doneSets
        let total = totalSets
        let halfway = !halfwayAnnounced && total > 1 && done * 2 >= total
        if halfway { halfwayAnnounced = true }

        // Recordes contra o histórico real.
        var recordNote: String? = nil
        let bestW = bestWeightByExercise[ex.name] ?? 0
        if weight > 0, bestW > 0, weight > bestW,
           !announcedWeightRecords.contains(ex.name) {
            announcedWeightRecords.insert(ex.name)
            recordNote = LivePhrases.pick("recordWeight", LivePhrases.recordWeight)
                + " \(formatKg(weight)) no \(ex.name.lowercased())."
        }
        let exerciseVolume = logs[exerciseIndex].filter { $0.done }
            .reduce(0) { $0 + Double($1.reps) * $1.weight }
        let bestVol = bestVolumeByExercise[ex.name] ?? 0
        if recordNote == nil, exerciseVolume > 0, bestVol > 0,
           exerciseVolume > bestVol,
           !announcedVolumeRecords.contains(ex.name) {
            announcedVolumeRecords.insert(ex.name)
            recordNote = LivePhrases.pick("recordVolume", LivePhrases.recordVolume)
        }
        if recordNote == nil, sessionVolume > 0, bestSessionVolume > 0,
           sessionVolume > bestSessionVolume, !announcedTotalVolume {
            announcedTotalVolume = true
            recordNote = "Volume total já passou o do seu melhor \(liveWorkout.name.lowercased()), Lucas. Tá voando!"
        }

        // Reação à série (meta) + marco + descanso, numa fala só.
        let nextIsNewExercise = wasLastSet && !wasLastExercise
        let nextIsLastExercise = nextIsNewExercise && exerciseIndex + 1 >= liveWorkout.exercises.count - 1
        let milestone = halfway || recordNote != nil || nextIsLastExercise
        if autoSpeechAllowed,
           intensity.speaksEverySet || (intensity.speaksMilestones && milestone) {
            var parts: [String] = []
            if reps > ex.repMax {
                parts.append(LivePhrases.pick("setAbove", LivePhrases.setAboveGoal))
            } else if reps >= ex.repMin {
                parts.append(LivePhrases.pick("setOn", LivePhrases.setOnGoal))
            } else {
                parts.append(LivePhrases.pick("setBelow", LivePhrases.setBelowGoal))
            }
            var data = "\(reps) reps"
            if weight > 0 { data += " com \(formatKg(weight))" }
            data += ". \(done) de \(total) séries no bolso."
            parts.append(data)
            if let recordNote = recordNote { parts.append(recordNote) }
            if halfway {
                parts.append(LivePhrases.pick("halfway", LivePhrases.halfway))
            }
            parts.append("Descansa \(ex.restSeconds) segundos.")
            voice.speakQueued(parts.joined(separator: " "), priority: .normal)
        }

        startRest(seconds: ex.restSeconds)
    }

    private func startRest(seconds: Int) {
        resting = true
        restCount += 1
        restId += 1
        restTotal = Double(seconds)
        restPaused = false
        restPausedSince = nil
        restNow = Date()
        restStartedAt = restNow
        restEndDate = restNow.addingTimeInterval(Double(seconds))
        restCommentSpoken = false
        restTenWarned = false
        restOvertimeSpoken = false

        // Comentário no descanso: Insano sempre, Raiz às vezes, Leve nunca.
        switch intensity {
        case .insano: restWillComment = seconds >= 30
        case .raiz: restWillComment = seconds >= 45 && Double.random(in: 0..<1) < 0.45
        default: restWillComment = false
        }
        restCommentDelay = min(max(Double(seconds) * 0.45, 8), max(Double(seconds) - 12, 8))

        // Frase personalizada da IA de vez em quando (só Insano,
        // descanso longo, com chave): nunca atrasa o fluxo — se
        // chegar tarde, é descartada e vale o comentário local.
        aiRestTask?.cancel()
        aiRestTask = nil
        if intensity == .insano, aiSettings.hasKey, seconds >= 75,
           restCount % 3 == 0, !conversationActive, !muted {
            requestAIRestPhrase(restId: restId)
        }
    }

    private func requestAIRestPhrase(restId expectedId: Int) {
        let nextName = nextExercise?.name ?? "próxima série"
        let prompt = """
        O Lucas está descansando no meio do treino. Manda UMA frase curta de incentivo de personal raiz (máximo 18 palavras), citando que a próxima é \(nextName). Sem markdown, sem emoji, sem mandar treinar com dor.
        """
        let messages = PersonalAI.messages(store: store, history: [], userText: prompt,
                                           extraContext: sessionContext())
        let settings = aiSettings
        aiRestTask = Task {
            let reply = try? await AIClient.chat(settings: settings, messages: messages,
                                                 maxTokens: 60, temperature: 0.8)
            await MainActor.run {
                guard let reply = reply else { return }
                let clean = WorkoutActionParser.split(reply).text
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !clean.isEmpty, clean.count <= 220 else { return }
                guard resting, restId == expectedId, !restCommentSpoken,
                      restRemaining > 15, !conversationActive, !muted,
                      intensity == .insano else { return }
                restCommentSpoken = true
                voice.speakEncouragement(clean)
            }
        }
    }

    // MARK: - Relógio da sessão

    private func onTick() {
        restNow = Date()
        if !finished {
            elapsed = Int(restNow.timeIntervalSince(startedAt))
        }
        guard !finished else { return }

        if resting {
            if !restPaused && restRemaining <= 0 {
                endRest(announce: true)
                return
            }
            // Comentário ocasional no meio do descanso.
            if restWillComment, !restCommentSpoken, !restPaused,
               let started = restStartedAt,
               restNow.timeIntervalSince(started) >= restCommentDelay,
               restRemaining > 12 {
                restCommentSpoken = true
                speakRestComment()
            }
            // Insano: aviso de 10 segundos.
            if intensity == .insano, !restTenWarned, !restPaused,
               restRemaining <= 10.5, restRemaining > 8 {
                restTenWarned = true
                speakEncouragement("10 segundos, monstro. Prepara a pegada e a postura.")
            }
            // Descanso pausado esticando: cobrança depois de 30s.
            if intensity.chargesOvertime, restPaused, !restOvertimeSpoken,
               let pausedSince = restPausedSince,
               restNow.timeIntervalSince(pausedSince) >= 30 {
                restOvertimeSpoken = true
                if autoSpeechAllowed {
                    voice.speakQueued(LivePhrases.pick("overtime", LivePhrases.overtime),
                                      priority: .normal)
                }
            }
        } else if intensity.chargesOvertime, !setCheckInSpoken,
                  let ready = setReadySince,
                  restNow.timeIntervalSince(ready) >= setGraceSeconds {
            // Série demorando demais pra fechar: check-in do personal.
            setCheckInSpoken = true
            speakEncouragement(LivePhrases.pick("setCheckIn", LivePhrases.setCheckIn))
        }
    }

    private func speakRestComment() {
        guard autoSpeechAllowed, intensity.speaksDuringRest else { return }
        // Metade das vezes: técnica do próximo exercício.
        if let next = nextExercise,
           let tip = LivePhrases.techniqueTip(for: next.name),
           Double.random(in: 0..<1) < 0.55 {
            voice.speakEncouragement("Na próxima, \(next.name.lowercased()): \(tip)")
        } else {
            voice.speakEncouragement(LivePhrases.pick("restComment", LivePhrases.restComment))
        }
    }

    private func endRest(announce: Bool) {
        guard resting else { return }
        aiRestTask?.cancel()
        aiRestTask = nil
        resting = false
        restPaused = false
        restPausedSince = nil
        restEndDate = nil
        restStartedAt = nil

        let wasLastSet = isLastSetOfExercise
        advance()
        setReadySince = Date()
        setGraceSeconds = 45
        setCheckInSpoken = false

        guard let ex = currentExercise else { return }
        let isNewExercise = wasLastSet
        let nextIsLastSet = isLastSetOfExercise
        let enteringLastExercise = isNewExercise && isLastExercise && !lastExerciseAnnounced
        if enteringLastExercise { lastExerciseAnnounced = true }
        let milestone = isNewExercise || nextIsLastSet || enteringLastExercise

        if announce {
            voice.beepAndVibrate()
        }
        if conversationActive {
            if announce {
                conversationStatus = "Descanso acabou: \(ex.name), série \(setIndex + 1) de \(ex.sets)."
            }
            return
        }
        guard autoSpeechAllowed, intensity.speaksMilestones else { return }
        guard announce || intensity.speaksEverySet || milestone else { return }

        var parts: [String] = []
        if announce {
            parts.append(LivePhrases.pick("restOver", LivePhrases.restOver))
        } else {
            parts.append("Bora, Lucas!")
        }
        var call = "\(ex.name), série \(setIndex + 1) de \(ex.sets), meta \(ex.repMin) a \(ex.repMax) reps"
        if weightInput > 0 { call += " com \(formatKg(weightInput))" }
        call += "."
        parts.append(call)
        if enteringLastExercise {
            parts.append(LivePhrases.pick("lastExercise", LivePhrases.lastExercise))
        } else if nextIsLastSet {
            parts.append(LivePhrases.pick("lastSet", LivePhrases.lastSet))
        } else if isNewExercise {
            parts.append(LivePhrases.pick("newExercise", LivePhrases.newExercise))
            if intensity == .raiz || intensity == .insano,
               let tip = LivePhrases.techniqueTip(for: ex.name) {
                parts.append(tip)
            }
        }
        // Fim de descanso tem prioridade alta; pular descanso é normal.
        voice.speakQueued(parts.joined(separator: " "),
                          priority: announce ? .high : .normal)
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
            if next.name != ex.name {
                weightInput = next.weight
            }
        }
    }

    // MARK: - Finalizar

    private func finish(save: Bool) {
        if finished {
            cleanup()
            dismiss()
            return
        }
        stopConversation()
        aiRestTask?.cancel()
        aiRestTask = nil
        if save {
            let entries: [SessionEntry] = liveWorkout.exercises.indices.map { i in
                let ex = liveWorkout.exercises[i]
                let sets = logs.indices.contains(i) ? logs[i] : []
                return SessionEntry(exerciseName: ex.name, repMin: ex.repMin, repMax: ex.repMax, sets: sets)
            }
            let session = WorkoutSession(
                workoutName: liveWorkout.name,
                date: startedAt,
                durationSeconds: max(elapsed, 1),
                entries: entries)
            store.addSession(session)
            finished = true
            resting = false

            let minutes = max(elapsed / 60, 1)
            var summary = "\(doneSets) de \(totalSets) séries em \(minutes) min"
            if sessionVolume > 0 {
                summary += " · volume \(Int(sessionVolume.rounded())) kg"
            }
            let records = announcedWeightRecords.count + announcedVolumeRecords.count
                + (announcedTotalVolume ? 1 : 0)
            if records > 0 {
                summary += " · \(records) recorde\(records > 1 ? "s" : "") hoje"
            }
            finishSummary = summary + "."

            voice.beepAndVibrate()
            if !muted, intensity.speaksMilestones {
                var spoken = LivePhrases.pick("workoutDone", LivePhrases.workoutDone)
                spoken += " \(doneSets) de \(totalSets) séries em \(minutes) minutos"
                if sessionVolume > 0 {
                    spoken += ", volume de \(Int(sessionVolume.rounded())) quilos"
                }
                if records > 0 {
                    spoken += ", com \(records) recorde\(records > 1 ? "s" : "")"
                }
                spoken += ". Come, dorme e volta mais forte, Lucas."
                voice.speak(spoken, priority: .high)
            }
        } else {
            cleanup()
            dismiss()
        }
    }

    // MARK: - Conversa por voz dentro da sessão

    private func toggleConversation() {
        if conversationActive {
            stopConversation()
            conversationStatus = "Conversa encerrada. Personal ao vivo segue incentivando."
            return
        }
        guard !finished else { return }
        voice.stopEncouragement()
        aiSettings.refreshKeyState()
        conversationActive = true
        conversationStatus = aiSettings.hasKey
            ? ""
            : "Modo local: fala \"feito\", \"pausa música\" ou \"continua música\". Pra conversar de verdade, cola a chave grátis."
        listener.silenceInterval = aiSettings.silenceSeconds
        listener.start()
    }

    private func stopConversation() {
        conversationActive = false
        aiBusy = false
        aiTask?.cancel()
        aiTask = nil
        listener.stop()
    }

    private func restartListeningIfNeeded() {
        guard conversationActive, !finished else { return }
        listener.silenceInterval = aiSettings.silenceSeconds
        listener.start()
    }

    private func speakReplyAndListen(_ reply: String) {
        lastReply = reply
        voice.speak(reply, priority: .high) {
            restartListeningIfNeeded()
        }
    }

    private func normalized(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive],
                     locale: Locale(identifier: "pt-BR")).lowercased()
    }

    private func handleConversationSpeech(_ raw: String) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard conversationActive, !text.isEmpty, !aiBusy else { return }
        conversationStatus = ""
        let n = normalized(text)
        let words = n.split(separator: " ").count

        // Confirmação de mudança pendente vem primeiro.
        if pendingChange != nil, handleConfirmation(text) {
            return
        }

        // Comandos locais instantâneos (funcionam sem chave).
        if words <= 5,
           n.contains("feito") || n.contains("proxima") || n.contains("acabei")
            || n.contains("serie feita") {
            chatHistory.append(AIMessage(role: "user", content: text))
            if resting {
                endRest(announce: false)
                if let ex = currentExercise {
                    speakReplyAndListen("Bora, Lucas! \(ex.name), série \(setIndex + 1) de \(ex.sets). Sem migué!")
                } else {
                    speakReplyAndListen("Bora, monstro!")
                }
            } else {
                let before = doneSets
                completeSet()
                if finished {
                    conversationActive = false
                    lastReply = "Treino fechado, monstro!"
                } else if doneSets > before, let ex = currentExercise {
                    speakReplyAndListen("Série no bolso, monstro! Descansa \(ex.restSeconds) segundos. Fala comigo se precisar.")
                } else {
                    speakReplyAndListen("Não consegui marcar, Lucas. Confere a tela aí.")
                }
            }
            return
        }
        if n.contains("pausa") && n.contains("musica") || n.contains("para a musica") {
            music.pause()
            speakReplyAndListen("Música pausada, monstro. Foco total agora.")
            return
        }
        if n.contains("continua") && n.contains("musica") || n.contains("volta a musica")
            || n.contains("toca a musica") {
            music.resume()
            speakReplyAndListen("Música de volta, guerreiro. Bora treinar!")
            return
        }
        if n.contains("silencia") || n.contains("fica quieto") || n.contains("para de falar") {
            muted = true
            speakReplyAndListen("Beleza, Lucas: incentivo silenciado. A conversa comigo continua se você chamar.")
            return
        }
        if n.contains("volta a falar") || n.contains("pode falar") {
            muted = false
            speakReplyAndListen("Voltei, monstro! Personal ao vivo na área de novo.")
            return
        }
        if n.contains("quanto falta") || n.contains("quantas series faltam")
            || n.contains("qual a proxima") || n.contains("o que falta") {
            speakReplyAndListen(sessionStatusReply())
            return
        }

        // Conversa de verdade precisa da chave.
        aiSettings.refreshKeyState()
        guard aiSettings.hasKey else {
            speakReplyAndListen("Pra conversar de verdade eu preciso da sua chave grátis de IA, Lucas. Toca em Configurar aqui no cartão, cola a chave e a gente conversa. Enquanto isso, fala feito que eu marco a série.")
            return
        }
        sendToAI(text: text)
    }

    private func sessionStatusReply() -> String {
        guard let ex = currentExercise else { return "Treino praticamente fechado, monstro." }
        var reply = "Você tá em \(ex.name), série \(setIndex + 1) de \(ex.sets)"
        if resting {
            reply += ", descansando: faltam \(Int(restRemaining.rounded())) segundos"
        }
        reply += ". \(doneSets) de \(totalSets) séries feitas, \(totalSets - doneSets) faltando. Bora, Lucas!"
        return reply
    }

    private func sessionContext() -> String {
        var lines: [String] = ["SESSÃO ATUAL (treino acontecendo agora):"]
        if let wi = store.workouts.firstIndex(where: { $0.id == workout.id }) {
            lines.append("Treino em andamento: W\(wi) \(liveWorkout.name). Mudanças pedidas agora provavelmente são nesse treino (W\(wi)), salvo se o Lucas disser outro.")
        } else {
            lines.append("Treino em andamento: \(liveWorkout.name).")
        }
        if let ex = currentExercise {
            lines.append("Exercício atual: E\(exerciseIndex) \(ex.name), série \(setIndex + 1) de \(ex.sets), meta \(ex.repMin)-\(ex.repMax) reps, carga na tela \(formatKg(weightInput)), reps na tela \(repsInput).")
        }
        if resting {
            lines.append("Estado: descansando, faltam \(Int(restRemaining.rounded()))s de \(Int(restTotal))s.")
        } else {
            lines.append("Estado: entre séries / executando.")
        }
        lines.append("Progresso: \(doneSets)/\(totalSets) séries feitas, \(formatDuration(elapsed)) de treino, volume \(Int(sessionVolume.rounded())) kg.")
        let remaining = liveWorkout.exercises.enumerated()
            .filter { $0.offset >= exerciseIndex }
            .map { "E\($0.offset) \($0.element.name)" }
            .joined(separator: "; ")
        lines.append("Restante: \(remaining).")
        lines.append("Se ele pedir troca de exercício/carga agora, use as ações com os índices W/E acima e confirme antes de aplicar.")
        return lines.joined(separator: "\n")
    }

    private func handleConfirmation(_ text: String) -> Bool {
        guard pendingChange != nil else { return false }
        let n = normalized(text)
        let yesWords = ["aplica", "aplicar", "pode aplicar", "confirma", "confirmado",
                        "isso ai", "manda ver", "fechado"]
        let noWords = ["nao aplica", "nao", "cancela", "deixa pra la", "esquece",
                       "para ai", "para com isso"]
        let isNo = noWords.contains { n.contains($0) }
        let stripped = n.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        let isYes = !isNo && (yesWords.contains { n.contains($0) } || stripped == "sim")
        guard isYes || isNo else { return false }
        chatHistory.append(AIMessage(role: "user", content: text))
        resolvePending(apply: isYes, speak: true)
        return true
    }

    private func resolvePending(apply: Bool, speak: Bool) {
        guard let pending = pendingChange else { return }
        pendingChange = nil
        let reply: String
        if apply {
            WorkoutChangeEngine.apply(pending, to: store)
            syncActiveWorkoutFromStore()
            reply = "Aplicado, monstro! " + pending.summary.joined(separator: " ")
                + " Já vale aqui na sessão."
        } else {
            reply = "Beleza, não mexi em nada. Treino segue como estava, guerreiro."
        }
        chatHistory.append(AIMessage(role: "assistant", content: reply))
        if speak && conversationActive {
            speakReplyAndListen(reply)
        } else {
            lastReply = reply
        }
    }

    // Reflete no treino em andamento uma mudança aplicada por voz,
    // preservando as séries já feitas.
    private func syncActiveWorkoutFromStore() {
        guard let updated = store.workouts.first(where: { $0.id == workout.id }) else { return }
        let oldLogsById: [UUID: [SetLog]] = Dictionary(
            uniqueKeysWithValues: zip(liveWorkout.exercises.map { $0.id }, logs)
                .map { ($0.0, $0.1) })
        let oldExerciseId = currentExercise?.id
        activeWorkout = updated
        logs = updated.exercises.map { ex in
            let preserved = (oldLogsById[ex.id] ?? []).filter { $0.done }
            var sets = Array(preserved.prefix(ex.sets))
            while sets.count < ex.sets {
                sets.append(SetLog(reps: ex.repMax, weight: ex.weight, done: false))
            }
            return sets
        }
        if updated.exercises.isEmpty {
            exerciseIndex = 0
            setIndex = 0
            return
        }
        if let oldExerciseId = oldExerciseId,
           let idx = updated.exercises.firstIndex(where: { $0.id == oldExerciseId }) {
            exerciseIndex = idx
        }
        exerciseIndex = min(max(exerciseIndex, 0), updated.exercises.count - 1)
        if let ex = currentExercise {
            let firstOpen = logs[exerciseIndex].firstIndex(where: { !$0.done }) ?? (ex.sets - 1)
            setIndex = min(max(firstOpen, 0), max(ex.sets - 1, 0))
            repsInput = ex.repMax
            let lastDoneWeight = logs[exerciseIndex].filter { $0.done }.last?.weight
            weightInput = lastDoneWeight ?? ex.weight
        }
        setReadySince = Date()
        setCheckInSpoken = false
    }

    private func sendToAI(text: String) {
        aiBusy = true
        lastReply = ""
        let history = chatHistory
        chatHistory.append(AIMessage(role: "user", content: text))
        let messages = PersonalAI.messages(store: store, history: history,
                                           userText: text, allowActions: true,
                                           extraContext: sessionContext())
        let settings = aiSettings
        let currentStore = store
        aiTask = Task {
            var rawReply = ""
            var spokenBuffer = ""
            var spokeSomething = false
            do {
                let reply = try await AIClient.chatStream(
                    settings: settings, messages: messages,
                    maxTokens: 220, temperature: 0.6
                ) { piece in
                    rawReply += piece
                    let display = WorkoutActionParser.displayText(from: rawReply)
                    DispatchQueue.main.async { lastReply = display }
                    spokenBuffer += piece
                    if let cut = spokenBuffer.range(of: "<acoes>") {
                        spokenBuffer = String(spokenBuffer[..<cut.lowerBound])
                    }
                    let sentences = SentenceSplitter.extract(from: &spokenBuffer)
                    for sentence in sentences {
                        spokeSomething = true
                        DispatchQueue.main.async {
                            voice.speakQueued(sentence, priority: .high)
                        }
                    }
                }
                if Task.isCancelled { return }
                let parsed = WorkoutActionParser.split(reply)
                let pending = WorkoutChangeEngine.validate(actions: parsed.actions,
                                                           store: currentStore)
                var finalText = parsed.text
                if pending != nil && !finalText.lowercased().contains("aplica") {
                    finalText += " Aplico aí, monstro? Fala aplica ou não."
                }
                if finalText.isEmpty {
                    finalText = pending != nil
                        ? "Montei a mudança, monstro. Aplico aí? Fala aplica ou não."
                        : "Fala de novo, monstro, que eu não peguei."
                }
                var rest = spokenBuffer.trimmingCharacters(in: .whitespacesAndNewlines)
                if pending != nil && !spokeSomething {
                    rest = finalText
                } else if pending != nil, !rest.lowercased().contains("aplica"),
                          !finalText.lowercased().contains("aplica aí, monstro? fala") {
                    rest += " Aplico aí, monstro? Fala aplica ou não."
                }
                await MainActor.run {
                    aiBusy = false
                    chatHistory.append(AIMessage(role: "assistant", content: finalText))
                    lastReply = finalText
                    pendingChange = pending
                    if conversationActive {
                        if !rest.isEmpty {
                            voice.speakQueued(rest, priority: .high)
                            spokeSomething = true
                        }
                        if spokeSomething {
                            voice.speakQueued("", priority: .high, onAllFinished: {
                                restartListeningIfNeeded()
                            })
                        } else {
                            restartListeningIfNeeded()
                        }
                    }
                }
            } catch {
                if Task.isCancelled { return }
                await MainActor.run {
                    aiBusy = false
                    conversationStatus = (error as? LocalizedError)?.errorDescription
                        ?? "Deu erro chamando a IA. Tenta de novo."
                    if conversationActive {
                        speakReplyAndListen("Deu ruim na conexão com a IA, Lucas. O incentivo local segue firme; tenta falar comigo de novo já já.")
                    }
                }
            }
        }
    }
}
