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
        let room = model.capture?.microphoneOnly == true
        let label = room ? "Только микрофон" : model.micMuted ? "Включить микрофон Shini" : "Отключить микрофон Shini"
        Button(label, systemImage: model.micMuted ? "mic.slash.fill" : "mic.fill") {
            model.toggleMic()
        }.labelStyle(.iconOnly).buttonStyle(SoftKey(active: !model.micMuted))
            .disabled(room)
            .help(room ? "Чтобы остановить запись микрофона, нажмите «Пауза»." : label)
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
        TranscriptBookmark(model: model, meeting: meeting, line: line).disabled(!live && model.busy)
        if !live {
            Menu {
                Button("Изменить текст или имя…") { model.sheet = .correct(meeting, line) }
                Button("В проект…") { model.sheet = .decision(meeting, Decision(topic: "", action: line.text, evidence: line.id)) }
                CopyMeetingText(title: "Скопировать реплику") { line.plainText }
            } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().disabled(model.busy)
        }
    }
}

private struct TranscriptBookmark: View {
    let model: Workspace
    let meeting: Meeting
    let line: Line

    var body: some View {
        let marked = meeting.flags.first { $0.lineID == line.id }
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
            .help(marked == nil ? "Отметить реплику" : "Снять метку")
    }
}

/// The recording sheet has one transport. At narrow widths the two reading
/// columns share a tab strip, but the timer and stop control remain available.
struct LiveNotebook: View {
    @ObservedObject var model: Workspace
    @ObservedObject var draft: LiveDraft
    let meeting: Meeting

    @State private var projectOpen = false
    @State private var column = "Мои заметки"
    @State private var notes: String?
    @State private var noteProblem = ""

    private var paused: Bool { model.mode == .paused }
    private var current: Meeting {
        model.meetings.first { $0.id == meeting.id } ?? meeting
    }
    private var source: String {
        if model.capture?.microphoneOnly == true { return "Только микрофон" }
        let name = meeting.source == "Все звуки Mac" ? "звук Mac" : meeting.source
        return model.micMuted ? "Микрофон выключен   ·   " + name : "Микрофон и " + name
    }

    var body: some View {
        GeometryReader { frame in
            let narrow = frame.size.width < 950
            let tight = frame.size.height < 670
            VStack(alignment: .leading, spacing: tight ? 12 : 26) {
                heading(tight: tight)
                RecordingTransport(model: model, live: model.live, paused: paused, finish: finish)
                if narrow {
                    ChoiceStrip(items: ["Мои заметки", "Расшифровка"], selected: column,
                                columns: 2, title: { $0 }, select: { column = $0 })
                    if column == "Мои заметки" { notebook(narrow: true) }
                    else { transcription }
                } else {
                    HStack(alignment: .top, spacing: tight ? 20 : 32) {
                        notebook(narrow: false)
                        Paper.line.frame(width: 1)
                        transcription.frame(width: min(475, frame.size.width * 0.37))
                    }
                }
            }
            .padding(.vertical, tight ? 14 : 26)
            .padding(.horizontal, narrow ? 24 : 44)
            .frame(maxWidth: 1232, maxHeight: .infinity, alignment: .top)
            .frame(maxWidth: .infinity)
        }.background(Paper.page)
        .task(id: notes) {
            guard notes != nil else { return }
            try? await Task.sleep(for: .milliseconds(450))
            if !Task.isCancelled { _ = storeNotes() }
        }
        .onChange(of: model.mode) { _, state in
            if state == .closing { _ = storeNotes() }
        }
        .onDisappear {
            if !storeNotes() { model.notice = noteProblem }
        }
    }

