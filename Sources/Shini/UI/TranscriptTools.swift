import SwiftUI
import ShiniCore

struct GlossarySettings: View {
    @Binding var options: Preferences
    @State private var heard = ""
    @State private var spelling = ""
    @State private var problem = ""

    var body: some View {
        Form {
            Section("Словарь на этом Mac") {
                Text("Для новых расшифровок замена целых слов выполняется автоматически после распознавания. Для старых откройте меню встречи → Применить словарь.")
                HStack {
                    TextField("Как слышится", text: $heard)
                    Image(systemName: "arrow.right")
                    TextField("Как писать", text: $spelling)
                    Button("Добавить") {
                        let terms = (options.terms ?? []) + [Term(heard, spelling)]
                        do {
                            _ = try Glossary(terms)
                            options.terms = terms
                            heard = ""; spelling = ""; problem = ""
                        } catch { problem = error.localizedDescription }
                    }.disabled(heard.clean.isEmpty || spelling.clean.isEmpty)
                }
                if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
                ForEach(options.terms ?? []) { item in
                    HStack {
                        Text(item.heard + " → " + item.spelling)
                        Spacer()
                        Button("Убрать") { options.terms?.removeAll { $0.id == item.id } }
                    }
                }
            }
        }
    }
}

struct CorrectionView: View {
    @ObservedObject var model: Workspace
    let page: Meeting
    let line: Line
    @State var text: String
    @State var name: String
    @State private var group = false
    @State private var remember = false
    @State private var existing: VoiceProfile?
    @State private var problem = ""

    var body: some View {
        let locked = page.protectedLines.contains(line.id)
        VStack(alignment: .leading, spacing: 12) {
            Text("Реплика · " + stamp(line.at)).font(.title2.bold())
            Text("Сейчас · " + line.participant).font(.callout).foregroundStyle(Paper.muted)
            NameChoices(names: page.participantNames, name: $name)
            TextField("Имя участника", text: $name)
            if page.hasAudio {
                Button("Послушать с " + stamp(line.at)) { model.playback.play(page, library: model.library, at: max(0, line.at - 0.2)) }
                    .buttonStyle(ActionKey())
            }
            if let voice = line.voice, let hint = model.hints[voice] {
                Button("Подставить имя «" + hint + "»") { name = hint; group = true }
            }
            if line.voice != nil || line.side == .microphone {
                let count = page.lines.filter { $0.side == line.side && $0.voice == line.voice && ($0.name == nil || $0.name == line.name) }.count
                Toggle("Этот голос во всей встрече · \(count) репл.", isOn: $group)
            }
            if let voice = line.voice, model.samples[voice] != nil {
                Toggle("Участник согласен. Запомнить голос на этом Mac", isOn: $remember)
                Text("В Связке ключей останутся имя и числовой образец. К знакомому голосу можно добавить образец с другого звонка.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            TextEditor(text: $text).font(.body).frame(height: 130).disabled(locked)
            if locked {
                Text("Текст связан с решением или черновиком. Цитата защищена.").foregroundStyle(.orange)
            } else if let original = line.original {
                Button("Вернуть исходный текст") { text = original }
            }
            Text("После правки потребуется заново составить резюме. Решения останутся.").foregroundStyle(.secondary)
            if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Отмена") { model.sheet = nil }.buttonStyle(ActionKey()).keyboardShortcut(.cancelAction)
                Button("Сохранить") {
                    do { try save() }
                    catch { problem = error.localizedDescription }
                }.buttonStyle(ActionKey(primary: true)).disabled(text.clean.isEmpty || model.busy || (name.clean.isEmpty && (remember || group)))
            }
        }.padding(24).frame(width: 500)
        .alert(item: $existing) { profile in
            Alert(title: Text("Это тот же человек?"),
                  message: Text("Уже есть профиль «" + profile.name + "». Новый образец дополнит его. Если это другой человек, укажите фамилию."),
                  primaryButton: .default(Text("Добавить образец")) {
                      do { try save(confirming: profile.id) }
                      catch { problem = error.localizedDescription }
                  }, secondaryButton: .cancel(Text("Назад")))
        }
    }
    private func save(confirming profileID: UUID? = nil) throws {
        let rows = page.lines.filter { row in
            row.id == line.id || (group && row.side == line.side && row.voice == line.voice && (row.name == nil || row.name == line.name))
        }
        let names = name.clean.isEmpty ? [:] : Dictionary(uniqueKeysWithValues: rows.map { ($0.id, name) })
        var updated: [VoiceProfile]?
        if remember, let voice = line.voice, let vector = model.samples[voice] {
            guard !name.clean.isEmpty, name.clean != "Собеседник \(voice)" else {
                throw Problem("Введите имя участника.")
            }
            var profiles = try VoiceProfile.all()
            if let i = profiles.firstIndex(where: { $0.name.key == name.key }) {
                guard profileID == profiles[i].id else { existing = profiles[i]; return }
                try profiles[i].add(vector, engine: model.sampleEngine)
            } else {
                guard profileID == nil else { throw Problem("Профиль изменился. Откройте реплику заново.") }
                profiles.append(VoiceProfile(name: name, vector: vector, engine: model.sampleEngine))
            }
            updated = profiles
        }
        try model.change(page.id) { try $0.correct([line.id: text], names: names) }
        if let updated {
            do { try VoiceProfile.store(updated) }
            catch { throw Problem("Реплика сохранена, но голос не запомнен. " + error.localizedDescription) }
            model.hints = [:]
        }
        model.sheet = nil
    }
}

struct GlossaryPreview: View {
    private struct Edit {
        let line: Line
        let value: String
    }

    @ObservedObject var model: Workspace
    let page: Meeting
    @State private var problem = ""

    var body: some View {
        let rules = try? Glossary(model.prefs.terms ?? [])
        let locked = page.protectedLines
        let edits = page.lines.compactMap { row -> Edit? in
            guard let value = rules?.apply(row.text), value != row.text else { return nil }
            return Edit(line: row, value: value)
        }
        let changes = Dictionary(uniqueKeysWithValues: edits.filter { !locked.contains($0.line.id) }.map { ($0.line.id, $0.value) })
        VStack(alignment: .leading, spacing: 14) {
            Text("Словарь · проверка замен").font(.title2.bold())
            if edits.isEmpty { Text("Нет замен. Добавьте слова в настройках Shini.") }
            List(edits, id: \.line.id) { item in
                VStack(alignment: .leading, spacing: 5) {
                    Text(stamp(item.line.at) + " · " + item.line.text).foregroundStyle(.secondary)
                    if locked.contains(item.line.id) {
                        Text("Пропускаем цитату решения").foregroundStyle(.orange)
                    } else { Text(item.value) }
                }
            }
            Text("После замены нужно обновить резюме. Исходный текст доступен через «Править».")
            if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Отмена") { model.sheet = nil }.buttonStyle(ActionKey()).keyboardShortcut(.cancelAction)
                Button("Заменить · \(changes.count)") {
                    do {
                        try model.change(page.id) { try $0.correct(changes, names: [:]) }
                        model.sheet = nil
                    } catch { problem = error.localizedDescription }
                }.disabled(changes.isEmpty || model.busy)
            }
        }.padding(24).frame(width: 560, height: 460)
    }
}
