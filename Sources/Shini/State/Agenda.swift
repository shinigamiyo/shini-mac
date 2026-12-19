import EventKit
import Foundation
import ShiniCore
import CryptoKit

struct Appointment: Identifiable {
    let id: String
    let time: Date
    let title: String
    let calendar: String
    let link: URL?
}

@MainActor
final class Agenda: ObservableObject {
    private let store = EKEventStore()
    private let selectionKey = "calendarSelection"
    @Published private(set) var calendars = [EKCalendar]()
    @Published private(set) var items = [Appointment]()
    @Published private(set) var selected: Set<String>
    @Published private(set) var problem: String?
    @Published private(set) var connected = false

    init() {
        selected = Set(UserDefaults.standard.stringArray(forKey: selectionKey) ?? [])
    }

    func connect(on day: Date) async {
        do {
            guard try await store.requestFullAccessToEvents() else {
                refresh(day)
                problem = "Разрешите доступ в настройках конфиденциальности macOS."
                return
            }
            refresh(day)
        } catch { problem = error.localizedDescription }
    }

    func select(_ calendar: EKCalendar, enabled: Bool, day: Date) {
        if enabled { selected.insert(calendar.calendarIdentifier) }
        else { selected.remove(calendar.calendarIdentifier) }
        UserDefaults.standard.set(Array(selected), forKey: selectionKey)
        refresh(day)
    }

    func refresh(_ day: Date) {
        problem = nil
        items = []
        connected = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        guard connected else { calendars = []; return }
        calendars = store.calendars(for: .event)
        let sources = calendars.filter { selected.contains($0.calendarIdentifier) }
        guard !sources.isEmpty, let interval = Calendar.current.dateInterval(of: .day, for: day) else { return }
        let query = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: sources)
        var seen = Set<String>()
        items = store.events(matching: query).compactMap { event -> Appointment? in
            guard !event.isAllDay, event.status != .canceled, let start = event.startDate,
                  let calendar = event.calendar else { return nil }
            let key = [calendar.calendarIdentifier, event.calendarItemIdentifier,
                       String(start.timeIntervalSince1970)].joined(separator: "|")
            let id = Data(SHA256.hash(data: Data(key.utf8))).base64EncodedString()
            guard seen.insert(id).inserted else { return nil }
            let link = [event.url, event.location.flatMap { URL(string: $0) }].compactMap { $0 }
                .first { $0.scheme?.lowercased() == "https" && $0.host != nil && $0.user == nil }
            return Appointment(id: id, time: start, title: event.title ?? "Встреча",
                               calendar: calendar.title, link: link)
        }.sorted { $0.time < $1.time }
    }
}
