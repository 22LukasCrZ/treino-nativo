import Foundation
import AVFoundation
import Speech
import AudioToolbox

// Prioridade da fala: conversa e fim de descanso passam na frente do
// incentivo automático. Incentivo nunca fala por cima de ninguém.
enum SpeechPriority: Int, Comparable {
    case low = 0      // incentivo automático do Personal ao vivo
    case normal = 1
    case high = 2     // conversa com a IA, fim de descanso, confirmações

    static func < (lhs: SpeechPriority, rhs: SpeechPriority) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

// Personal raiz: voz nativa pt-BR. Abaixa (duck) a música de outro
// app/processo enquanto fala, via sessão de áudio com .duckOthers.
// Fila de falas com prioridade: nada fala por cima de nada.
final class VoiceManager: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    private struct QueuedSpeech {
        var text: String
        var priority: SpeechPriority
    }

    private let synth = AVSpeechSynthesizer()
    @Published var isSpeaking: Bool = false

    private var pending: [QueuedSpeech] = []
    private var current: QueuedSpeech?
    private var currentUtterance: AVSpeechUtterance?
    // Chamados quando a fila inteira termina (voltar a ouvir na conversa).
    private var finishCallbacks: [() -> Void] = []
    // Cancelamentos que nós mesmos pedimos (interrupção por prioridade).
    private var expectedCancels: Int = 0

    override init() {
        super.init()
        synth.delegate = self
    }

    // Fala interrompendo o que for de prioridade menor ou igual.
    // Padrão alto: confirmações, fim de descanso e respostas diretas.
    func speak(_ text: String, priority: SpeechPriority = .high,
               onFinish: (() -> Void)? = nil) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let onFinish = onFinish { finishCallbacks.append(onFinish) }
        guard !clean.isEmpty else {
            if current == nil && pending.isEmpty { drainFinishCallbacks() }
            return
        }
        pending.removeAll { $0.priority <= priority }
        if let cur = current, cur.priority <= priority {
            interruptCurrent()
        }
        pending.insert(QueuedSpeech(text: clean, priority: priority), at: 0)
        startNextIfIdle()
    }

    // Enfileira sem interromper fala de prioridade maior/igual.
    // Se o que está falando é incentivo (baixo) e isto é conversa
    // (alto), interrompe o incentivo pra responder na hora.
    // onAllFinished só dispara quando a fila inteira termina.
    func speakQueued(_ text: String, priority: SpeechPriority = .high,
                     onAllFinished: (() -> Void)? = nil) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let onAllFinished = onAllFinished { finishCallbacks.append(onAllFinished) }
        guard !clean.isEmpty else {
            if current == nil && pending.isEmpty { drainFinishCallbacks() }
            return
        }
        if let cur = current, cur.priority < priority {
            pending.removeAll { $0.priority < priority }
            interruptCurrent()
        }
        pending.append(QueuedSpeech(text: clean, priority: priority))
        pending.sort { $0.priority > $1.priority }
        startNextIfIdle()
    }

    // Incentivo automático: só fala se estiver tudo quieto.
    // Se já tem fala ou fila, descarta (incentivo velho não serve).
    func speakEncouragement(_ text: String) {
        guard current == nil, pending.isEmpty else { return }
        speakQueued(text, priority: .low)
    }

    var isBusy: Bool { current != nil || !pending.isEmpty }

    // Para só o incentivo (ex.: Lucas abriu a conversa por voz).
    func stopEncouragement() {
        pending.removeAll { $0.priority == .low }
        if current?.priority == .low {
            interruptCurrent()
            startNextIfIdle()
        }
    }

    func stop() {
        pending.removeAll()
        finishCallbacks.removeAll()
        current = nil
        currentUtterance = nil
        if synth.isSpeaking {
            expectedCancels += 1
            synth.stopSpeaking(at: .immediate)
        }
        isSpeaking = false
        LocalMusicPlayer.shared.setDucked(false)
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    private func interruptCurrent() {
        current = nil
        currentUtterance = nil
        if synth.isSpeaking {
            expectedCancels += 1
            synth.stopSpeaking(at: .immediate)
        }
        isSpeaking = false
    }

    private func startNextIfIdle() {
        guard current == nil, !pending.isEmpty else { return }
        let next = pending.removeFirst()
        current = next
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.duckOthers])
        try? session.setActive(true, options: [])
        let utterance = AVSpeechUtterance(string: next.text)
        utterance.voice = AVSpeechSynthesisVoice(language: "pt-BR")
        utterance.rate = 0.52
        utterance.pitchMultiplier = 0.9
        utterance.volume = 1.0
        currentUtterance = utterance
        isSpeaking = true
        LocalMusicPlayer.shared.setDucked(true)
        synth.speak(utterance)
    }

    private func utteranceEnded(_ utterance: AVSpeechUtterance, cancelled: Bool) {
        if cancelled && expectedCancels > 0 {
            expectedCancels -= 1
            return
        }
        // Só avança se é a fala atual (ignora callbacks atrasados).
        guard utterance === currentUtterance else { return }
        current = nil
        currentUtterance = nil
        if pending.isEmpty {
            isSpeaking = false
            LocalMusicPlayer.shared.setDucked(false)
            try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
            drainFinishCallbacks()
        } else {
            startNextIfIdle()
        }
    }

    private func drainFinishCallbacks() {
        let callbacks = finishCallbacks
        finishCallbacks.removeAll()
        callbacks.forEach { $0() }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { self.utteranceEnded(utterance, cancelled: false) }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { self.utteranceEnded(utterance, cancelled: true) }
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
