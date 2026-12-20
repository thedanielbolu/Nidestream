import Foundation

/// Where a download's cookies may go, and its login, which follows the same rule.
///
/// The browser hands over the cookies it holds for one address, but a playlist or a redirect can
/// name any server. The cookies go along only to the same site: the same host, or one that shares
/// its registrable domain, so `www.example.com` and `cdn.example.com` count as one site. Nobody can
/// register `co.uk`, `github.io` or `cloudfront.net` for themselves, so two names under those are
/// two sites. An IP address or a one-word name only matches itself. Cookies that came from an https
/// address never go out over plain http, as the browser may have marked them as secure.
///
/// This is wider than a browser, which knows which cookies belong to one host only. The app gets
/// them without that detail, and streams often keep their segments on a sibling host that needs them.
public struct CookieScope: Sendable {
    private let source: URL

    /// `source` is the address the cookies were read for.
    public init(_ source: URL) {
        self.source = source
    }

    public func covers(_ url: URL) -> Bool { covers(scheme: url.scheme, host: url.host) }

    /// Whether the server that asks for a login is on the site. A proxy on the way there never is.
    func covers(_ space: URLProtectionSpace) -> Bool {
        !space.isProxy() && covers(scheme: space.protocol, host: space.host)
    }

    private func covers(scheme: String?, host: String?) -> Bool {
        guard let from = Self.plain(source.host), let to = Self.plain(host) else { return false }
        if source.scheme?.lowercased() == "https", scheme?.lowercased() != "https" { return false }
        if from == to { return true }
        guard Self.knowsSharedSuffixes, let site = Self.site(of: from) else { return false }
        return site == Self.site(of: to)
    }

    /// The headers to send to `url`: all of them, or all but the cookies.
    public func headers(_ headers: [String: String], for url: URL) -> [String: String] {
        guard headers.keys.contains(where: Self.isCookie), !covers(url) else { return headers }
        return headers.filter { !Self.isCookie($0.key) }
    }

    /// The request to follow a redirect with. URLSession copies a `Cookie` header to wherever a
    /// redirect leads, so it's taken out for another site, and put back if the next one returns.
    func redirected(_ request: URLRequest, headers: [String: String]) -> URLRequest {
        var request = request
        let allowed = request.url.map { self.headers(headers, for: $0) } ?? [:]
        request.setValue(allowed.first { Self.isCookie($0.key) }?.value, forHTTPHeaderField: "Cookie")
        return request
    }

    private static func isCookie(_ header: String) -> Bool { header.caseInsensitiveCompare("Cookie") == .orderedSame }

    // MARK: Sites

    private static func plain(_ host: String?) -> String? {
        guard var host = host?.lowercased() else { return nil }
        if host.hasSuffix(".") { host.removeLast() }
        return host.isEmpty ? nil : host
    }

    /// The registrable domain of `host` (`example.co.uk` for `www.example.co.uk`), or nil when it has none.
    static func site(of host: String) -> String? {
        var address = in_addr()
        // No real name is longer, and every label in it takes a question to the cookie store.
        guard host.utf8.count <= 253, !host.contains(":"), inet_aton(host, &address) == 0, !isSharedSuffix(host) else { return nil }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        for index in labels.indices.dropFirst() where isSharedSuffix(labels[index...].joined(separator: ".")) {
            return labels[(index - 1)...].joined(separator: ".")
        }
        return nil
    }

    /// Whether unrelated sites can have names under `suffix`. macOS keeps the list of these (the
    /// Public Suffix List) up to date and refuses cookies for them, so a cookie store that exists
    /// only for this question answers it. A top-level domain always counts.
    private static func isSharedSuffix(_ suffix: String) -> Bool {
        guard suffix.contains("."), let url = URL(string: "https://a.\(suffix)/"),
              let cookie = HTTPCookie(properties: [.name: "a", .value: "a", .domain: "." + suffix, .path: "/"]),
              let storage = URLSessionConfiguration.ephemeral.httpCookieStorage else { return true }
        storage.cookieAcceptPolicy = .always
        storage.setCookies([cookie], for: url, mainDocumentURL: nil)
        return storage.cookies(for: url)?.isEmpty ?? true
    }

    /// Should a version of macOS stop refusing them, cookies go to the exact host only.
    private static let knowsSharedSuffixes = isSharedSuffix("co.uk") && isSharedSuffix("github.io")
}
