import SwiftUI
import ShiniCore

@MainActor
final class ChatState: ObservableObject {
    enum Scope: Hashable { case single(UUID), project(String) }
    @Published var selectedProject: String?
    @Published var drafts = [Scope:String]()
    @Published var running: Scope?
    @Published private(set) var preview = ""
    @Published var errors = [Scope:String]()
    @Published var revision = 0
    private var task: Task<Void,Never>?

    func cancel() { task?.cancel() }

    func send(_ scope: Scope, meeting: Meeting, engine: Engine, model: Workspace) {
        guard running == nil, !model.busy, !engine.model.isEmpty else { return }
        let input = drafts[scope] ?? ""
        let project = scope == .project(meeting.project)
        let archive = model.meetings
        let library = model.library
        running = scope
        errors[scope] = nil
        task = Task {
            defer { preview = ""; running = nil; task = nil }
            do {
                let conversation = try await Task.detached(priority: .userInitiated) {
                    let past = try library.dialogue(meeting, project: project, archive: archive)
                    return try Conversation(input, meeting: meeting, projectMode: project, archive: archive,
                                            history: past, local: engine.route != .openAI)
                }.value
                try Task.checkCancellation()
                let result = try await conversation.answer(using: engine) { [weak self] text in
                    guard !Task.isCancelled, self?.running == scope else { return }
                    self?.preview = text
                }
                try Task.checkCancellation()
                guard model.meetings.contains(where: { $0.id == meeting.id && (!project || $0.project == meeting.project) }),
                      result.sources.isSubset(of: Set(model.meetings.filter { !project || $0.project == meeting.project }.map(\.id)))
                else { throw Problem("Состав проекта изменился. Откройте встречу ещё раз.") }
                try library.append(result, in: meeting.id)
                drafts[scope] = nil
                revision += 1
            } catch {
                if !Task.isCancelled {
                    errors[scope] = (error as? URLError)?.code == .cannotConnectToHost && engine.route == .local
                        ? "Сервер на Mac не отвечает. Запустите Ollama или LM Studio и проверьте порт в меню модели."
                        : error.localizedDescription
                }
            }
        }
    }
}
