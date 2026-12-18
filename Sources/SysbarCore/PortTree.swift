import Foundation

/// One line of the Listening Ports tree: a folder heading, or a port sitting under the headings above it.
public struct PortTreeItem: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case folder(String)
        /// The position of a port in the list the tree was built from.
        case port(Int)
    }

    public let kind: Kind
    public let depth: Int

    public init(_ kind: Kind, depth: Int) {
        self.kind = kind
        self.depth = depth
    }
}

/// Lays ports out by the folder their process runs from, like a file tree. Folders that only lead
/// to one other folder are joined into one heading (`~/Developer`), so `project/mobile` and
/// `project/backend` appear side by side under `project`.
public enum PortTree {
    /// The path split into the parts the tree branches on: `~/a/b` is `["~", "a", "b"]`, `/usr/x`
    /// is `["/usr", "x"]` and `/` is none.
    static func components(_ directory: String?) -> [String] {
        guard let directory, !directory.isEmpty else { return [] }
        var parts = directory.split(separator: "/").map(String.init)
        if directory.hasPrefix("/"), !parts.isEmpty { parts[0] = "/" + parts[0] }
        return parts
    }

    /// The order the ports read in: by folder, then by port, a folder's own ports before its subfolders.
    public static func order(directories: [String?], ports: [Int]) -> [Int] {
        precondition(directories.count == ports.count)
        let parts = directories.map(components)
        return directories.indices.sorted { left, right in
            if parts[left] != parts[right] {
                return parts[left].lexicographicallyPrecedes(parts[right])
            }
            return ports[left] < ports[right]
        }
    }

    /// The headings and ports for `directories`, which must already be in `order`.
    public static func items(directories: [String?]) -> [PortTreeItem] {
        let parts = directories.map(components)
        var items: [PortTreeItem] = []
        layOut(Array(parts.indices), consumed: 0, depth: 0, parts: parts, into: &items)
        return items
    }

    private static func layOut(_ ids: [Int], consumed: Int, depth: Int, parts: [[String]], into items: inout [PortTreeItem]) {
        for id in ids where parts[id].count == consumed {
            items.append(PortTreeItem(.port(id), depth: depth))
        }
        var groups: [(name: String, ids: [Int])] = []
        for id in ids where parts[id].count > consumed {
            let name = parts[id][consumed]
            if let last = groups.indices.last, groups[last].name == name {
                groups[last].ids.append(id)
            } else {
                groups.append((name, [id]))
            }
        }
        for group in groups {
            var label = group.name
            var next = consumed + 1
            while !group.ids.contains(where: { parts[$0].count == next }),
                  Set(group.ids.map { parts[$0][next] }).count == 1 {
                label += "/" + parts[group.ids[0]][next]
                next += 1
            }
            items.append(PortTreeItem(.folder(label), depth: depth))
            layOut(group.ids, consumed: next, depth: depth + 1, parts: parts, into: &items)
        }
    }
}
