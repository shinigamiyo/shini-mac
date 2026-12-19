import SwiftUI
import ShiniCore
import UniformTypeIdentifiers

struct ImportSheet: View {
    @ObservedObject var model: Workspace
    @State var project: String
    @State private var date = Date()
    @State private var title = ""
    @State private var url: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Label("Импорт записи", systemImage: "square.and.arrow.down").font(.title2.bold())
            Button(url?.lastPathComponent ?? "Выбрать аудио или видео…") {
                let panel = NSOpenPanel()
                panel.allowedContentTypes = [.audio, .movie]
                panel.canChooseDirectories = false
                panel.allowsMultipleSelection = false
                guard panel.runModal() == .OK, let file = panel.url else { return }
                url = file
                title = file.deletingPathExtension().lastPathComponent
                date = (try? file.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()
            }.buttonStyle(ActionKey())
            TextField("Название встречи", text: $title)
            ProjectField(model: model, text: $project)
            DatePicker("Дата и время встречи", selection: $date)
            Text("Проверьте дату файла. Сохраним только копию звука на Mac. Расшифровка запускается отдельно.")
                .foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Отмена") { model.sheet = nil }.buttonStyle(ActionKey()).keyboardShortcut(.cancelAction)
                Button("Импортировать") {
                    guard let url else { return }
                    model.sheet = nil
                    model.startImport(url, title: title, project: project, date: date)
                }.disabled(url == nil || model.busy).buttonStyle(ActionKey(primary: true)).keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 480).textFieldStyle(.roundedBorder)
    }
}
