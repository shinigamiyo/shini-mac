import SwiftUI
import ShiniCore

struct VoiceSettings: View {
    @ObservedObject var model: Workspace
    @State private var profiles: [VoiceProfile]?
    @State private var problem = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Сравнение включается отдельно при разделении голосов. Удаление профиля не меняет подписи в прошлых встречах.")
            if let profiles {
                if profiles.isEmpty { Text("Нет сохранённых голосов").foregroundStyle(.secondary) }
                ForEach(profiles) { profile in
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(profile.name)
                            Text(VoiceEngine.supported.filter { profile.count($0) > 0 }
                                .map { $0.title + " · " + String(profile.count($0)) + " из 3" }.joined(separator: "   "))
                                .font(.caption).foregroundStyle(Paper.muted)
                        }
                        Spacer()
                        Button("Забыть сейчас", role: .destructive) {
                            do {
                                let remaining = try VoiceProfile.all().filter { $0.id != profile.id }
                                try VoiceProfile.store(remaining)
                                self.profiles = remaining
                                model.samples = [:]
                                model.hints = [:]
                            } catch { problem = error.localizedDescription }
                        }
                    }
                }
            } else {
                Button("Показать сохранённые профили") {
                    do { profiles = try VoiceProfile.all() }
                    catch { problem = error.localizedDescription }
                }
            }
            if !problem.isEmpty { Text(problem).foregroundStyle(.red) }
        }.buttonStyle(ActionKey()).disabled(model.busy)
    }
}
