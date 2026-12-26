import SwiftUI
import ShiniCore

/// Never encode Workspace or Preferences wholesale. The web view receives only
/// the visible index, one document and public model/appearance descriptions.
typealias Fields = [String: Any]

@MainActor
struct WorkspaceDocument {
    let model: Workspace
    let visible: [Meeting]
    let filter: String
    let project: String
    let query: String
    let appearance: Appearance
    let searchRequest: Int
    let settingsRequest: Int
    let anchor: String
    var agenda: Agenda? = nil
    var openDocument = false
    var agendaReminders = true
    var autoReview = false
    let fallback: () -> Void
    let action: (String, String) -> Void

    var version: String {
        [model.documentRevision.uuidString, model.selected?.uuidString ?? "", filter, project,
         query, model.reading.rawValue, appearance.rawValue, String(model.busy),
         String(searchRequest), String(settingsRequest), agenda?.version.uuidString ?? "", String(agendaReminders),
         String(autoReview)].joined(separator: "\u{1f}")
    }

    var snapshot: Fields {
        var data: Fields = [
            "items": visible.map { m -> Fields in
                let auto = "Встреча " + m.date.formatted(date: .numeric, time: .shortened)
                return ["id": m.id.uuidString, "title": m.title == auto ? "Встреча в " + m.date.formatted(date: .omitted, time: .shortened) : m.title,
                        "date": m.date.formatted(.dateTime.day().month(.abbreviated)),
                        "status": m.nextProcessingStep?.title ?? (m.overview.isEmpty ? m.phase.rawValue : "Итоги готовы"),
                        "created": m.date.timeIntervalSince1970 * 1000, "duration": stamp(m.duration), "audio": m.hasAudio, "warning": !m.warnings.isEmpty, "project": m.project]
            },
            "projects": Set(model.meetings.map(\.project)).sorted(), "project": project,
            "total": model.meetings.count, "filter": filter, "query": query,
            "settings": settings, "anchor": anchor, "focus": searchRequest, "options": settingsRequest,
            "busy": model.busy, "updates": model.ledger.pendingUpdates(in: model.meetings).count
        ]
        data["team"] = model.teamSnapshot
        data["today"] = agenda?.items.map(\.display) ?? []
        data["calendarReady"] = agenda?.connected == true && agenda?.calendars.contains(where: { agenda?.selected.contains($0.calendarIdentifier) == true }) == true
        data["reminders"] = agendaReminders
        data["autoReview"] = autoReview
        data["openDocument"] = openDocument
        data["incomplete"] = model.skipped > 0
        data["decided"] = model.skipped > 0 ? [] : model.ledger.records.compactMap { row -> Fields? in
            guard row.project == project, !project.isEmpty, model.ledger.current(row.decision),
                  let m = model.meetings.first(where: { $0.id == row.meeting }),
                  !model.ledger.blocked(row.decision, in: m) else { return nil }
            return ["meeting": row.meeting.uuidString, "title": m.title, "text": row.decision.action,
                    "line": row.decision.evidence.uuidString, "date": row.date.formatted(.dateTime.day().month(.wide))]
        }
        if let page = model.current { data["page"] = document(page) }
        return data
    }

    private var settings: Fields {
        let p = model.prefs
        let chat = p.chat ?? p.summary
        func size(_ bytes: Int64) -> String { ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file) }
        let choices = p.chatChoices().map { row -> Fields in
            var fields: Fields = ["id": row.id, "title": row.title, "cloud": row.cloud,
                                  "visible": p.visibleInChat(row), "ready": row.engine.textAvailable,
                                  "detail": row.detail]
            if row.cloud {
                // Use the same estimate as the usage page. Unknown is never zero.
                let name = row.engine.model
                if let input = Spend.estimate(name, input: 1_000_000, cached: 0, write: 0, output: 0),
                   let output = Spend.estimate(name, input: 0, cached: 0, write: 0, output: 1_000_000) {
                    fields["rate"] = [input, output]
                }
            } else if row.engine.route == .device, let item = row.engine.textModel {
                fields["size"] = size(item.bytes)
                fields["detail"] = item.detail
                fields["repair"] = item.exists && !item.ready
            }
            return fields
        }
        let speech = SpeechModel.allCases.map { item -> Fields in
            ["id": item.rawValue, "name": item.title, "size": size(item.bytes), "ready": item.ready,
             "shared": item.shared, "repair": item.owned && !item.ready,
             "active": p.speech.route == .device && p.speech.offline == item]
        }
        let currentReady = model.voiceEngine.available
        let engines: [Fields] = VoiceEngine.supported.map {
            ["title": $0.title, "ready": $0 == model.voiceEngine ? currentReady : $0.available, "size": size($0.bytes)]
        }
        return ["theme": appearance.rawValue, "island": p.island, "dock": p.sidePanel ?? true,
                "haptics": p.haptics, "suggest": p.suggestCalls ?? true,
                "chatTitle": chat.caption, "chatReady": chat.textAvailable, "summaryReady": p.summary.textAvailable,
                "speechReady": p.speech.route == .device ? (p.speech.offline.map { $0.ready && LocalRecognizer.available } ?? ModelPack.speech.available) : !p.speech.model.isEmpty,
                "models": choices, "speech": speech, "speechTitle": p.speech.caption,
                "summary": ChatChoice(p.summary).id, "summaryTitle": p.summary.caption,
                "current": ChatChoice(chat).id, "standard": "api:" + SummaryModels.standard,
                "effort": (chat.lunaEffort ?? .high).title, "levels": ChatEffort.allCases.map(\.title),
                "voices": currentReady,
                "voiceSize": size(model.voiceEngine.bytes),
                "voiceEngine": model.voiceEngine.title, "voiceEngines": engines, "whisperX": WhisperTiming.available,
                "terms": (p.terms ?? []).map { [$0.heard, $0.spelling] },
                "idle": p.layout.idle, "external": p.layout.external, "showText": p.layout.showText,
                "showResult": p.layout.showResult, "left": p.layout.left, "autoHide": p.layout.autoHide,
                "foregroundOnly": p.layout.foregroundOnly, "speechAvailable": LocalRecognizer.available,
                "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""]
    }

