import SwiftUI
import ShiniCore

private enum MeetingSection: String, CaseIterable {
    case report = "Итоги"
    case transcript = "Транскрипция"
    case chat = "ИИ-чат"
    case changes = "В проект"
    case flags = "Метки"
}

struct MeetingPage: View {
    @ObservedObject var model: Workspace
    let meeting: Meeting
    let libraryQuery: String
    @State private var tab = MeetingSection.transcript
    @State private var participantFilter: String?
    @State private var searchOpen = false
    @State private var query = ""
    @State private var focusedLine: UUID?
    @State private var jumpCount = 0
    @FocusState private var searching: Bool

    private var needsAccessHelp: Bool {
        !meeting.hasAudio && meeting.warnings.contains(where: CaptureAccess.isAccessWarning)
    }

    var body: some View {
        let recording = meeting.id == model.recordingID
        VStack(spacing: 12) {
            if !recording {
                heading
                HStack(spacing: 13) {
                    ForEach(MeetingSection.allCases.filter { $0 == .chat || $0 == .transcript || ($0 == .report && !meeting.overview.isEmpty) || ($0 == .changes && !meeting.decisions.isEmpty) || ($0 == .flags && !meeting.flags.isEmpty) }, id: \.self) { item in
                        Button { tab = item } label: {
                            HStack(spacing: 5) {
                                if item == .chat { Glyph("message-circle", size: 15) }
                                Text(label(item)).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.82)
                            }
                                .foregroundStyle(tab == item ? Paper.ink : Paper.muted)
                                .padding(.vertical, 12).contentShape(Rectangle())
                                .overlay(alignment: .bottom) {
                                    Capsule().fill(tab == item ? Paper.ink : .clear).frame(height: 3)
                                }
                        }.buttonStyle(.plain).accessibilityAddTraits(tab == item ? .isSelected : [])
                    }
                    Spacer(minLength: 0)
                    if !meeting.lines.isEmpty && tab == .transcript {
                        Button(searchOpen ? "Закрыть поиск" : "Поиск", systemImage: searchOpen ? "xmark" : "magnifyingglass") {
                            searchOpen.toggle()
                            if !searchOpen { query = "" }
                        }.labelStyle(.iconOnly).buttonStyle(.plain)
                        CopyMeetingText(title: "Скопировать текст", iconOnly: true) {
                            model.reading.rows(meeting).map(\.plainText).joined(separator: "\n\n")
                        }.buttonStyle(.plain)
                    }
                }.background(alignment: .bottom) { Paper.line.frame(height: 1) }
                if tab == .transcript && searchOpen {
                    HStack {
                        Glyph("search", size: 15).foregroundStyle(Paper.muted)
                        TextField("Найти слова или имя", text: $query).textFieldStyle(.plain)
                            .focused($searching).onAppear { searching = true }
                            .onExitCommand { participantFilter = nil; query = ""; searchOpen = false }
                        Button("Закрыть") { searchOpen = false; query = "" }.buttonStyle(.link)
                    }.padding(10).background(Paper.rail, in: RoundedRectangle(cornerRadius: 10))
                }
                if !libraryQuery.isEmpty,
                   let hit = meeting.lines.first(where: { $0.text.localizedCaseInsensitiveContains(libraryQuery) || $0.speaker.localizedCaseInsensitiveContains(libraryQuery) }) {
                    Button {
                        showLine(hit.id)
                    } label: {
                        Label("В расшифровке · \(stamp(hit.at)) · \(hit.text)", systemImage: "magnifyingglass")
                            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                    }.buttonStyle(.link)
                }
            }
            if recording {
                LiveNotebook(model: model, draft: model.draft, meeting: meeting)
            } else if tab == .chat {
                MeetingChat(model: model, chat: model.conversation, meeting: meeting)
            } else {
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment: .leading, spacing: 19) {

                        if needsAccessHelp {
                            VStack(alignment: .leading, spacing: 12) {
                                CaptureAccessView(recovery: true)
                                Button("Новая запись") { model.requestStart() }
                                    .buttonStyle(ActionKey(primary: true)).disabled(model.busy)
                            }.padding(16).background(Paper.rail, in: RoundedRectangle(cornerRadius: 14))
                            let other = meeting.warnings.filter {
                                !CaptureAccess.isAccessWarning($0) && !$0.hasSuffix("нет записанной дорожки")
                            }
                            if !other.isEmpty { Text(other.joined(separator: "\n")).foregroundStyle(.orange) }
                        } else if !meeting.warnings.isEmpty {
                            Text(meeting.warnings.joined(separator: "\n")).foregroundStyle(.orange).textSelection(.enabled)
                        }
                        switch tab {
                        case .chat: EmptyView()
                        case .report:
                            MeetingRecap(model: model, meeting: meeting, showLine: showLine) { tab = .changes }
                                .id("meeting-top")
                        case .transcript:
                            if query.isEmpty && meeting.overview.isEmpty { beforeAnalysis.id("meeting-top") }
                            transcript
                        case .changes: DecisionsView(model: model, meeting: meeting, showLine: showLine)
                        case .flags: marks
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .font(.system(size: 14))
                    .padding(.vertical, 9).padding(.horizontal, 4)
                }
                .id(recording ? "live" : tab.rawValue)
                .onChange(of: meeting.overview) { _, value in
                    if value.isEmpty { tab = .transcript }
                    if !value.isEmpty {
                        query = ""; tab = .report; searchOpen = false
                        Task { @MainActor in await Task.yield(); reader.scrollTo("meeting-top", anchor: .top) }
                    }
                }
                .task(id: jumpCount) {
                    guard let focusedLine, tab == .transcript else { return }
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    reader.scrollTo(focusedLine, anchor: .center)
                }
            }
            }
            if meeting.hasAudio && model.mode == .idle && tab != .chat {
                PlayerRow(player: model.playback, library: model.library, meeting: meeting, moments: meeting.moments, reveal: showLine)
            }
        }
        .frame(maxWidth: 880).padding(.horizontal, 24).padding(.vertical, 16)
        .frame(maxWidth: .infinity)
        .onChange(of: meeting.id, initial: true) { _, _ in
            tab = meeting.overview.isEmpty ? .transcript : .report
        }
        .onChange(of: tab) { _, section in
            if section == .chat { model.playback.stop() }
            if section != .transcript { focusedLine = nil; searchOpen = false; query = "" }
        }
    }

    private func label(_ section: MeetingSection) -> String {
        switch section {
        case .changes: return section.rawValue
        case .flags: return "Метки · \(meeting.flags.count)"
        default: return section.rawValue
        }
    }

    private func showLine(_ id: UUID) {
        participantFilter = nil; query = ""; searchOpen = false
        if !model.reading.rows(meeting).contains(where: { $0.id == id }) { model.reading = .all }
        focusedLine = id
        jumpCount += 1
        tab = .transcript
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label { Text(meeting.project) } icon: { Glyph("folder", size: 15) }.foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Menu {
                    Button("Скопировать для агента…") { model.sheet = .brief(meeting) }
                    Button("Изменить название, проект и заметки…") { model.sheet = .edit(meeting) }
                    if !meeting.lines.isEmpty && !meeting.overview.isEmpty {
                        Button("Обновить конспект…") { model.sheet = .process(meeting, .minutes) }
                            .disabled(meeting.hasAudio && !meeting.complete)
                        Divider()
                    }
                    if !meeting.lines.isEmpty {
                        Button("Применить словарь…") { model.sheet = .normalize(meeting) }
                    }
                    Button("Веб-кабинет встречи…") { model.sheet = .export([meeting], .web) }
                    Button("Текст Markdown…") { model.sheet = .export([meeting], .markdown) }
                    Button("Данные JSON…") { model.sheet = .export([meeting], .json) }
                    if meeting.hasAudio {
                        Button("Показать аудио в Finder") {
                            NSWorkspace.shared.open(model.library.audio(meeting.id))
                        }
                    }
                    Divider()
                    Button("Удалить только аудио…", role: .destructive) {
                        model.sheet = .remove(meeting, audioOnly: true)
                    }.disabled(!meeting.hasAudio)
                    Button("Удалить встречу…", role: .destructive) {
                        model.sheet = .remove(meeting, audioOnly: false)
                    }.disabled(!model.deletable(meeting))
                } label: { Label("Ещё", systemImage: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).fixedSize().disabled(model.busy)
            }
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 14) {
                    EditableTitle(model: model, meeting: meeting)
                    Text([meeting.date.formatted(date: .long, time: .shortened), meeting.source, meeting.phase.rawValue]
                        .joined(separator: "   ·   ")).font(.system(size: 13)).foregroundStyle(Paper.muted).lineLimit(2)
                }.frame(maxWidth: .infinity, alignment: .leading)
                TapeButton { if !meeting.flags.isEmpty { tab = .flags } else { model.sheet = .edit(meeting) } }
            }
        }
    }

    private var beforeAnalysis: some View {
        VStack(alignment: .leading, spacing: 20) {
            MeetingActions(model: model, meeting: meeting)
            if meeting.lines.isEmpty && !needsAccessHelp && (!meeting.hasAudio || meeting.complete) {
                Text(meeting.hasAudio ? "Речь не найдена. Проверьте звук в плеере." : "Нет звука и расшифровки. Доступны заметки и метки.")
                    .foregroundStyle(.secondary)
            }
            if !meeting.notes.isEmpty {
                DisclosureGroup("Мои заметки") { Text(meeting.notes).textSelection(.enabled) }
            }
        }
    }

    private var transcript: some View {
        let source = model.reading.rows(meeting)
        let term = query.clean
        let rows = source.filter { row in
            (participantFilter == nil || participantFilter == row.participantKey) &&
            (term.isEmpty || row.text.localizedCaseInsensitiveContains(term) || row.participant.localizedCaseInsensitiveContains(term))
        }
        return LazyVStack(alignment: .leading, spacing: 2) {
            if meeting.hasBothSources {
                HStack(spacing: 12) {
                    ReadingPicker(mode: $model.reading)
                    if source.count < meeting.lines.count {
                        Text("Скрыто · \(meeting.lines.count - source.count)").font(.callout).foregroundStyle(Paper.muted)
                    }
                    Spacer()
                    Text(term.isEmpty ? "Реплик · \(rows.count)" : "Найдено · \(rows.count)").font(.callout).foregroundStyle(Paper.muted)
                }.padding(.bottom, 6)
            }
            if !source.isEmpty {
                ParticipantsView(model: model, page: meeting, lines: source, filter: $participantFilter)
                    .padding(.vertical, 8)
            }
            #if !SHINI_LITE || SHINI_VOICES
            if meeting.hasAudio && meeting.complete && meeting.lines.contains(where: { $0.side == .system }) {
                if meeting.duration > 3 * 3600 || meeting.duration <= 0 {
                    Text("Разделение голосов доступно для записей до трёх часов.").foregroundStyle(Paper.muted)
                } else if meeting.lines.contains(where: { $0.side == .system && ($0.end ?? 0) > $0.at }) {
                    if model.voiceEngine.available {
                        HStack {
                            Text(model.voiceEngine.title + " · на Mac").font(.caption).foregroundStyle(Paper.muted)
                            Spacer()
                            Button(meeting.lines.contains { $0.voice != nil } ? "Уточнить голоса…" : "Разделить голоса…") {
                                model.sheet = .process(meeting, .voices)
                            }.buttonStyle(ActionKey()).controlSize(.small).disabled(model.busy)
                        }.padding(.bottom, 6)
                    } else {
                        SpeakerSetup(model: model, meeting: meeting).padding(.bottom, 8)
                    }
                } else {
                    Text("В записи нет времени окончания реплик. Для разделения голосов нужна расшифровка с таймкодами. Имена можно вписать вручную.").foregroundStyle(Paper.muted)
                }
            }
            #endif
            if rows.isEmpty && !term.isEmpty { Text("Совпадений нет").foregroundStyle(.secondary) }
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, line in
                let starts = !term.isEmpty || index == 0 || rows[index-1].side != line.side ||
                    rows[index-1].participantKey != line.participantKey || line.at - (rows[index-1].end ?? rows[index-1].at) > 2 ||
                    floor(line.at / 60) != floor(rows[index-1].at / 60)
                SpeechRow(line: line, model: model, meeting: meeting, live: false,
                          startsTurn: starts, search: term, reveal: { showLine(line.id) })
                .background(focusedLine == line.id ? Paper.ink.opacity(0.11) : Color.clear,
                            in: RoundedRectangle(cornerRadius: 9))
                .id(line.id)
            }
        }
    }

    private var marks: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Метки · \(meeting.flags.count)").font(.headline)
            if meeting.flags.isEmpty {
                Text("Нажмите закладку в реплике или ⇧⌘M во время звонка.").foregroundStyle(.secondary)
            }
            ForEach(Array(meeting.flags.reversed())) { flag in
                HStack(alignment: .top, spacing: 16) {
                    cue(flag.at)
                    Text(flag.label).textSelection(.enabled)
                    Spacer()
                    if model.mode == .idle, let line = meeting.lines.first(where: { $0.id == flag.lineID }) ?? meeting.nearestLine(to: flag.at) {
                        Button("К реплике") { showLine(line.id) }
                            .buttonStyle(.link).help("Ближайшая по времени реплика")
                    }
                }
            }
        }
    }

    private func cue(_ time: Double) -> some View {
        Button(stamp(time)) { model.playback.play(meeting, library: model.library, at: max(0, time - 1)) }
            .font(.system(.callout, design: .monospaced)).buttonStyle(.link)
            .disabled(!meeting.hasAudio || model.mode != .idle)
    }
}

extension Meeting {
    var hasBothSources: Bool {
        lines.contains { $0.side == .system } && lines.contains { $0.side == .microphone }
    }
}

struct ReadingPicker: View {
    @Binding var mode: ReadingMode
    var body: some View {
        Menu {
            ForEach(ReadingMode.allCases, id:\.self) { value in
                Button(value.rawValue) { mode = value }
            }
        } label: {
            Label(mode.rawValue, systemImage: "line.3.horizontal.decrease.circle")
        }.menuStyle(.borderlessButton).fixedSize()
        .help("Фильтр эха скрывает похожие реплики микрофона. Исходная запись сохраняется.")
    }
}
