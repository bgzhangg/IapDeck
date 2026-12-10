import AppKit

/// Copia la contraseña RDP al portapapeles marcada como oculta y la borra pasado un
/// tiempo, solo si nadie ha copiado otra cosa desde entonces.
@MainActor
public final class PasswordClipboard {
    static let concealedType = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")

    private let pasteboard: NSPasteboard
    private let clearAfter: TimeInterval
    private var pendingClear: DispatchWorkItem?
    private var written: Int?

    public init(pasteboard: NSPasteboard = .general, clearAfter: TimeInterval = 30) {
        self.pasteboard = pasteboard
        self.clearAfter = clearAfter
    }

    public func copy(_ password: String) {
        // Solo en este Mac: que no viaje por el portapapeles universal a otros dispositivos.
        pasteboard.prepareForNewContents(with: .currentHostOnly)
        pasteboard.setString(password, forType: .string)
        // Los gestores de portapapeles no guardan lo marcado con este tipo.
        pasteboard.setString("", forType: Self.concealedType)
        let written = pasteboard.changeCount
        self.written = written
        pendingClear?.cancel()
        let pasteboard = self.pasteboard
        let item = DispatchWorkItem {
            if pasteboard.changeCount == written {
                pasteboard.clearContents()
            }
        }
        pendingClear = item
        DispatchQueue.main.asyncAfter(deadline: .now() + clearAfter, execute: item)
    }

    /// Borra ya la contraseña (p. ej. al salir), si el portapapeles sigue teniendo lo que puso IAP Deck.
    public func clearNow() {
        pendingClear?.cancel()
        pendingClear = nil
        if let written, pasteboard.changeCount == written {
            pasteboard.clearContents()
        }
        written = nil
    }
}
