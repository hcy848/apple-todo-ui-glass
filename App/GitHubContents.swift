import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

struct GitHubDestination: Codable, Equatable {
    let repository: String
    let token: String

    init(repository: String, token: String) throws {
        let clean = repository.trimmingCharacters(in: .whitespacesAndNewlines)
        let pieces = clean.split(separator: "/", omittingEmptySubsequences: false)
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.")
        guard pieces.count == 2, pieces.allSatisfy({ part in
            !part.isEmpty && part.count <= 100 && part != "." && part != ".." &&
                part.unicodeScalars.allSatisfy(allowed.contains)
        }) else { throw GitHubSyncError.invalidConfiguration }
        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanToken.isEmpty, !cleanToken.contains(where: \.isWhitespace) else {
            throw GitHubSyncError.invalidConfiguration
        }
        self.repository = clean
        self.token = cleanToken
    }
}

enum GitHubSyncError: LocalizedError, Equatable {
    case invalidConfiguration, publicRepository, denied, notFound, conflict, invalidDocument, tooLarge, other

    var errorDescription: String? {
        switch self {
        case .invalidConfiguration: "请填写“所有者/仓库名”和有效令牌。"
        case .publicRepository: "同步仅支持私有仓库。"
        case .denied: "GitHub 拒绝访问。请检查令牌、仓库权限或稍后重试。"
        case .notFound: "无法访问同步仓库，请检查仓库名和令牌权限。"
        case .conflict: "两个设备同时写入。App 会在下次同步时重试。"
        case .invalidDocument: "仓库中的同步文件无法识别。现有数据已保留。"
        case .tooLarge: "同步文件超过容量限制。现有本机数据已保留。"
        case .other: "GitHub 同步暂时不可用。"
        }
    }
}

struct GitHubContents {
    typealias Send = (URLRequest) async throws -> (Data, Int)
    struct Remote {
        let sha: String?
        let document: SyncDocument
    }

    private struct Repo: Decodable {
        let isPrivate: Bool
        let visibility: String
        let defaultBranch: String
        enum CodingKeys: String, CodingKey {
            case isPrivate = "private"
            case visibility
            case defaultBranch = "default_branch"
        }
    }

    private struct File: Decodable {
        let sha: String
        let content: String
        let encoding: String
    }

    private struct Update: Encodable {
        let message = "Sync AppleTodo data"
        let content: String
        let sha: String?
        let branch: String
    }

    static let maxBytes = 950_000
    let destination: GitHubDestination
    let send: Send

    @MainActor
    func synchronize(merge: (SyncDocument) throws -> SyncDocument) async throws {
        let branch = try await privateBranch()
        for attempt in 0..<3 {
            try Task.checkCancellation()
            let remote = try await fetch(branch: branch)
            try Task.checkCancellation()
            let merged = try merge(remote.document)
            guard merged != remote.document else { return }
            do {
                try await put(merged, replacing: remote.sha, branch: branch)
                return
            } catch GitHubSyncError.conflict where attempt < 2 {
                try await Task.sleep(for: .milliseconds(250 * (attempt + 1)))
            }
        }
    }

    func privateBranch() async throws -> String {
        let (bytes, status) = try await send(request(path: ""))
        guard status == 200 else { throw failure(status) }
        let repo = try JSONDecoder().decode(Repo.self, from: bytes)
        guard repo.isPrivate, repo.visibility == "private" else { throw GitHubSyncError.publicRepository }
        return repo.defaultBranch
    }

    func fetch(branch: String) async throws -> Remote {
        let (bytes, status) = try await send(request(path: "/contents/apple-todo-sync.json", query: [.init(name: "ref", value: branch)]))
        if status == 404 { return Remote(sha: nil, document: SyncDocument()) }
        guard status == 200 else { throw failure(status) }
        let file: File
        do { file = try JSONDecoder().decode(File.self, from: bytes) }
        catch { throw GitHubSyncError.invalidDocument }
        guard file.encoding == "base64",
              let decoded = Data(base64Encoded: file.content, options: .ignoreUnknownCharacters) else {
            throw GitHubSyncError.invalidDocument
        }
        guard decoded.count <= Self.maxBytes else { throw GitHubSyncError.tooLarge }
        guard let document = try? JSONDecoder().decode(SyncDocument.self, from: decoded),
              document.schema == 1, (0..<Int64.max / 2).contains(document.serial),
              document.tasks.allSatisfy({ key, entry in
                  guard let task = entry.value else { return true }
                  return key == task.id.uuidString && (1...180).contains(task.minutes)
              }) else { throw GitHubSyncError.invalidDocument }
        return Remote(sha: file.sha, document: document)
    }

    func put(_ document: SyncDocument, replacing sha: String?, branch: String) async throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let content = try encoder.encode(document)
        guard content.count <= Self.maxBytes else { throw GitHubSyncError.tooLarge }
        var put = request(path: "/contents/apple-todo-sync.json")
        put.httpMethod = "PUT"
        put.setValue("application/json", forHTTPHeaderField: "Content-Type")
        put.httpBody = try encoder.encode(Update(content: content.base64EncodedString(), sha: sha, branch: branch))
        let (_, status) = try await send(put)
        guard status == 200 || status == 201 else {
            if status == 409 || (status == 422 && sha == nil) { throw GitHubSyncError.conflict }
            throw failure(status)
        }
    }

    private func request(path: String, query: [URLQueryItem] = []) -> URLRequest {
        var url = URLComponents()
        url.scheme = "https"
        url.host = "api.github.com"
        url.path = "/repos/\(destination.repository)\(path)"
        if !query.isEmpty { url.queryItems = query }
        var request = URLRequest(url: url.url!, timeoutInterval: 15)
        request.setValue("Bearer \(destination.token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        return request
    }

    private func failure(_ status: Int) -> GitHubSyncError {
        switch status {
        case 401, 403, 429: .denied
        case 404: .notFound
        default: .other
        }
    }
}
