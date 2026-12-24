import Foundation
import SwiftUI
import AVFoundation
import UniformTypeIdentifiers
import WebKit

// MARK: - Central de fontes de música
// Arquivos próprios (offline, sem anúncio), biblioteca Apple local,
// e players OFICIAIS embutidos de Apple Music / Spotify / YouTube.
// Nada de baixar áudio nem bloquear anúncio de terceiros: isso
// viola os termos deles. Sem anúncio no YouTube só com Premium.

enum MusicLinkKind: String, Codable, CaseIterable, Identifiable {
    case apple
    case spotify
    case youtube

    var id: String { rawValue }
    var name: String {
        switch self {
        case .apple: return "Apple Music"
        case .spotify: return "Spotify"
        case .youtube: return "YouTube"
        }
    }
    var icon: String {
        switch self {
        case .apple: return "applelogo"
        case .spotify: return "music.note"
        case .youtube: return "play.rectangle.fill"
        }
    }
    var note: String {
        switch self {
        case .apple:
            return "Player oficial da Apple. Logado na sua conta com assinatura, toca inteiro; sem assinatura, prévia de 30s. Suas músicas baixadas da biblioteca tocam na seção Apple (local), sem assinatura."
        case .spotify:
            return "Player oficial do Spotify. Inteiro só com Premium e logado; sem Premium, toca prévia. O app não tira anúncio de ninguém."
        case .youtube:
            return "Player oficial do YouTube. Anúncio só some com YouTube Premium na sua conta — o app não bloqueia anúncio nem baixa áudio (isso viola os termos do YouTube). Sem anúncio de verdade: arquivos próprios ou biblioteca Apple local."
        }
    }
}

struct SavedMusicLink: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var kind: MusicLinkKind
    var urlString: String
    var embedURLString: String
}

final class MusicLinksStore: ObservableObject {
    // Instância única: a tela de música e a sincronização
    // enxergam os mesmos links salvos.
    static let shared = MusicLinksStore()

    @Published var links: [SavedMusicLink] = [] {
        didSet { persist() }
    }
    private let key = "music.savedLinks"

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([SavedMusicLink].self, from: data) {
            links = decoded
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(links) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    func add(_ link: SavedMusicLink) {
        links.insert(link, at: 0)
    }

    func remove(_ link: SavedMusicLink) {
        links.removeAll { $0.id == link.id }
    }
}

// Fonte ativa pra comandos de voz saberem o que controlar.
final class ActiveMusicSource: ObservableObject {
    static let shared = ActiveMusicSource()
    // "arquivos", "apple-local", "apple-embed", "spotify", "youtube"
    @Published var active: String = "apple-local"
    private init() {}
}

// MARK: Parser de links (defensivo, mensagens pt-BR)

enum MusicLinkParser {
    struct Parsed {
        var kind: MusicLinkKind
        var canonicalURL: String
        var embedURL: String
        var suggestedName: String
    }

