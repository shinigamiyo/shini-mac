import AppKit
import Carbon
import SwiftUI
import ShiniCore

/// The optional integration reads only Chrome's front regular window, on demand.
/// Never pass a browser URL to the workspace, UI, logs or persistent storage.
enum ChromeMeeting {
    static let bundleID = "com.google.Chrome"

    static func service(link: String) -> String? {
        guard let url = URLComponents(string: link), url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(), url.user == nil, url.password == nil,
              url.port == nil || url.port == 443 else { return nil }
        let path = url.percentEncodedPath.lowercased().split(separator: "/")
        switch host {
        case "telemost.yandex.ru", "telemost.yandex.com", "telemost.ya.ru":
            return path.first == "j" && path.count > 1 ? "Телемост" : nil
        case "vk.me", "www.vk.me", "vk.com", "vk.ru", "www.vk.com", "www.vk.ru", "m.vk.com", "m.vk.ru":
            guard let first = path.first else { return nil }
            if ["call", "calls", "joincall", "videocall"].contains(first) { return "VK Звонки" }
            if ["im", "im2", "mail"].contains(first),
               (url.queryItems ?? []).contains(where: { ["call_id","join_call"].contains($0.name) && !($0.value ?? "").isEmpty }) { return "VK Звонки" }
            return nil
        case "calls.vk.me", "calls.vk.com", "calls.vk.ru", "call.vk.com", "call.vk.ru":
            return "VK Звонки"
        case "meet.google.com":
            return path.first?.range(of: #"^[a-z]{3}-[a-z]{4}-[a-z]{3}$"#, options: .regularExpression) == nil ? nil : "Google Meet"
        default: return nil
        }
    }

    private typealias Descriptor = NSAppleEventDescriptor
    private static func code(_ s: String) -> OSType {
        s.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    static func permitted(pid: pid_t, request: Bool) -> Bool {
        guard NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == bundleID else { return false }
        let target = Descriptor(processIdentifier: pid)
        return withExtendedLifetime(target) {
            AEDeterminePermissionToAutomateTarget(target.aeDesc, code("core"), code("getd"), request) == noErr
        }
    }

    // Chrome scripting.sdef: window 1 → active tab (acTa) → URL.
    private static func object(_ property: String?, in parent: Descriptor) -> Descriptor? {
        let record = Descriptor.record()
        record.setDescriptor(Descriptor(typeCode: code(property == nil ? "cwin" : "prop")), forKeyword: code("want"))
        record.setDescriptor(parent, forKeyword: code("from"))
        record.setDescriptor(Descriptor(enumCode: code(property == nil ? "indx" : "prop")), forKeyword: code("form"))
        let key = property.map { Descriptor(typeCode: code($0)) } ?? Descriptor(int32: 1)
        record.setDescriptor(key, forKeyword: code("seld"))
        return record.coerce(toDescriptorType: code("obj "))
    }

    private static func read(_ object: Descriptor, pid: pid_t) -> String? {
        let event = Descriptor(eventClass: code("core"), eventID: code("getd"),
            targetDescriptor: Descriptor(processIdentifier: pid), returnID: -1, transactionID: 0)
        event.setParam(object, forKeyword: code("----"))
        guard let reply = try? event.sendEvent(options: [.waitForReply, .neverInteract], timeout: 0.6),
              reply.paramDescriptor(forKeyword: code("errn"))?.int32Value ?? 0 == 0 else { return nil }
        return reply.paramDescriptor(forKeyword: code("----"))?.stringValue
    }

    static func activeService(pid: pid_t) -> String? {
        guard permitted(pid: pid, request: false),
              let window = object(nil, in: Descriptor.null()),
              let mode = object("mode", in: window), read(mode, pid: pid) == "normal",
              let tab = object("acTa", in: window), let address = object("URL ", in: tab),
              let link = read(address, pid: pid) else { return nil }
        return service(link: link)
    }
}

struct ChromeLinkSettings: View {
    @Binding var enabled: Bool?
    @State private var checking = false
    @State private var detail = ""
    @State private var denied = false
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Если в заголовке нет названия сервиса, Shini может проверить ссылку активной вкладки Chrome. Ссылки не сохраняются.")
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                if enabled == true {
                    Button("Отключить проверку ссылок") { enabled = false; detail = ""; denied = false }
                }
                Button(checking ? "Проверка…" : enabled == true ? "Проверить Chrome" : "Подключить Chrome") {
                    guard let pid = NSRunningApplication.runningApplications(withBundleIdentifier: ChromeMeeting.bundleID).first?.processIdentifier else {
                        detail = "Сначала откройте Google Chrome."
                        return
                    }
                    checking = true
                    Task {
                        let ok = await Task.detached { ChromeMeeting.permitted(pid: pid, request: true) }.value
                        denied = !ok
                        if ok { enabled = true }
                        if ok {
                            let service = await Task.detached { ChromeMeeting.activeService(pid: pid) }.value
                            detail = (service.map { "В активной вкладке найден сервис «" + $0 + "»." } ?? "Доступ есть. В активной обычной вкладке звонок не распознан.") + " Нажмите «Сохранить»."
                        } else { detail = "Разрешите Shini управлять Chrome в разделе «Автоматизация»." }
                        checking = false
                    }
                }
                if denied {
                    Button("Настройки") { PermissionStatus.shared.open("Automation") }
                }
            }.disabled(checking)
            if !detail.isEmpty { Text(detail).font(.callout).foregroundStyle(Paper.muted) }
        }
    }
}
