import SwiftUI
import ShiniCore

struct UsageView: View {
    let meetings: [Meeting]
    @State private var days = 7
    @State private var entries = [Spend]()
    @State private var selection: Date?
    @State private var details = false
    private let audio = Paper.ink
    private let text = Color(red: 0.1, green: 0.64, blue: 0.55)
    private let calendar = Calendar.current

    private func usd(_ n: Double) -> String {
        if n > 0 && n < 0.0001 { return "< 0,0001 $" }
        return n.formatted(.number.locale(Locale(identifier: "ru_RU")).precision(.fractionLength(n < 1 && n > 0 ? 4 : 2))) + " $"
    }

    private func sum(_ rows: [Spend]) -> Double { rows.reduce(0) { $0 + $1.cost } }
    private func amount(_ rows: [Spend]) -> String {
        rows.isEmpty ? "Нет данных" : rows.allSatisfy { $0.unknown == $0.count } ? "Нет цены" : usd(sum(rows))
    }
    private var dates: [Date] {
        let today = calendar.startOfDay(for: Date())
        return (1-days...0).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }
    private func dateLabel(_ day: Date) -> String { day.formatted(.dateTime.locale(Locale(identifier: "ru_RU")).day().month(.abbreviated)) }

    var body: some View {
        let period = dates
        let rows = entries.filter { period.contains(calendar.startOfDay(for: $0.day)) }
        let groups = Dictionary(grouping: rows) { calendar.startOfDay(for: $0.day) }
        let shown = selection.map { groups[$0] ?? [] } ?? rows
        let models = Dictionary(grouping: shown, by: \.model)
        let missing = shown.reduce(0) { $0 + $1.unknown }
        VStack(spacing: 17) {
            HStack(spacing: 8) {
                Glyph("chart-no-axes-column", size: 20).foregroundStyle(Paper.ink)
                Text("Оценка затрат OpenAI").font(.headline)
                Spacer()
                HStack(spacing: 3) {
                    ForEach([7,30], id: \.self) { value in
                        Button { days = value; selection = nil } label: {
                            Text("\(value) дней").fontWeight(.medium).padding(.horizontal, 12).frame(height: 28)
                        }.buttonStyle(RowStyle(active: days == value))
                            .accessibilityAddTraits(days == value ? .isSelected : [])
                    }
                }.padding(3).background(Paper.rail, in: RoundedRectangle(cornerRadius: 12))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 20) {
                        VStack(alignment: .leading, spacing: 9) {
                            Text("Оценка за \(days) дней").foregroundStyle(Paper.muted)
                            Text(amount(rows)).font(.system(size: 32, weight: .bold, design: .rounded))
                                .lineLimit(1).minimumScaleFactor(0.65).monospacedDigit()
                            let speech = rows.filter { $0.seconds > 0 }
                            let answers = rows.filter { $0.seconds == 0 }
                            category("Аудио", speech, audio)
                            category("Текст", answers, text)
                        }.frame(width: 186, alignment: .leading)
                        Divider()
                        daily(period, groups)
                    }.padding(18).background(Paper.rail, in: RoundedRectangle(cornerRadius: 18))
                    HStack {
                        Text(selection.map { "Модели · " + dateLabel($0) } ?? "По моделям").font(.headline)
                        Spacer()
                        if selection != nil { Button("Весь период") { selection = nil }.buttonStyle(.link) }
                    }
                    if shown.isEmpty {
                        Text("Нет сохранённых запросов за выбранное время. Локальная обработка сюда не входит.")
                            .foregroundStyle(Paper.muted)
                    }
                    ForEach(models.keys.sorted { sum(models[$0] ?? []) > sum(models[$1] ?? []) }, id: \.self) { name in
                        modelRow(name, models[name] ?? [], total: sum(shown))
                    }
                    if missing > 0 { Text("Не вошло в сумму · \(missing) без цены или статистики").foregroundStyle(.orange) }
                    Divider()
                    DisclosureGroup("Как считается сумма", isExpanded: $details) {
                        Text("Аудио учитывается по длительности каждой обработанной дорожки на дату встречи. Удалённые записи и повторы могут не попасть в сумму. Текст включает конспекты и вопросы с доступной статистикой API. Подписка ChatGPT не учитывается.")
                            .font(.callout).lineSpacing(3).foregroundStyle(Paper.muted).padding(.top, 5)
                    }
                    Link(destination: URL(string: "https://platform.openai.com/usage")!) {
                        HStack { Text("Сверить со списаниями OpenAI"); Glyph("arrow-up-right", size: 14) }
                    }
                }.padding(.horizontal, 3).padding(.bottom, 8)
            }
        }.padding(.horizontal, 24).padding(.bottom, 16)
            .background(Paper.page).task { entries = await UsageHistory.shared.history() + Spend.speech(meetings) }
    }

    private func category(_ title: String, _ rows: [Spend], _ color: Color) -> some View {
        HStack {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title).foregroundStyle(Paper.muted)
            Spacer()
            Text(rows.isEmpty ? "Нет данных" : amount(rows)).monospacedDigit()
        }
    }

    private func daily(_ dates: [Date], _ groups: [Date:[Spend]]) -> some View {
        let peak = max(groups.values.map(sum).max() ?? 0, 0.0000001)
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("По дням").fontWeight(.semibold)
                Spacer()
                if let selection { Text(dateLabel(selection) + " · " + amount(groups[selection] ?? [])).foregroundStyle(Paper.ink) }
                else { Text("Выберите день").foregroundStyle(Paper.muted).font(.caption) }
            }
            HStack(alignment: .bottom, spacing: days == 7 ? 6 : 2) {
                ForEach(dates, id: \.self) { date in
                    let group = groups[date] ?? []
                    let first = sum(group.filter { $0.seconds > 0 })
                    let second = sum(group.filter { $0.seconds == 0 })
                    Button { selection = selection == date ? nil : date } label: {
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            if second > 0 { text.frame(height: max(2, 70 * second / peak)) }
                            if first > 0 { audio.frame(height: max(2, 70 * first / peak)) }
                            if first + second == 0 {
                                (group.isEmpty ? Paper.line : Color.orange).frame(height: group.isEmpty ? 3 : 7)
                            }
                        }.frame(maxWidth: days == 7 ? 23 : 8).clipShape(RoundedRectangle(cornerRadius: 4))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(selection == date ? Paper.ink.opacity(0.09) : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).help(dateLabel(date) + " · " + amount(group))
                        .accessibilityLabel(dateLabel(date) + " · " + amount(group))
                }
            }.frame(height: 78)
            HStack {
                Text(dateLabel(dates[0]))
                Spacer()
                Text(dateLabel(dates[days - 1]))
            }.font(.caption).foregroundStyle(Paper.muted)
        }
    }

    private func modelRow(_ name: String, _ rows: [Spend], total: Double) -> some View {
        let seconds = rows.reduce(0.0) { $0 + $1.seconds }
        let count = rows.reduce(0) { $0 + $1.count }
        let tokens = rows.reduce(0) { $0 + $1.tokens }
        let color = seconds > 0 ? audio : text
        return HStack(spacing: 13) {
            Glyph(seconds > 0 ? "audio-lines" : "sparkles", size: 19).foregroundStyle(color)
                .frame(width: 38, height: 38).background(color.opacity(0.11), in: RoundedRectangle(cornerRadius: 11))
            VStack(alignment: .leading, spacing: 4) {
                Text(SummaryModels.title(name)).font(.headline)
                Text(seconds > 0 ? stamp(seconds) + " по дорожкам" : "Запросов \(count) · токенов \(tokens)")
                    .foregroundStyle(Paper.muted).font(.callout)
            }
            Spacer()
            if total > 0 && sum(rows) > 0 {
                ProgressView(value: sum(rows) / total).tint(color).frame(width: 100)
                    .accessibilityLabel("Доля расходов")
            }
            Text(amount(rows)).bold().monospacedDigit().frame(minWidth: 94, alignment: .trailing)
        }
    }
}