    static func parse(_ raw: String) -> Result<Parsed, NSError> {
        func fail(_ message: String) -> Result<Parsed, NSError> {
            .failure(NSError(domain: "MusicLink", code: 1,
                             userInfo: [NSLocalizedDescriptionKey: message]))
        }
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // Aceita código de incorporação colado: extrai o src.
        if text.contains("<iframe"), let srcRange = text.range(of: "src=\"") {
            let tail = text[srcRange.upperBound...]
            if let end = tail.firstIndex(of: "\"") {
                text = String(tail[..<end])
            }
        }
        if !text.lowercased().hasPrefix("http") {
            text = "https://" + text
        }
        guard let url = URL(string: text),
              let host = url.host?.lowercased() else {
            return fail("Isso não parece um link válido, Lucas. Copia o link de compartilhar da playlist/álbum/música e cola aqui.")
        }
        let path = url.path
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems ?? []
        func queryValue(_ name: String) -> String? {
            query.first(where: { $0.name == name })?.value
        }

        // Apple Music
        if host.contains("music.apple.com") {
            guard path.contains("/playlist/") || path.contains("/album/")
                    || path.contains("/song/") else {
                return fail("Link da Apple Music sem playlist/álbum/música reconhecível. Abre a playlist no app Música, toca em Compartilhar > Copiar Link e cola aqui.")
            }
            var embed = URLComponents()
            embed.scheme = "https"
            embed.host = "embed.music.apple.com"
            embed.path = path
            if let i = queryValue("i") {
                embed.queryItems = [URLQueryItem(name: "i", value: i)]
            }
            let kindName = path.contains("/playlist/") ? "Playlist Apple Music"
                : path.contains("/album/") ? "Álbum Apple Music" : "Música Apple Music"
            return .success(Parsed(kind: .apple, canonicalURL: text,
                                   embedURL: embed.string ?? text,
                                   suggestedName: kindName))
        }

        // Spotify
        if host.contains("open.spotify.com") || host.contains("spotify.link") {
            let parts = path.split(separator: "/").map(String.init)
                .filter { $0 != "embed" && !$0.hasPrefix("intl-") }
            guard parts.count >= 2,
                  ["playlist", "album", "track", "episode", "show"].contains(parts[0]) else {
                return fail("Link do Spotify sem playlist/álbum/música reconhecível. No Spotify: Compartilhar > Copiar link e cola aqui.")
            }
            let embed = "https://open.spotify.com/embed/\(parts[0])/\(parts[1])?utm_source=generator"
            let kindName = parts[0] == "playlist" ? "Playlist Spotify"
                : parts[0] == "album" ? "Álbum Spotify" : "Música Spotify"
            return .success(Parsed(kind: .spotify, canonicalURL: text,
                                   embedURL: embed, suggestedName: kindName))
        }

        // YouTube / YouTube Music
        if host.contains("youtube.com") || host.contains("youtu.be")
            || host.contains("youtube-nocookie.com") {
            var videoId: String? = queryValue("v")
            if host.contains("youtu.be") {
                videoId = path.split(separator: "/").last.map(String.init)
            }
            if path.contains("/embed/") {
                videoId = path.split(separator: "/").last.map(String.init)
            }
            if path.contains("/shorts/") {
                videoId = path.split(separator: "/").last.map(String.init)
            }
            let listId = queryValue("list")
            if let listId = listId, !listId.isEmpty, videoId == nil || videoId!.isEmpty {
                let embed = "https://www.youtube-nocookie.com/embed/videoseries?list=\(listId)&rel=0"
                return .success(Parsed(kind: .youtube, canonicalURL: text,
                                       embedURL: embed,
                                       suggestedName: "Playlist YouTube"))
            }
            if let videoId = videoId, videoId.count >= 6 {
                var embed = "https://www.youtube-nocookie.com/embed/\(videoId)?rel=0"
                if let listId = listId, !listId.isEmpty {
                    embed += "&list=\(listId)"
                }
                return .success(Parsed(kind: .youtube, canonicalURL: text,
                                       embedURL: embed,
                                       suggestedName: listId != nil
                                           ? "Playlist YouTube" : "Vídeo YouTube"))
            }
            return fail("Link do YouTube sem vídeo/playlist reconhecível. Abre a playlist, toca em Compartilhar > Copiar link e cola aqui.")
        }

        return fail("Fonte não reconhecida, Lucas. Aceito link de Apple Music, Spotify ou YouTube/YouTube Music.")
    }
}

// MARK: Player embutido oficial (WKWebView)

struct EmbedPlayerView: UIViewRepresentable {
    let urlString: String
    var height: CGFloat = 352

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.scrollView.isScrollEnabled = false
        webView.backgroundColor = .black
        webView.isOpaque = false
        if let url = URL(string: urlString) {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        if webView.url?.absoluteString != urlString,
           let url = URL(string: urlString) {
            webView.load(URLRequest(url: url))
        }
    }
}

// MARK: Arquivos próprios (offline, sem anúncio)

struct LocalTrack: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var fileName: String
    var title: String
}

final class LocalMusicPlayer: NSObject, ObservableObject {
    static let shared = LocalMusicPlayer()

    @Published var tracks: [LocalTrack] = []
    @Published var currentIndex: Int? = nil
    @Published var isPlaying: Bool = false
    @Published var shuffleOn: Bool = false
    @Published var repeatMode: Int = 0 // 0 off, 1 tudo, 2 uma
    @Published var statusMessage: String = ""

    private var player: AVPlayer?
    private var endObserver: NSObjectProtocol?
    private var ducked: Bool = false
    private let key = "music.localTracks"

    var currentTrack: LocalTrack? {
        guard let i = currentIndex, tracks.indices.contains(i) else { return nil }
        return tracks[i]
    }

