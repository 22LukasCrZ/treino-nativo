import SwiftUI

// Aba Personal: IA de verdade (chave do próprio Lucas, grátis) +
// personal local como reserva sem chave.
struct PersonalAIView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var voice: VoiceManager
    @EnvironmentObject var music: MusicManager
    @EnvironmentObject var personalSettings: PersonalSettings
    @StateObject private var settings = AISettings()
    @StateObject private var listener = ContinuousListener()

    @State private var section: Int = 0 // 0 conversar, 1 montar, 2 progresso
    @State private var chat: [AIMessage] = []
    @State private var input: String = ""
    @State private var busy: Bool = false
    @State private var status: String = ""
    @State private var continuousVoice: Bool = false
    @State private var showConfig: Bool = false
    @State private var pendingChange: PendingWorkoutChange?
    @State private var selectedExercise: ExerciseSelection?
    @State private var showVoiceHelp: Bool = false

    // Montar treino
    @State private var goal: String = "Hipertrofia"
    @State private var focus: String = "Peito e tríceps"
    @State private var level: String = "Intermediário"
    @State private var minutes: String = "60"
    @State private var equipment: String = "Academia completa"
    @State private var limitations: String = ""
    @State private var proposal: WorkoutProposal?
    @State private var proposalSaved: Bool = false
    @State private var startingProposal: Workout?

    // Progresso
    @State private var progressText: String = ""

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        headerCard
                        Picker("Seção", selection: $section) {
                            Text("Conversar").tag(0)
                            Text("Montar treino").tag(1)
                            Text("Progresso").tag(2)
                        }
                        .pickerStyle(.segmented)

                        if section == 0 { chatSection }
                        if section == 1 { buildSection }
                        if section == 2 { progressSection }

                        if !status.isEmpty {
                            Text(status)
                                .appFont(.footnote)
                                .foregroundColor(.orange)
                                .padding()
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Theme.card)
                                .cornerRadius(12)
                        }

                        localPersonalSection
                    }
                    .padding()
                }
            }
            .navigationTitle("Personal raiz")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showConfig = true
                    } label: {
                        Label("Configurar IA", systemImage: "gearshape.fill")
                    }
                }
            }
            .sheet(isPresented: $showConfig) {
                AIConfigView(settings: settings)
            }
            .fullScreenCover(item: $startingProposal) { workout in
                SessionView(workout: workout)
            }
            .sheet(item: $selectedExercise) { selection in
                ExerciseImageDetailView(selection: selection)
            }
            .sheet(isPresented: $showVoiceHelp) {
                VoiceCommandsHelpView()
            }
            .onAppear {
                listener.onFinishedSpeaking = { text in
                    send(text: text, speakReply: true)
                }
                listener.silenceInterval = settings.silenceSeconds
                listener.onError = { message in
                    continuousVoice = false
                    status = message
                }
            }
        }
    }

    // MARK: Cabeçalho / estado da IA

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Fala, monstro! Personal raiz na área: técnica primeiro, carga é consequência. Nada de ego, nada de treinar com dor.")
                .foregroundColor(.white)
            if settings.hasKey {
                Label("IA de verdade ligada (\(settings.provider.name))", systemImage: "bolt.fill")
                    .appFont(.subheadline, weight: .bold)
                    .foregroundColor(Theme.green)
            } else {
                Label("IA de verdade desligada: falta colar sua chave grátis.", systemImage: "bolt.slash.fill")
                    .appFont(.subheadline, weight: .bold)
                    .foregroundColor(.orange)
                Button {
                    showConfig = true
                } label: {
                    Text("Configurar IA grátis")
                        .appFont(.headline)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Theme.accent)
                        .cornerRadius(12)
                }
                Text("Sem chave, o personal local aqui embaixo continua funcionando (voz, descanso e progressão).")
                    .appFont(.footnote)
                    .foregroundColor(.white.opacity(0.7))
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.grena.opacity(0.55))
        .cornerRadius(16)
    }

    // MARK: Conversar (texto + voz contínua)

    private var chatSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            if chat.isEmpty {
                Text("Pergunta ou manda mudar o treino: \"tô travado no supino\", \"troca agachamento por leg press\", \"sobe o supino pra 40kg\", \"cria um treino de costas\". Ele propõe e só aplica se você confirmar.")
                    .appFont(.subheadline)
                    .foregroundColor(.white.opacity(0.75))
            }
            ForEach(Array(chat.enumerated()), id: \.offset) { _, message in
                HStack {
                    if message.role == "user" { Spacer() }
                    Text(message.content)
                        .foregroundColor(.white)
                        .padding(12)
                        .background(message.role == "user" ? Theme.accent : Theme.card)
                        .cornerRadius(14)
                    if message.role != "user" { Spacer() }
                }
            }
            if busy {
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Personal pensando... segura aí, monstro.")
                        .foregroundColor(.white.opacity(0.8))
                }
            }
            if let pending = pendingChange {
                pendingChangeCard(pending)
            }
            if listener.isListening {
                Text(listener.transcript.isEmpty ? "Ouvindo... fala aí, monstro." : listener.transcript)
                    .foregroundColor(Theme.green)
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.card)
                    .cornerRadius(12)
            }

            Button {
                toggleVoiceConversation()
            } label: {
                Label(continuousVoice ? "Parar conversa por voz" : "Conversar por voz (mãos livres)",
                      systemImage: continuousVoice ? "stop.circle.fill" : "mic.circle.fill")
                    .appFont(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(continuousVoice ? Color.red : Theme.grena)
                    .cornerRadius(14)
            }
            Text("Toca uma vez, fala e para de falar: ele responde falando sozinho e volta a ouvir. Toca de novo pra encerrar. Sem clicar durante o treino. Comandos locais funcionam sem IA: \"começa o treino de peito\", \"toca minha playlist Treino\", \"pausa a música\".")
                .appFont(.footnote)
                .foregroundColor(.white.opacity(0.65))
            Button {
                showVoiceHelp = true
            } label: {
                Label("Ver comandos de voz", systemImage: "mic.fill")
                    .appFont(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Theme.card)
                    .cornerRadius(12)
            }

            HStack(spacing: 10) {
                TextField("Escreve pro personal...", text: $input)
                    .textFieldStyle(.roundedBorder)
                Button {
                    let text = input
                    input = ""
                    send(text: text, speakReply: false)
                } label: {
                    Image(systemName: "paperplane.fill").appFont(.title2)
                }
                .disabled(busy || input.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func toggleVoiceConversation() {
        if continuousVoice {
            continuousVoice = false
            listener.stop()
            voice.stop()
            status = ""
            return
        }
        continuousVoice = true
        status = ""
        listener.start()
    }

    // Confirmação de mudança pendente ("aplica" / "não"), por voz ou texto.
    private func handleConfirmationIfNeeded(_ text: String, speakReply: Bool) -> Bool {
        guard let pending = pendingChange else { return false }
        let n = text.folding(options: [.diacriticInsensitive, .caseInsensitive],
                             locale: Locale(identifier: "pt-BR")).lowercased()
        let yesWords = ["aplica", "aplicar", "pode aplicar", "confirma", "confirmado",
                        "isso ai", "manda ver", "fechado"]
        let noWords = ["nao aplica", "nao", "cancela", "deixa pra la", "esquece", "para ai", "para com isso"]
        // Negação primeiro: "não aplica" contém "aplica", mas é não.
        let isNo = noWords.contains { n.contains($0) }
        let stripped = n.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        let isYes = !isNo && (yesWords.contains { n.contains($0) } || stripped == "sim")
        guard isYes || isNo else { return false }

        chat.append(AIMessage(role: "user", content: text))
        pendingChange = nil
        let reply: String
        if isYes {
            WorkoutChangeEngine.apply(pending, to: store)
            reply = "Aplicado, monstro! " + pending.summary.joined(separator: " ")
                + " Confere lá na aba Treinos."
        } else {
            reply = "Beleza, não mexi em nada. Treino segue como estava, guerreiro."
        }
        chat.append(AIMessage(role: "assistant", content: reply))
        if speakReply {
            voice.speak(reply) {
                if continuousVoice { listener.start() }
            }
        }
        return true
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
                    _ = handleConfirmationIfNeeded("aplica", speakReply: continuousVoice)
                } label: {
                    Text("Aplicar")
                        .appFont(.headline).foregroundColor(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Theme.green.opacity(0.75)).cornerRadius(12)
                }
                Button {
                    _ = handleConfirmationIfNeeded("não", speakReply: continuousVoice)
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
        .background(Theme.card)
        .cornerRadius(16)
    }

    private func send(text raw: String, speakReply: Bool) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        if handleConfirmationIfNeeded(text, speakReply: speakReply) { return }
        if let command = VoiceCommandParser.parse(text, inSession: false),
           handleLocalCommand(command, speakReply: speakReply) {
            return
        }
        guard settings.hasKey else {
            status = AIError.noKey.errorDescription ?? ""
            continuousVoice = false
            return
        }
        status = ""
        busy = true
        listener.silenceInterval = settings.silenceSeconds
        let history = chat
        chat.append(AIMessage(role: "user", content: text))
        chat.append(AIMessage(role: "assistant", content: ""))
        let assistantIndex = chat.count - 1
        let messages = PersonalAI.messages(store: store, history: history,
                                           userText: text, allowActions: true)
        let currentSettings = settings
        let currentStore = store
        // Voz: resposta curta e falada frase a frase conforme o
        // streaming chega — sem esperar a resposta inteira.
        let maxTokens = speakReply ? 220 : 400
        Task {
            var rawReply = ""
            var spokenBuffer = ""
            var spokeSomething = false
            do {
                let reply = try await AIClient.chatStream(
                    settings: currentSettings, messages: messages,
                    maxTokens: maxTokens, temperature: 0.6
                ) { piece in
                    rawReply += piece
                    let display = WorkoutActionParser.displayText(from: rawReply)
                    DispatchQueue.main.async {
                        if chat.indices.contains(assistantIndex) {
                            chat[assistantIndex].content = display
                        }
                    }
                    if speakReply {
                        spokenBuffer += piece
                        // Não fala o bloco de ações.
                        if let cut = spokenBuffer.range(of: "<acoes>") {
                            spokenBuffer = String(spokenBuffer[..<cut.lowerBound])
                        }
                        let sentences = SentenceSplitter.extract(from: &spokenBuffer)
                        for sentence in sentences {
                            spokeSomething = true
                            DispatchQueue.main.async {
                                voice.speakQueued(sentence)
                            }
                        }
                    }
                }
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
                // Fala o resto que ainda não foi falado.
                if speakReply {
                    var rest = spokenBuffer
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if pending != nil && !spokeSomething {
                        rest = finalText
                    } else if pending != nil && !rest.lowercased().contains("aplica")
                        && !finalText.lowercased().contains("aplica aí, monstro? fala") {
                        rest += " Aplico aí, monstro? Fala aplica ou não."
                    }
                    if !rest.isEmpty {
                        spokeSomething = true
                        let toSpeak = rest
                        await MainActor.run { voice.speakQueued(toSpeak) }
                    }
                }
                await MainActor.run {
                    busy = false
                    if chat.indices.contains(assistantIndex) {
                        chat[assistantIndex].content = finalText
                    }
                    pendingChange = pending
                    if speakReply {
                        if spokeSomething {
                            voice.speakQueued("", onAllFinished: {
                                if continuousVoice { listener.start() }
                            })
                        } else if continuousVoice {
                            listener.start()
                        }
                    }
                }
            } catch {
                await MainActor.run {
                    busy = false
                    continuousVoice = false
                    if chat.indices.contains(assistantIndex),
                       chat[assistantIndex].content.isEmpty {
                        chat.remove(at: assistantIndex)
                    }
                    status = (error as? LocalizedError)?.errorDescription
                        ?? "Deu erro chamando a IA. Tenta de novo."
                }
            }
        }
    }


    // Comandos locais fora da sessão: instantâneos, sem IA/cota.
    private func handleLocalCommand(_ command: VoiceCommand,
                                    speakReply: Bool) -> Bool {
        func reply(_ text: String) {
            chat.append(AIMessage(role: "assistant", content: text))
            status = text
            if speakReply {
                voice.speak(text) {
                    if continuousVoice { listener.start() }
                }
            }
        }
        chat.append(AIMessage(role: "user", content: commandEcho(command)))
        switch command {
        case .startWorkout(let query):
            let q = query.folding(options: [.diacriticInsensitive, .caseInsensitive],
                                  locale: Locale(identifier: "pt-BR")).lowercased()
            let match = store.workouts.first {
                $0.name.folding(options: [.diacriticInsensitive, .caseInsensitive],
                                locale: Locale(identifier: "pt-BR"))
                    .lowercased().contains(q)
            } ?? store.workouts.first { workout in
                let workoutName = workout.name
                    .folding(options: [.diacriticInsensitive, .caseInsensitive],
                             locale: Locale(identifier: "pt-BR"))
                    .lowercased()
                return q.split(separator: " ").contains { word in
                    workoutName.contains(word)
                }
            }
            if let match = match {
                reply("Bora, Lucas! Começando \(match.name.lowercased()). Personal ao vivo do teu lado.")
                continuousVoice = false
                listener.stop()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                    startingProposal = match
                }
            } else {
                let names = store.workouts.map { $0.name }.joined(separator: ", ")
                reply("Não achei esse treino, Lucas. Você tem: \(names). Fala o nome de um deles.")
            }
            return true
        case .playPlaylist(let query):
            music.refreshAuthorization()
            let wanted = (query ?? "treino")
                .folding(options: [.diacriticInsensitive, .caseInsensitive],
                         locale: Locale(identifier: "pt-BR")).lowercased()
            let match = music.playlists.first {
                $0.name.folding(options: [.diacriticInsensitive, .caseInsensitive],
                                locale: Locale(identifier: "pt-BR"))
                    .lowercased().contains(wanted)
            } ?? music.playlists.first { $0.name == "Treino" }
            if let match = match {
                music.play(playlist: match)
                reply("Tocando a playlist \(match.name), monstro!")
            } else {
                reply("Não achei essa playlist na biblioteca, Lucas. Confere a aba Música.")
            }
            return true
        case .musicPause, .musicResume, .musicNext, .musicPrevious:
            let active = ActiveMusicSource.shared.active
            if active.hasSuffix("-embed") {
                reply("Esse player embutido não aceita comando de fora, Lucas. Pausa no próprio player ou no app oficial.")
            } else if active == "arquivos" {
                switch command {
                case .musicPause: LocalMusicPlayer.shared.pause()
                case .musicResume: LocalMusicPlayer.shared.resume()
                case .musicNext: LocalMusicPlayer.shared.next()
                default: LocalMusicPlayer.shared.previous()
                }
                reply("Feito, monstro!")
            } else {
                switch command {
                case .musicPause: music.pause()
                case .musicResume: music.resume()
                case .musicNext: music.next()
                default: music.previous()
                }
                reply("Feito, monstro!")
            }
            return true
        case .volumeUp:
            music.adjustVolume(by: 0.15); reply("Volume pra cima, Lucas!"); return true
        case .volumeDown:
            music.adjustVolume(by: -0.15); reply("Volume pra baixo, monstro."); return true
        case .moreEncouragement, .lessEncouragement:
            let order: [PersonalIntensity] = [.desligado, .leve, .raiz, .insano]
            let current = order.firstIndex(of: personalSettings.intensity) ?? 2
            let delta = command == .moreEncouragement ? 1 : -1
            let next = min(max(current + delta, 0), order.count - 1)
            personalSettings.intensityId = order[next].id
            reply("Incentivo no modo \(order[next].name), Lucas.")
            return true
        case .mutePersonal:
            personalSettings.intensityId = PersonalIntensity.desligado.id
            reply("Incentivo desligado, Lucas. Comandos continuam valendo.")
            return true
        case .unmutePersonal:
            personalSettings.intensityId = PersonalIntensity.raiz.id
            reply("Personal de volta no modo Raiz, monstro!")
            return true
        case .help:
            showVoiceHelp = true
            reply("Abrindo a lista de comandos, Lucas.")
            return true
        default:
            chat.removeLast()
            return false
        }
    }

    private func commandEcho(_ command: VoiceCommand) -> String {
        switch command {
        case .startWorkout(let q): return "começa o treino de \(q)"
        case .playPlaylist(let q): return "toca minha playlist \(q ?? "Treino")"
        case .musicPause: return "pausa a música"
        case .musicResume: return "continua a música"
        case .musicNext: return "próxima música"
        case .musicPrevious: return "música anterior"
        case .volumeUp: return "aumenta o volume"
        case .volumeDown: return "diminui o volume"
        case .moreEncouragement: return "mais incentivo"
        case .lessEncouragement: return "menos incentivo"
        case .mutePersonal: return "silencia"
        case .unmutePersonal: return "volta a falar"
        case .help: return "comandos de voz"
        default: return "comando de voz"
        }
    }

    // MARK: Montar treino com IA

    private var buildSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            formPicker("Objetivo", selection: $goal,
                       options: ["Hipertrofia", "Força", "Emagrecimento com musculação", "Condicionamento"])
            formPicker("Foco", selection: $focus,
                       options: ["Peito e tríceps", "Costas e bíceps", "Pernas", "Ombros e braços", "Corpo todo", "Superiores", "Inferiores"])
            formPicker("Nível", selection: $level,
                       options: ["Iniciante", "Intermediário", "Avançado"])
            formPicker("Tempo disponível", selection: $minutes,
                       options: ["30", "45", "60", "90"])
            formPicker("Equipamento", selection: $equipment,
                       options: ["Academia completa", "Só halteres", "Casa sem equipamento", "Máquinas e polias"])
            VStack(alignment: .leading, spacing: 6) {
                Text("Limitações / dores (opcional)").foregroundColor(.white.opacity(0.8)).appFont(.subheadline)
                TextField("Ex.: joelho incomoda no agachamento livre", text: $limitations)
                    .textFieldStyle(.roundedBorder)
            }

            Button {
                generateWorkout()
            } label: {
                Label(busy ? "Montando..." : "Montar treino com IA", systemImage: "wand.and.stars")
                    .appFont(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Theme.accent)
                    .cornerRadius(14)
            }
            .disabled(busy)

            if let proposal = proposal {
                proposalCard(proposal)
            }
        }
    }

    private func formPicker(_ title: String, selection: Binding<String>, options: [String]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).foregroundColor(.white.opacity(0.8)).appFont(.subheadline)
            Picker(title, selection: selection) {
                ForEach(options, id: \.self) { option in
                    Text(title == "Tempo disponível" ? "\(option) min" : option).tag(option)
                }
            }
            .pickerStyle(.menu)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card)
            .cornerRadius(12)
        }
    }

    private func generateWorkout() {
        guard settings.hasKey else {
            status = AIError.noKey.errorDescription ?? ""
            showConfig = true
            return
        }
        status = ""
        busy = true
        proposal = nil
        proposalSaved = false
        let prompt = """
        Monte UM treino de musculação pro Lucas. Objetivo: \(goal). Foco: \(focus). Nível: \(level). Tempo: \(minutes) minutos. Equipamento: \(equipment). Limitações: \(limitations.isEmpty ? "nenhuma relatada" : limitations).
        Responda SOMENTE com JSON válido, sem markdown, neste formato exato:
        {"name":"nome do treino","exercises":[{"name":"exercício","sets":4,"repMin":8,"repMax":12,"weight":0,"restSeconds":90,"tip":"ordem curta do personal"}]}
        Regras: 4 a 7 exercícios que caibam no tempo; weight só se a carga constar no contexto real, senão 0 (nunca invente carga); respeite as limitações; tip curta em linguagem de academia, sem humilhação e sem mandar treinar com dor.
        """
        let messages = PersonalAI.messages(store: store, history: [], userText: prompt)
        let currentSettings = settings
        Task {
            do {
                let reply = try await AIClient.chat(settings: currentSettings, messages: messages, maxTokens: 900)
                await MainActor.run {
                    busy = false
                    if let parsed = ProposalParser.parse(reply) {
                        proposal = parsed
                    } else {
                        status = "A IA respondeu fora do formato e não consegui montar a proposta. Toca em montar de novo, monstro."
                    }
                }
            } catch {
                await MainActor.run {
                    busy = false
                    status = (error as? LocalizedError)?.errorDescription ?? "Deu erro chamando a IA. Tenta de novo."
                }
            }
        }
    }

    private func proposalCard(_ proposal: WorkoutProposal) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Proposta: \(proposal.workout.name)")
                .appFont(.title3, weight: .bold).foregroundColor(.white)
            ForEach(proposal.workout.exercises) { ex in
                Button {
                    selectedExercise = ExerciseSelection(
                        name: ex.name,
                        detail: "\(ex.sets) séries de \(ex.repMin)-\(ex.repMax) reps · descanso \(ex.restSeconds)s"
                            + (ex.weight > 0 ? " · \(formatKg(ex.weight))" : ""))
                } label: {
                    HStack(spacing: 10) {
                        ExerciseThumb(exerciseName: ex.name)
                        Text(ex.name).foregroundColor(.white.opacity(0.92))
                        Spacer()
                        Text("\(ex.sets)x\(ex.repMin)-\(ex.repMax) · \(ex.restSeconds)s")
                            .foregroundColor(.white.opacity(0.6))
                        if ex.weight > 0 {
                            Text(formatKg(ex.weight)).foregroundColor(Theme.green)
                        }
                    }
                    .appFont(.subheadline)
                }
                .buttonStyle(.plain)
            }
            ForEach(proposal.tips, id: \.self) { tip in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "flame.fill").foregroundColor(.orange)
                    Text(tip).foregroundColor(.white.opacity(0.85)).appFont(.footnote)
                }
            }
            if proposalSaved {
                Label("Salvo nos seus treinos, monstro.", systemImage: "checkmark.circle.fill")
                    .foregroundColor(Theme.green)
                Button {
                    startingProposal = proposal.workout
                } label: {
                    Text("Começar agora")
                        .appFont(.headline).foregroundColor(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Theme.grena).cornerRadius(12)
                }
            } else {
                HStack(spacing: 10) {
                    Button {
                        store.addWorkout(proposal.workout)
                        proposalSaved = true
                    } label: {
                        Text("Salvar nos treinos")
                            .appFont(.headline).foregroundColor(.white)
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                            .background(Theme.green.opacity(0.75)).cornerRadius(12)
                    }
                    Button {
                        self.proposal = nil
                    } label: {
                        Text("Descartar")
                            .appFont(.headline).foregroundColor(.white)
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                            .background(Color.red.opacity(0.7)).cornerRadius(12)
                    }
                }
                Text("Nada é salvo sem sua aprovação.")
                    .appFont(.footnote).foregroundColor(.white.opacity(0.6))
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card)
        .cornerRadius(16)
    }

    // MARK: Progresso com IA

    private var progressSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                analyzeProgress()
            } label: {
                Label(busy ? "Analisando..." : "Analisar meu progresso com IA", systemImage: "chart.line.uptrend.xyaxis")
                    .appFont(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Theme.accent)
                    .cornerRadius(14)
            }
            .disabled(busy)

            if !progressText.isEmpty {
                Text(progressText)
                    .foregroundColor(.white.opacity(0.94))
                    .padding()
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.card)
                    .cornerRadius(16)
                Button {
                    voice.speak(progressText)
                } label: {
                    Label("Ouvir análise", systemImage: "speaker.wave.3.fill")
                }
            }
        }
    }

    private func analyzeProgress() {
        if store.sessions.isEmpty {
            progressText = "Zero treino concluído no histórico, Lucas. Sem anotar carga eu não faço milagre, monstro. Fecha o primeiro treino registrando séries, reps e peso que eu analiso sua evolução de verdade — nada de inventar número."
            return
        }
        guard settings.hasKey else {
            status = AIError.noKey.errorDescription ?? ""
            showConfig = true
            return
        }
        status = ""
        busy = true
        let prompt = """
        Analise o progresso do Lucas usando SOMENTE o histórico real do contexto. Estruture curto, em linguagem de personal raiz, nestes blocos: Panorama / O que tá indo bem / Pontos de atenção / Próximos passos / Ajustes de carga por exercício. Se algum dado faltar, diga que falta em vez de inventar. Máximo de 220 palavras.
        """
        let messages = PersonalAI.messages(store: store, history: [], userText: prompt)
        let currentSettings = settings
        progressText = ""
        Task {
            var streamed = ""
            do {
                let reply = try await AIClient.chatStream(
                    settings: currentSettings, messages: messages,
                    maxTokens: 700, temperature: 0.6
                ) { piece in
                    streamed += piece
                    let snapshot = streamed
                    DispatchQueue.main.async { progressText = snapshot }
                }
                await MainActor.run {
                    busy = false
                    progressText = reply
                }
            } catch {
                await MainActor.run {
                    busy = false
                    status = (error as? LocalizedError)?.errorDescription ?? "Deu erro chamando a IA. Tenta de novo."
                }
            }
        }
    }

    // MARK: Personal local (reserva, sem chave)

    private var localPersonalSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Personal local (sem internet)")
                .appFont(.title3, weight: .bold).foregroundColor(.white)
            Button {
                voice.speak("Fala, Lucas! Personal raiz na área. Sem mimimi e sem desculpa: bora esmagar esse treino, monstro!")
            } label: {
                Label("Testar a voz do personal", systemImage: "speaker.wave.3.fill")
                    .appFont(.headline)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Theme.card)
                    .cornerRadius(14)
            }
            ForEach(store.progressionTips(), id: \.self) { tip in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "flame.fill").foregroundColor(.orange)
                    Text(tip).foregroundColor(.white.opacity(0.92))
                    Spacer()
                }
                .padding()
                .background(Theme.card)
                .cornerRadius(14)
            }
            Text("Regra da casa: bateu o topo das repetições em todas as séries, a carga sobe sozinha no próximo treino.")
                .appFont(.footnote)
                .foregroundColor(.white.opacity(0.65))
        }
    }
}

