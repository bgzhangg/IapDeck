import AppKit
import SwiftUI

/// Intercepta el cierre de la ventana principal para pedir confirmación.
/// SwiftUI no ofrece `windowShouldClose`, así que se intercala un delegado que
/// reenvía todo lo demás al delegado original de SwiftUI.
struct WindowCloseGuard: NSViewRepresentable {
    @MainActor static weak var mainWindow: NSWindow?

    let shouldClose: () -> Bool

    func makeNSView(context: Context) -> GuardView {
        let view = GuardView()
        view.shouldClose = shouldClose
        return view
    }

    func updateNSView(_ view: GuardView, context: Context) {
        view.shouldClose = shouldClose
    }

    final class GuardView: NSView {
        var shouldClose: (() -> Bool)?
        private var proxy: CloseProxy?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, proxy == nil || window.delegate !== proxy else { return }
            WindowCloseGuard.mainWindow = window
            let proxy = CloseProxy(original: window.delegate) { [weak self] in self?.shouldClose?() ?? true }
            self.proxy = proxy
            window.delegate = proxy
        }
    }

    final class CloseProxy: NSObject, NSWindowDelegate {
        weak var original: NSWindowDelegate?
        let shouldClose: () -> Bool

        init(original: NSWindowDelegate?, shouldClose: @escaping () -> Bool) {
            self.original = original
            self.shouldClose = shouldClose
        }

        func windowShouldClose(_ sender: NSWindow) -> Bool {
            guard shouldClose() else { return false }
            return original?.windowShouldClose?(sender) ?? true
        }

        override func responds(to aSelector: Selector!) -> Bool {
            super.responds(to: aSelector) || (original?.responds(to: aSelector) ?? false)
        }

        override func forwardingTarget(for aSelector: Selector!) -> Any? {
            if let original, original.responds(to: aSelector) { return original }
            return super.forwardingTarget(for: aSelector)
        }
    }
}