    private var folderURL: URL {
        let dir = FileManager.default.urls(for: .documentDirectory,
                                           in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let folder = dir.appendingPathComponent("Musicas", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder,
                                                 withIntermediateDirectories: true)
        return folder
    }

    override init() {
        super.init()
        if let data = UserDefaults.standard.data(forKey: key),
           let decoded = try? JSONDecoder().decode([LocalTrack].self, from: data) {
            tracks = decoded.filter {
                FileManager.default.fileExists(
                    atPath: folderURL.appendingPathComponent($0.fileName).path)
            }
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(tracks) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }

    func importFiles(_ urls: [URL]) {
        var imported = 0
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let ext = url.pathExtension.lowercased()
            guard ["mp3", "m4a", "aac", "wav", "aiff", "caf", "flac"].contains(ext)
            else { continue }
            var destName = url.lastPathComponent
            var dest = folderURL.appendingPathComponent(destName)
            var counter = 2
            while FileManager.default.fileExists(atPath: dest.path) {
                destName = url.deletingPathExtension().lastPathComponent
                    + " (\(counter))." + ext
                dest = folderURL.appendingPathComponent(destName)
                counter += 1
            }
            do {
                try FileManager.default.copyItem(at: url, to: dest)
                let title = url.deletingPathExtension().lastPathComponent
                tracks.append(LocalTrack(fileName: destName, title: title))
                imported += 1
            } catch {
                statusMessage = "Não consegui importar \(url.lastPathComponent). Tenta de novo."
            }
        }
        if imported > 0 {
            persist()
            statusMessage = "\(imported) música(s) importada(s), monstro. Offline e sem anúncio."
        }
    }

    func remove(_ track: LocalTrack) {
        if currentTrack?.id == track.id {
            stop()
        }
        try? FileManager.default.removeItem(
            at: folderURL.appendingPathComponent(track.fileName))
        tracks.removeAll { $0.id == track.id }
        persist()
    }

    func move(from source: IndexSet, to destination: Int) {
        tracks.move(fromOffsets: source, toOffset: destination)
        persist()
    }

    private func configureSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [])
        try? session.setActive(true, options: [])
    }

    func play(index: Int) {
        guard tracks.indices.contains(index) else { return }
        configureSession()
        currentIndex = index
        let url = folderURL.appendingPathComponent(tracks[index].fileName)
        let item = AVPlayerItem(url: url)
        if let observer = endObserver {
            NotificationCenter.default.removeObserver(observer)
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
            self?.trackFinished()
        }
        if player == nil {
            player = AVPlayer(playerItem: item)
        } else {
            player?.replaceCurrentItem(with: item)
        }
        player?.volume = ducked ? 0.25 : 1.0
        player?.play()
        isPlaying = true
        ActiveMusicSource.shared.active = "arquivos"
    }

    func togglePlayPause() {
        guard let player = player, currentIndex != nil else {
            if !tracks.isEmpty { play(index: 0) }
            return
        }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            configureSession()
            player.play()
            isPlaying = true
            ActiveMusicSource.shared.active = "arquivos"
        }
    }

    func pause() {
        player?.pause()
        isPlaying = false
    }

    func resume() {
        guard currentIndex != nil else {
            if !tracks.isEmpty { play(index: 0) }
            return
        }
        configureSession()
        player?.play()
        isPlaying = true
        ActiveMusicSource.shared.active = "arquivos"
    }

    func stop() {
        player?.pause()
        isPlaying = false
        currentIndex = nil
    }

    func next() {
        guard !tracks.isEmpty else { return }
        if shuffleOn && tracks.count > 1 {
            var next = Int.random(in: 0..<tracks.count)
            if next == currentIndex { next = (next + 1) % tracks.count }
            play(index: next)
            return
        }
        let next = (currentIndex ?? -1) + 1
        if next < tracks.count {
            play(index: next)
        } else if repeatMode == 1 {
            play(index: 0)
        } else {
            stop()
        }
    }

    func previous() {
        guard !tracks.isEmpty else { return }
        // Se já tocou mais de 3s, volta pro início da faixa.
        if let player = player,
           player.currentTime().seconds > 3 {
            player.seek(to: .zero)
            player.play()
            isPlaying = true
            return
        }
        let prev = (currentIndex ?? 0) - 1
        play(index: prev >= 0 ? prev : tracks.count - 1)
    }

    private func trackFinished() {
        if repeatMode == 2, let i = currentIndex {
            play(index: i)
            return
        }
        next()
    }

    // Abaixa quando o personal fala (mesmo processo não usa duckOthers).
    func setDucked(_ duck: Bool) {
        ducked = duck
        player?.volume = duck ? 0.25 : 1.0
    }
}

