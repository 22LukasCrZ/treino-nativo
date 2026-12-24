import SwiftUI

// Aba Personal: IA de verdade (chave do próprio Lucas, grátis) +
// personal local como reserva sem chave.
struct PersonalAIView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var voice: VoiceManager
    @StateObject private var settings = AISettings()
    @StateObject private var listener = ContinuousListener()

    @State private var section: Int = 0 // 0 conversar, 1 montar, 2 progresso
    @State private var chat: [AIMessage] = []
    @State private var input: String = ""
    @State private var busy: Bool = false
    @State private var status: String = ""
    @State private var continuousVoice: Bool = false
    @State private var showConfig: Bool = false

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
                                .font(.footnote)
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
            .onAppear {
                listener.onFinishedSpeaking = { text in
                    send(text: text, speakReply: true)
                }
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
                    .font(.subheadline.bold())
                    .foregroundColor(Theme.green)
            } else {
                Label("IA de verdade desligada: falta colar sua chave grátis.", systemImage: "bolt.slash.fill")
                    .font(.subheadline.bold())
                    .foregroundColor(.orange)
                Button {
                    showConfig = true
                } label: {
                    Text("Configurar IA grátis")
                        .font(.headline)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Theme.accent)
                        .cornerRadius(12)
                }
                Text("Sem chave, o personal local aqui embaixo continua funcionando (voz, descanso e progressão).")
                    .font(.footnote)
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
                Text("Pergunta qualquer coisa do treino: \"tô travado no supino\", \"o que faço hoje?\", \"posso trocar agachamento por leg press?\"")
                    .font(.subheadline)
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
                    .font(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(continuousVoice ? Color.red : Theme.grena)
                    .cornerRadius(14)
            }
            Text("Toca uma vez, fala e para de falar: ele responde falando sozinho e volta a ouvir. Toca de novo pra encerrar. Sem clicar durante o treino.")
                .font(.footnote)
                .foregroundColor(.white.opacity(0.65))

            HStack(spacing: 10) {
                TextField("Escreve pro personal...", text: $input)
                    .textFieldStyle(.roundedBorder)
                Button {
                    let text = input
                    input = ""
                    send(text: text, speakReply: false)
                } label: {
                    Image(systemName: "paperplane.fill").font(.title2)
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
        guard settings.hasKey else {
            status = AIError.noKey.errorDescription ?? ""
            showConfig = true
            return
        }
        continuousVoice = true
        status = ""
        listener.start()
    }

    private func send(text raw: String, speakReply: Bool) {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !busy else { return }
        guard settings.hasKey else {
            status = AIError.noKey.errorDescription ?? ""
            continuousVoice = false
            return
        }
        status = ""
        busy = true
        let history = chat
        chat.append(AIMessage(role: "user", content: text))
        let messages = PersonalAI.messages(store: store, history: history, userText: text)
        let currentSettings = settings
        Task {
            do {
                let reply = try await AIClient.chat(settings: currentSettings, messages: messages, maxTokens: 500)
                await MainActor.run {
                    busy = false
                    chat.append(AIMessage(role: "assistant", content: reply))
                    if speakReply {
                        voice.speak(reply) {
                            if continuousVoice {
                                listener.start()
                            }
                        }
                    }
                }
            } catch {
                await MainActor.run {
                    busy = false
                    continuousVoice = false
                    status = (error as? LocalizedError)?.errorDescription ?? "Deu erro chamando a IA. Tenta de novo."
                }
            }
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
                Text("Limitações / dores (opcional)").foregroundColor(.white.opacity(0.8)).font(.subheadline)
                TextField("Ex.: joelho incomoda no agachamento livre", text: $limitations)
                    .textFieldStyle(.roundedBorder)
            }

            Button {
                generateWorkout()
            } label: {
                Label(busy ? "Montando..." : "Montar treino com IA", systemImage: "wand.and.stars")
                    .font(.headline)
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
            Text(title).foregroundColor(.white.opacity(0.8)).font(.subheadline)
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
                let reply = try await AIClient.chat(settings: currentSettings, messages: messages, maxTokens: 1200)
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
                .font(.title3.bold()).foregroundColor(.white)
            ForEach(proposal.workout.exercises) { ex in
                HStack {
                    Text(ex.name).foregroundColor(.white.opacity(0.92))
                    Spacer()
                    Text("\(ex.sets)x\(ex.repMin)-\(ex.repMax) · \(ex.restSeconds)s")
                        .foregroundColor(.white.opacity(0.6))
                    if ex.weight > 0 {
                        Text(formatKg(ex.weight)).foregroundColor(Theme.green)
                    }
                }
                .font(.subheadline)
            }
            ForEach(proposal.tips, id: \.self) { tip in
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "flame.fill").foregroundColor(.orange)
                    Text(tip).foregroundColor(.white.opacity(0.85)).font(.footnote)
                }
            }
            if proposalSaved {
                Label("Salvo nos seus treinos, monstro.", systemImage: "checkmark.circle.fill")
                    .foregroundColor(Theme.green)
                Button {
                    startingProposal = proposal.workout
                } label: {
                    Text("Começar agora")
                        .font(.headline).foregroundColor(.white)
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
                            .font(.headline).foregroundColor(.white)
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                            .background(Theme.green.opacity(0.75)).cornerRadius(12)
                    }
                    Button {
                        self.proposal = nil
                    } label: {
                        Text("Descartar")
                            .font(.headline).foregroundColor(.white)
                            .frame(maxWidth: .infinity).padding(.vertical, 12)
                            .background(Color.red.opacity(0.7)).cornerRadius(12)
                    }
                }
                Text("Nada é salvo sem sua aprovação.")
                    .font(.footnote).foregroundColor(.white.opacity(0.6))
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
                    .font(.headline)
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
        Task {
            do {
                let reply = try await AIClient.chat(settings: currentSettings, messages: messages, maxTokens: 900)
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
                .font(.title3.bold()).foregroundColor(.white)
            Button {
                voice.speak("Fala, Lucas! Personal raiz na área. Sem mimimi e sem desculpa: bora esmagar esse treino, monstro!")
            } label: {
                Label("Testar a voz do personal", systemImage: "speaker.wave.3.fill")
                    .font(.headline)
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
                .font(.footnote)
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
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    if !settings.provider.keyURL.isEmpty,
                       let url = URL(string: settings.provider.keyURL) {
                        Link("Pegar chave grátis: \(settings.provider.keyURL)", destination: url)
                    }
                }

                if settings.providerId == "gemini" {
                    Section("Como pegar a chave grátis (Gemini)") {
                        Text("1. Abre aistudio.google.com/apikey e entra com sua conta Google.\n2. Toca em \"Create API key\" (criar chave).\n3. Copia a chave e cola aqui embaixo. Sem cartão, sem pagar nada.")
                            .font(.subheadline)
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
                            .font(.footnote)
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
                        Text(status).font(.subheadline)
                    }
                }

                Section("Privacidade") {
                    Text("Ao usar a IA, seus treinos e histórico são enviados pro provedor que você escolheu, pra ele responder. A chave fica guardada só no Keychain deste aparelho e nunca vai pro código nem pro GitHub. No tier gratuito do Gemini, o Google pode usar o conteúdo enviado pra melhorar os produtos — não manda dado sensível na conversa.")
                        .font(.footnote)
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
