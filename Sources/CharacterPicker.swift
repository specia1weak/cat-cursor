#if EMU
import SwiftUI

struct CharacterPickerButton: View {
    @ObservedObject var model: Model
    @Binding var isPresented: Bool
    @State private var hovering = false

    var body: some View {
        let style = model.current
        let current = style.isEmu ? SekaiCharacter.named(style.characterID) : nil
        Button { isPresented = true } label: {
            HStack(spacing: 8) {
                if let current {
                    Image(nsImage: current.portrait).resizable().scaledToFit()
                        .frame(width: 30, height: 30)
                        .background(Color.hex(current.color).opacity(0.22)).clipShape(Circle())
                } else {
                    Image(systemName: "person.2.fill").frame(width: 30, height: 30)
                }
                VStack(alignment: .leading, spacing: 0) {
                    Text(L("sekai.choose")).font(.system(size: current == nil ? 13 : 10.5, weight: .semibold))
                        .foregroundStyle(current == nil ? Color.black : model.look.soft)
                    if let current {
                        Text(current.name).font(.system(size: 13, weight: .bold))
                    }
                }.lineLimit(1).minimumScaleFactor(0.8)
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
            }
            .foregroundStyle(.black).padding(.leading, 5).padding(.trailing, 13).frame(height: 38)
            .background(model.look.card, in: Capsule())
            .overlay(Capsule().stroke(model.look.accent.opacity(hovering ? 1 : 0.3), lineWidth: 1.5))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain).onHover { hovering = $0 }
        .accessibilityLabel(L("sekai.choose")).accessibilityValue(current?.name ?? "")
    }
}

struct CharacterPicker: View {
    @ObservedObject var model: Model
    @Binding var isPresented: Bool
    @State private var query = ""
    @FocusState private var searching: Bool

    private struct Group: Identifiable {
        let id: String
        var members: [SekaiCharacter]
    }

    private var matches: [SekaiCharacter] {
        let terms = query.split(whereSeparator: \.isWhitespace)
        guard !terms.isEmpty else { return SekaiCharacter.all }
        return SekaiCharacter.all.filter { c in
            let labels = [c.chinese, c.japanese, c.english, c.group] + c.unitSearchNames
            return terms.allSatisfy { term in
                term == String(c.id) || labels.contains { $0.localizedStandardContains(String(term)) }
            }
        }
    }

    private func groups(_ characters: [SekaiCharacter]) -> [Group] {
        // The catalog carries the order of both the units and their members.
        var groups: [Group] = []
        for c in characters {
            if let i = groups.firstIndex(where: { $0.id == c.group }) {
                groups[i].members.append(c)
            } else {
                groups.append(Group(id: c.group, members: [c]))
            }
        }
        return groups
    }

    private func select(_ c: SekaiCharacter) {
        model.selectCharacter(c)
        isPresented = false
    }

    var body: some View {
        let results = matches, look = model.look
        ZStack {
            Color.black.opacity(0.24).ignoresSafeArea().onTapGesture { isPresented = false }
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Text(L("sekai.choose")).font(.system(size: 19, weight: .bold))
                    Text(String(results.count)).font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundStyle(look.ink).padding(.horizontal, 8).frame(height: 21)
                        .background(look.accent, in: Capsule())
                    Spacer()
                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass").foregroundStyle(look.soft)
                        TextField(L("sekai.search"), text: $query).textFieldStyle(.plain).focused($searching)
                            .onSubmit { if results.count == 1, let c = results.first { select(c) } }
                        if !query.isEmpty {
                            Button { query = ""; searching = true } label: {
                                Image(systemName: "xmark.circle.fill").foregroundStyle(look.soft)
                            }.accessibilityLabel(L("sekai.clear"))
                        }
                    }
                    .font(.system(size: 13)).padding(.horizontal, 11).frame(width: 238, height: 32)
                    .background(.white, in: Capsule())
                    .overlay(Capsule().strokeBorder(look.accent.opacity(searching ? 0.55 : 0.15)))
                    Button { isPresented = false } label: {
                        Image(systemName: "xmark").font(.system(size: 12, weight: .bold))
                            .frame(width: 30, height: 30).background(.black.opacity(0.06), in: Circle())
                    }.accessibilityLabel(L("sekai.close")).keyboardShortcut(.cancelAction)
                }.padding(.horizontal, 18).padding(.vertical, 14)
                Divider().padding(.horizontal, 18)
                if results.isEmpty {
                    Label(L("sekai.empty"), systemImage: "magnifyingglass")
                        .font(.system(size: 14, weight: .medium)).foregroundStyle(look.soft)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(spacing: 10) {
                            ForEach(groups(results)) { group in
                                HStack(spacing: 10) {
                                    Text(group.id.replacingOccurrences(of: "×", with: "×\n")).font(.system(size: 13, weight: .bold, design: .rounded))
                                        .foregroundStyle(look.soft).lineLimit(3).minimumScaleFactor(0.85)
                                        .frame(width: 122, alignment: .leading).accessibilityAddTraits(.isHeader)
                                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(139), spacing: 8), count: 4), spacing: 8) {
                                        ForEach(group.members) { c in
                                            CharacterTile(character: c, look: look, selected: model.current.characterID == c.id) { select(c) }
                                        }
                                    }
                                }
                            }
                        }.padding(.horizontal, 18).padding(.vertical, 14)
                    }.scrollBounceBehavior(.basedOnSize).scrollIndicators(.hidden)
                }
            }
            .frame(width: 748, height: 606).foregroundStyle(.black).buttonStyle(.plain)
            .background(RoundedRectangle(cornerRadius: 23).fill(look.card)
                .shadow(color: .black.opacity(0.14), radius: 22, y: 8))
        }.onAppear { searching = true }
    }
}

private struct CharacterTile: View {
    let character: SekaiCharacter
    let look: Look
    let selected: Bool
    let pick: () -> Void
    @State private var hovering = false

    var body: some View {
        let tint = Color.hex(character.color)
        let shape = RoundedRectangle(cornerRadius: 13)
        let labels = character.name.components(separatedBy: " · ")
        Button(action: pick) {
            HStack(spacing: 5) {
                Image(nsImage: character.portrait).resizable().scaledToFit().frame(width: 46, height: 46)
                    .background(tint.opacity(0.19)).clipShape(Circle())
                    .overlay(alignment: .bottomTrailing) {
                        if selected {
                            Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy))
                                .foregroundStyle(look.ink).frame(width: 16, height: 16)
                                .background(look.accent, in: Circle()).overlay(Circle().stroke(.white, lineWidth: 1.5))
                        }
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text(labels[0]).font(.system(size: 12.5, weight: selected ? .bold : .semibold))
                        .lineLimit(2).minimumScaleFactor(0.78)
                    if labels.count == 2 {
                        Text(labels[1]).font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(look.soft)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 6).frame(height: 56)
            .background(look.tile, in: shape)
            .overlay(shape.strokeBorder(look.accent.opacity(selected ? 1 : hovering ? 0.55 : 0), lineWidth: 2))
            .contentShape(shape)
        }
        .onHover { hovering = $0 }
        .accessibilityLabel(character.name).accessibilityAddTraits(selected ? .isSelected : [])
        .help(character.name + " · " + character.group)
    }
}
#endif
