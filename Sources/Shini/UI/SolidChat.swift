import SwiftUI
import WebKit
import Combine
import ShiniCore

/// A local presentation surface. Only the current conversation and resolved excerpts
/// cross the boundary. Engine credentials, file URLs and networking stay in Swift.
struct SolidChat: NSViewRepresentable {
    let scope: String
    let state: [String: Any]
    let historyVersion: UUID
    let history: () -> [[String: Any]]
    let action: (String, String) -> Void
    let fallback: () -> Void
    var desk: WorkspaceDocument? = nil

    func makeCoordinator() -> Bridge { Bridge() }

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.userContentController.add(context.coordinator, name: "chat")
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.setValue(false, forKey: "drawsBackground")
        #if SWIFT_PACKAGE
        let bundle = Bundle.module
        #else
        let bundle = Bundle.main
        #endif
        guard let url = bundle.url(forResource: "chat", withExtension: "js", subdirectory: "Web"),
              let js = try? String(contentsOf: url, encoding: .utf8) else {
            DispatchQueue.main.async { fallback() }
            return view
        }
        let nonce = UUID().uuidString
        view.loadHTMLString("""
            <!doctype html><html lang="ru"><head><meta charset="utf-8">
            <meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'nonce-\(nonce)'; style-src 'unsafe-inline'; font-src data:; base-uri 'none'; form-action 'none'">
            </head><body><script nonce="\(nonce)">\(js)</script></body></html>
            """, baseURL: nil)
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        context.coordinator.host = self
        context.coordinator.refresh(view)
    }

    static func dismantleNSView(_ view: WKWebView, coordinator: Bridge) {
        view.configuration.userContentController.removeScriptMessageHandler(forName: "chat")
        coordinator.host = nil
    }

    @MainActor final class Bridge: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        var host: SolidChat?
        private var ready = false
        private var sent: UUID?
        private var version: String?
        private var clock: AnyCancellable?

        private func track(_ player: Playback, in view: WKWebView) {
            clock = Publishers.CombineLatest3(player.$position, player.$playing, player.$error)
                .throttle(for: .milliseconds(150), scheduler: RunLoop.main, latest: true)
                .sink { [weak view] time, active, error in
                    view?.callAsyncJavaScript("window.playback?.(time,active,error)", arguments: [
                        "time": time, "active": active, "error": error ?? ""
                    ], in: nil, in: .page, completionHandler: nil)
                }
        }

        func refresh(_ view: WKWebView) {
            guard ready, let host else { return }
            var packet = host.state
            packet["scope"] = host.scope
            if let desk = host.desk, version != desk.version {
                packet["workspace"] = desk.snapshot
                version = desk.version
            }
            if let player = host.desk?.model.playback, clock == nil { track(player, in: view) }
            if sent != host.historyVersion {
                packet["history"] = host.history()
                sent = host.historyVersion
            }
            view.callAsyncJavaScript("window.present(packet)", arguments: ["packet": packet],
                                     in: nil, in: .page) { [weak self] result in
                if case .failure = result { self?.host?.fallback() }
            }
        }

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let view = message.webView, let host,
                  let body = message.body as? [String: Any], let name = body["action"] as? String else { return }
            if name == "ready" { ready = true; refresh(view); return }
            guard ready, body["scope"] as? String == host.scope, let value = body["value"] as? String else { return }
            if name == "usage", let model = host.desk?.model {
                Task { @MainActor [weak view] in
                    let entries = await UsageHistory.shared.history() + Spend.speech(model.meetings)
                    let calendar = Calendar.current
                    let today = calendar.startOfDay(for: Date())
                    let rows = entries.compactMap { e -> Fields? in
                        guard let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: e.day), to: today).day,
                              (0..<30).contains(days) else { return nil }
                        return ["days": days, "model": e.model, "cost": e.cost, "unknown": e.unknown, "count": e.count]
                    }
                    view?.callAsyncJavaScript("window.usage?.(rows)", arguments: ["rows": rows],
                                              in: nil, in: .page, completionHandler: nil)
                }
                return
            }
            host.action(name, value)
        }

        func webView(_ view: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            decisionHandler(!ready && action.request.url?.absoluteString == "about:blank" ? .allow : .cancel)
        }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if !ready { host?.fallback() }
        }
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { host?.fallback() }
    }
}

extension AnswerBody {
    var webRuns: [[String: String]] {
        let text = document
        var rows = [[String: String]]()
        text.enumerateAttributes(in: NSRange(location: 0, length: text.length)) { attributes, range, _ in
            var styles = [String]()
            if let font = attributes[.font] as? NSFont {
                let traits = font.fontDescriptor.symbolicTraits
                if font.pointSize >= 17 { styles.append("heading") }
                else if font.pointSize == 14 { styles.append("marker") }
                else if font.isFixedPitch { styles.append("code") }
                else if NSFontManager.shared.weight(of: font) > 5 { styles.append("strong") }
                if traits.contains(.italic) { styles.append("italic") }
            }
            rows.append(["text": (text.string as NSString).substring(with: range), "style": styles.joined(separator: " ")])
        }
        return rows
    }
}
