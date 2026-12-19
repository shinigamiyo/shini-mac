import SwiftUI
import ShiniCore

enum Paper {
    static let ink = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.57, green: 0.73, blue: 1, alpha: 1)
            : NSColor(srgbRed: 0.13, green: 0.31, blue: 0.86, alpha: 1)
    })
    static let sky = Color(red: 0.65, green: 0.86, blue: 0.98)
    static let key = Color(red: 0.14, green: 0.33, blue: 0.91)
    static let outline = Color(red: 0.06, green: 0.08, blue: 0.08)
}

struct ShiniMark: View {
    var body: some View {
        Image(nsImage: NSApp.applicationIconImage)
            .resizable()
            .frame(width: 34, height: 34)
            .accessibilityHidden(true)
    }
}

struct RecordingKey: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduced

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 11)
            .background(Paper.key, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(.white.opacity(0.24)))
            .shadow(color: Paper.key.opacity(0.18), radius: 5, y: 4)
            .background(RoundedRectangle(cornerRadius: 11).fill(Color.indigo)
                .offset(y: configuration.isPressed ? 0 : 3))
            .offset(y: configuration.isPressed && !reduced ? 2 : 0)
            .opacity(enabled ? 1 : 0.52)
            .animation(reduced ? nil : .easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

struct MeetingTitle: View {
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 30, weight: .bold)).tracking(-1.0).lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .background(alignment: .bottomLeading) {
                Rectangle().fill(Paper.sky.opacity(0.48)).frame(height: 10)
                    .rotationEffect(.degrees(-1.2)).offset(y: -2)
            }
    }
}

/// A short, interaction-driven animation. No continuous rendering while idle.
struct TapeButton: View {
    let action: () -> Void
    var hint = "К меткам встречи"
    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var lifted: Bool { hovering && !reduced }

    var body: some View {
        Button(action: action) {
            ZStack {
                Path { p in
                    p.move(to: CGPoint(x: 72, y: 65))
                    p.addCurve(to: CGPoint(x: 27, y: 50),
                               control1: CGPoint(x: 26, y: 90), control2: CGPoint(x: 12, y: 54))
                    p.addCurve(to: CGPoint(x: 7, y: 45),
                               control1: CGPoint(x: 52, y: 49), control2: CGPoint(x: 5, y: 92))
                }
                .stroke(.primary, style: StrokeStyle(lineWidth: 2.4, lineCap: .round))
                Image(systemName: "sparkle").font(.title2).foregroundStyle(.orange).offset(x: -56, y: -25)
                cassette
                    .rotationEffect(.degrees(lifted ? -6 : 8))
                    .offset(x: 13, y: lifted ? -5 : 0)
            }
            .frame(width: 153, height: 94)
            .scaleEffect(0.76)
            .frame(width: 118, height: 76)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(reduced ? nil : .spring(duration: 0.36, bounce: 0.2), value: hovering)
        .accessibilityLabel(hint)
        .help(hint)
    }

    private var cassette: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9).fill(Paper.outline).offset(y: 4)
            RoundedRectangle(cornerRadius: 9).fill(Paper.key)
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Paper.outline, lineWidth: 3))
            ZStack {
                RoundedRectangle(cornerRadius: 5).fill(.white)
                VStack(spacing: 0) {
                    Color.pink.opacity(0.45)
                    Color.yellow
                    Color.orange
                }.frame(height: 16)
                HStack(spacing: 4) {
                    reel
                    RoundedRectangle(cornerRadius: 2).fill(Paper.sky).frame(width: 17, height: 9)
                    reel
                }
                .padding(3).background(Paper.outline, in: Capsule())
            }
            .frame(width: 92, height: 41)
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Paper.outline, lineWidth: 2))
            .offset(y: -5)
            HStack(spacing: 9) {
                Circle().frame(width: 5, height: 5)
                Capsule().frame(width: 34, height: 3)
                Circle().frame(width: 5, height: 5)
            }.foregroundStyle(Paper.outline).offset(y: 24)
        }.frame(width: 109, height: 68)
    }

    private var reel: some View {
        ZStack {
            Circle().fill(.white)
            Circle().fill(Paper.outline).frame(width: 12, height: 12)
            ForEach(0..<3, id: \.self) { spoke in
                Rectangle().fill(.white).frame(width: 2.5, height: 16)
                    .rotationEffect(.degrees(Double(spoke) * 60))
            }
            Circle().fill(Paper.outline).frame(width: 7, height: 7)
        }.frame(width: 21, height: 21).rotationEffect(.degrees(lifted ? 195 : 0))
    }
}

/// Only show direct, approved replacements. Drafts remain in the review screen.
struct DeadlineNote: View {
    let meeting: Meeting
    let ledger: Ledger
    let showDecisions: () -> Void

    private struct Change: Identifiable {
        let current: Decision
        let prior: Decision
        var id: UUID { current.id }
    }

    private var changes: [Change] {
        meeting.decisions.compactMap { current in
            guard !ledger.blocked(current, in: meeting), let previousID = current.replaces,
                  let prior = ledger.records.first(where: { $0.id == previousID })?.decision,
                  !prior.due.isEmpty, !current.due.isEmpty, prior.due != current.due else { return nil }
            return Change(current: current, prior: prior)
        }
    }

    var body: some View {
        ForEach(changes) { item in
            VStack(alignment: .leading, spacing: 9) {
                Text(item.current.topic).font(.headline)
                HStack(spacing: 12) {
                    Text(item.prior.due).strikethrough(true, color: .orange).foregroundStyle(.secondary)
                    Image(systemName: "arrow.right")
                    Text(item.current.due).foregroundStyle(Paper.ink)
                }.font(.title3.bold())
                Button("Открыть решения", action: showDecisions).buttonStyle(.link)
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Paper.ink.opacity(0.075), in: RoundedRectangle(cornerRadius: 13))
            .overlay(alignment: .top) {
                Rectangle().fill(Paper.sky.opacity(0.46)).frame(width: 65, height: 15)
                    .rotationEffect(.degrees(-5)).offset(y: -6)
            }
        }
    }
}

#if DEBUG
#Preview("Заголовок встречи") {
    HStack {
        ShiniMark()
        MeetingTitle(title: "Запуск кабинета")
        TapeButton {}
    }.padding()
}
#endif
