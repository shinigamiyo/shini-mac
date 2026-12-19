import SwiftUI
import ShiniCore

struct DecisionsView: View {
    @ObservedObject var model: Workspace
    let meeting: Meeting
    let showLine: (UUID) -> Void

    var body: some View {
        let ledger = model.ledger
        LazyVStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Что сохранить в проекте").font(.title3.bold())
                Text("Это необязательно. Добавьте только те пункты, которые хотите отслеживать между встречами. Перед отправкой агенту вы увидите отдельное окно подтверждения.")
                    .foregroundStyle(Paper.muted).lineSpacing(3)
            }
            if meeting.decisions.isEmpty {
                Text("Создайте резюме или нажмите «В проект» у нужной реплики. Для обновления выберите ту же тему проекта.")
                    .foregroundStyle(.secondary)
            }
            let decisions = meeting.decisions.filter { $0.review == .draft }
                + meeting.decisions.filter { $0.review != .draft }
            ForEach(decisions) { d in
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(d.topic).font(.system(size: 16, weight: .semibold))
                        Spacer()
                        if d.review == .approved && !ledger.current(d) {
                            Text("Заменено").foregroundStyle(.secondary)
                        } else if ledger.current(d) && ledger.blocked(d, in: meeting) {
                            Text("Есть правки").foregroundStyle(.orange)
                        } else {
                            Text(d.review == .draft ? "Черновик" : d.review.rawValue).font(.callout)
                                .foregroundStyle(d.review == .draft ? Paper.muted : Paper.ink)
                        }
                    }
                    Text(d.action).lineSpacing(4).textSelection(.enabled)
                    if !d.owner.isEmpty || !d.due.isEmpty {
                        Text([d.owner, d.due].filter { !$0.isEmpty }.joined(separator: "   ·   "))
                            .foregroundStyle(.secondary)
                    }
                    if let line = meeting.lines.first(where: { $0.id == d.evidence }) {
                        DisclosureGroup("Источник · " + stamp(line.at)) {
                            Evidence(model: model, meeting: meeting, line: line)
                            Button("Показать в расшифровке") { showLine(line.id) }.buttonStyle(.link)
                        }.font(.callout)
                    }
                    let chain = ledger.history(project: meeting.project, topic: d.topic)
                    if chain.count > 1 {
                        DisclosureGroup("История темы · \(chain.count)") {
                            ForEach(chain) { item in
                                HStack(alignment: .top) {
                                    Button(item.date.formatted(date: .numeric, time: .shortened)) {
                                        model.selected = item.meeting
                                    }.buttonStyle(.link)
                                    Text([item.decision.action, item.decision.owner, item.decision.due]
                                        .filter { !$0.isEmpty }.joined(separator: " · "))
                                    Spacer()
                                    Text(historyLabel(item, ledger: ledger))
                                }.font(.callout).padding(.vertical, 4)
                            }
                        }
                    }
                    if ledger.current(d) && ledger.blocked(d, in: meeting) {
                        Label("Есть новая формулировка. Проверьте её перед передачей.", systemImage: "pause.circle")
                            .foregroundStyle(.orange)
                    }
                    HStack {
                        if d.review == .draft {
                            if chain.count == 1 {
                                Button("Добавить в проект", systemImage: "plus") {
                                    do { try model.review(d, in: meeting, as: .approved, replacing: nil) }
                                    catch { model.notice = error.localizedDescription }
                                }.buttonStyle(SoftKey()).disabled(model.busy || model.skipped > 0)
                            }
                            Button(chain.count == 1 ? "Изменить или отклонить…" : "Сравнить версии…") {
                                model.sheet = .decision(meeting, d)
                            }.buttonStyle(.link)
                        } else if ledger.current(d) {
                            Button("Передать агенту…", systemImage: "arrow.up.right") {
                                model.sheet = .send(meeting, d, model.prefs.recipient)
                            }
                                .disabled(ledger.blocked(d, in: meeting))
                            Button(meeting.mine(d) ? "Убрать из моих" : "Моё обещание") {
                                do { try model.change(meeting.id) { $0.setMine(d, !meeting.mine(d)) } }
                                catch { model.notice = error.localizedDescription }
                            }.disabled(ledger.blocked(d, in: meeting))
                            Button("Уточнить") {
                                let draft = Decision(topic: d.topic, action: d.action, owner: d.owner,
                                                     due: d.due, evidence: d.evidence)
                                model.sheet = .decision(meeting, draft)
                            }
                        }
                    }.disabled(model.busy || model.skipped > 0)
                    if model.skipped > 0 { Text("Журнал неполный. Проверка и передача приостановлены.").foregroundStyle(.orange) }
                    ForEach(meeting.receipts.filter { $0.decision == d.id }) { receipt in
                        Text("\(receipt.at.formatted()) · \(receipt.recipient) · \(receipt.channel)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Paper.line))
            }
        }
    }

    private func historyLabel(_ item: ShiniCore.Record, ledger: Ledger) -> String {
        guard item.decision.review == .approved else { return item.decision.review.rawValue }
        guard ledger.current(item.decision) else { return "Было" }
        if model.skipped > 0 { return "Архив неполный" }
        return ledger.blocked(item.decision, in: meeting) ? "Есть правки" : "Сейчас"
    }
}

