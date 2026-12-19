import Foundation

/// A saved file is evidence of preparation only. A network acknowledgment
/// is evidence that a receiver accepted this version, never that it acted on it.
package struct Update: Identifiable {
    package let current: Record
    package let previouslyShared: Record
    package let recipient: String
    package let channel: String
    package let held: Bool
    package var id: String { current.id.uuidString + "/" + recipient }
}

package extension Ledger {
    func pendingUpdates(in meetings: [Meeting]) -> [Update] {
        let index = Dictionary(grouping: records, by: \.id)
        let receipts = Dictionary(grouping: meetings.flatMap(\.receipts), by: \.decision)
        var pending: [Update] = []
        for latest in records where current(latest.decision) && latest.decision.replaces != nil {
            guard let page = meetings.first(where: { $0.id == latest.meeting }) else { continue }
            var seen = Set((receipts[latest.id] ?? []).map { $0.recipient.key })
            var visited: Set<UUID> = [latest.id]
            var next = latest.decision.replaces
            while let id = next, visited.insert(id).inserted, let older = index[id]?.first {
                for receipt in (receipts[id] ?? []).sorted(by: { $0.at > $1.at }) {
                    guard seen.insert(receipt.recipient.key).inserted else { continue }
                    pending.append(Update(current: latest, previouslyShared: older,
                                          recipient: receipt.recipient, channel: receipt.channel,
                                          held: blocked(latest.decision, in: page)))
                }
                next = older.decision.replaces
            }
        }
        return pending
    }
}
