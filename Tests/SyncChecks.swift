import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private actor SimulatedRepository {
    var document: SyncDocument?
    var revision = 0
    var concurrentWrite: SyncDocument?
    var uploads = 0
    var visible = false

    func arrangeConcurrentWrite(_ document: SyncDocument) { concurrentWrite = document }
    func makePublic() { visible = true }

    func respond(to request: URLRequest) throws -> (Data, Int) {
        precondition(request.url?.host == "api.github.com")
        precondition(request.value(forHTTPHeaderField: "Authorization") == "Bearer fixture")
        if request.url?.path == "/repos/example/data" {
            return (try JSONSerialization.data(withJSONObject: [
                "private": !visible, "visibility": visible ? "public" : "private", "default_branch": "main"
            ]), 200)
        }

        precondition(request.url?.path == "/repos/example/data/contents/apple-todo-sync.json")
        if request.httpMethod == "GET" {
            precondition(request.url?.query == "ref=main")
            guard let document else { return (Data(), 404) }
            let base64 = try JSONEncoder().encode(document).base64EncodedString()
            return (try JSONSerialization.data(withJSONObject: [
                "sha": String(revision), "content": base64, "encoding": "base64"
            ]), 200)
        }

        uploads += 1
        precondition(request.httpMethod == "PUT")
        guard let requestBody = request.httpBody,
              let body = try JSONSerialization.jsonObject(with: requestBody) as? [String: Any],
              let encoded = body["content"] as? String, let bytes = Data(base64Encoded: encoded) else {
            preconditionFailure("Malformed sync request")
        }
        precondition(body["branch"] as? String == "main")
        precondition(!String(decoding: requestBody, as: UTF8.self).contains("fixture"))
        if let concurrentWrite {
            self.concurrentWrite = nil
            document = concurrentWrite
            revision += 1
            return (Data(), 409)
        }
        precondition(body["sha"] as? String == (document == nil ? nil : String(revision)))
        document = try JSONDecoder().decode(SyncDocument.self, from: bytes)
        revision += 1
        return (Data(), revision == 1 ? 201 : 200)
    }
}

@MainActor
private final class Device {
    var snapshot = Snapshot()
    var replica = SyncReplica()

    func sync(_ client: GitHubContents) async throws {
        replica.capture(&snapshot)
        try await client.synchronize {
            replica.document.merge($0)
            replica.document.materialize(into: &snapshot)
            return replica.document
        }
    }
}

@main
enum SyncChecks {
    @MainActor
    static func main() async throws {
        let a = Device()
        let b = Device()
        let repository = SimulatedRepository()
        let destination = try GitHubDestination(repository: "example/data", token: "fixture")
        let client = GitHubContents(destination: destination) { try await repository.respond(to: $0) }
        let study = Todo(title: "阅读")
        let exercise = Todo(title: "跑步", repeatDaily: true)
        a.snapshot.tasks = [study]
        a.snapshot.preferences.dayGoal = 45
        try await a.sync(client)
        try await b.sync(client)
        precondition(b.snapshot.tasks == [study])
        precondition(b.snapshot.preferences.dayGoal == 45)

        a.snapshot.tasks.removeAll { $0.id == study.id }
        b.snapshot.tasks.append(exercise)
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        b.snapshot.completions.append(DayCompletion(taskID: exercise.id, date: start))
        b.snapshot.history.append(FocusRecord(id: UUID(), taskID: exercise.id, title: exercise.title,
                                            spans: [Span(start: start, end: start.addingTimeInterval(90))]))
        b.snapshot.current = Session(taskID: exercise.id, title: exercise.title, mode: .countdown, focusSeconds: 120,
                                     shortBreak: 60, longBreak: 60, rounds: 1, runningSince: start)
        b.replica.capture(&b.snapshot)
        await repository.arrangeConcurrentWrite(b.replica.document)
        try await a.sync(client)
        precondition(a.snapshot.tasks == [exercise])
        precondition(a.snapshot.completions.first?.syncID != nil)
        precondition(a.snapshot.history.first?.seconds == 90 && a.snapshot.current == nil)
        try await b.sync(client)
        precondition(b.snapshot.tasks == [exercise] && b.snapshot.current != nil)
        precondition(b.snapshot.history.count == 1)
        let count = await repository.uploads
        try await a.sync(client)
        let noOpCount = await repository.uploads
        precondition(noOpCount == count)

        let bytes = try JSONEncoder().encode(a.replica)
        let decoded = try JSONDecoder().decode(SyncReplica.self, from: bytes)
        precondition(decoded == a.replica)
        let oldWorkspace = try JSONDecoder().decode(Snapshot.self, from: JSONEncoder().encode(Snapshot()))
        precondition(oldWorkspace.replica == nil)

        await repository.makePublic()
        do {
            try await b.sync(client)
            preconditionFailure("A public repository must be rejected")
        } catch GitHubSyncError.publicRepository {}
        let blockedCount = await repository.uploads
        precondition(blockedCount == count)
        print("GitHub sync checks passed")
    }
}
