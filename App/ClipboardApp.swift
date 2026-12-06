import AppKit
import Carbon
import Observation
import SwiftUI

@main
enum ClipboardMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}

/// Lo que la ventana necesita saber del sistema. Se relee al abrirla y, mientras está abierta, cada poco,
/// porque el usuario puede cambiarlo en Ajustes del Sistema en cualquier momento.
@Observable
final class SystemState {
    /// El icono de la barra de menús está escondido detrás de la cámara (o fuera de la pantalla).
    /// No cuenta cuando lo ha ocultado el usuario.
    var isIconHidden = false
    /// Hay permiso de Accesibilidad para pegar directamente lo que se elige en el historial.
    var canPaste = false
    /// Se llama cuando el usuario acaba de dar el permiso de Accesibilidad con la app en marcha.
    @ObservationIgnored var onPermissionGranted: (() -> Void)?
    @ObservationIgnored private var hasChecked = false

    func refresh() {
        let keys = Permissions.canPaste
        let justGranted = hasChecked && keys && !canPaste
        hasChecked = true
        if keys != canPaste { canPaste = keys }
        if justGranted { onPermissionGranted?() }
    }
}

/// Mostrar u ocultar el icono de la barra de menús. Oculto no ocupa sitio: la app se abre con el atajo,
/// con el control «Portapapeles» de la barra de menús o del Centro de Control, o abriendo la app otra vez.
@Observable
final class MenuBarIcon {
    static let shared = MenuBarIcon()
    private(set) var isShown: Bool
    @ObservationIgnored var onChange: (Bool) -> Void = { _ in }
    @ObservationIgnored private let key = "showsMenuBarIcon"

    private init() {
        isShown = UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }

