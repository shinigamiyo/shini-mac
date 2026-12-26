import SwiftUI
import ShiniCore
import EventKit
import Combine

private enum LibraryScope: String, CaseIterable {
    case all = "Все"
    case speech = "Без текста"
    case minutes = "Без итогов"
    case review = "Черновики"

    func includes(_ meeting: Meeting) -> Bool {
        switch self {
        case .all: return true
        case .speech: return meeting.nextProcessingStep == .speech || meeting.nextProcessingStep == .resumeSpeech
        case .minutes: return meeting.nextProcessingStep == .minutes
        case .review: return meeting.draftCount > 0
        }
    }

    var emptyLabel: String {
        switch self {
        case .all: return "Совпадений нет"
        case .speech: return "Все записи расшифрованы"
        case .minutes: return "Нет встреч, ожидающих итогов"
        case .review: return "Нет черновиков решений"
        }
    }
}

struct LibraryView: View {
    @ObservedObject var model: Workspace
    @Environment(\.openWindow) private var openWindow
    @AppStorage("appearance") private var appearance = Appearance.light
    @Environment(\.colorScheme) private var scheme
    @FocusState private var searching: Bool
    @State private var fallback = false
    @State private var searchRequest = 0
    @State private var anchor = ""
    @StateObject private var agenda = Agenda()
    @State private var preparing: Appointment?
    @State private var openDocument = false
    @State private var dismissedReminders = Set<String>()
    @State private var reminder: Appointment?
    @AppStorage("agendaReminders") private var agendaReminders = true
    @AppStorage("autoLocalReview") private var autoLocalReview = false
    @State private var emptyPage = Meeting(title: "", project: "", source: "")
    @State private var search = ""
    @State private var scope = LibraryScope.all
    @State private var project = ""
    @FocusState private var listFocused: Bool
    @State private var menuTarget: UUID?

    private var results: [Meeting] {
        let query = search.clean
        return model.meetings.filter { meeting in
            if meeting.id == model.recordingID { return true }
            return (project.isEmpty || meeting.project == project) &&
                scope.includes(meeting) && meeting.matches(query)
        }
    }