    private func document(_ m: Meeting) -> Fields {
        let reading = model.reading.rows(m)
        let lookup = Dictionary(m.lines.map { ($0.id, stamp($0.at)) }, uniquingKeysWith: { first, _ in first })
        let marks = Set(m.flags.compactMap(\.lineID))
        var prompted = Set<Int>()
        let lines = reading.map { l -> Fields in
            var row: Fields = ["id": l.id.uuidString, "time": stamp(l.at), "at": l.at, "end": l.end ?? l.at,
                               "name": l.participant, "key": l.participantKey, "text": l.text,
                               "mixed": l.mixedVoices == true, "marked": marks.contains(l.id)]
            // Keep the Keychain profile and suggested name inside the native editor.
            if l.side == .system, l.name == nil, l.mixedVoices != true,
               let speaker = l.voice, model.hints[speaker] != nil, prompted.insert(speaker).inserted {
                row["reviewVoice"] = true
            }
            if m.hasAudio, let words = l.words, words.map(\.text).joined(separator: " ") == l.text {
                row["times"] = words.map(\.at)
            }
            return row
        }
        let ledger = model.ledger
        func decision(_ d: Decision) -> Fields {
            let status = d.review == .approved && !ledger.current(d) ? "Заменено" :
                ledger.current(d) && ledger.blocked(d, in: m) ? "Есть правки" :
                d.review == .draft ? "Черновик" : d.review.rawValue
            return ["id": d.id.uuidString, "title": d.topic, "text": d.action, "owner": d.owner,
                    "due": d.due, "line": d.evidence.uuidString, "time": lookup[d.evidence] ?? "", "status": status]
        }
        let groups = m.recapGroups(ledger).map { group -> Fields in
            ["title": group.title, "items": group.items.map(decision)]
        }
        let topics = (m.topics ?? []).map { ["title": $0.title, "text": $0.detail] }
        let chapters = (m.chapters ?? []).map { ["line": $0.id.uuidString, "text": $0.summary, "time": lookup[$0.id] ?? ""] }
        let flags = m.flags.map { f -> Fields in
            ["line": (f.lineID ?? m.nearestLine(to: f.at)?.id)?.uuidString ?? "", "time": stamp(f.at), "at": f.at, "text": f.label]
        }
        let moments = m.hasAudio ? m.moments.map { point -> Fields in
            ["at": point.at, "time": stamp(point.at), "text": point.title, "line": point.line?.uuidString ?? ""]
        } : []
        let step = m.nextProcessingStep
        let engine = step?.job == .speech ? model.prefs.speech : model.prefs.summary
        let pair = m.hasBothSources && m.lines.contains { $0.name == nil } &&
            Set(m.lines.filter { $0.side == .system }.compactMap { $0.name?.key }).count <= 1
        let voices = m.hasAudio && m.complete && m.duration > 0 && m.duration <= 10800 &&
            m.lines.contains { $0.side == .system && ($0.end ?? 0) > $0.at }
        let hit = query.isEmpty ? nil : m.lines.first { $0.text.localizedCaseInsensitiveContains(query) || $0.speaker.localizedCaseInsensitiveContains(query) }
        return ["id": m.id.uuidString, "title": m.title, "project": m.project, "audio": m.hasAudio,
                "date": m.date.formatted(date: .long, time: .shortened), "source": m.source,
                "phase": m.phase.rawValue, "seconds": m.duration, "moments": moments, "duration": stamp(m.duration), "warnings": m.warnings,
                "overview": m.overview, "topics": topics, "chapters": chapters, "groups": groups,
                "questions": m.questions ?? [], "notes": m.notes, "decisions": m.decisions.map(decision),
                "flags": flags, "lines": lines, "count": m.lines.count, "both": m.hasBothSources,
                "merge": Set(m.lines.map(\.participantKey).filter { $0 != "unknown" }).count > 1,
                "pair": pair, "voices": voices, "reading": model.reading.rawValue,
                "step": step?.title ?? "", "engine": engine.caption, "remove": model.deletable(m),
                "refresh": !m.lines.isEmpty && (!m.hasAudio || m.complete), "skipped": model.skipped > 0,
                "hit": hit?.id.uuidString ?? "", "snippet": String(hit?.text.prefix(96) ?? "")]
    }
}
