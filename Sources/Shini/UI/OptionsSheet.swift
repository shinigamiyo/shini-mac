import SwiftUI
import ShiniCore

enum SettingsSection: String {
    case general = "Приложение"
    case island = "Островок"
    case dock = "Боковая панель"
    case voices = "Голоса"
    case speech = "Транскрипция"
    case summary = "Итоги встречи"
    case key = "Ключ OpenAI"
    case models = "Модели чата"
    case costs = "Расходы"
    case downloads = "Загрузки"
    case dictionary = "Словарь"
    case agents = "Агенты"
}

struct OptionsSheet: View {
    @ObservedObject var model: Workspace
    @State var options: Preferences
    @State var section: SettingsSection = .speech
    var focusedDetail = false
    @AppStorage("appearance") private var appearance = Appearance.light
    @State private var apiKey = ""
    @State private var cloudCatalog: [String]?
    @State private var agentToken = ""
    @State private var problem = ""
    @State private var customSummary = false
    @State private var advanced = false
    @State private var prior: Engine?
    @State private var clearKey = false
    @State private var clearAgent = false
    @State private var savedKey = false

    var body: some View {
        HStack(spacing: 0) {
            if !focusedDetail {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Настройки").font(.system(size: 20, weight: .bold)).padding(.leading, 9).padding(.bottom, 16)
                    item(.general, "gearshape")
                    item(.island, "capsule")
                    item(.dock, "sidebar.right")
                    Text("МОДЕЛИ И КЛЮЧИ").font(.caption.bold()).tracking(0.7)
                        .foregroundStyle(Paper.muted).padding(.leading, 10).padding(.top, 20).padding(.bottom, 4)
                    item(.models, "message")
                    item(.speech, "waveform")
                    #if !SHINI_LITE || SHINI_VOICES
                    NavigationRow(title: SettingsSection.voices.rawValue, icon: "person.2", active: section == .voices, glyph: "messages-square") {
                        section = .voices
                        problem = ""
                    }
                    #endif
                    item(.summary, "sparkles")
                    item(.key, "key")
                    item(.costs, "chart.bar.xaxis")
                    #if !SHINI_LITE
                    item(.downloads, "arrow.down.circle")
                    #endif
                    Divider().padding(.vertical, 9)
                    item(.dictionary, "book")
                    item(.agents, "paperplane")
                    Spacer()
                    #if SHINI_LITE
                    Text("Shini " + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")).font(.caption).foregroundStyle(Paper.muted).padding(.leading, 9)
                    #endif
                }.padding(.horizontal, 12).padding(.vertical, 23).frame(width: 202).background(Paper.rail)
                    .disabled(model.busy)
                Paper.line.frame(width: 1)
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    if catalog && advanced && section == .speech {
                        Button("К списку", systemImage: "chevron.left") { leaveDetail() }
                    }
                    Text(section == .speech ? "Распознавание речи" : focusedDetail && section == .general ? "Хранилище" : section.rawValue).font(.system(size: 22, weight: .bold))
                }
                    .padding(.horizontal, 24).padding(.top, 22).padding(.bottom, 10)
                content.formStyle(.grouped).frame(maxWidth: .infinity, maxHeight: .infinity)
                Divider()
                if !problem.isEmpty {
                    Text(problem).foregroundStyle(.red).padding(.horizontal, 20).padding(.top, 8)
                }
                HStack {
                    if clearKey { Text("Ключ OpenAI будет удалён").foregroundStyle(.red) }
                    else if !apiKey.clean.isEmpty { Text("Новый ключ OpenAI").foregroundStyle(Paper.muted) }
                    Spacer()
                    Button("Отмена") { model.sheet = nil }.buttonStyle(ActionKey()).keyboardShortcut(.cancelAction)
                    Button("Сохранить", action: save).keyboardShortcut(.defaultAction)
                        .buttonStyle(ActionKey(primary: true))
                }.controlSize(.large).padding(.horizontal, 22).padding(.vertical, 14).disabled(model.busy)
            }.background(Paper.page)
        }.frame(width: min(focusedDetail ? 740 : 940, (NSScreen.main?.visibleFrame.width ?? 1000) - 48), height: min(710, (NSScreen.main?.visibleFrame.height ?? 790) - 68)).interactiveDismissDisabled(model.busy)
            .onChange(of: apiKey) { _, _ in cloudCatalog = nil }
            .onChange(of: clearKey) { _, _ in cloudCatalog = nil }
            .onAppear { savedKey = Keychain.hasOpenAIKey() }
    }

    private var catalog: Bool { LocalRecognizer.available }

    private func leaveDetail() {
        if let prior { options.speech = prior }
        prior = nil
        advanced = false
        problem = ""
    }

    private func item(_ target: SettingsSection, _ image: String) -> some View {
        NavigationRow(title: target.rawValue, icon: image, active: section == target) {
            section = target
            problem = ""
        }
    }

    @ViewBuilder private var content: some View {
        switch section {
        case .costs:
            UsageView(meetings: model.meetings)
        case .models, .key:
            ChatModelSettings(keyPage: section == .key, openKey: { section = .key }, options: $options, apiKey: $apiKey, catalog: $cloudCatalog,
                              clearKey: $clearKey, savedKey: savedKey)
        case .speech, .summary:
            if section == .speech && catalog && !advanced {
                SpeechCatalogView(model: model, options: $options) { route, name in
                    prior = options.speech
                    options.speech.route = route
                    if let name { options.speech.cloudModel = name }
                    advanced = true
                }
            } else {
                ProviderView(model: model, engine: section == .speech ? $options.speech : $options.summary,
                             language: $options.language, instruction: $options.summaryStyle, segments: $options.localSegments,
                             apiKey: $apiKey, cloudCatalog: $cloudCatalog, clearKey: $clearKey,
                             savedKey: savedKey, speech: section == .speech, downloads: { section = .downloads }, openKey: { section = .key },
                             manual: section == .summary && customSummary)
                    .id(section)
                if section == .speech && options.speech.route == .openAI {
                    HStack {
                        Text("Резюме и вопросы · OpenAI").fontWeight(.semibold)
                        Spacer()
                        SummaryModelMenu(current: options.summary.route == .openAI ? options.summary.model : "",
                                         catalog: cloudCatalog, manual: {
                            options.summary.route = .openAI
                            customSummary = true
                            section = .summary
                        }) { id in
                            options.summary.route = .openAI
                            customSummary = false
                            options.summary.cloudModel = id
                        }.frame(width: 275)
                    }.padding(.horizontal, 24).padding(.vertical, 8)
                    if let cloudCatalog, options.summary.route == .openAI, !cloudCatalog.contains(options.summary.model) {
                        Text("Модель резюме не найдена в каталоге этого ключа.").foregroundStyle(.orange)
                            .padding(.horizontal, 24).padding(.bottom, 6)
                    }
                }
            }
        case .voices:
            #if !SHINI_LITE || SHINI_VOICES
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    SpeakerSetup(model: model)
                    Text("Знакомые голоса").font(.headline)
                    VoiceSettings(model: model)
                    if VoiceEngine.supported.contains(.fluid) {
                        Link("FluidAudio · pyannote Community-1 · WeSpeaker · BUT Speech@FIT · CC BY 4.0",
                             destination: URL(string: "https://huggingface.co/FluidInference/speaker-diarization-coreml")!)
                            .font(.caption)
                    }
                    Link("SpeakerKit Core ML · Argmax · CC BY 4.0", destination: URL(string: "https://huggingface.co/argmaxinc/speakerkit-coreml")!).font(.caption)
                }.padding(24)
            }
            #else
            EmptyView()
            #endif
        case .downloads:
            ModelSettings(model: model, options: $options)
        case .dictionary:
            GlossarySettings(options: $options)
        case .agents:
            Form {
                Section("Решения для агента") {
                    Text("Для экспорта файла укажите имя. Для отправки вручную нужен приёмник shini.decision.v1.")
                    TextField("Имя агента", text: $options.recipient)
                    TextField("Адрес приёмника", text: $options.receiver, prompt: Text("https://…"))
                    SecureField("Токен приёмника", text: $agentToken).disabled(clearAgent)
                    Toggle("Удалить токен этого адреса", isOn: $clearAgent)
                }
            }
        case .island: OverlayOptions(options: $options, camera: true)
        case .dock: OverlayOptions(options: $options, camera: false)
        case .general:
            Form {
                if !focusedDetail {
                    Section("Оформление") {
                        Picker("Тема", selection: $appearance) {
                            ForEach(Appearance.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }.pickerStyle(.segmented)
                        Text("Тема меняется сразу и сохраняется при закрытии окна.").foregroundStyle(.secondary)
                    }
                    Section { CaptureAccessView() }
                }
                Section("Хранилище") {
                    let size = model.meetings.reduce(0) { $0 + model.library.bytes($1) }
                    LabeledContent("Аудиозаписи", value: ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))
                    Button("Показать папку данных") { NSWorkspace.shared.open(model.library.base) }
                }
            }
        }
    }

    private func save() {
        do {
            for (page, engine) in [(SettingsSection.speech, options.speech), (.summary, options.summary)] {
                if page == .summary && engine.route == .device && !engine.textAvailable &&
                    (model.prefs.summary.route != .device || model.prefs.summary.textModel != engine.textModel || section == .summary) {
                    section = page
                    throw Problem("Сначала скачайте или выберите модель для итогов.")
                }
                if engine.route == .local && !(1...65535).contains(engine.port) {
                    section = page
                    throw Problem("Укажите порт от 1 до 65535.")
                }
                let old = page == .speech ? model.prefs.speech : model.prefs.summary
                if engine.route == .openAI && !clearKey && (old.route != .openAI || engine.model != old.model) {
                    guard savedKey || !apiKey.clean.isEmpty else {
                        section = .key
                        throw Problem("Введите ключ OpenAI или выберите другой способ обработки.")
                    }
                    guard !engine.model.isEmpty else {
                        section = page
                        throw Problem("Выберите модель или введите её имя.")
                    }
                }
            }
            if !clearKey && apiKey.clean.contains(where: { $0.isWhitespace }) {
                throw Problem("Проверьте ключ OpenAI. В нём не должно быть пробелов.")
            }
            _ = try Glossary(options.terms ?? [])
            var endpoint: URL?
            if !options.receiver.clean.isEmpty || !agentToken.isEmpty || clearAgent {
                endpoint = try Handoff.endpoint(options.receiver)
            }
            if !apiKey.clean.isEmpty || clearKey { try Keychain.put(clearKey ? "" : apiKey, for: Keychain.openAI) }
            if let endpoint, !agentToken.isEmpty || clearAgent {
                try Keychain.put(clearAgent ? "" : agentToken, for: "agent:" + endpoint.absoluteString)
            }
            if clearKey || !apiKey.clean.isEmpty { options.chatCatalog = nil }
            if !clearKey, let cloudCatalog { options.chatCatalog = SummaryModels.choices(catalog: cloudCatalog) }
            apiKey = ""
            agentToken = ""
            model.prefs = options
            model.sheet = nil
        } catch { problem = error.localizedDescription }
    }
}
