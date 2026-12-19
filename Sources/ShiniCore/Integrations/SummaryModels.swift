import Foundation

package enum SummaryModels {
    package static let standard = "gpt-6-luna"
    package static let presets = [standard, "gpt-5.4-mini", "gpt-5.4", "gpt-6.1-terra"]

    package static func title(_ id: String) -> String {
        switch id {
        case "gpt-5.4-mini": return "GPT-5.4 mini"
        case "gpt-5.4": return "GPT-5.4"
        case standard: return "GPT-6 Luna · High"
        case "gpt-6.1-terra": return "GPT-6.1 Terra"
        default: return id
        }
    }

    /// The models endpoint does not advertise endpoint capabilities. Offer
    /// general chat families only. Custom IDs remain editable in Settings.
    package static func choices(catalog: [String]?) -> [String] {
        guard let catalog else { return presets }
        let ids = Set(catalog)
        let pattern = #"^gpt-(?:4o|4\.1|[5-9](?:\.[0-9]+)?)(?:-(?:mini|nano|luna|terra|sol|astra))?(?:-[0-9]{4}-[0-9]{2}-[0-9]{2})?$"#
        let other = ids.subtracting(presets).filter {
            $0.range(of: pattern, options: .regularExpression) != nil
        }
        return presets.filter(ids.contains) + other.sorted()
    }
}

extension Engine {
    package func analysisRequest(prompt: String, source: String, json: Bool, stream: Bool = false) throws -> Data {
        var body: [String: Any] = [
            "model": model, "stream": stream,
            "messages": [["role": "system", "content": prompt], ["role": "user", "content": source]]
        ]
        if route == .openAI {
            body["store"] = false
            if stream { body["stream_options"] = ["include_usage": true] }
            if model == "gpt-6-luna" { body["reasoning_effort"] = (lunaEffort ?? .high).rawValue }
            if json {
                if SummaryModels.presets.contains(model) {
                    let fields: [String:Any] = [
                        "kind": ["type":"string","enum":["task","agreement"]],
                        "line": ["type":"integer"], "topic": ["type":"string"],
                        "action": ["type":"string"], "owner": ["type":"string"], "due": ["type":"string"]
                    ]
                    let item: [String:Any] = ["type":"object", "properties":fields,
                        "required":["kind","line","topic","action","owner","due"], "additionalProperties":false]
                    let topic: [String:Any] = ["type":"object", "additionalProperties":false,
                        "properties":["title":["type":"string"],"detail":["type":"string"]], "required":["title","detail"]]
                    let schema: [String:Any] = [
                        "type":"object", "additionalProperties":false, "required":["overview","topics","questions","decisions"],
                        "properties":["overview":["type":"string"],
                                      "topics":["type":"array","items":topic],
                                      "questions":["type":"array","items":["type":"string"]],
                                      "decisions":["type":"array","items":item]]
                    ]
                    let format: [String:Any] = ["name":"meeting_minutes", "strict":true, "schema":schema]
                    body["response_format"] = ["type":"json_schema","json_schema":format]
                } else { body["response_format"] = ["type":"json_object"] }
            }
        }
        return try JSONSerialization.data(withJSONObject: body)
    }
}

extension Preferences {
    package mutating func upgradeAnalysis() -> Bool {
        guard lunaDefaultApplied != true else { return false }
        if ["gpt-5.4-mini", "gpt-5-mini", "gpt-5-nano", ""].contains(summary.cloudModel) {
            summary.cloudModel = SummaryModels.standard
        }
        lunaDefaultApplied = true
        return true
    }

    package func forSummary(override: String?) -> Preferences {
        var copy = self
        if let override, summary.route == .openAI, !override.clean.isEmpty {
            copy.summary.cloudModel = override.clean
        }
        return copy
    }
}
