import SwiftUI
import ShiniCore

struct MeetingRecap: View {
    @ObservedObject var model: Workspace
    let meeting: Meeting
    let showLine: (UUID) -> Void
    let manage: () -> Void

    var body: some View {
        let ledger = model.ledger
        let groups = meeting.recapGroups(ledger)
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 16) {
                    SectionHeading("Главное", icon: "sparkles")
                    Spacer()
                    Button("Обновить…") { model.sheet = .process(meeting, .minutes) }
                        .buttonStyle(.link)
                        .disabled(model.busy || meeting.lines.isEmpty || (meeting.hasAudio && !meeting.complete))
                    CopyMeetingText(title: "Скопировать конспект") {
                        meeting.recapText(ledger: ledger)
                    }.buttonStyle(SoftKey())
                }
                paragraph(meeting.overview).padding(18)
                    .background(Paper.ink.opacity(0.055), in: RoundedRectangle(cornerRadius: 15))
            }
            if model.skipped > 0 {
                Label("Архив неполный. Проверьте версии решений в проекте.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            } else if !meeting.decisions.isEmpty {
                DeadlineNote(meeting: meeting, ledger: ledger, showDecisions: manage)
            }
            if let topics = meeting.topics, !topics.isEmpty {
                VStack(alignment: .leading, spacing: 16) {
                    SectionHeading("Что обсудили", icon: "text.alignleft")
                    ReadingText(content: discussion).frame(maxWidth: .infinity)
                }
            } else if let chapters = meeting.chapters, !chapters.isEmpty {
                VStack(alignment: .leading, spacing: 16) {
                    SectionHeading("Ход встречи", icon: "text.alignleft")
                    ForEach(chapters) { chapter in
                        HStack(alignment: .firstTextBaseline, spacing: 16) {
                            source(chapter.id)
                            paragraph(chapter.summary)
                        }
                    }
                }
            }
            ForEach(groups, id: \.title) { group in
                VStack(alignment: .leading, spacing: 14) {
                    Divider()
                    SectionHeading(group.title, icon: group.title == "Что сделать" ? "checklist" : "list.bullet")
                    ForEach(group.items.indices, id: \.self) { n in
                        let d = group.items[n]
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(String(n + 1)).font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundStyle(Paper.ink).frame(width: 26, height: 26)
                                .background(Paper.ink.opacity(0.08), in: Circle())
                            VStack(alignment: .leading, spacing: 5) {
                                paragraph(d.action)
                                HStack(spacing: 14) {
                                    if !d.owner.isEmpty { Label(d.owner, systemImage: "person") }
                                    if !d.due.isEmpty { Label(d.due, systemImage: "calendar") }
                                    if ledger.current(d) && ledger.blocked(d, in: meeting) {
                                        Button("Есть правки", action: manage).buttonStyle(.link)
                                    }
                                }.font(.callout).foregroundStyle(Paper.muted)
                            }
                            source(d.evidence)
                        }
                    }
                }
            }
            if let questions = meeting.questions, !questions.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SectionHeading("Открытые вопросы", icon: "questionmark.circle")
                    ForEach(questions.indices, id: \.self) { n in
                        HStack(alignment: .firstTextBaseline) {
                            Text("•").foregroundStyle(Paper.ink)
                            paragraph(questions[n])
                        }
                    }
                }.padding(18).background(Paper.rail, in: RoundedRectangle(cornerRadius: 14))
            }
            if meeting.draftCount > 0 {
                Text("ИИ может ошибаться. Нажмите на время, чтобы сверить пункт с разговором. В разделе «В проект» можно сохранить отдельные пункты для следующих встреч.")
                    .font(.callout).foregroundStyle(Paper.muted).lineSpacing(3)
            }
            if !meeting.notes.isEmpty {
                SectionHeading("Мои заметки", icon: "note.text")
                paragraph(meeting.notes)
            }
        }
    }

    private var discussion: NSAttributedString {
        let document = ReadingDocument()
        for topic in meeting.topics ?? [] {
            document.paragraph(topic.title, heading: true)
            document.paragraph(topic.detail)
        }
        return document.text
    }

    private func paragraph(_ text: String) -> some View {
        Text(text).font(.system(size: 15)).lineSpacing(5).textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func source(_ id: UUID) -> some View {
        if let line = meeting.lines.first(where: { $0.id == id }) {
            Button(stamp(line.at)) { showLine(id) }.buttonStyle(.link)
                .font(.system(size: 13, weight: .medium).monospacedDigit())
                .fixedSize().help("Открыть реплику в расшифровке")
        }
    }
}
