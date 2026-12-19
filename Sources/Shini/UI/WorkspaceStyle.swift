import SwiftUI

enum Appearance: String, CaseIterable {
    case light = "Светлая"
    case dark = "Тёмная"
    case system = "Как на Mac"

    var scheme: ColorScheme? {
        switch self {
        case .light: return .light
        case .dark: return .dark
        case .system: return nil
        }
    }
}

extension Paper {
    static let page = adaptive(0xffffff, 0x1d1e22)
    static let rail = adaptive(0xf6f7fa, 0x16171b)
    static let line = adaptive(0xe4e6ed, 0x34363e)
    static let muted = adaptive(0x606778, 0xadb4c3)
    static let selected = adaptive(0xe6edff, 0x273450)

    private static func adaptive(_ light: Int, _ dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(rgb >> 16) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }
}

/// A full-width hit area for text and icons, including the space between them.
struct RowStyle: ButtonStyle {
    var active = false
    var bordered = false
    @Environment(\.isEnabled) private var enabled
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(active ? Paper.ink : Color.primary)
            .contentShape(Rectangle())
            .background {
                RoundedRectangle(cornerRadius: 9)
                    .fill(active ? Paper.selected : bordered ? Paper.page : Color.clear)
                    .overlay(RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(
                        configuration.isPressed ? 0.1 : hovering && enabled ? 0.045 : 0)))
                    .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(
                        bordered ? (active ? Paper.ink : Paper.line) : .clear))
            }
            .onHover { hovering = $0 }
            .opacity(enabled ? 1 : 0.48)
    }
}

struct NavigationRow: View {
    let title: String
    let icon: String
    var active = false
    var glyph: String? = nil
    var count = 0
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Group {
                    if let glyph { Glyph(glyph, fallback: icon) }
                    else { Image(systemName: icon) }
                }.frame(width: 18).foregroundStyle(active ? Paper.ink : Paper.muted)
                Text(title).lineLimit(1)
                Spacer(minLength: 0)
                if count > 0 {
                    Text("\(count)").monospacedDigit().foregroundStyle(Paper.ink)
                        .padding(.horizontal, 6).background(Paper.selected, in: Capsule())
                }
            }
            .font(.system(size: 14, weight: active ? .semibold : .medium))
            .padding(.horizontal, 10).frame(height: 35)
        }.buttonStyle(RowStyle(active: active))
    }
}

struct QuickStart: View {
    @ObservedObject var model: Workspace
    let addExample: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 9) {
                    MeetingTitle(title: "Первая встреча")
                    Text("Для записи не нужен ключ API.").foregroundStyle(Paper.muted).font(.system(size: 15))
                }
                Spacer()
                TapeButton(action: addExample, hint: "Добавить демо-встречу")
            }
            VStack(spacing: 10) {
                choice("Записать звонок", "Выберите приложение со звуком встречи", "mic.fill", primary: true) {
                    model.requestStart()
                }
                choice("Открыть файл", "Импортировать готовое аудио или видео", "square.and.arrow.down") {
                    model.sheet = .importFile
                }
                choice("Добавить демо-встречу", "Посмотреть резюме, реплики и решения", "text.book.closed", action: addExample)
            }
            HStack(spacing: 6) {
                Image(systemName: "lock")
                Text("Записи хранятся на этом Mac.")
                Button("Настроить ИИ") { model.sheet = .settings }.buttonStyle(.link)
            }.foregroundStyle(Paper.muted).padding(.top, 4)
        }.disabled(model.busy).frame(maxWidth: 464).padding(24)
    }

    private func choice(_ title: String, _ detail: String, _ icon: String, primary: Bool = false,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 15) {
                Image(systemName: icon).font(.system(size: 17, weight: .medium))
                    .foregroundStyle(primary ? .white : Paper.ink)
                    .frame(width: 40, height: 40)
                    .background(primary ? Paper.key : Paper.selected, in: RoundedRectangle(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 16, weight: .semibold))
                    Text(detail).foregroundStyle(Paper.muted).font(.system(size: 13))
                }
                Spacer()
                Image(systemName: "arrow.up.right").foregroundStyle(Paper.muted)
            }.padding(16)
        }.buttonStyle(RowStyle(bordered: true))
    }
}

struct SectionHeading: View {
    let title: String
    let icon: String
    init(_ title: String, icon: String) {
        self.title = title
        self.icon = icon
    }

    var body: some View {
        HStack(spacing: 9) {
            let names = ["sparkles":"sparkles", "text.alignleft":"text-align-start", "checklist":"list-checks",
                         "list.bullet":"list-checks", "waveform":"audio-lines", "note.text":"file-pen-line"]
            Group {
                if let name = names[icon] { Glyph(name, fallback: icon) }
                else { Image(systemName: icon) }
            }.foregroundStyle(Paper.ink).frame(width: 18)
            Text(title).font(.system(size: 17, weight: .semibold))
        }.accessibilityAddTraits(.isHeader)
    }
}
