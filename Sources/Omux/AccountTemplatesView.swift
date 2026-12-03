import AppKit
import OmuxSessions
import SwiftUI

struct AccountTemplatesView: View {
    let model: AppModel
    @Environment(\.dismiss) private var dismiss
    @ViewState private var templates: [PortableWorkspaceTemplate] = []
    @ViewState private var selected = ""
    @ViewState private var busy = false
    @ViewState private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Account Templates").font(.headline)
            if model.account.identity == nil {
                Text("Sign in to your Omnix account in Omux to sync templates.")
            } else {
                Text("Upload panes, browser addresses, and the saved command to your Omnix account. Open a synced template in the active project folder.")
                    .foregroundStyle(.secondary)
                if !model.workspaceTemplates.isEmpty {
                    HStack {
                        Picker("Local template", selection: $selected) {
                            ForEach(model.workspaceTemplates.keys.sorted(), id: \.self) { Text($0).tag($0) }
                        }
                        Button("Upload") { sync(upload: true) }.disabled(selected.isEmpty || busy)
                    }
                }
                ScrollView {
                    ForEach(templates) { template in
                        HStack {
                            Text(template.name).lineLimit(1)
                            Spacer()
                            if let command = template.layout.command.flatMap(SavedWorkspace.cleanTemplateCommand),
                               !command.isEmpty {
                                Button("Copy Command") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(command, forType: .string)
                                    message = "Command copied."
                                }
                            }
                            Button("Open Here") {
                                model.openAccountTemplate(template)
                                dismiss()
                            }
                        }
                    }
                }
                .frame(maxHeight: templates.isEmpty ? 0 : 200)
                if busy { ProgressView().controlSize(.small) }
                if let message { Text(message).foregroundStyle(.secondary) }
            }
            HStack {
                Spacer()
                Button("Refresh") { sync() }.disabled(busy || model.account.identity == nil)
                Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(18)
        .frame(width: 465)
        .task(id: model.account.identity?.id) {
            templates = []
            selected = model.workspaceTemplates.keys.sorted().first ?? ""
            if model.account.identity != nil { sync() }
        }
    }

    private func sync(upload: Bool = false) {
        guard !busy, let project = model.account.project, let owner = model.account.identity?.id else { return }
        if upload, !(1...120).contains(selected.count) {
            message = "Use a template name up to 120 characters."
            return
        }
        let template = upload ? model.workspaceTemplates[selected].map { PortableWorkspaceTemplate(name: selected, saved: $0) } : nil
        busy = true
        message = nil
        Task {
            defer { busy = false }
            do {
                let session = try await model.account.validSession()
                guard session.identity.id == owner, model.account.project == project else { return }
                let api = AccountTemplates(project: project)
                if let template { try await api.save(template, token: session.accessToken) }
                let values = try await api.load(PortableWorkspaceTemplate.self, token: session.accessToken)
                guard model.account.identity?.id == owner, model.account.project == project else { return }
                templates = values
                message = upload ? "Template uploaded." : values.isEmpty ? "No account templates yet." : nil
            } catch {
                if model.account.identity?.id == owner { message = "Couldn’t sync templates. Try again." }
            }
        }
    }
}
