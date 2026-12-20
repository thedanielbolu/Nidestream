import CoreServices
import Foundation

/// Token bucket shared by every connection it throttles. A rate of 0 means unlimited.
public final class RateLimiter: @unchecked Sendable {
    private let lock = NSLock()
    private var rate: Double
    private var tokens: Double
    private var lastRefill: TimeInterval

    public init(bytesPerSecond: Int = 0) {
        rate = Double(max(0, bytesPerSecond))
        tokens = rate / 4
        lastRefill = ProcessInfo.processInfo.systemUptime
    }

    public var bytesPerSecond: Int {
        get { lock.withLock { Int(rate) } }
        set {
            lock.withLock {
                rate = Double(max(0, newValue))
                tokens = min(tokens, rate / 4)
            }
        }
    }

    /// Records `count` received bytes and returns how long the caller should pause reading.
    public func consume(_ count: Int) -> TimeInterval {
        lock.withLock {
            guard rate > 0 else { return 0 }
            let now = ProcessInfo.processInfo.systemUptime
            tokens = min(rate / 4, tokens + (now - lastRefill) * rate)
            lastRefill = now
            tokens -= Double(count)
            return tokens >= 0 ? 0 : -tokens / rate
        }
    }
}

public struct ProxySettings: Codable, Sendable, Equatable {
    public enum Mode: String, Codable, Sendable, CaseIterable {
        case system, none, http, socks
    }

    public var mode: Mode = .system
    public var host = ""
    public var port = 8080

    public init(mode: Mode = .system, host: String = "", port: Int = 8080) {
        self.mode = mode
        self.host = host
        self.port = port
    }

    public static let system = ProxySettings()

    public func apply(to configuration: URLSessionConfiguration) {
        switch mode {
        case .system:
            break
        case .none:
            configuration.connectionProxyDictionary = [:]
        case .http:
            configuration.connectionProxyDictionary = [
                kCFNetworkProxiesHTTPEnable as String: 1,
                kCFNetworkProxiesHTTPProxy as String: host,
                kCFNetworkProxiesHTTPPort as String: port,
                kCFNetworkProxiesHTTPSEnable as String: 1,
                kCFNetworkProxiesHTTPSProxy as String: host,
                kCFNetworkProxiesHTTPSPort as String: port,
            ]
        case .socks:
            configuration.connectionProxyDictionary = [
                kCFNetworkProxiesSOCKSEnable as String: 1,
                kCFNetworkProxiesSOCKSProxy as String: host,
                kCFNetworkProxiesSOCKSPort as String: port,
            ]
        }
    }
}

public enum FileUtils {
    public static let partSuffix = ".nidestream"

    /// Returns `name`, or `name (1)`, `name (2)`… whichever is free in `directory`.
    /// `taken` holds lowercased names already claimed by other downloads. With `checkDisk` false
    /// only `taken` is consulted, for the main thread: a USB drive can take seconds to answer.
    public static func uniqueName(_ name: String, in directory: URL, taken: Set<String> = [], checkPartFiles: Bool = true,
                                  checkDisk: Bool = true) -> String {
        let fm = FileManager.default
        func isFree(_ candidate: String) -> Bool {
            if taken.contains(candidate.lowercased()) { return false }
            guard checkDisk else { return true }
            if fm.fileExists(atPath: directory.appendingPathComponent(candidate).path) { return false }
            if checkPartFiles, fm.fileExists(atPath: directory.appendingPathComponent(candidate + partSuffix).path) { return false }
            return true
        }
        if isFree(name) { return name }
        let ext = (name as NSString).pathExtension
        let base = (name as NSString).deletingPathExtension
        var index = 1
        while true {
            let candidate = ext.isEmpty ? "\(base) (\(index))" : "\(base) (\(index)).\(ext)"
            if isFree(candidate) { return candidate }
            index += 1
        }
    }

    /// Tags a finished file like Safari does: "Where from" metadata, plus the quarantine flag so
    /// Gatekeeper and XProtect check apps and disk images the first time they're opened.
    public static func markAsDownloaded(_ file: URL, from source: URL, referrer: String?, agentName: String) {
        var origins = [source.absoluteString]
        if let referrer, !referrer.isEmpty { origins.append(referrer) }
        if let data = try? PropertyListSerialization.data(fromPropertyList: origins, format: .binary, options: 0) {
            _ = data.withUnsafeBytes { buffer in
                setxattr(file.path, "com.apple.metadata:kMDItemWhereFroms", buffer.baseAddress, buffer.count, 0, 0)
            }
        }
        var properties: [String: Any] = [
            kLSQuarantineTypeKey as String: kLSQuarantineTypeWebDownload as String,
            kLSQuarantineAgentNameKey as String: agentName,
            kLSQuarantineDataURLKey as String: source,
        ]
        if let referrer, let origin = URL(string: referrer) {
            properties[kLSQuarantineOriginURLKey as String] = origin
        }
        try? (file as NSURL).setResourceValue(properties, forKey: .quarantinePropertiesKey)
    }

    /// Free space on the drive holding `directory`. "Important usage" also counts space macOS can
    /// free up (caches, purgeable files), but drives it doesn't manage, such as FAT32 and exFAT
    /// USB drives, report 0 for it; their plain free space is the real figure.
    public static func availableCapacity(at directory: URL) -> Int64? {
        let values = try? directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        if let important = values?.volumeAvailableCapacityForImportantUsage, important > 0 { return important }
        return values?.volumeAvailableCapacity.map(Int64.init)
    }

    /// The largest file the drive holding `directory` can store: 4 GB minus one byte on FAT32.
    public static func maximumFileSize(at directory: URL) -> Int64? {
        (try? directory.resourceValues(forKeys: [.volumeMaximumFileSizeKey]))?.volumeMaximumFileSize.map(Int64.init)
    }