    private func heading(tight: Bool) -> some View {
        VStack(spacing: tight ? 9 : 22) {
            HStack(spacing: 8) {
                Glyph(model.micMuted ? "mic-off" : "mic", size: 15, fallback: model.micMuted ? "mic.slash" : "mic")
                Text(source).lineLimit(1).help(source)
            }.font(.system(size: 13)).foregroundStyle(Paper.muted).frame(maxWidth: .infinity)
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: tight ? 4 : 10) {
                    Text(meeting.title).font(.system(size: tight ? 24 : 31, weight: .semibold))
                        .tracking(-0.9).lineLimit(2).help(meeting.title)
                    Text([meeting.date.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "ru_RU"))), meeting.project]
                        .joined(separator: "   ·   "))
                        .font(.system(size: 14)).foregroundStyle(Paper.muted).lineLimit(1)
                }
                Spacer(minLength: 0)
                if (model.prefs.sidePanel ?? true) && !model.hiddenOverlays {
                    Button { model.panelRequested = true } label: { Glyph("panel-right") }
                        .buttonStyle(ActionKey(circular: true)).help("Открыть панель").accessibilityLabel("Открыть панель")
                }
                Button { projectOpen = true } label: {
                    HStack(spacing: 8) { Glyph("folder"); Text("Решения проекта") }
                }.buttonStyle(ActionKey()).controlSize(.large).fixedSize()
                    .popover(isPresented: $projectOpen, arrowEdge: .bottom) {
                        RecordingDecisions(model: model, meeting: current)
                    }
            }
        }
    }

    private func notebook(narrow: Bool) -> some View {
        VStack(alignment: .leading, spacing: 15) {
            if !narrow {
                HStack(spacing: 14) {
                    Text("Мои заметки").font(.system(size: 20, weight: .semibold))
                    HStack(spacing: 5) { Glyph("lock-keyhole", size: 13); Text("На этом Mac") }
                        .font(.system(size: 12, weight: .medium)).foregroundStyle(Paper.muted)
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Paper.rail, in: Capsule())
                        .help("Заметки не попадут в текст для команды. При полном экспорте встречи они сохраняются.")
                }
            }
            if !noteProblem.isEmpty { Text(noteProblem).foregroundStyle(.red).lineLimit(2) }
            let binding = Binding(get: { notes ?? current.notes }, set: { notes = $0 })
            TextEditor(text: binding)
                .font(.system(size: 16)).lineSpacing(5)
                .scrollContentBackground(.hidden).accessibilityLabel("Личные заметки")
                .overlay(alignment: .topLeading) {
                    if binding.wrappedValue.isEmpty {
                        Text("Запишите важное для себя…").font(.system(size: 16))
                            .foregroundStyle(Paper.muted).padding(.horizontal, 5).padding(.vertical, 2)
                            .allowsHitTesting(false)
                    }
                }
                .frame(minHeight: 55, maxHeight: .infinity)
                .disabled(!model.recording)
            if !current.flags.isEmpty {
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 8) {
                            ForEach(current.flags) { flag in FlagCard(flag: flag) }
                        }
                    }
                    .frame(maxHeight: min(170, CGFloat(current.flags.count) * 84))
                    .onChange(of: current.flags.last?.id, initial: true) { _, id in
                        if let id { reader.scrollTo(id, anchor: .bottom) }
                    }
                }
            }
            LiveMark(model: model, live: model.live).disabled(!model.recording)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var transcription: some View {
        RunningTranscript(model: model, draft: draft, page: current, paused: paused)
    }

    private func storeNotes() -> Bool {
        guard let notes, notes != current.notes else { return true }
        do {
            try model.change(meeting.id) { $0.notes = notes }
            noteProblem = ""
            return true
        } catch {
            noteProblem = "Не удалось сохранить заметки. " + error.localizedDescription
            return false
        }
    }

    private func finish() {
        // A disk error in the notebook must never disable the stop button.
        _ = storeNotes()
        model.finish()
    }
}

private struct RecordingDecisions: View {
    let model: Workspace
    let meeting: Meeting

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(meeting.project).font(.title2.bold()).lineLimit(2)
            let brief = model.ledger.briefing(project: meeting.project)
            if model.skipped > 0 {
                Text("Часть архива недоступна. Актуальность решений проверить нельзя.").foregroundStyle(.orange)
            } else if brief.recent.isEmpty && brief.topicsToReview.isEmpty {
                Text("Пока нет подтверждённых решений.").foregroundStyle(Paper.muted)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(brief.recent) { entry in
                            let d = entry.decision
                            Text(entry.date.formatted(date: .abbreviated, time: .omitted) + "   ·   " + d.topic)
                                .foregroundStyle(Paper.muted)
                            Text(d.action).font(.system(size: 15)).textSelection(.enabled)
                            if !d.owner.isEmpty || !d.due.isEmpty {
                                Text([d.owner, d.due].filter { !$0.isEmpty }.joined(separator: " · "))
                            }
                            Divider()
                        }
                        if !brief.topicsToReview.isEmpty {
                            Text("На проверке · " + brief.topicsToReview.joined(separator: ", ")).foregroundStyle(Paper.muted)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: 265)
            }
        }.padding(24).frame(width: 380)
    }
}

private struct LiveMark: View {
    let model: Workspace
    @ObservedObject var live: Live
    var body: some View {
        RecordingMark(text: $live.markText, submit: { model.mark($0) })
    }
}

