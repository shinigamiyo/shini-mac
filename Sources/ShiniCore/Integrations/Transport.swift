import Foundation

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

enum Transport {
    static func post(_ url: URL, body: Data, type: String = "application/json",
                     token: String? = nil, key: String? = nil) async throws -> Data {
        try await perform(postRequest(url, body: body, type: type, token: token, key: key))
    }

    static func postRequest(_ url: URL, body: Data, type: String, token: String?, key: String?) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: 300)
        request.httpMethod = "POST"
        request.setValue(type, forHTTPHeaderField: "Content-Type")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let key { request.setValue(key, forHTTPHeaderField: "Idempotency-Key") }
        request.httpBody = body
        return request
    }

    static func catalog(_ url: URL, token: String?) async throws -> [String] {
        struct Catalog: Decodable {
            struct Entry: Decodable { let id: String }
            let data: [Entry]
        }
        var request = URLRequest(url: url, timeoutInterval: 12)
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        let bytes = try await perform(request)
        guard let catalog = try? JSONDecoder().decode(Catalog.self, from: bytes) else {
            throw Problem("Сервер не вернул список моделей. Имя можно ввести вручную.")
        }
        let names = catalog.data.map { $0.id.clean }.filter {
            !$0.isEmpty && $0.count <= 160 && !$0.contains(where: { $0.isNewline })
        }
        return Set(names).sorted()
    }

    static func session(for request: URLRequest) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        if request.url?.host == "127.0.0.1" { config.connectionProxyDictionary = [:] }
        return URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
    }

    private static func perform(_ request: URLRequest) async throws -> Data {
        let session = session(for: request)
        defer { session.invalidateAndCancel() }
        try Task.checkCancellation()
        let (data, response) = try await session.data(for: request)
        try validate(response)
        return data
    }

    static func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw Problem("Сервер не ответил по HTTP.") }
        guard (200...299).contains(http.statusCode) else {
            switch http.statusCode {
            case 401, 403: throw Problem("Сервис не принял ключ или доступ к модели закрыт.")
            case 429: throw Problem("Лимит запросов или баланса исчерпан. Повторите вручную позже.")
            default: throw Problem("Сервис ответил HTTP \(http.statusCode). Проверьте адрес и модель.")
            }
        }
    }
}

package enum Route: String, Codable, CaseIterable {
    #if SHINI_LITE
    package static var allCases: [Route] { [.local, .openAI] }
    package static let preferred = Route.local
    #else
    package static let preferred = Route.device
    #endif
    case device = "Встроенная"
    case local = "На Mac"
    case openAI = "OpenAI"
}

package struct Engine: Codable {
    package var route: Route
    package var port: Int
    package var localModel: String
    package var cloudModel: String
    package var offline: SpeechModel? = nil
    package var lunaEffort: ChatEffort? = nil
    package var textModel: TextModel? = nil
    package var model: String {
        switch route {
        case .device: return textModel?.title ?? offline?.title ?? "На устройстве"
        case .local: return localModel.clean
        case .openAI: return cloudModel.clean
        }
    }
    package var caption: String {
        switch route {
        case .device: return "На этом Mac · " + (textModel?.title ?? offline?.title ?? "встроенная модель")
        case .local: return model.isEmpty ? "Выбрать модель" : "Свой сервер · " + model
        case .openAI: return "OpenAI · " + (model == SummaryModels.standard ? "GPT-6 Luna · " + (lunaEffort ?? .high).title : SummaryModels.title(model))
        }
    }

    /// Never reuse cloud credentials for a localhost catalog or follow redirects.
    package func catalog(newKey: String) async throws -> [String] {
        switch route {
        case .device: throw Problem("Встроенной модели не нужно подключение.")
        case .local:
            guard (1...65535).contains(port),
                  let url = URL(string: "http://127.0.0.1:\(port)/v1/models") else {
                throw Problem("Введите порт от 1 до 65535.")
            }
            return try await Transport.catalog(url, token: nil)
        case .openAI:
            var token = newKey.clean
            if token.isEmpty { token = try Keychain.get(Keychain.openAI) ?? "" }
            guard !token.isEmpty, !token.contains(where: { $0.isWhitespace }) else {
                throw Problem("Укажите ключ API OpenAI без пробелов.")
            }
            return try await Transport.catalog(URL(string: "https://api.openai.com/v1/models")!, token: token)
        }
    }

    func request(_ path: String, data: Data, type: String = "application/json") async throws -> Data {
        let (url, token) = try destination(path)
        let result = try await Transport.post(url, body: data, type: type, token: token)
        if route == .openAI && path == "chat/completions" { await UsageHistory.shared.record(model, response: result) }
        return result
    }

    func destination(_ path: String) throws -> (URL, String?) {
        guard !model.isEmpty, !model.contains("\r"), !model.contains("\n") else {
            throw Problem("Укажите имя модели.")
        }
        switch route {
        case .device: throw Problem("Встроенная модель не использует сетевой маршрут.")
        case .local:
            guard (1...65535).contains(port),
                  let url = URL(string: "http://127.0.0.1:\(port)/v1/\(path)") else {
                throw Problem("Укажите локальный порт от 1 до 65535.")
            }
            return (url, nil)
        case .openAI:
            guard let token = try Keychain.get(Keychain.openAI), !token.isEmpty else {
                throw Problem("Добавьте ключ OpenAI в настройках Shini.")
            }
            guard let url = URL(string: "https://api.openai.com/v1/" + path) else {
                throw Problem("Некорректный адрес OpenAI.")
            }
            return (url, token)
        }
    }
}

package struct Preferences: Codable {
    package var speech = Engine(route: .preferred, port: 8000, localModel: Route.preferred == .local ? "" : "whisper-1", cloudModel: "gpt-transcribe")
    package var summary = Engine(route: .preferred, port: 11434, localModel: "", cloudModel: SummaryModels.standard)
    package var terms: [Term]?
    package var lunaDefaultApplied: Bool?
    package var summaryStyle: String?
    package var chat: Engine?
    package var hiddenChatModels: Set<String>?
    package var chatOrder: [String]?
    package var customChatIDs: [String]?
    package var chatCatalog: [String]?
    package var language = "ru"
    package var localSegments = true
    package var island = true
    package var overlay: OverlayPreferences?
    package var sidePanel: Bool?
    package var suggestCalls: Bool?
    package var chromeLinks: Bool?
    package var haptics = true
    package var receiver = ""
    package var recipient = ""
    package init() {}
}
