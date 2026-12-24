import Foundation
import SwiftUI
import UIKit
import Combine
import UniformTypeIdentifiers

// MARK: - Sincronização automática iPhone <-> iPad
//
// Rota escolhida: pasta no iCloud Drive escolhida UMA vez em cada
// aparelho (seletor de documentos do iOS + bookmark de segurança
// persistido). Não precisa de conta nova, servidor nem conta paga
// de desenvolvedor (CloudKit exigiria entitlement que o sideload
// gratuito não libera). O app grava/lê um JSON nessa pasta ao
// abrir, ao voltar ao primeiro plano e após mudanças (debounce),
// sempre com NSFileCoordinator e merge por ID + timestamp:
//   - treinos/links/preferências: último a alterar vence, por item
//   - sessões do histórico: união por ID (nada se perde)
//   - exclusões: tombstones (registro da exclusão com data)
//   - modelos idênticos dos dois aparelhos não duplicam
// NÃO sincroniza: chave da IA (Keychain de cada aparelho), arquivos
// de música importados e biblioteca local da Apple.

struct SyncedWorkout: Codable {
    var workout: Workout
    var updatedAt: Date
}

struct SyncedLink: Codable {
    var link: SavedMusicLink
    var updatedAt: Date
}

struct SyncPrefs: Codable, Equatable {
    var fontFamily: String
    var fontSize: String
    var fontWeight: String
    var timerStyle: String
    var personalIntensity: String
    var updatedAt: Date
}

struct SyncTombstone: Codable, Equatable {
    var id: UUID
    var kind: String // "workout", "session", "link"
    var deletedAt: Date
}

struct SyncPayload: Codable {
    var version: Int = 1
    var deviceName: String
    var updatedAt: Date
    var workouts: [SyncedWorkout]
    var sessions: [WorkoutSession]
    var links: [SyncedLink]
    var prefs: SyncPrefs
    var tombstones: [SyncTombstone]
    // Capa personalizada (opcional pra backups antigos continuarem válidos).
    var cover: SyncCover? = nil
}

// Metadados locais: quando cada item mudou NESTE aparelho.
private struct SyncMeta: Codable {
    var workoutStamps: [String: Date] = [:]
    var linkStamps: [String: Date] = [:]
    var prefsStamp: Date = .distantPast
    var tombstones: [SyncTombstone] = []
    var lastSync: Date? = nil
}

final class SyncEngine: ObservableObject {
    @Published var enabled: Bool {
        didSet { UserDefaults.standard.set(enabled, forKey: "sync.enabled") }
    }
    @Published var folderName: String = ""
    @Published var statusText: String = "Sincronização desligada."
    @Published var lastSyncDate: Date? = nil
    @Published var isSyncing: Bool = false

    private let store: Store
    private let fonts: FontSettings
    private let timerSettings: RestTimerSettings
    private let personalSettings: PersonalSettings
    private let cover: CoverSettings
    private let linksStore = MusicLinksStore.shared

    private var meta = SyncMeta()
    private var cancellables: Set<AnyCancellable> = []
    private var applyingRemote = false
    private var debounceItem: DispatchWorkItem?
    private var syncInFlight = false
    private var syncQueued = false

    // Snapshots pra detectar o que mudou localmente.
    private var lastWorkouts: [UUID: Workout] = [:]
    private var lastSessionIds: Set<UUID> = []
    private var lastLinks: [UUID: SavedMusicLink] = [:]
    private var lastPrefsKey: String = ""
    private var snapshotsReady = false

    private let syncFileName = "treino-sincronizacao.json"

