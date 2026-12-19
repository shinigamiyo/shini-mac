import AppKit
import Combine
import ShiniCore

struct CallHint: Equatable {
    let pid: pid_t
    let name: String
    var service: String?
    let browser: Bool
    var windowID: Int? = nil

    static func browser(_ name: String, _ bundle: String?) -> Bool {
        let value = name.lowercased()
        return ["chrome", "safari", "firefox", "browser", "opera", "brave", "microsoft edge",
                "vivaldi", "yandex", "яндекс браузер", "браузер", "chromium"].contains { value.contains($0) }
            || ["arc","zen"].contains(value)
            || ["company.thebrowser.Browser", "com.yandex.desktop.yandex-browser"].contains(bundle ?? "")
    }

    static func service(_ title: String) -> String? {
        let text = title.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        if ["google search", "поиск в google", "яндекс поиск", "youtube", "яндекс справка"].contains(where: text.contains) {
            return nil
        }
        let words = " " + text + " "
        if ["телемост", "telemost yandex", "yandex telemost"].contains(where: { words.contains(" " + $0 + " ") }) {
            return "Телемост"
        }
        if ["vk звонки", "vk звонок", "звонки вконтакте", "звонок вконтакте", "вконтакте звонки",
            "вк звонки", "вк звонок", "звонки вк", "звонки vk", "звонок vk", "vk calls", "calls vk com", "vk com call",
            "vk ru call", "calls vk ru", "видеозвонок вконтакте", "видеозвонок vk", "vk видеозвонок", "звонок в контакте"].contains(where: { words.contains(" " + $0 + " ") }) {
            return "VK Звонки"
        }
        let tokens = Set(text.split(separator: " "))
        if !tokens.isDisjoint(with: ["vk","вк","вконтакте","vkme","vkcalls"]),
           !tokens.isDisjoint(with: ["звонки","звонок","звонке","звонка","видеозвонки","видеозвонок","видеоконференция","call","calls","vkcalls"]) {
            return "VK Звонки"
        }
        if text.contains("google meet") || text.hasPrefix("meet ") { return "Google Meet" }
        return nil
    }

    var chromeCandidate: Bool {
        browser && service == nil && NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == ChromeMeeting.bundleID
    }

    @MainActor func resolvingLink() async -> CallHint? {
        let id = pid
        let detected = await Task.detached(priority: .utility) { ChromeMeeting.activeService(pid: id) }.value
        guard !Task.isCancelled, Self.current() == self else { return nil }
        var result = self
        result.service = detected
        return result
    }

    @MainActor static func current() -> CallHint? {
        guard let app = NSWorkspace.shared.frontmostApplication, let name = app.localizedName,
              !app.isTerminated, app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        let pid = app.processIdentifier
        let browser = Self.browser(name, app.bundleIdentifier)
        var windowID: Int?
        var service = Self.service(name)
        guard browser || service != nil || ["zoom.us","Microsoft Teams","FaceTime","Telegram","Discord"].contains(name) else { return nil }
        // Never request Screen Recording access to offer a shortcut. Do not retain titles.
        if browser && CGPreflightScreenCaptureAccess(),
           let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements], kCGNullWindowID) as? [[String:Any]],
           let window = list.first(where: { ($0[kCGWindowOwnerPID as String] as? Int32) == pid && ($0[kCGWindowLayer as String] as? Int) == 0
               && !(($0[kCGWindowName as String] as? String) ?? "").isEmpty }),
           let title = window[kCGWindowName as String] as? String {
            windowID = window[kCGWindowNumber as String] as? Int
            service = Self.service(title)
        }
        return CallHint(pid: pid, name: name, service: service, browser: browser, windowID: windowID)
    }
}

/// Retain only the app/window identity and the matched service. Ignore brief
/// focus changes and prevent a second prompt immediately after a recording.
struct CallOffer {
    private var last: CallHint?
    private var seenAt = 0.0

    mutating func shouldShow(_ next: CallHint?, now: Double, suppress: Bool) -> Bool {
        guard let next, next.service != nil else { return false }
        let fresh = next != last || now - seenAt > 30
        last = next
        seenAt = now
        return fresh && !suppress
    }
}

extension Workspace {
    func recordHint(_ hint: CallHint) {
        guard !busy, sheet == nil else { return }
        Task {
            var active = CallHint.current()
            if let candidate = active, candidate.chromeCandidate, prefs.chromeLinks == true {
                active = await candidate.resolvingLink()
            }
            guard !busy, sheet == nil, !hiddenOverlays else { return }
            guard active == hint else {
                requestStart()
                return
            }
            begin(title: hint.service.map { $0 + " · " + Date().formatted(date: .numeric, time: .shortened) } ?? "",
                  project: "", pid: hint.pid, source: hint.service.map { $0 + " · " + hint.name } ?? hint.name)
        }
    }
}
