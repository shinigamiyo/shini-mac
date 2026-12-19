import SwiftUI
import ShiniCore

struct SoftKey: ButtonStyle {
    var stop = false
    var active = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 13, weight: .semibold))
            .foregroundStyle(stop ? Color.white : active ? Paper.ink : Color.primary)
            .padding(.horizontal, 12).frame(minWidth: 34, minHeight: 34)
            .background(stop ? Color(red: 0.88, green: 0.18, blue: 0.24) : active ? Paper.selected : Color.primary.opacity(0.085), in: Capsule())
            .contentShape(Capsule()).opacity(!enabled ? 0.45 : configuration.isPressed ? 0.65 : 1)
    }
}

struct TransportButtons: View {
    @ObservedObject var model: Workspace
    var body: some View {
        let paused = model.mode == .paused
        Button(paused ? "Продолжить" : "Пауза", systemImage: paused ? "play.fill" : "pause.fill") { model.pause() }
            .buttonStyle(SoftKey()).fixedSize()
        Button("Стоп", systemImage: "stop.fill") { model.finish() }.buttonStyle(SoftKey(stop: true)).fixedSize()
    }
}

struct MicControl: View {
    @ObservedObject var model: Workspace
    var body: some View {
        Button(model.micMuted ? "Включить микрофон Shini" : "Отключить микрофон Shini", systemImage: model.micMuted ? "mic.slash.fill" : "mic.fill") {
            model.toggleMic()
        }.labelStyle(.iconOnly).buttonStyle(SoftKey(active: !model.micMuted))
            .help(model.micMuted ? "Микрофон Shini выключен. Включить" : "Микрофон Shini включён независимо от VK. Выключить")
    }
}

struct SpeechRow: View {
    let line: Line
    let model: Workspace
    let meeting: Meeting
    let live: Bool
    private var marked: Flag? { meeting.flags.first { $0.lineID == line.id } }
    var startsTurn = true
    var search = ""
    var reveal: (() -> Void)?
    @State private var hovering = false
    private var accent: Color { line.speakerColor }
    private var speech: Text {
        guard !search.isEmpty, let range = line.text.range(of: search, options: [.caseInsensitive, .diacriticInsensitive]) else {
            if !live, meeting.hasAudio, let words = line.words,
               words.map(\.text).joined(separator: " ") == line.text {
                var value = AttributedString()
                for (i,word) in words.enumerated() {
                    if i > 0 { value += AttributedString(" ") }
                    var piece = AttributedString(word.text)
                    piece.link = URL(string: "shini-word://play/\(i)")
                    piece.underlineStyle = []
                    value += piece
                }
                return Text(value)
            }
            return Text(verbatim: line.text)
        }
        var attributed = AttributedString(line.text[range])
        attributed.backgroundColor = Color.yellow.opacity(0.38)
        return Text(verbatim: String(line.text[..<range.lowerBound])) + Text(attributed) + Text(verbatim: String(line.text[range.upperBound...]))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            if startsTurn {
                HStack(spacing: 8) {
                    Circle().fill(accent).frame(width: 8, height: 8)
                    let title = line.participant
                    if live {
                        Text(title).font(.system(size: 14, weight: .semibold))
                    } else {
                        Button { model.sheet = .correct(meeting, line) } label: {
                            HStack(spacing: 5) { Text(title).font(.system(size: 14, weight: .semibold)); Glyph("pencil", size: 12) }
                        }.buttonStyle(.plain).disabled(model.busy).help("Изменить имя или текст реплики")
                    }
                    if let id = line.voice, line.name == nil, let hint = model.hints[id] {
                        Text("Возможно, " + hint).font(.caption)
                    }
                    if !search.isEmpty {
                        Button("В контексте") { reveal?() }.buttonStyle(.link).font(.callout)
                    }
                }.padding(.leading, 74)
            }
            if line.mixedVoices == true {
                Text("Возможно, говорят двое · проверьте по записи").font(.caption).foregroundStyle(.orange).padding(.leading, 74)
            }
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Button(stamp(line.at)) { model.playback.play(meeting, library: model.library, at: max(0, line.at-0.6)) }
                    .buttonStyle(.plain).foregroundStyle(hovering ? Paper.ink : Paper.muted)
                    .font(.system(size: 13).monospacedDigit()).frame(width: 65, alignment: .trailing)
                    .disabled(live || !meeting.hasAudio || model.mode != .idle)
                    .help("Слушать с этого момента")
                speech.tint(Color.primary)
                    .environment(\.openURL, OpenURLAction { url in
                        guard url.scheme == "shini-word", let i = Int(url.lastPathComponent),
                              let words = line.words, words.indices.contains(i), !model.busy else { return .discarded }
                        model.playback.play(meeting, library: model.library, at: max(0, words[i].at - 0.12))
                        return .handled
                    })
                    .font(.system(size: 16)).textSelection(.enabled).lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 10) { controls }
                    .opacity(hovering || marked != nil || live ? 1 : 0.4)
            }
        }.padding(.horizontal, 8).padding(.vertical, 5)
            .background(marked != nil ? Color.orange.opacity(0.09) : hovering ? Paper.rail : Color.clear,
                        in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle()).onHover { hovering = $0 }
            .padding(.top, startsTurn && !live ? 10 : 0)
    }

    @ViewBuilder private var controls: some View {
        Button(marked == nil ? "Поставить метку" : "Снять метку", systemImage: marked == nil ? "bookmark" : "bookmark.fill") {
            do {
                try model.change(meeting.id) { page in
                    if let marked { page.flags.removeAll { $0.id == marked.id } }
                    else {
                        var item = Flag(at: line.at, label: String(line.text.prefix(140)))
                        item.lineID = line.id
                        page.flags.append(item)
                        page.flags.sort { $0.at < $1.at }
                    }
                }
            } catch { model.notice = error.localizedDescription }
        }.buttonStyle(.plain).labelStyle(.iconOnly).foregroundStyle(marked == nil ? Paper.muted : Color.orange)
            .help(marked == nil ? "Отметить реплику" : "Снять метку").disabled(!live && model.busy)
        if !live {
            Menu {
                Button("Изменить текст или имя…") { model.sheet = .correct(meeting, line) }
                Button("В проект…") { model.sheet = .decision(meeting, Decision(topic: "", action: line.text, evidence: line.id)) }
                CopyMeetingText(title: "Скопировать реплику") { line.plainText }
            } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().disabled(model.busy)
        }
    }
}