private struct RecordingMark: View {
    @Binding var text: String
    let submit: (String) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("Отметить важное в разговоре…", text: $text)
                    .textFieldStyle(.plain).font(.system(size: 14))
                    .onSubmit { if !text.clean.isEmpty { submit("") } }
                Button { submit("") } label: { Glyph("corner-down-left", size: 16, fallback: "return") }
                    .buttonStyle(.plain).disabled(text.clean.isEmpty)
                    .accessibilityLabel("Сохранить с отметкой времени")
            }
            .padding(.horizontal, 15).frame(height: 46)
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Paper.line))
            Text("Сохранить с отметкой времени").font(.system(size: 13)).foregroundStyle(Paper.muted)
            HStack(spacing: 10) {
                mark("Решение", "check")
                mark("Задача", "list-checks")
                mark("Вопрос", "message-circle")
            }.controlSize(.large)
        }
    }

    private func mark(_ title: String, _ symbol: String) -> some View {
        Button { submit(title) } label: {
            HStack(spacing: 8) { Glyph(symbol, size: 16); Text(title) }.frame(minWidth: 103)
        }.buttonStyle(ActionKey())
    }
}

private struct FlagCard: View {
    let flag: Flag
    var body: some View {
        let parts = flag.label.components(separatedBy: " · ")
        let kind = ["Задача", "Решение", "Вопрос"].contains(parts.first ?? "") ? parts[0] : "Заметка"
        let accent = kind == "Решение" ? Color.purple : Paper.ink
        VStack(alignment: .leading, spacing: 7) {
            Text(kind + "   ·   " + stamp(flag.at))
                .font(.system(size: 13, weight: .medium)).foregroundStyle(accent)
            if kind == "Заметка" || parts.count > 1 {
                Text(kind == "Заметка" ? flag.label : parts.dropFirst().joined(separator: " · "))
                    .font(.system(size: 15)).textSelection(.enabled)
            }
        }.padding(.horizontal, 18).padding(.vertical, 13).frame(maxWidth: .infinity, alignment: .leading)
            .background(Paper.rail, in: RoundedRectangle(cornerRadius: 12))
            .overlay(alignment: .leading) { Capsule().fill(accent).frame(width: 3).padding(.vertical, 11) }
    }
}

private struct RecordingTransport: View {
    @ObservedObject var model: Workspace
    @ObservedObject var live: Live
    let paused: Bool
    let finish: () -> Void
    @Environment(\.colorScheme) private var scheme

    private var ready: Bool { model.recording }
    private var state: String {
        if paused { return "На паузе" }
        switch model.mode {
        case .running: return "Идёт запись"
        case .opening: return "Подключение"
        default: return "Сохранение"
        }
    }
    private var tint: Color {
        if paused { return scheme == .light ? Color(red: 0.61, green: 0.31, blue: 0.02) : .orange }
        if !ready { return Paper.muted }
        return scheme == .light ? Color(red: 0.77, green: 0.18, blue: 0.25) : Color(red: 1, green: 0.48, blue: 0.52)
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 13) {
                Circle().fill(tint).frame(width: 11, height: 11)
                VStack(alignment: .leading, spacing: 4) {
                    Text(stamp(live.value.elapsed))
                        .font(.system(size: 23, weight: .semibold)).monospacedDigit()
                    Text(state).font(.system(size: 13, weight: .medium)).foregroundStyle(tint)
                }.frame(minWidth: 100, alignment: .leading).fixedSize()
                LevelWave(reading: live.value, paused: paused || !ready)
                    .padding(.horizontal, 8)
                if model.capture?.microphoneOnly != true {
                    MicControl(model: model).disabled(!ready)
                }
                Button { model.pause() } label: {
                    HStack(spacing: 7) {
                        Glyph(paused ? "play" : "pause", size: 16)
                        Text(paused ? "Продолжить" : "Пауза")
                    }.frame(minWidth: 114, minHeight: 40)
                }.buttonStyle(ActionKey()).disabled(!ready).fixedSize()
                Button(action: finish) {
                    HStack(spacing: 7) {
                        Glyph("square", size: 16, fallback: "square")
                        Text("Завершить")
                    }.frame(minWidth: 128, minHeight: 40)
                }.buttonStyle(ActionKey(danger: true)).disabled(!ready).fixedSize()
            }.padding(.horizontal, 24).frame(height: 86)
                .background(Paper.rail, in: RoundedRectangle(cornerRadius: 16))
            if model.mode == .running, let warning = live.value.warning {
                Label(warning + ". Проверьте источник звука.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange).font(.callout)
            }
        }
    }
}

