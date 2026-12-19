import AppKit
import Combine
import SwiftUI
import ShiniCore

private final class NotePanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class CompanionController: ObservableObject {
    @Published private(set) var open = false
    private let model: Workspace
    private let panel = NotePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                  backing: .buffered, defer: false)
    private var subscriptions = Set<AnyCancellable>()
    private var pending: Task<Void,Never>?
    @Published var pinned = false
    @Published var section = 0
    @Published private(set) var focusRevision = 0
    private var previewSection = 0
    private var dragStart: (Double, Double)?
    private var dragFraction: Double?
    func slide(end: Bool) {
        let y = Double(NSEvent.mouseLocation.y)
        if dragStart == nil { dragStart = (model.prefs.layout.vertical, y) }
        guard let (start, origin) = dragStart else { return }
        let travel = max(1, (panel.screen?.visibleFrame.height ?? 800) - panel.frame.height)
        let fraction = min(1, max(0, start + (y - origin)/travel))
        dragFraction = end ? nil : fraction
        if end { dragStart = nil; model.prefs.layout.vertical = fraction }
        place()
    }

    init(_ model: Workspace) {
        self.model = model
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.hasShadow = true
        panel.isFloatingPanel = true
        panel.acceptsMouseMovedEvents = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle,.stationary]
        let view = NSHostingView(rootView: CompanionRoot(controller: self, model: model))
        view.sizingOptions = []
        panel.contentView = view
        model.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in self?.place() }.store(in: &subscriptions)
        for name in [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification, NSWindow.didChangeScreenNotification] {
            NotificationCenter.default.publisher(for: name).receive(on: RunLoop.main)
                .sink { [weak self] _ in self?.place() }.store(in: &subscriptions)
        }
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.place() }.store(in: &subscriptions)
        NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification, object: panel)
            .receive(on: RunLoop.main).sink { [weak self] _ in
                guard let self, !self.pinned, !self.panel.frame.contains(NSEvent.mouseLocation) else { return }
                self.close()
            }.store(in: &subscriptions)
    }

    private func place() {
        let layout = model.prefs.layout
        guard model.recording, model.prefs.sidePanel ?? true, !model.hiddenOverlays,
              !layout.foregroundOnly || NSApp.isActive,
              let screen = NSScreen.screens.first(where: { $0.localizedName == layout.screen }) ?? NSApp.mainWindow?.screen ?? NSScreen.main else {
            pending?.cancel()
            if open { open = false }
            if pinned { pinned = false }
            if !model.recording && section != 0 { section = 0 }
            panel.orderOut(nil)
            return
        }
        if model.panelRequested {
            model.panelRequested = false
            show(focus: true, section: 0)
            return
        }
        let area = screen.visibleFrame
        let width = open ? min(max(366, 398 * layout.scale), area.width - 12) : (layout.autoHide ? 6 : 54 * layout.scale)
        let height = open ? min(578, area.height - 16) : 180 * layout.scale
        let frame = NSRect(x: layout.left ? area.minX : area.maxX - width,
            y: area.minY + (area.height - height) * (dragFraction ?? layout.vertical), width: width, height: height)
        if panel.hasShadow != (open || !layout.autoHide) { panel.hasShadow = open || !layout.autoHide }
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    func preview(_ index: Int) {
        previewSection = index
        if !open { hover(true) }
    }

    func show(focus: Bool, section: Int) {
        self.section = section
        pending?.cancel()
        if !open { open = true }
        place()
        if focus {
            panel.makeKeyAndOrderFront(nil)
            if section == 0 { focusRevision += 1 }
        }
    }

    func close() {
        pending?.cancel()
        guard open else { return }
        pinned = false
        open = false
        panel.orderOut(nil)
        place()
    }

    func hover(_ inside: Bool) {
        pending?.cancel()
        if dragStart != nil || (inside && open) { return }
        if !inside && !open { previewSection = 0 }
        pending = Task {
            try? await Task.sleep(for: .milliseconds(inside ? 220 : 420))
            guard !Task.isCancelled, model.recording else { return }
            if inside && panel.frame.contains(NSEvent.mouseLocation) {
                show(focus: false, section: previewSection)
            } else if !inside && !pinned && !panel.isKeyWindow && !panel.frame.contains(NSEvent.mouseLocation) {
                close()
            }
        }
    }
}

private struct CompanionRoot: View {
    @ObservedObject var controller: CompanionController
    @ObservedObject var model: Workspace
    @AppStorage("appearance") private var appearance = Appearance.light

    @Environment(\.colorScheme) private var systemScheme

    private func shortcut(_ index: Int, _ icon: String, _ title: String) -> some View {
        Button { controller.show(focus: true, section: index) } label: {
            Image(systemName: icon).font(.system(size: 16 * model.prefs.layout.scale, weight: .medium))
                .foregroundStyle(index == 1 ? Paper.sky : .white)
                .frame(width: 41 * model.prefs.layout.scale, height: 35 * model.prefs.layout.scale).contentShape(Rectangle())
        }.buttonStyle(.plain).help(title).accessibilityLabel(title)
            .onHover { if $0 { controller.preview(index) } }
    }

