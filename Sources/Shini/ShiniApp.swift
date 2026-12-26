import AppKit
import SwiftUI
import ShiniCore

@main
struct ShiniApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    @AppStorage("appearance") private var appearance = Appearance.light

    var body: some Scene {
        Window(AppProfile.displayName, id: "library") {
            LibraryView(model: delegate.model)
                .frame(minWidth: 760, minHeight: 570)
                .tint(Paper.ink)
                .preferredColorScheme(appearance.scheme)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 854)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Настройки…") { delegate.model.showWindow(); delegate.model.optionsRequest += 1 }
                    .keyboardShortcut(",")
                    .disabled(delegate.model.busy || delegate.model.sheet != nil)
            }
            RecordingCommands(model: delegate.model)
        }
        MenuBarExtra(AppProfile.displayName, systemImage: delegate.model.recording ? "record.circle.fill" : "waveform") {
            QuickMenu(model: delegate.model)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = Workspace()
    private var island: IslandController?
    private var companion: CompanionController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        SoundCheck.removeInterruptedTrials()
        island = IslandController(model)
        companion = CompanionController(model)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if model.soundCheck.capturing {
            model.soundCheck.discard()
        }
        if model.busy {
            model.showWindow()
            model.notice = "Перед выходом завершите запись или остановите обработку. Дождитесь сохранения."
            return .terminateCancel
        }
        model.conversation.cancel()
        return .terminateNow
    }
}

struct RecordingCommands: Commands {
    @ObservedObject var model: Workspace

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Новая запись") { model.requestStart() }
                .keyboardShortcut("n")
                .disabled(model.busy)
        }
        CommandMenu("Встреча") {
            Button("Поставить метку") { model.mark() }.keyboardShortcut("m", modifiers: [.command, .shift])
                .disabled(!model.recording)
            Button(model.mode == .paused ? "Продолжить" : "Пауза") { model.pause() }
                .keyboardShortcut("p", modifiers: [.command, .shift]).disabled(!model.recording)
            Button("Завершить запись") { model.finish() }
                .keyboardShortcut(".", modifiers: [.command, .shift]).disabled(!model.recording)
        }
    }
}

struct QuickMenu: View {
    @ObservedObject var model: Workspace
    var body: some View {
        Button("Открыть " + AppProfile.displayName) { model.showWindow() }
        Button(model.hiddenOverlays ? "Показать островок и панель" : "Скрыть островок и панель") {
            model.panelRequested = false
            model.showCaptions = false
            model.hiddenOverlays.toggle()
        }
        if model.recording {
            Button("Метка") { model.mark() }
            Button(model.mode == .paused ? "Продолжить" : "Пауза") { model.pause() }
            Button("Завершить запись") { model.finish() }
        } else {
            Button("Новая запись") { model.requestStart() }.disabled(model.busy)
        }
        Divider()
        Button("Настройки…") { model.showWindow(); model.optionsRequest += 1 }.disabled(model.busy || model.sheet != nil)
        Button("Выйти") { NSApp.terminate(nil) }
    }
}
