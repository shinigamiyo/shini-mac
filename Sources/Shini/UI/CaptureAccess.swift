import AVFoundation
import AppKit
import ScreenCaptureKit
import SwiftUI
import ShiniCore

struct CaptureAccess: Equatable {
    var microphone = AVCaptureDevice.authorizationStatus(for: .audio)
    var screen = CGPreflightScreenCaptureAccess()
    var ready: Bool { screen && microphone == .authorized }

    static let denied = "macOS не разрешила Shini записать звук приложения."
    static func message(_ error: Error) -> String {
        let ns = error as NSError
        if ns.domain == SCStreamErrorDomain && ns.code == SCStreamError.Code.userDeclined.rawValue {
            return denied
        }
        return error.localizedDescription
    }

    static func isAccessWarning(_ text: String) -> Bool {
        let value = text.lowercased()
        return text == denied || value.contains("условия захвата") ||
            value.contains("условия для захвата") || value.contains("user declined") ||
            value.contains("разрешите shini использовать микрофон")
    }
}

/// Refresh every surface together, without issuing permission prompts on launch.
@MainActor
final class PermissionStatus: ObservableObject {
    static let shared = PermissionStatus()
    @Published private(set) var access = CaptureAccess()
    @Published private(set) var requesting = false
    private var watch: Task<Void, Never>?

    func refresh() {
        let now = CaptureAccess()
        if now != access { access = now }
    }

    private func watchChanges() {
        watch?.cancel()
        watch = Task {
            for _ in 0..<45 {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                refresh()
                if access.ready { break }
            }
        }
    }

    func open(_ pane: String) {
        guard let link = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + pane) else { return }
        NSWorkspace.shared.open(link)
        watchChanges()
    }

    func request(_ pane: String) {
        guard !requesting else { return }
        requesting = true
        Task { @MainActor in
            defer { requesting = false }
            if pane == "Microphone" {
                _ = await AVCaptureDevice.requestAccess(for: .audio)
            } else {
                _ = CGRequestScreenCaptureAccess()
            }
            refresh()
            watchChanges()
        }
    }
}

struct AccessShortcut: View {
    @ObservedObject private var status = PermissionStatus.shared
    let show: () -> Void

    var body: some View {
        let ready = status.access.ready
        Button(action: show) {
            HStack(spacing: 7) {
                Image(systemName: ready ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                    .foregroundStyle(ready ? Color.green : Color.orange)
                Text(ready ? "Доступы выданы" : "Нужны разрешения").font(.callout.weight(.medium))
                Spacer()
                Image(systemName: "chevron.right").font(.caption)
            }.padding(.horizontal, 10).frame(height: 32)
                .background(ready ? Color.clear : Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .help("Микрофон и звук приложения")
            .onAppear { status.refresh() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                status.refresh()
            }
    }
}

struct AccessSheet: View {
    @ObservedObject var model: Workspace
    @ObservedObject private var status = PermissionStatus.shared
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Разрешения Shini").font(.title2.bold())
            CaptureAccessView()
            Divider()
            HStack {
                Button("Закрыть") { model.sheet = nil }.buttonStyle(ActionKey()).keyboardShortcut(.cancelAction)
                Spacer()
                if status.access.ready {
                    Button("Выбрать приложение") { model.sheet = .start }.buttonStyle(ActionKey(primary: true))
                }
            }
        }.padding(24).frame(width: 490).background(Paper.page)
    }
}

struct CaptureAccessView: View {
    var recovery = false
    var compact = false
    @ObservedObject private var status = PermissionStatus.shared
    @State private var checking = false
    @State private var result = ""
    @State private var help = false
    private var access: CaptureAccess { status.access }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if recovery {
                Label("В этой записи нет звука", systemImage: "exclamationmark.triangle")
                    .font(.headline).foregroundStyle(.orange)
                Text("После проверки начните новую запись. Прошлый разговор восстановить нельзя.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            if compact && access.ready {
                Label("Микрофон и звук приложения разрешены", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green).font(.callout)
            } else {
                Text(access.ready ? "Оба разрешения получены" : "Для записи нужны два разрешения")
                    .font(.headline)
                row("Микрофон", access.microphone == .authorized,
                    ask: access.microphone == .notDetermined, pane: "Microphone")
                Divider()
                row("Запись экрана и системного звука", access.screen,
                    ask: !access.screen, pane: "ScreenCapture")
                Text("Shini записывает ваш голос и звук выбранного приложения. Изображение не сохраняется.")
                    .font(.callout).foregroundStyle(Paper.muted).fixedSize(horizontal: false, vertical: true)
                if !access.ready || recovery {
                    DisclosureGroup("Переключатель уже включён?", isExpanded: $help) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Перезапустите Shini. Если доступ не появился после обновления, в настройках микрофона выключите и включите Shini. В списке записи экрана уберите прежний Shini кнопкой «−» и добавьте текущий через «+».")
                                .font(.callout).fixedSize(horizontal: false, vertical: true)
                            Button("Показать текущий Shini в Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                            }
                        }.padding(.top, 6)
                    }.font(.callout)
                }
                HStack {
                    Button(checking ? "Проверка…" : "Проверить доступ") { check() }
                        .disabled(checking || status.requesting)
                    if !result.isEmpty {
                        Text(result).font(.callout).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }.buttonStyle(ActionKey())
            .onAppear { status.refresh() }
            .onChange(of: access) { _, _ in result = "" }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                status.refresh()
            }
    }

    private func row(_ title: String, _ granted: Bool, ask: Bool, pane: String) -> some View {
        HStack(spacing: 9) {
            Button { status.open(pane) } label: {
                HStack(spacing: 9) {
                    Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .foregroundStyle(granted ? Color.green : Color.orange).font(.title3)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(.system(size: 13, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                        Text(granted ? "Доступ есть" : "Нет доступа").font(.caption)
                            .foregroundStyle(granted ? Color.green : Color.orange)
                    }
                    Spacer(minLength: 0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).help("Открыть настройки macOS")
            if ask {
                Button("Разрешить") { status.request(pane) }
                    .buttonStyle(ActionKey(primary: true)).disabled(status.requesting)
                    .accessibilityLabel("Разрешить · " + title)
            }
            Button("Настройки", systemImage: "arrow.up.right") { status.open(pane) }
                .accessibilityLabel("Настройки · " + title)
        }.controlSize(.small)
    }

    private func check() {
        status.refresh()
        guard access.ready else {
            result = "Выдайте недостающий доступ и вернитесь в Shini."
            return
        }
        checking = true
        Task { @MainActor in
            defer { checking = false }
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
                result = content.displays.isEmpty ? "Источники пока недоступны." :
                    "Источники доступны. Запись не запускалась."
            } catch {
                result = CaptureAccess.message(error)
            }
        }
    }
}
