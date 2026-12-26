import Foundation
import AppKit
import AVFoundation
import ShiniCore
import ScreenCaptureKit
@main struct Check {
    @MainActor static func checkWorkspaceDocument() throws {
        let isolated = URL(fileURLWithPath: ProcessInfo.processInfo.environment["CFFIXED_USER_HOME"] ?? "/")
        let root = Library().base.resolvingSymlinksInPath().path
        let prefix = isolated.resolvingSymlinksInPath().path + "/"
        precondition(isolated.lastPathComponent.hasPrefix("check-home.") && root.hasPrefix(prefix))
        let model = Workspace()
        precondition(model.meetings.isEmpty && model.skipped == 0)
        let exportPage = Meeting(title: "Экспорт", project: "Тест", source: "Fixture")
        var savedPage = exportPage
        savedPage.phase = .textOnly
        try model.library.prepare(exportPage.id)
        try model.library.save(savedPage)
        try model.library.save(savedPage)
        let saved = try model.library.load()
        precondition(saved.meetings.count == 1 && saved.skipped == 0 && !saved.meetings[0].hasAudio)
        let exported = try Export.archive(saved.meetings, ledger: model.ledger, reviewComplete: true)
        precondition(String(decoding: exported, as: UTF8.self).contains(exportPage.title))
        var interrupted = Meeting(title: "Interrupted", project: "Test", source: "Fixture")
        interrupted.phase = .writing
        try model.library.prepare(interrupted.id)
        try model.library.save(interrupted)
        let bad = UUID()
        try model.library.prepare(bad)
        let invalid = model.library.home(bad).appendingPathComponent("meeting.json")
        try Data("invalid".utf8).write(to: invalid)
        let opened = try model.library.load()
        precondition(opened.meetings.first { $0.id == interrupted.id }?.phase == .interrupted)
        let untouched = try Data(contentsOf: invalid)
        precondition(opened.skipped == 1 && untouched == Data("invalid".utf8))
        print("PASS empty library, repeated save, export, interrupted and corrupt documents")
        var first = Meeting(title: "Выбрана", project: "Тест", source: "Chrome")
        first.overview = "CURRENT_BODY"
        first.lines = (0..<6).map { i in
            var line = Line(clip: UUID(), side: i == 0 ? .microphone : .system, at: Double(i), text: "Слово")
            line.voice = i == 5 ? 2 : 1
            if i == 1 { line.mixedVoices = true }
            if i == 2 { line.name = "Указано вручную" }
            return line
        }
        var second = Meeting(title: "Соседняя", project: "Тест", source: "Chrome")
        second.notes = "UNSELECTED_NOTES"
        second.overview = "UNSELECTED_BODY"
        model.meetings = [first, second]
        model.selected = first.id
        let view = WorkspaceDocument(model: model, visible: model.meetings, filter: "Все",
            project: "", query: "", appearance: .light, searchRequest: 0, settingsRequest: 0,
            anchor: "", fallback: {}, action: { _, _ in })
        var enabled = view
        enabled.autoReview = true
        precondition(enabled.version != view.version && enabled.snapshot["autoReview"] as? Bool == true)
        precondition(view.snapshot["autoReview"] as? Bool == false)
        print("PASS automatic review changes refresh the existing settings view")
        let json = try JSONSerialization.data(withJSONObject: view.snapshot)
        let text = String(decoding: json, as: UTF8.self)
        precondition(text.contains("CURRENT_BODY") && !text.contains("UNSELECTED_"))
        func reviewIDs() -> [String] {
            let page = view.snapshot["page"] as! Fields
            return (page["lines"] as! [Fields]).compactMap { $0["reviewVoice"] as? Bool == true ? $0["id"] as? String : nil }
        }
        let a = first.lines[0], b = first.lines[2]
        let ids = [b, a, b].map { $0.id.uuidString }.joined(separator: ",")
        precondition(model.transcriptForCopy(first, ids: ids) == [a, b].map(\.plainText).joined(separator: "\n\n"))
        precondition(model.transcriptForCopy(first, ids: "") == nil)
        precondition(model.transcriptForCopy(first, ids: ids + "," + UUID().uuidString) == nil)
        model.workspaceAction("reading", "Только звонок")
        precondition(model.reading == .call && model.transcriptForCopy(first, ids: ids) == nil)
        precondition(model.transcriptForCopy(first, ids: b.id.uuidString) == b.plainText)
        let filtered = view.snapshot["page"] as! Fields
        precondition(filtered["merge"] as? Bool == true && (filtered["lines"] as? [Fields])?.count == 5)
        model.workspaceAction("reading", "Фильтр эха")
        precondition(model.reading == .standard && model.meetings[0].lines.count == 6)
        print("PASS transcript copy honors selected IDs, source, order and stale selections")
        let initial = view.version
        precondition(reviewIDs().isEmpty)
        model.hints = [1: "NATIVE_ONLY_MATCH"]
        precondition(view.version != initial && reviewIDs() == [first.lines[3].id.uuidString])
        let matched = try JSONSerialization.data(withJSONObject: view.snapshot)
        precondition(!String(decoding: matched, as: UTF8.self).contains("NATIVE_ONLY_MATCH"))
        let matchedVersion = view.version
        model.hints = [:]
        precondition(view.version != matchedVersion && reviewIDs().isEmpty)
        let settings = view.snapshot["settings"] as! Fields
        let models = settings["models"] as! [Fields]
        precondition(settings["chatReady"] is Bool && settings["speechReady"] is Bool)
        precondition(settings["chatTitle"] as? String == (model.prefs.chat ?? model.prefs.summary).caption)
        for row in models where row["cloud"] as? Bool == true {
            let name = row["detail"] as! String
            let expected = Spend.estimate(name, input: 1_000_000, cached: 0, write: 0, output: 0)
            precondition((row["rate"] as? [Double])?.first == expected && row["size"] == nil)
        }
        precondition(settings["apiKey"] == nil && settings["receiver"] == nil && settings["token"] == nil)
        model.workspaceAction("select", UUID().uuidString)
        model.workspaceAction("rowRemove", UUID().uuidString)
        precondition(model.selected == first.id && model.sheet == nil)
        model.hints = [2: "NATIVE_ONLY_MATCH"]
        precondition(reviewIDs() == [first.lines[5].id.uuidString])
        let revision = view.version
        model.workspaceAction("select", second.id.uuidString)
        precondition(model.hints.isEmpty && reviewIDs().isEmpty)
        precondition(model.selected == second.id && view.version != revision)
        print("Workspace scope and stale selection checks passed")
    }