    /// Bytes a download still needs on its drive. The part file may already take more than the
    /// bytes received: FAT32 and exFAT drives reserve its whole size as soon as it's created.
    public static func spaceNeeded(totalBytes: Int64, receivedBytes: Int64, partFile: URL) -> Int64 {
        let allocated = (try? partFile.resourceValues(forKeys: [.totalFileAllocatedSizeKey]))?.totalFileAllocatedSize ?? 0
        return max(0, totalBytes - max(receivedBytes, Int64(allocated)))
    }

    /// The name of the external drive `directory` is on, when that drive isn't connected.
    public static func disconnectedVolume(for directory: URL) -> String? {
        let parts = directory.standardizedFileURL.pathComponents
        guard parts.count >= 3, parts[0] == "/", parts[1] == "Volumes" else { return nil }
        return FileManager.default.fileExists(atPath: "/Volumes/" + parts[2]) ? nil : parts[2]
    }
}

/// Keeps a download's cookies on their own site when a server redirects, and answers HTTP auth
/// challenges from that site with its username/password, if it has one.
public final class RequestDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let source: URL
    private let headers: [String: String]
    private let credential: URLCredential?

    /// `headers` are the download's own, and `source` the address their cookies and the login are for.
    public init(source: URL, headers: [String: String], credential: URLCredential? = nil) {
        self.source = source
        self.headers = headers
        self.credential = credential
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                           newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(CookieScope(source).redirected(request, headers: headers))
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                           completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let login = Self.login(credential, for: source, answering: challenge)
        completionHandler(login == nil ? .performDefaultHandling : .useCredential, login)
    }

    /// `credential`, if `challenge` asks for a password, for the first time, on the website of `source`.
    /// After a redirect it can be any server that asks.
    static func login(_ credential: URLCredential?, for source: URL, answering challenge: URLAuthenticationChallenge) -> URLCredential? {
        guard acceptsPassword(challenge), challenge.previousFailureCount == 0, CookieScope(source).covers(challenge.protectionSpace) else { return nil }
        return credential
    }

    func error(for response: HTTPURLResponse) -> DownloadError { Self.error(for: response, source: source, credential: credential) }

    /// What to report for an answer that isn't the file.
    static func error(for response: HTTPURLResponse, source: URL, credential: URLCredential?) -> DownloadError {
        if response.statusCode == 401, credential != nil, let url = response.url, !CookieScope(source).covers(url) {
            return .loginNotSent("\(url.scheme ?? "http")://\(url.host ?? "")")
        }
        return .http(response.statusCode)
    }

    private static func acceptsPassword(_ challenge: URLAuthenticationChallenge) -> Bool {
        let method = challenge.protectionSpace.authenticationMethod
        return [NSURLAuthenticationMethodHTTPBasic, NSURLAuthenticationMethodHTTPDigest, NSURLAuthenticationMethodNTLM,
                NSURLAuthenticationMethodNegotiate, NSURLAuthenticationMethodDefault].contains(method)
    }
}

/// Events every download engine reports, always delivered in order from one queue.
public enum RunnerEvent: Sendable {
    case progress(DownloadProgress)
    /// Reserving the file's full size on disk started (true) or ended (false). Instant on APFS,
    /// but FAT32 drives write zeros over the whole file first, which can take a minute.
    case preparing(Bool)
    case processing
    case finished(RunnerResult, DownloadProgress)
}

public enum RunnerResult: Sendable, Equatable {
    /// `outputs` lists finished files in a work directory; empty means the `.nidestream` file is the result.
    case completed(outputs: [URL])
    case stopped
    case failed(String)
}

public struct DownloadProgress: Sendable {
    public var receivedBytes: Int64
    public var totalBytes: Int64
    public var segments: [Segment]?
    public var activeSegments: [Int]
    public var resumable: Bool
    public var partsDone: Int?
    public var partsTotal: Int?
    /// The segments as far as their data is known to be on the drive: what to keep for resuming.
    public var savedSegments: [Segment]?

    public init(receivedBytes: Int64, totalBytes: Int64, segments: [Segment]?, activeSegments: [Int], resumable: Bool,
                partsDone: Int? = nil, partsTotal: Int? = nil, savedSegments: [Segment]? = nil) {
        self.receivedBytes = receivedBytes
        self.totalBytes = totalBytes
        self.segments = segments
        self.activeSegments = activeSegments
        self.resumable = resumable
        self.partsDone = partsDone
        self.partsTotal = partsTotal
        self.savedSegments = savedSegments
    }

    public var connections: Int { activeSegments.count }
}

public protocol DownloadRunner: AnyObject, Sendable {
    func start()
    /// Pauses: closes connections and reports `.finished(.stopped, …)` with the final state.
    func stop()
}

func isRetryable(_ error: Error) -> Bool {
    if let error = error as? DownloadError {
        switch error {
        case .http(let code): return code == 408 || code == 429 || code >= 500
        case .invalidResponse, .incomplete: return true
        default: return false
        }
    }
    if let error = error as? URLError {
        switch error.code {
        case .badURL, .unsupportedURL, .userAuthenticationRequired, .userCancelledAuthentication,
             .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateNotYetValid,
             .serverCertificateHasUnknownRoot, .clientCertificateRejected, .clientCertificateRequired,
             .appTransportSecurityRequiresSecureConnection, .fileDoesNotExist, .noPermissionsToReadFile,
             .dataLengthExceedsMaximum, .cancelled:
            return false
        default:
            return true
        }
    }
    return true
}

func describe(_ error: Error) -> String {
    (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
}
