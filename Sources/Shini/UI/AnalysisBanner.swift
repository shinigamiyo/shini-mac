import SwiftUI
import ShiniCore

struct AnalysisState {
    let start: Date
    let model: String
    var done = 0
    var total = 0
    var groups = 0
    var title: String {
        if total == 0 { return "Подготавливаем текст" }
        if groups == 1 { return "Выделяем решения и задачи" }
        if done < groups { return "Анализируем часть \(done + 1) из \(groups)" }
        return done + 1 == total ? "Собираем общее резюме" : "Объединяем итоги по темам"
    }
}

struct AnalysisBanner: View {
    let state: AnalysisState
    let stop: () -> Void
    @State private var cancelling = false
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 14) {
                Image(systemName: "sparkles").font(.title2).foregroundStyle(Paper.ink)
                    .frame(width: 42, height: 42).background(Paper.selected, in: Circle())
                VStack(alignment: .leading, spacing: 4) {
                    Text(cancelling ? "Останавливаем…" : state.title).font(.system(size: 16, weight: .semibold))
                    Text(state.model).foregroundStyle(Paper.muted).lineLimit(1)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text(state.start, style: .timer).monospacedDigit().frame(width: 70, alignment: .trailing)
                    if state.total > 0 { Text("Готово \(state.done) из \(state.total) шагов").font(.caption).foregroundStyle(Paper.muted) }
                }
                Button("Остановить") { cancelling = true; stop() }.buttonStyle(SoftKey()).disabled(cancelling)
            }
            if state.total > 0 {
                GeometryReader { geo in
                    let step = geo.size.width / CGFloat(state.total)
                    Capsule().fill(Paper.ink.opacity(0.10))
                    Capsule().fill(Paper.key).frame(width: step * CGFloat(state.done))
                    Capsule().fill(Paper.ink.opacity(0.4)).frame(width: step).offset(x: step * CGFloat(state.done))
                }.frame(height: 5)
            }
        }.padding(16).background(Paper.ink.opacity(0.045), in: RoundedRectangle(cornerRadius: 16))
            .frame(maxWidth: 880).padding(.horizontal, 24).padding(.top, 14)
    }
}
