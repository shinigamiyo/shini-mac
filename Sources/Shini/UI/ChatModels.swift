import SwiftUI
import ShiniCore

private struct ModelSearch: View {
    @Binding var query: String
    var body: some View {
        HStack(spacing: 8) {
            Glyph("search", size: 15).foregroundStyle(Paper.muted)
            TextField("Найти модель", text: $query).textFieldStyle(.plain)
            if !query.isEmpty {
                Button { query = "" } label: { Glyph("x", size: 14) }
                    .buttonStyle(.plain).accessibilityLabel("Очистить поиск")
            }
        }.padding(.horizontal, 12).frame(height: 36)
            .background(Paper.rail, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Paper.line))
    }
}

struct ChatModels: View {
    @ObservedObject var model: Workspace
    let engine: Engine
    let choose: (Engine, Bool) -> Void
    let settings: () -> Void
    @State private var query = ""
    @State private var provider: Bool?
    @State private var hasKey = false

    private var cloud: Bool { provider ?? (engine.route == .openAI) }
    private var current: String { ChatChoice(engine).id }

    var body: some View {
        let visible = model.prefs.chatChoices().filter(model.prefs.visibleInChat)
        let rows = visible.filter { $0.cloud == cloud && $0.matches(query) }
        HStack(spacing: 0) {
            VStack(spacing: 9) {
                source(true, "cloud", "OpenAI")
                source(false, "cpu", "На Mac")
                Spacer()
                Button(action: settings) {
                    Glyph("settings", size: 18).frame(width: 40, height: 36)
                }.buttonStyle(RowStyle()).help("Модели чата и ключ API").accessibilityLabel("Модели чата и ключ API")
            }.padding(.vertical, 14).frame(width: 60).background(Paper.rail).disabled(model.busy)
            Paper.line.frame(width: 1)
            VStack(alignment: .leading, spacing: 10) {
                Text(cloud ? "OpenAI" : "На этом Mac").font(.system(size: 16, weight: .semibold))
                Text(cloud ? (hasKey ? "Платный API · ключ сохранён" : "Для отправки нужен ключ API") : "Обработка на устройстве")
                    .font(.callout).foregroundStyle(Paper.muted)
                ModelSearch(query: $query).disabled(model.busy)
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        if rows.isEmpty {
                            Text(query.clean.isEmpty ? "Нет видимых моделей" : "Совпадений нет")
                                .foregroundStyle(Paper.muted).padding(.vertical, 10)
                            Button(query.clean.isEmpty ? "Настроить список" : "Очистить поиск") {
                                if query.clean.isEmpty { settings() } else { query = "" }
                            }.buttonStyle(.link)
                        }
                        let embedded = rows.filter { $0.engine.route == .device }.compactMap { $0.engine.textModel }
                        if !embedded.isEmpty {
                            TextCatalog(model: model, engine: engine, compact: true,
                                        select: { choose($0, true) }, choices: embedded)
                        }
                        ForEach(rows.filter { $0.engine.route != .device || $0.engine.textModel == nil }) { row in
                            entry(row).disabled(model.busy)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                Divider()
                if cloud && engine.route == .openAI && engine.model == SummaryModels.standard {
                    Text("Уровень усилий").font(.callout.weight(.medium)).foregroundStyle(Paper.muted)
                    effortPicker.disabled(model.busy)
                }
                Button(action: settings) {
                    HStack {
                        Text(cloud && !hasKey ? "Добавить ключ OpenAI" : "Настроить список моделей")
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption)
                    }.padding(.horizontal, 7).frame(height: 29)
                }.buttonStyle(RowStyle()).foregroundStyle(Paper.ink).disabled(model.busy)
            }.padding(16).background(Paper.page)
        }.frame(width: 436, height: min(466, (NSScreen.main?.visibleFrame.height ?? 700) - 100))
            .onAppear { hasKey = Keychain.hasOpenAIKey() }
    }

    private var effortPicker: some View {
        ChoiceStrip<ChatEffort>(items: ChatEffort.allCases, selected: engine.lunaEffort ?? .high,
                                columns: 3, title: { level in
            switch level {
            case .none: return "Без"
            case .max: return "Максимум"
            case .xhigh: return "Очень выс."
            default: return level.title
            }
        }, select: { level in
            var changed = engine
            changed.lunaEffort = level
            choose(changed, false)
        })
    }

    private func source(_ value: Bool, _ icon: String, _ name: String) -> some View {
        Button { provider = value; query = "" } label: {
            VStack(spacing: 5) {
                Glyph(icon, size: 19)
                Text(name).font(.system(size: 10, weight: .medium))
            }.frame(width: 50, height: 51)
        }.buttonStyle(RowStyle(active: cloud == value))
            .accessibilityAddTraits(cloud == value ? .isSelected : [])
    }

