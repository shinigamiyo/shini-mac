import EventKit
import SwiftUI
import ShiniCore

struct AgendaView: View {
    @ObservedObject var model: Workspace
    let project: String
    @StateObject private var agenda = Agenda()
    @State private var day = Date()
    @State private var preparing: Appointment?
    @State private var expanded = false

    var body: some View {
        if let item = preparing {
            let join: (() -> Void)? = item.link.map { url in { _ = NSWorkspace.shared.open(url) } }
            StartSheet(model: model, project: project.isEmpty ? item.calendar : project, title: item.title,
                       occurrence: item.id, context: item.service + "  ·  " + item.clock, withoutCapture: join, join: join)
        } else {
            HStack(alignment: .top, spacing: 22) {
                VStack(alignment: .leading, spacing: 12) {
                    Label("Календарь", systemImage: "calendar").font(.title2.bold())
                    DatePicker("День", selection: $day, displayedComponents: .date)
                        .labelsHidden().datePickerStyle(.graphical)
                    Button("Сегодня") { day = Date() }
                    Divider()
                    Text("Google, iCloud, Exchange и CalDAV подключаются через «Системные настройки → Учётные записи интернета → Календари».")
                    Button("Открыть Календарь Mac") {
                        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
                            NSWorkspace.shared.open(url)
                        }
                    }.buttonStyle(.link)
                    Text("macOS запрашивает полный доступ. Shini только читает выбранные календари.")
                        .foregroundStyle(.secondary)
                }.frame(width: 260)
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text(day.formatted(.dateTime.day().month(.wide).year())).font(.title2.bold())
                        Spacer()
                        Button("Готово") { model.sheet = nil }.buttonStyle(ActionKey()).keyboardShortcut(.cancelAction)
                    }
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            sources
                            Divider()
                            let pages = model.meetings.filter { Calendar.current.isDate($0.date, inSameDayAs: day) }
                            ForEach(agenda.items) { item in
                                appointment(item)
                            }
                            if agenda.items.isEmpty && pages.isEmpty {
                                Text("На этот день встреч нет.").foregroundStyle(.secondary)
                            }
                            if !pages.isEmpty {
                                Label("Мои записи", systemImage: "waveform").font(.headline)
                                ForEach(pages) { page in
                                    Button { open(page) } label: {
                                        Text(page.date.formatted(date: .omitted, time: .shortened) + "   " + page.title)
                                    }.buttonStyle(.link)
                                }
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(4)
                    }
                }
            }.padding(24).frame(width: 740, height: 515)
            .onAppear { agenda.refresh(day); expanded = agenda.selected.isEmpty }
            .onChange(of: day) { _, date in agenda.refresh(date) }
            .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in agenda.refresh(day) }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                agenda.refresh(day)
            }
        }
    }

    @ViewBuilder private var sources: some View {
        if agenda.connected {
            DisclosureGroup("Выбрать календари", isExpanded: $expanded) {
                VStack(alignment: .leading) {
                    ForEach(agenda.calendars, id: \.calendarIdentifier) { calendar in
                        Toggle(calendar.source.title + " · " + calendar.title, isOn: Binding(
                            get: { agenda.selected.contains(calendar.calendarIdentifier) },
                            set: { agenda.select(calendar, enabled: $0, day: day) }))
                    }
                }.padding(.top, 6)
            }
        } else {
            Button("Подключить календари Mac") { Task { await agenda.connect(on: day) } }
                .buttonStyle(ActionKey(primary: true))
        }
        if let error = agenda.problem { Text(error).foregroundStyle(.orange) }
    }

    private func appointment(_ item: Appointment) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(item.time.formatted(date: .omitted, time: .shortened) + " · " + item.calendar)
                .foregroundStyle(.secondary).font(.caption.monospacedDigit())
            Text(item.title).font(.headline)
            HStack {
                if let page = model.meetings.first(where: { $0.recordedOccurrence == item.id }) {
                    Button("Открыть запись") { open(page) }
                } else {
                    Button("К звонку") { preparing = item }.buttonStyle(ActionKey(primary: true))
                }
                if let url = item.link { Link(url.host ?? "Ссылка", destination: url).lineLimit(1) }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
            .padding(12).background(Paper.ink.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
    }

    private func open(_ page: Meeting) {
        model.showMeeting(page.id)
    }
}
