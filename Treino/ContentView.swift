import SwiftUI

struct ContentView: View {
    @EnvironmentObject var sync: SyncEngine
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView {
            WorkoutsView()
                .tabItem { Label("Treinos", systemImage: "dumbbell.fill") }
            MusicHubView()
                .tabItem { Label("Música", systemImage: "music.note.list") }
            HistoryView()
                .tabItem { Label("Histórico", systemImage: "chart.bar.fill") }
            PersonalAIView()
                .tabItem { Label("Personal IA", systemImage: "flame.fill") }
            AppearanceView()
                .tabItem { Label("Aparência", systemImage: "textformat") }
        }
        .tint(Theme.accent)
        .onAppear { sync.appBecameActive() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { sync.appBecameActive() }
        }
    }
}

// MARK: - Treinos

struct WorkoutsView: View {
    @EnvironmentObject var store: Store
    @State private var editing: Workout?
    @State private var starting: Workout?
    @State private var showNew = false
    @State private var selectedExercise: ExerciseSelection?

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 14) {
                        CoverBannerView()
                        ForEach(store.workouts) { workout in
                            workoutCard(workout)
                        }
                        Button {
                            showNew = true
                        } label: {
                            Label("Novo treino", systemImage: "plus.circle.fill")
                                .appFont(.headline)
                                .frame(maxWidth: .infinity)
                                .padding()
                                .background(Theme.card)
                                .cornerRadius(16)
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle("Treino com música")
            .sheet(item: $editing) { workout in
                WorkoutEditorView(workout: workout)
            }
            .sheet(isPresented: $showNew) {
                WorkoutEditorView(workout: Workout(name: "Novo treino", exercises: [
                    ExerciseTemplate(name: "Exercício", sets: 3, repMin: 8, repMax: 12, weight: 0, restSeconds: 60)
                ]))
            }
            .fullScreenCover(item: $starting) { workout in
                SessionView(workout: workout)
            }
            .sheet(item: $selectedExercise) { selection in
                ExerciseImageDetailView(selection: selection)
            }
        }
    }

    private func workoutCard(_ workout: Workout) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(workout.name)
                    .appFont(.title3, weight: .bold)
                    .foregroundColor(.white)
                Spacer()
                Button {
                    editing = workout
                } label: {
                    Image(systemName: "pencil.circle.fill").appFont(.title2)
                }
                Button(role: .destructive) {
                    store.deleteWorkout(workout)
                } label: {
                    Image(systemName: "trash.circle.fill").appFont(.title2).foregroundColor(.red)
                }
            }
            ForEach(workout.exercises) { ex in
                Button {
                    selectedExercise = ExerciseSelection(
                        name: ex.name,
                        detail: "\(ex.sets) séries de \(ex.repMin)-\(ex.repMax) reps · descanso \(ex.restSeconds)s"
                            + (ex.weight > 0 ? " · \(formatKg(ex.weight))" : ""))
                } label: {
                    HStack(spacing: 10) {
                        ExerciseThumb(exerciseName: ex.name)
                        Text(ex.name).foregroundColor(.white.opacity(0.9))
                        Spacer()
                        Text("\(ex.sets)x\(ex.repMin)-\(ex.repMax)")
                            .foregroundColor(.white.opacity(0.6))
                        if ex.weight > 0 {
                            Text(formatKg(ex.weight)).foregroundColor(Theme.green)
                        }
                    }
                    .appFont(.subheadline)
                }
                .buttonStyle(.plain)
            }
            Button {
                starting = workout
            } label: {
                Text("Começar treino")
                    .appFont(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Theme.grena)
                    .cornerRadius(12)
            }
        }
        .padding()
        .background(Theme.card)
        .cornerRadius(18)
    }
}

// MARK: - Editor de treino

