import Foundation

public struct AccountTemplates: Sendable {
    private let project: SupabaseProject
    private let api: SupabaseAuthAPI

    public init(project: SupabaseProject) {
        self.project = project
        self.api = SupabaseAuthAPI(project: project)
    }

    @MainActor
    public func load<Value: Decodable>(_ type: Value.Type, token: String) async throws -> [Value] {
        let url = endpoint.appending(queryItems: [
            .init(name: "select", value: "name,layout"),
            .init(name: "order", value: "name"),
            .init(name: "limit", value: "100"),
        ])
        let data = try await api.request(url, token: token)
        return try JSONDecoder().decode([Value].self, from: data)
    }

    @MainActor
    public func save<Value: Encodable>(_ value: Value, token: String) async throws {
        let url = endpoint.appending(queryItems: [.init(name: "on_conflict", value: "owner_id,name")])
        _ = try await api.request(url, method: "POST", token: token,
                                  body: JSONEncoder().encode(value),
                                  preference: "resolution=merge-duplicates,return=minimal")
    }

    private var endpoint: URL { project.url.appending(path: "rest/v1/omux_workspace_templates") }
}
