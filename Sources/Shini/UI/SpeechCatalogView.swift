import SwiftUI
import ShiniCore

struct SpeechCatalogView: View {
    private enum Filter: String, CaseIterable {
        case all = "Все", mac = "Этот Mac", cloud = "Облако"
    }

    @ObservedObject var model: Workspace
    @Binding var options: Preferences
    let configure: (Route, String?) -> Void
    @State private var filter = Filter.all
    @State private var search = ""
    @State private var running: SpeechModel?
    @State private var progress = 0.0
    @State private var checking = false
    @State private var problem = ""
    @State private var removing: SpeechModel?
    @State private var retry: SpeechModel?

    private var active: SpeechModel? {
        model.prefs.speech.route == .device ? model.prefs.speech.offline : nil
    }
    private var local: [SpeechModel] {
        filter == .cloud ? [] : SpeechModel.allCases.filter { matches($0.title + " локально Mac русский") }
    }
    private var remote: [String] {
        filter == .mac ? [] : ["gpt-transcribe", "whisper-1"].filter { matches("OpenAI " + $0) }
    }
    private var showServer: Bool { filter != .cloud && matches("Свой сервер localhost Mac") }
    private func matches(_ text: String) -> Bool {
        search.clean.isEmpty || text.localizedCaseInsensitiveContains(search.clean)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 12) {
                HStack {
                    Image(systemName: "magnifyingglass").foregroundStyle(Paper.muted)
                    TextField("Поиск моделей", text: $search).textFieldStyle(.plain)
                    if !search.isEmpty {
                        Button { search = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain)
                    }
                }.padding(.horizontal, 10).frame(height: 32)
                    .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Paper.line))
                Picker("Где обрабатывать", selection: $filter) {
                    ForEach(Filter.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().pickerStyle(.segmented).frame(width: 247).controlSize(.large)
            }.disabled(model.busy)
            HStack {
                if active == .parakeet {
                    Label("Язык определяется автоматически", systemImage: "globe")
                } else {
                    Picker("Язык речи", selection: $options.language) {
                        Text("Русский").tag("ru")
                        Text("Английский").tag("en")
                        Text("Авто").tag("")
                    }.fixedSize()
                }
                Spacer()
                Text("Для записи модель не нужна").foregroundStyle(Paper.muted).font(.callout)
            }.disabled(model.busy)
            if let running {
                HStack {
                    if checking { ProgressView().controlSize(.small) }
                    Text((checking ? "Проверка · " : "Загрузка · ") + running.title)
                    Spacer()
                    Button("Отменить") { model.job?.cancel() }
                }
                if !checking { ProgressView(value: progress) }
            }
            if !problem.isEmpty {
                Text(problem).foregroundStyle(.red).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if local.isEmpty && remote.isEmpty && !showServer {
                        ContentUnavailableView.search(text: search)
                    }
                    ForEach(local) { item in
                        localRow(item)
                        Divider()
                    }
                    ForEach(remote, id: \.self) { name in
                        providerRow("OpenAI · " + name, name == "gpt-transcribe" ? "Рекомендуем для записи · $0.0045 за минуту аудио" : "Старая модель · время реплик", .openAI, name)
                        Divider()
                    }
                    if showServer {
                        providerRow("Свой сервер", "Для уже запущенной модели на Mac", .local, nil)
                    }
                }.disabled(model.busy)
            }
            Text("Локальная модель включится сразу после проверки. Загрузки идут с Hugging Face. Файлы OpenBot используются без копирования.")
                .font(.callout).foregroundStyle(Paper.muted).fixedSize(horizontal: false, vertical: true)
        }.padding(.horizontal, 22).padding(.bottom, 12)
        .confirmationDialog("Убрать модель Shini в Корзину?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), presenting: removing) { item in
            Button("Убрать в Корзину", role: .destructive) {
                do {
                    try item.trash()
                    problem = ""
                    retry = nil
                } catch { problem = error.localizedDescription }
            }
        } message: { item in
            Text(item.title + ". Встречи и файлы OpenBot сохранятся.")
        }
    }

    private func localRow(_ item: SpeechModel) -> some View {
        let own = item.installed
        let external = !own && item.shared
        let present = own || external
        let selected = active == item && present && retry != item
        let size = ByteCountFormatter.string(fromByteCount: item.bytes, countStyle: .file)
        let origin = own ? "В Shini" : external ? "В OpenBot" : "На Mac"
        let note = item == .parakeet ? "Автоязык" : "Русский и другие языки"
        return HStack(spacing: 12) {
            icon(selected ? "checkmark.circle.fill" : present ? "desktopcomputer" : "arrow.down.circle", selected)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).font(.system(size: 14, weight: .semibold))
                Text("\(origin) · \(size) · \(note)").font(.system(size: 12)).foregroundStyle(Paper.muted)
            }
            Spacer(minLength: 4)
            if running == item {
                ProgressView().controlSize(.small)
            } else if selected {
                Text("Выбрана").foregroundStyle(Paper.ink).fontWeight(.medium)
            } else if !item.owned || own {
                let download = !present || (external && retry == item)
                Button {
                    activate(item, download: download)
                } label: {
                    Text(download ? "Скачать" : "Использовать").fontWeight(.medium)
                        .padding(.horizontal, 12).frame(height: 30)
                }.buttonStyle(RowStyle(active: present && !download, bordered: !present || download))
            } else {
                Text("Неполная").foregroundStyle(.orange)
            }
            if item.owned && !selected {
                Button { removing = item } label: { Image(systemName: "trash").frame(width: 24, height: 28) }
                    .buttonStyle(RowStyle()).help("Убрать из Shini")
            }
        }.padding(.horizontal, 6).frame(minHeight: 62)
            .background(selected ? Paper.selected.opacity(0.45) : .clear, in: RoundedRectangle(cornerRadius: 9))
    }

    private func icon(_ name: String, _ selected: Bool) -> some View {
        Image(systemName: name).font(.system(size: 18)).frame(width: 24)
            .foregroundStyle(selected ? Paper.ink : Paper.muted)
    }

    private func providerRow(_ title: String, _ subtitle: String, _ route: Route, _ name: String?) -> some View {
        let engine = model.prefs.speech
        let chosen = engine.route == route && !engine.model.isEmpty && (name == nil || name == engine.model)
        return Button { configure(route, name) } label: {
            HStack(spacing: 12) {
                icon(chosen ? "checkmark.circle.fill" : route == .local ? "server.rack" : "cloud", chosen)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 14, weight: .semibold))
                    Text(subtitle).font(.system(size: 12)).foregroundStyle(Paper.muted)
                }
                Spacer()
                Text("Настроить").foregroundStyle(Paper.ink)
                Image(systemName: "chevron.right").foregroundStyle(Paper.muted)
            }.padding(.horizontal, 6).frame(minHeight: 62)
        }.buttonStyle(RowStyle())
    }

    private func activate(_ item: SpeechModel, download: Bool) {
        guard !model.busy else { return }
        running = item
        progress = 0
        checking = !download
        problem = ""
        let language = options.language
        model.progress = item.title
        model.job = Task { @MainActor in
            defer { running = nil; model.job = nil; model.progress = nil }
            do {
                if download {
                    try await item.install { bytes, _ in
                        await MainActor.run {
                            guard running == item else { return }
                            progress = max(progress, min(1, Double(bytes) / Double(item.bytes)))
                        }
                    }
                }
                checking = true
                let recognizer = try await LocalRecognizer(item, language: language)
                try await recognizer.check()
                try Task.checkCancellation()
                var prefs = model.prefs
                prefs.speech.route = .device
                prefs.speech.offline = item
                prefs.language = language
                model.prefs = prefs
                options.speech = prefs.speech
                retry = nil
            } catch {
                if !Task.isCancelled {
                    retry = item
                    problem = error.localizedDescription
                }
            }
        }
    }
}