    static func main() async throws {
        let session = OpenAIKeySession()
        enum Denied: Error { case access }
        do { _ = try session.read { throw Denied.access }; preconditionFailure() }
        catch Denied.access {}
        precondition(session.read { nil } == nil)
        let reads = Progress(totalUnitCount: 1)
        DispatchQueue.concurrentPerform(iterations: 16) { _ in
            precondition(session.read { reads.completedUnitCount += 1; return "first" } == "first")
        }
        precondition(reads.completedUnitCount == 1)
        do { try session.save("invalid") { throw Denied.access }; preconditionFailure() }
        catch Denied.access {}
        precondition(session.read { nil } == "first")
        session.save(" second ") {}
        precondition(session.read { nil } == "second")
        session.save("") {}
        precondition(session.read { nil } == nil)
        precondition(OpenAIKeySession().read { nil } == nil)
        print("OpenAI key session checks passed")
        try await checkLevels()
        try await checkSpeakerEcho()
        try checkAnalysis()
        try checkRecap()
        try checkReading()
        try checkTextModels()
        try checkChatMenu()
        try checkConversation()
        try checkIcons()
        try checkWorkspaceDocument()
        let rows = [UUID(), UUID(), UUID()]
        precondition(Workspace.neighbour(of: rows[0], in: rows) == rows[1])
        precondition(Workspace.neighbour(of: rows[1], in: rows) == rows[2])
        precondition(Workspace.neighbour(of: rows[2], in: rows) == rows[1])
        precondition(Workspace.neighbour(of: rows[0], in: [rows[0],rows[2]]) == rows[2])
        precondition(Workspace.neighbour(of: rows[1], in: [rows[1]]) == nil)
        for title in ["Яндекс Телемост — Google Chrome","Яндекс.Телемост","telemost.yandex.ru","Встреча | Телемост"] {
            precondition(CallHint.service(title) == "Телемост")
        }
        for title in ["Звонки | ВКонтакте — Google Chrome", "VK Звонки", "Звонок — VK","Звонки ВКонтакте","VK Calls","calls.vk.com", "VK | Групповой звонок", "Видеозвонок с командой | ВКонтакте", "VKCalls"] {
            precondition(CallHint.service(title) == "VK Звонки")
        }
        for title in ["Телемост - Поиск в Google", "Новая вкладка", "VK Звонки - Google Search", "Звонки | Telegram"] {
            precondition(CallHint.service(title) == nil)
        }
        for address in ["https://vk.com/call/join/test", "https://vk.ru/call/join/abc?test=1", "https://calls.vk.com/test", "https://m.vk.ru/calls", "https://vk.me/call/join/test", "https://vk.ru/im?call_id=123"] {
            precondition(ChromeMeeting.service(link: address) == "VK Звонки")
        }
        precondition(ChromeMeeting.service(link: "https://telemost.yandex.ru/j/1234") == "Телемост")
        precondition(ChromeMeeting.service(link: "https://meet.google.com/abc-defg-hij") == "Google Meet")
        for address in ["https://vk.com/feed", "https://vk.com/calligraphy", "https://vk.com.example.org/call/join/1",
                        "http://vk.com/call/join/1", "https://vk.com@other.test/call", "https://telemost.yandex.ru/help",
                        "https://telemost.yandex.ru/j/", "https://meet.google.com/", "chrome://settings","https://vk.com/im?call_id=", "https://calls.vk.com:8443/chat"] {
            precondition(ChromeMeeting.service(link: address) == nil)
        }
        precondition(CaptureAccess(microphone: .authorized, screen: true).ready)
        precondition(!CaptureAccess(microphone: .authorized, screen: false).ready)
        precondition(!CaptureAccess(microphone: .denied, screen: true).ready)
        precondition(!CaptureAccess(microphone: .notDetermined, screen: false).ready)
        var offer = CallOffer()
        let call = CallHint(pid:11,name:"Google Chrome",service:"Телемост",browser:true,windowID:1)
        var other = call
        other.windowID = 2
        precondition(offer.shouldShow(call,now:1,suppress:false))
        precondition(!offer.shouldShow(call,now:15,suppress:false))
        precondition(!offer.shouldShow(nil,now:17,suppress:false))
        precondition(!offer.shouldShow(call,now:20,suppress:false))
        precondition(offer.shouldShow(other,now:21,suppress:false))
        precondition(!offer.shouldShow(other,now:4000,suppress:true))
        precondition(!offer.shouldShow(other,now:4001,suppress:false))
        precondition(offer.shouldShow(other,now:4040,suppress:false))
        let error = NSError(domain: SCStreamErrorDomain,code:-3801)
        precondition(CaptureAccess.message(error) == CaptureAccess.denied)
        precondition(CaptureAccess.isAccessWarning("Пользователь отклонил положения и условия захвата приложения, окна или дисплея"))
        precondition(!CaptureAccess.isAccessWarning("Ошибка записи файла"))
        print("PASS 17 titles, 19 URLs, 4 access states, offer deduplication, dismissal, rearm, stream denial and legacy recovery")
    }
}

