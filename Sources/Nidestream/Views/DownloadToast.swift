import AppKit
import NidestreamCore
import Observation
import SwiftUI

/// The small glass pop-up in the top-right corner when a download comes in
/// from the browser. It shows above full-screen apps, needs no notification permission, and goes
/// away by itself; clicking it opens Nidestream. On macOS 26 and later the glass forms and dissolves,
/// rather than the window fading in (fading glass flattens it).
@MainActor
enum DownloadToast {
    private static var panel: NSPanel?
    private static var hideWork: DispatchWorkItem?
    private static let model = ToastModel()

    /// `title` replaces "Downloading", for example "Already downloaded".
    static func show(fileName: String, size: Int64, title: String? = nil) {
        if title == nil, model.visible, model.title == nil { model.names.append(fileName) } else { model.names = [fileName] }
        model.title = title
        model.size = model.names.count == 1 && size > 0 ? size : nil

        let panel = self.panel ?? makePanel()
        self.panel = panel
        let host = panel.contentView as? NSHostingView<ToastView> ?? NSHostingView(rootView: ToastView(model: model) {
            WindowPresenter.showMain(page: model.title == "Already downloaded" ? .finished : .downloads)
            hide()
        })
        panel.contentView = host
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        panel.setFrame(NSRect(x: screen.maxX - size.width - 12, y: screen.maxY - size.height - 8, width: size.width, height: size.height),
                       display: true)
        panel.orderFrontRegardless()
        // Next turn, so the window is on screen before the card arrives.
        DispatchQueue.main.async {
            MainActor.assumeIsolated { withAnimation(animation) { model.visible = true } }
        }
        hideWork?.cancel()
        let work = DispatchWorkItem { MainActor.assumeIsolated { hide() } }
        hideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }

    static func hide() {
        hideWork?.cancel()
        guard model.visible else { return }
        withAnimation(animation) { model.visible = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            MainActor.assumeIsolated {
                if !model.visible { panel?.orderOut(nil) }
            }
        }
    }

    /// Short and plain with Reduce Motion on.
    private static var animation: Animation {
        Mercury.Motion.settle(reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }

    private static func makePanel() -> NSPanel {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        return panel
    }
}

@MainActor @Observable
final class ToastModel {
    var names: [String] = []
    var size: Int64?
    var title: String?
    var visible = false
}

struct ToastView: View {
    let model: ToastModel
    let open: () -> Void

    var body: some View {
        ZStack {
            // An invisible copy keeps the window sized while the real card comes and goes.
            card.hidden()
            if #available(macOS 26.0, *), !Mercury.drawsFrosted {
                GlassEffectContainer {
                    if model.visible {
                        card.glassEffect(.regular.tint(Mercury.glassTint).interactive(), in: .capsule).glassEffectTransition(.materialize)
                    }
                }
            } else if model.visible {
                card.background { GlassPane(shape: Capsule()) }.transition(.opacity)
            }
        }
        .padding(14)
        .tint(Mercury.accent)
    }

    private var card: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApplication.shared.applicationIconImage).resizable().frame(width: 40, height: 40).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(model.names.last ?? "").font(.system(size: 14, weight: .semibold)).foregroundStyle(.primary).lineLimit(1).truncationMode(.middle)
                Text([title, model.size.map(Fmt.bytes)].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(width: 240, alignment: .leading)
        }
        .padding(.leading, 12).padding(.trailing, 24)
        .frame(height: 62)
        .contentShape(.capsule)
        .onTapGesture(perform: open)
        .help("Open Nidestream")
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }

    private var title: String {
        model.title ?? (model.names.count <= 1 ? "Downloading" : "Downloading \(model.names.count) files")
    }
}
