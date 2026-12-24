import Foundation
import AVFoundation
import Speech

// Escuta uma fala completa: transcreve ao vivo e considera que o Lucas
// terminou de falar após ~1,0s de silêncio (sem mudança na transcrição),
// ou no resultado final/erro do reconhecedor. Aí entrega o texto uma vez.
final class ContinuousListener: ObservableObject {
    @Published var isListening: Bool = false
    @Published var transcript: String = ""
    @Published var statusMessage: String = ""

    // Silêncio que encerra a fala. 1,0s responde bem antes que 1,8s;
    // configurável na tela de configuração da IA.
    var silenceInterval: TimeInterval = 1.0

    var onFinishedSpeaking: ((String) -> Void)?
    var onError: ((String) -> Void)?

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "pt-BR"))
    private var engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var silenceTimer: Timer?
    private var maxTimer: Timer?
    private var delivered = false

    func start() {
        guard !isListening else { return }
        delivered = false
        transcript = ""
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                guard let self = self else { return }
                if status != .authorized {
                    self.fail("Reconhecimento de voz não autorizado. Libera em Ajustes > Privacidade e Segurança > Reconhecimento de Fala.")
                    return
                }
                AVAudioSession.sharedInstance().requestRecordPermission { granted in
                    DispatchQueue.main.async {
                        if granted {
                            self.begin()
                        } else {
                            self.fail("Microfone não autorizado. Libera em Ajustes > Privacidade e Segurança > Microfone.")
                        }
                    }
                }
            }
        }
    }

    private func begin() {
        guard let recognizer = recognizer, recognizer.isAvailable else {
            fail("Reconhecimento de voz indisponível agora.")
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
            fail("Não consegui abrir o microfone.")
            stopInternal()
            return
        }
        isListening = true
        statusMessage = "Ouvindo... fala aí, monstro."

        task = recognizer.recognitionTask(with: req) { [weak self] result, error in
            guard let self = self else { return }
            if let result = result {
                let text = result.bestTranscription.formattedString
                DispatchQueue.main.async {
                    if text != self.transcript {
                        self.transcript = text
                        self.armSilenceTimer()
                    }
                    if result.isFinal {
                        self.deliver()
                    }
                }
            }
            if error != nil {
                DispatchQueue.main.async {
                    if self.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        self.fail("Não entendi nada, Lucas. Toca no microfone e fala de novo, perto do aparelho.")
                    } else {
                        self.deliver()
                    }
                }
            }
        }

        // Teto de segurança: 45s ouvindo no máximo por fala.
        maxTimer = Timer.scheduledTimer(withTimeInterval: 45, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            if self.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                self.fail("Não ouvi nada, Lucas. Conversa encerrada pra não gastar bateria.")
            } else {
                self.deliver()
            }
        }
    }

    private func armSilenceTimer() {
        silenceTimer?.invalidate()
        silenceTimer = Timer.scheduledTimer(withTimeInterval: silenceInterval, repeats: false) { [weak self] _ in
            self?.deliver()
        }
    }

    private func deliver() {
        guard !delivered else { return }
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        stop()
        if text.isEmpty {
            fail("Não entendi nada, Lucas. Toca no microfone e fala de novo.")
            return
        }
        delivered = true
        onFinishedSpeaking?(text)
    }

    private func fail(_ message: String) {
        stop()
        statusMessage = message
        onError?(message)
    }

    func stop() {
        stopInternal()
        isListening = false
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    private func stopInternal() {
        silenceTimer?.invalidate()
        silenceTimer = nil
        maxTimer?.invalidate()
        maxTimer = nil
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
