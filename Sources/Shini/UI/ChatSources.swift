import SwiftUI
import ShiniCore

struct ChatSources: View {
    let links: [ChatLink]
    let pages: [Meeting]
    let project: Bool
    @State private var open = false
    @State private var selected: Int?

    struct Quote: Identifiable {
        let id: Int
        let meeting: UUID
        let title: String
        let line: Line
    }

    var quotes: [Quote] {
        links.compactMap { ref in
            guard let page = pages.first(where: { $0.id == ref.meeting }),
                  let line = page.lines.first(where: { $0.id == ref.line }) else { return nil }
            return Quote(id: ref.number, meeting: ref.meeting, title: page.title, line: line)
        }
    }

    var body: some View {
        let rows = quotes
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Button { open.toggle() } label: {
                    HStack(spacing: 7) {
                        Glyph("book-open", size: 15)
                        Text("Источники").fontWeight(.medium)
                        Text(String(rows.count)).monospacedDigit().foregroundStyle(Paper.muted)
                        arrow(open)
                    }.padding(.horizontal, 10).frame(height: 30)
                }
                .buttonStyle(RowStyle(active: open))
                .background(Paper.rail, in: Capsule())
                .accessibilityValue(open ? "Раскрыто" : "Свёрнуто")
                if open {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(rows) { row in
                            let expanded = selected == row.id
                            Button { selected = expanded ? nil : row.id } label: {
                                HStack(spacing: 9) {
                                    Text(stamp(row.line.at)).monospacedDigit().foregroundStyle(Paper.ink)
                                    Text(row.line.speaker).fontWeight(.medium).lineLimit(1)
                                    Text(project ? row.title : expanded ? "" : row.line.text)
                                        .foregroundStyle(Paper.muted).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                                    arrow(expanded)
                                }.padding(.horizontal, 9).frame(minHeight: 34)
                            }.buttonStyle(RowStyle(active: expanded))
                                .accessibilityValue(expanded ? "Раскрыто" : "Свёрнуто")
                            if expanded {
                                Text(verbatim: row.line.text).font(.system(size: 14))
                                    .lineSpacing(4).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                            }
                        }
                    }.padding(5).background(Paper.rail, in: RoundedRectangle(cornerRadius: 13))
                }
            }.font(.system(size: 13))
        }
    }

    private func arrow(_ expanded: Bool) -> some View {
        Glyph("chevron-down", size: 14).rotationEffect(.degrees(expanded ? 180 : 0))
    }
}
