import Foundation

/// What an extension can ask for. Each is turned on only after you agree to it, and an extension can
/// do nothing it hasn't asked for.
public enum ExtensionPermission: String, CaseIterable, Codable, Sendable {
    /// Requests to the hosts the manifest lists, and no others.
    case network
    case clipboardRead
    case clipboardWrite
    case notifications

    /// Reading what you copy is the one that sees what you do; the others only show or send.
    public var isSensitive: Bool { self == .clipboardRead }
}

/// An extension's `manifest.json`: who it is, which version of Sysbar's API it is written for, and
/// what it asks for, each with the reason shown before you turn it on.
public struct ExtensionManifest: Equatable, Sendable {
    /// The API this Sysbar runs. An extension written for a newer one is not loaded.
    public static let apiVersion = 1
    public static let fileName = "manifest.json"
    public static let defaultMain = "main.js"

    public let id: String
    public let name: String
    public let version: String
    public let apiVersion: Int
    public let description: String
    public let author: String
    public let symbol: String?
    /// The script to run, a file beside the manifest.
    public let main: String
    /// What it asks for, and why.
    public let permissions: [ExtensionPermission: String]
    /// The hosts its network requests may reach: "api.github.com", or "*.example.com" for every
    /// subdomain of example.com.
    public let hosts: [String]

    public enum Problem: Error, Equatable, CustomStringConvertible {
        case unreadable(String)
        case missing(String)
        case invalidID(String)
        case tooLong(String)
        case newerAPI(Int)
        case unknownPermission(String)
        case noHosts
        case invalidHost(String)
        case invalidMain(String)

        public var description: String {
            switch self {
            case .unreadable(let detail): "manifest.json can't be read: \(detail)"
            case .missing(let field): "manifest.json has no \"\(field)\""
            case .invalidID(let id): "\"\(id)\" isn't a valid id: use lowercase letters, digits, dots and dashes, starting with a letter, like \"dev.you.weather\""
            case .tooLong(let field): "\"\(field)\" is too long"
            case .newerAPI(let version): "written for API \(version); this Sysbar runs API \(ExtensionManifest.apiVersion)"
            case .unknownPermission(let name): "\"\(name)\" isn't a permission; use network, clipboardRead, clipboardWrite or notifications"
            case .noHosts: "the network permission needs a \"network\" list of hosts"
            case .invalidHost(let host): "\"\(host)\" isn't a host: give a name like api.example.com or *.example.com, with no scheme or path"
            case .invalidMain(let main): "\"main\" must be a .js file beside the manifest, not \"\(main)\""
            }
        }
    }

    private struct Raw: Decodable {
        var id: String?
        var name: String?
        var version: String?
        var apiVersion: Int?
        var description: String?
        var author: String?
        var symbol: String?
        var main: String?
        var permissions: [String: String]?
        var network: [String]?
    }

    public static func parse(_ data: Data) throws(Problem) -> ExtensionManifest {
        let raw: Raw
        do {
            raw = try JSONDecoder().decode(Raw.self, from: data)
        } catch {
            throw .unreadable(String(describing: error))
        }
        guard let id = raw.id?.trimmingCharacters(in: .whitespaces), !id.isEmpty else { throw .missing("id") }
        guard isValidID(id) else { throw .invalidID(id) }
        guard let name = raw.name?.trimmingCharacters(in: .whitespaces), !name.isEmpty else { throw .missing("name") }
        guard name.count <= 40 else { throw .tooLong("name") }
        guard let version = raw.version?.trimmingCharacters(in: .whitespaces), !version.isEmpty else { throw .missing("version") }
        guard let apiVersion = raw.apiVersion else { throw .missing("apiVersion") }
        guard apiVersion <= Self.apiVersion else { throw .newerAPI(apiVersion) }
        let description = raw.description?.trimmingCharacters(in: .whitespaces) ?? ""
        guard description.count <= 200 else { throw .tooLong("description") }

        var permissions: [ExtensionPermission: String] = [:]
        for (key, reason) in raw.permissions ?? [:] {
            guard let permission = ExtensionPermission(rawValue: key) else { throw .unknownPermission(key) }
            permissions[permission] = reason.trimmingCharacters(in: .whitespaces)
        }
        let hosts = (raw.network ?? []).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
        if let host = hosts.first(where: { !isValidHostPattern($0) }) { throw .invalidHost(host) }
        if permissions[.network] != nil, hosts.isEmpty { throw .noHosts }

        let main = raw.main ?? defaultMain
        guard main.hasSuffix(".js"), !main.contains("/"), !main.hasPrefix(".") else { throw .invalidMain(main) }

        return ExtensionManifest(
            id: id, name: name, version: version, apiVersion: apiVersion, description: description,
            author: raw.author?.trimmingCharacters(in: .whitespaces) ?? "", symbol: raw.symbol, main: main,
            permissions: permissions, hosts: hosts
        )
    }

    /// The permissions it asks for, in a fixed order, so the list and the question read the same.
    public var askedPermissions: [ExtensionPermission] {
        ExtensionPermission.allCases.filter { permissions[$0] != nil }
    }

    /// Whether a request to the host is allowed: it must be one the manifest lists.
    public func allows(host: String) -> Bool {
        permissions[.network] != nil && Self.host(host, matchesAny: hosts)
    }

    public static func host(_ host: String, matchesAny patterns: [String]) -> Bool {
        let host = host.lowercased()
        return patterns.contains { pattern in
            if pattern.hasPrefix("*.") {
                return host.hasSuffix("." + pattern.dropFirst(2))
            }
            return host == pattern
        }
    }

    static func isValidID(_ id: String) -> Bool {
        guard (3...64).contains(id.count), let first = id.first, first.isASCII, first.isLowercase else { return false }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-")
        return id.unicodeScalars.allSatisfy(allowed.contains) && !id.hasSuffix(".") && !id.contains("..")
    }

    static func isValidHostPattern(_ pattern: String) -> Bool {
        let name = pattern.hasPrefix("*.") ? String(pattern.dropFirst(2)) : pattern
        let labels = name.split(separator: ".", omittingEmptySubsequences: false)
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789-")
        return labels.count >= 2 && labels.allSatisfy { label in
            !label.isEmpty && label.count <= 63 && label.unicodeScalars.allSatisfy(allowed.contains)
                && !label.hasPrefix("-") && !label.hasSuffix("-")
        }
    }
}