    private var metaURL: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return dir.appendingPathComponent("sync-meta.json")
    }

    private var documentsURL: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
    }

    init(store: Store, fonts: FontSettings,
         timerSettings: RestTimerSettings, personalSettings: PersonalSettings,
         cover: CoverSettings) {
        self.store = store
        self.fonts = fonts
        self.timerSettings = timerSettings
        self.personalSettings = personalSettings
        self.cover = cover
        self.enabled = UserDefaults.standard.bool(forKey: "sync.enabled")
        loadMeta()
        lastSyncDate = meta.lastSync
        if let folder = resolveFolder() {
            folderName = folder.lastPathComponent
        }
        updateStatusIdle()
        observeChanges()
    }

    // MARK: Pasta escolhida (bookmark de segurança)

    var hasFolder: Bool { resolveFolder() != nil }

    func chooseFolder(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try url.bookmarkData(options: .minimalBookmark,
                                            includingResourceValuesForKeys: nil,
                                            relativeTo: nil)
            UserDefaults.standard.set(data, forKey: "sync.folderBookmark")
            folderName = url.lastPathComponent
            enabled = true
            statusText = "Pasta escolhida. Sincronizando…"
            syncNow()
        } catch {
            statusText = "Não consegui guardar o acesso a essa pasta. Tenta escolher de novo."
        }
    }

    func disable() {
        enabled = false
        debounceItem?.cancel()
        updateStatusIdle()
    }

    func forgetFolder() {
        UserDefaults.standard.removeObject(forKey: "sync.folderBookmark")
        folderName = ""
        enabled = false
        updateStatusIdle()
    }

    private func resolveFolder() -> URL? {
        guard let data = UserDefaults.standard.data(forKey: "sync.folderBookmark") else {
            return nil
        }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data,
                                 options: [.withoutUI],
                                 relativeTo: nil,
                                 bookmarkDataIsStale: &stale) else {
            return nil
        }
        if stale {
            let scoped = url.startAccessingSecurityScopedResource()
            if let fresh = try? url.bookmarkData(options: .minimalBookmark,
                                                 includingResourceValuesForKeys: nil,
                                                 relativeTo: nil) {
                UserDefaults.standard.set(fresh, forKey: "sync.folderBookmark")
            }
            if scoped { url.stopAccessingSecurityScopedResource() }
        }
        return url
    }

    // MARK: Gatilhos

    func appBecameActive() {
        if enabled && hasFolder { syncNow() }
    }

    private func scheduleSync() {
        guard enabled && hasFolder && !applyingRemote else { return }
        debounceItem?.cancel()
        let item = DispatchWorkItem { [weak self] in self?.syncNow() }
        debounceItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: item)
    }

    private func observeChanges() {
        store.$workouts
            .sink { [weak self] workouts in self?.workoutsChanged(workouts) }
            .store(in: &cancellables)
        store.$sessions
            .sink { [weak self] sessions in self?.sessionsChanged(sessions) }
            .store(in: &cancellables)
        linksStore.$links
            .sink { [weak self] links in self?.linksChanged(links) }
            .store(in: &cancellables)
        fonts.$familyId
            .sink { [weak self] _ in self?.prefsChanged() }
            .store(in: &cancellables)
        fonts.$sizeId
            .sink { [weak self] _ in self?.prefsChanged() }
            .store(in: &cancellables)
        fonts.$weightId
            .sink { [weak self] _ in self?.prefsChanged() }
            .store(in: &cancellables)
        timerSettings.$styleId
            .sink { [weak self] _ in self?.prefsChanged() }
            .store(in: &cancellables)
        personalSettings.$intensityId
            .sink { [weak self] _ in self?.prefsChanged() }
            .store(in: &cancellables)
        cover.$revision
            .dropFirst()
            .sink { [weak self] _ in
                guard let self = self, !self.applyingRemote else { return }
                self.scheduleSync()
            }
            .store(in: &cancellables)
        // Snapshot inicial sem carimbar nada.
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.lastWorkouts = Dictionary(uniqueKeysWithValues: self.store.workouts.map { workout in (workout.id, workout) })
            self.lastSessionIds = Set(self.store.sessions.map { session in session.id })
            self.lastLinks = Dictionary(uniqueKeysWithValues: self.linksStore.links.map { link in (link.id, link) })
            self.lastPrefsKey = self.currentPrefsKey()
            self.snapshotsReady = true
        }
    }

    private func workoutsChanged(_ workouts: [Workout]) {
        guard snapshotsReady && !applyingRemote else { return }
        let now = Date()
        var changed = false
        let currentIds = Set(workouts.map { workout in workout.id })
        for workout in workouts where lastWorkouts[workout.id] != workout {
            meta.workoutStamps[workout.id.uuidString] = now
            changed = true
        }
        for oldId in lastWorkouts.keys where !currentIds.contains(oldId) {
            addTombstone(id: oldId, kind: "workout", at: now)
            changed = true
        }
        lastWorkouts = Dictionary(uniqueKeysWithValues: workouts.map { workout in (workout.id, workout) })
        if changed { saveMeta(); scheduleSync() }
    }

    private func sessionsChanged(_ sessions: [WorkoutSession]) {
        guard snapshotsReady && !applyingRemote else { return }
        let now = Date()
        var changed = false
        let currentIds = Set(sessions.map { session in session.id })
        if currentIds != lastSessionIds {
            for oldId in lastSessionIds where !currentIds.contains(oldId) {
                addTombstone(id: oldId, kind: "session", at: now)
            }
            changed = true
        }
        lastSessionIds = currentIds
        if changed { saveMeta(); scheduleSync() }
    }

    private func linksChanged(_ links: [SavedMusicLink]) {
        guard snapshotsReady && !applyingRemote else { return }
        let now = Date()
        var changed = false
        let currentIds = Set(links.map { link in link.id })
        for link in links where lastLinks[link.id] != link {
            meta.linkStamps[link.id.uuidString] = now
            changed = true
        }
        for oldId in lastLinks.keys where !currentIds.contains(oldId) {
            addTombstone(id: oldId, kind: "link", at: now)
            changed = true
        }
        lastLinks = Dictionary(uniqueKeysWithValues: links.map { link in (link.id, link) })
        if changed { saveMeta(); scheduleSync() }
    }

    private func prefsChanged() {
        guard snapshotsReady && !applyingRemote else { return }
        let key = currentPrefsKey()
        guard key != lastPrefsKey else { return }
        lastPrefsKey = key
        meta.prefsStamp = Date()
        saveMeta()
        scheduleSync()
    }

    private func currentPrefsKey() -> String {
        [fonts.familyId, fonts.sizeId, fonts.weightId,
         timerSettings.styleId, personalSettings.intensityId].joined(separator: "|")
    }

    private func addTombstone(id: UUID, kind: String, at date: Date) {
        meta.tombstones.removeAll { stone in stone.id == id && stone.kind == kind }
        meta.tombstones.append(SyncTombstone(id: id, kind: kind, deletedAt: date))
    }

    // MARK: Payload local

    private func localPayload() -> SyncPayload {
        SyncPayload(
            deviceName: UIDevice.current.name,
            updatedAt: Date(),
            workouts: store.workouts.map { workout in
                SyncedWorkout(workout: workout,
                              updatedAt: meta.workoutStamps[workout.id.uuidString] ?? .distantPast)
            },
            sessions: store.sessions,
            links: linksStore.links.map { link in
                SyncedLink(link: link,
                           updatedAt: meta.linkStamps[link.id.uuidString] ?? .distantPast)
            },
            prefs: SyncPrefs(fontFamily: fonts.familyId,
                             fontSize: fonts.sizeId,
                             fontWeight: fonts.weightId,
                             timerStyle: timerSettings.styleId,
                             personalIntensity: personalSettings.intensityId,
                             updatedAt: meta.prefsStamp),
            tombstones: meta.tombstones,
            cover: cover.syncCover())
    }

    // MARK: Merge (puro: local + remoto -> união)

    static func merge(local: SyncPayload, remote: SyncPayload) -> SyncPayload {
        // Tombstones: fica o mais recente por item.
        var stones: [String: SyncTombstone] = [:]
        for stone in local.tombstones + remote.tombstones {
            let key = stone.kind + "|" + stone.id.uuidString
            if let existing = stones[key] {
                if stone.deletedAt > existing.deletedAt { stones[key] = stone }
            } else {
                stones[key] = stone
            }
        }
        func tombstoneDate(_ id: UUID, _ kind: String) -> Date? {
            stones[kind + "|" + id.uuidString]?.deletedAt
        }

        // Treinos: por ID, último a alterar vence.
        var workoutById: [UUID: SyncedWorkout] = [:]
        for item in local.workouts + remote.workouts {
            if let existing = workoutById[item.workout.id] {
                if item.updatedAt > existing.updatedAt {
                    workoutById[item.workout.id] = item
                }
            } else {
                workoutById[item.workout.id] = item
            }
        }
        var mergedWorkouts: [SyncedWorkout] = []
        for item in workoutById.values {
            if let deleted = tombstoneDate(item.workout.id, "workout"),
               deleted >= item.updatedAt {
                continue
            }
            mergedWorkouts.append(item)
        }
        // Modelos idênticos criados nos dois aparelhos (IDs diferentes)
        // não duplicam: fica um e o outro vira tombstone pra não voltar.
        var seenSignatures: [String: SyncedWorkout] = [:]
        var dedupedWorkouts: [SyncedWorkout] = []
        let sortedWorkouts = mergedWorkouts.sorted { a, b in a.updatedAt > b.updatedAt }
        for item in sortedWorkouts {
            let signature = workoutSignature(item.workout)
            if let kept = seenSignatures[signature] {
                let key = "workout|" + item.workout.id.uuidString
                let stone = SyncTombstone(id: item.workout.id, kind: "workout",
                                          deletedAt: max(item.updatedAt, kept.updatedAt))
                if stones[key] == nil { stones[key] = stone }
            } else {
                seenSignatures[signature] = item
                dedupedWorkouts.append(item)
            }
        }

        // Sessões: união por ID, sem duplicar a mesma sessão.
        var sessionById: [UUID: WorkoutSession] = [:]
        for session in local.sessions + remote.sessions {
            if sessionById[session.id] == nil {
                sessionById[session.id] = session
            }
        }
        var seenSessionSignatures: Set<String> = []
        var mergedSessions: [WorkoutSession] = []
        let sortedSessions = sessionById.values.sorted { a, b in a.date > b.date }
        for session in sortedSessions {
            if let deleted = tombstoneDate(session.id, "session"),
               deleted >= session.date {
                continue
            }
            let signature = sessionSignature(session)
            if seenSessionSignatures.contains(signature) { continue }
            seenSessionSignatures.insert(signature)
            mergedSessions.append(session)
        }

        // Links de música: por ID, último vence; mesmo link não duplica.
        var linkById: [UUID: SyncedLink] = [:]
        for item in local.links + remote.links {
            if let existing = linkById[item.link.id] {
                if item.updatedAt > existing.updatedAt {
                    linkById[item.link.id] = item
                }
            } else {
                linkById[item.link.id] = item
            }
        }
        var seenLinkKeys: Set<String> = []
        var mergedLinks: [SyncedLink] = []
        let sortedLinks = linkById.values.sorted { a, b in a.updatedAt > b.updatedAt }
        for item in sortedLinks {
            if let deleted = tombstoneDate(item.link.id, "link"),
               deleted >= item.updatedAt {
                continue
            }
            let key = item.link.kind.rawValue + "|" + item.link.urlString
            if seenLinkKeys.contains(key) { continue }
            seenLinkKeys.insert(key)
            mergedLinks.append(item)
        }

        // Capa: a alteração mais recente vence (inclusive remoção).
        let mergedCover: SyncCover?
        switch (local.cover, remote.cover) {
        case let (localCover?, remoteCover?):
            mergedCover = localCover.updatedAt >= remoteCover.updatedAt
                ? localCover : remoteCover
        case let (localCover?, nil):
            mergedCover = localCover
        case let (nil, remoteCover?):
            mergedCover = remoteCover
        case (nil, nil):
            mergedCover = nil
        }

        // Preferências: conjunto mais recente vence.
        let prefs = local.prefs.updatedAt >= remote.prefs.updatedAt
            ? local.prefs : remote.prefs

        // Tombstones velhos demais saem pra lista não crescer sem fim.
        let cutoff = Date().addingTimeInterval(-180 * 24 * 3600)
        let keptStones = stones.values.filter { stone in stone.deletedAt > cutoff }

        return SyncPayload(deviceName: local.deviceName,
                           updatedAt: Date(),
                           workouts: dedupedWorkouts.sorted { a, b in a.workout.name < b.workout.name },
                           sessions: mergedSessions,
                           links: mergedLinks,
                           prefs: prefs,
                           tombstones: Array(keptStones),
                           cover: mergedCover)
    }

    private static func workoutSignature(_ workout: Workout) -> String {
        let exercises = workout.exercises.map { ex in
            [ex.name.lowercased(), String(ex.sets), String(ex.repMin),
             String(ex.repMax), String(ex.weight), String(ex.restSeconds)]
                .joined(separator: ",")
        }.joined(separator: ";")
        return workout.name.lowercased() + "|" + exercises
    }

    private static func sessionSignature(_ session: WorkoutSession) -> String {
        let entries = session.entries.map { entry in
            let sets = entry.sets.map { set in
                "\(set.reps)x\(set.weight)\(set.done ? "!" : "")"
            }.joined(separator: ",")
            return entry.exerciseName.lowercased() + ":" + sets
        }.joined(separator: ";")
        return "\(Int(session.date.timeIntervalSince1970))|"
            + session.workoutName.lowercased() + "|" + entries
    }

    // MARK: Aplicar resultado do merge

    private func apply(_ payload: SyncPayload) {
        applyingRemote = true
        store.workouts = payload.workouts.map { item in item.workout }
        store.sessions = payload.sessions
        store.save()
        linksStore.links = payload.links.map { item in item.link }
        fonts.familyId = payload.prefs.fontFamily
        fonts.sizeId = payload.prefs.fontSize
        fonts.weightId = payload.prefs.fontWeight
        timerSettings.styleId = payload.prefs.timerStyle
        personalSettings.intensityId = payload.prefs.personalIntensity
        if let remoteCover = payload.cover {
            cover.applyRemote(remoteCover)
        }

        for item in payload.workouts {
            meta.workoutStamps[item.workout.id.uuidString] = item.updatedAt
        }
        for item in payload.links {
            meta.linkStamps[item.link.id.uuidString] = item.updatedAt
        }
        meta.prefsStamp = payload.prefs.updatedAt
        meta.tombstones = payload.tombstones

        lastWorkouts = Dictionary(uniqueKeysWithValues: store.workouts.map { workout in (workout.id, workout) })
        lastSessionIds = Set(store.sessions.map { session in session.id })
        lastLinks = Dictionary(uniqueKeysWithValues: linksStore.links.map { link in (link.id, link) })
        lastPrefsKey = currentPrefsKey()
        snapshotsReady = true
        applyingRemote = false
    }

    // MARK: Sincronizar agora

    func syncNow() {
        guard enabled else {
            updateStatusIdle()
            return
        }
        guard let folder = resolveFolder() else {
            statusText = "Escolhe a pasta do iCloud Drive pra sincronizar."
            return
        }
        if syncInFlight {
            syncQueued = true
            return
        }
        syncInFlight = true
        isSyncing = true
        statusText = "Sincronizando…"
        let local = localPayload()
        let isFirstSync = meta.lastSync == nil
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            let scoped = folder.startAccessingSecurityScopedResource()
            defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
            let fileURL = folder.appendingPathComponent(self.syncFileName)
            do {
                let remote = try self.readRemote(fileURL)
                let merged: SyncPayload
                if let remote = remote {
                    if isFirstSync {
                        self.writeLocalBackup()
                    }
                    merged = SyncEngine.merge(local: local, remote: remote)
                } else {
                    merged = local
                }
                try self.writeRemote(merged, to: fileURL)
                DispatchQueue.main.async {
                    // Se algo mudou aqui durante a sincronização,
                    // mescla de novo pra não perder a alteração.
                    let current = self.localPayload()
                    let finalPayload = SyncEngine.merge(local: current, remote: merged)
                    self.apply(finalPayload)
                    self.meta.lastSync = Date()
                    self.lastSyncDate = self.meta.lastSync
                    self.saveMeta()
                    self.isSyncing = false
                    self.syncInFlight = false
                    self.updateStatusIdle()
                    if self.syncQueued {
                        self.syncQueued = false
                        self.syncNow()
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    self.isSyncing = false
                    self.syncInFlight = false
                    self.syncQueued = false
                    self.statusText = "Não deu pra sincronizar agora: "
                        + error.localizedDescription
                        + " Confere se o iCloud Drive está ligado e tenta de novo."
                }
            }
        }
    }

    private func readRemote(_ fileURL: URL) throws -> SyncPayload? {
        // Se o arquivo ainda está só na nuvem, pede o download.
        if let values = try? fileURL.resourceValues(
            forKeys: [.ubiquitousItemDownloadingStatusKey]),
           values.ubiquitousItemDownloadingStatus == .notDownloaded {
            try? FileManager.default.startDownloadingUbiquitousItem(at: fileURL)
        }
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            // Arquivo ainda só na nuvem (placeholder): pede o download
            // e avisa, em vez de fingir que não existe e sobrescrever.
            let placeholder = fileURL.deletingLastPathComponent()
                .appendingPathComponent("." + fileURL.lastPathComponent + ".icloud")
            if FileManager.default.fileExists(atPath: placeholder.path) {
                try? FileManager.default.startDownloadingUbiquitousItem(at: fileURL)
                throw NSError(domain: "Sync", code: 2, userInfo: [
                    NSLocalizedDescriptionKey:
                        "O arquivo de sincronização ainda está baixando do iCloud."
                ])
            }
            return nil
        }
        var data: Data?
        var coordinatorError: NSError?
        var readError: Error?
        NSFileCoordinator().coordinate(readingItemAt: fileURL, options: [],
                                       error: &coordinatorError) { url in
            do {
                data = try Data(contentsOf: url)
            } catch {
                readError = error
            }
        }
        if let coordinatorError = coordinatorError { throw coordinatorError }
        if let readError = readError { throw readError }
        guard let data = data, !data.isEmpty else { return nil }
        // Arquivo corrompido: erro claro, sem sobrescrever nada.
        return try JSONDecoder().decode(SyncPayload.self, from: data)
    }

    private func writeRemote(_ payload: SyncPayload, to fileURL: URL) throws {
        let data = try JSONEncoder().encode(payload)
        var coordinatorError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: fileURL,
                                       options: .forReplacing,
                                       error: &coordinatorError) { url in
            do {
                try data.write(to: url, options: [.atomic])
            } catch {
                writeError = error
            }
        }
        if let coordinatorError = coordinatorError { throw coordinatorError }
        if let writeError = writeError { throw writeError }
    }

    // MARK: Backup manual (exportar / importar)

    func makeBackupFile() -> URL? {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        let name = "treino-backup-\(formatter.string(from: Date())).json"
        let url = documentsURL.appendingPathComponent(name)
        guard let data = try? JSONEncoder().encode(localPayload()) else { return nil }
        do {
            try data.write(to: url, options: [.atomic])
            return url
        } catch {
            return nil
        }
    }

    func importBackup(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            let remote = try JSONDecoder().decode(SyncPayload.self, from: data)
            writeLocalBackup()
            let merged = SyncEngine.merge(local: localPayload(), remote: remote)
            apply(merged)
            saveMeta()
            statusText = "Backup importado e mesclado, sem apagar nada."
            scheduleSync()
        } catch {
            statusText = "Esse arquivo não é um backup válido do app."
        }
    }

    private func writeLocalBackup() {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let url = documentsURL.appendingPathComponent(
            "backup-antes-da-sincronizacao-\(formatter.string(from: Date())).json")
        if let data = try? JSONEncoder().encode(localPayload()) {
            try? data.write(to: url, options: [.atomic])
        }
    }

    // MARK: Meta e status

    private func loadMeta() {
        if let data = try? Data(contentsOf: metaURL),
           let decoded = try? JSONDecoder().decode(SyncMeta.self, from: data) {
            meta = decoded
        }
    }

    private func saveMeta() {
        if let data = try? JSONEncoder().encode(meta) {
            try? data.write(to: metaURL, options: [.atomic])
        }
    }

    private func updateStatusIdle() {
        if !enabled {
            statusText = hasFolder
                ? "Sincronização desligada. A pasta continua escolhida."
                : "Sincronização desligada."
            return
        }
        if !hasFolder {
            statusText = "Escolhe a pasta do iCloud Drive pra sincronizar."
            return
        }
        if let last = lastSyncDate {
            let formatter = DateFormatter()
            formatter.dateFormat = "HH:mm"
            statusText = "Sincronizado às \(formatter.string(from: last))."
        } else {
            statusText = "Pronto pra primeira sincronização."
        }
    }
}

