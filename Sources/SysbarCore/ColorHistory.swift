import Foundation

/// One color in the picker's history, with whether it is a favorite and which group it belongs to.
public struct ColorHistoryEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var color: ColorValue
    public var date: Date
    public var isFavourite: Bool
    public var groupID: UUID?

    public init(
        id: UUID = UUID(), color: ColorValue, date: Date = Date(), isFavourite: Bool = false, groupID: UUID? = nil
    ) {
        self.id = id
        self.color = color
        self.date = date
        self.isFavourite = isFavourite
        self.groupID = groupID
    }
}

/// A named group in the color history.
public struct ColorHistoryGroup: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String

    public init(id: UUID = UUID(), name: String) {
        self.id = id
        self.name = name
    }
}

/// The colors picked or converted lately, newest first, with favorites and named groups. Kept
/// between launches by `Preferences`.
public struct ColorHistory: Codable, Equatable, Sendable {
    public var entries: [ColorHistoryEntry]
    public var groups: [ColorHistoryGroup]

    /// Kept short: enough to find recent colors, not so many that the list is a chore to scroll.
    public static let limit = 30
    /// Favorites are never dropped before this, even if they outnumber `limit`.
    public static let hardLimit = 100

    public init(entries: [ColorHistoryEntry] = [], groups: [ColorHistoryGroup] = []) {
        self.entries = entries
        self.groups = groups
    }

    public var favourites: [ColorHistoryEntry] { entries.filter(\.isFavourite) }

    public func entry(_ id: UUID) -> ColorHistoryEntry? {
        entries.first { $0.id == id }
    }

    public func group(_ id: UUID) -> ColorHistoryGroup? {
        groups.first { $0.id == id }
    }

    /// Adds `color` at the newest end, or moves it there if it is already in the history, keeping
    /// its favorite state and group. Old, non-favorite entries past `limit` are dropped.
    @discardableResult
    public mutating func add(_ color: ColorValue, at date: Date = Date()) -> ColorHistoryEntry {
        let entry: ColorHistoryEntry
        if let index = entries.firstIndex(where: { $0.color == color }) {
            var existing = entries.remove(at: index)
            existing.date = date
            entry = existing
        } else {
            entry = ColorHistoryEntry(color: color, date: date)
        }
        entries.insert(entry, at: 0)
        trim()
        return entry
    }

    private mutating func trim() {
        while entries.count > Self.limit, let index = entries.lastIndex(where: { !$0.isFavourite }) {
            entries.remove(at: index)
        }
        if entries.count > Self.hardLimit {
            entries.removeLast(entries.count - Self.hardLimit)
        }
    }

    public mutating func toggleFavourite(_ id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].isFavourite.toggle()
    }

    public mutating func setGroup(_ groupID: UUID?, for id: UUID) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        if let groupID, group(groupID) == nil { return }
        entries[index].groupID = groupID
    }

    public mutating func remove(_ id: UUID) {
        entries.removeAll { $0.id == id }
    }

    public mutating func clear() {
        entries = []
        groups = []
    }

    /// Adds a group, or returns nil for a blank name or a name already used.
    @discardableResult
    public mutating func addGroup(_ name: String) -> ColorHistoryGroup? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        guard !groups.contains(where: { $0.name.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }) else { return nil }
        let group = ColorHistoryGroup(name: trimmed)
        groups.append(group)
        return group
    }

    public mutating func renameGroup(_ id: UUID, to name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = groups.firstIndex(where: { $0.id == id }) else { return }
        groups[index].name = trimmed
    }

    /// Removes the group; its colors stay in the history without a group.
    public mutating func removeGroup(_ id: UUID) {
        groups.removeAll { $0.id == id }
        for index in entries.indices where entries[index].groupID == id {
            entries[index].groupID = nil
        }
    }
}
