import SwiftUI
import ShiniCore

/// A small, local subset of lucide-static. Decode a vector once per glyph.
struct Glyph: View {
    private let name: String
    private let size: CGFloat
    private let fallback: String
    @MainActor private static var images = [String: NSImage]()

    init(_ name: String, size: CGFloat = 17, fallback: String = "circle") {
        self.name = name
        self.size = size
        self.fallback = fallback
    }

    @MainActor private var image: Image {
        if let cached = Self.images[name] { return Image(nsImage: cached) }
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let url = bundle.url(forResource: name, withExtension: "svg", subdirectory: "Lucide"),
              let icon = NSImage(contentsOf: url) else { return Image(systemName: fallback) }
        icon.isTemplate = true
        Self.images[name] = icon
        return Image(nsImage: icon)
    }

    var body: some View {
        image.resizable().scaledToFit().frame(width: size, height: size).accessibilityHidden(true)
    }
}

struct ActionKey: ButtonStyle {
    var danger = false
    var primary = false
    var circular = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.controlSize) private var size
    @State private var over = false

    func makeBody(configuration: Configuration) -> some View {
        let compact = size == .small || size == .mini
        let shape = RoundedRectangle(cornerRadius: circular ? 18 : compact ? 8 : 10, style: .continuous)
        let filled = danger || primary
        configuration.label
            .font(.system(size: compact ? 12 : 13, weight: .semibold))
            .foregroundStyle(filled ? Color.white : Color.primary)
            .padding(.horizontal, circular ? 0 : compact ? 9 : 14)
            .frame(width: circular ? 36 : nil, height: circular ? 36 : nil)
            .frame(minHeight: compact ? 27 : size == .large ? 36 : 33)
            .background(danger ? Color(red: 0.81, green: 0.12, blue: 0.19) : primary ? Paper.key : Paper.page, in: shape)
            .overlay(shape.strokeBorder(filled ? .white.opacity(0.13) : Paper.line))
            .overlay(shape.fill((filled ? Color.black : Color.primary).opacity(
                configuration.isPressed ? 0.16 : over && enabled ? 0.065 : 0)))
            .contentShape(shape).onHover { over = $0 }
            .opacity(enabled ? 1 : 0.48)
    }
}

/// Receive only secondary clicks on this row. Ordinary clicks, drags and scrolling
/// still go to the buttons and scroll view under this transparent overlay.
struct SecondaryClick: NSViewRepresentable {
    let action: () -> Void
    final class HitArea: NSView {
        var open: (() -> Void)?
        override func hitTest(_ point: NSPoint) -> NSView? {
            guard let event = NSApp.currentEvent,
                  event.type == .rightMouseDown ||
                  (event.type == .leftMouseDown && event.modifierFlags.contains(.control)) else { return nil }
            return super.hitTest(point)
        }
        override func rightMouseDown(with event: NSEvent) { open?() }
        override func mouseDown(with event: NSEvent) { open?() }
    }
    func makeNSView(context: Context) -> HitArea { HitArea() }
    func updateNSView(_ view: HitArea, context: Context) { view.open = action }
}

struct MeetingMenu: View {
    @ObservedObject var model: Workspace
    let meeting: Meeting
    let close: () -> Void
    @FocusState private var focus: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            item("Открыть встречу", "book-open") { model.selected = meeting.id }
            item("Изменить встречу…", "file-pen-line") { model.sheet = .edit(meeting) }
            Divider().padding(.vertical, 4)
            item("Сохранить Markdown…", "file-down") { model.sheet = .export([meeting], .markdown) }
            if meeting.hasAudio {
                item("Показать аудио в Finder", "folder-open") {
                    NSWorkspace.shared.open(model.library.audio(meeting.id))
                }
            }
            Divider().padding(.vertical, 4)
            if meeting.hasAudio {
                item("Удалить только аудио…", "volume-x") {
                    model.sheet = .remove(meeting, audioOnly: true)
                }
            }
            if model.deletable(meeting) {
                item("Удалить встречу…", "trash-2", danger: true) {
                    model.sheet = .remove(meeting, audioOnly: false)
                }
            } else {
                Text(model.skipped > 0 ? "Удаление недоступно, часть встреч не прочитана." :
                    "Встреча связана с решениями в других встречах. Удаление недоступно.")
                    .font(.callout).foregroundStyle(Paper.muted).padding(10)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(7).frame(width: 248)
        .background(Paper.page.ignoresSafeArea())
        .onExitCommand(perform: close)
        .onMoveCommand { direction in
            guard direction == .up || direction == .down else { return }
            var keys = ["book-open", "file-pen-line", "file-down"]
            if meeting.hasAudio { keys += ["folder-open", "volume-x"] }
            if model.deletable(meeting) { keys.append("trash-2") }
            let index = keys.firstIndex(of: focus ?? "") ?? (direction == .down ? -1 : 0)
            focus = keys[(index + (direction == .down ? 1 : -1) + keys.count) % keys.count]
        }
    }

    private func item(_ title: String, _ icon: String, danger: Bool = false,
                      action: @escaping () -> Void) -> some View {
        Button(role: danger ? .destructive : nil) {
            close()
            guard !model.busy, model.sheet == nil, model.meetings.contains(where: { $0.id == meeting.id }) else { return }
            action()
        } label: {
            HStack(spacing: 11) {
                Glyph(icon).foregroundStyle(danger ? Color.red : Paper.muted)
                Text(title).foregroundStyle(danger ? Color.red : Color.primary)
                Spacer(minLength: 0)
            }
            .font(.system(size: 14, weight: .medium))
            .padding(.horizontal, 10).frame(height: 35)
        }.buttonStyle(RowStyle(active: focus == icon))
            .focused($focus, equals: icon).focusEffectDisabled()
    }
}