struct WorkoutEditorView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @State var workout: Workout

    var body: some View {
        NavigationStack {
            Form {
                Section("Nome do treino") {
                    TextField("Nome", text: $workout.name)
                }
                ForEach(workout.exercises.indices, id: \.self) { i in
                    Section("Exercício \(i + 1)") {
                        TextField("Nome do exercício", text: $workout.exercises[i].name)
                        Stepper("Séries: \(workout.exercises[i].sets)",
                                value: $workout.exercises[i].sets, in: 1...10)
                        Stepper("Reps mínimas: \(workout.exercises[i].repMin)",
                                value: $workout.exercises[i].repMin, in: 1...50)
                        Stepper("Reps máximas: \(workout.exercises[i].repMax)",
                                value: $workout.exercises[i].repMax, in: 1...50)
                        HStack {
                            Text("Carga (kg)")
                            Spacer()
                            TextField("0", value: $workout.exercises[i].weight, format: .number)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(width: 90)
                        }
                        Stepper("Descanso: \(workout.exercises[i].restSeconds)s",
                                value: $workout.exercises[i].restSeconds, in: 15...300, step: 15)
                        Button(role: .destructive) {
                            workout.exercises.remove(at: i)
                        } label: {
                            Text("Remover exercício")
                        }
                    }
                }
                Button {
                    workout.exercises.append(
                        ExerciseTemplate(name: "Novo exercício", sets: 3, repMin: 8, repMax: 12, weight: 0, restSeconds: 60))
                } label: {
                    Label("Adicionar exercício", systemImage: "plus")
                }
            }
            .navigationTitle("Editar treino")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Salvar") {
                        store.updateWorkout(workout)
                        dismiss()
                    }
                }
            }
        }
    }
}

// MARK: - Música

struct MusicView: View {
    @EnvironmentObject var music: MusicManager

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 16) {
                        nowPlayingCard
                        if !music.authorized {
                            VStack(spacing: 12) {
                                Text("Pra tocar suas músicas salvas, libera o acesso à biblioteca.")
                                    .foregroundColor(.white)
                                    .multilineTextAlignment(.center)
                                Button("Liberar acesso à biblioteca") {
                                    music.requestAuthorization()
                                }
                                .buttonStyle(.borderedProminent)
                            }
                            .padding()
                            .background(Theme.card)
                            .cornerRadius(18)
                        } else {
                            ForEach(music.playlists) { playlist in
                                playlistRow(playlist)
                            }
                            Button("Atualizar playlists") {
                                music.loadPlaylists()
                            }
                            .foregroundColor(.white.opacity(0.7))
                        }
                        if !music.statusMessage.isEmpty {
                            Text(music.statusMessage)
                                .appFont(.footnote)
                                .foregroundColor(.white.opacity(0.75))
                                .multilineTextAlignment(.center)
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle("Música")
            .onAppear { music.refreshAuthorization() }
        }
    }

    private var nowPlayingCard: some View {
        VStack(spacing: 12) {
            if let artwork = music.artwork {
                Image(uiImage: artwork)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 220)
                    .cornerRadius(16)
            } else {
                Image(systemName: "music.note")
                    .appFont(size: 70)
                    .foregroundColor(.white.opacity(0.5))
                    .padding(.top, 10)
            }
            Text(music.nowTitle.isEmpty ? "Nada tocando" : music.nowTitle)
                .appFont(.headline)
                .foregroundColor(.white)
                .multilineTextAlignment(.center)
            if !music.nowArtist.isEmpty {
                Text(music.nowArtist)
                    .foregroundColor(.white.opacity(0.65))
            }
            HStack(spacing: 34) {
                Button { music.previous() } label: {
                    Image(systemName: "backward.fill").appFont(.title)
                }
                Button { music.togglePlayPause() } label: {
                    Image(systemName: music.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .appFont(size: 56)
                }
                Button { music.next() } label: {
                    Image(systemName: "forward.fill").appFont(.title)
                }
                Button { music.toggleShuffle() } label: {
                    Image(systemName: "shuffle")
                        .appFont(.title2)
                        .foregroundColor(music.shuffleOn ? Theme.green : .white.opacity(0.6))
                }
            }
            .foregroundColor(.white)
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(Theme.card)
        .cornerRadius(18)
    }

    private func playlistRow(_ playlist: PlaylistInfo) -> some View {
        HStack(spacing: 12) {
            Image(systemName: playlist.name == "Treino" ? "flame.fill" : "music.note.list")
                .foregroundColor(playlist.name == "Treino" ? .orange : .white.opacity(0.7))
                .appFont(.title2)
            VStack(alignment: .leading) {
                Text(playlist.name).foregroundColor(.white).appFont(.headline)
                Text("\(playlist.localCount) baixadas de \(playlist.totalCount)")
                    .appFont(.footnote)
                    .foregroundColor(.white.opacity(0.6))
            }
            Spacer()
            Button {
                music.play(playlist: playlist)
            } label: {
                Image(systemName: "play.circle.fill")
                    .appFont(size: 38)
                    .foregroundColor(Theme.green)
            }
        }
        .padding()
        .background(Theme.card)
        .cornerRadius(16)
    }
}

