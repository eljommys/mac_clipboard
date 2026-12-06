import AppKit
import Carbon.HIToolbox
import Observation
import SwiftUI

/// Estado del menú del historial: lo que se busca y el elemento elegido.
@Observable
final class HistoryPanelModel {
    let store: HistoryStore
    var query = "" {
        didSet { if query != oldValue { selection = results.first?.id } }
    }
    var selection: UUID?
    /// Cambia cada vez que se abre el menú, para volver a poner el cursor en el buscador.
    var focusToken = 0
    /// Se pega en otra app (hay permiso y se abrió desde otra app) o solo se copia.
    var pastesDirectly = true

    /// Pega (o copia) el elemento; con `andDelete`, además lo quita del historial.
    @ObservationIgnored var onChoose: (_ entry: ClipEntry, _ andDelete: Bool) -> Void = { _, _ in }
    @ObservationIgnored var onOpenSettings: () -> Void = {}

    init(store: HistoryStore) {
        self.store = store
    }

    var results: [ClipEntry] {
        let words = query.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return store.entries }
        return store.entries.filter { entry in
            let haystack = entry.preview + " " + (entry.appName ?? "")
            return words.allSatisfy { haystack.localizedStandardContains($0) }
        }
    }

    func reset() {
        query = ""
        selection = store.entries.first?.id
        focusToken += 1
    }

    func move(_ delta: Int) {
        let list = results
        guard !list.isEmpty else { return }
        let current = list.firstIndex { $0.id == selection } ?? (delta > 0 ? -1 : list.count)
        let next = min(max(current + delta, 0), list.count - 1)
        selection = list[next].id
    }

    func chooseSelected(andDelete: Bool = false) {
        guard let entry = results.first(where: { $0.id == selection }) ?? results.first else { return }
        onChoose(entry, andDelete)
    }

    func choose(at position: Int) {
        let list = results
        guard list.indices.contains(position) else { return }
        onChoose(list[position], false)
    }

    func delete(_ id: UUID?) {
        guard let id else { return }
        let list = results
        let index = list.firstIndex { $0.id == id }
        store.delete(id)
        // La selección pasa al siguiente (o al anterior si era el último).
        let remaining = results
        if let index, !remaining.isEmpty {
            selection = remaining[min(index, remaining.count - 1)].id
        } else {
            selection = remaining.first?.id
        }
    }
}

/// El menú flotante del historial, que se abre donde está el ratón. No activa la app: la app en la que
/// estabas sigue delante, y al elegir algo se pega ahí.
final class HistoryPanel: NSPanel {
    var onClose: (() -> Void)?

    /// Esquina por la que se sujeta el menú: arriba a la izquierda en el ratón (se despliega hacia abajo)
    /// o, si no cabe debajo, abajo a la izquierda (se despliega hacia arriba). Al buscar, la lista
    /// encoge o crece, y el menú se queda pegado al ratón.
    private var anchor: (point: CGPoint, growsDown: Bool)?

    init(contentViewController: NSViewController) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: HistoryView.width, height: 300),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        self.contentViewController = contentViewController
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isMovableByWindowBackground = false
    }

    override var canBecomeKey: Bool { true }

    func anchor(at point: CGPoint, growsDown: Bool) {
        anchor = (point, growsDown)
        setFrame(frame, display: false)
    }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        var rect = frameRect
        if let anchor {
            rect.origin.x = anchor.point.x
            rect.origin.y = anchor.growsDown ? anchor.point.y - rect.height : anchor.point.y
        }
        super.setFrame(rect, display: flag)
    }

    override func cancelOperation(_ sender: Any?) {
        close()
    }

    override func resignKey() {
        super.resignKey()
        // Clic en otra ventana: se cierra, como un menú.
        close()
    }

    override func close() {
        guard isVisible else { return }
        super.close()
        onClose?()
    }
}

/// Abre, maneja con el teclado y cierra el menú del historial.
final class HistoryPanelController {
    let model: HistoryPanelModel
    private lazy var panel: HistoryPanel = {
        let controller = NSHostingController(rootView: HistoryView(model: model))
        controller.sizingOptions = .preferredContentSize
        let panel = HistoryPanel(contentViewController: controller)
        panel.onClose = { [weak self] in self?.didClose() }
        return panel
    }()
    private var keyMonitor: Any?
    private var clickMonitor: Any?
    /// La app que estaba delante al abrir el historial: ahí se pega.
    private var targetApp: NSRunningApplication?