extension Check {
    static func checkAnalysis() throws {
        var prefs = Preferences()
        precondition(prefs.summary.cloudModel == "gpt-6-luna")
        prefs.summary.route = .openAI
        prefs.summary.cloudModel = "gpt-5.4-mini"
        let speech = prefs.speech.cloudModel
        precondition(prefs.upgradeAnalysis())
        precondition(prefs.summary.model == "gpt-6-luna" && prefs.speech.cloudModel == speech)
        for json in [true, false] {
            let bytes = try prefs.summary.analysisRequest(prompt: "QA", source: "input", json: json)
            let fields = try JSONSerialization.jsonObject(with: bytes) as! [String: Any]
            precondition(fields["model"] as? String == "gpt-6-luna" && fields["reasoning_effort"] as? String == "high")
            if json {
                let format = fields["response_format"] as! [String:Any]
                let schema = format["json_schema"] as! [String:Any]
                let shape = schema["schema"] as! [String:Any]
                let required = shape["required"] as! [String]
                precondition(Set(required) == Set(["overview", "topics", "questions", "decisions"]))
                let props = shape["properties"] as! [String:Any]
                let decision = (props["decisions"] as! [String:Any])["items"] as! [String:Any]
                precondition((decision["required"] as! [String]).contains("kind"))
                precondition(format["type"] as? String == "json_schema" && schema["strict"] as? Bool == true)
            }
            precondition(fields["store"] as? Bool == false && (fields["response_format"] != nil) == json)
        }
        prefs.summary.cloudModel = "gpt-5.4-mini"
        var copy = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(prefs))
        precondition(!copy.upgradeAnalysis() && copy.summary.model == "gpt-5.4-mini")
        for route in [Route.openAI, .local] {
            copy.summary.route = route
            copy.summary.localModel = "gpt-6-luna"
            let bytes = try copy.summary.analysisRequest(prompt: "QA", source: "input", json: true)
            let fields = try JSONSerialization.jsonObject(with: bytes) as! [String: Any]
            precondition(fields["reasoning_effort"] == nil)
        }
        print("PASS Luna High, migration, manual selection, local and other model isolation")
    }

    static func checkLevels() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let format = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 2)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4096)!
        buffer.frameLength = 4096
        for amplitude: Float in [0, 0.25] {
            for i in 0..<4096 {
                buffer.floatChannelData![0][i] = 0
                buffer.floatChannelData![1][i] = -amplitude
            }
            do {
                var settings = format.settings
                settings[AVLinearPCMIsNonInterleaved] = false
                let file = try AVAudioFile(forWriting: url, settings: settings)
                try file.write(from: buffer)
                file.close()
            }
            let asset = AVURLAsset(url: url)
            let track = try await asset.loadTracks(withMediaType: .audio)[0]
            for bits in [16, 32] {
                for big in [true, false] {
                    let reader = try AVAssetReader(asset: asset)
                    let out = AVAssetReaderTrackOutput(track: track, outputSettings: [
                        AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: bits,
                        AVLinearPCMIsFloatKey: bits == 32, AVLinearPCMIsBigEndianKey: big
                    ])
                    reader.add(out)
                    precondition(reader.startReading())
                    var peak: Float = 0
                    while let sample = out.copyNextSampleBuffer() { peak = max(peak, Level.peak(sample)) }
                    precondition(reader.status == .completed && abs(peak - amplitude) < 0.001, "PCM level mismatch")
                }
            }
        }
        print("PASS PCM silence and right-channel signal, both byte orders, float and integer")
    }
}

