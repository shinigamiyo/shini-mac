import AppKit
import AVFoundation
import SwiftUI
import ShiniCore

/// The user must confirm consent for the selected source before any capture.
struct StartSheet: View {
    @ObservedObject var model: Workspace
    @State var project: String
    @State var title = ""
    var occurrence: String? = nil
    var context = ""
    var withoutCapture: (() -> Void)? = nil
    var join: (() -> Void)? = nil

    @State private var selected: Source?
    @State private var chosenApp: NSRunningApplication?
    @State private var details = false
    @State private var selectingApp = false
    @State private var trial: Source?
    @State private var warning = ""
    @State private var mute = false
    @State private var allowed = false
    @State private var consented = false

    private enum Source {
        case app(NSRunningApplication), system, microphone

        var name: String {
            switch self {
            case .app(let app): return app.localizedName ?? "Приложение"
            case .system: return "Все звуки Mac"
            case .microphone: return "Только микрофон"
            }
        }
        var hint: String {
            switch self {
            case .system: return "Все приложения и уведомления"
            case .app(let app): return CallHint.browser(name, app.bundleIdentifier) ? "Звук всех вкладок" : "Звук приложения"
            case .microphone: return "Для разговора в одной комнате"
            }
        }
        var room: Bool {
            if case .microphone = self { return true }
            return false
        }
        var pid: pid_t? {
            if case .app(let app) = self { return app.processIdentifier }
            return nil
        }
        var available: Bool {
            if case .app(let app) = self { return !app.isTerminated }
            return true
        }
    }

    private var ready: Bool {
        selected != nil && allowed && consented && !model.busy
    }

    var body: some View {
        if let source = trial {
            SoundCheckView(check: model.soundCheck, name: source.name, hint: source.hint, begin: {
                guard ready, validate(source) else { return }
                model.playback.stop()
                model.soundCheck.begin(pid: source.pid)
            }, back: {
                model.soundCheck.discard()
                trial = nil
            }, record: {
                model.soundCheck.discard()
                trial = nil
                start(source)
            })
        } else {
            preparation
        }
    }

