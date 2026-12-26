import SwiftUI
import ShiniCore

struct MeetingChat: View {
    @ObservedObject var model: Workspace
    @ObservedObject var chat: ChatState
    let meeting: Meeting
    var desk: WorkspaceDocument? = nil
    private var project: Bool { chat.selectedProject == meeting.project }
    @State private var turns = [Exchange]()
    @State private var followReply = true
    @State private var choosing = false
    @State private var failure: String?
    @Environment(\.colorScheme) private var scheme
    @State private var nativeFallback = false
    @State private var historyVersion = UUID()
    @FocusState private var writing: Bool

    private var scope: ChatState.Scope { project ? .project(meeting.project) : .single(meeting.id) }
    private var engine: Engine { model.prefs.chat ?? model.prefs.summary }
    private var cloud: Bool { engine.route == .openAI }
    private var pending: Bool { chat.running == scope }
    private var draft: String { chat.drafts[scope] ?? "" }
    private var pages: [Meeting] {
        (project ? model.meetings.filter { $0.project == meeting.project } : [meeting]).filter { !$0.lines.isEmpty }
    }
    private var ready: Bool {
        !pages.isEmpty && !model.busy && engine.textAvailable && chat.running == nil &&
        !draft.clean.isEmpty && draft.count <= 2000 && failure == nil
    }

    var body: some View {
        VStack(spacing: 10) {
            if desk == nil {
            HStack(spacing: 6) {
                ChoiceStrip(items: [false, true], selected: project, columns: 2,
                            title: { $0 ? "Проект" : "Встреча" }) { isProject in
                    chat.selectedProject = isProject ? meeting.project : nil
                }.frame(width: 188)
                Spacer()
                if project {
                    Text("\(meeting.project) · Встреч с текстом   \(pages.count)")
                        .foregroundStyle(Paper.muted).lineLimit(1).help(meeting.project)
                }
            }
            }
            if nativeFallback {
                nativeContent
            } else {
                solidContent
                    .popover(isPresented: $choosing, attachmentAnchor: .point(.bottomLeading), arrowEdge: .top) {
                        picker
                    }
            }
        }
        .onChange(of: meeting.id) { _, _ in if project { reload() } }
        .onChange(of: scope, initial: true) { _, _ in followReply = true; reload() }
        .onChange(of: chat.revision) { _, _ in reload() }
        .onChange(of: pages.map(\.id)) { _, _ in reload() }
    }

