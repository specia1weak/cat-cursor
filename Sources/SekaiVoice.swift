#if EMU
import Foundation

/// One file holds an entire exchange. All offsets count 44.1 kHz sample frames.
struct VoiceLine: Decodable, Hashable {
    struct Motion: Decodable {
        let start: Float
        let offsetFrames: Int
        let until: [Float]
        let tiles: [UInt8]
    }
    let number, partner: Int
    let key: String
    let frames, lead, reply: Int
    let mouth: [UInt8]
    let motion: Motion?
    let captions, titles: [String:String]?
    var file: String { "voice-sekai-\(number)-\(partner)-\(key)" }
    var filename: String { file + (paired ? ".m4a" : ".wav") }
    var duration: Float { Float(frames) / 44100 }
    var guestStart: Float { Float(reply) / 44100 }
    var leadEnd: Float { Float(lead) / 44100 }
    var paired: Bool { partner != 0 }
    var caption: String? { captions.flatMap(CharacterPack.localized) }
    var label: String {
        if let title = titles.flatMap(CharacterPack.localized) ?? caption { return title }
        let index = ["f1","f2","s1","s2"].firstIndex(of: key).map { String($0 + 1) } ?? key
        return L("sekai.take", ["number": index]) + String(format: " · %.1fs", duration)
    }

    func validate(_ ids: Set<Int>) throws {
        let invalid = PackError("Invalid character, key or timing in \(file).")
        guard ids.contains(number), number != partner, key != "random",
              key.wholeMatch(of: #/[A-Za-z0-9_]{1,48}/#) != nil,
              (1...44100*600).contains(frames), (1...frames).contains(lead) else { throw invalid }
        if paired {
            guard ids.contains(partner), reply == lead + 4410, frames > reply else { throw invalid }
        } else {
            guard reply == 0, lead == frames else { throw invalid }
        }
        if let m = motion {
            guard !paired, mouth.isEmpty, m.start >= 0, m.start + 0.08 < duration,
                  (0...44100*600).contains(m.offsetFrames), m.until.allSatisfy({ $0 > 0 }),
                  zip(m.until, m.until.dropFirst()).allSatisfy({ $0 < $1 }),
                  m.tiles.count == m.until.count + 1, m.tiles.allSatisfy({ $0 < 16 }) else { throw invalid }
        } else {
            guard mouth.count == (frames + 1469) / 1470, mouth.allSatisfy({ $0 < 16 }) else { throw invalid }
        }
    }
    func speaking(_ id: Int, at t: Float) -> Bool {
        if id == number { return t >= 0 && t < leadEnd }
        return paired && id == partner && t >= guestStart && t < duration
    }
    func lift(_ t: Float) -> Float {
        if let m = motion {
            return sin(.pi * clamp01((t - m.start) / (duration - m.start - 0.08)))
        }
        let second = paired && t >= guestStart
        let start = second ? guestStart : 0
        let length = (second ? duration : leadEnd) - start
        return sin(.pi * clamp01((t - start) / min(1.35, length * 0.9)))
    }
    func tile(_ t: Float) -> Float {
        if let m = motion {
            let time = t + Float(m.offsetFrames) / 44100
            return Float(m.tiles[m.until.firstIndex { time < $0 } ?? m.until.count])
        }
        let i = Int(t * 30)
        return mouth.indices.contains(i) && t >= 0 && t < duration ? Float(mouth[i]) : 5
    }
    func hash(into hasher: inout Hasher) { hasher.combine(file) }
    static func == (a: Self, b: Self) -> Bool { a.number == b.number && a.partner == b.partner && a.key == b.key }
}

/// Index only metadata. Audio players are allocated for the selected line on demand.
enum VoiceBook {
    static let lines = CharacterPack.active.lines
    static let byFile = Dictionary(uniqueKeysWithValues: lines.map { ($0.file, $0) })
    private static let byRole = Dictionary(grouping: lines, by: \.number).mapValues {
        Dictionary(grouping: $0, by: \.partner)
    }
    static let featured = solos(CharacterPack.featured)
    static let defaultTake = featured[0]
    static func solos(_ n: Int) -> [VoiceLine] {
        guard let takes = byRole[n]?[0] else { preconditionFailure("Missing solo takes for \(n)") }
        return takes
    }
    static func dialogue(_ n: Int, _ p: Int) -> [VoiceLine] { byRole[n]?[p] ?? [] }
    static func partners(_ n: Int) -> [SekaiCharacter] {
        let cast = SekaiCharacter.all.filter { byRole[n]?[$0.id] != nil }
        let group = SekaiCharacter.named(n).group
        return cast.filter { $0.group == group } + cast.filter { $0.group != group }
    }
}
#endif
