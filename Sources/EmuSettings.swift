#if EMU
import SwiftUI

enum EmuExpression: String, Codable, CaseIterable {
    case auto, smile, wink, stars, happy, surprise
    var tile: V2? {
        switch self {
        case .auto: return nil
        case .smile: return V2(0,6)
        case .wink: return V2(23,7)
        case .stars: return V2(29,7)
        case .happy: return V2(7,6)
        case .surprise: return V2(27,3)
        }
    }
}

struct EmuSettings: View {
    @ObservedObject var model: Model
    @Binding var tab: Int
    let audition: () -> Void
    @State private var faces = [EmuExpression:NSImage]()
    private func loadFaces(for style: Style) {
        var previews = [EmuExpression:NSImage]()
        for e in EmuExpression.allCases where e != .auto {
            var preview = style
            preview.expression = e
            previews[e] = Still.head(preview, px:96).map { NSImage(cgImage:$0, size:NSSize(width:46,height:46)) }
        }
        faces = previews
    }
    private var items: [Tiles.Item] {
        EmuExpression.allCases.map { e in
            return Tiles.Item(id:e.rawValue, label:L("emu." + e.rawValue),
                   symbol:e == .auto ? "sparkles" : nil,
                   picture:faces[e], on:(model.current.expression ?? .auto) == e,
                   pick:{ model.edit { $0.expression = e == .auto ? nil : e } })
        }
    }
    var body: some View {
        let s = model.current, look = model.look
        VStack(spacing:8) {
            HStack(spacing:6) {
                forTab(0,"tab.style","face.smiling")
                forTab(5,"tab.cursor","cursorarrow")
            }
            ScrollView {
                if tab == 5 { CursorSettings(model:model).padding(14) }
                else {
                    VStack(alignment:.leading,spacing:14) {
                        Tiles(label:L("emu.expression"),look:look,tint:s.expression == nil || s.expression == .auto ? look.ink : look.accent,items:items,across:3)
                        VoiceControls(model:model, number:s.characterID, audition:audition).id(s.characterID)
                        Text(L("edit.name")).font(.system(size:12.5,weight:.semibold))
                        TextField("", text:Binding(get:{model.current.title},set:{name in model.edit { $0.name = name }}))
                            .textFieldStyle(.plain).padding(9).background(.white,in:RoundedRectangle(cornerRadius:9))
                        StyleEditor(model:model,tab:4)
                    }.padding(14)
                }
            }.id(tab).background(RoundedRectangle(cornerRadius:16).fill(look.card))
        }.onChange(of: s.characterID, initial: true) { _, _ in loadFaces(for: s) }
    }
    private func forTab(_ index: Int, _ key: String, _ icon: String) -> some View {
        let selected = (index == 5) == (tab == 5)
        return Button { tab = index } label: {
            Label(L(key),systemImage:icon).font(.system(size:13,weight:.semibold))
                .frame(maxWidth:.infinity).frame(height:44)
                .foregroundStyle(selected ? model.look.ink : .black)
                .background(RoundedRectangle(cornerRadius:14).fill(selected ? model.look.accent : model.look.card))
        }.buttonStyle(.plain)
    }
}

/// Changing characters only refreshes the controls. Audition is triggered by a
/// user selection in the controls, never by a view refresh or a relaunch.
private struct VoiceControls: View {
    @ObservedObject var model: Model
    let number: Int
    let audition: () -> Void

    private func select(_ value: EmuVoiceMode) {
        guard model.current.characterID == number else { return }
        model.chooseVoice(value, for: number)
        audition()
    }
    var body: some View {
        let mode = model.mode(number), partners = VoiceBook.partners(number)
        let paired = partners.count > 0 && mode != model.soloMode(number)
        VStack(spacing: 5) {
            HStack(spacing: 8) {
                Text(L("emu.voice")).font(.system(size:12.5,weight:.semibold))
                if !partners.isEmpty {
                    Picker("", selection: Binding(get: { paired }, set: { pair in
                        let preferred = SekaiCharacter.named(number).preferredPartner
                        let first = partners.first(where: { $0.id == preferred }) ?? partners[0]
                        select(pair ? (model.lastDuet(number) ?? .duet(first.id, nil)) : model.soloMode(number))
                    })) {
                        Text(L("sekai.solo")).tag(false)
                        Text(L("sekai.duet")).tag(true)
                    }.labelsHidden().pickerStyle(.segmented)
                } else { Spacer() }
                let title = L(model.voiceEnabled ? "sekai.preview" : "sekai.unmute")
                Button {
                    if !model.voiceEnabled { model.voiceEnabled = true }
                    audition()
                } label: {
                    Image(systemName: model.voiceEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .frame(width:30,height:30).foregroundStyle(model.look.ink)
                        .background(Circle().fill(model.look.accent))
                }.buttonStyle(.plain).accessibilityLabel(title).help(title)
            }
            if case .duet(let other, let key) = mode {
                HStack(spacing: 6) {
                    Image(nsImage: SekaiCharacter.named(other).portrait).resizable().frame(width: 30, height: 30)
                        .background(.white).clipShape(Circle())
                    Picker(L("sekai.partner"), selection:Binding(get:{ other }, set:{ select(.duet($0, nil)) })) {
                        ForEach(partners) { partner in Text(partner.name).tag(partner.id) }
                    }.labelsHidden().frame(maxWidth: .infinity)
                    Picker(L("sekai.duet"), selection:Binding(get:{ key ?? "random" }, set:{
                        select(.duet(other, $0 == "random" ? nil : $0))
                    })) {
                        Text(L("sekai.randomLine")).tag("random")
                        ForEach(VoiceBook.dialogue(number, other), id: \.key) { line in
                            Text(line.label).tag(line.key)
                        }
                    }.labelsHidden().frame(maxWidth: .infinity)
                }
            } else {
                Picker(L("emu.voice"), selection:Binding(get:{ model.soloMode(number) }, set: select)) {
                    Text(L("emu.clip.random")).tag(EmuVoiceMode.random)
                    ForEach(VoiceBook.solos(number), id: \.self) { voice in
                        Text(voice.label).tag(EmuVoiceMode.fixed(voice))
                    }
                }.labelsHidden().frame(maxWidth: .infinity)
            }
        }.pickerStyle(.menu).font(.system(size:12.5))
    }
}
#endif
