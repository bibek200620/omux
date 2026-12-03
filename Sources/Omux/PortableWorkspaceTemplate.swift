import Foundation

struct PortableWorkspaceTemplate: Codable, Identifiable {
    var id: String { name }
    let name: String
    let layout: Layout

    struct Layout: Codable {
        let tree: Tree
        let command: String?
        let focusedPaneIndex: Int
    }

    indirect enum Tree: Codable {
        case pane([Tab], Int)
        case split(SplitDirection, Tree, Tree)

        init(_ saved: SavedPaneTree) {
            switch saved {
            case .pane(let tabs, let selected):
                self = .pane(tabs.map(Tab.init), selected)
            case .split(let direction, let first, let second):
                self = .split(direction, Tree(first), Tree(second))
            }
        }

        func localTree(in folder: URL) -> SavedPaneTree {
            switch self {
            case .pane(let tabs, let selected):
                .pane(tabs: tabs.map { $0.localTab(in: folder) }, selectedIndex: selected)
            case .split(let direction, let first, let second):
                .split(direction, first.localTree(in: folder), second.localTree(in: folder))
            }
        }
    }

    enum Tab: Codable {
        case terminal
        case browser(URL?)

        init(_ saved: SavedTab) {
            switch saved {
            case .browser(let address), .profileBrowser(_, let address):
                self = .browser(Self.portableAddress(address))
            case .browserHistory(_, let history):
                self = .browser(Self.portableAddress(history.entries.indices.contains(history.index) ? history.entries[history.index] : nil))
            default:
                self = .terminal
            }
        }

        private static func portableAddress(_ address: URL?) -> URL? {
            guard let address, var parts = URLComponents(url: address, resolvingAgainstBaseURL: false),
                  parts.scheme == "http" || parts.scheme == "https", parts.host != nil,
                  parts.user == nil, parts.password == nil else { return nil }
            parts.query = nil
            parts.fragment = nil
            return parts.url
        }

        func localTab(in folder: URL) -> SavedTab {
            switch self {
            case .terminal: .terminal(folder)
            case .browser(let address): .browser(Self.portableAddress(address))
            }
        }
    }

    init(name: String, saved: SavedWorkspace) {
        self.name = name
        layout = Layout(tree: Tree(saved.tree), command: saved.templateCommand,
                        focusedPaneIndex: saved.focusedPaneIndex)
    }
}