    var isShown: Bool { panel.isVisible }
    /// Abre la ventana de ajustes (el icono de la barra de menús puede estar oculto).
    var onOpenSettings: () -> Void = {}

    init(store: HistoryStore) {
        model = HistoryPanelModel(store: store)
        model.onChoose = { [weak self] entry, andDelete in self?.choose(entry, andDelete: andDelete) }
        model.onOpenSettings = { [weak self] in
            self?.panel.close()
            DispatchQueue.main.async { self?.onOpenSettings() }
        }
    }

    func toggle() {
        isShown ? panel.close() : show()
    }

    func show() {
        let front = NSWorkspace.shared.frontmostApplication
        targetApp = front?.processIdentifier == getpid() ? nil : front
        model.pastesDirectly = targetApp != nil && Permissions.canPaste
        model.reset()

        // Donde está el ratón, como un menú contextual, para que quede cerca. Si no cabe debajo, se abre
        // hacia arriba; si no cabe a la derecha, se pega al borde de la pantalla.
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main ?? NSScreen.screens[0]
        let visible = screen.visibleFrame
        let tallest = HistoryView.maxListHeight + 90   // lista entera, buscador y pie
        let growsDown = mouse.y - visible.minY >= tallest || mouse.y - visible.minY >= visible.maxY - mouse.y
        let x = min(max(mouse.x + 2, visible.minX + 4), visible.maxX - HistoryView.width - 4)
        let y = growsDown ? min(mouse.y - 2, visible.maxY - 4) : max(mouse.y + 2, visible.minY + 4)
        panel.contentViewController?.view.layoutSubtreeIfNeeded()
        if let size = panel.contentViewController?.view.fittingSize { panel.setContentSize(size) }
        panel.anchor(at: CGPoint(x: x, y: y), growsDown: growsDown)
        panel.makeKeyAndOrderFront(nil)
        installMonitors()
        Diagnostics.log("historial: abierto junto al ratón (\(model.store.entries.count) elementos, pegar en \(targetApp?.localizedName ?? "ninguna app"))")
    }

    private func didClose() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        keyMonitor = nil
        clickMonitor = nil
    }

    private func choose(_ entry: ClipEntry, andDelete: Bool) {
        let store = model.store
        let target = targetApp
        let paste = model.pastesDirectly
        panel.close()
        store.copyToPasteboard(entry)
        // «Pegar y borrar»: el contenido ya está en el portapapeles (para el ⌘V), y del historial se quita.
        if andDelete { store.delete(entry.id) }
        guard paste, let target, !target.isTerminated else { return }
        // La app de antes recupera el teclado al cerrarse el menú; un instante después, ⌘V.
        target.activate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            Permissions.pressPaste()
        }
    }

    private func installMonitors() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.panel else { return event }
            return self.handle(event) ? nil : event
        }
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] _ in
            self?.panel.close()
        }
    }

    /// Teclas del menú. Devuelve `true` si la pulsación ya está atendida.
    private func handle(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        switch Int(event.keyCode) {
        case kVK_Escape:
            panel.close()
        case kVK_DownArrow:
            model.move(flags.contains(.command) ? 1_000 : 1)
        case kVK_UpArrow:
            model.move(flags.contains(.command) ? -1_000 : -1)
        case kVK_PageDown:
            model.move(8)
        case kVK_PageUp:
            model.move(-8)
        case kVK_Return, kVK_ANSI_KeypadEnter:
            // Con ⌥ solo se copia, sin pegar. Con ⇧, se pega y se borra del historial.
            if flags.contains(.option) { model.pastesDirectly = false }
            model.chooseSelected(andDelete: flags.contains(.shift))
        case kVK_Delete where flags == .command, kVK_ForwardDelete where model.query.isEmpty:
            model.delete(model.selection)
        default:
            // ⌘1 … ⌘9: pegar ese elemento directamente.
            if flags == .command, let digit = Self.digitKeys.firstIndex(of: Int(event.keyCode)) {
                model.choose(at: digit)
                return true
            }
            return false
        }
        return true
    }

    private static let digitKeys = [
        kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9,
    ]
}