    private var nativeContent: some View {
        Group {
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        if turns.isEmpty && !pending { starters }
                        ForEach(turns) { item in
                            exchange(item).id(item.id)
                        }
                        if pending {
                            VStack(alignment: .leading, spacing: 12) {
                                question(draft)
                                if chat.preview.isEmpty {
                                    HStack { ProgressView().controlSize(.small); Text("Ищу ответ в репликах…").foregroundStyle(Paper.muted) }
                                } else {
                                    AnswerBody(source: chat.preview)
                                }
                                Color.clear.frame(height: 1).id("reply-end")
                            }.id("pending")
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 10).padding(.horizontal, 4)
                }
                .onScrollPhaseChange { _, phase, context in
                    if pending && (phase == .interacting || phase == .idle) {
                        let geometry = context.geometry
                        followReply = geometry.visibleRect.maxY >= geometry.contentSize.height - 44
                    }
                }
                .onChange(of: chat.preview) { _, text in
                    if pending && followReply && !text.isEmpty { reader.scrollTo("reply-end", anchor: .bottom) }
                }
                .onChange(of: turns.last?.id, initial: true) { _, id in
                    if let id, followReply { reader.scrollTo(id, anchor: .top) }
                }
                .onChange(of: pending) { _, active in
                    if active {
                        followReply = true
                        reader.scrollTo("pending", anchor: .bottom)
                    }
                }
            }
            if let error = failure ?? chat.errors[scope] {
                Text(error).font(.callout).foregroundStyle(.red).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            composer
        }
    }

    private var solidContent: some View {
        let key = (project ? "project:" + meeting.project : "meeting:" + meeting.id.uuidString)
            + "|" + engine.caption + "|" + String(engine.port)
        return SolidChat(scope: key + "|" + meeting.id.uuidString, state: [
            "dark": scheme == .dark, "draft": draft, "count": draft.count, "cloud": cloud,
            "model": engine.textAvailable ? engine.caption : "Выбрать модель",
            "locked": chat.running != nil || model.busy, "pending": pending,
            "enabled": !pages.isEmpty && !model.busy && engine.textAvailable && chat.running == nil
                && draft.count <= 2000 && failure == nil,
            "project": project, "empty": pages.isEmpty, "error": failure ?? chat.errors[scope] ?? "",
            "preview": pending ? AnswerBody(source: chat.preview).webRuns : []
        ], historyVersion: historyVersion, history: {
            turns.map { item -> [String: Any] in
                let quotes = ChatSources(links: item.links, pages: pages, project: project).quotes
                return ["id": item.id.uuidString, "question": item.question, "model": item.model,
                        "partial": item.partial,
                        "runs": AnswerBody(source: item.answer, citations: Set(item.links.map(\.number))).webRuns,
                        "rows": quotes.map { row -> [String: Any] in
                            ["id": row.id, "meeting": row.meeting.uuidString, "line": row.line.id.uuidString,
                             "speaker": row.line.speaker, "time": stamp(row.line.at),
                             "title": project ? row.title : "", "text": row.line.text]
                        }]
            }
        }, action: { name, value in
            guard model.sheet == nil else { return }
            if desk != nil && model.selected != nil && model.selected != meeting.id { return }
            switch name {
            case "scope": chat.selectedProject = value == "project" ? meeting.project : nil
            case "draft" where !pending: chat.drafts[scope] = value
            case "send" where draft == value: send()
            case "stop" where pending: chat.cancel()
            case "model" where chat.running == nil && !model.busy: choosing = true
            case "copy":
                guard let turn = turns.first(where: { $0.id.uuidString == value }) else { return }
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(turn.answer, forType: .string)
            default: desk?.action(name, value)
            }
        }, fallback: {
            if let desk { desk.fallback() } else { nativeFallback = true }
        }, desk: desk)
    }

    private func reload() {
        historyVersion = UUID()
        do {
            turns = try model.library.dialogue(meeting, project: project, archive: model.meetings)
            failure = nil
        } catch { turns = []; failure = "Не удалось открыть историю. Файл оставлен без изменений." }
    }

    private var starters: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Glyph("messages-square", size: 22).foregroundStyle(Paper.ink)
                Text(pages.isEmpty ? "Пока нет расшифровки" : project ? "Спросите о проекте" : "Что хотите уточнить?")
                    .font(.title2.bold())
            }
            if pages.isEmpty {
                Text(project ? "У встреч проекта пока нет текста." : "Расшифруйте запись или выберите проект с готовым текстом.")
                    .foregroundStyle(Paper.muted)
            } else {
                ForEach(project ? ["Что изменилось от встречи к встрече?", "Какие вопросы ещё не закрыты?", "Кто что обещал и к какому сроку?"] :
                            ["О чём договорились?", "Что нужно сделать и кто отвечает?", "Какие риски обсуждали?"], id: \.self) { input in
                    Button { chat.drafts[scope] = input; writing = true } label: {
                        HStack(spacing: 9) {
                            Glyph("corner-down-right", size: 15).foregroundStyle(Paper.ink)
                            Text(input).multilineTextAlignment(.leading)
                        }.padding(.vertical, 8).padding(.horizontal, 10)
                    }.buttonStyle(RowStyle())
                }
            }
        }.padding(.top, 8)
    }

    private func question(_ value: String) -> some View {
        Text(value).font(.system(size: 14)).lineSpacing(3).textSelection(.enabled)
            .padding(.vertical, 10).padding(.horizontal, 15)
            .background(Paper.selected, in: RoundedRectangle(cornerRadius: 16))
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func exchange(_ item: Exchange) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            question(item.question)
            AnswerBody(source: item.answer, citations: Set(item.links.map(\.number)))
                .padding(.top, 6)
            HStack(spacing: 9) {
                CopyMeetingText(title: "Скопировать ответ", iconOnly: true) { item.answer }
                    .buttonStyle(.plain).frame(width: 26, height: 28)
                Text(item.model).lineLimit(1)
                if item.partial { Text("По выборке").help("Часть истории или реплик не поместилась в запрос.") }
            }.font(.caption).foregroundStyle(Paper.muted)
            ChatSources(links: item.links, pages: pages, project: project)
        }
    }

    private var picker: some View {
        ChatModels(model: model, engine: engine) { updated, dismiss in
            model.prefs.chat = updated
            chat.errors[scope] = nil
            if dismiss { choosing = false }
        } settings: { choosing = false; model.sheet = .chatModels }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: 7) {
            VStack(spacing: 11) {
                TextField("Задайте вопрос…", text: Binding(get: { draft }, set: { chat.drafts[scope] = $0 }), axis: .vertical)
                    .textFieldStyle(.plain).padding(.horizontal, 7).padding(.top, 5).font(.system(size: 15)).lineLimit(1...4).focused($writing)
                    .disabled(pending)
                    .onSubmit {
                        if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                            if let editor = NSApp.keyWindow?.firstResponder as? NSTextView {
                                editor.insertText("\n", replacementRange: editor.selectedRange())
                            } else {
                                chat.drafts[scope] = draft + "\n"
                            }
                        } else {
                            send()
                        }
                    }
                HStack(spacing: 6) {
                    Button { choosing = true } label: {
                        HStack(spacing: 7) {
                            Glyph(cloud ? "cloud" : "cpu", size: 16)
                            Text(engine.textAvailable ? engine.caption : "Выбрать модель").lineLimit(1)
                            Glyph("chevron-down", size: 13)
                        }.padding(.horizontal, 9).frame(height: 31)
                    }.buttonStyle(RowStyle()).disabled(chat.running != nil || model.busy)
                        .accessibilityLabel("Модель чата").accessibilityValue(engine.caption)
                        .popover(isPresented: $choosing, arrowEdge: .top) {
                            picker
                        }
                    Spacer(minLength: 1)
                    if draft.count > 1800 { Text("\(draft.count)/2000").font(.caption) }
                    if pending {
                        Button { chat.cancel() } label: {
                            RoundedRectangle(cornerRadius: 3).frame(width: 13, height: 13)
                        }.buttonStyle(ActionKey(primary: true, circular: true))
                            .accessibilityLabel("Остановить ответ").help("Остановить ответ")
                    } else {
                        Button(action: send) { Glyph("arrow-up", size: 19) }
                            .buttonStyle(ActionKey(primary: true, circular: true)).disabled(!ready)
                            .accessibilityLabel(cloud ? "Отправить в OpenAI" : "Отправить")
                            .help(cloud ? "Отправить в OpenAI" : "Отправить")
                    }
                }
            }.padding(11).background(Paper.page, in: RoundedRectangle(cornerRadius: 21, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 21, style: .continuous)
                    .strokeBorder(writing ? Paper.ink.opacity(0.55) : Paper.line))
                .shadow(color: .black.opacity(0.06), radius: 10, y: 3)
            if engine.route == .device && !engine.textAvailable {
                Button("Модель недоступна · Выбрать другую") { choosing = true }.buttonStyle(.link)
            }
            if cloud {
                Text("Платный API OpenAI · Вопрос, история и реплики без аудио и личных заметок")
                    .font(.caption).foregroundStyle(Paper.muted).fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 7)
            }
        }.padding(.horizontal, 3)
    }
    private func send() {
        if ready { chat.send(scope, meeting: meeting, engine: engine, model: model) }
    }
}
