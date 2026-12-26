import EventKit
import Foundation
import ShiniCore
import CryptoKit

extension Meeting {
    var recordedOccurrence: String? {
        phase == .interrupted && !hasAudio ? nil : occurrence
    }
}

struct Appointment: Identifiable {
    let id: String
    let time: Date
    let title: String
    let calendar: String
    let link: URL?
    var end: Date = .distantPast
    var invited: Int = 0

    var service: String {
        guard let host = link?.host?.lowercased() else { return "Встреча" }
        if host == "meet.google.com" { return "Google Meet" }
        if ["telemost.yandex.ru", "telemost.yandex.com", "telemost.360.yandex.ru"].contains(host) { return "Телемост" }
        if host == "zoom.us" || host.hasSuffix(".zoom.us") { return "Zoom" }
        return host
    }

    var clock: String {
        time.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute()) + " – " +
        end.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute())
    }

    // Only the native sheet handles call URLs and opens them after a click.
    var display: Fields {
        ["id": id, "title": title, "from": time.timeIntervalSince1970 * 1000,
         "to": end.timeIntervalSince1970 * 1000, "invited": invited, "service": service,
         "calendar": calendar]
    }
}

@MainActor
final class Agenda: ObservableObject {
    private(set) var version = UUID()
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

    func refresh(_ day: Date, onlySelected: Bool = false) {
        let keys = Set(UserDefaults.standard.stringArray(forKey: selectionKey) ?? [])
        if onlySelected && keys.isEmpty && selected.isEmpty && items.isEmpty && calendars.isEmpty { return }
        version = UUID()
        selected = keys
        problem = nil
        items = []
        connected = EKEventStore.authorizationStatus(for: .event) == .fullAccess
        guard connected, !selected.isEmpty || !onlySelected else { calendars = []; return }
        calendars = store.calendars(for: .event)
        let sources = calendars.filter { selected.contains($0.calendarIdentifier) }
        guard !sources.isEmpty, let interval = Calendar.current.dateInterval(of: .day, for: day) else { return }
        let query = store.predicateForEvents(withStart: interval.start, end: interval.end, calendars: sources)
        var seen = Set<String>()
        items = store.events(matching: query).compactMap { event -> Appointment? in
            guard !event.isAllDay, event.status != .canceled, let start = event.startDate,
                  let calendar = event.calendar,
                  event.attendees?.contains(where: { $0.isCurrentUser && $0.participantStatus == .declined }) != true else { return nil }
            let key = [calendar.calendarIdentifier, event.calendarItemIdentifier,
                       String(start.timeIntervalSince1970)].joined(separator: "|")
            let id = Data(SHA256.hash(data: Data(key.utf8))).base64EncodedString()
            guard seen.insert(id).inserted else { return nil }
            let link = Self.link(for: event)
            return Appointment(id: id, time: start, title: event.title ?? "Встреча",
                               calendar: calendar.title, link: link, end: event.endDate ?? start,
                               invited: event.attendees?.filter { $0.participantStatus != .declined }.count ?? 0)
        }.sorted { $0.time < $1.time }
    }

    private static func link(for event: EKEvent) -> URL? {
        var urls = [URL]()
        if let url = event.url { urls.append(url) }
        urls += links(event.location)
        return preferredLink(urls, notes: event.notes)
    }

    static func preferredLink(_ urls: [URL], notes: String?) -> URL? {
        func allowed(_ url: URL) -> Bool {
            url.scheme?.lowercased() == "https" && url.host != nil && url.user == nil && url.password == nil
        }
        let explicit = urls.filter(allowed)
        let candidates = explicit + links(notes).filter(allowed)
        return candidates.first { url in
            guard let host = url.host?.lowercased() else { return false }
            return ["meet.google.com", "telemost.yandex.ru", "telemost.yandex.com", "telemost.360.yandex.ru",
                    "zoom.us", "teams.microsoft.com", "teams.live.com"].contains(host) || host.hasSuffix(".zoom.us")
        } ?? explicit.first
    }

    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
    private static func links(_ text: String?) -> [URL] {
        guard let text, let detector else { return [] }
        return detector.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap(\.url)
    }
}
