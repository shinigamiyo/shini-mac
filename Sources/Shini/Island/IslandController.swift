import AppKit
import Combine
import SwiftUI
import ShiniCore

private final class CameraPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

@MainActor
final class IslandController: NSObject, ObservableObject {
    @Published private(set) var expanded = false
    @Published private(set) var cutout: CGFloat = 88
    @Published private(set) var bar: CGFloat = 28
    @Published private(set) var hint: CallHint?
    @Published private(set) var offering = false
    private var offers = CallOffer()
    private var linkTask: Task<Void, Never>?
    private var offerTimeout: Task<Void, Never>?
    private var lastFinished: UUID?
    private var finishedSource: CallHint?
    private let model: Workspace
    private var mirrors = [CameraPanel]()
    private let panel = CameraPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
    private var subscriptions = Set<AnyCancellable>()
    var editingSpeaker = false
    private var closeTask: Task<Void, Never>?

    init(_ model: Workspace) {
        self.model = model
        super.init()
        configure(panel)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.place() }.store(in: &subscriptions)
        model.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in
            self?.refresh()
        }.store(in: &subscriptions)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.refresh() }.store(in: &subscriptions)
        Timer.publish(every: 1.5, tolerance: 0.25, on: .main, in: .common).autoconnect().sink { [weak self] _ in
            guard let self, self.model.prefs.island, !self.model.hiddenOverlays, !self.model.busy,
                  self.model.sheet == nil, self.model.prefs.suggestCalls ?? true else { return }
            self.refresh()
        }.store(in: &subscriptions)
        refresh()
    }

    private func configure(_ panel: CameraPanel) {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.acceptsMouseMovedEvents = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let view = NSHostingView(rootView: IslandView(island: self, model: model, live: model.live))
        view.sizingOptions = []
        panel.contentView = view
    }

    private func hide() {
        panel.orderOut(nil)
        mirrors.forEach { $0.orderOut(nil) }
    }

    private func refresh() {
        guard model.prefs.island, !model.hiddenOverlays else {
            linkTask?.cancel()
            linkTask = nil
            hide()
            dismissOffer()
            expanded = false
            hint = nil
            return
        }
        let next = !model.busy && model.sheet == nil && (model.prefs.suggestCalls ?? true) ? CallHint.current() : nil
        if let next, model.prefs.chromeLinks == true, next.chromeCandidate {
            guard linkTask == nil else { return }
            linkTask = Task { [weak self] in
                let resolved = await next.resolvingLink()
                guard !Task.isCancelled, let self else { return }
                self.linkTask = nil
                self.present(resolved)
            }
        } else {
            linkTask?.cancel()
            linkTask = nil
            present(next)
        }
    }

    private func present(_ next: CallHint?) {
        let justFinished = model.finishedID != nil && lastFinished != model.finishedID
        lastFinished = model.finishedID
        if justFinished { finishedSource = next }
        if next != finishedSource || lastFinished == nil { finishedSource = nil }
        let visible = next == finishedSource ? nil : next
        // Preserve the suggestion across a brief focus switch. recordHint revalidates the source.
        if visible == nil, offering, !model.busy, model.sheet == nil, model.prefs.suggestCalls ?? true {
            place()
            return
        }
        if visible != hint {
            dismissOffer()
            hint = visible
        }
        if offers.shouldShow(next, now: ProcessInfo.processInfo.systemUptime, suppress: justFinished) {
            offering = true
            offerTimeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(12))
                guard !Task.isCancelled else { return }
                self?.dismissOffer()
            }
        }
        place()
    }

    func dismissOffer() {
        offerTimeout?.cancel()
        offerTimeout = nil
        guard offering else { return }
        offering = false
        place()
    }

    var open: Bool { expanded || offering }

    private func place() {
        let layout = model.prefs.layout
        guard layout.idle || model.busy || offering || (layout.showResult && model.finishedID != nil),
              model.prefs.island, !model.hiddenOverlays, let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 })
                ?? NSScreen.main else { hide(); return }
        let center: CGFloat
        if screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea {
            center = (left.maxX + right.minX) / 2
            let newCutout = max(100, right.minX - left.maxX + 8)
            let newBar = max(screen.safeAreaInsets.top, 30 * layout.height)
            if cutout != newCutout { cutout = newCutout }
            if bar != newBar { bar = newBar }
        } else {
            center = screen.frame.midX
            if cutout != 26 { cutout = 26 }
            let value = max(24, 28 * layout.height)
            if bar != value { bar = value }
        }
        let width = max(cutout + max(172, 190 * layout.width), open ? max(398, 438 * layout.width) : 0)
        let details: CGFloat = model.recording
            ? ((layout.showText && model.mode != .paused) || model.live.value.warning != nil ? 135 : 69)
            : (hint != nil && !model.busy && (hint?.service != nil || model.finishedPage == nil || !layout.showResult) ? 148 : 66)
        let height = bar + (open ? details : 3)
        func show(_ target: CameraPanel, _ x: CGFloat, _ top: CGFloat) {
            let frame = NSRect(x: x - width / 2, y: top - height, width: width, height: height)
            if target.frame != frame { target.setFrame(frame, display: true) }
            if !target.isVisible { target.orderFrontRegardless() }
        }
        show(panel, center, screen.frame.maxY)
        let others = layout.external ? NSScreen.screens.filter { $0 != screen } : []
        while mirrors.count < others.count {
            let mirror = CameraPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            configure(mirror)
            mirrors.append(mirror)
        }
        for (i, mirror) in mirrors.enumerated() {
            if i < others.count { show(mirror, others[i].frame.midX, others[i].frame.maxY) }
            else { mirror.orderOut(nil) }
        }
    }

    func decline() {
        closeTask?.cancel()
        expanded = false
        dismissOffer()
        place()
    }

    func hover(_ inside: Bool) {
        closeTask?.cancel()
        if inside {
            guard !expanded else { return }
            if model.prefs.haptics {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
            }
            expanded = true
            place()
        } else {
            closeTask = Task {
                try? await Task.sleep(nanoseconds: 240_000_000)
                guard !Task.isCancelled, !editingSpeaker else { return }
                expanded = false
                place()
            }
        }
    }
}

