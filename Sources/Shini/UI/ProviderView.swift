import SwiftUI
import ShiniCore

struct ProviderView: View {
    @ObservedObject var model: Workspace
    @Binding var engine: Engine
    @Binding var language: String
    @Binding var instruction: String?
    @Binding var segments: Bool
    @Binding var apiKey: String
    @Binding var cloudCatalog: [String]?
    @Binding var clearKey: Bool
    let savedKey: Bool
    let speech: Bool
    let downloads: () -> Void
    let openKey: () -> Void
    @State private var serverCatalog: [String]?
    private var models: [String]? { cloud ? cloudCatalog : serverCatalog }
    @State private var failure = ""
    @State private var probe: Task<Void, Never>?
    @State var manual = false

    private var device: Bool { engine.route == .device }
    private var cloud: Bool { engine.route == .openAI }
    private var choices: [String] {
        guard cloud else { return models ?? [] }
        if !speech { return SummaryModels.choices(catalog: cloudCatalog) }
        let presets = ["gpt-transcribe", "whisper-1"]
        return presets + (cloudCatalog ?? []).filter {
            !presets.contains($0) && $0.hasSuffix("-transcribe") && !$0.contains("live") && !$0.contains("realtime")
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                HStack(spacing: 10) {
                    if !speech && TextModel.supported {
                        provider(.device, "На этом Mac", "Без API", "cpu")
                    } else {
                        #if !SHINI_LITE
                        provider(.device, "Встроенная", "Внутри Shini", "internaldrive")
                        #endif
                    }
                    provider(.openAI, "OpenAI", "Облачный API", "cloud")
                    provider(.local, "Свой сервер", "Дополнительно", "desktopcomputer")
                }.disabled(model.busy)
                if device {
                    if !speech && TextModel.supported {
                        TextCatalog(model: model, engine: engine, compact: false) { selected in
                            engine = selected
                        }
                    } else {
                        let pack: ModelPack = speech ? .speech : .summary
                        Label(pack.title, systemImage: "cpu").font(.headline)
                        if pack.available { Text("Установлена. Данные останутся на этом Mac.") }
                        else { Button("Перейти к загрузкам", action: downloads) }
                    }
                } else {
                    if !cloud { connection }
                    modelPicker
                    if cloud {
                        Button(savedKey && !clearKey ? "Ключ OpenAI сохранён  ›" : apiKey.clean.isEmpty ? "Добавить ключ OpenAI  ›" : "Изменить ключ  ›", action: openKey)
                            .buttonStyle(.link)
                    }
                }
                if !speech {
                    Divider()
                    HStack {
                        Text("Что включить в итоги").font(.headline)
                        Spacer()
                        Button("Сбросить") { instruction = nil }.buttonStyle(.link)
                    }
                    TextEditor(text: Binding(get: { instruction ?? Minutes.editorial },
                                             set: { instruction = String($0.prefix(3000)) }))
                        .font(.body).frame(minHeight: 170).padding(10)
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Paper.line))
                    Text("Пожелания к отдельной встрече можно добавить перед отправкой.     \((instruction ?? Minutes.editorial).count) / 3000").font(.callout).foregroundStyle(Paper.muted)
                }
                if speech {
                    Divider()
                    HStack {
                        Text("Язык встречи").fontWeight(.medium)
                        Spacer()
                        Picker("Язык", selection: $language) {
                            Text("Русский").tag("ru")
                            Text("English").tag("en")
                            Text("Авто").tag("")
                        }.labelsHidden().pickerStyle(.segmented).frame(width: 248)
                    }
                    if engine.route == .local {
                        Toggle("Сервер возвращает время реплик (verbose_json)", isOn: $segments)
                    }
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24).padding(.bottom, 18)
        }
        .onChange(of: engine.port) { _, _ in reset() }
        .onChange(of: apiKey) { _, _ in reset() }
        .onChange(of: clearKey) { _, _ in reset() }
        .onDisappear { reset() }
    }

    private func provider(_ route: Route, _ title: String, _ detail: String, _ icon: String) -> some View {
        let selected = engine.route == route
        return Button {
            guard !selected else { return }
            reset()
            manual = false
            engine.route = route
            if !speech && route == .openAI && ["gpt-5-mini","gpt-5-nano"].contains(engine.cloudModel) {
                engine.cloudModel = SummaryModels.standard
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                Text(title).fontWeight(.medium)
            }.frame(maxWidth: .infinity, minHeight: 38)
        }.buttonStyle(RowStyle(active: selected, bordered: true))
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var connection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Group {
                Text("Адрес и порт сервера").fontWeight(.semibold)
                HStack {
                    Text("127.0.0.1").monospaced()
                    TextField("Порт", text: Binding(get: { engine.port == 0 ? "" : String(engine.port) },
                        set: { engine.port = Int($0) ?? 0 })).frame(width: 86)
                    Spacer()
                    checkButton
                }
            }
            if let models {
                let found = models.contains(engine.model)
                Label("В каталоге моделей · \(models.count)" + (engine.model.isEmpty ? "" :
                        found ? ". Выбранная модель есть в списке." : ". Выбранной модели в списке нет."),
                      systemImage: found ? "checkmark.circle" : "info.circle")
                    .foregroundStyle(found ? Color.green : Paper.muted)
            } else if !failure.isEmpty {
                Label(failure, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
            } else {
                Text("Запустите сервер с поддержкой \(speech ? "/v1/audio/transcriptions" : "/v1/chat/completions"). Кнопка «Проверить» запросит список моделей.")
                    .foregroundStyle(Paper.muted).fixedSize(horizontal: false, vertical: true)
            }
        }.textFieldStyle(.roundedBorder).controlSize(.large)
    }

    private var checkButton: some View {
        Button(probe == nil ? "Проверить" : "Проверяю…") {
            reset()
            if cloud { cloudCatalog = nil }
            let source = engine
            let key = cloud ? apiKey : ""
            probe = Task { @MainActor in
                defer { if !Task.isCancelled { probe = nil } }
                do {
                    let list = try await source.catalog(newKey: key)
                    guard !Task.isCancelled else { return }
                    if source.route == .openAI { cloudCatalog = list } else { serverCatalog = list }
                } catch {
                    guard !Task.isCancelled else { return }
                    failure = error is URLError && !cloud
                        ? "Сервер не отвечает. Проверьте порт и запустите сервер." : error.localizedDescription
                }
            }
        }.disabled(probe != nil)
    }

    private func reset() {
        probe?.cancel()
        probe = nil
        serverCatalog = nil
        failure = ""
    }

    private var modelPicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(speech ? "Модель речи" : "Модель резюме").fontWeight(.semibold)
                Spacer()
                if cloud && !speech {
                    SummaryModelMenu(current: engine.model, catalog: cloudCatalog, manual: { manual = true }) { id in
                        engine.cloudModel = id
                        manual = false
                    }.frame(width: 275)
                } else if !choices.isEmpty {
                    Menu {
                        ForEach(choices, id: \.self) { name in
                            Button(name) {
                                if cloud { engine.cloudModel = name } else { engine.localModel = name }
                                manual = false
                            }
                        }
                        Divider()
                        Button("Ввести имя вручную") { manual = true }
                    } label: {
                        Text(manual || engine.model.isEmpty ? "Выбрать модель" : engine.model).lineLimit(1)
                    }.frame(width: 275).controlSize(.large)
                }
            }
            if manual || (!choices.contains(engine.model) && (!cloud || speech || !SummaryModels.presets.contains(engine.model))) {
                TextField(cloud ? "Идентификатор модели OpenAI" : "Имя модели на сервере", text: cloud ? $engine.cloudModel : $engine.localModel)
                    .textFieldStyle(.roundedBorder).controlSize(.large)
                    .onChange(of: engine.model) { _, value in
                        if !choices.contains(value) { manual = true }
                    }
            }
            if cloud {
                Text(speech
                     ? (engine.model == "whisper-1" ? "Время каждой реплики. " : "Реплики включаются отдельно в каждом звонке. ") + "Аудио уйдёт в OpenAI только после подтверждения. API платный."
                     : "Платный API получит текст после подтверждения. Модель чата выбирается отдельно.")
                    .foregroundStyle(Paper.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
