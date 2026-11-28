import Foundation
import NidestreamCore

// A browser started this executable as its native messaging host: start the app if needed, then quit.
if NativeMessaging.isHostInvocation(CommandLine.arguments) {
    exit(NativeHost.run())
}
// `Nidestream --download <url>` runs a single download in the terminal; otherwise start the app.
if CommandLine.arguments.contains("--download") {
    exit(CommandLineDownload.run(CommandLine.arguments))
}
// `Nidestream --render-ui <folder>` draws the menu bar widget and dialogs into PNG files.
if CommandLine.arguments.contains("--render-ui") {
    exit(MainActor.assumeIsolated { UIRender.run(CommandLine.arguments) })
}
if #available(macOS 15.0, *) {
    NidestreamAppWithQuietLaunch.main()
} else {
    NidestreamApp.main()
}