extension Check {
    static func checkTextModels() throws {
        precondition(TextModel.allCases == [.balanced, .small])
        precondition(TextModel.balanced.bytes == 2740937888 && TextModel.small.bytes == 1280835840)
        let encoder = JSONEncoder(), decoder = JSONDecoder()
        let old = try encoder.encode(Preferences())
        precondition(!String(decoding: old, as: UTF8.self).contains("textModel"))
        var prefs = try decoder.decode(Preferences.self, from: old)
        let before = prefs.speech.model
        prefs.summary.selectText(.balanced)
        prefs.chat = prefs.summary
        prefs.chat?.selectText(.small)
        let restored = try decoder.decode(Preferences.self, from: encoder.encode(prefs))
        precondition(restored.speech.model == before && restored.speech.textModel == nil)
        precondition(restored.summary.route == .device && restored.summary.model == "Qwen3.5 4B")
        precondition(restored.chat?.route == .device && restored.chat?.caption == "На этом Mac · Qwen3.5 2B")
        precondition(restored.chat?.textAvailable == TextModel.small.ready)
        precondition(restored.summary.textAvailable == TextModel.balanced.ready)
        print("PASS embedded text catalog, migration, independent chat, summary and speech")
    }

    static func checkChatMenu() throws {
        var prefs = Preferences()
        prefs.summary.route = .openAI
        let baseline = prefs.chatChoices(embedded: true)
        precondition(baseline.count == 6 && Set(baseline.map(\.id)).count == baseline.count)
        precondition(baseline.filter { $0.matches("  TeRRA ") }.map(\.title) == ["GPT-6.1 Terra"])
        let rawReply = "## Решения\n1. **Проверить** [1] [2]\nПотом [99]\n```\n[1]\n```"
        let reply = AnswerBody(source: rawReply, citations: [1,2])
        precondition(reply.document.string == "Решения\n1.\tПроверить\nПотом [99]\n[1]")
        precondition(reply.source == rawReply)
        let runs = reply.webRuns
        precondition(runs.compactMap { $0["text"] }.joined() == reply.document.string)
        precondition(runs.first?["style"] == "heading")
        precondition(runs.contains { $0["style"] == "code" })
        let inert = AnswerBody(source: "Вопрос </script> & 🗂️")
        precondition(inert.webRuns.compactMap { $0["text"] }.joined() == inert.source)
        let doc = ReadingDocument()
        doc.paragraph("Тема", heading: true)
        doc.paragraph("Первый абзац")
        doc.paragraph("Вторая тема", heading: true)
        precondition(doc.text.string == "Тема\nПервый абзац\nВторая тема")
        let blocks = AnswerBody.parse("**Решения**\n1. Сделать **первое** [1–2]\n- Второе\n## Сроки\n2026 год")
        precondition(blocks.count == 5 && blocks[0].heading && blocks[3].heading)
        precondition(blocks.map(\.marker) == ["", "1", "•", "", ""])
        var edited = prefs
        edited.customChatIDs = ["gpt-custom", "gpt-custom"]
        edited.chatOrder = ["api:gpt-custom", "api:gpt-custom", "api:missing"]
        let restoredMenu = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(edited))
        let choices = restoredMenu.chatChoices(embedded: true)
        precondition(choices.count == 7 && choices.first?.id == "api:gpt-custom")
        let luna = baseline.first { $0.engine.model == SummaryModels.standard }!
        prefs.chat = luna.engine
        prefs.chat?.lunaEffort = .medium
        for row in baseline { prefs.showInChat(row, false) }
        let hidden = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(prefs))
        precondition(hidden.chatChoices(embedded: true).filter(hidden.visibleInChat).isEmpty)
        precondition(hidden.chat?.model == SummaryModels.standard && hidden.summary.lunaEffort == nil)
        let request = try hidden.chat!.analysisRequest(prompt: "QA", source: "input", json: false)
        let fields = try JSONSerialization.jsonObject(with: request) as! [String: Any]
        precondition(fields["reasoning_effort"] as? String == "medium")
        prefs.hiddenChatModels = nil
        prefs.chatCatalog = SummaryModels.choices(catalog: ["gpt-6.3-astra","gpt-6.3-astra","whisper-1","gpt-image-1"])
        let visible = prefs.chatChoices(embedded: true).filter(prefs.visibleInChat)
        precondition(visible.filter(\.cloud).map { $0.engine.model } == ["gpt-6.3-astra", SummaryModels.standard])
        let device = visible.first { $0.engine.textModel == .small }!
        prefs.chat = device.engine
        precondition(prefs.summary.model == SummaryModels.standard && prefs.chat?.route == .device)
        print("PASS model filter, saved visibility, independent Luna effort, catalog and provider change")
    }

    static func checkConversation() throws {
        func sample(_ name: String, _ project: String) -> Meeting {
            var page = Meeting(title: name, project: project, source: "Chrome")
            page.notes = "PRIVATE-NOTES"
            page.lines = [Line(clip: UUID(), side: .system, at: 2, text: name + " согласован")]
            page.duration = 90
            return page
        }
        let a = sample("Запуск", "А"), b = sample("План", "А"), c = sample("PRIVATE-PAGE", "Б")
        let all = [a,b,c]
        let first = try Conversation("Итоги?", meeting: a, projectMode: true, archive: all, history: [], local: true)
        precondition(first.source.contains("План") && !first.source.contains("PRIVATE"))
        let ranges = try first.exchange("Разные встречи [1–2], нет источника [1–999], повтор [2–2]", model: "fixture")
        precondition(ranges.links.map(\.number) == [2])
        let response = try first.exchange("Тестовая группа [1] [1] [2] [999]", model: "fixture-local")
        precondition(response.links.map(\.line) == [a.lines[0].id, b.lines[0].id])
        let next = try Conversation("А срок?", meeting: b, projectMode: true, archive: all, history: [response], local: false)
        precondition(next.source.contains("Тестовая группа") && !next.partial)
        let single = try Conversation("Срок?", meeting: a, projectMode: false, archive: all, history: [response], local: true)
        precondition(!single.source.contains("План") && !single.source.contains("Тестовая группа"))
        let moved = try Conversation("Итоги?", meeting: a, projectMode: true, archive: [a,c], history: [response], local: true)
        precondition(!moved.source.contains("Тестовая группа"))
        let long = try Conversation("Что дальше?", meeting: a, projectMode: true, archive: all,
                                    history: Array(repeating: response, count: 300), local: true)
        precondition(long.partial && long.source.contains("Тестовая группа") && long.source.count < 6000)
        precondition((try? first.exchange(" ", model: "fixture")) == nil)
        precondition(a.moments.count == 1 && a.moments.first?.at == 2 && a.moments.first?.line == a.lines.first?.id)
        var empty = a
        empty.lines = []
        precondition(empty.moments.isEmpty)
        precondition((try? Conversation("Итоги?", meeting: empty, projectMode: false, archive: [], history: [], local: true)) == nil)
        print("Conversation, citations, context bounds and moments OK")
    }

    static func checkIcons() throws {
        let directory = URL(fileURLWithPath: "Sources/Shini/Lucide", isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "svg" }
        precondition(!files.isEmpty)
        for file in files {
            guard let icon = NSImage(contentsOf: file),
                  let cg = icon.cgImage(forProposedRect: nil, context: nil, hints: nil)
            else { preconditionFailure("Cannot render \(file.lastPathComponent)") }
            let bitmap = NSBitmapImageRep(cgImage: cg)
            var painted = 0
            for y in 0..<bitmap.pixelsHigh {
                for x in 0..<bitmap.pixelsWide {
                    if (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.1 { painted += 1 }
                }
            }
            precondition(painted > 0 && painted < bitmap.pixelsHigh * bitmap.pixelsWide, file.lastPathComponent)
        }
        print("Rendered \(files.count) Lucide icons")
    }

    static func checkReading() throws {
        var page = Meeting(title:"Fixture", project:"Test", source:"Chrome")
        var system = Clip(side:.system, start:0, seconds:60)
        system.engine = "OpenAI · gpt-transcribe"
        let speech = Line(clip:system.id, side:.system, at:0, text:"Подготовим новые макеты к вечеру пятницы.")
        let microphone = Clip(side:.microphone,start:0, seconds:60)
        let echo = Line(clip:microphone.id,side:.microphone,at:0.3,text:"Подготовим новые макеты к вечеру пятницы!")
        page.clips = [system,microphone]
        page.lines = [speech,echo]
        precondition(page.readingLines.map(\.id) == [speech.id] && page.lines.count == 2)
        precondition(EchoFilter.clean(page.lines, keeping: [echo.id]).count == 2)
        var distinct = echo
        distinct.text += " Я отдельно подготовлю бюджет."
        precondition(EchoFilter.clean([speech,distinct]).count == 2)
        distinct = echo; distinct.name = "Анна"
        precondition(EchoFilter.clean([speech,distinct]).count == 2)
        distinct = echo; distinct.original = "правка"
        precondition(EchoFilter.clean([speech,distinct]).count == 2)
        precondition(EchoFilter.clean([speech,Line(clip:microphone.id,side:.microphone,at:30,text:speech.text)]).count == 2)
        let brief = [Side.system,.microphone].map { Line(clip:UUID(),side:$0,at:1,text:"Да, точно") }
        precondition(EchoFilter.clean(brief).count == 2)
        precondition(ReadingMode.call.rows(page).map(\.id) == [speech.id] && ReadingMode.all.rows(page).count == 2)
        precondition(Spend.speech([page]).first?.cost == 0.0045)
        let price = Spend.estimate("gpt-6-luna",input:1000,cached:500,write:100,output:100)
        precondition(abs((price ?? 0) - 0.0001075) < 1e-10)
        precondition(Spend.estimate("unknown",input:1000,cached:0,write:0,output:10) == nil)
        var prefs = Preferences()
        precondition(prefs.layout.idle && !prefs.layout.external)
        prefs.layout.vertical = 0.27; prefs.layout.left = true
        let restored = try JSONDecoder().decode(Preferences.self,from: JSONEncoder().encode(prefs))
        precondition(restored.layout.left && restored.layout.vertical == 0.27)
        print("PASS echo, originals, dates, cost, overlays")
    }
}