/// A rolling history of actual peak samples.
private struct LevelWave: View {
    let reading: Readout
    let paused: Bool
    @State private var history: [CGFloat] = []
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        GeometryReader { area in
            let count = max(1, Int(area.size.width / 5))
            if paused {
                VStack(spacing: 5) {
                    Paper.line.frame(height: 2)
                    if area.size.width >= 160 { Text("Звук не записывается").font(.caption).foregroundStyle(Paper.muted) }
                }.frame(maxHeight: .infinity)
            } else {
                Canvas { graphics, size in
                    for i in 0..<count {
                        let j = history.count - count + i
                        let level = j >= 0 ? history[j] : 0
                        let h = 3 + 42 * level
                        let rect = CGRect(x: CGFloat(i) * 5, y: (size.height - h) / 2, width: 2.7, height: h)
                        let tint = i > count * 86 / 100 ? Color.purple : Paper.ink
                        graphics.fill(Path(roundedRect: rect, cornerRadius: 1.35), with: .color(tint))
                    }
                }
            }
        }
        .frame(height: 54)
        .onChange(of: reading.elapsed) { _, _ in
            guard !paused else { return }
            let peak = Side.allCases.compactMap { side -> Float? in
                guard reading.expects(side), let sample = reading.signals[side],
                      reading.elapsed - sample.receivedAt < 0.8 else { return nil }
                return sample.peak
            }.max() ?? 0
            let amplitude = min(1, sqrt(CGFloat(max(peak, 0))) * 1.7)
            if reduced { history = Array(repeating: amplitude, count: 160) }
            else {
                history.append(amplitude)
                if history.count > 160 { history.removeFirst() }
            }
        }
        .onChange(of: paused) { _, value in if value { history.removeAll(keepingCapacity: true) } }
        .accessibilityLabel(paused ? "Звук не записывается" : "Уровень звука")
    }
}

private struct RunningTranscript: View {
    @ObservedObject var model: Workspace
    @ObservedObject var draft: LiveDraft
    let page: Meeting
    let paused: Bool
    @State private var follow = true
    private var lines: [Line] { draft.visible }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Расшифровка").font(.system(size: 20, weight: .semibold))
                Spacer()
                Text(paused ? "Пауза" : draft.enabled ? "Сейчас" : "Выключена")
                    .font(.system(size: 13)).foregroundStyle(Paper.muted)
            }
            recognition
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 8) {
                        ForEach(lines) { line in entry(line) }
                        Color.clear.frame(height: 1).id("tail")
                    }
                }
                .onScrollPhaseChange { _, phase in if phase == .interacting { follow = false } }
                .onChange(of: lines.last?.id, initial: true) { _, _ in
                    if follow { reader.scrollTo("tail", anchor: .bottom) }
                }
                .overlay(alignment: .bottom) {
                    if !follow {
                        Button("К последней реплике") {
                            follow = true
                            reader.scrollTo("tail", anchor: .bottom)
                        }.buttonStyle(ActionKey())
                    }
                }
            }
        }
    }

    @ViewBuilder private var recognition: some View {
        if model.mode == .closing { Text("Сохраняем последние фразы…") }
        else if !draft.enabled && draft.cloud { CloudConsent(model: model, draft: draft) }
        else if !draft.enabled, let choice = draft.choice {
            Button("Показать реплики · " + choice.title) { draft.start(model) }
                .buttonStyle(ActionKey()).disabled(!model.recording)
            if draft.status.hasPrefix("Черновик недоступен") { Text(draft.status).foregroundStyle(Paper.muted) }
        } else {
            HStack {
                Text(draft.status).font(.callout).foregroundStyle(Paper.muted)
                Spacer(minLength: 0)
                if draft.enabled {
                    Button(draft.cloud ? "Выключить OpenAI" : "Отключить текст") { draft.stop() }
                        .buttonStyle(.link)
                }
            }
        }
    }

    private func entry(_ line: Line) -> some View {
        let current = lines.last?.id == line.id
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(line.participant).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                Text(stamp(line.at)).monospacedDigit().foregroundStyle(current ? Paper.ink : Paper.muted)
                TranscriptBookmark(model: model, meeting: page, line: line)
                    .disabled(!model.recording)
            }
            if line.mixedVoices == true {
                Text("Возможно, говорят двое").font(.caption).foregroundStyle(Paper.muted)
            }
            Text(line.text).font(.system(size: 15)).lineSpacing(5).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }.padding(14).background(current ? Paper.selected : .clear, in: RoundedRectangle(cornerRadius: 12))
    }
}
