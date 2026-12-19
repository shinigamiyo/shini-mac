import SwiftUI
import ShiniCore

struct OverlayOptions: View {
    @Binding var options: Preferences
    let camera: Bool

    var body: some View {
        Form {
            if camera {
                Section("Режим") {
                    Toggle("Показывать островок у камеры", isOn: $options.island)
                    Group {
                        Toggle("Показывать в покое", isOn: $options.layout.idle)
                        Toggle("Показывать и на других экранах", isOn: $options.layout.external)
                        Toggle("Последняя реплика при наведении", isOn: $options.layout.showText)
                        Toggle("Показать результат после встречи", isOn: $options.layout.showResult)
                        Toggle("Отклик трекпада при наведении и добавлении метки", isOn: $options.haptics)
                    }.disabled(!options.island)
                }
                Section("Звонки") {
                    Toggle("Предлагать запись VK Звонков, Телемоста и Meet по заголовку", isOn: Binding(
                        get: { options.suggestCalls ?? true }, set: { options.suggestCalls = $0 }))
                    ChromeLinkSettings(enabled: $options.chromeLinks).disabled(!(options.suggestCalls ?? true))
                }.disabled(!options.island)
                Section("Размер островка") {
                    HStack {
                        preview(true)
                        preview(false)
                    }
                    slider("Ширина", $options.layout.width, 0.9...1.4)
                    slider("Высота", $options.layout.height, 0.85...1.45)
                    Button("Сбросить размер") { options.layout.width = 1; options.layout.height = 1 }
                    Text("Вырез камеры задаёт минимальный размер.").foregroundStyle(.secondary)
                }.disabled(!options.island)
            } else {
                Section("Во время встречи") {
                    Toggle("Показывать боковую панель", isOn: Binding(get: { options.sidePanel ?? true }, set: { options.sidePanel = $0 }))
                    Text("Наведите на край экрана, чтобы увидеть реплики и заметки. Булавка закрепляет панель, ручка сверху двигает её вдоль края.")
                        .foregroundStyle(.secondary)
                }
                Section("Расположение") {
                    Picker("Показывать", selection: $options.layout.foregroundOnly) {
                        Text("Поверх других приложений").tag(false)
                        Text("Только в Shini").tag(true)
                    }
                    Picker("Дисплей", selection: $options.layout.screen) {
                        Text("Вместе с окном Shini").tag("auto")
                        ForEach(Array(Set(NSScreen.screens.map(\.localizedName) + [options.layout.screen])).filter { $0 != "auto" }.sorted(), id:\.self) { name in Text(name).tag(name) }
                    }
                    Picker("Край экрана", selection: $options.layout.left) {
                        Text("Слева").tag(true)
                        Text("Справа").tag(false)
                    }.pickerStyle(.segmented)
                    slider("Размер", $options.layout.scale, 0.85...1.3)
                    slider("Высота от нижнего края", $options.layout.vertical, 0...1)
                    Button("Сбросить размер и положение") {
                        options.layout.scale = 1; options.layout.vertical = 0.5; options.layout.left = false; options.layout.screen = "auto"
                    }
                }.disabled(options.sidePanel == false)
                Section("Поведение") {
                    Toggle("Скрывать до наведения", isOn: $options.layout.autoHide)
                    Toggle("Оставлять полоску у края", isOn: $options.layout.handle).disabled(!options.layout.autoHide)
                }.disabled(options.sidePanel == false)
            }
            Text("При демонстрации всего экрана участники могут увидеть текст и заметки.").foregroundStyle(.secondary)
        }.toggleStyle(.switch)
    }

    private func slider(_ label: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack {
            Text(label)
            Slider(value: value, in: range, step: 0.05)
            Text(value.wrappedValue.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit().frame(width: 50)
        }
    }

    private func preview(_ notch: Bool) -> some View {
        VStack {
            HStack {
                Circle().fill(Color.red).frame(width: 6, height: 6)
                Spacer()
                Text("02:18").font(.caption.monospacedDigit()).foregroundStyle(.white)
            }.padding(.horizontal, 12).frame(width: (notch ? 156 : 100)*options.layout.width, height: 26*options.layout.height)
                .background(.black, in: RoundedRectangle(cornerRadius: notch ? 8 : 18))
            Text(notch ? "У камеры" : "Внешний экран").font(.caption)
        }.frame(maxWidth: .infinity).padding(.vertical, 10).background(Paper.rail, in: RoundedRectangle(cornerRadius: 12))
    }
}