extension Check {
    static func checkSpeakerEcho() async throws {
        var seed: UInt64 = 123456
        func noise() -> Float {
            seed = seed &* 6364136223846793005 &+ 1
            return Float(Int32(truncatingIfNeeded: seed >> 32)) / Float(Int32.max)
        }
        let count = 48000
        var ref = [Float](), near = [Float]()
        for _ in 0..<count {
            ref.append(noise() * 0.18)
            near.append(noise() * 0.08)
        }
        func energy(_ a: [Float]) -> Float { a.reduce(0) { $0 + $1*$1 } }
        let filter = SpeakerEcho()!
        let zero = [Float](repeating: 0, count: count)
        precondition(filter.reduce(near, reference: zero) == nil)
        precondition(filter.reduce(near, reference: ref) == nil)
        precondition(filter.reduce(zero, reference: ref) == nil)
        precondition(filter.reduce(near, reference: []) == nil)
        var echo = zero
        for lag in [480, 960, 1920] {
            echo = zero
            for i in lag..<count {
                echo[i] = ref[i-lag] * 0.36
                if i >= lag+41 { echo[i] += ref[i-lag-41] * 0.14 }
            }
            let filtered = filter.reduce(echo, reference: ref)!
            precondition(filtered.count == echo.count && energy(filtered) < 0.02 * energy(echo))
            let mixed = zip(near,echo).map(+)
            let result = filter.reduce(mixed, reference: ref) ?? mixed
            let retained = zip(near,result).reduce(Float(0)) { $0 + $1.0*$1.1 } / energy(near)
            precondition(retained > 0.80 && retained < 1.10)
        }
        let meter = EchoMeter()
        meter.append(ref, side: .system)
        meter.append(echo, side: .microphone)
        precondition(meter.peak(at: 1) == 0)
        meter.reset()
        meter.append(near, side: .microphone)
        precondition(meter.peak(at: 2) == nil)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let mic = Clip(side: .microphone, start: 0.01, seconds: 2)
        let call = Clip(side: .system, start: 0.01, seconds: 2)
        func write(_ pcm: [Float], to clip: Clip) throws {
            let url = dir.appendingPathComponent(clip.file)
            let f = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey:kAudioFormatMPEG4AAC,
                AVSampleRateKey:24000,AVNumberOfChannelsKey:1,AVEncoderBitRateKey:48000])
            let b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: UInt32(count))!
            b.frameLength = UInt32(count)
            pcm.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: count) }
            try f.write(from: b)
            f.close()
        }
        try write(ref, to: call)
        try write(echo, to: mic)
        var m = Meeting(title:"Fixture", project:"Test", source:"Chrome")
        m.add(mic)
        let original = dir.appendingPathComponent(mic.file)
        let bytes = try Data(contentsOf: original)
        let unpaired = try await SpeechAudio.prepare(mic, in: m, folder: dir)
        precondition(unpaired.url == original)
        precondition(!SpeechAudio.ready(mic, in: m, now: 2.1))
        precondition(SpeechAudio.ready(mic, in: m, now: 3.5))
        m.add(call)
        precondition(SpeechAudio.ready(mic, in: m, now: 2.1))
        let untouched = try await SpeechAudio.prepare(call, in: m, folder: dir)
        precondition(untouched.url == dir.appendingPathComponent(call.file))
        var prepared: SpeechAudio? = try await SpeechAudio.prepare(mic, in: m, folder: dir)
        let file = prepared!.url
        let decoded = try AVAudioFile(forReading: file)
        precondition(file != original && abs(Int(decoded.length) - count) < 1024)
        prepared = nil
        precondition(!FileManager.default.fileExists(atPath: file.path))
        let after = try Data(contentsOf: original)
        precondition(bytes == after)
        print("PASS speaker reference, delay, overlap, silence, meter, pairing, AAC, originals and temporary input cleanup")
    }
}

