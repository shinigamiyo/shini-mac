import SwiftUI
import ShiniCore

struct EditableTitle: View {
    @ObservedObject var model: Workspace
    let meeting: Meeting
    @State private var draft = ""
    @State private var editing = false
    @FocusState private var focused: Bool
    var body: some View {
        if editing {
            HStack {
                TextField("Название встречи", text: $draft)
                    .textFieldStyle(.plain).font(.system(size: 23, weight: .bold)).focused($focused)
                    .onSubmit(save).onExitCommand { editing = false }.onAppear { focused = true }
                Button { editing = false } label: { Glyph("x") }
                    .buttonStyle(ActionKey()).accessibilityLabel("Отменить переименование")
                Button(action: save) { Glyph("check") }.buttonStyle(ActionKey(primary: true))
                    .accessibilityLabel("Сохранить название").disabled(draft.clean.isEmpty || model.busy)
            }.padding(.bottom, 4).overlay(alignment: .bottom) {
                (draft.clean.isEmpty ? Color.red : Paper.ink).frame(height: 1)
            }
        } else {
            Button {
                draft = meeting.title
                editing = true
            } label: {
                HStack(spacing: 10) {
                    MeetingTitle(title: meeting.title).multilineTextAlignment(.leading)
                    Glyph("pencil", size: 16).foregroundStyle(Paper.muted)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(model.busy)
                .accessibilityLabel("Переименовать встречу").accessibilityValue(meeting.title)
                .help(meeting.title + "\nНажмите, чтобы переименовать")
        }
    }

    private func save() {
        guard !draft.clean.isEmpty, !model.busy else { return }
        do {
            try model.change(meeting.id) { $0.title = draft.clean }
            editing = false
        } catch { model.notice = error.localizedDescription }
    }
}

struct Moment: Identifiable {
    let at: Double
    let title: String
    let line: UUID?
    let type: String
    var id: String { "\(at)-\(type)-\(title)" }
}

extension Meeting {
    var moments: [Moment] {
        let rows = readingLines
        var result = [Moment]()
        func add(_ offset: Double, _ value: String, _ id: UUID?, _ type: String) {
            guard offset >= 0, offset < duration, !value.clean.isEmpty else { return }
            let title = String(value.clean.prefix(180)).replacingOccurrences(of: "\n", with: " ")
            let point = Moment(at: offset, title: title, line: id, type: type)
            if !result.contains(where: { $0.id == point.id }) { result.append(point) }
        }
        let byID = Dictionary(lines.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for item in chapters ?? [] {
            if let row = byID[item.id] { add(row.at, item.summary, row.id, "Глава") }
        }
        for item in flags {
            add(item.at, item.label, item.lineID ?? nearestLine(to: item.at)?.id, "Метка")
        }
        for item in decisions where item.review != .declined {
            if let row = byID[item.evidence] { add(row.at, item.action, row.id, "Из итогов") }
        }
        let interval = min(120, max(15, duration / 16))
        var previous = -interval
        for line in rows where line.at - previous >= interval {
            previous = line.at
            if !result.contains(where: { abs($0.at - line.at) < 6 && $0.at <= line.at }) {
                add(line.at, line.text, line.id, "Реплика")
            }
        }
        return result.sorted { $0.at < $1.at }
    }
}

struct PlayerRow: View {
    @ObservedObject var player: Playback
    let library: Library
    let meeting: Meeting
    let moments: [Moment]
    let reveal: (UUID) -> Void
    @State private var seek: Double?
    @State private var open = false
    @State private var query = ""
    private var now: Double { seek ?? player.position }
    private var current: Moment? { moments.last { $0.at <= now + 0.1 } ?? moments.first }

    var body: some View {
        VStack(spacing: 7) {
            if let current {
                HStack(spacing: 10) {
                    Button { query = ""; open = true } label: {
                        HStack(spacing: 6) {
                            Glyph("list-music", size: 16)
                            Text("Моменты").fontWeight(.semibold)
                            Glyph("chevron-down", size: 12)
                        }.foregroundStyle(Paper.ink).padding(.horizontal, 7).frame(height: 25)
                    }.buttonStyle(RowStyle()).popover(isPresented: $open, arrowEdge: .top) { contents }
                    Button {
                        if let line = current.line { reveal(line) } else { start(current.at) }
                    } label: {
                        HStack(spacing: 7) {
                            Text(stamp(current.at)).font(.caption.monospacedDigit()).foregroundStyle(Paper.ink)
                            Text(current.title).lineLimit(1).foregroundStyle(Paper.muted)
                            Spacer(minLength: 0)
                            Glyph("arrow-up-right", size: 14)
                        }.contentShape(Rectangle())
                    }.buttonStyle(.plain).help(current.type + " · " + current.title)
                }
            }
            HStack(spacing: 10) {
                Button {
                    if player.playing { player.stop() } else { start(player.position) }
                } label: {
                    Glyph(player.playing ? "pause" : "play", size: 16).foregroundStyle(.white)
                        .frame(width: 32, height: 32).background(Paper.key, in: Circle())
                }.buttonStyle(.plain).accessibilityLabel(player.playing ? "Пауза" : "Слушать")
                Text(stamp(now)).monospacedDigit()
                VStack(spacing: 0) {
                    Slider(value: Binding(get: { now }, set: { seek = $0 }),
                           in: 0...max(meeting.duration, 0.1)) { editing in
                        if !editing, let time = seek { start(time) }
                    }.accessibilityLabel("Позиция в записи").tint(Paper.ink)
                    if !moments.isEmpty {
                        GeometryReader { geo in
                            ForEach(moments) { point in
                                Capsule().fill(point.type == "Метка" ? Color.orange : Paper.ink.opacity(0.52))
                                    .frame(width: 3, height: 5)
                                    .offset(x: 7 + max(0, geo.size.width - 17) * point.at / max(0.1, meeting.duration))
                            }
                        }.frame(height: 5).allowsHitTesting(false)
                    }
                }
                Text(stamp(meeting.duration)).monospacedDigit().foregroundStyle(Paper.muted)
            }
            if let issue = player.error { Text(issue).font(.caption).foregroundStyle(.red) }
        }.padding(.horizontal, 14).padding(.vertical, 10)
            .background(Paper.rail, in: RoundedRectangle(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Paper.line))
    }

    private var contents: some View {
        VStack(spacing: 10) {
            HStack {
                Glyph("search", size: 16)
                TextField("Найти момент", text: $query).textFieldStyle(.plain)
            }.padding(9).background(Paper.rail, in: RoundedRectangle(cornerRadius: 9))
            let items = query.clean.isEmpty ? moments : moments.filter { $0.title.localizedCaseInsensitiveContains(query.clean) }
            ScrollView {
                LazyVStack(spacing: 4) {
                    if items.isEmpty { Text("Совпадений нет").foregroundStyle(Paper.muted) }
                    ForEach(items) { point in
                        HStack(spacing: 4) {
                            Button { open = false; start(point.at) } label: {
                                HStack(alignment: .top, spacing: 10) {
                                    Text(stamp(point.at)).monospacedDigit().foregroundStyle(Paper.ink)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(point.type).font(.caption).foregroundStyle(Paper.muted)
                                        Text(point.title).multilineTextAlignment(.leading).lineLimit(3)
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                }.padding(9)
                            }.buttonStyle(RowStyle(active: current?.id == point.id)).help("Слушать с этого момента")
                            if let line = point.line {
                                Button { open = false; reveal(line) } label: {
                                    Glyph("text-align-start").frame(width: 30, height: 30)
                                }.buttonStyle(RowStyle()).accessibilityLabel("Показать реплику").help("Показать в тексте")
                            }
                        }
                    }
                }
            }
        }.padding(12).frame(width: 406, height: 330)
    }

    private func start(_ time: Double) {
        seek = nil
        player.play(meeting, library: library, at: time)
    }
}
