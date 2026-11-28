import CryptoKit
import Foundation

/// Native messaging: how the browser extension starts Nidestream when it isn't running. A browser
/// runs the program named in a small "host manifest" file in its folder and talks to it over
/// stdin/stdout, each JSON message preceded by its length (4 bytes, native byte order). The
/// browser only lets the extensions listed in the manifest do this.
public enum NativeMessaging {
    public static let hostName = "app.nidestream.host"
    public static let manifestFileName = hostName + ".json"
    /// The extension's ID in Firefox (its manifest's gecko ID).
    public static let firefoxExtensionID = "integration@nidestream.app"

    /// A folder some browser reads host manifests from, under ~/Library/Application Support.
    public struct ManifestFolder: Sendable {
        public let path: String
        public let isFirefox: Bool
        /// Folders whose presence shows a browser that reads this one is installed. The manifest
        /// folder itself may not exist yet: Firefox never creates Mozilla/, for example.
        public let browsers: [String]
    }

    public static let manifestFolders: [ManifestFolder] = [
        // Brave and Opera on the Mac read Chrome's folder (Brave from its source; Opera per its developers).
        ManifestFolder(path: "Google/Chrome/NativeMessagingHosts", isFirefox: false,
                       browsers: ["Google/Chrome", "BraveSoftware/Brave-Browser", "BraveSoftware/Brave-Browser-Beta",
                                  "BraveSoftware/Brave-Browser-Nightly", "com.operasoftware.Opera", "com.operasoftware.OperaGX"]),
        ManifestFolder(path: "Google/Chrome Beta/NativeMessagingHosts", isFirefox: false, browsers: ["Google/Chrome Beta"]),
        ManifestFolder(path: "Google/Chrome Dev/NativeMessagingHosts", isFirefox: false, browsers: ["Google/Chrome Dev"]),
        ManifestFolder(path: "Google/Chrome Canary/NativeMessagingHosts", isFirefox: false, browsers: ["Google/Chrome Canary"]),
        ManifestFolder(path: "Chromium/NativeMessagingHosts", isFirefox: false, browsers: ["Chromium"]),
        // Brave's and Opera's own folders too, in case a version reads them.
        ManifestFolder(path: "BraveSoftware/Brave-Browser/NativeMessagingHosts", isFirefox: false, browsers: ["BraveSoftware/Brave-Browser"]),
        ManifestFolder(path: "com.operasoftware.Opera/NativeMessagingHosts", isFirefox: false, browsers: ["com.operasoftware.Opera"]),
        ManifestFolder(path: "Microsoft Edge/NativeMessagingHosts", isFirefox: false, browsers: ["Microsoft Edge"]),
        ManifestFolder(path: "Microsoft Edge Beta/NativeMessagingHosts", isFirefox: false, browsers: ["Microsoft Edge Beta"]),
        ManifestFolder(path: "Microsoft Edge Dev/NativeMessagingHosts", isFirefox: false, browsers: ["Microsoft Edge Dev"]),
        ManifestFolder(path: "Microsoft Edge Canary/NativeMessagingHosts", isFirefox: false, browsers: ["Microsoft Edge Canary"]),
        ManifestFolder(path: "Vivaldi/NativeMessagingHosts", isFirefox: false, browsers: ["Vivaldi"]),
        ManifestFolder(path: "Arc/User Data/NativeMessagingHosts", isFirefox: false, browsers: ["Arc/User Data"]),
        // Every Firefox channel, and LibreWolf as a fallback, read Mozilla/ (Firefox keeps its data in Firefox/).
        ManifestFolder(path: "Mozilla/NativeMessagingHosts", isFirefox: true, browsers: ["Firefox", "Mozilla", "LibreWolf", "librewolf", "zen"]),
        ManifestFolder(path: "Waterfox/NativeMessagingHosts", isFirefox: true, browsers: ["Waterfox"]),
        ManifestFolder(path: "zen/NativeMessagingHosts", isFirefox: true, browsers: ["zen"]),
    ]

    /// The manifest folders to write, given which folders exist under Application Support.
    public static func foldersToRegister(where exists: (String) -> Bool) -> [ManifestFolder] {
        manifestFolders.filter { $0.browsers.contains(where: exists) }
    }

    /// Whether a browser started this program as the host: Chromium browsers pass the calling
    /// extension's origin, Firefox passes the manifest's path and the extension's ID.
    public static func isHostInvocation(_ arguments: [String]) -> Bool {
        let given = arguments.dropFirst()
        return given.contains { $0.hasPrefix("chrome-extension://") } || given.contains(firefoxExtensionID)
    }

    /// A Chromium extension ID: 32 letters from a to p.
    public static func isExtensionID(_ text: String) -> Bool {
        text.count == 32 && text.allSatisfy { ("a"..."p").contains($0) }
    }

    /// The ID Chromium gives an extension loaded unpacked from `path`: the first 16 bytes of the
    /// path's SHA-256, written with the letters a to p instead of hex digits.
    public static func unpackedExtensionID(path: String) -> String {
        let digest = SHA256.hash(data: Data(path.utf8))
        let letters = Array("abcdefghijklmnop")
        return digest.prefix(16).map { "\(letters[Int($0 >> 4)])\(letters[Int($0 & 0x0F)])" }.joined()
    }

    public static func chromeManifest(executable: String, extensionIDs: [String]) -> Data {
        encode([
            "name": hostName,
            "description": "Starts Nidestream when the browser extension needs it",
            "path": executable,
            "type": "stdio",
            "allowed_origins": extensionIDs.sorted().map { "chrome-extension://\($0)/" },
        ])
    }

    public static func firefoxManifest(executable: String) -> Data {
        encode([
            "name": hostName,
            "description": "Starts Nidestream when the browser extension needs it",
            "path": executable,
            "type": "stdio",
            "allowed_extensions": [firefoxExtensionID],
        ])
    }

    /// One message as the browser expects it: its length, then the JSON.
    public static func frame(_ json: Data) -> Data {
        var length = UInt32(json.count)
        return Data(bytes: &length, count: 4) + json
    }

    /// Reads the next message, or nil once the browser closes the pipe.
    public static func readMessage(from handle: FileHandle) -> Data? {
        guard let header = read(handle, count: 4), header.count == 4 else { return nil }
        let length = header.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        guard length <= 1 << 20 else { return nil }  // browsers send at most 4 GB; we expect a few bytes
        return read(handle, count: Int(length))
    }

    private static func read(_ handle: FileHandle, count: Int) -> Data? {
        var data = Data()
        while data.count < count {
            guard let chunk = try? handle.read(upToCount: count - data.count), !chunk.isEmpty else { return nil }
            data += chunk
        }
        return data
    }

    private static func encode(_ object: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
    }
}