    var body: some View {
        ZStack {
            if let id = model.recordingID, model.recording {
                CompanionBody(controller: controller, model: model, live: model.live, draft: model.draft)
                    .id(id).opacity(controller.open ? 1 : 0).allowsHitTesting(controller.open)
                    .accessibilityHidden(!controller.open)
            }
            if !controller.open && model.prefs.layout.autoHide {
                Rectangle().fill(Color.black.opacity(0.001)).overlay {
                    if model.prefs.layout.handle { Capsule().fill(Paper.ink.opacity(0.65)).frame(width: 4, height: 94) }
                }
            } else if !controller.open {
                VStack(spacing: 3) {
                    ShiniMark().padding(.bottom, 3)
                    shortcut(0, "square.and.pencil", "Заметки")
                    shortcut(1, "text.quote", "Реплики")
                    shortcut(2, "sparkles", "Спросить")
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(LinearGradient(colors: [Color(red: 0.13, green: 0.17, blue: 0.26), Paper.outline], startPoint: .top, endPoint: .bottom))
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .contentShape(Rectangle()).onHover { controller.hover($0) }
            .environment(\.colorScheme, appearance.scheme ?? systemScheme)
    }
}

private struct CompanionBody: View {
    @ObservedObject var controller: CompanionController
    @ObservedObject var model: Workspace
    @ObservedObject var live: Live
    @ObservedObject var draft: LiveDraft
    @State private var naming: Line?
    @State private var speakerName = ""
    @State private var kind = "Заметка"
    @State private var question = ""
    @State private var response = ""
    @State private var asked = ""
    @State private var asking: Task<Void,Never>?
    @FocusState private var editing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Capsule().fill(Paper.muted.opacity(0.38)).frame(width: 42, height: 4)
                .frame(maxWidth: .infinity).frame(height: 12).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .onChanged { _ in controller.slide(end: false) }.onEnded { _ in controller.slide(end: true) })
                .help("Перетащите панель вверх или вниз")
            HStack {
                ShiniMark()
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.activePage?.source ?? "Встреча").font(.headline).lineLimit(1)
                    Text((model.mode == .paused ? "Пауза · " : "") + stamp(live.value.elapsed))
                        .monospacedDigit().foregroundStyle(.secondary)
                }
                Spacer()
                Button(controller.pinned ? "Открепить" : "Закрепить",
                       systemImage: controller.pinned ? "pin.fill" : "pin") { controller.pinned.toggle() }
                    .labelStyle(.iconOnly).buttonStyle(.plain)
                    .foregroundStyle(controller.pinned ? Paper.ink : Paper.muted)
                    .help(controller.pinned ? "Открепить" : "Оставить панель открытой")
                Button("Свернуть",systemImage:"xmark") { controller.close() }
                    .labelStyle(.iconOnly).buttonStyle(.plain).keyboardShortcut(.cancelAction)
            }
            HStack {
                MicControl(model: model)
                if !model.micMuted { Meter(side: .microphone, reading: live.value) }
                Spacer()
                TransportButtons(model: model)
            }
            if model.mode == .running, let warning = live.value.warning {
                Label(warning, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.orange).lineLimit(2)
            }
            HStack(spacing: 4) {
                ForEach(0..<3) { i in
                    Button { controller.section = i } label: {
                        Text(["Заметки", "Реплики", "Спросить"][i]).font(.headline)
                            .frame(maxWidth: .infinity).frame(height: 34)
                            .foregroundStyle(controller.section == i ? Paper.ink : Paper.muted)
                            .background(controller.section == i ? Paper.page : Color.clear, in: Capsule())
                            .contentShape(Capsule())
                    }.buttonStyle(.plain)
                }
            }.padding(4).background(Paper.rail, in: Capsule())
            switch controller.section {
            case 0: notes
            case 1: transcript
            default: ask
            }
        }.padding(17).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Paper.page).tint(Paper.ink)
            .onChange(of: controller.focusRevision) { _, _ in
                if controller.open && controller.section == 0 { editing = true }
            }
            .onChange(of: controller.open) { _, open in
                if !open { editing = false }
            }.onDisappear { asking?.cancel() }
    }

    private var notes: some View {
        VStack(alignment: .leading, spacing: 10) {
            let flags = model.activePage?.flags ?? []
            ScrollView {
                if flags.isEmpty {
                    ContentUnavailableView("Здесь будут метки", systemImage: "bookmark",
                        description: Text("Запиши мысль и нажми Enter. Сохраним её вместе со временем."))
                }
                LazyVStack(alignment: .leading, spacing: 10) {
                    ForEach(flags.reversed()) { flag in
                        Text(stamp(flag.at)).font(.caption.monospacedDigit()).foregroundStyle(Paper.ink)
                        Text(flag.label).textSelection(.enabled)
                        Divider()
                    }
                }
            }
            if let notice = model.notice { Text(notice).foregroundStyle(.orange).lineLimit(2) }
            HStack(spacing: 5) {
                ForEach(["Заметка","Решение","Вопрос","Задача"],id:\.self) { type in
                    Button(type) { kind = type; editing = true }
                        .buttonStyle(.plain).font(.callout.weight(.medium))
                        .padding(.horizontal, 7).padding(.vertical, 5)
                        .foregroundStyle(type == kind ? Paper.ink : Paper.muted)
                        .background(type == kind ? Paper.selected : Color.clear, in: Capsule())
                }
            }
            HStack {
                TextField(kind + " к этому моменту…", text:$live.markText).focused($editing)
                    .textFieldStyle(.plain).onSubmit { save() }
                Button("Сохранить",systemImage:"arrow.up.circle.fill") { save() }.labelStyle(.iconOnly)
                    .font(.system(size: 27)).foregroundStyle(Paper.ink).buttonStyle(.plain).disabled(live.markText.clean.isEmpty)
            }.padding(11).background(Paper.rail, in: RoundedRectangle(cornerRadius: 14))
            Text("В метки встречи · без отправки").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func save() {
        guard !live.markText.clean.isEmpty else { return }
        model.mark(kind == "Заметка" ? "" : kind)
        editing = true
    }

    @ViewBuilder private var enableDraft: some View {
        if draft.cloud && !draft.enabled {
            CloudConsent(model: model, draft: draft)
        } else {
            Text(draft.status).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal:false, vertical:true)
        }
        if !draft.enabled, let choice = draft.choice {
            Button("Включить на Mac · " + choice.title) { draft.start(model) }.buttonStyle(.borderedProminent)
        }
    }

    private func saveName() {
        guard let naming, !speakerName.clean.isEmpty else { return }
        do { try draft.name(naming, as: speakerName, in: model); self.naming = nil }
        catch { model.notice = error.localizedDescription }
    }

    private var transcript: some View {
        VStack(alignment: .leading, spacing: 11) {
            enableDraft
            if let naming {
                Text(stamp(naming.at) + "  " + naming.text).lineLimit(2)
                HStack {
                    TextField("Имя участника", text: $speakerName).onSubmit(saveName)
                    Button("Готово", action: saveName).buttonStyle(ActionKey(primary: true)).disabled(speakerName.clean.isEmpty)
                    Button { self.naming = nil } label: { Glyph("x", size: 14) }.buttonStyle(.plain)
                }
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 9) {
                    ForEach(draft.visible.reversed()) { line in
                        HStack {
                            Text(stamp(line.at) + "   " + line.participant).font(.caption.bold()).foregroundStyle(line.speakerColor)
                            if line.side == .system {
                                Button {
                                    naming = line
                                    speakerName = line.name ?? ""
                                } label: { Glyph("pencil", size: 14) }.buttonStyle(.plain).help("Указать имя")
                            }
                        }
                        Text(line.text).lineSpacing(4).textSelection(.enabled)
                        Divider()
                    }
                }
            }
            if draft.enabled {
                Button("Выключить распознавание") { draft.stop(); model.showCaptions = false }
            }
            Text(draft.cloud ? "Новые реплики сверху. Готовый текст сохраняется." : "Новые реплики сверху. Время примерное.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var ask: some View {
        let engine = model.prefs.summary
        return VStack(alignment: .leading,spacing: 10) {
            if engine.model.isEmpty {
                Text("Для ответов выбери модель в разделе «Резюме» до следующего звонка.")
            } else if draft.visible.isEmpty {
                enableDraft
            } else {
                ScrollView {
                    if !asked.isEmpty {
                        Text(asked).fontWeight(.semibold).frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 6)
                    }
                    Text(response.isEmpty ? "Например, «Что уже решили и какие вопросы остались?»" : response)
                        .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                }
                TextField("Вопрос по разговору",text:$question,axis:.vertical)
                    .lineLimit(1...4).textFieldStyle(.roundedBorder).disabled(asking != nil)
                if question.count > 1200 { Text("Сократи вопрос до 1200 знаков.").foregroundStyle(.orange) }
                Text(engine.caption + " · вопрос и последние реплики, до 24 000 знаков. Без звука и заметок." +
                    (engine.route == .openAI ? " Платный запрос." : ""))
                    .font(.caption).foregroundStyle(.secondary)
                if asking != nil {
                    Button("Отменить ожидание") { asking?.cancel() }
                } else {
                    Button(engine.route == .openAI ? "Отправить в OpenAI" : "Спросить на Mac") {
                        let rows = draft.visible
                        let input = question
                        asked = input
                        response = "Готовим ответ…"
                        asking = Task {
                            defer { asking = nil }
                            do {
                                let answer = try await CallQuestion.answer(input, lines: rows, engine: engine)
                                try Task.checkCancellation()
                                response = answer
                            } catch { response = Task.isCancelled ? "Ожидание отменено" : error.localizedDescription }
                        }
                    }.buttonStyle(.borderedProminent).disabled(question.clean.isEmpty || question.count > 1200)
                }
            }
        }
    }
}