    func set(_ shown: Bool) {
        guard shown != isShown else { return }
        isShown = shown
        UserDefaults.standard.set(shown, forKey: key)
        Diagnostics.log("icono de la barra de menús: \(shown ? "visible" : "oculto por el usuario")")
        onChange(shown)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let state = SystemState()
    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var panel: FloatingPanel?
    private var refreshTimer: Timer?
    private var permissionTimer: Timer?
    private lazy var history = HistoryPanelController(store: HistoryStore.shared)
    private var iconObservers: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if let index = CommandLine.arguments.firstIndex(of: "--selftest") {
            SelfTest.run(arguments: Array(CommandLine.arguments.dropFirst(index + 1)), delegate: self)
            return
        }
        #endif

        // Una sola copia en marcha, registro técnico y vigilancia de macOS («siempre abierto»).
        let proceed = AppLifecycle.shared.startUp(
            onShow: { [weak self] in self?.showWindow() },
            onShutdown: {}
        )
        guard proceed else { exit(0) }
        // macOS solo deja usar el permiso de Accesibilidad a las copias que arrancan con él: si se da con la
        // app en marcha, se reinicia sola (y vuelve a mostrar su ventana, que ya lo marca como listo).
        state.onPermissionGranted = {
            UserDefaults.standard.set(true, forKey: Preferences.showWindowAfterRelaunch)
            UserDefaults.standard.synchronize()
            AppLifecycle.shared.relaunch(reason: "se acaba de dar el permiso de Accesibilidad")
        }
        state.refresh()
        watchPermission()
        Diagnostics.log("Accesibilidad (pegar directamente): \(state.canPaste ? "sí" : "no")")
        HistoryStore.shared.start()
        setUpStatusItem()
        MenuBarIcon.shared.onChange = { [weak self] shown in
            guard let self else { return }
            // La ventana colgaba del icono que se va a ocultar: se vuelve a abrir como panel flotante.
            let reopen = !shown && self.popover.isShown
            if reopen { self.popover.close() }
            self.statusItem?.isVisible = shown
            self.updateIconVisibility()
            if reopen { DispatchQueue.main.async { self.showWindow() } }
        }
        // El control «Portapapeles» de la barra de menús o del Centro de Control hace lo mismo que el icono.
        SharedSettings.observe(SharedSettings.openWindowRequest) { [weak self] in
            guard let self else { return }
            // Pulsar el control con la ventana abierta es un clic fuera: la ventana ya se ha cerrado sola
            // y el control solo quería cerrarla. No se vuelve a abrir.
            if !self.isWindowShown, Date().timeIntervalSince(self.lastWindowClose) < 0.7 { return }
            Diagnostics.log("control: \(self.isWindowShown ? "cerrar" : "abrir") la ventana")
            self.isWindowShown ? self.hideWindow() : self.showWindow(belowMouse: true)
        }
        history.onOpenSettings = { [weak self] in self?.showWindow() }
        setUpPopover()
        HotKeySettings.shared.activate { [weak self] in self?.openHistory() }
        ScreenshotWatcher.shared.start()

        // Se mira la posición del icono cuando macOS ya ha colocado la barra de menús.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self else { return }
            self.updateIconVisibility()
            let firstTime = !UserDefaults.standard.bool(forKey: Preferences.hasSeenWelcome)
            let hiddenNoticeNotShown = self.state.isIconHidden
                && !UserDefaults.standard.bool(forKey: Preferences.hasSeenHiddenIconNotice)
            // Se abre sola la primera vez, y también la primera vez que el icono queda escondido,
            // para que se sepa cómo llegar a ella.
            let afterRelaunch = UserDefaults.standard.bool(forKey: Preferences.showWindowAfterRelaunch)
            UserDefaults.standard.removeObject(forKey: Preferences.showWindowAfterRelaunch)
            if firstTime || hiddenNoticeNotShown || afterRelaunch {
                UserDefaults.standard.set(true, forKey: Preferences.hasSeenHiddenIconNotice)
                self.showWindow()
            }
        }
    }

    /// Abrir la app otra vez (Launchpad, Spotlight, Finder) muestra su ventana.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        HistoryStore.shared.flush()
        // Solo «Salir del portapapeles» (o apagar el Mac) termina con 0. Cualquier otro cierre termina
        // con 1, y macOS reabre la app si «siempre abierto» está activo.
        let code = AppLifecycle.shared.exitCodeForTermination()
        if code != 0 { exit(code) }
    }

    /// Mientras falte el permiso se mira cada 2 s: el usuario lo da en Ajustes del Sistema, normalmente
    /// con la ventana de la app ya cerrada.
    private func watchPermission() {
        guard !state.canPaste, permissionTimer == nil else { return }
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            self.state.refresh()
            if self.state.canPaste {
                timer.invalidate()
                self.permissionTimer = nil
            }
        }
        timer.tolerance = 0.5
        RunLoop.main.add(timer, forMode: .common)
        permissionTimer = timer
    }

    // MARK: El atajo

    /// ⇧⌘V: abre (o cierra) el menú del historial junto al ratón.
    func openHistory() {
        hideWindow()
        if history.isShown { Diagnostics.log("atajo: se cierra el historial") }
        history.toggle()
    }

    // MARK: Barra de menús

    private static let statusItemName = "com.rackslabs.clipboard.statusitem"

    func setUpStatusItem() {
        // macOS coloca los iconos nuevos a la izquierda del todo; con la barra llena, en un Mac con notch
        // eso es detrás de la cámara. La primera vez se coloca a la derecha, junto al Centro de Control,
        // que nunca queda tapado. Si el usuario lo mueve (⌘ + arrastrar), macOS guarda su posición.
        let positionKey = "NSStatusItem Preferred Position \(Self.statusItemName)"
        if UserDefaults.standard.object(forKey: positionKey) == nil {
            UserDefaults.standard.set(250.0, forKey: positionKey)
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            let image = NSImage(
                systemSymbolName: "doc.on.clipboard",
                accessibilityDescription: String(localized: "Portapapeles")
            )
            image?.isTemplate = true
            button.image = image
            button.toolTip = String(localized: "Portapapeles")
            button.target = self
            button.action = #selector(toggleFromIcon)
            // Clic derecho (o ⌃ + clic): menú rápido para activar o pausar el historial.
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        item.behavior = []
        item.autosaveName = Self.statusItemName
        statusItem = item
        item.isVisible = MenuBarIcon.shared.isShown
        trackPause()

        // La barra se recoloca al abrir o cerrar otras apps con icono, o al cambiar de pantalla.
        if let window = item.button?.window {
            let center = NotificationCenter.default
            iconObservers = [
                center.addObserver(forName: NSWindow.didMoveNotification, object: window, queue: .main) { [weak self] _ in
                    self?.updateIconVisibility()
                },
                center.addObserver(forName: NSWindow.didChangeScreenNotification, object: window, queue: .main) { [weak self] _ in
                    self?.updateIconVisibility()
                },
                center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
                    self?.updateIconVisibility()
                },
            ]
        }
    }

    private var lastLoggedIconState: String?
    private var iconLogWork: DispatchWorkItem?

    private func updateIconVisibility() {
        let hidden = MenuBarIcon.shared.isShown && StatusItemPlacement.isHidden(statusItem?.button)
        if state.isIconHidden != hidden {
            state.isIconHidden = hidden
        }
        // Registro: ayuda a distinguir «la app se cerró» de «el icono está escondido tras la cámara».
        // Se anota cuando el estado lleva un segundo estable (al colocarse, macOS lo mueve varias veces).
        iconLogWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let hidden = StatusItemPlacement.isHidden(self.statusItem?.button)
            let x = self.statusItem?.button?.window.map { Int($0.frame.midX) }
            let state = !MenuBarIcon.shared.isShown
                ? "icono oculto por el usuario"
                : hidden
                ? "icono oculto (tras la cámara o fuera de pantalla), x=\(x.map(String.init) ?? "?")"
                : "icono visible, x=\(x.map(String.init) ?? "?")"
            if state != self.lastLoggedIconState {
                self.lastLoggedIconState = state
                Diagnostics.log(state)
            }
        }
        iconLogWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    func setUpPopover() {
        popover.contentViewController = makeHostingController(inPanel: false)
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
    }

    func makeHostingController(inPanel: Bool) -> NSViewController {
        let root = ClipboardWindow(state: state) { [weak self] in self?.openHistory() }
        guard inPanel else {
            let controller = NSHostingController(rootView: root)
            controller.sizingOptions = .preferredContentSize
            return controller
        }
        // El panel no tiene el fondo del globo del sistema: se le pone el mismo material.
        let controller = NSHostingController(rootView: root
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)))
        controller.sizingOptions = .preferredContentSize
        return controller
    }

    // MARK: Mostrar y ocultar

    @objc private func toggleFromIcon() {
        if let event = NSApp.currentEvent,
           event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showQuickMenu()
            return
        }
        isWindowShown ? hideWindow() : showWindow()
    }

    /// Menú del clic derecho: lo justo para no tener que abrir la ventana.
    private func showQuickMenu() {
        guard let button = statusItem?.button else { return }
        hideWindow()
        let store = HistoryStore.shared
        let menu = NSMenu()
        let recording = NSMenuItem(title: String(localized: "Guardar lo que copio"), action: #selector(toggleRecording), keyEquivalent: "")
        recording.state = store.isPaused ? .off : .on
        recording.target = self
        menu.addItem(recording)
        let open = NSMenuItem(title: String(localized: "Abrir el historial"), action: #selector(openHistoryFromMenu), keyEquivalent: "")
        open.target = self
        if let combo = HotKeySettings.shared.combo {
            open.keyEquivalent = "v"
            open.keyEquivalentModifierMask = NSEvent.ModifierFlags(carbon: combo.modifiers)
            // Solo se muestra si es la V; para otra tecla el menú no sabría dibujarla bien.
            if combo.keyCode != 9 { open.keyEquivalent = "" }
        }
        menu.addItem(open)
        menu.addItem(.separator())
        let settings = NSMenuItem(title: String(localized: "Ajustes…"), action: #selector(showWindowFromMenu), keyEquivalent: "")
        settings.target = self
        menu.addItem(settings)
        let hide = NSMenuItem(title: String(localized: "Ocultar el icono de la barra de menús"), action: #selector(hideIconFromMenu), keyEquivalent: "")
        hide.target = self
        menu.addItem(hide)
        let quit = NSMenuItem(title: String(localized: "Salir del portapapeles"), action: #selector(quitFromMenu), keyEquivalent: "")
        quit.target = self
        menu.addItem(quit)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height + 5), in: button)
    }

    @objc private func toggleRecording() {
        HistoryStore.shared.setPaused(!HistoryStore.shared.isPaused)
    }

    @objc private func openHistoryFromMenu() {
        // Se abre junto al ratón, que ahora está en la barra de menús.
        DispatchQueue.main.async { self.openHistory() }
    }

    @objc private func showWindowFromMenu() {
        DispatchQueue.main.async { self.showWindow() }
    }

    @objc private func hideIconFromMenu() {
        MenuBarIcon.shared.set(false)
        // Se enseña la ventana para que se vea cómo volver a abrir la app y cómo recuperar el icono.
        DispatchQueue.main.async { self.showWindow() }
    }

    @objc private func quitFromMenu() {
        AppLifecycle.shared.userRequestedQuit = true
        NSApp.terminate(nil)
    }

    /// El icono se ve atenuado mientras el historial está en pausa (desde la app o desde el control).
    private func trackPause() {
        let paused = withObservationTracking {
            HistoryStore.shared.isPaused
        } onChange: { [weak self] in
            DispatchQueue.main.async { self?.trackPause() }
        }
        statusItem?.button?.appearsDisabled = paused
        statusItem?.button?.toolTip = paused
            ? String(localized: "Portapapeles: en pausa")
            : String(localized: "Portapapeles")
    }

    private var isWindowShown: Bool {
        popover.isShown || panel?.isVisible == true
    }

    private func hideWindow() {
        if popover.isShown { popover.performClose(nil) }
        panel?.close()
    }

    /// Junto al icono si se ve; si no, en un panel flotante arriba a la derecha.
    /// `belowMouse`: la abre el control de la barra de menús, y la ventana cuelga de donde se ha pulsado.
    func showWindow(belowMouse: Bool = false) {
        guard !isWindowShown else { return }
        updateIconVisibility()
        state.refresh()

        if MenuBarIcon.shared.isShown, !state.isIconHidden, let button = statusItem?.button {
            NSApp.activate(ignoringOtherApps: true)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        } else {
            let panel = self.panel ?? {
                let panel = FloatingPanel(contentViewController: makeHostingController(inPanel: true))
                panel.onClose = { [weak self] in self?.windowDidClose() }
                self.panel = panel
                return panel
            }()
            panel.contentViewController?.view.layoutSubtreeIfNeeded()
            let size = panel.contentViewController?.view.fittingSize ?? panel.frame.size
            panel.setContentSize(size)
            // El panel no activa la app: se puede usar sin quitarle el foco a lo que estés haciendo.
            panel.show(anchoredAt: belowMouse
                ? StatusItemPlacement.topRightBelowMouse(width: size.width)
                : StatusItemPlacement.fallbackTopRight())
        }
        startRefreshTimer()
    }

    func popoverDidClose(_ notification: Notification) {
        windowDidClose()
    }

    private var lastWindowClose = Date.distantPast

    private func windowDidClose() {
        guard !isWindowShown else { return }
        lastWindowClose = Date()
        refreshTimer?.invalidate()
        refreshTimer = nil
    }

    /// Mientras la ventana está abierta se nota enseguida cuando el usuario da el permiso o activa
    /// el historial en Ajustes del Sistema.
    private func startRefreshTimer() {
        guard refreshTimer == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.state.refresh() }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }
}

enum Preferences {
    static let hasSeenWelcome = "hasSeenWelcome"
    static let hasSeenHiddenIconNotice = "hasSeenHiddenIconNotice"
    static let showWindowAfterRelaunch = "showWindowAfterRelaunch"
}

private extension NSEvent.ModifierFlags {
    /// Modificadores de Carbon (los del atajo) a los de AppKit.
    init(carbon: UInt32) {
        self = []
        if carbon & UInt32(Carbon.controlKey) != 0 { insert(.control) }
        if carbon & UInt32(Carbon.optionKey) != 0 { insert(.option) }
        if carbon & UInt32(Carbon.shiftKey) != 0 { insert(.shift) }
        if carbon & UInt32(Carbon.cmdKey) != 0 { insert(.command) }
    }
}
