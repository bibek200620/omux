import Foundation

enum OmnixTaskProjects {
    private static let defaultsKey = "OmnixTaskProjects.v1"

    static func folder(for task: OmnixTaskLink, preferences: UserDefaults) -> URL? {
        guard let path = preferences.dictionary(forKey: defaultsKey)?[task.id.uuidString] as? String else { return nil }
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        return (try? folder.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true ? folder : nil
    }

    static func remember(_ folder: URL, for task: OmnixTaskLink, preferences: UserDefaults) {
        var records = preferences.dictionary(forKey: defaultsKey) as? [String: String] ?? [:]
        records[task.id.uuidString] = folder.standardizedFileURL.path
        preferences.set(records, forKey: defaultsKey)
    }

    static func evidence(for pull: GitWorktree.PullRequest) -> String {
        let checks = pull.checks.map { check in
            let result: String
            switch check.outcome {
            case .failed: result = "Failed"
            case .pending: result = "Pending"
            case .passed: result = "Passed"
            case .neutral: result = "Skipped"
            }
            return "- \(check.label): \(result)" + (check.url.map { " (\($0.absoluteString))" } ?? "")
        }
        return (["Pull request: \(pull.url.absoluteString)", "Review: \(pull.reviewStatus)", "CI checks:"] +
                (checks.isEmpty ? ["- GitHub reported no checks."] : checks)).joined(separator: "\n")
    }
}