    private func entry(_ row: ChatChoice) -> some View {
        let active = row.id == current
        return Button { choose(row.engine, true) } label: {
            HStack(spacing: 9) {
                Image(systemName: active ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 16)).foregroundStyle(active ? Paper.ink : Paper.muted.opacity(0.65))
                Text(row.title).font(.system(size: 14, weight: active ? .semibold : .regular)).lineLimit(1)
                Spacer(minLength: 0)
                if row.id == ChatChoice(model.prefs.summary).id {
                    Text("для итогов").font(.caption).foregroundStyle(Paper.muted)
                }
            }.padding(.horizontal, 9).frame(height: 35)
        }.buttonStyle(RowStyle(active: active)).help(row.detail)
            .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct ChoiceStrip<Item: Hashable>: View {
    let items: [Item]
    let selected: Item
    let columns: Int
    let title: (Item) -> String
    let select: (Item) -> Void
    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: columns), spacing: 4) {
            ForEach(items, id: \.self) { item in
                Button { select(item) } label: {
                    Text(title(item)).font(.system(size: 12, weight: .medium))
                        .lineLimit(1).minimumScaleFactor(0.85).frame(maxWidth: .infinity, minHeight: 29)
                }.buttonStyle(RowStyle(active: selected == item))
                    .accessibilityAddTraits(selected == item ? .isSelected : [])
            }
        }.padding(4).background(Paper.rail, in: RoundedRectangle(cornerRadius: 12))
    }
}

struct ChatModelSettings: View {
    let keyPage: Bool
    let openKey: () -> Void
    @State private var filter = "Все"
    @State private var custom = ""
    @State private var adding = false
    @Binding var options: Preferences
    @Binding var apiKey: String
    @Binding var catalog: [String]?
    @Binding var clearKey: Bool
    let savedKey: Bool
    @State private var query = ""
    @State private var probe: Task<Void, Never>?
    @State private var error = ""

