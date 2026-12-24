import SwiftUI

@main
struct TreinoApp: App {
    @StateObject private var store = Store()
    @StateObject private var music = MusicManager()
    @StateObject private var voice = VoiceManager()
    @StateObject private var fonts = FontSettings()
    @StateObject private var timerSettings = RestTimerSettings()
    @StateObject private var personalSettings = PersonalSettings()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(store)
                .environmentObject(music)
                .environmentObject(voice)
                .environmentObject(fonts)
                .environmentObject(timerSettings)
                .environmentObject(personalSettings)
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