// MARK: - Tela: central de fontes

struct MusicHubView: View {
    @EnvironmentObject var music: MusicManager
    @StateObject private var local = LocalMusicPlayer.shared
    @StateObject private var linksStore = MusicLinksStore.shared
    @StateObject private var activeSource = ActiveMusicSource.shared

    @State private var section: Int = 0 // 0 arquivos, 1 apple, 2 spotify, 3 youtube
    @State private var showImporter: Bool = false
    @State private var linkInput: String = ""
    @State private var linkName: String = ""
    @State private var linkError: String = ""
    @State private var playingLink: SavedMusicLink?

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 16) {
                        sourcePicker
                        switch section {
                        case 0: filesSection
                        case 1: appleSection
                        case 2: linkSection(kind: .spotify)
                        default: linkSection(kind: .youtube)
                        }
                        if let link = playingLink {
                            embedCard(link)
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle("Música")
            .onAppear { music.refreshAuthorization() }
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: [.audio, .mp3, .mpeg4Audio,
                                                .wav, .aiff],
                          allowsMultipleSelection: true) { result in
                switch result {
                case .success(let urls):
                    local.importFiles(urls)
                case .failure:
                    local.statusMessage = "Importação cancelada ou falhou, Lucas."
                }
            }
        }
    }

    private var sourcePicker: some View {
        Picker("Fonte", selection: $section) {
            Text("Arquivos").tag(0)
            Text("Apple").tag(1)
            Text("Spotify").tag(2)
            Text("YouTube").tag(3)
        }
        .pickerStyle(.segmented)
    }

    // MARK: Arquivos próprios

    private var filesSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Suas músicas, offline e sem anúncio", systemImage: "folder.fill")
                .appFont(.headline).foregroundColor(.white)
            Text("Importa mp3/m4a/wav do aparelho: ficam copiadas dentro do app, tocam em segundo plano e abaixam quando o personal fala. Comandos de voz controlam tudo aqui.")
                .appFont(.footnote).foregroundColor(.white.opacity(0.7))

            if let track = local.currentTrack {
                VStack(spacing: 10) {
                    Text(track.title)
                        .appFont(.headline).foregroundColor(.white)
                        .lineLimit(2).multilineTextAlignment(.center)
                    HStack(spacing: 30) {
                        Button { local.previous() } label: {
                            Image(systemName: "backward.fill").appFont(.title)
                        }
                        Button { local.togglePlayPause() } label: {
                            Image(systemName: local.isPlaying
                                  ? "pause.circle.fill" : "play.circle.fill")
                                .appFont(size: 56)
                        }
                        Button { local.next() } label: {
                            Image(systemName: "forward.fill").appFont(.title)
                        }
                    }
                    HStack(spacing: 26) {
                        Button {
                            local.shuffleOn.toggle()
                        } label: {
                            Label("Aleatório", systemImage: "shuffle")
                                .foregroundColor(local.shuffleOn
                                                 ? Theme.green : .white.opacity(0.6))
                        }
                        Button {
                            local.repeatMode = (local.repeatMode + 1) % 3
                        } label: {
                            Label(local.repeatMode == 0 ? "Repetir: não"
                                  : local.repeatMode == 1 ? "Repetir: tudo"
                                  : "Repetir: uma",
                                  systemImage: local.repeatMode == 2
                                      ? "repeat.1" : "repeat")
                                .foregroundColor(local.repeatMode == 0
                                                 ? .white.opacity(0.6) : Theme.green)
                        }
                    }
                    .appFont(.subheadline)
                }
                .foregroundColor(.white)
                .padding()
                .frame(maxWidth: .infinity)
                .background(Theme.card)
                .cornerRadius(18)
            }

            Button {
                showImporter = true
            } label: {
                Label("Importar músicas do aparelho", systemImage: "square.and.arrow.down.fill")
                    .appFont(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Theme.grena)
                    .cornerRadius(14)
            }

            if local.tracks.isEmpty {
                Text("Nenhuma música importada ainda, monstro. Toca no botão acima e escolhe os arquivos.")
                    .appFont(.subheadline).foregroundColor(.white.opacity(0.65))
            } else {
                ForEach(Array(local.tracks.enumerated()), id: \.element.id) { index, track in
                    HStack(spacing: 12) {
                        Image(systemName: local.currentIndex == index && local.isPlaying
                              ? "speaker.wave.2.fill" : "music.note")
                            .foregroundColor(local.currentIndex == index
                                             ? Theme.green : .white.opacity(0.7))
                        Text(track.title).foregroundColor(.white).lineLimit(1)
                        Spacer()
                        Button {
                            local.play(index: index)
                        } label: {
                            Image(systemName: "play.circle.fill")
                                .appFont(size: 32).foregroundColor(Theme.green)
                        }
                        VStack(spacing: 2) {
                            Button {
                                if index > 0 {
                                    local.move(from: IndexSet(integer: index),
                                               to: index - 1)
                                }
                            } label: {
                                Image(systemName: "chevron.up")
                                    .foregroundColor(.white.opacity(0.6))
                            }
                            Button {
                                if index < local.tracks.count - 1 {
                                    local.move(from: IndexSet(integer: index),
                                               to: index + 2)
                                }
                            } label: {
                                Image(systemName: "chevron.down")
                                    .foregroundColor(.white.opacity(0.6))
                            }
                        }
                        Button(role: .destructive) {
                            local.remove(track)
                        } label: {
                            Image(systemName: "trash").foregroundColor(.red.opacity(0.8))
                        }
                    }
                    .padding()
                    .background(Theme.card)
                    .cornerRadius(14)
                }
                Text("Reordena com as setinhas do lado de cada música, monstro.")
                    .appFont(.footnote).foregroundColor(.white.opacity(0.5))
            }
            if !local.statusMessage.isEmpty {
                Text(local.statusMessage)
                    .appFont(.footnote).foregroundColor(.orange)
            }
        }
    }

    // MARK: Apple (biblioteca local + link)

    private var appleSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Biblioteca do aparelho (sem assinatura)", systemImage: "applelogo")
                .appFont(.headline).foregroundColor(.white)
            Text("Suas playlists baixadas, com a \"Treino\" primeiro. Toca em segundo plano, abaixa quando o personal fala e obedece comando de voz.")
                .appFont(.footnote).foregroundColor(.white.opacity(0.7))

            appleNowPlaying

            if !music.authorized {
                Button("Liberar acesso à biblioteca") {
                    music.requestAuthorization()
                }
                .buttonStyle(.borderedProminent)
            } else {
                ForEach(music.playlists) { playlist in
                    HStack(spacing: 12) {
                        Image(systemName: playlist.name == "Treino"
                              ? "flame.fill" : "music.note.list")
                            .foregroundColor(playlist.name == "Treino"
                                             ? .orange : .white.opacity(0.7))
                            .appFont(.title2)
                        VStack(alignment: .leading) {
                            Text(playlist.name).foregroundColor(.white).appFont(.headline)
                            Text("\(playlist.localCount) baixadas de \(playlist.totalCount)")
                                .appFont(.footnote).foregroundColor(.white.opacity(0.6))
                        }
                        Spacer()
                        Button {
                            ActiveMusicSource.shared.active = "apple-local"
                            music.play(playlist: playlist)
                        } label: {
                            Image(systemName: "play.circle.fill")
                                .appFont(size: 38).foregroundColor(Theme.green)
                        }
                    }
                    .padding()
                    .background(Theme.card)
                    .cornerRadius(16)
                }
                Button("Atualizar playlists") { music.loadPlaylists() }
                    .foregroundColor(.white.opacity(0.7))
            }
            if !music.statusMessage.isEmpty {
                Text(music.statusMessage)
                    .appFont(.footnote).foregroundColor(.white.opacity(0.75))
            }

            Divider().background(.white.opacity(0.2))
            linkSection(kind: .apple)
        }
    }

    private var appleNowPlaying: some View {
        VStack(spacing: 10) {
            if let artwork = music.artwork {
                Image(uiImage: artwork)
                    .resizable().aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 200).cornerRadius(16)
            }
            Text(music.nowTitle.isEmpty ? "Nada tocando" : music.nowTitle)
                .appFont(.headline).foregroundColor(.white)
                .multilineTextAlignment(.center)
            if !music.nowArtist.isEmpty {
                Text(music.nowArtist).foregroundColor(.white.opacity(0.65))
            }
            HStack(spacing: 34) {
                Button { music.previous() } label: {
                    Image(systemName: "backward.fill").appFont(.title)
                }
                Button {
                    ActiveMusicSource.shared.active = "apple-local"
                    music.togglePlayPause()
                } label: {
                    Image(systemName: music.isPlaying
                          ? "pause.circle.fill" : "play.circle.fill")
                        .appFont(size: 56)
                }
                Button { music.next() } label: {
                    Image(systemName: "forward.fill").appFont(.title)
                }
                Button { music.toggleShuffle() } label: {
                    Image(systemName: "shuffle").appFont(.title2)
                        .foregroundColor(music.shuffleOn
                                         ? Theme.green : .white.opacity(0.6))
                }
            }
            .foregroundColor(.white)
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(Theme.card)
        .cornerRadius(18)
    }

    // MARK: Links salvos (Apple/Spotify/YouTube)

    private func linkSection(kind: MusicLinkKind) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Link do \(kind.name)", systemImage: kind.icon)
                .appFont(.headline).foregroundColor(.white)
            Text(kind.note)
                .appFont(.footnote).foregroundColor(.orange.opacity(0.95))
            TextField("Cola o link da playlist/álbum/música", text: $linkInput)
                .textFieldStyle(.roundedBorder)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            TextField("Nome pra salvar (opcional)", text: $linkName)
                .textFieldStyle(.roundedBorder)
            Button {
                saveLink(expected: kind)
            } label: {
                Label("Salvar e tocar", systemImage: "play.fill")
                    .appFont(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Theme.accent)
                    .cornerRadius(12)
            }
            .disabled(linkInput.trimmingCharacters(in: .whitespaces).isEmpty)
            if !linkError.isEmpty {
                Text(linkError).appFont(.footnote).foregroundColor(.red.opacity(0.9))
            }

            let saved = linksStore.links.filter { $0.kind == kind }
            if !saved.isEmpty {
                Text("Salvos").appFont(.headline).foregroundColor(.white)
                ForEach(saved) { link in
                    HStack(spacing: 12) {
                        Image(systemName: kind.icon).foregroundColor(.white.opacity(0.8))
                        Text(link.name).foregroundColor(.white).lineLimit(1)
                        Spacer()
                        Button {
                            playingLink = link
                            ActiveMusicSource.shared.active = kind.rawValue + "-embed"
                        } label: {
                            Image(systemName: "play.circle.fill")
                                .appFont(size: 34).foregroundColor(Theme.green)
                        }
                        Button(role: .destructive) {
                            if playingLink?.id == link.id { playingLink = nil }
                            linksStore.remove(link)
                        } label: {
                            Image(systemName: "trash").foregroundColor(.red.opacity(0.8))
                        }
                    }
                    .padding()
                    .background(Theme.card)
                    .cornerRadius(14)
                }
            }
            Text("Comando de voz não controla player embutido (limitação deles): pausa/próxima é no próprio player ou no app oficial. Arquivos e Apple local obedecem tudo por voz.")
                .appFont(.footnote).foregroundColor(.white.opacity(0.55))
        }
    }

    private func saveLink(expected: MusicLinkKind) {
        linkError = ""
        switch MusicLinkParser.parse(linkInput) {
        case .failure(let error):
            linkError = error.localizedDescription
        case .success(let parsed):
            let name = linkName.trimmingCharacters(in: .whitespaces)
            let link = SavedMusicLink(
                name: name.isEmpty ? parsed.suggestedName : name,
                kind: parsed.kind,
                urlString: parsed.canonicalURL,
                embedURLString: parsed.embedURL)
            linksStore.add(link)
            playingLink = link
            ActiveMusicSource.shared.active = parsed.kind.rawValue + "-embed"
            if parsed.kind != expected {
                section = parsed.kind == .apple ? 1
                    : parsed.kind == .spotify ? 2 : 3
            }
            linkInput = ""
            linkName = ""
        }
    }

    private func embedCard(_ link: SavedMusicLink) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(link.name, systemImage: link.kind.icon)
                    .appFont(.headline).foregroundColor(.white)
                Spacer()
                Button {
                    playingLink = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.white.opacity(0.7)).appFont(.title2)
                }
            }
            EmbedPlayerView(urlString: link.embedURLString)
                .frame(height: link.kind == .youtube ? 220 : 352)
                .cornerRadius(14)
            Button {
                if let url = URL(string: link.urlString) {
                    UIApplication.shared.open(url)
                }
            } label: {
                Label("Abrir no \(link.kind.name)", systemImage: "arrow.up.forward.app.fill")
                    .appFont(.headline)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Theme.card)
                    .cornerRadius(12)
            }
            Text(link.kind.note)
                .appFont(.footnote).foregroundColor(.white.opacity(0.65))
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card)
        .cornerRadius(18)
    }
}
