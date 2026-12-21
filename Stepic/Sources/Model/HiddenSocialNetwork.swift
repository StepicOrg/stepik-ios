import Foundation

/// Social networks that must not appear in the app, even when the API returns links to them.
enum HiddenSocialNetwork: String, CaseIterable {
    case facebook
    case instagram
    case twitter
    case x

    private var domains: [String] {
        switch self {
        case .facebook:
            return ["facebook.com", "fb.com", "fb.me"]
        case .instagram:
            return ["instagram.com", "instagr.am"]
        case .twitter:
            return ["twitter.com", "t.co"]
        case .x:
            return ["x.com"]
        }
    }

    /// Checks the link as well, because such a page can be saved under another provider, for example `website`.
    static func matches(provider: String, urlString: String) -> Bool {
        if Self(rawValue: provider.lowercased()) != nil {
            return true
        }

        guard let host = Self.host(of: urlString) else {
            return false
        }

        return Self.allCases
            .flatMap(\.domains)
            .contains { host == $0 || host.hasSuffix(".\($0)") }
    }

    private static func host(of urlString: String) -> String? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        let absolute = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let host = URLComponents(string: absolute)?.host?.lowercased() else {
            return nil
        }

        // A fully qualified domain name may end with a dot: `x.com.` is the same host as `x.com`.
        return host.hasSuffix(".") ? String(host.dropLast()) : host
    }
}
