import SwiftUI

@main
struct TreinoApp: App {
    @StateObject private var store: Store
    @StateObject private var music = MusicManager()
    @StateObject private var voice = VoiceManager()
    @StateObject private var fonts: FontSettings
    @StateObject private var timerSettings: RestTimerSettings
    @StateObject private var personalSettings: PersonalSettings
    @StateObject private var sync: SyncEngine
    @StateObject private var cover = CoverSettings.shared

    init() {
        let store = Store()
        let fonts = FontSettings()
        let timerSettings = RestTimerSettings()
        let personalSettings = PersonalSettings()
        _store = StateObject(wrappedValue: store)
        _fonts = StateObject(wrappedValue: fonts)
        _timerSettings = StateObject(wrappedValue: timerSettings)
        _personalSettings = StateObject(wrappedValue: personalSettings)
        _sync = StateObject(wrappedValue: SyncEngine(
            store: store, fonts: fonts,
            timerSettings: timerSettings, personalSettings: personalSettings,
            cover: CoverSettings.shared))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(music)
                .environmentObject(voice)
                .environmentObject(fonts)
                .environmentObject(timerSettings)
                .environmentObject(personalSettings)
                .environmentObject(sync)
                .environmentObject(cover)
                .preferredColorScheme(.dark)
        }
    }
}

enum Theme {
    static let background = Color(red: 0.04, green: 0.05, blue: 0.14)
    static let card = Color(red: 0.09, green: 0.11, blue: 0.24)
    static let grena = Color(red: 0.55, green: 0.08, blue: 0.22)
    static let accent = Color(red: 0.15, green: 0.45, blue: 1.0)
    static let green = Color(red: 0.25, green: 0.9, blue: 0.45)
}
