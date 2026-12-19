import Foundation

package struct Spend: Codable {
    package let day: Date
    package let model: String
    package var seconds = 0.0
    package var tokens = 0
    package var count = 0
    package var cost = 0.0
    package var unknown = 0

    package static func estimate(_ model: String, input: Int, cached: Int, write: Int, output: Int) -> Double? {
        let rates: (Double, Double, Double, Double)
        switch model {
        case "gpt-6-luna": rates = (0.10, 0.01, 0.125, 0.50)
        case "gpt-6.1-terra": rates = (1, 0.05, 1.25, 5)
        case "gpt-5.4-mini": rates = (0.75, 0.075, 0.75, 4.5)
        case "gpt-5.4": rates = (2.5, 0.25, 2.5, 15)
        default: return nil
        }
        guard min(input, cached, write, output) >= 0, cached + write <= input else { return nil }
        let fresh = Double(input - cached - write) * rates.0
        return (fresh + Double(cached) * rates.1 + Double(write) * rates.2 + Double(output) * rates.3) / 1e6
    }

    package static func speech(_ meetings: [Meeting]) -> [Spend] {
        var result: [Spend] = []
        for m in meetings {
            var entries = [String: Spend]()
            for clip in m.clips {
                guard let name = clip.engine, name.hasPrefix("OpenAI · ") else { continue }
                let model = String(name.dropFirst("OpenAI · ".count))
                var entry = entries[model] ?? Spend(day: Calendar.current.startOfDay(for: m.date), model: model)
                entry.count += 1
                entry.seconds += clip.seconds
                switch model {
                case "gpt-transcribe": entry.cost += clip.seconds / 60 * 0.0045
                case "whisper-1": entry.cost += clip.seconds / 60 * 0.006
                default: entry.unknown += 1
                }
                entries[model] = entry
            }
            result += entries.values
        }
        return result
    }
}

/// Daily totals only. Never persist prompts, chat responses, meeting IDs or credentials.
package actor UsageHistory {
    package static let shared = UsageHistory()
    private let key = "usage.text.v1"
    package func history() -> [Spend] {
        guard let data = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([Spend].self, from: data)) ?? []
    }
    package func record(_ model: String, response: Data) {
        let json = (try? JSONSerialization.jsonObject(with: response)) as? [String: Any]
        let usage = json?["usage"] as? [String: Any]
        let details = usage?["prompt_tokens_details"] as? [String: Any]
        let date = Calendar.current.startOfDay(for: Date())
        var values = history()
        let index = values.firstIndex { $0.day == date && $0.model == model }
        var entry = index.map { values.remove(at: $0) } ?? Spend(day: date, model: model)
        entry.count += 1
        if let input = usage?["prompt_tokens"] as? Int, let output = usage?["completion_tokens"] as? Int {
            entry.tokens += input + output
            if let price = Spend.estimate(model, input: input, cached: details?["cached_tokens"] as? Int ?? 0,
                                          write: details?["cache_write_tokens"] as? Int ?? 0, output: output) {
                entry.cost += price
            } else { entry.unknown += 1 }
        } else { entry.unknown += 1 }
        values.append(entry)
        if let data = try? JSONEncoder().encode(Array(values.suffix(2048))) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
