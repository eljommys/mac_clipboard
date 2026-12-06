import AppKit
import ApplicationServices
import Carbon.HIToolbox

/// El permiso de Accesibilidad, que hace falta para pegar directamente: al elegir un elemento del
/// historial, la app lo pone en el portapapeles y pulsa ⌘V por ti en la app en la que estabas.
/// Sin él, el elemento queda en el portapapeles y se pega con ⌘V a mano.
enum Permissions {
    /// `AXIsProcessTrusted` se entera al momento de que se ha dado; `CGPreflightPostEventAccess` solo
    /// responde lo que había al arrancar la app.
    static var canPaste: Bool { AXIsProcessTrusted() || CGPreflightPostEventAccess() }

    /// Pide el permiso: macOS añade la app a la lista de Accesibilidad y muestra su aviso.
    static func request() {
        Diagnostics.log("se pide el permiso de Accesibilidad")
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options) {
            _ = CGRequestPostEventAccess()
        }
    }

    static func openAccessibilitySettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    static func openSpotlightSettings() {
        open("x-apple.systempreferences:com.apple.Spotlight-Settings.extension")
    }

    /// ⌘V, como si se pulsara en el teclado, para la app que está delante.
    static func pressPaste() {
        let source = CGEventSource(stateID: .privateState)
        let command = CGKeyCode(kVK_Command)
        let v = keyCode(for: "v") ?? CGKeyCode(kVK_ANSI_V)
        let events: [(CGKeyCode, Bool, CGEventFlags)] = [
            (command, true, .maskCommand),
            (v, true, .maskCommand),
            (v, false, .maskCommand),
            (command, false, []),
        ]
        for (key, down, flags) in events {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down) else { continue }
            event.flags = flags
            event.post(tap: .cghidEventTap)
        }
    }

    /// La tecla que escribe `character` en la distribución de teclado activa. En QWERTY y en el teclado
    /// español la «v» está en el mismo sitio, pero en Dvorak o AZERTY no.
    private static func keyCode(for character: String) -> CGKeyCode? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data
        return data.withUnsafeBytes { raw -> CGKeyCode? in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            for code in 0..<128 {
                var deadKeys: UInt32 = 0
                var characters = [UniChar](repeating: 0, count: 4)
                var length = 0
                let status = UCKeyTranslate(
                    layout, UInt16(code), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                    OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, characters.count, &length, &characters
                )
                if status == noErr, length > 0, String(utf16CodeUnits: characters, count: length) == character {
                    return CGKeyCode(code)
                }
            }
            return nil
        }
    }

    private static func open(_ string: String) {
        if let url = URL(string: string) { NSWorkspace.shared.open(url) }
    }
}
