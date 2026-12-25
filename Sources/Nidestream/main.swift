import AppKit
import Mercury
import NidestreamCore

// A browser started this executable as its native messaging host: start the app if needed, then quit.
if NativeMessaging.isHostInvocation(CommandLine.arguments) {
    exit(NativeHost.run())
}
// What AppKit draws itself (alerts, selected text) uses blue, the nearest to Nidestream's accent, rather
// than the colour chosen in System Settings. For Nidestream only: it's set in its own preferences.
UserDefaults.standard.set(4, forKey: "AppleAccentColor")
UserDefaults.standard.removeObject(forKey: "AppleHighlightColor")
// `Nidestream --download <url>` runs a single download in the terminal; otherwise start the app.
if CommandLine.arguments.contains("--download") {
    exit(CommandLineDownload.run(CommandLine.arguments))
}
// Before anything is drawn.
MainActor.assumeIsolated { Mercury.theme = Theme.mercury }
// `Nidestream --render-ui <folder>` draws every screen into PNG files.
if CommandLine.arguments.contains("--render-ui") {
    exit(MainActor.assumeIsolated { UIRender.run(CommandLine.arguments) })
}
// Always dark, whatever the Mac is set to.
MainActor.assumeIsolated { NSApplication.shared.appearance = NSAppearance(named: .darkAqua) }
if #available(macOS 15.0, *) {
    NidestreamAppWithQuietLaunch.main()
} else {
    NidestreamApp.main()
}
