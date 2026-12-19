import SwiftUI
import ShiniCore

struct SummaryModelMenu: View {
    let current: String
    var catalog: [String]? = nil
    var saved: String? = nil
    var manual: (() -> Void)? = nil
    let choose: (String) -> Void

    var body: some View {
        let options = SummaryModels.choices(catalog: catalog)
        Menu {
            if let saved, !options.contains(saved) {
                Button(saved) { choose(saved) }
                Divider()
            }
            if options.isEmpty {
                Text("В каталоге нет знакомых текстовых моделей")
            }
            ForEach(options, id: \.self) { id in
                Button {
                    choose(id)
                } label: {
                    if current == id {
                        Label(SummaryModels.title(id), systemImage: "checkmark")
                    } else {
                        Text(SummaryModels.title(id))
                    }
                }
            }
            if let manual {
                Divider()
                Button("Указать другую модель…", action: manual)
            }
        } label: {
            HStack(spacing: 8) {
                Text(current.isEmpty ? "Выбрать модель" : SummaryModels.title(current))
                    .font(.system(size: 14, weight: .semibold)).lineLimit(2)
                Spacer(minLength: 2)
                Image(systemName: "chevron.up.chevron.down")
            }.padding(.horizontal, 12).frame(minHeight: 40)
                .background(Paper.ink.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden)
        .help("Выбрать модель")
        .accessibilityLabel("Модель резюме")
        .accessibilityValue(current.isEmpty ? "Не выбрана" : SummaryModels.title(current))
    }
}