    var body: some View {
        let visible = results
        content(visible)
        .onChange(of: model.optionsRequest) { _, _ in
            if fallback || model.mode != .idle { model.sheet = .preferences }
        }
        .onChange(of: model.openRequest) { _, _ in
            anchor = "open"
            searchRequest += 1
        }
        .onChange(of: model.sheet?.id) { _, id in
            if id == nil {
                preparing = nil
                refreshAgenda()
                model.documentRevision = UUID()
                anchor = model.deferredRoute ? "open" : ""
                model.deferredRoute = false
                searchRequest += 1
            }
        }
        .background(Paper.page.ignoresSafeArea())
        .background {
            Button("Поиск по встречам") {
                if fallback || model.mode != .idle { searching = true }
                else { anchor = "find"; searchRequest += 1 }
            }
                .keyboardShortcut("f").hidden()
        }
        .onAppear {
            model.reveal = { openWindow(id: "library") }
            refreshAgenda()
        }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in refreshAgenda() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refreshAgenda() }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { _ in refreshAgenda() }
        .overlay(alignment: .topTrailing) { alertView }
        .onChange(of: model.meetings.map(\.project)) { _, projects in
            if !projects.contains(project) { project = "" }
        }
        .onChange(of: model.recordingID) { old, new in
            if old != nil && new == nil { resetFilters(); anchor = ""; openDocument = true }
        }
        .onChange(of: visible.map(\.id)) { _, ids in
            if let menuTarget, !ids.contains(menuTarget) { self.menuTarget = nil }
        }
        .onChange(of: scope) { _, _ in selectVisibleMeeting(visible) }
        .onChange(of: project) { _, _ in selectVisibleMeeting(visible) }
        .onChange(of: search) { _, _ in selectVisibleMeeting(visible) }
        .onChange(of: model.selected) { _, selected in
            if let selected, !visible.contains(where: { $0.id == selected }) { resetFilters() }
        }
        .sheet(item: $model.sheet) { sheet in
            modal(sheet, visible)
        }
    }

    @ViewBuilder private func content(_ visible: [Meeting]) -> some View {
        Group {
            if let id = model.recordingID, let meeting = model.activePage {
                VStack(spacing: 0) {
                    banners
                    LiveNotebook(model: model, draft: model.draft, meeting: meeting).id(id)
                }
            } else if fallback || model.mode != .idle {
                native(visible)
            } else {
                VStack(spacing: 0) {
                    banners
                    MeetingChat(model: model, chat: model.conversation, meeting: model.current ?? emptyPage,
                                desk: document(visible))

                }
            }
        }
    }

    @ViewBuilder private var alertView: some View {
            if let event = reminder, !model.busy, model.sheet == nil, agendaReminders {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Скоро встреча", systemImage: "bell").foregroundStyle(.secondary)
                    Text(event.title).font(.headline).lineLimit(2)
                    HStack {
                        Button("Пропустить") { dismiss(event) }.buttonStyle(ActionKey())
                        Button("К встрече") { prepare(event.id) }.buttonStyle(ActionKey(primary: true))
                    }
                }.padding(18).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                    .shadow(color: .black.opacity(0.13), radius: 16, y: 5).padding()
            }
    }

    @ViewBuilder private func modal(_ sheet: Sheet, _ visible: [Meeting]) -> some View {
            Group {
                switch sheet {
                case .people(let page, let pair): ParticipantEditor(model: model, page: page, pair: pair)
                case .detail(let section): OptionsSheet(model: model, options: model.prefs, section: section, focusedDetail: true)
                case .reviewPage(let page):
                    VStack {
                        ScrollView {
                            DecisionsView(model: model, meeting: model.current ?? page) { id in
                                model.sheet = nil
                                DispatchQueue.main.async {
                                    model.reading = .all
                                    anchor = id.uuidString
                                    searchRequest += 1
                                }
                            }
                        }
                        Button("Закрыть") { model.sheet = nil }.keyboardShortcut(.cancelAction)
                    }.padding(24).frame(width: 640, height: 510)
                case .correct(let page, let line): CorrectionView(model: model, page: page, line: line, text: line.text, name: line.name ?? "")
                case .normalize(let page): GlossaryPreview(model: model, page: page)
                case .importFile: ImportSheet(model: model, project: project)
                case .agenda: AgendaView(model: model, project: project)
                case .commitments: CommitmentsView(model: model)
                case .access: AccessSheet(model: model)
                case .start: startForm
                case .settings: OptionsSheet(model: model, options: model.prefs)
                case .summarySettings: OptionsSheet(model: model, options: model.prefs, section: .summary)
                case .chatModels: OptionsSheet(model: model, options: model.prefs, section: .models)
                case .preferences: OptionsSheet(model: model, options: model.prefs, section: .general)
                case .downloads: OptionsSheet(model: model, options: model.prefs, section: .downloads)
                case .edit(let m): EditSheet(model: model, meeting: m)
                case .decision(let m, let d): DecisionSheet(model: model, meeting: m, proposal: d)
                case .updates: UpdatesSheet(model: model)
                case .brief(let m): AgentBriefSheet(model: model, meeting: m)
                case .send(let m, let d, let recipient):
                    PacketSheet(model: model, meeting: m, decision: d, suggestedRecipient: recipient)
                default: ConfirmSheet(model: model, sheet: sheet, visibleIDs: visible.map(\.id))
                }
            }.tint(Paper.ink)
                .preferredColorScheme(appearance.scheme)
    }

    @ViewBuilder private var startForm: some View {
        if let event = preparing {
            let folder = project.isEmpty ? event.calendar : project
            let link: (() -> Void)? = event.link.map { url in
                { _ = NSWorkspace.shared.open(url) }
            }
            StartSheet(model: model, project: folder, title: event.title, occurrence: event.id,
                       context: [event.service, event.clock].joined(separator: "  ·  "),
                       withoutCapture: link, join: link)
        } else {
            StartSheet(model: model, project: project)
        }
    }

    private func refreshAgenda() {
        guard model.sheet == nil, !model.busy else { return }
        let now = Date()
        agenda.refresh(now, onlySelected: true)
        let recorded = Set(model.meetings.compactMap(\.recordedOccurrence))
        dismissedReminders.formIntersection(agenda.items.map(\.id))
        reminder = agenda.items.first { event in
            let seconds = event.time.timeIntervalSince(now)
            return seconds > 0 && seconds <= 120 && !recorded.contains(event.id)
                && !dismissedReminders.contains(event.id)
        }
    }

    private func dismiss(_ event: Appointment) {
        dismissedReminders.insert(event.id)
        reminder = nil
    }

    private func prepare(_ id: String) {
        guard !model.busy, model.sheet == nil else { return }
        refreshAgenda()
        guard let event = agenda.items.first(where: { $0.id == id }) else {
            model.notice = "Событие перенесено или недоступно. Проверьте расписание."
            return
        }
        dismiss(event)
        if let page = model.meetings.first(where: { $0.recordedOccurrence == id }) {
            resetFilters()
            model.selected = page.id
            anchor = "open"
            searchRequest += 1
        } else {
            preparing = event
            model.requestStart()
        }
    }

    @ViewBuilder private var banners: some View {
                if let state = model.analysis {
                    AnalysisBanner(state: state) { model.job?.cancel() }
                } else if let progress = model.progress {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text(progress)
                        Spacer()
                        if model.job != nil { Button("Остановить") { model.job?.cancel() } }
                    }.padding()
                    Divider()
                }
                if let notice = model.notice {
                    HStack {
                        Image(systemName: "info.circle")
                        Text(notice).textSelection(.enabled)
                        Spacer()
                        Button { model.notice = nil } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
                    }.padding().background(.orange.opacity(0.09))
                }
    }

    private func document(_ visible: [Meeting]) -> WorkspaceDocument {
        WorkspaceDocument(model: model, visible: visible, filter: scope.rawValue, project: project,
                          query: search, appearance: appearance, searchRequest: searchRequest,
                          settingsRequest: model.optionsRequest, anchor: anchor, agenda: agenda,
                          openDocument: openDocument, agendaReminders: agendaReminders,
                          autoReview: autoLocalReview, fallback: { fallback = true }) { name, value in
            switch name {
            case "appointment": prepare(value)
            case "agendaReminders": agendaReminders.toggle()
            case "autoLocalReview":
                guard !model.busy else { return }
                autoLocalReview.toggle()
            case "openItem":
                let pair = value.split(separator: "|", maxSplits: 1)
                guard let raw = pair.first, let id = UUID(uuidString: String(raw)),
                      let page = model.meetings.first(where: { $0.id == id }) else { return }
                if !visible.contains(where: { $0.id == id }) { resetFilters() }
                model.selected = id
                anchor = "open"
                if pair.count == 2, let key = UUID(uuidString: String(pair[1])),
                   page.lines.contains(where: { $0.id == key }) {
                    if !model.reading.rows(page).contains(where: { $0.id == key }) { model.reading = .all }
                    anchor = key.uuidString
                }
                searchRequest += 1
            case "projectView":
                resetFilters()
                if model.meetings.contains(where: { $0.project == value }) { project = value }
            case "theme": if let theme = Appearance(rawValue: value) { appearance = theme }
            case "search": search = value
            case "filter": scope = LibraryScope(rawValue: value) ?? .all
            case "folder": project = value
            case "reset": resetFilters()
            case "panel":
                if ["chat","settings","home"].contains(value) { model.playback.stop() }
                if value == "home" { openDocument = false }
            case "classic": fallback = true
            default: model.workspaceAction(name, value)
            }
        }
    }

    private func native(_ visible: [Meeting]) -> some View {
        HStack(spacing: 0) {
            sidebar(visible).frame(width: 274)
            Paper.line.frame(width: 1)
            VStack(spacing: 0) {
                if model.mode != .idle { LiveStrip(model: model, live: model.live).id(model.recordingID) }
                banners
                if let m = model.current {
                    MeetingPage(model: model, meeting: m, libraryQuery: search.clean).id(m.id)
                } else if !model.meetings.isEmpty {
                    ContentUnavailableView {
                        Label("Выберите встречу", systemImage: "sidebar.left")
                    } description: {
                        Text(visible.isEmpty ? scope.emptyLabel : "Откройте запись из списка слева.")
                    } actions: {
                        if visible.isEmpty { Button("Все встречи", action: resetFilters) }
                    }
                } else {
                    QuickStart(model: model)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func sidebar(_ visible: [Meeting]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                ShiniMark()
                Text("Shini").font(.system(size: 24, weight: .bold)).tracking(-1)
                Spacer()
                Button {
                    appearance = scheme == .light ? .dark : .light
                } label: {
                    Glyph(scheme == .light ? "moon" : "sun")
                        .font(.system(size: 15)).frame(width: 32, height: 32)
                }.buttonStyle(RowStyle(bordered: true))
                    .help(scheme == .light ? "Включить тёмную тему" : "Включить светлую тему")
                    .accessibilityLabel(scheme == .light ? "Тёмная тема" : "Светлая тема")
            }.padding(.horizontal, 4).padding(.bottom, 19)
            Button { model.requestStart() } label: {
                HStack(spacing: 10) {
                    Image(systemName: "record.circle")
                    Text("Новая запись").fontWeight(.semibold)
                    Spacer()
                    Text("⌘N").font(.system(size: 12, weight: .medium)).opacity(0.9)
                }.font(.system(size: 14))
            }.buttonStyle(RecordingKey()).disabled(model.busy).padding(.bottom, 6)
            AccessShortcut { model.sheet = .access }.disabled(model.busy).padding(.bottom, 7)
            Group {
                NavigationRow(title: "Импорт записи", icon: "square.and.arrow.down", glyph: "arrow-down-to-line") { model.sheet = .importFile }
                NavigationRow(title: "Календарь", icon: "calendar", glyph: "calendar-days") { model.sheet = .agenda }
                NavigationRow(title: "Мои обещания", icon: "checklist", glyph: "list-checks") { model.sheet = .commitments }
                let updates = model.ledger.pendingUpdates(in: model.meetings).count
                if updates > 0 {
                    NavigationRow(title: "Обновления агентам", icon: "arrow.triangle.2.circlepath",
                                  count: updates) { model.sheet = .updates }
                }
            }.disabled(model.busy)
            Divider().padding(.vertical, 12)
            HStack {
                Text("Встречи").font(.system(size: 14, weight: .semibold))
                Text("\(visible.count)").foregroundStyle(Paper.muted).monospacedDigit()
                Spacer()
                if !model.meetings.isEmpty {
                    Menu {
                        Button("Черновики решений") { scope = .review }
                        Picker("Проект", selection: $project) {
                            Text("Все проекты").tag("")
                            ForEach(Set(model.meetings.map(\.project)).sorted(), id: \.self) { Text($0).tag($0) }
                        }
                        Divider()
                        Button("Обновления агентам") { model.sheet = .updates }.disabled(model.busy)
                        Menu("Экспорт всех встреч") {
                            Button("Веб-кабинет…") { model.sheet = .export(model.meetings, .web) }
                            Button("Архив JSON…") { model.sheet = .export(model.meetings, .json) }
                        }.disabled(model.busy)
                    } label: { Label("Ещё", systemImage: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).fixedSize()
                }
            }.padding(.horizontal, 6).padding(.bottom, 10)
            HStack(spacing: 7) {
                Glyph("search", size: 15).foregroundStyle(Paper.muted)
                TextField("Поиск по встречам", text: $search).textFieldStyle(.plain).focused($searching)
                if search.isEmpty { Text("⌘F").font(.caption).foregroundStyle(Paper.muted) }
                else { Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain) }
            }.padding(.horizontal, 10).frame(height: 32)
                .background(Paper.page, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(searching ? Paper.ink : Paper.line))
            if !model.meetings.isEmpty {
                HStack(spacing: 2) {
                    ForEach([LibraryScope.all, .speech, .minutes], id: \.self) { tab in
                        Button { scope = tab } label: {
                            Text(tab.rawValue).font(.system(size: 12, weight: .semibold))
                                .lineLimit(1).padding(.horizontal, 3).frame(maxWidth: tab == .all ? 50 : .infinity, minHeight: 28)
                                .foregroundStyle(scope == tab ? Paper.ink : Paper.muted)
                        }.buttonStyle(RowStyle(active: scope == tab))
                            .accessibilityAddTraits(scope == tab ? .isSelected : [])
                    }
                }.padding(.top, 8)
                if scope != .all {
                    HStack {
                        Text(scope == .speech ? "Осталось расшифровать аудио" :
                                scope == .minutes ? "Есть текст, можно создать итоги" : "Решения без подтверждения")
                            .font(.caption).foregroundStyle(Paper.muted)
                        Spacer()
                        Button { scope = .all } label: { Glyph("x", size: 14) }
                            .buttonStyle(.plain).accessibilityLabel("Сбросить фильтр")
                    }.padding(.horizontal, 6).padding(.top, 5)
                }
            }
            if !project.isEmpty {
                Button { project = "" } label: {
                    Label(project, systemImage: "xmark.circle")
                        .lineLimit(1).padding(5)
                }.buttonStyle(.link)
            }
            if visible.isEmpty {
                VStack(spacing: 6) {
                    if model.meetings.isEmpty {
                        Text("Здесь появятся записи").foregroundStyle(Paper.muted)
                    } else {
                        Text(scope.emptyLabel).foregroundStyle(Paper.muted)
                        Button("Сбросить фильтры", action: resetFilters).buttonStyle(.link)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(spacing: 3) {
                            ForEach(visible) { meeting in
                                MeetingRow(model: model, meeting: meeting,
                                           capture: meeting.id == model.recordingID ? model.mode : .idle,
                                           menuTarget: $menuTarget) {
                                    listFocused = true
                                    model.selected = meeting.id
                                }.id(meeting.id)
                            }
                        }.padding(.vertical, 4)
                    }
                    .focusable().focused($listFocused).focusEffectDisabled()
                    .onMoveCommand { direction in
                        guard direction == .up || direction == .down else { return }
                        let i = visible.firstIndex { $0.id == model.selected } ?? -1
                        let next = min(visible.count - 1, max(0, i + (direction == .down ? 1 : -1)))
                        if visible.indices.contains(next) { model.selected = visible[next].id }
                    }
                    .onKeyPress(.return) {
                        guard !model.busy, let id = model.selected else { return .ignored }
                        menuTarget = id
                        return .handled
                    }
                    .onChange(of: model.selected, initial: true) { _, id in
                        if let id { reader.scrollTo(id) }
                    }
                }.padding(.top, 5)
                .onChange(of: model.busy) { _, busy in if busy { menuTarget = nil } }
            }
            Divider().padding(.vertical, 8)
            NavigationRow(title: "Настройки", icon: "gearshape", glyph: "settings") {
                model.sheet = .preferences
            }.disabled(model.busy)
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Paper.rail.ignoresSafeArea())
    }

    private func resetFilters() {
        scope = .all
        project = ""
        search = ""
    }

    private func selectVisibleMeeting(_ visible: [Meeting]) {
        guard !visible.contains(where: { $0.id == model.selected }) else { return }
        model.selected = visible.first?.id
    }
}

private struct MeetingRow: View {
    @ObservedObject var model: Workspace
    let meeting: Meeting
    let capture: RecordingState
    @Binding var menuTarget: UUID?
    let select: () -> Void
    @State private var hovering = false
    private var capturing: Bool { capture != .idle }

    private var status: String {
        switch capture {
        case .opening: return "Подключение"
        case .running: return "Идёт запись"
        case .paused: return "Пауза"
        case .closing: return "Сохранение"
        case .idle: break
        }
        if !meeting.overview.isEmpty { return "Итоги готовы" }
        if let step = meeting.nextProcessingStep {
            switch step {
            case .resumeSpeech: return "Текст частично"
            case .minutes: return "Создать итоги"
            case .speech: return step.title
            }
        }
        return meeting.hasAudio ? stamp(meeting.duration) : "Без аудио"
    }

    private var selected: Bool { model.selected == meeting.id }
    private var showing: Bool { menuTarget == meeting.id }
    private var shortTitle: String {
        let defaultName = "Встреча " + meeting.date.formatted(date: .numeric, time: .shortened)
        return meeting.title == defaultName ? "Встреча в " + meeting.date.formatted(date: .omitted, time: .shortened) : meeting.title
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        HStack(spacing: 1) {
            Button(action: select) {
                HStack(spacing: 10) {
                    ZStack {
                        if capturing { Image(systemName: "record.circle.fill").foregroundStyle(.red) }
                        else { Glyph(meeting.hasAudio ? "audio-lines" : "file-text", size: 18) }
                    }
                    .foregroundStyle(meeting.hasAudio ? Paper.ink : Paper.muted)
                    .frame(width: 33, height: 33)
                    .background(selected ? Paper.page : meeting.hasAudio ? Paper.selected : Color.primary.opacity(0.055),
                                in: RoundedRectangle(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(shortTitle).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 4) {
                            Text(meeting.date.formatted(.dateTime.day().month(.abbreviated))).fixedSize()
                            Text("·")
                            if !meeting.warnings.isEmpty {
                                Glyph("triangle-alert", size: 12).foregroundStyle(.orange).help("Проверьте запись")
                            } else if !capturing && !meeting.overview.clean.isEmpty && meeting.nextProcessingStep == nil {
                                Glyph("check", size: 13).foregroundStyle(.green)
                            }
                            Text(status).lineLimit(1)
                        }.font(.system(size: 11)).foregroundStyle(Paper.muted)
                    }
                    Spacer(minLength: 0)
                }.padding(.leading, 9).padding(.vertical, 7).frame(maxWidth: .infinity, minHeight: 54).contentShape(Rectangle())
            }.buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .help(meeting.project + " · " + meeting.title + " · " + status)
            Button { menuTarget = meeting.id } label: {
                Glyph("ellipsis", size: 18).foregroundStyle(hovering || selected ? Color.primary : Paper.muted)
                    .frame(width: 27, height: 29)
            }.buttonStyle(RowStyle(bordered: showing))
                .accessibilityLabel("Действия · " + meeting.title).help("Действия со встречей")
                .disabled(model.busy).padding(.trailing, 5)
        }
        .background(selected ? Paper.selected : showing || hovering ? Color.primary.opacity(0.055) : .clear, in: shape)
        .onHover { hovering = $0 }
        .overlay {
            if !model.busy { SecondaryClick { menuTarget = meeting.id } }
        }
        .popover(isPresented: Binding(get: { showing }, set: { if !$0 && showing { menuTarget = nil } }),
                 arrowEdge: .trailing) {
            MeetingMenu(model: model, meeting: meeting) { menuTarget = nil }
        }
    }
}

private struct LiveStrip: View {
    @ObservedObject var model: Workspace
    @ObservedObject var live: Live

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Circle().fill(model.mode == .paused ? .orange : .red).frame(width: 8, height: 8)
                Text(stamp(live.value.elapsed)).font(.title3.monospacedDigit().weight(.medium))
                if model.recording {
                    MicControl(model: model)
                    Meter(side: live.value.microphoneOnly ? .microphone : .system, reading: live.value).help("Звук звонка")
                    Spacer()
                    TransportButtons(model: model)
                } else {
                    Text(model.mode == .opening ? "Подключаем звук…" : "Сохраняем дорожки…")
                    Spacer()
                }
            }
            .controlSize(.large)
            if model.recording {
                if let id = model.recordingID, let active = model.meetings.first(where: { $0.id == id }) {
                    HStack {
                        Text(active.title).lineLimit(1).fontWeight(.medium)
                        Text("· \(active.source)").lineLimit(1).foregroundStyle(.secondary)
                        Spacer()
                        if model.prefs.sidePanel ?? true, !model.hiddenOverlays {
                            Button("Открыть панель", systemImage: "sidebar.right") { model.panelRequested = true }
                                .buttonStyle(.link)
                        }
                        if model.selected != id {
                            Button("К записи") { model.selected = id }.buttonStyle(.link)
                        }
                    }.font(.callout)
                }
                HStack {
                    TextField("Отметить важное в разговоре…", text: $live.markText)
                        .textFieldStyle(.roundedBorder).onSubmit { model.mark() }
                    Button("Метка", systemImage: "bookmark") { model.mark() }.buttonStyle(SoftKey())
                    Menu {
                        ForEach(["Решение", "Задача", "Вопрос"], id: \.self) { kind in
                            Button(kind) { model.mark(kind) }
                        }
                    } label: { Image(systemName: "chevron.down.circle") }.menuStyle(.borderlessButton).fixedSize().help("Тип метки")
                }.controlSize(.large)
                if model.mode == .running, let warning = live.value.warning {
                    Label(warning + ". Проверьте источник звука.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange).font(.callout)
                }
            }
        }.padding(20).background(Paper.rail)
    }
}
