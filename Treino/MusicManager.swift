import Foundation
import MediaPlayer
import UIKit

struct PlaylistInfo: Identifiable {
    var id: UInt64
    var name: String
    var totalCount: Int
    var localCount: Int
    var collection: MPMediaItemCollection
}

// Música da biblioteca local (sem assinatura Apple Music).
// Usa systemMusicPlayer: a música continua em segundo plano e a sessão
// de áudio do app consegue abaixar (duck) o volume quando o personal fala.
final class MusicManager: NSObject, ObservableObject {
    @Published var authorized: Bool = false
    @Published var playlists: [PlaylistInfo] = []
    @Published var nowTitle: String = ""
    @Published var nowArtist: String = ""
    @Published var artwork: UIImage?
    @Published var isPlaying: Bool = false
    @Published var shuffleOn: Bool = false
    @Published var statusMessage: String = ""
    @Published var currentPlaylistName: String = ""

    private let player = MPMusicPlayerController.systemMusicPlayer

    override init() {
        super.init()
        player.beginGeneratingPlaybackNotifications()
        NotificationCenter.default.addObserver(
            self, selector: #selector(nowPlayingChanged),
            name: .MPMusicPlayerControllerNowPlayingItemDidChange, object: player)
        NotificationCenter.default.addObserver(
            self, selector: #selector(playbackStateChanged),
            name: .MPMusicPlayerControllerPlaybackStateDidChange, object: player)
        refreshAuthorization()
        updateNowPlaying()
    }

    deinit {
        player.endGeneratingPlaybackNotifications()
        NotificationCenter.default.removeObserver(self)
    }

    func refreshAuthorization() {
        authorized = MPMediaLibrary.authorizationStatus() == .authorized
        if authorized {
            loadPlaylists()
        }
    }

    func requestAuthorization() {
        MPMediaLibrary.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.authorized = status == .authorized
                if self.authorized {
                    self.loadPlaylists()
                } else {
                    self.statusMessage = "Sem acesso à biblioteca. Libera em Ajustes > Privacidade e Segurança > Mídia e Apple Music."
                }
            }
        }
    }

    func loadPlaylists() {
        let query = MPMediaQuery.playlists()
        var result: [PlaylistInfo] = []
        if let collections = query.collections {
            for collection in collections {
                let name = (collection.value(forProperty: MPMediaPlaylistPropertyName) as? String) ?? "Playlist"
                let items = collection.items
                let local = items.filter { !$0.isCloudItem }.count
                result.append(PlaylistInfo(
                    id: collection.persistentID,
                    name: name,
                    totalCount: items.count,
                    localCount: local,
                    collection: collection))
            }
        }
        // Playlist "Treino" primeiro.
        result.sort { a, b in
            if a.name == "Treino" && b.name != "Treino" { return true }
            if b.name == "Treino" && a.name != "Treino" { return false }
            return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
        }
        playlists = result
        if result.isEmpty {
            statusMessage = "Nenhuma playlist encontrada na biblioteca deste aparelho."
        }
    }

    func play(playlist: PlaylistInfo) {
        let localItems = playlist.collection.items.filter { !$0.isCloudItem }
        if localItems.isEmpty {
            statusMessage = "A playlist \"\(playlist.name)\" só tem músicas na nuvem/protegidas. Sem assinatura, só toca o que está baixado no aparelho."
            return
        }
        let skipped = playlist.totalCount - localItems.count
        player.setQueue(with: MPMediaItemCollection(items: localItems))
        player.shuffleMode = shuffleOn ? .songs : .off
        player.play()
        currentPlaylistName = playlist.name
        if skipped > 0 {
            statusMessage = "Tocando \(localItems.count) músicas baixadas. \(skipped) ficaram de fora (nuvem/protegidas, sem assinatura não tocam)."
        } else {
            statusMessage = "Tocando playlist \"\(playlist.name)\". Bora treinar, monstro!"
        }
        updateNowPlaying()
    }

    func togglePlayPause() {
        if player.playbackState == .playing {
            player.pause()
        } else {
            player.play()
        }
        updateNowPlaying()
    }

    func pause() {
        player.pause()
        updateNowPlaying()
    }

    func resume() {
        player.play()
        updateNowPlaying()
    }

    func next() {
        player.skipToNextItem()
        updateNowPlaying()
    }

    func previous() {
        player.skipToPreviousItem()
        updateNowPlaying()
    }

    // Volume do sistema via slider do MPVolumeView (a API pública
    // do player não expõe volume desde o iOS 10).
    func adjustVolume(by delta: Float) {
        let volumeView = MPVolumeView(frame: CGRect(x: -100, y: -100, width: 10, height: 10))
        volumeView.showsRouteButton = false
        if let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .flatMap({ $0.windows })
            .first(where: { $0.isKeyWindow }) {
            window.addSubview(volumeView)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
                if let slider = volumeView.subviews
                    .compactMap({ $0 as? UISlider }).first {
                    slider.value = min(max(slider.value + delta, 0), 1)
                }
                volumeView.removeFromSuperview()
            }
        }
    }

    func toggleShuffle() {
        shuffleOn.toggle()
        player.shuffleMode = shuffleOn ? .songs : .off
    }

    @objc private func nowPlayingChanged() {
        DispatchQueue.main.async { self.updateNowPlaying() }
    }

    @objc private func playbackStateChanged() {
        DispatchQueue.main.async { self.updateNowPlaying() }
    }

    private func updateNowPlaying() {
        isPlaying = player.playbackState == .playing
        if let item = player.nowPlayingItem {
            nowTitle = item.title ?? ""
            nowArtist = item.artist ?? ""
            artwork = item.artwork?.image(at: CGSize(width: 300, height: 300))
        }
    }
}