    private var preparation: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 10) {
                Text(title.clean.isEmpty ? "Новая запись" : title.clean)
                    .font(.system(size: 24, weight: .semibold)).tracking(-0.65)
                    .lineLimit(2).help(title)
                Spacer(minLength: 0)
                Button { model.sheet = nil } label: {
                    Glyph("x").frame(width: 28, height: 28)
                }.buttonStyle(RowStyle()).keyboardShortcut(.cancelAction).accessibilityLabel("Закрыть")
            }
            HStack(spacing: 8) {
                if occurrence != nil { Glyph("calendar-days", size: 15) }
                Text(context.isEmpty ? (occurrence == nil ? "Название можно добавить и после встречи." : project) : context)
                    .lineLimit(2).help(context)
                Spacer(minLength: 0)
                if let join {
                    Button(action: join) {
                        HStack(spacing: 5) { Text("Открыть ссылку"); Glyph("arrow-up-right", size: 14) }
                    }.buttonStyle(.link).fixedSize()
                }
            }.foregroundStyle(Paper.muted)
            Paper.line.frame(height: 1)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Что записывать?").font(.system(size: 17, weight: .semibold))
                    sourceRow(forRoom: false)
                    sourceRow(forRoom: true)
                    if let source = selected {
                        if !source.room { sourceOptions(source) }
                        RecordingAccess(room: source.room, ready: $allowed)
                            .id(source.room)
                    }
                    DisclosureGroup("Название и проект", isExpanded: $details) {
                        VStack(spacing: 10) {
                            TextField("Название по дате и времени", text: $title)
                            ProjectField(model: model, text: $project)
                            if !model.meetings.isEmpty {
                                ProjectBriefView(model: model, project: project.clean.isEmpty ? "Личное" : project.clean)
                            }
                        }.textFieldStyle(.roundedBorder).padding(4)
                    }.foregroundStyle(Paper.muted)
                    if !warning.isEmpty { Text(warning).foregroundStyle(.red) }
                }.padding(3)
            }
            HStack(spacing: 12) {
                Glyph("shield-check", size: 20).foregroundStyle(Paper.muted)
                VStack(alignment: .leading, spacing: 8) {
                    if selected != nil {
                        Toggle("Все участники согласны на запись", isOn: $consented)
                            .toggleStyle(.checkbox).fontWeight(.medium)
                    }
                    Text(consent).font(.system(size: 13)).lineSpacing(3)
                        .fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.padding(13).background(Paper.rail, in: RoundedRectangle(cornerRadius: 12))
            HStack {
                Button(withoutCapture == nil ? "Отмена" : "Без записи") {
                    model.sheet = nil
                    withoutCapture?()
                }.buttonStyle(.plain)
                Spacer()
                Button {
                    if let selected { start(selected) }
                } label: {
                    Text(buttonTitle).frame(minWidth: 215, minHeight: 40)
                }.buttonStyle(ActionKey(primary: true)).disabled(!ready)
            }
        }
        .padding(28)
        .frame(width: 530, height: sheetHeight)
        .background(Paper.page)
        .onAppear { if selected == nil { mute = model.muteNext } }
    }

    private var sheetHeight: CGFloat {
        let compact = selected == nil && !details
        let available = (NSScreen.main?.visibleFrame.height ?? 900) - 100
        return min(max(available, 420), compact ? 530 : 660)
    }

    private var buttonTitle: String {
        if selected == nil { return "Выберите источник" }
        return allowed ? "Начать запись" : "Нужен доступ к звуку"
    }

    private var consent: String {
        guard let source = selected else {
            return "Выберите источник звука. Запись начнётся только после подтверждения согласия участников."
        }
        if !source.room && !mute {
            return "Shini пишет ваш микрофон независимо от кнопки в звонке."
        }
        return source.room ? "Звуки приложений не записываются." :
            "На встрече микрофон выключен. Для проверки звука Shini запишет и микрофон."
    }

    private func sourceRow(forRoom: Bool) -> some View {
        let active = selected?.room == forRoom
        let label = forRoom ? "Только микрофон" :
            (active && mute ? "Только " : "Микрофон и ") +
            (active && selected?.pid != nil ? (selected?.name ?? "") : "звук Mac")
        let subtitle = forRoom ? "Для разговора в одной комнате" :
            (active ? selected?.hint ?? "" : "Для созвона в браузере или приложении")
        return Button {
            if !active {
                // Keep an app restriction when returning from room mode.
                selected = forRoom ? .microphone : (chosenApp.map(Source.app) ?? .system)
                warning = ""
                allowed = false
                consented = false
            }
        } label: {
            HStack(spacing: 14) {
                Glyph(forRoom ? "headphones" : "mic", size: 21, fallback: "headphones")
                VStack(alignment: .leading, spacing: 5) {
                    Text(label).font(.system(size: 15, weight: .semibold)).lineLimit(1).help(label)
                    Text(subtitle).font(.system(size: 13)).foregroundStyle(Paper.muted)
                }
                Spacer(minLength: 0)
                Circle().strokeBorder(active ? Paper.ink : Paper.muted, lineWidth: active ? 6 : 1)
                    .frame(width: 19, height: 19)
            }.padding(.horizontal, 18).frame(minHeight: 70)
        }.buttonStyle(RowStyle(active: active, bordered: true))
            .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func sourceOptions(_ source: Source) -> some View {
        HStack(spacing: 10) {
            Button(source.pid == nil ? "Выбрать приложение" : "Сменить источник") {
                selectingApp = true
            }.buttonStyle(.link).popover(isPresented: $selectingApp) {
                RecordingAppList(selected: source.pid) { app in
                    if source.pid != app?.processIdentifier { consented = false }
                    chosenApp = app
                    selected = app.map(Source.app) ?? .system
                    warning = ""
                    selectingApp = false
                }
            }
            Spacer(minLength: 0)
            Toggle("Микрофон", isOn: Binding(get: { !mute }, set: {
                mute = !$0
                consented = false
            })).toggleStyle(.switch)
            Button("Проверить звук") { trial = source }
                .buttonStyle(ActionKey()).disabled(!ready)
                .help("Короткая проба проверит обе дорожки, включая микрофон")
        }.controlSize(.small)
    }

    private func validate(_ source: Source) -> Bool {
        guard source.available else {
            trial = nil
            selected = nil
            chosenApp = nil
            allowed = false
            consented = false
            warning = "Приложение закрылось. Выберите другое."
            return false
        }
        let permissions = PermissionStatus.shared
        permissions.refresh()
        guard source.room ? permissions.access.microphone == .authorized : permissions.access.ready else {
            trial = nil
            allowed = false
            consented = false
            return false
        }
        return true
    }

    private func start(_ source: Source) {
        guard ready, validate(source) else { return }
        model.muteNext = !source.room && mute
        model.sheet = nil
        model.begin(title: title, project: project, pid: source.pid, source: source.name,
                    occurrence: occurrence, microphoneOnly: source.room)
    }
}

