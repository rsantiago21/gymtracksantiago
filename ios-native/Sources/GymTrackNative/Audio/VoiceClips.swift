// Las voces grabadas (Santiago, 2 ene: no le gustaba la voz de robot y eligió dos, una
// mujer y un hombre). Son los mismos archivos de la web (assets/voz): los pedazos en MP3
// uno detrás del otro, y un índice con el lugar de cada uno. Acá se juntan los de una
// frase en un solo audio. Para grabar más: scripts/voz.
import AVFoundation
import GymTrackCore

// Solo se usa desde la fila de CueAudio: una frase a la vez.
final class VoiceClips {
    enum Who: String, CaseIterable { case mujer, hombre }
    // Al cambiar un archivo, cambiarle el número (y en js/core/voice-clips.js).
    private static func file(_ w: Who) -> String { w.rawValue + "-1" }

    private struct Pack { var clips: [String: [Int]], data: Data }
    private var packs: [Who: Pack] = [:]
    private var decoded: [String: [Float]] = [:]
    static let rate = 24_000.0

    private func pack(_ w: Who) -> Pack? {
        if let p = packs[w] { return p }
        guard let dir = Bundle.main.url(forResource: "voz", withExtension: nil),
              let j = try? Data(contentsOf: dir.appendingPathComponent(Self.file(w) + ".json")),
              let clips = try? JSONDecoder().decode([String: [Int]].self, from: j),
              let data = try? Data(contentsOf: dir.appendingPathComponent(Self.file(w) + ".bin"), options: .mappedIfSafe) else { return nil }
        let p = Pack(clips: clips, data: data)
        packs[w] = p
        return p
    }

    // La frase entera; nil si algún pedazo no está grabado.
    func samples(_ text: String, _ w: Who) -> [Float]? {
        guard let p = pack(w), let keys = VoicePieces.of(text, has: { p.clips[$0] != nil }) else { return nil }
        var out: [Float] = []
        for k in keys {
            let id = w.rawValue + k
            if decoded[id] == nil {
                guard let at = p.clips[k], at.count == 2, at[0] + at[1] <= p.data.count, let s = Self.decode(p.data.subdata(in: at[0]..<(at[0] + at[1]))) else { return nil }
                decoded[id] = s
            }
            out += decoded[id] ?? []
        }
        return out
    }

    // AVAudioFile solo lee de un archivo.
    private static func decode(_ mp3: Data) -> [Float]? {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("voz-\(UUID().uuidString).mp3")
        defer { try? FileManager.default.removeItem(at: u) }
        guard (try? mp3.write(to: u)) != nil, let f = try? AVAudioFile(forReading: u), f.length > 0, f.processingFormat.sampleRate == rate,
              let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length)),
              (try? f.read(into: b)) != nil, let c = b.floatChannelData, b.frameLength > 0 else { return nil }
        return Array(UnsafeBufferPointer(start: c[0], count: Int(b.frameLength)))
    }
}
