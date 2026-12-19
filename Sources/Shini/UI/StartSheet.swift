import AppKit
import SwiftUI
import ShiniCore

/// Opening the sheet or choosing a source from the menu never starts capture.
/// Only the explicit record button in a source row commits that exact source.
struct StartSheet: View {
    @ObservedObject var model: Workspace
    @State var project: String
    @State var title = ""
    var occurrence: String? = nil
    @ObservedObject private var permissions = PermissionStatus.shared
    private var allowed: Bool { permissions.access.ready }
    @State private var details = false
    @State private var apps: [NSRunningApplication] = []
    @State private var custom: Source?
    @State private var trial: Source?
    @State private var warning = ""

    private enum Source {
        case app(NSRunningApplication), system
        var name: String {
            switch self {
            case .app(let app): return app.localizedName ?? "Приложение"
            case .system: return "Все звуки Mac"
            }
        }
        var hint: String {
            switch self {
            case .system: return "Все приложения и уведомления"
            case .app(let app): return isBrowser(app) ? "Звук всех вкладок" : "Звук приложения"
            }
        }
    }

    private static func isBrowser(_ app: NSRunningApplication) -> Bool {
        CallHint.browser(app.localizedName ?? "", app.bundleIdentifier)
    }

    /// Suggestions only. There is no inspection of browser tabs, audio or meeting content.
    private func rank(_ app: NSRunningApplication) -> Int {
        let name = (app.localizedName ?? "").lowercased()
        if ["zoom", "teams", "facetime", "телемост", "telemost", "meet", "webex", "vk звонки", "контур.толк"]
            .contains(where: { name.contains($0) }) { return 0 }
        if Self.isBrowser(app) { return 1 }
        if ["telegram", "whatsapp", "discord", "slack"].contains(name) { return 2 }
        return 3
    }

    private var suggested: [NSRunningApplication] {
        Array(apps.filter { rank($0) < 3 }.sorted {
            if rank($0) != rank($1) { return rank($0) < rank($1) }
            return ($0.launchDate ?? .distantPast) > ($1.launchDate ?? .distantPast)
        }.prefix(3))
    }

    var body: some View {
        if let source = trial, allowed {
            SoundCheckView(check: model.soundCheck, name: source.name, hint: source.hint, begin: {
                guard !model.busy else { return }
                model.playback.stop()
                switch source {
                case .app(let app):
                    guard !app.isTerminated else {
                        trial = nil
                        refresh()
                        warning = "Приложение закрылось. Выберите другое."
                        return
                    }
                    model.soundCheck.begin(pid: app.processIdentifier)
                case .system: model.soundCheck.begin(pid: nil)
                }
            }, back: {
                model.soundCheck.discard()
                trial = nil
            }, record: {
                model.soundCheck.discard()
                trial = nil
                start(source)
            })
        } else {
            sources.onAppear { if !allowed { trial = nil } }
        }
    }

    private var sources: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(allowed ? "Где идёт звонок?" : "Подготовка к записи").font(.system(size: 23, weight: .bold)).tracking(-0.5)
                Spacer()
                Button { model.sheet = nil } label: {
                    Image(systemName: "xmark").frame(width: 28, height: 28)
                }.buttonStyle(RowStyle(bordered: true)).keyboardShortcut(.cancelAction).accessibilityLabel("Отмена")
            }
            CaptureAccessView(compact: true)
            if allowed {
                if occurrence != nil { Label(title, systemImage: "calendar").lineLimit(1) }
                Text("Для Meet, Телемоста и VK Звонков в браузере выберите сам браузер.")
                    .foregroundStyle(Paper.muted).fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 8) {
                    if let custom {
                        row(custom)
                    } else if suggested.isEmpty {
                        Text("Откройте приложение звонка и обновите список или выберите источник ниже.")
                            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Paper.rail, in: RoundedRectangle(cornerRadius: 10))
                    } else {
                        ForEach(suggested, id: \.processIdentifier) { app in row(.app(app)) }
                    }
                }
                HStack {
                    Menu {
                        if custom != nil { Button("Вернуться к списку") { custom = nil } }
                        ForEach(apps, id: \.processIdentifier) { app in
                            Button(app.localizedName ?? "Приложение") { custom = .app(app); warning = "" }
                        }
                        Divider()
                        Button("Все звуки Mac, включая уведомления") { custom = .system; warning = "" }
                    } label: { Label("Другой источник", systemImage: "speaker.wave.2") }
                        .menuStyle(.borderlessButton).fixedSize()
                    Spacer()
                    Button("Обновить", systemImage: "arrow.clockwise") { refresh() }.buttonStyle(.link)
                }
                if !warning.isEmpty { Text(warning).foregroundStyle(.red) }
                Divider()
                Toggle("Записывать мой микрофон", isOn: Binding(get: { !model.muteNext }, set: { model.muteNext = !$0 })).toggleStyle(.switch)
                Text(model.muteNext ? "Только звук источника. Проба проверяет обе дорожки." : "Shini убирает эхо колонок перед расшифровкой. Микрофон записывается независимо от кнопки в звонке.")
                    .foregroundStyle(Paper.muted).fixedSize(horizontal: false, vertical: true)
                Text("Нажимая «Записать», вы подтверждаете согласие участников.").font(.caption)
                DisclosureGroup("Название и проект", isExpanded: $details) {
                    ScrollView {
                        VStack(spacing: 10) {
                            TextField("Название по дате и времени", text: $title)
                            ProjectField(model: model, text: $project)
                            if !model.meetings.isEmpty {
                                ProjectBriefView(model: model, project: project.clean.isEmpty ? "Личное" : project.clean)
                            }
                        }.textFieldStyle(.roundedBorder).padding(4)
                    }.frame(height: 116)
                }.foregroundStyle(Paper.muted)
            } else {
                Text("После выдачи разрешений выберите приложение звонка. Запись сама не начнётся.")
                    .foregroundStyle(Paper.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(24).frame(width: 520).background(Paper.page).onAppear { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            permissions.refresh()
            if custom == nil { refresh() }
        }
    }

    private func row(_ source: Source) -> some View {
        HStack(spacing: 9) {
            if case .app(let app) = source, let icon = app.icon {
                Image(nsImage: icon).resizable().frame(width: 38, height: 38)
            } else {
                Image(systemName: "speaker.wave.2.fill").font(.title2).frame(width: 38)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(source.name).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                Text(source.hint).foregroundStyle(Paper.muted).font(.callout)
            }
            Spacer()
            Button("Проверить звук") { trial = source }
                .buttonStyle(ActionKey()).controlSize(.regular).fixedSize().disabled(model.busy)
                .accessibilityLabel("Проверить звук · " + source.name)
            Button { start(source) } label: {
                Label("Записать", systemImage: "record.circle")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.horizontal, 12).frame(height: 33)
            }.buttonStyle(RowStyle(active: true)).fixedSize().disabled(model.busy)
                .accessibilityLabel("Записать \(source.name) с согласия участников")
        }.padding(12)
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Paper.line))
    }

    private func refresh() {
        custom = nil
        warning = ""
        apps = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier
        }.sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }

    private func start(_ source: Source) {
        guard !model.busy else { return }
        let pid: pid_t?
        switch source {
        case .system: pid = nil
        case .app(let app):
            guard !app.isTerminated else {
                refresh()
                warning = "Приложение закрылось. Выберите другое."
                return
            }
            pid = app.processIdentifier
        }
        model.sheet = nil
        model.begin(title: title, project: project, pid: pid, source: source.name, occurrence: occurrence)
    }
}
