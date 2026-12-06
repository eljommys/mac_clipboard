import AppKit

/// Ventana flotante para mostrar la app cuando el icono de la barra de menús no se ve.
/// Se comporta como un menú: se cierra al hacer clic fuera o al pulsar Esc.
final class FloatingPanel: NSPanel {
    var onClose: (() -> Void)?
    /// Esquina superior derecha a la que se mantiene anclada aunque cambie de tamaño.
    private var topRight: CGPoint?

    init(contentViewController: NSViewController) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 400),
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

        NotificationCenter.default.addObserver(
            self, selector: #selector(keepAnchored), name: NSWindow.didResizeNotification, object: self
        )
    }

    override var canBecomeKey: Bool { true }

    /// Cualquier cambio de tamaño (también los que pide SwiftUI) conserva la esquina superior derecha.
    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        var rect = frameRect
        if let topRight {
            rect.origin = CGPoint(x: topRight.x - rect.width, y: topRight.y - rect.height)
        }
        super.setFrame(rect, display: flag)
    }

    /// Clics en otras apps: cierran el panel, como haría un menú. Observar clics no requiere permisos.
    private var outsideClickMonitor: Any?

    func show(anchoredAt topRight: CGPoint) {
        self.topRight = topRight
        keepAnchored()
        makeKeyAndOrderFront(nil)
        if outsideClickMonitor == nil {
            outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
            ) { [weak self] _ in
                self?.close()
            }
        }
    }

    @objc private func keepAnchored() {
        guard let topRight else { return }
        let size = frame.size
        let origin = CGPoint(x: topRight.x - size.width, y: topRight.y - size.height)
        if frame.origin != origin { setFrameOrigin(origin) }
    }


    override func cancelOperation(_ sender: Any?) {
        close()
    }

    override func close() {
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
        guard isVisible else { return }
        super.close()
        onClose?()
    }
}