/// Microphone-only recording does not require access to Mac audio.
private struct RecordingAccess: View {
    let room: Bool
    @Binding var ready: Bool
    @ObservedObject private var permissions = PermissionStatus.shared

    var body: some View {
        let access = permissions.access
        let allowed = room ? access.microphone == .authorized : access.ready
        VStack(spacing: 0) {
            if !allowed {
                if room {
                    HStack {
                        Text("Для записи в комнате разрешите доступ к микрофону.")
                        Spacer()
                        Button(access.microphone == .notDetermined ? "Разрешить" : "В настройки") {
                            if access.microphone == .notDetermined { permissions.request("Microphone") }
                            else { permissions.open("Microphone") }
                        }.buttonStyle(ActionKey()).disabled(permissions.requesting)
                    }
                } else {
                    CaptureAccessView(compact: true)
                }
            }
        }
        .onAppear { permissions.refresh() }
        .onChange(of: allowed, initial: true) { _, value in ready = value }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            permissions.refresh()
        }
    }
}

private struct RecordingAppList: View {
    let selected: pid_t?
    let choose: (NSRunningApplication?) -> Void
    @State private var search = ""
    @State private var apps: [NSRunningApplication] = []

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Glyph("search", size: 16)
                TextField("Поиск приложения", text: $search)
                Button("Обновить") { refresh() }.buttonStyle(.link)
            }
            ScrollView {
                LazyVStack(spacing: 4) {
                    if search.clean.isEmpty { row(nil) }
                    ForEach(apps.filter { search.clean.isEmpty || ($0.localizedName ?? "").localizedCaseInsensitiveContains(search.clean) },
                            id: \.processIdentifier) { app in row(app) }
                }
            }
            Text("Для звонка в браузере Shini запишет все его вкладки.").foregroundStyle(Paper.muted)
        }.padding(18).frame(width: 360, height: 340).onAppear { refresh() }
    }

    private func row(_ app: NSRunningApplication?) -> some View {
        let active = selected == app?.processIdentifier
        return Button { choose(app) } label: {
            HStack {
                if let icon = app?.icon { Image(nsImage: icon).resizable().frame(width: 22, height: 22) }
                else { Glyph("audio-lines", size: 20).frame(width: 22, height: 22) }
                Text(app?.localizedName ?? "Все звуки Mac").lineLimit(1)
                Spacer()
                if active { Glyph("check", size: 16) }
            }.padding(9)
        }.buttonStyle(RowStyle(active: active)).accessibilityAddTraits(active ? .isSelected : [])
    }

    private func rank(_ app: NSRunningApplication) -> Int {
        let name = (app.localizedName ?? "").lowercased()
        if ["zoom", "teams", "facetime", "телемост", "telemost", "meet", "webex", "vk звонки", "контур.толк"]
            .contains(where: { name.contains($0) }) { return 0 }
        if CallHint.browser(name, app.bundleIdentifier) { return 1 }
        if ["telegram", "whatsapp", "discord", "slack"].contains(name) { return 2 }
        return 3
    }

    private func refresh() {
        apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
        }.sorted {
            let priority = rank($0), other = rank($1)
            if priority != other { return priority < other }
            if priority < 3 { return ($0.launchDate ?? .distantPast) > ($1.launchDate ?? .distantPast) }
            return ($0.localizedName ?? "") < ($1.localizedName ?? "")
        }
    }
}
