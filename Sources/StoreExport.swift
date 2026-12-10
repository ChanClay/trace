import Foundation

extension AppStore {
    func exportData() -> Data? {
        let payload = Payload(todos: todos, projects: projects, settings: settings, notes: notes)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try? encoder.encode(payload)
    }

    func importData(_ data: Data) -> Bool {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let payload = try? decoder.decode(Payload.self, from: data) else { return false }
        todos = payload.todos
        projects = payload.projects.isEmpty ? orderedProjects() : payload.projects
        settings = payload.settings
        notes = payload.notes
        activeNoteID = notes.first?.id
        save()
        return true
    }
}
