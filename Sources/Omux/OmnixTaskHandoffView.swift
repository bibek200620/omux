import SwiftUI
import UniformTypeIdentifiers

struct OmnixTaskLink {
    let url: URL
    let id: UUID

    init?(_ value: String) {
        guard let parts = URLComponents(string: value.trimmingCharacters(in: .whitespacesAndNewlines)),
              parts.scheme == "https", parts.host == "www.omni-x.co.in",
              parts.port == nil, parts.user == nil, parts.password == nil, parts.fragment == nil,
              parts.percentEncodedPath == "/tasks",
              let query = parts.queryItems, query.count == 1, query.first?.name == "id",
              let rawID = query.first?.value, let id = UUID(uuidString: rawID),
              let taskURL = URL(string: "https://www.omni-x.co.in/tasks?id=\(id.uuidString.lowercased())") else { return nil }
        url = taskURL
        self.id = id
    }
}

struct OmnixTaskHandoffView: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @ViewState private var folder: URL
    @ViewState private var taskLink = ""
    @ViewState private var choosingFolder = false
    @ViewState private var folderError: String?

    init(model: AppModel, folder: URL) {
        self.model = model
        _folder = ViewState(initialValue: folder)
    }

    private var task: OmnixTaskLink? { OmnixTaskLink(taskLink) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Open Omnix Task").font(.headline)
            TextField("Omnix task link", text: $taskLink)
                .onSubmit(openTask)
                .onChange(of: taskLink) { _, _ in
                    guard let task, let match = OmnixTaskProjects.folder(for: task, preferences: model.services.preferences) else { return }
                    folder = match
                    folderError = nil
                }
            if !taskLink.isEmpty && task == nil {
                Text("Paste the link from an Omnix task’s detail page.").foregroundStyle(.secondary)
            }
            HStack {
                Text(folder.path(percentEncoded: false))
                    .font(.system(.caption, design: .monospaced))
                    .lineLimit(1).truncationMode(.middle)
                    .help(folder.path)
                Spacer()
                Button("Choose Folder…") { choosingFolder = true }
            }
            if let folderError { Text(folderError).foregroundStyle(.secondary) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Open Task Workspace", action: openTask)
                    .keyboardShortcut(.defaultAction)
                    .disabled(task == nil)
            }
        }
        .padding(18)
        .frame(width: 460)
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let value): folder = value; folderError = nil
            case .failure: folderError = "Couldn’t open that folder."
            }
        }
    }

    private func openTask() {
        guard let task else { return }
        model.openOmnixTask(task, in: folder)
        dismiss()
    }
}