private struct Evidence: View {
    @ObservedObject var model: Workspace
    let meeting: Meeting
    let line: Line

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button(stamp(line.at)) { model.playback.play(meeting, library: model.library, at: max(0, line.at - 1)) }
                .buttonStyle(.link).monospacedDigit().disabled(!meeting.hasAudio || model.mode != .idle)
            Text("«\(line.text)»").lineSpacing(3).textSelection(.enabled)
                .font(.system(.body, design: .serif))
        }
        .padding(.leading, 12).padding(.vertical, 5)
        .overlay(alignment: .leading) { Rectangle().fill(Paper.ink.opacity(0.55)).frame(width: 2) }
    }
}

struct DecisionSheet: View {
    @ObservedObject var model: Workspace
    let meeting: Meeting
    @State var proposal: Decision
    @State private var problem = ""

    var body: some View {
        let ledger = model.ledger
        let prior = ledger.active(project: meeting.project, topic: proposal.topic)
        let topics = Set(ledger.records.filter {
            $0.project.key == meeting.project.key && ledger.current($0.decision)
        }.map(\.topic)).sorted()
        VStack(alignment: .leading, spacing: 14) {
            Text("Проверка решения").font(.title2.bold())
            Text("Проект · " + meeting.project).foregroundStyle(.secondary)
            HStack {
                TextField("Тема решения", text: $proposal.topic)
                if !topics.isEmpty {
                    Menu("Связать с темой") {
                        ForEach(topics, id: \.self) { name in Button(name) { proposal.topic = name } }
                    }.fixedSize()
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let prior, let old = model.meetings.first(where: { $0.id == prior.meeting }) {
                        Text("Было · " + prior.date.formatted()).font(.headline).foregroundStyle(.secondary)
                        Text([prior.decision.action, prior.decision.owner, prior.decision.due]
                            .filter { !$0.isEmpty }.joined(separator: " · ")).strikethrough()
                        if let line = old.lines.first(where: { $0.id == prior.decision.evidence }) {
                            Evidence(model: model, meeting: old, line: line)
                        }
                        let recipients = Set(old.receipts.filter { $0.decision == prior.id }.map(\.recipient))
                        if !recipients.isEmpty {
                            Text("У прежней версии были получатели · " + recipients.sorted().joined(separator: ", ")
                                 + ". Обновление отправляется вручную.").foregroundStyle(.orange)
                        }
                        Divider()
                    }
                    Text(prior == nil ? "Новая договорённость" : "Станет").font(.headline)
                    if let line = meeting.lines.first(where: { $0.id == proposal.evidence }) {
                        Evidence(model: model, meeting: meeting, line: line)
                    }
                    TextField("Формулировка", text: $proposal.action, axis: .vertical).lineLimit(2...6)
                    HStack {
                        TextField("Кто отвечает", text: $proposal.owner)
                        TextField("Срок словами участника", text: $proposal.due)
                    }
                    Text("Сверьте цитату со звуком. Оставьте неподтверждённые поля пустыми. Совпадение проекта и темы связывает версии.")
                        .font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxHeight: 350)
            if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
            HStack {
                Button("Закрыть") { model.sheet = nil }.buttonStyle(ActionKey()).keyboardShortcut(.cancelAction)
                if meeting.decisions.contains(where: { $0.id == proposal.id }) {
                    Button("Отклонить") { apply(.declined, prior: nil) }
                }
                Spacer()
                Button("В черновики") { apply(.draft, prior: nil) }
                Button(prior == nil ? "Подтвердить" : "Заменить прежнее") {
                    apply(.approved, prior: prior?.id)
                }.buttonStyle(ActionKey(primary: true))
            }
        }.padding(24).frame(width: 565).textFieldStyle(.roundedBorder)
        .onDisappear { model.playback.stop(reset: true) }
    }

    private func apply(_ review: Review, prior: UUID?) {
        do {
            try model.review(proposal, in: meeting, as: review, replacing: prior)
            model.sheet = nil
        } catch { problem = error.localizedDescription }
    }
}

struct PacketSheet: View {
    @ObservedObject var model: Workspace
    let meeting: Meeting
    let decision: Decision
    let suggestedRecipient: String
    @State private var recipient = ""
    @State private var network = false
    @State private var problem = ""
    @State private var sending = false