extension Check {
    static func checkRecap() throws {
        var old = Meeting(title: "Демо", project: "Тест", source: "Chrome")
        old.overview = "Общий итог"
        for i in 1...11 {
            let line = Line(clip: UUID(), side: .system, at: Double(i), text: "Фраза \(i)")
            old.lines.append(line)
            old.decisions.append(Decision(topic: "Тема \(i)", action: "Пункт \(i).", evidence: line.id))
        }
        let chapters = old.lines.prefix(4).enumerated().map { n, line in
            ["id": line.id.uuidString, "summary": "Глава \(n)."]
        }
        let data = try JSONSerialization.data(withJSONObject: chapters)
        old.chapters = try JSONDecoder().decode([Chapter].self, from: data)
        var page = try JSONDecoder().decode(Meeting.self, from: JSONEncoder().encode(old))
        let report = page.recapText(ledger: Ledger([page]))
        precondition(page.topics == nil && page.draftCount == 11)
        precondition(page.decisions.allSatisfy { report.contains($0.action) })
        precondition(page.chapters!.allSatisfy { report.contains($0.summary) })
        page.topics = [SummaryTopic(title: "Тест", detail: "Аргумент команды")]
        page.questions = ["Кто участвует?"]
        page.decisions[0].kind = "task"
        page.decisions[0].owner = "Анна"
        page.decisions[0].due = "В четверг"
        page.decisions[1].kind = "agreement"
        page.decisions[2].review = .declined
        page.decisions[3].review = .approved
        let ledger = Ledger([page])
        let copy = page.recapText(ledger: ledger)
        let md = String(decoding: Export.markdown(page, ledger: ledger), as: UTF8.self)
        let archive = try Export.archive([page], ledger: ledger, reviewComplete: false)
        for part in ["Аргумент команды", "Кто участвует?", "Анна", "В четверг", "Пункт 11."] {
            precondition(copy.contains(part) && md.contains(part) && String(decoding: archive, as: UTF8.self).contains(part))
        }
        precondition(copy.contains("О чём договорились") && copy.contains("Что сделать") && !copy.contains("Пункт 3."))
        precondition(page.draftCount == 9 && ledger.current(page.decisions[3]) && page.receipts.isEmpty)
        precondition(page.matches("Аргумент") && page.matches("Кто участвует"))
        page.overview = ""
        precondition(page.topics == nil && page.questions == nil)
        print("PASS complete legacy recap (4 chapters + 11 items), grouped tasks, approval isolation, copy, search, Markdown and JSON")
    }
}