// MARK: - Histórico

struct HistoryView: View {
    @EnvironmentObject var store: Store

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                if store.sessions.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "chart.bar.fill").appFont(.largeTitle).foregroundColor(.white.opacity(0.5))
                        Text("Nenhum treino concluído ainda, Lucas.")
                            .foregroundColor(.white)
                        Text("Fecha o primeiro que o histórico começa aqui.")
                            .foregroundColor(.white.opacity(0.65))
                    }
                    .padding()
                } else {
                    ScrollView {
                        VStack(spacing: 12) {
                            ForEach(store.sessions) { session in
                                sessionCard(session)
                            }
                        }
                        .padding()
                    }
                }
            }
            .navigationTitle("Histórico")
        }
    }

    private func sessionCard(_ session: WorkoutSession) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(session.workoutName).appFont(.headline).foregroundColor(.white)
                Spacer()
                Button(role: .destructive) {
                    store.deleteSession(session)
                } label: {
                    Image(systemName: "trash").foregroundColor(.red.opacity(0.8))
                }
            }
            Text(session.date.formatted(date: .abbreviated, time: .shortened))
                .appFont(.footnote).foregroundColor(.white.opacity(0.6))
            HStack(spacing: 16) {
                Label(formatDuration(session.durationSeconds), systemImage: "clock")
                Label("\(session.totalSets) séries", systemImage: "checkmark.circle")
                Label("\(Int(session.volume)) kg vol.", systemImage: "scalemass")
            }
            .appFont(.subheadline)
            .foregroundColor(.white.opacity(0.85))
            ForEach(session.entries) { entry in
                let done = entry.sets.filter { $0.done }
                if !done.isEmpty {
                    HStack {
                        Text(entry.exerciseName).foregroundColor(.white.opacity(0.9))
                        Spacer()
                        Text(done.map { String($0.reps) }.joined(separator: "/")
                             + " · " + formatKg(done.map { $0.weight }.max() ?? 0))
                            .foregroundColor(.white.opacity(0.6))
                    }
                    .appFont(.footnote)
                }
            }
        }
        .padding()
        .background(Theme.card)
        .cornerRadius(16)
    }
}

// MARK: - Personal

struct PersonalView: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var voice: VoiceManager

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Fala, monstro! Aqui é cobrança de verdade: técnica primeiro, carga é consequência. Nada de ego, nada de treinar com dor.")
                            .foregroundColor(.white)
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.grena.opacity(0.55))
                            .cornerRadius(16)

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

                        Text("Progressão — ordem do personal")
                            .appFont(.title3, weight: .bold)
                            .foregroundColor(.white)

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

                        Text("Regra da casa: bateu o topo das repetições em todas as séries, a carga sobe sozinha no próximo treino. Não bateu, mantém e busca mais uma repetição.")
                            .appFont(.footnote)
                            .foregroundColor(.white.opacity(0.65))
                    }
                    .padding()
                }
            }
            .navigationTitle("Personal raiz")
        }
    }
}
