import Foundation
import Network
import Testing
@testable import NidestreamCore

@Suite struct CookieScopeTests {
    @Test(arguments: [
        ("https://www.example.com/v/master.m3u8", "https://www.example.com/v/720p.m3u8"),
        ("https://www.example.com/a", "https://cdn.example.com/a"),
        ("https://www.example.com/a", "https://eu.media.example.com/a"),
        ("https://example.com/a", "https://cdn.example.com/a"),
        ("https://cdn.example.com/a", "https://example.com/a"),
        ("https://WWW.Example.com/a", "https://cdn.example.COM./a"),
        ("https://www.example.com/a", "https://cdn.example.com:8443/a"),
        ("http://www.example.com/a", "https://cdn.example.com/a"),
        ("https://www.example.co.uk/a", "https://cdn.example.co.uk/a"),
        ("https://me.github.io/a", "https://me.github.io/b"),
        ("http://192.168.1.5/a", "http://192.168.1.5:8080/b"),
        ("http://[::1]/a", "http://[::1]:8080/b"),
        ("http://nas/a", "http://nas/b"),
    ])
    func goToTheSameSite(_ source: String, _ target: String) throws {
        #expect(CookieScope(try #require(URL(string: source))).covers(try #require(URL(string: target))))
    }

    @Test(arguments: [
        ("https://www.example.com/a", "https://www.example.net/a"),
        ("https://www.example.com/a", "https://notexample.com/a"),
        ("https://www.example.com/a", "https://www.example.com.example.net/a"),
        ("https://www.example.com/a", "https://www.example.com@example.net/a"),
        // Shared suffixes: the names under them belong to different people.
        ("https://one.co.uk/a", "https://two.co.uk/a"),
        ("https://one.github.io/a", "https://two.github.io/a"),
        ("https://one.github.io/a", "https://github.io/a"),
        ("https://d111.cloudfront.net/a", "https://d222.cloudfront.net/a"),
        ("https://one.s3.amazonaws.com/a", "https://two.s3.amazonaws.com/a"),
        ("https://one.s3.amazonaws.com/a", "https://www.amazonaws.com/a"),
        // Addresses and one-word names have no site, only themselves.
        ("http://10.0.1.5/a", "http://11.0.1.5/a"),
        ("http://[::1]/a", "http://[::2]/a"),
        ("http://nas/a", "http://tv/a"),
        ("http://nas.local/a", "http://tv.local/a"),
        // Secure cookies would go out in the clear.
        ("https://www.example.com/a", "http://www.example.com/a"),
        ("https://www.example.com/a", "file:///etc/hosts"),
    ])
    func stayAwayFromOtherSites(_ source: String, _ target: String) throws {
        #expect(!CookieScope(try #require(URL(string: source))).covers(try #require(URL(string: target))))
    }