struct LiveNotebook: View {
    @ObservedObject var model: Workspace
    @ObservedObject var draft: LiveDraft
    let meeting: Meeting
    @State private var follow = true
    @State private var notes = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionHeading("Разговор", icon: "waveform")
                Spacer()
                if !meeting.flags.isEmpty {
                    Button("Метки · \(meeting.flags.count)") { notes.toggle() }.buttonStyle(SoftKey(active: notes))
                }
                if draft.enabled {
                    Button(draft.cloud ? "Выключить OpenAI" : "Отключить текст") { draft.stop() }.buttonStyle(.link)
                }
            }
            if notes {
                ScrollView {
                    ForEach(meeting.flags.reversed()) { flag in
                        Text(stamp(flag.at) + "   " + flag.label).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }.frame(maxHeight: 85)
            }
            if model.mode == .closing { Text("Сохраняем последние фразы…") }
            else if !draft.enabled && draft.cloud { CloudConsent(model: model, draft: draft) }
            else if !draft.enabled, let choice = draft.choice {
                Button("Показать реплики · " + choice.title) { draft.start(model) }.buttonStyle(SoftKey(active: true))
            } else {
                Text(draft.status).font(.callout).foregroundStyle(Paper.muted)
            }
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(draft.visible) { line in SpeechRow(line: line, model: model, meeting: meeting, live: true) }
                        Color.clear.frame(height: 1).id("tail")
                    }
                }.onScrollPhaseChange { _, phase in if phase == .interacting { follow = false } }
                .onChange(of: draft.visible.last?.id, initial: true) { _, _ in
                    if follow { reader.scrollTo("tail", anchor: .bottom) }
                }
                .overlay(alignment: .bottom) {
                    if !follow {
                        Button("К последней реплике", systemImage: "arrow.down") { follow = true; reader.scrollTo("tail", anchor: .bottom) }
                            .buttonStyle(SoftKey(active: true))
                    }
                }
            }
        }
    }
}
