import Foundation
import NidestreamCore

/// Lets browsers start Nidestream when the extension needs it and the app isn't running, like
/// IDM does: each browser gets a host manifest pointing at this app (see `NativeMessaging`), and
/// when a browser runs it, this executable starts the app in the background, waits until it
/// answers, and says so.
enum NativeHost {
    /// Passed to the app when a browser started it, so it opens no windows.
    static let backgroundArgument = "--background"
    private static let idsKey = "nativeHost.extensionIDs"

    /// Origins seen this launch, so a browser set up while the app runs is registered right away.
    @MainActor private static var seenOrigins: Set<String> = []

    /// Writes the host manifest for every browser on this Mac, pointing at this copy of the app.
    /// Runs at every launch, so moving or updating the app keeps it current.
    static func register() {
        let bundle = Bundle.main.bundleURL
        guard bundle.pathExtension == "app",  // not from `swift run`
              let executable = Bundle.main.executableURL?.resolvingSymlinksInPath().path,
              // A copy opened from the disk image, or one macOS moved to a temporary place, soon disappears.
              !bundle.path.contains("/AppTranslocation/"),
              (try? bundle.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly != true else { return }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let chrome = NativeMessaging.chromeManifest(executable: executable, extensionIDs: Array(extensionIDs))
        let firefox = NativeMessaging.firefoxManifest(executable: executable)
        let folders = NativeMessaging.foldersToRegister { FileManager.default.fileExists(atPath: support.appendingPathComponent($0).path) }
        for target in folders {
            let folder = support.appendingPathComponent(target.path, isDirectory: true)
            let file = folder.appendingPathComponent(NativeMessaging.manifestFileName)
            let content = target.isFirefox ? firefox : chrome
            guard (try? Data(contentsOf: file)) != content else { continue }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? content.write(to: file, options: .atomic)
        }
    }

    /// Chromium extension IDs allowed to start the app: every ID the extension has called from,
    /// plus the one a copy loaded unpacked from Nidestream's own extension folder gets.
    static var extensionIDs: Set<String> {
        var ids = Set(UserDefaults.standard.stringArray(forKey: idsKey) ?? [])
        ids.insert(NativeMessaging.unpackedExtensionID(path: ExtensionInstaller.installedFolder.path))
        return ids
    }

    /// Notes the extension behind a request (its `Origin`, set by the browser), so that browser
    /// can start the app later: Chromium browsers need its ID; Firefox goes by the fixed one.
    @MainActor static func remember(origin: String) {
        guard seenOrigins.insert(origin).inserted else { return }
        if origin.hasPrefix("chrome-extension://") {
            let id = origin.dropFirst("chrome-extension://".count).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if NativeMessaging.isExtensionID(id), !extensionIDs.contains(id) {
                let stored = UserDefaults.standard.stringArray(forKey: idsKey) ?? []
                UserDefaults.standard.set(Array(Set(stored + [id])).sorted(), forKey: idsKey)
            }
        }
        // Also covers a browser installed while the app was running (cheap: unchanged files are skipped).
        register()
    }

    // MARK: - Host mode

    /// The browser started this executable: answer each message, then quit when it closes the pipe.
    static func run() -> Int32 {
        while let message = NativeMessaging.readMessage(from: .standardInput) {
            let request = (try? JSONSerialization.jsonObject(with: message)) as? [String: Any]
            let reply: [String: Any]
            switch request?["type"] as? String {
            case "launch": reply = launch()
            default: reply = ["ok": false, "error": "unknown message"]
            }
            let json = (try? JSONSerialization.data(withJSONObject: reply)) ?? Data("{}".utf8)
            FileHandle.standardOutput.write(NativeMessaging.frame(json))
        }
        return 0
    }

    private static func launch() -> [String: Any] {
        if bridgeAnswers() { return ["ok": true, "started": false] }
        let open = Process()
        open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        // -g: don't bring it in front of the browser.
        open.arguments = ["-g", "-a", Bundle.main.bundleURL.path, "--args", backgroundArgument]
        open.standardOutput = FileHandle.nullDevice
        open.standardError = FileHandle.nullDevice
        do {
            try open.run()
            open.waitUntilExit()
        } catch {
            return ["ok": false, "error": "Couldn't start Nidestream: \(error.localizedDescription)"]
        }
        let deadline = Date().addingTimeInterval(15)
        while Date() < deadline {
            if bridgeAnswers() { return ["ok": true, "started": true] }
            Thread.sleep(forTimeInterval: 0.2)
        }
        return ["ok": false, "error": "Nidestream didn't start in time"]
    }

    private static func bridgeAnswers() -> Bool {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(BrowserBridge.port)/ping")!, timeoutInterval: 1)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let done = DispatchSemaphore(value: 0)
        let answered = LockedFlag()
        URLSession.shared.dataTask(with: request) { _, response, _ in
            answered.set((response as? HTTPURLResponse)?.statusCode == 200)
            done.signal()
        }.resume()
        _ = done.wait(timeout: .now() + 2)
        return answered.value
    }
}

private final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = false
    var value: Bool { lock.withLock { stored } }
    func set(_ value: Bool) { lock.withLock { stored = value } }
}