    var body: some View {
        let choices = options.chatChoices(catalog: catalog)
        let count = choices.filter(options.visibleInChat).count
        let rows = choices.filter { $0.matches(query) && (filter == "Все" || options.visibleInChat($0) == (filter == "В меню")) }
        VStack(alignment: .leading, spacing: 12) {
          if !keyPage {
            HStack {
                ChoiceStrip(items: ["Все", "В меню", "Скрытые"], selected: filter, columns: 3, title: { $0 }) { filter = $0 }
                    .frame(width: 270)
                Spacer()
                Button(adding ? "Отмена" : "+ Модель OpenAI") { adding.toggle() }.buttonStyle(ActionKey())
            }
            if adding {
                HStack {
                    TextField("Идентификатор модели, например gpt-5.4", text: $custom)
                        .controlSize(.large)
                    Button("Добавить в меню") {
                        let id = custom.clean
                        if !choices.contains(where: { $0.id == "api:" + id }) {
                            options.customChatIDs = (options.customChatIDs ?? []) + [id]
                        }
                        options.hiddenChatModels?.remove("api:" + id)
                        query = id
                        custom = ""
                        filter = "Все"
                        adding = false
                    }.buttonStyle(ActionKey()).disabled(custom.clean.range(of: #"^[a-zA-Z0-9][a-zA-Z0-9._:-]{0,127}$"#, options: .regularExpression) == nil)
                }
            }
            ModelSearch(query: $query)
            HStack {
                Text("В меню чата · \(count) из \(choices.count)").fontWeight(.medium)
                Spacer()
                Button("Сбросить порядок и видимость") {
                    options.hiddenChatModels = nil
                    options.chatOrder = nil
                    query = ""
                    filter = "Все"
                }.buttonStyle(.link)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    if rows.isEmpty {
                        Text("Совпадений нет").foregroundStyle(Paper.muted)
                    }
                    ForEach([true, false], id: \.self) { cloud in
                        let group = rows.filter { $0.cloud == cloud }
                        if !group.isEmpty {
                            HStack(spacing: 7) {
                                Glyph(cloud ? "cloud" : "cpu", size: 16).foregroundStyle(Paper.ink)
                                Text(cloud ? "OpenAI" : "На этом Mac").font(.headline)
                                Spacer()
                                Text(cloud ? "Платный API" : "Локально").font(.caption).foregroundStyle(Paper.muted)
                            }
                            LazyVStack(spacing: 0) {
                                ForEach(group) { item in
                                    if item.id != group.first?.id { Divider().padding(.leading, 14) }
                                    row(item, group: group, choices: choices)
                                }
                            }.background(Paper.rail, in: RoundedRectangle(cornerRadius: 13))
                                .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Paper.line))
                        }
                    }
                }.padding(.bottom, 5)
            }
            Divider()
            HStack {
                Text("Изменения списка не скачивают модели и не меняют текущий выбор.")
                    .font(.callout).foregroundStyle(Paper.muted)
                Spacer()
                Button(savedKey ? "Ключ OpenAI" : "Добавить ключ", action: openKey).buttonStyle(.link)
            }
          } else {
            Text("Один ключ для чата, итогов и распознавания речи.").foregroundStyle(Paper.muted)
            HStack {
                Text("Ключ OpenAI").font(.headline)
                Spacer()
                if savedKey { Toggle("Удалить при сохранении", isOn: $clearKey).font(.callout) }
            }
            HStack {
                SecureField(savedKey ? "Ключ сохранён · введите для замены" : "Ключ API OpenAI", text: $apiKey)
                    .textFieldStyle(.roundedBorder).controlSize(.large).disabled(clearKey)
                Button(probe == nil ? "Обновить список" : "Проверяю…", action: refresh)
                    .buttonStyle(ActionKey()).disabled(probe != nil || clearKey || (!savedKey && apiKey.clean.isEmpty))
            }
            Text(!error.isEmpty ? error : catalog != nil ? "Каталог получен. Нажмите «Сохранить», чтобы применить список." :
                    "Обновление запрашивает у OpenAI только каталог моделей. Без текста и аудио.")
                .font(.caption).foregroundStyle(!error.isEmpty ? Color.red : Paper.muted)
            Divider()
            Label("Доступ к связке ключей", systemImage: "lock").font(.headline)
            Text("Если macOS попросит пароль связки «Вход» для Shini, выберите «Разрешать всегда», чтобы не подтверждать каждый запрос. Пароль вводите только в системном окне.")
                .foregroundStyle(Paper.muted).fixedSize(horizontal: false, vertical: true)
            Link("Создать ключ OpenAI ↗", destination: URL(string: "https://platform.openai.com/api-keys")!)
            Spacer()
          }
        }.padding(.horizontal, 24).padding(.bottom, 15)
            .onDisappear { cancel() }
            .onChange(of: apiKey) { _, _ in cancel() }
            .onChange(of: clearKey) { _, _ in cancel() }
    }

    private func row(_ item: ChatChoice, group: [ChatChoice], choices: [ChatChoice]) -> some View {
        let active = item.id == ChatChoice(options.chat ?? options.summary).id
        let visible = options.visibleInChat(item)
        let index = group.firstIndex { $0.id == item.id } ?? 0
        return HStack(spacing: 8) {
            Text(item.title).font(.system(size: 14, weight: .medium)).lineLimit(1)
            if active {
                Text("В чате").font(.caption.weight(.medium)).foregroundStyle(Paper.ink)
                    .padding(.horizontal, 7).padding(.vertical, 3).background(Paper.selected, in: Capsule())
            }
            if let local = item.engine.textModel, item.engine.route == .device {
                Text(local.ready ? "Установлена" : (local.exists ? "Не готова · " : "Не скачана · ") + ByteCountFormatter.string(fromByteCount: local.bytes, countStyle: .file))
                    .foregroundStyle(Paper.muted)
            }
            Spacer(minLength: 0)
            ForEach([-1, 1], id: \.self) { delta in
                let other = index + delta
                Button {
                    guard group.indices.contains(other) else { return }
                    var ids = choices.map(\.id)
                    if let a = ids.firstIndex(of: item.id), let b = ids.firstIndex(of: group[other].id) {
                        ids.swapAt(a, b)
                        options.chatOrder = ids
                    }
                } label: {
                    Image(systemName: delta < 0 ? "chevron.up" : "chevron.down").frame(width: 24, height: 28)
                }.buttonStyle(RowStyle()).disabled(!group.indices.contains(other))
                    .accessibilityLabel(item.title + (delta < 0 ? " выше" : " ниже"))
            }
            Button { options.showInChat(item, !visible) } label: {
                Label(visible ? "В меню" : "Добавить", systemImage: visible ? "checkmark" : "plus")
                    .font(.callout.weight(.medium)).frame(width: 96, height: 29)
            }.buttonStyle(RowStyle(active: visible, bordered: !visible))
                .help(visible ? "Скрыть из меню" : "Показать в меню")
                .accessibilityLabel((visible ? "Скрыть " : "Добавить ") + item.title)
        }.padding(.horizontal, 12).frame(height: 46).help(item.detail)
    }

    private func cancel() {
        probe?.cancel()
        probe = nil
        error = ""
    }

    private func refresh() {
        cancel()
        var source = options.summary
        source.route = .openAI
        let key = apiKey
        probe = Task { @MainActor in
            defer { if !Task.isCancelled { probe = nil } }
            do {
                let names = try await source.catalog(newKey: key)
                guard !Task.isCancelled else { return }
                guard !SummaryModels.choices(catalog: names).isEmpty else {
                    error = "Не нашёл текстовых моделей. Прежний список сохранён."
                    return
                }
                catalog = names
            } catch let issue {
                if !Task.isCancelled { error = issue.localizedDescription }
            }
        }
    }
}
