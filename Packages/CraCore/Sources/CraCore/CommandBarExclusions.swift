import Foundation

/// A host exclusion suppresses Command Bar suggestions, never navigation or history storage.
/// www is an alias of its bare host; an excluded domain includes its subdomains, not suffix lookalikes.
public struct CommandBarExclusions: Sendable {
    private let sites: Set<String>

    public init(sites: [String]) {
        self.sites = Set(sites.compactMap(Self.domain))
    }

    public var isEmpty: Bool { sites.isEmpty }

    public static func domain(_ input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace),
              let url = URL(string: trimmed.contains("://") ? trimmed : "https://" + trimmed),
              let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              url.user == nil, url.password == nil,
              let raw = url.host?.lowercased() else { return nil }
        var host = raw
        if host.hasSuffix(".") { host.removeLast() }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard !host.isEmpty, labels.allSatisfy({ label in
            !label.isEmpty && label.count <= 63 && label.first != "-" && label.last != "-"
                && label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }), host.count <= 253 else { return nil }
        return host
    }

    public func excludesSite(_ url: String?) -> Bool {
        guard !sites.isEmpty, let url, let host = Self.domain(url) else { return false }
        return sites.contains(host) || sites.contains { site in
            site.contains(".") && !site.allSatisfy { $0.isNumber || $0 == "." }
                && host.hasSuffix("." + site)
        }
    }
}
