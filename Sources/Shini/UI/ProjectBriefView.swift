import SwiftUI
import ShiniCore

/// Deliberately collapsed when a project changes or a recording starts.
struct ProjectBriefView: View {
    let model: Workspace
    let project: String
    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            if expanded {
                if model.skipped > 0 {
                    Label("Часть архива недоступна. Актуальность решений проверить нельзя.",
                          systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange).padding(.top, 8)
                } else {
                    let ledger = model.ledger
                    let open = model.meetings.filter { $0.project.key == project.key }.flatMap { page in
                        page.decisions.filter {
                            page.mine($0) && page.finished?.contains($0.id) != true
                                && !ledger.blocked($0, in: page)
                        }
                    }
                    if !open.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            Label("Мои обещания · \(open.count)", systemImage: "checklist").font(.headline)
                            ForEach(open.prefix(3)) { decision in
                                Text([decision.action, decision.due].filter { !$0.isEmpty }.joined(separator: " · "))
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
                    }
                    contents(ledger.briefing(project: project))
                }
            }
        } label: {
            Label("К звонку · " + project, systemImage: "clock.arrow.circlepath")
                .font(.headline).lineLimit(1)
        }
        .padding(12)
        .background(Paper.ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
        .onChange(of: project.key) { _, _ in expanded = false }
    }

    private func contents(_ brief: ProjectBrief) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if brief.recent.isEmpty && brief.topicsToReview.isEmpty {
                Text("В проекте ещё нет решений.").foregroundStyle(.secondary)
            }
            if !brief.topicsToReview.isEmpty {
                let topics = brief.topicsToReview.prefix(3).joined(separator: ", ")
                let more = brief.topicsToReview.count > 3 ? "…" : ""
                Label("Тем на проверке · \(brief.topicsToReview.count)\n" + topics + more,
                      systemImage: "pencil.circle").foregroundStyle(.orange)
            }
            ForEach(brief.recent) { entry in
                let d = entry.decision
                Divider()
                HStack(alignment: .firstTextBaseline) {
                    Text(d.topic).fontWeight(.semibold)
                    Spacer()
                    Text(entry.date.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text(d.action).textSelection(.enabled)
                if !d.owner.isEmpty || !d.due.isEmpty {
                    Text([d.owner, d.due].filter { !$0.isEmpty }.joined(separator: " · "))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.top, 6)
    }
}