private struct IslandView: View {
    @ObservedObject var island: IslandController
    @ObservedObject var model: Workspace
    @ObservedObject var live: Live
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                HStack(spacing: 6) {
                    Circle().fill(lamp).frame(width: 7, height: 7)
                    if model.recording { RecordingBadge(draft: model.draft, value: live.value) }
                    else { Text("Shini").fontWeight(.bold).tracking(-0.4) }
                }.frame(maxWidth: .infinity)
                Color.clear.frame(width: island.cutout)
                HStack(spacing: 5) {
                    if live.value.warning != nil && model.recording {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                    Text(model.recording ? stamp(live.value.elapsed) : (model.busy ? "•••" : (island.hint?.service ?? (model.finishedPage != nil && model.prefs.layout.showResult ? "Итог" : "＋"))))
                        .monospacedDigit()
                }.frame(maxWidth: .infinity)
            }
            .font(.system(size: 12, weight: .medium))
            .frame(height: island.bar)
            .contentShape(Rectangle()).onTapGesture { model.showWindow() }
            if island.open {
                CallControls(island: island, model: model, live: live, draft: model.draft, hint: island.hint, dismiss: island.decline).padding(.top, 6).transition(reduced ? .opacity : .scale(scale: 0.96, anchor: .top).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(.white)
        .background(.black, in: UnevenRoundedRectangle(bottomLeadingRadius: 19, bottomTrailingRadius: 19))
        .contentShape(Rectangle())
        .onHover { island.hover($0) }
        .animation(reduced ? nil : .spring(duration: 0.26, bounce: 0.12), value: island.open)
        .environment(\.colorScheme, .dark)
    }

    private var lamp: Color {
        switch model.mode {
        case .paused: return .orange
        case .running: return .red
        case .opening, .closing: return .yellow
        case .idle: return Paper.sky
        }
    }

}

struct Meter: View {
    let side: Side
    let reading: Readout
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let signal = reading.signals[side] ?? Signal()
        let level = reading.elapsed - signal.receivedAt > 0.8 ? 0 : sqrt(signal.peak)
        let active = scheme == .dark ? Paper.sky : Paper.ink
        HStack(spacing: 2) {
            ForEach(0..<7, id: \.self) { i in
                Capsule()
                    .fill(Float(i) < level * 10 ? active : Color.secondary.opacity(0.38))
                    .frame(width: 3, height: CGFloat([5, 10, 14, 8, 15, 11, 6][i]))
            }
        }.accessibilityLabel(side.rawValue + (level > 0.05 ? " · есть звук" : " · тишина"))
    }
}

private struct RecordingBadge: View {
    @ObservedObject var draft: LiveDraft
    let value: Readout
    var body: some View {
        if draft.cloud && draft.enabled { Label("API", systemImage: "cloud.fill").foregroundStyle(Paper.sky) }
        else if draft.cloudWarning != nil { Text("API !").foregroundStyle(.orange) }
        else if value.micMuted { Image(systemName: "mic.slash.fill") }
        else { Meter(side: .microphone, reading: value) }
    }
}
