import AVFoundation

/// Short effects from promo/sound.py and the local cast recordings.
final class Sounds {
    static let shared = Sounds()
    static var names: [String] {
        var clips = ["tap", "tap2", "roll", "purr", "fall"] + Animal.allCases.compactMap { name(.meow, $0) }
        #if EMU
        clips += VoiceBook.lines.map(\.file)
        #endif
        return clips
    }

    static func name(_ a: Act, _ animal: Animal) -> String? {
        switch a {
        case .leftPaw, .bothPaws: return "tap"
        case .rightPaw: return "tap2"
        case .roll, .purr, .fall: return a.rawValue
        case .meow:
            #if EMU
            if animal == .emu { return nil } // Model chooses the recording from the pack.
            #endif
            return "voice-\(animal.rawValue)"
        default: return nil
        }
    }

    private let queue = DispatchQueue(label: "sounds", qos: .userInteractive)   // waking the speakers must never stall the cat
    private var players: [String: [AVAudioPlayer]] = [:]

    func play(_ n: String, volume: Double, owner: ObjectIdentifier? = nil) {
        queue.async {
            if !self.start(n, Float(volume), owner:owner) { NSLog("Unable to play sound %@", n) }
        }
    }
    /// For the tests: loads and plays every sound silently, and returns the ones that failed.
    func broken() -> [String] { queue.sync { Self.names.filter { n in autoreleasepool { !start(n, 0) } } } }

    #if EMU
    // The complete conversation is one continuous audio stream. Never retain
    // thousands of AVAudioPlayers or leave a pending reply after switching.
    private var voice: AVAudioPlayer?
    private var voiceOwner: ObjectIdentifier?
    func cancelVoice(ownedBy owner: ObjectIdentifier? = nil) {
        queue.async {
            if let owner, self.voiceOwner != owner { return }
            self.voice?.stop(); self.voice = nil; self.voiceOwner = nil
        }
    }

    static func voiceFile(_ name: String) -> URL? {
        guard let line = VoiceBook.byFile[name] else { return nil }
        return CharacterPack.active.root.appendingPathComponent("Voices/" + line.filename)
    }
    #endif

    private func start(_ n: String, _ volume: Float, owner: ObjectIdentifier? = nil) -> Bool {
        #if EMU
        if n.hasPrefix("voice-sekai-") {
            voice?.stop()
            guard let url = Self.voiceFile(n) else { return false }
            do {
                let p = try AVAudioPlayer(contentsOf: url)
                p.volume = volume
                voice = p; voiceOwner = owner
                return p.play()
            } catch { NSLog("Cannot play %@: %@", n, error.localizedDescription); return false }
        }
        #endif
        if players[n] == nil {
            guard let u = Bundle.main.url(forResource: n, withExtension: "wav", subdirectory: "Sounds") else { return false }
            do {
                players[n] = try (0..<(n.hasPrefix("tap") ? 4 : 1)).map { _ in try AVAudioPlayer(contentsOf: u) }
            } catch { NSLog("Could not load %@: %@", n, error.localizedDescription); return false }
        }
        guard let l = players[n], let p = l.first(where: { !$0.isPlaying }) ?? l.first else { return false }
        if p.isPlaying && l.count == 1 && p.currentTime < 0.45 { return true }
        p.currentTime = 0
        p.volume = volume
        return p.play()
    }
}
