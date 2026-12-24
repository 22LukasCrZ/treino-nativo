import Foundation
import AVFoundation
import Speech
import AudioToolbox

// Personal raiz: voz nativa pt-BR. Abaixa (duck) a música de outro
// app/processo enquanto fala, via sessão de áudio com .duckOthers.
final class VoiceManager: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    private let synth = AVSpeechSynthesizer()
    @Published var isSpeaking: Bool = false
    private var onFinish: (() -> Void)?

    override init() {
        super.init()
        synth.delegate = self
    }

    func speak(_ text: String, onFinish: (() -> Void)? = nil) {
        self.onFinish = onFinish
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.duckOthers])
        try? session.setActive(true, options: [])
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "pt-BR")
        utterance.rate = 0.52
        utterance.pitchMultiplier = 0.9
        utterance.volume = 1.0
        isSpeaking = true
        synth.speak(utterance)
    }

    func stop() {
        synth.stopSpeaking(at: .immediate)
        finishAudio()
    }

    private func finishAudio() {
        isSpeaking = false
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
        let callback = onFinish
        onFinish = nil
        callback?()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { self.finishAudio() }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { self.finishAudio() }
    }

    func beepAndVibrate() {
        AudioServicesPlaySystemSound(1005)
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
    }
}

// Comandos de voz simples durante o treino (Speech framework nativo).
// Uso: tocar no microfone, falar "feito", "próxima", "pausa música"
// ou "continua música". Ouve por até ~6 segundos e para sozinho.
final class CommandListener: ObservableObject {
    @Published var isListening: Bool = false
    @Published var lastHeard: String = ""
    @Published var statusMessage: String = ""

    var onCommand: ((String) -> Void)?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "pt-BR"))
    private var engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var stopTimer: Timer?

    func start() {
        guard !isListening else { return }
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if status != .authorized {
                    self.statusMessage = "Reconhecimento de voz não autorizado. Libera em Ajustes > Privacidade e Segurança > Reconhecimento de Fala."
                    return
                }
                AVAudioSession.sharedInstance().requestRecordPermission { granted in
                    DispatchQueue.main.async {
                        if granted {
                            self.beginListening()
                        } else {
                            self.statusMessage = "Microfone não autorizado. Libera em Ajustes > Privacidade e Segurança > Microfone."
                        }
                    }
                }
            }
        }
    }

    private func beginListening() {
        guard let recognizer = recognizer, recognizer.isAvailable else {
            statusMessage = "Reconhecimento de voz indisponível agora."
            return
        }
        stopInternal()
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
        try? session.setActive(true, options: .notifyOthersOnDeactivation)

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        request = req

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            req.append(buffer)
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            statusMessage = "Não consegui abrir o microfone."
            stopInternal()
            return
        }
        isListening = true
        statusMessage = "Ouvindo... fala aí, monstro."

        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            guard let self = self else { return }
            if let result = result {
                let text = result.bestTranscription.formattedString.lowercased()
                DispatchQueue.main.async {
                    self.lastHeard = text
                    if let command = self.matchCommand(text) {
                        self.stop()
                        self.onCommand?(command)
                    }
                }
            }
            if error != nil {
                DispatchQueue.main.async { self.stop() }
            }
        }

        stopTimer = Timer.scheduledTimer(withTimeInterval: 6, repeats: false) { [weak self] _ in
            self?.stop()
        }
    }

    private func matchCommand(_ text: String) -> String? {
        if text.contains("feito") || text.contains("próxima") || text.contains("proxima") || text.contains("acabei") {
            return "feito"
        }
        if text.contains("pausa") || text.contains("para a música") || text.contains("para a musica") {
            return "pausa_musica"
        }
        if text.contains("continua") || text.contains("toca") || text.contains("volta a música") || text.contains("volta a musica") {
            return "continua_musica"
        }
        return nil
    }

    func stop() {
        stopInternal()
        isListening = false
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    private func stopInternal() {
        stopTimer?.invalidate()
        stopTimer = nil
        if engine.isRunning {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        request?.endAudio()
        task?.cancel()
        request = nil
        task = nil
    }
}
