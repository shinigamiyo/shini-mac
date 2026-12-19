import Foundation

package enum ChatEffort: String, Codable, CaseIterable {
    case none, low, medium, high, xhigh, max
    package var title: String {
        switch self {
        case .none: return "Без рассуждений"
        case .low: return "Низкий"
        case .medium: return "Средний"
        case .high: return "Высокий"
        case .xhigh: return "Очень высокий"
        case .max: return "Максимальный"
        }
    }
}

package struct ChatChoice: Identifiable {
    package let engine: Engine
    package let id: String
    package let title: String
    package let detail: String
    package var cloud: Bool { engine.route == .openAI }
    package init(_ engine: Engine) {
        self.engine = engine
        switch engine.route {
        case .device:
            id = "device:" + (engine.textModel?.id ?? "mlx")
            title = engine.textModel?.title ?? "Qwen3 4B · MLX"
            detail = "На этом Mac"
        case .openAI:
            id = "api:" + engine.model
            title = engine.model == SummaryModels.standard ? "GPT-6 Luna" : SummaryModels.title(engine.model)
            detail = engine.model
        case .local:
            id = "server:\(engine.port):" + engine.model
            title = engine.model
            detail = "Свой сервер · \(engine.port)"
        }
    }

    package func matches(_ text: String) -> Bool {
        let value = [title, detail, cloud ? "OpenAI" : "Mac"].joined(separator: " ")
        return text.clean.isEmpty || value.localizedCaseInsensitiveContains(text.clean)
    }
}

extension Preferences {
    package func chatChoices(catalog: [String]? = nil, embedded: Bool = TextModel.supported) -> [ChatChoice] {
        let current = chat ?? summary
        var rows = [ChatChoice]()
        if embedded {
            for item in TextModel.allCases {
                var e = current
                e.selectText(item)
                rows.append(ChatChoice(e))
            }
        }
        #if !SHINI_LITE
        if ModelPack.summary.available {
            var e = current
            e.route = .device
            e.textModel = nil
            rows.append(ChatChoice(e))
        }
        #endif
        for e in [current, summary] where !e.localModel.clean.isEmpty {
            var server = e
            server.route = .local
            rows.append(ChatChoice(server))
        }
        let names = catalog.map { SummaryModels.choices(catalog: $0) } ?? chatCatalog ?? SummaryModels.presets
        for name in names + (customChatIDs ?? []) + [current.cloudModel, summary.cloudModel] where !name.clean.isEmpty {
            var e = current
            e.route = .openAI
            e.cloudModel = name.clean
            rows.append(ChatChoice(e))
        }
        var seen = Set<String>()
        let unique = rows.filter { seen.insert($0.id).inserted }
        guard let chatOrder else { return unique }
        let byID = Dictionary(uniqueKeysWithValues: unique.map { ($0.id, $0) })
        var used = Set<String>()
        let ordered = chatOrder.filter { used.insert($0).inserted }.compactMap { byID[$0] }
        return ordered + unique.filter { !used.contains($0.id) }
    }

    package func visibleInChat(_ item: ChatChoice) -> Bool {
        hiddenChatModels?.contains(item.id) != true
    }

    package mutating func showInChat(_ item: ChatChoice, _ show: Bool) {
        if show { hiddenChatModels?.remove(item.id) }
        else { hiddenChatModels = (hiddenChatModels ?? []).union([item.id]) }
    }
}