// MARK: - Tela de sincronização

struct SyncView: View {
    @EnvironmentObject var sync: SyncEngine
    // Um seletor só, com dois modos: dois fileImporter na mesma
    // tela podem conflitar no SwiftUI.
    private enum PickerKind { case folder, importBackup }
    @State private var pickerKind: PickerKind?
    @State private var backupURL: URL?

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Treinos, histórico, cargas, aparência, personal e links de música iguais no iPhone e no iPad — automático, sem pagar nada.")
                        .appFont(.subheadline)
                        .foregroundColor(.white.opacity(0.85))

                    statusCard
                    stepsCard
                    actionsCard
                    backupCard
                    limitsCard
                }
                .padding()
            }
        }
        .navigationTitle("Sincronização")
        .fileImporter(isPresented: Binding(
                          get: { pickerKind != nil },
                          set: { if !$0 { pickerKind = nil } }),
                      allowedContentTypes: pickerKind == .folder ? [.folder] : [.json]) { result in
            let kind = pickerKind
            pickerKind = nil
            if case .success(let url) = result {
                if kind == .folder {
                    sync.chooseFolder(url)
                } else {
                    sync.importBackup(from: url)
                }
            }
        }
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: sync.enabled && sync.hasFolder
                      ? "checkmark.icloud.fill" : "icloud.slash")
                    .foregroundColor(sync.enabled && sync.hasFolder
                                     ? Theme.green : .white.opacity(0.5))
                    .appFont(size: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(sync.statusText)
                        .appFont(.headline)
                        .foregroundColor(.white)
                    if sync.hasFolder {
                        Text("Pasta: \(sync.folderName)")
                            .appFont(.footnote)
                            .foregroundColor(.white.opacity(0.65))
                    }
                }
                Spacer()
                if sync.isSyncing {
                    ProgressView().tint(.white)
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card)
        .cornerRadius(14)
    }

    private var stepsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Como ligar nos dois aparelhos").appFont(.title3, weight: .bold)
                .foregroundColor(.white)
            stepRow("1", "Confere se os dois estão na MESMA conta Apple e com o iCloud Drive ligado (Ajustes > teu nome > iCloud > iCloud Drive).")
            stepRow("2", "No app Arquivos, entra no iCloud Drive e cria uma pasta chamada Treino Lucas.")
            stepRow("3", "Aqui no app, toca em Escolher pasta e seleciona a pasta Treino Lucas.")
            stepRow("4", "No outro aparelho, abre o app atualizado e escolhe a MESMA pasta. Pronto: ele mescla os dois lados sem apagar nada.")
            Text("Na primeira sincronização o app guarda um backup local antes de mesclar. Depois disso é automático: ao abrir, ao voltar pro app e logo após cada mudança.")
                .appFont(.footnote)
                .foregroundColor(.white.opacity(0.65))
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card)
        .cornerRadius(14)
    }

    private func stepRow(_ number: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(number)
                .appFont(.headline, weight: .bold)
                .foregroundColor(.white)
                .frame(width: 26, height: 26)
                .background(Theme.grena)
                .clipShape(Circle())
            Text(text)
                .appFont(.subheadline)
                .foregroundColor(.white.opacity(0.9))
        }
    }

    private var actionsCard: some View {
        VStack(spacing: 10) {
            Button {
                pickerKind = .folder
            } label: {
                Label(sync.hasFolder ? "Trocar pasta" : "Escolher pasta do iCloud Drive",
                      systemImage: "folder.fill")
                    .appFont(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Theme.grena)
                    .foregroundColor(.white)
                    .cornerRadius(14)
            }
            if sync.hasFolder {
                Button {
                    sync.enabled = true
                    sync.syncNow()
                } label: {
                    Label("Sincronizar agora", systemImage: "arrow.triangle.2.circlepath")
                        .appFont(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Theme.card)
                        .foregroundColor(.white)
                        .cornerRadius(14)
                }
                if sync.enabled {
                    Button(role: .destructive) {
                        sync.disable()
                    } label: {
                        Label("Desligar sincronização", systemImage: "pause.circle")
                            .appFont(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Theme.card)
                            .cornerRadius(14)
                    }
                }
                Button(role: .destructive) {
                    sync.forgetFolder()
                } label: {
                    Label("Esquecer pasta", systemImage: "trash")
                        .appFont(.subheadline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(Theme.card)
                        .cornerRadius(14)
                }
            }
        }
    }

    private var backupCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Backup manual").appFont(.title3, weight: .bold).foregroundColor(.white)
            Text("Exporta um arquivo com treinos, histórico e preferências. Importar mescla sem apagar o que já tem.")
                .appFont(.footnote)
                .foregroundColor(.white.opacity(0.65))
            Button {
                backupURL = sync.makeBackupFile()
            } label: {
                Label("Gerar arquivo de backup", systemImage: "square.and.arrow.up")
                    .appFont(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Theme.card)
                    .foregroundColor(.white)
                    .cornerRadius(14)
            }
            if let backupURL = backupURL {
                ShareLink(item: backupURL) {
                    Label("Compartilhar backup", systemImage: "paperplane.fill")
                        .appFont(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Theme.accent)
                        .foregroundColor(.white)
                        .cornerRadius(14)
                }
            }
            Button {
                pickerKind = .importBackup
            } label: {
                Label("Importar backup", systemImage: "square.and.arrow.down")
                    .appFont(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(Theme.card)
                    .foregroundColor(.white)
                    .cornerRadius(14)
            }
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card)
        .cornerRadius(14)
    }

    private var limitsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("O que sincroniza").appFont(.title3, weight: .bold).foregroundColor(.white)
            Text("Sim: treinos e exercícios, histórico de sessões, cargas, fonte/tamanho, estilo do timer, intensidade do personal, links salvos de Apple Music/Spotify/YouTube e a imagem de capa.")
                .appFont(.subheadline)
                .foregroundColor(.white.opacity(0.9))
            Text("Não: a chave da IA (cola uma vez em cada aparelho, por segurança), arquivos de música importados e a biblioteca local da Apple de cada aparelho.")
                .appFont(.subheadline)
                .foregroundColor(.white.opacity(0.9))
            Text("Limites: só sincroniza com o app aberto ou ao voltar pra ele, precisa de internet e do iCloud Drive ligado na mesma conta Apple nos dois. Se os dois mudarem o mesmo treino ao mesmo tempo, vale a alteração mais recente daquele treino.")
                .appFont(.footnote)
                .foregroundColor(.white.opacity(0.65))
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card)
        .cornerRadius(14)
    }
}
