// El interruptor de la voz (Santiago, 2 ene: poder silenciarla). Es uno solo para toda
// la app: Ajustes › Voz. Apagada no habla nada (descanso, apnea, correr, tutorial) y
// quedan los pitidos y la vibración. Va con la cuenta (voiceCues), igual que en la web
// (js/core/voice.js). Apnea y Correr tienen además su propio interruptor.
import GymTrackCore
import SwiftUI

@MainActor
enum Voice {
    static var on: Bool { Store.shared.settings.voiceCues }
    static func set(_ on: Bool) {
        if !on { CueAudio.shared.stopSpeaking() }
        if on != Self.on { Store.shared.setSettings { $0["voiceCues"] = .bool(on) } }
    }
    // Quién habla. Se oye al elegirla.
    static var who: VoiceClips.Who { VoiceClips.Who(rawValue: Store.shared.settings.voiceWho) ?? .mujer }
    static func setWho(_ w: VoiceClips.Who) {
        Store.shared.setSettings { $0["voiceWho"] = .string(w.rawValue) }
        CueAudio.shared.speak("Descanso terminado. Siguiente serie", language: "es-ES", rate: 1.05)
    }
    // Con el interruptor propio de cada pantalla. Encender la voz ahí la enciende en la app.
    static var apnea: Bool { on && ApneaStore.shared.data.prefs.voice }
    static func setApnea(_ v: Bool) {
        set(v)
        if v, !ApneaStore.shared.data.prefs.voice { ApneaStore.shared.update { $0.prefs.voice = true } }
    }
    static var run: Bool { on && RutasPrefs.shared.runVoice }
    static func setRun(_ v: Bool) {
        set(v)
        if v { RutasPrefs.shared.runVoice = true }
    }
}

// El parlante de las pantallas que hablan: un toque la calla, otro la vuelve.
struct VoiceButton: View {
    enum Place { case apnea, run }
    let place: Place
    @Environment(\.pal) private var pal
    @ObservedObject private var store = Store.shared
    @ObservedObject private var apnea = ApneaStore.shared
    @ObservedObject private var prefs = RutasPrefs.shared
    var body: some View {
        let on = place == .apnea ? Voice.apnea : Voice.run
        Button {
            Haptics.tap()
            if place == .apnea { Voice.setApnea(!on) } else { Voice.setRun(!on) }
        } label: {
            Image(systemName: on ? "speaker.wave.2.fill" : "speaker.slash.fill").font(.body.weight(.semibold))
                .foregroundStyle(on ? pal.accent : pal.muted).frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel(on ? "Apagar la voz" : "Encender la voz")
    }
}
