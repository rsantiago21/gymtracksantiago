// Pitidos y voz de los avisos (descanso, apnea) con la app abierta.
//
// Cómo trata la música de otras apps (Spotify, Apple Music…):
//  - En reposo la app usa la sesión "ambient": lo que suene se mezcla y
//    nunca pausa la música.
//  - Justo antes de un pitido o una frase, cambia a "playback" con
//    .duckOthers: la música BAJA de volumen, suena el aviso, y al terminar
//    la sesión se apaga con .notifyOthersOnDeactivation para que la música
//    vuelva a su volumen. Nunca se pausa.
//  - hold(true) deja sonando un silencio mezclado con la música para que la
//    app siga despierta con la pantalla bloqueada y pueda avisar ahí también
//    (Ajustes, "Sonido con pantalla bloqueada").
import AVFoundation
import Foundation
import UIKit

final class CueAudio: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = CueAudio()

    struct Tone {
        var delay: Double      // segundos desde el inicio
        var frequency: Double  // Hz
        var length: Double     // segundos
    }

    private let session = AVAudioSession.sharedInstance()
    private let synth = AVSpeechSynthesizer()
    private var player: AVAudioPlayer?
    private var releaseWork: DispatchWorkItem?
    private let clips = VoiceClips()
    private let clipsQueue = DispatchQueue(label: "gymtrack.voz", qos: .userInitiated)
    private var voicePlayer: AVAudioPlayer?
    private var turn = 0                     // la última frase pedida; las anteriores se sueltan
    private var tonesEnd = Date.distantPast  // la voz espera a que terminen los pitidos
    private var ducking = false
    private var holder: AVAudioPlayer?       // el silencio de hold()
    private var holders = Set<String>()      // quién lo pidió: el descanso no apaga el de una carrera

    // Los tres pitidos del fin de descanso, los mismos de la web.
    static let restTones: [Tone] = [.init(delay: 0, frequency: 880, length: 0.18), .init(delay: 0.25, frequency: 880, length: 0.18),
                                    .init(delay: 0.5, frequency: 1320, length: 0.18)]

    override init() {
        super.init()
        synth.delegate = self
        // Si iOS no avisó que la llamada terminó, se retoma al volver a la app.
        NotificationCenter.default.addObserver(self, selector: #selector(onActive), name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(
            self, selector: #selector(onInterruption(_:)),
            name: AVAudioSession.interruptionNotification, object: session
        )
    }

    // Sesión de reposo: mezclar, no bajar ni pausar.
    func configureIdle() {
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
    }

    // ---- Seguir despierta con la pantalla bloqueada ----
    func hold(_ on: Bool, for who: String) {
        DispatchQueue.main.async {
            if on { self.holders.insert(who) } else { self.holders.remove(who) }
            if self.holders.isEmpty {
                guard let h = self.holder else { return }
                self.holder = nil
                h.stop()
                if !self.ducking { self.release() }
                return
            }
            guard on else { return }
            self.keepAwake()
        }
    }
    // Pone el silencio si alguien lo necesita y no está sonando.
    private func keepAwake() {
        guard !holders.isEmpty else { return }
        if holder == nil {
            let (wav, _) = Self.makeWAV(tones: [Tone(delay: 0, frequency: 0, length: 1)], volume: 0)
            guard let p = try? AVAudioPlayer(data: wav) else { return }
            p.numberOfLoops = -1
            holder = p
        } else if holder?.isPlaying == true { return }
        if !ducking { startHolder() }
    }
    private func startHolder() {
        try? session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? session.setActive(true)
        holder?.play()
    }
    private func release() {
        try? session.setActive(false, options: [.notifyOthersOnDeactivation])
        configureIdle()
    }

    // ---- Pitidos ----
    func playTones(_ tones: [Tone], volume: Double) {
        guard !tones.isEmpty else { return }
        let (wav, duration) = Self.makeWAV(tones: tones, volume: min(max(volume, 0), 1))
        DispatchQueue.main.async {
            self.beginDuck()
            do {
                let p = try AVAudioPlayer(data: wav)
                p.volume = 1
                p.prepareToPlay()
                p.play()
                self.player = p
            } catch {
                self.player = nil
            }
            self.tonesEnd = Date().addingTimeInterval(duration)
            self.endDuck(after: duration + 0.35)
        }
    }

    // ---- Voz ----
    // Las frases grabadas (VoiceClips); si a una le falta algo, la voz del iPhone.
    func speak(_ text: String, language: String, rate: Double) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        DispatchQueue.main.async {
            guard MainActor.assumeIsolated({ Voice.on }) else { return }   // silenciada en Ajustes
            let who = MainActor.assumeIsolated { Voice.who }
            self.turn += 1
            let turn = self.turn
            self.hush()
            self.beginDuck()
            self.clipsQueue.async {
                let wav = self.clips.samples(clean, who).map { Self.wav($0, rate: VoiceClips.rate) }
                DispatchQueue.main.async {
                    guard turn == self.turn else { return }
                    if let wav, self.play(wav) { self.tell("Voz grabada, \(who.rawValue)"); return }
                    self.tell("Voz del iPhone")
                    self.speakPhone(clean, language: language, rate: rate)
                }
            }
        }
    }
    private func play(_ wav: Data) -> Bool {
        guard let p = try? AVAudioPlayer(data: wav), p.prepareToPlay() else { return false }
        beginDuck()
        let wait = max(0, tonesEnd.timeIntervalSinceNow + 0.05)
        guard wait > 0 ? p.play(atTime: p.deviceCurrentTime + wait) : p.play() else { return false }
        voicePlayer = p
        endDuck(after: wait + p.duration + 0.25)
        return true
    }
    private func speakPhone(_ text: String, language: String, rate: Double) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: language)
            ?? AVSpeechSynthesisVoice(language: "es-MX")
        utterance.rate = min(AVSpeechUtteranceMaximumSpeechRate,
                             AVSpeechUtteranceDefaultSpeechRate * Float(rate))
        utterance.volume = 1
        synth.speak(utterance)
    }
    // En las pruebas no se oye nada: se escribe en la pantalla qué voz habló (Recorrido.swift).
    private func tell(_ what: String) {
        guard ProcessInfo.processInfo.environment["GYMTRACK_VOZ"] != nil else { return }
        MainActor.assumeIsolated { Router.shared.say(what) }
    }
    private func hush() {
        voicePlayer?.stop()
        voicePlayer = nil
        if synth.isSpeaking { synth.stopSpeaking(at: .immediate) }
    }

    func stopSpeaking() {
        DispatchQueue.main.async {
            self.turn += 1
            self.hush()
            self.endDuck(after: 0.2)
        }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { self.endDuck(after: 0.25) }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { self.endDuck(after: 0.25) }
    }

    // ---- Bajar y subir la música ----
    private func beginDuck() {
        releaseWork?.cancel()
        releaseWork = nil
        guard !ducking else { return }
        do {
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers, .duckOthers])
            try session.setActive(true)
            ducking = true
        } catch {
            // Si no se puede bajar, por lo menos mezclar.
            configureIdle()
            try? session.setActive(true)
        }
    }

    private func endDuck(after seconds: Double) {
        releaseWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if self.synth.isSpeaking || (self.player?.isPlaying ?? false) || (self.voicePlayer?.isPlaying ?? false) {
                self.endDuck(after: 0.3)   // todavía suena algo: esperar un poco más
                return
            }
            self.player = nil
            self.voicePlayer = nil
            self.ducking = false
            self.holder?.pause()               // apagar la sesión es lo que devuelve el volumen a la música
            self.release()
            if self.holder != nil { self.startHolder() }
        }
        releaseWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, seconds), execute: work)
    }

    @objc private func onActive() { DispatchQueue.main.async { self.keepAwake() } }
    @objc private func onInterruption(_ note: Notification) {
        // Llamada u otra app: soltar todo. Al terminar vuelve solo el silencio, para que
        // una carrera o una apnea sigan avisando con la pantalla bloqueada.
        let began = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt) == AVAudioSession.InterruptionType.began.rawValue
        DispatchQueue.main.async {
            guard began else { self.keepAwake(); return }
            self.releaseWork?.cancel()
            self.player?.stop()
            self.player = nil
            self.turn += 1
            self.hush()
            self.holder?.stop()
            self.holder = nil
            self.ducking = false
            self.configureIdle()
        }
    }

    // ---- WAV de 16 bits con los pitidos (mismo sonido que la web) ----
    static func makeWAV(tones: [Tone], volume: Double) -> (Data, Double) {
        let rate = 44_100.0
        let duration = tones.map { $0.delay + $0.length }.max() ?? 0
        let total = Int((duration + 0.05) * rate)
        var samples = [Float](repeating: 0, count: max(total, 1))
        for tone in tones {
            let start = Int(tone.delay * rate)
            let count = Int(tone.length * rate)
            for i in 0..<max(count, 0) {
                let index = start + i
                guard index >= 0, index < samples.count else { continue }
                let t = Double(i) / rate
                // Subida de 15 ms y bajada de 40 ms: sin "clics".
                let env = min(1, t / 0.015, max(0, (tone.length - t) / 0.04))
                samples[index] += Float(sin(2 * .pi * tone.frequency * t) * volume * env)
            }
        }
        return (wav(samples, rate: rate), duration)
    }
    static func wav(_ samples: [Float], rate: Double) -> Data {
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            var v = value.littleEndian
            withUnsafeBytes(of: &v) { data.append(contentsOf: $0) }
        }
        let byteCount = samples.count * 2
        data.append(contentsOf: Array("RIFF".utf8)); append(UInt32(36 + byteCount))
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8)); append(UInt32(16)); append(UInt16(1)); append(UInt16(1))
        append(UInt32(rate)); append(UInt32(rate * 2)); append(UInt16(2)); append(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); append(UInt32(byteCount))
        for s in samples {
            let clipped = max(-1, min(1, s))
            append(Int16(clipped * Float(Int16.max)))
        }
        return data
    }
}
