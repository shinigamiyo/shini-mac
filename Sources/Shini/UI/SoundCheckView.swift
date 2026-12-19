import SwiftUI
import ShiniCore

struct SoundCheckView: View {
    @ObservedObject var check: SoundCheck
    let name: String
    let hint: String
    let begin: () -> Void
    let back: () -> Void
    let record: () -> Void

    private var reviewed: Bool { [.review, .playing, .done].contains(check.phase) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Проверка звука").font(.system(size: 23, weight: .bold))
                Spacer()
                Text(check.capturing ? "\(max(0, 10 - Int(check.reading.elapsed))) с" : "10 секунд")
                    .font(.headline.monospacedDigit()).foregroundStyle(Paper.ink)
            }
            if reviewed {
                let both = Side.allCases.allSatisfy { (check.reading.signals[$0]?.audibleAt ?? 0) > 0 }
                Text(both ? "Звук поступил с обеих дорожек" : "Проверьте источник перед встречей")
                    .font(.headline)
            } else {
                Text("Скажите пару слов и включите звук в источнике «\(name)». Лучше в наушниках.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 15) {
                meter(.microphone, "Микрофон", "mic.fill")
                Divider()
                meter(.system, name, "speaker.wave.2.fill")
            }.padding(16).background(Paper.rail, in: RoundedRectangle(cornerRadius: 14))
            if check.phase == .listening {
                ProgressView(value: min(check.reading.elapsed, SoundCheck.duration), total: SoundCheck.duration)
                Label("Идёт запись пробы", systemImage: "record.circle").foregroundStyle(.red)
            } else if check.phase == .starting || check.phase == .stopping {
                Text(check.phase == .starting ? "Подключаем звук…" : "Завершаем проверку…")
            } else if reviewed {
                if check.phase == .review {
                    Button("Прослушать пробу", systemImage: "play.fill") { check.listen() }
                        .buttonStyle(ActionKey()).controlSize(.large)
                    Text("Удалим после прослушивания, при выходе или через минуту.")
                        .font(.callout).foregroundStyle(Paper.muted)
                } else if check.phase == .playing {
                    Button("Остановить и удалить", systemImage: "stop.fill") { check.finishListening() }
                } else {
                    Label(check.message, systemImage: "trash").foregroundStyle(Paper.muted)
                }
            } else if check.phase == .failed {
                Text(check.message).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(hint + ". Проба остаётся на Mac и не попадёт во встречи. Если на звонке уже есть участники, получите их согласие.")
                    .font(.callout).foregroundStyle(Paper.muted).fixedSize(horizontal: false, vertical: true)
            }
            if reviewed && check.phase != .playing {
                Text("Начинайте запись только с согласия участников.").font(.caption).foregroundStyle(Paper.muted)
            }
            Divider()
            HStack {
                Button(check.capturing ? "Отменить пробу" : "К источникам") {
                    if check.capturing { check.discard() } else { back() }
                }.buttonStyle(ActionKey()).keyboardShortcut(.cancelAction).disabled(check.phase == .stopping)
                Spacer()
                if !check.capturing && check.phase != .playing {
                    if reviewed {
                        Button("Повторить") { begin() }
                        Button("Записать встречу") { record() }.buttonStyle(ActionKey(primary: true))
                    } else {
                        Button(check.phase == .ready ? "Начать проверку" : "Попробовать снова") { begin() }
                            .buttonStyle(ActionKey(primary: true))
                    }
                }
            }.controlSize(.large)
        }.padding(24).frame(width: 480).background(Paper.page)
          .interactiveDismissDisabled(check.capturing)
          .onDisappear { check.discard() }
    }

    private func meter(_ side: Side, _ title: String, _ symbol: String) -> some View {
        let signal = check.reading.signals[side] ?? Signal()
        let heard = signal.audibleAt > 0
        let status = heard ? "Звук есть" : reviewed ? (signal.receivedAt > 0 ? "Тишина" : "Нет данных")
            : check.capturing ? "Слушаем…" : "Ожидает"
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(title, systemImage: symbol).font(.headline).lineLimit(1)
                Spacer()
                Label(status, systemImage: heard ? "checkmark.circle.fill" : reviewed ? "exclamationmark.triangle.fill" : "circle")
                    .font(.callout.weight(.medium)).fixedSize()
                    .foregroundStyle(heard ? Color.green : reviewed ? Color.orange : Paper.muted)
            }
            if !reviewed {
                let peak = Double(signal.peak).squareRoot()
                ProgressView(value: peak).tint(Paper.ink)
            } else if !heard {
                Text(side == .microphone ? "Проверьте выбранный микрофон и громкость входа." : "Включите звук в приложении или выберите другой источник.")
                    .font(.callout).foregroundStyle(Paper.muted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
