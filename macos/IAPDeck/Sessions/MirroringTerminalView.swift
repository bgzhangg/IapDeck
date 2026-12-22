import AppKit
import Darwin
import SwiftTerm

/// Terminal con proceso local que avisa de lo que escribe el usuario, para el mosaico.
///
/// `LocalProcessTerminalView` manda las teclas directas al proceso, sin ningún aviso, así que
/// aquí se une a mano una `TerminalView` con su `LocalProcess`. Las respuestas automáticas del
/// emulador (posición del cursor, tipo de terminal…) van solo a su proceso.
final class MirroringTerminalView: TerminalView, TerminalViewDelegate, LocalProcessDelegate {
    private(set) var process: LocalProcess!
    /// Teclas y texto pegado, ya enviados al proceso propio.
    var onUserInput: (([UInt8]) -> Void)?
    var onTerminated: ((TerminalView, Int32?) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        terminalDelegate = self
        process = LocalProcess(delegate: self, dispatchQueue: .main)
    }

    required init?(coder: NSCoder) { nil }

    // MARK: Entrada

    func send(source: TerminalView, data: ArraySlice<UInt8>) {
        process.send(data: data)
        onUserInput?(Array(data))
    }

    nonisolated override func send(source: Terminal, data: ArraySlice<UInt8>) {
        let bytes = Array(data)
        if Thread.isMainThread {
            MainActor.assumeIsolated { process.send(data: bytes[...]) }
        } else {
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.process.send(data: bytes[...]) }
            }
        }
    }

    // MARK: Proceso (avisa en el hilo principal: `dispatchQueue: .main`)

    nonisolated func dataReceived(slice: ArraySlice<UInt8>) {
        let bytes = Array(slice)
        MainActor.assumeIsolated { feed(byteArray: bytes[...]) }
    }

    nonisolated func processTerminated(_ source: LocalProcess, exitCode: Int32?) {
        MainActor.assumeIsolated { onTerminated?(self, exitCode) }
    }

    nonisolated func getWindowSize() -> winsize {
        MainActor.assumeIsolated { currentWindowSize }
    }

    private var currentWindowSize: winsize {
        let size = terminalDimensions
        return winsize(ws_row: UInt16(size.rows), ws_col: UInt16(size.cols), ws_xpixel: 0, ws_ypixel: 0)
    }

    func sizeChanged(source: TerminalView, newCols: Int, newRows: Int) {
        guard process?.running == true else { return }
        var size = winsize(ws_row: UInt16(newRows), ws_col: UInt16(newCols), ws_xpixel: 0, ws_ypixel: 0)
        _ = process.updateWindowSize(&size)
    }

    // MARK: Resto de avisos

    func clipboardCopy(source: TerminalView, content: Data) {
        guard let text = String(data: content, encoding: .utf8) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func setTerminalTitle(source: TerminalView, title: String) {}
    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}
    func scrolled(source: TerminalView, position: Double) {}
    func rangeChanged(source: TerminalView, startY: Int, endY: Int) {}
}