    var body: some View {
        let packet = try? Packet(decision, in: meeting, ledger: model.ledger, recipient: recipient)
        let endpoint = try? Handoff.endpoint(model.prefs.receiver)
        VStack(alignment: .leading, spacing: 13) {
            Text("Передать решение").font(.title2.bold())
            Picker("Способ", selection: $network) {
                Text("Файл для агента").tag(false)
                Text("Отправить по сети").tag(true)
            }.pickerStyle(.segmented).labelsHidden()
            TextField("Имя получателя", text: $recipient).textFieldStyle(.roundedBorder)
            if network {
                Text(endpoint?.absoluteString ?? "Укажите адрес приёмника в настройках.")
                    .textSelection(.enabled).foregroundStyle(.secondary)
            }
            if let packet, let data = try? packet.bytes() {
                Text("Содержимое пакета").font(.headline)
                ScrollView {
                    Text(String(decoding: data, as: UTF8.self))
                        .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }.padding(12).background(.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
                if meeting.receipts.contains(where: { $0.decision == decision.id && $0.recipient == recipient.clean }) {
                    Text("Для этого получателя уже создавали пакет этой версии.").foregroundStyle(.orange)
                }
                if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
                HStack {
                    Button("Отмена") { model.sheet = nil }
                    Spacer()
                    Button(network ? "Отправить агенту" : "Сохранить файл…") {
                        let target = network ? endpoint : nil
                        sending = true
                        Task {
                            defer { sending = false }
                            do {
                                if try await model.handOff(packet, data: data, endpoint: target) { model.sheet = nil }
                            } catch { problem = error.localizedDescription }
                        }
                    }.disabled(network && endpoint == nil).buttonStyle(ActionKey(primary: true))
                }
            } else {
                Text("Укажите получателя, чтобы проверить содержимое.").foregroundStyle(.secondary)
                Button("Отмена") { model.sheet = nil }
            }
        }.padding(24).frame(width: 545, height: 510, alignment: .topLeading)
        .onAppear { recipient = suggestedRecipient }
        .disabled(sending).interactiveDismissDisabled(sending)
    }
}