    @Test(arguments: [
        ("https://www.example.com/a", "cdn.example.com", "https", true),
        ("https://www.example.com:8443/a", "www.example.com", "https", true),
        ("http://www.example.com/a", "www.example.com", "http", true),
        ("http://www.example.com/a", "www.example.com", "https", true),
        ("http://[::1]/a", "::1", "http", true),
        ("https://www.example.com/a", "www.example.net", "https", false),
        ("https://one.github.io/a", "two.github.io", "https", false),
        ("https://www.example.com/a", "www.example.com", "http", false),
    ])
    func loginsFollowTheSameRule(_ source: String, _ host: String, _ scheme: String, _ isCovered: Bool) throws {
        let scope = CookieScope(try #require(URL(string: source)))
        let space = URLProtectionSpace(host: host, port: 443, protocol: scheme, realm: "files", authenticationMethod: NSURLAuthenticationMethodHTTPBasic)
        #expect(scope.covers(space) == isCovered)
        // A proxy asks for its own login, even one with a name on the same site.
        let proxy = URLProtectionSpace(proxyHost: host, port: 8080, type: NSURLProtectionSpaceHTTPProxy, realm: "proxy",
                                       authenticationMethod: NSURLAuthenticationMethodHTTPBasic)
        #expect(!scope.covers(proxy))
    }

    /// A playlist can name a host with thousands of labels, and each one takes a question to the cookie store.
    @Test func absurdlyLongNamesAreAnsweredAtOnce() throws {
        let scope = CookieScope(try #require(URL(string: "https://www.example.com/a")))
        let long = try #require(URL(string: "https://" + String(repeating: "a.", count: 2000) + "example.com/a"))
        let start = ContinuousClock.now
        #expect(!scope.covers(long))
        #expect(scope.headers(["Cookie": "session=1", "User-Agent": "Test"], for: long) == ["User-Agent": "Test"])
        #expect(ContinuousClock.now - start < .seconds(1))
    }

    @Test func onlyCookiesAreLeftOut() throws {
        let scope = CookieScope(try #require(URL(string: "https://www.example.com/")))
        let headers = ["cookie": "session=1", "Referer": "https://www.example.com/watch", "User-Agent": "Test"]
        #expect(scope.headers(headers, for: try #require(URL(string: "https://cdn.example.com/"))) == headers)
        #expect(scope.headers(headers, for: try #require(URL(string: "https://example.net/")))
                == ["Referer": "https://www.example.com/watch", "User-Agent": "Test"])
    }
}

/// What servers receive, with real host names: every request goes through a proxy in this process,
/// which answers for all of them, so nothing leaves the Mac.
@Suite final class CookieRequestTests {
    let work = FileManager.default.temporaryDirectory.appendingPathComponent("nidestream-cookies-\(UUID().uuidString)", isDirectory: true)
    let headers = ["Cookie": "session=1", "User-Agent": "Test"]
    let login = URLCredential(user: "me", password: "secret", persistence: .forSession)

    init() throws { try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true) }

    deinit { try? FileManager.default.removeItem(at: work) }

    @Test func streamsSendCookiesToTheirOwnSiteOnly() async throws {
        let key = Data((0..<16).map { UInt8($0) })
        let web = try await FakeWeb([
            "http://www.example.com/master.m3u8": .text("""
                #EXTM3U
                #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",DEFAULT=YES,URI="http://audio.example.net/audio.m3u8"
                #EXT-X-STREAM-INF:BANDWIDTH=1000,AUDIO="a"
                http://cdn.example.com/video.m3u8
                """),
            "http://cdn.example.com/video.m3u8": .text("""
                #EXTM3U
                #EXT-X-MAP:URI="http://ads.example.net/init.mp4"
                #EXTINF:4,
                same-host.m4s
                #EXTINF:4,
                http://www.example.com/playlist-host.m4s
                #EXTINF:4,
                http://ads.example.net/other-site.m4s
                #EXTINF:4,
                leaves.m4s
                #EXTINF:4,
                http://ads.example.net/returns.m4s
                #EXT-X-KEY:METHOD=AES-128,URI="http://keys.example.net/key"
                #EXTINF:4,
                encrypted.m4s
                #EXT-X-ENDLIST
                """),
            "http://audio.example.net/audio.m3u8": .text("#EXTM3U\n#EXTINF:4,\naudio.m4s\n#EXT-X-ENDLIST"),
            "http://audio.example.net/audio.m4s": .text("audio"),
            "http://ads.example.net/init.mp4": .text("init "),
            "http://cdn.example.com/same-host.m4s": .text("one "),
            "http://www.example.com/playlist-host.m4s": .text("two "),
            "http://ads.example.net/other-site.m4s": .text("three "),
            "http://cdn.example.com/leaves.m4s": .redirect("http://ads.example.net/landed.m4s"),
            "http://ads.example.net/landed.m4s": .text("four "),
            "http://ads.example.net/returns.m4s": .redirect("http://cdn.example.com/back.m4s"),
            "http://cdn.example.com/back.m4s": .text("five "),
            "http://keys.example.net/key": .data(key),
            "http://cdn.example.com/encrypted.m4s": .data(try encrypt(Data("six".utf8), key: key, iv: HLSDownloader.iv(for: 5))),
        ])
        let job = HLSJob(playlistURL: try #require(URL(string: "http://www.example.com/master.m3u8")), headers: headers,
                         workDirectory: work, maxRetries: 0, proxy: web.proxy)
        let result = await finish { HLSDownloader(job: job, limiters: [], onEvent: $0) }
        guard case .completed(let outputs) = result else { Issue.record("\(result)"); return }
        #expect(try outputs.map { try String(contentsOf: $0, encoding: .utf8) } == ["init one two three four five six", "audio"])

        let requests = web.requests
        #expect(Set(requests.map(\.url)) == Set(web.pages.keys), "every address was asked for")
        #expect(requests.allSatisfy { $0.userAgent == "Test" })
        for request in requests {
            let ownSite = request.url.hasPrefix("http://www.example.com/") || request.url.hasPrefix("http://cdn.example.com/")
            #expect(request.cookie == (ownSite ? "session=1" : nil), "\(request.url)")
        }
    }

    @Test func linkChecksLeaveCookiesBehindOnARedirect() async throws {
        let web = try await FakeWeb([
            "http://www.example.com/file": .redirect("http://cdn.example.com/file"),
            "http://cdn.example.com/file": .redirect("http://files.example.net/file.zip"),
            "http://files.example.net/file.zip": .text("content"),
        ])
        let probe = try await Prober.probe(url: try #require(URL(string: "http://www.example.com/file")), headers: headers, proxy: web.proxy)
        #expect(probe.finalURL.absoluteString == "http://files.example.net/file.zip")
        #expect(web.requests.map(\.cookie) == ["session=1", "session=1", nil])
    }

    @Test func fileDownloadsLeaveCookiesBehindOnARedirect() async throws {
        let web = try await FakeWeb([
            "http://www.example.com/file": .redirect("http://cdn.example.com/file"),
            "http://cdn.example.com/file": .redirect("http://files.example.net/file.zip"),
            "http://files.example.net/file.zip": .text("content"),
        ])
        let part = work.appendingPathComponent("file.zip.nidestream")
        let job = HTTPJob(url: try #require(URL(string: "http://www.example.com/file")), headers: headers, partURL: part,
                          totalBytes: 7, resumable: false, maxRetries: 0, proxy: web.proxy)
        let result = await finish { SegmentedDownloader(job: job, limiters: [], onEvent: $0) }
        #expect(result == .completed(outputs: []))
        #expect(try String(contentsOf: part, encoding: .utf8) == "content")
        #expect(web.requests.map(\.cookie) == ["session=1", "session=1", nil])
    }

    @Test func loginsAnswerTheirOwnSiteAfterARedirect() async throws {
        let web = try await FakeWeb([
            "http://www.example.com/file": .redirect("http://cdn.example.com/file.zip"),
            "http://cdn.example.com/file.zip": .locked(Data("content".utf8)),
        ])
        let source = try #require(URL(string: "http://www.example.com/file"))
        let probe = try await Prober.probe(url: source, headers: headers, credential: login, proxy: web.proxy)
        #expect(probe.totalBytes == 7)
        let part = work.appendingPathComponent("file.zip.nidestream")
        let job = HTTPJob(url: source, headers: headers, partURL: part, totalBytes: 7, resumable: false, credential: login, maxRetries: 0, proxy: web.proxy)
        #expect(await finish { SegmentedDownloader(job: job, limiters: [], onEvent: $0) } == .completed(outputs: []))
        #expect(try String(contentsOf: part, encoding: .utf8) == "content")
        #expect(web.requests.filter { $0.login == "me:secret" }.map(\.url) == Array(repeating: "http://cdn.example.com/file.zip", count: 2))
    }

    /// macOS says which host asks, and has to name it the way the address does.
    @Test(arguments: [
        ("http://www.example.com:8080/file", "http://www.example.com:8080/file"),
        ("http://WWW.Example.com/file", nil),
        ("http://www.example.com./file", nil),
        ("http://bücher.example/file", "http://xn--bcher-kva.example/file"),
        ("http://192.0.2.7:81/file", "http://192.0.2.7:81/file"),
        ("http://[2001:db8::1]/file", "http://[2001:db8::1]/file"),
        ("http://[2001:db8::1]:8080/file", "http://[2001:db8::1]:8080/file"),
        ("http://nas/file", "http://nas/file"),
    ])
    func loginsReachEveryKindOfHost(_ address: String, _ asked: String?) async throws {
        let page = FakeWeb.Page.locked(Data("content".utf8))
        let web = try await FakeWeb(Dictionary(uniqueKeysWithValues: Set([address, asked ?? address, address.lowercased()]).map { ($0, page) }))
        let probe = try await Prober.probe(url: try #require(URL(string: address)), headers: headers, credential: login, proxy: web.proxy)
        #expect(probe.totalBytes == 7)
        #expect(web.requests.last?.login == "me:secret")
    }

    /// The first site gets the login it asks for, then sends the download to one that asks as well.
    @Test func loginsStayBehindOnARedirect() async throws {
        let web = try await FakeWeb([
            "http://www.example.com/file": .lockedRedirect("http://files.example.net/file.zip"),
            "http://files.example.net/file.zip": .locked(Data("content".utf8)),
        ])
        let source = try #require(URL(string: "http://www.example.com/file"))
        let refused = DownloadError.loginNotSent("http://files.example.net")
        await #expect(throws: refused) { try await Prober.probe(url: source, headers: self.headers, credential: self.login, proxy: web.proxy) }
        let job = HTTPJob(url: source, headers: headers, partURL: work.appendingPathComponent("file.zip.nidestream"), totalBytes: 7,
                          resumable: false, credential: login, maxRetries: 0, proxy: web.proxy)
        let result = await finish { SegmentedDownloader(job: job, limiters: [], onEvent: $0) }
        #expect(result == .failed(try #require(refused.errorDescription)))
        #expect(web.requests.contains { $0.url == source.absoluteString && $0.login == "me:secret" })
        let elsewhere = web.requests.filter { $0.url == "http://files.example.net/file.zip" }
        #expect(!elsewhere.isEmpty && elsewhere.allSatisfy { $0.login == nil })
    }

    @Test func aMissingOrWrongLoginIsReportedAsSuch() async throws {
        let web = try await FakeWeb([
            "http://www.example.com/file": .redirect("http://files.example.net/file.zip"),
            "http://files.example.net/file.zip": .locked(Data("content".utf8)),
        ])
        let source = try #require(URL(string: "http://www.example.com/file")), locked = try #require(URL(string: "http://files.example.net/file.zip"))
        await #expect(throws: DownloadError.http(401)) { try await Prober.probe(url: source, headers: self.headers, proxy: web.proxy) }
        let wrong = URLCredential(user: "me", password: "wrong", persistence: .forSession)
        await #expect(throws: DownloadError.http(401)) { try await Prober.probe(url: locked, headers: self.headers, credential: wrong, proxy: web.proxy) }
    }

    private func finish(_ make: (@escaping @Sendable (RunnerEvent) -> Void) -> DownloadRunner) async -> RunnerResult {
        let (results, continuation) = AsyncStream.makeStream(of: RunnerResult.self)
        let runner = make { event in
            if case .finished(let result, _) = event { continuation.yield(result) }
        }
        runner.start()
        for await result in results { return result }
        return .stopped
    }

    private func encrypt(_ plain: Data, key: Data, iv: Data) throws -> Data {
        var output = Data(count: plain.count + 16)
        let capacity = output.count
        var moved = 0
        let status = output.withUnsafeMutableBytes { out in
            plain.withUnsafeBytes { input in key.withUnsafeBytes { k in iv.withUnsafeBytes { v in
                CCCryptShim.encrypt(k.baseAddress!, v.baseAddress!, input.baseAddress!, plain.count, out.baseAddress!, capacity, &moved)
            } } }
        }
        try #require(status == 0)
        output.count = moved
        return output
    }
}

@Suite final class RestoredDownloadTests {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("nidestream-restored-\(UUID().uuidString)", isDirectory: true)

    init() throws { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) }

    deinit { try? FileManager.default.removeItem(at: directory) }

    private func record(_ status: DownloadStatus) -> DownloadRecord {
        var record = DownloadRecord(url: URL(string: "https://www.example.com/file.zip")!, fileName: "file.zip", directory: directory)
        record.status = status
        record.totalBytes = 4
        record.receivedBytes = 4
        record.segments = [Segment(id: 0, start: 0, end: 3, received: 4)]
        record.cookies = "session=1"
        return record
    }

    /// Nidestream quit after the file was moved into place, but before the list said so.
    @Test func aFileAlreadyInPlaceIsFinishedWithoutItsCookies() throws {
        let saved = record(.processing)
        try Data("file".utf8).write(to: saved.fileURL)
        let restored = saved.restored(resumeOnLaunch: true)
        #expect(restored.status == .completed)
        #expect(restored.dateCompleted != nil)
        #expect(restored.segments.isEmpty)
        #expect(restored.cookies == nil)
    }

    @Test func finishedDownloadsLoseCookiesAnEarlierVersionKept() {
        var expected = record(.completed)
        expected.cookies = nil
        var saved = expected
        saved.cookies = "session=1"
        #expect(saved.restored(resumeOnLaunch: true) == expected)
    }

    @Test func unfinishedDownloadsKeepTheirCookies() throws {
        // Not moved yet: the part file is still there, next to an older file with the same name.
        let moving = record(.processing)
        try Data("file".utf8).write(to: moving.fileURL)
        try Data("file".utf8).write(to: moving.partURL)
        for saved in [moving, record(.downloading)] {
            let resumed = saved.restored(resumeOnLaunch: true)
            #expect(resumed.status == .queued && resumed.startWhenPossible)
            #expect(resumed.cookies == "session=1" && resumed.segments == saved.segments)
            let paused = saved.restored(resumeOnLaunch: false)
            #expect(paused.status == .paused && !paused.startWhenPossible)
            #expect(paused.cookies == "session=1")
        }
        #expect(record(.failed).restored(resumeOnLaunch: true).cookies == "session=1")
    }
}

/// Pointing a download at another address: its cookies and login were given for the old one.
@Suite struct MovedDownloadTests {
    private func record(_ address: String) throws -> DownloadRecord {
        var record = DownloadRecord(url: try #require(URL(string: address)), fileName: "file.zip", directory: URL(fileURLWithPath: "/tmp"))
        record.status = .paused
        record.totalBytes = 5000
        record.receivedBytes = 1000
        record.segments = [Segment(id: 0, start: 0, end: 4999, received: 1000)]
        record.cookies = "session=1"
        record.username = "me"
        record.referrer = "https://www.example.com/page"
        return record
    }

    @Test(arguments: ["https://www.example.com/a", "https://www.example.com/a?token=fresh", "https://cdn.example.com/b"])
    func cookiesAndLoginStayOnTheSameSite(_ address: String) throws {
        let target = try #require(URL(string: address))
        var expected = try record("https://www.example.com/a")
        var moved = expected
        moved.move(to: target)
        expected.url = target
        #expect(moved == expected)
    }

    @Test(arguments: [
        ("https://www.example.com/a", "https://www.example.net/a"),
        ("https://one.github.io/a", "https://two.github.io/a"),
        ("https://www.example.com/a", "http://www.example.com/a"),
    ])
    func cookiesAndLoginStayBehindOnAnotherSite(_ old: String, _ new: String) throws {
        let target = try #require(URL(string: new))
        var expected = try record(old)
        var moved = expected
        moved.move(to: target)
        expected.url = target
        expected.cookies = nil
        expected.username = nil
        #expect(moved == expected, "and nothing else changes")
        // Going back doesn't bring them back.
        moved.move(to: try #require(URL(string: old)))
        #expect(moved.cookies == nil && moved.username == nil)
    }

    @Test func aNewerLinkOnAnotherSiteKeepsOnlyTheProgress() throws {
        let old = try record("https://www.example.com/a")
        let target = try #require(URL(string: "https://files.example.net/a"))
        let probe = ProbeResult(finalURL: target, statusCode: 206, totalBytes: 5000, acceptsRanges: true, fileName: "file.zip",
                                mimeType: nil, etag: "\"new\"", lastModified: nil, isHLS: false)
        let updated = LinkRefresh.refreshed(old, with: probe, url: target)
        #expect(updated.url == target && updated.segments == old.segments && updated.receivedBytes == 1000)
        #expect(updated.cookies == nil && updated.username == nil)

        let sibling = try #require(URL(string: "https://cdn.example.com/a"))
        let same = LinkRefresh.refreshed(old, with: probe, url: sibling)
        #expect(same.cookies == "session=1" && same.username == "me")
    }
}

/// An HTTP proxy that answers for every host itself, from `pages`, and notes what it was asked.
private final class FakeWeb: @unchecked Sendable {
    enum Page: Sendable {
        case data(Data)
        case redirect(String)
        /// These two want the login `me:secret` first.
        case locked(Data)
        case lockedRedirect(String)

        static func text(_ text: String) -> Page { .data(Data(text.utf8)) }
    }

    struct Request: Sendable {
        var url: String
        var cookie: String?
        var userAgent: String?
        var login: String?
    }

    let pages: [String: Page]
    let proxy: ProxySettings
    private let listener: NWListener
    private let lock = NSLock()
    private var received: [Request] = []

    var requests: [Request] { lock.withLock { received } }

    init(_ pages: [String: Page]) async throws {
        self.pages = pages
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: parameters)
        let (states, continuation) = AsyncStream.makeStream(of: NWListener.State.self)
        let connections = ConnectionSink()
        listener.stateUpdateHandler = { continuation.yield($0) }
        listener.newConnectionHandler = { connections.take($0) }
        listener.start(queue: .global())
        waiting: for await state in states {
            switch state {
            case .ready: break waiting
            case .failed(let error), .waiting(let error): throw error
            default: continue
            }
        }
        proxy = ProxySettings(mode: .http, host: "127.0.0.1", port: Int(try #require(listener.port).rawValue))
        connections.handler = { [weak self] in self?.serve($0) }
    }

    deinit { listener.cancel() }

    private func serve(_ connection: NWConnection) {
        connection.start(queue: .global())
        read(connection, Data())
    }

    private func read(_ connection: NWConnection, _ earlier: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            let head = earlier + (data ?? Data())
            if head.range(of: Data("\r\n\r\n".utf8)) != nil {
                self?.answer(connection, String(decoding: head, as: UTF8.self))
            } else if isComplete || error != nil {
                connection.cancel()
            } else {
                self?.read(connection, head)
            }
        }
    }

    private func answer(_ connection: NWConnection, _ head: String) {
        let lines = head.components(separatedBy: "\r\n")
        func header(_ name: String) -> String? {
            lines.first { $0.lowercased().hasPrefix(name.lowercased() + ":") }
                .map { $0.dropFirst(name.count + 1).trimmingCharacters(in: .whitespaces) }
        }
        let url = lines[0].split(separator: " ").dropFirst().first.map(String.init) ?? ""
        let login = header("Authorization").flatMap { Data(base64Encoded: String($0.dropFirst("Basic ".count))) }.map { String(decoding: $0, as: UTF8.self) }
        lock.withLock { received.append(Request(url: url, cookie: header("Cookie"), userAgent: header("User-Agent"), login: login)) }
        var page = pages[url], reply: Data
        switch page {
        case .locked(let body) where login == "me:secret": page = .data(body)
        case .lockedRedirect(let target) where login == "me:secret": page = .redirect(target)
        default: break
        }
        switch page {
        case .data(let body): reply = Data("HTTP/1.1 200 OK\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n".utf8) + body
        case .redirect(let target): reply = Data("HTTP/1.1 302 Found\r\nLocation: \(target)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
        case .locked, .lockedRedirect:
            reply = Data("HTTP/1.1 401 Unauthorized\r\nWWW-Authenticate: Basic realm=\"files\"\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
        case nil: reply = Data("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
        }
        connection.send(content: reply, isComplete: true, completion: .contentProcessed { _ in connection.cancel() })
    }
}

/// Holds connections until the server that answers them is set up.
private final class ConnectionSink: @unchecked Sendable {
    private let lock = NSLock()
    private var early: [NWConnection] = []
    private var current: ((NWConnection) -> Void)?

    var handler: ((NWConnection) -> Void)? {
        get { lock.withLock { current } }
        set {
            let waiting = lock.withLock { () -> [NWConnection] in
                current = newValue
                defer { early = [] }
                return early
            }
            waiting.forEach { newValue?($0) }
        }
    }

    func take(_ connection: NWConnection) {
        let handler = lock.withLock { () -> ((NWConnection) -> Void)? in
            if current == nil { early.append(connection) }
            return current
        }
        handler?(connection)
    }
}
