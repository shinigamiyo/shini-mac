import SwiftUI
import ShiniCore

extension Line {
    var speakerColor: Color {
        if side == .microphone { return Paper.ink }
        if participantKey == "unknown" { return Paper.muted }
        let colors: [Color] = [.teal, .orange, .purple, .pink, .indigo, .green]
        return colors[participantKey.utf8.reduce(0) { ($0 * 31 + Int($1)) % colors.count }]
    }
}

struct ParticipantsView: View {
    @ObservedObject var model: Workspace
    let page: Meeting
    let lines: [Line]
    @Binding var filter: String?
    @State private var pair = false
    @State private var merging = false

    var body: some View {
        let groups = Dictionary(grouping: lines, by: \.participantKey)
        let people = groups.values.compactMap(\.first).sorted { $0.participant < $1.participant }
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Участники").font(.headline)
                Spacer()
                if page.hasBothSources && page.lines.contains(where: { $0.name == nil })
                    && Set(page.lines.filter { $0.side == .system }.compactMap { $0.name?.key }).count <= 1 {
                    Button("Один на один…") { pair = true }.buttonStyle(ActionKey())
                        .popover(isPresented: $pair) { ParticipantEditor(model: model, page: page, pair: true) }
                }
                if people.filter({ $0.participantKey != "unknown" }).count > 1 {
                    Button("Объединить…") { merging = true }.buttonStyle(ActionKey())
                        .popover(isPresented: $merging) { ParticipantEditor(model: model, page: page, pair: false) }
                }
            }.controlSize(.small).disabled(model.busy)
            ScrollView(.horizontal, showsIndicators: true) {
                HStack(spacing: 5) {
                    chip(nil, lines.count)
                    ForEach(people) { person in chip(person, groups[person.participantKey]?.count ?? 0) }
                }.padding(.bottom, 4)
            }
        }.onChange(of: Set(groups.keys)) { _, keys in
            if let filter, !keys.contains(filter) { self.filter = nil }
        }
    }

    private func chip(_ person: Line?, _ count: Int) -> some View {
        let key = person?.participantKey
        return Button { filter = filter == key ? nil : key } label: {
            HStack(spacing: 6) {
                if let person { Circle().fill(person.speakerColor).frame(width: 8, height: 8) }
                Text(person?.participant ?? "Все").lineLimit(1)
                Text(String(count)).foregroundStyle(Paper.muted).monospacedDigit()
            }.padding(.horizontal, 10).padding(.vertical, 7)
        }.buttonStyle(RowStyle(active: filter == key, bordered: true))
            .accessibilityAddTraits(filter == key ? .isSelected : [])
    }
}

struct ParticipantEditor: View {
    @ObservedObject var model: Workspace
    let page: Meeting
    let pair: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var source = ""
    @State private var target = ""
    @State private var local = ""
    @State private var remote = ""
    @State private var problem = ""

    var body: some View {
        let groups = Dictionary(grouping: page.lines, by: \.participantKey)
        let people = groups.values.compactMap(\.first).filter { $0.participantKey != "unknown" }
            .sorted { $0.participant < $1.participant }
        VStack(alignment: .leading, spacing: 12) {
            Text(pair ? "В разговоре только двое" : "Объединить участников").font(.headline)
            if pair {
                Text("Только для этой встречи. Уже подписанные реплики сохранят имена.")
                ForEach(Side.allCases, id: \.self) { side in
                    let count = page.lines.filter { $0.side == side && $0.name == nil }.count
                    if count > 0 {
                        Text((side == .microphone ? "Микрофон" : "Звук звонка") + " · \(count) без имени").font(.callout.bold())
                        TextField("Имя", text: side == .microphone ? $local : $remote)
                    }
                }
            } else {
                Text("Выберите, чьи реплики перенести, затем укажите общее имя.")
                ScrollView {
                    VStack(spacing: 3) {
                        ForEach(people) { person in
                            Button {
                                source = person.participantKey
                                target = ""
                            } label: {
                                HStack {
                                    Circle().fill(person.speakerColor).frame(width: 8, height: 8)
                                    Text(person.participant)
                                    Spacer()
                                    Text(String(groups[person.participantKey]?.count ?? 0))
                                    if source == person.participantKey { Glyph("check", size: 14) }
                                }.padding(8)
                            }.buttonStyle(RowStyle(active: source == person.participantKey))
                        }
                    }
                }.frame(height: min(164, CGFloat(people.count * 42)))
                NameChoices(names: page.participantNames.filter { "name:" + $0.key != source }, name: $target)
                TextField("Общее имя", text: $target)
            }
            Text("После изменения имён итоги и главы нужно составить заново.").font(.caption).foregroundStyle(Paper.muted)
            if !problem.isEmpty { Text(problem).foregroundStyle(.orange) }
            HStack {
                Spacer()
                Button("Отмена") { dismiss() }.buttonStyle(ActionKey()).keyboardShortcut(.cancelAction)
                Button(pair ? "Подписать" : "Объединить") {
                    do {
                        try model.change(page.id) { m in
                            if pair { try m.assignPair(local: local, remote: remote) }
                            else { try m.combineParticipant(source, into: target) }
                        }
                        dismiss()
                    } catch { problem = error.localizedDescription }
                }.buttonStyle(ActionKey(primary: true)).keyboardShortcut(.defaultAction)
                    .disabled(model.busy || (pair ? local.clean.isEmpty || remote.clean.isEmpty :
                        source.isEmpty || target.clean.isEmpty || source == "name:" + target.key))
            }
        }.padding(18).frame(width: 355).fixedSize(horizontal: false, vertical: true)
            .onAppear {
                for side in Side.allCases {
                    let rows = page.lines.filter { $0.side == side }
                    let names = Set(rows.compactMap(\.name))
                    let value = names.count == 1 ? (names.first ?? "") : ""
                    if side == .microphone { local = rows.allSatisfy { $0.name != nil } ? "Микрофон" : value }
                    else { remote = rows.allSatisfy { $0.name != nil } ? "Звонок" : value }
                }
            }
    }
}

struct NameChoices: View {
    let names: [String]
    @Binding var name: String
    var body: some View {
        if !names.isEmpty {
            ScrollView(.horizontal) {
                HStack {
                    ForEach(names, id: \.self) { item in
                        Button { name = item } label: { Text(item).padding(.horizontal, 10).padding(.vertical, 6) }.buttonStyle(RowStyle(active: name == item, bordered: true))
                    }
                }
            }.frame(height: 34)
        }
    }
}
