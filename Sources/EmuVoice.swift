#if EMU
import Foundation

/// A preference is resolved only once per double-click. A duet picks a
/// complete conversation, never two independently shuffled halves.
enum EmuVoiceMode: Hashable {
    case random
    case fixed(VoiceLine)
    case duet(Int, String?)

    init?(saved: String, for number: Int) {
        if saved == "random" { self = .random; return }
        if let clip = VoiceBook.solos(number).first(where: { $0.key == saved }) {
            self = .fixed(clip); return
        }
        let parts = saved.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0] == "duet", let p = Int(parts[1]), p > 0 else { return nil }
        let lines = VoiceBook.dialogue(number, p)
        guard !lines.isEmpty && (parts[2] == "random" || lines.contains { $0.key == parts[2] }) else { return nil }
        self = .duet(p, parts[2] == "random" ? nil : String(parts[2]))
    }
    var rawValue: String {
        switch self {
        case .random: return "random"
        case .fixed(let voice): return voice.key
        case .duet(let id, let key): return "duet-\(id)-\(key ?? "random")"
        }
    }
    func pick(for number: Int) -> VoiceLine {
        switch self {
        case .random: return VoiceBook.solos(number).randomElement()!
        case .fixed(let voice):
            precondition(voice.number == number)
            return voice
        case .duet(let partner, let key):
            let takes = VoiceBook.dialogue(number, partner)
            if let key { return takes.first { $0.key == key }! }
            return takes.randomElement()!
        }
    }
}
#endif