// MARK: - Configuração da IA

struct AIConfigView: View {
    @ObservedObject var settings: AISettings
    @Environment(\.dismiss) var dismiss
    @State private var keyInput: String = ""
    @State private var status: String = ""
    @State private var testing: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Provedor") {
                    Picker("Provedor", selection: $settings.providerId) {
                        ForEach(AIProviders.all) { provider in
                            Text(provider.name).tag(provider.id)
                        }
                    }
                    Text(settings.provider.freeNote)
                        .appFont(.footnote)
                        .foregroundColor(.secondary)
                    if !settings.provider.keyURL.isEmpty,
                       let url = URL(string: settings.provider.keyURL) {
                        Link("Pegar chave grátis: \(settings.provider.keyURL)", destination: url)
                    }
                }

                if settings.providerId == "gemini" {
                    Section("Como pegar a chave grátis (Gemini)") {
                        Text("1. Abre aistudio.google.com/apikey e entra com sua conta Google.\n2. Toca em \"Create API key\" (criar chave).\n3. Copia a chave e cola aqui embaixo. Sem cartão, sem pagar nada.")
                            .appFont(.subheadline)
                    }
                }

                Section("Chave de API (fica só neste aparelho)") {
                    if settings.hasKey {
                        Label("Chave salva no Keychain deste aparelho", systemImage: "lock.fill")
                            .foregroundColor(.green)
                    }
                    SecureField(settings.hasKey ? "Colar nova chave pra trocar" : "Cola sua chave aqui", text: $keyInput)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                    Button("Salvar chave") {
                        settings.saveKey(keyInput)
                        keyInput = ""
                        status = settings.hasKey ? "Chave salva, monstro. Agora testa a conexão." : "Cola a chave primeiro."
                    }
                    .disabled(keyInput.trimmingCharacters(in: .whitespaces).isEmpty)
                    if settings.hasKey {
                        Button(role: .destructive) {
                            settings.deleteKey()
                            status = "Chave apagada deste aparelho. O personal local continua funcionando."
                        } label: {
                            Text("Apagar chave")
                        }
                    }
                }

                Section("Modelo") {
                    TextField("Modelo (vazio = padrão \(settings.provider.defaultModel.isEmpty ? "—" : settings.provider.defaultModel))",
                              text: $settings.modelOverride)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                    if settings.providerId == "custom" {
                        TextField("Base URL (https://.../v1)", text: $settings.customBaseURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled(true)
                            .keyboardType(.URL)
                    } else {
                        Text("Base URL: \(settings.provider.baseURL)")
                            .appFont(.footnote)
                            .foregroundColor(.secondary)
                    }
                }

                Section {
                    Button {
                        testConnection()
                    } label: {
                        Label(testing ? "Testando..." : "Testar conexão", systemImage: "bolt.fill")
                    }
                    .disabled(testing || !settings.hasKey)
                    if !status.isEmpty {
                        Text(status).appFont(.subheadline)
                    }
                }

                Section("Velocidade da conversa por voz") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Silêncio pra encerrar sua fala: \(String(format: "%.1f", settings.silenceSeconds).replacingOccurrences(of: ".", with: ","))s")
                        Slider(value: $settings.silenceSeconds, in: 0.6...2.0, step: 0.1)
                        Text("Menor responde mais rápido; maior dá mais tempo pra pensar no meio da frase. Padrão: 1,0s. A resposta já começa a ser falada na primeira frase (streaming), igual ao app do Gemini.")
                            .appFont(.footnote)
                            .foregroundColor(.secondary)
                    }
                }

                Section("Privacidade") {
                    Text("Ao usar a IA, seus treinos e histórico são enviados pro provedor que você escolheu, pra ele responder. A chave fica guardada só no Keychain deste aparelho e nunca vai pro código nem pro GitHub. No tier gratuito do Gemini, o Google pode usar o conteúdo enviado pra melhorar os produtos — não manda dado sensível na conversa.")
                        .appFont(.footnote)
                        .foregroundColor(.secondary)
                }
            }
            .navigationTitle("Configurar IA")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Pronto") { dismiss() }
                }
            }
            .onAppear { settings.refreshKeyState() }
        }
    }

    private func testConnection() {
        testing = true
        status = ""
        let currentSettings = settings
        Task {
            do {
                let reply = try await AIClient.chat(
                    settings: currentSettings,
                    messages: [AIMessage(role: "user", content: "Responda só: ok")],
                    maxTokens: 20)
                await MainActor.run {
                    testing = false
                    status = "Conexão funcionando, monstro! A IA respondeu: \(reply.prefix(60))"
                }
            } catch {
                await MainActor.run {
                    testing = false
                    status = (error as? LocalizedError)?.errorDescription ?? "Falhou o teste. Confere a chave e a internet."
                }
            }
        }
    }
}
