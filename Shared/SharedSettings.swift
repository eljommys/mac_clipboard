import Foundation

/// Lo que comparten la app y su control de la barra de menús (que vive en otra extensión, en otro proceso).
///
/// Se guarda en el contenedor del grupo de apps, que ven las dos. Al cambiarlo, se avisa con una
/// notificación de Darwin, que cruza de un proceso a otro sin más permisos.
enum SharedSettings {
    /// Grupo con el prefijo del equipo: en macOS no necesita registro aparte.
    static let appGroup = "25G3Q8388L.com.rackslabs.clipboard"
    /// Identificador del control «Guardar lo que copio».
    static let recordingControlKind = "com.rackslabs.clipboard.recording"
    /// Aviso de que ha cambiado si se guarda o no lo que se copia.
    static let recordingChanged = "com.rackslabs.clipboard.recording-changed"
    /// Identificador del control «Portapapeles», que sustituye al icono de la barra de menús. Se queda con
    /// el valor de la primera versión (que abría el historial) para no perder el control si ya se había añadido.
    static let appControlKind = "com.rackslabs.clipboard.open-history"
    /// Petición del control a la app: abrir (o cerrar) su ventana, la misma que abre el icono.
    static let openWindowRequest = "com.rackslabs.clipboard.open-window"

    private static let pausedKey = "historyPaused"

    static var defaults: UserDefaults { UserDefaults(suiteName: appGroup) ?? .standard }

    /// Se guarda lo que se copia (`false` = historial en pausa).
    static var isRecording: Bool {
        get { !defaults.bool(forKey: pausedKey) }
        set {
            defaults.set(!newValue, forKey: pausedKey)
            post(recordingChanged)
        }
    }

    /// Manda un aviso de Darwin a cualquier proceso que lo escuche.
    static func post(_ name: String) {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(), CFNotificationName(name as CFString), nil, nil, true
        )
    }

    /// Avisa cada vez que alguien (la app o el control) cambia si se guarda lo que se copia.
    static func observeRecording(_ handler: @escaping () -> Void) {
        observe(recordingChanged, handler)
    }

    /// Ejecuta `handler` en el hilo principal cada vez que llega el aviso `name`.
    static func observe(_ name: String, _ handler: @escaping () -> Void) {
        let isFirst = observers[name] == nil
        observers[name, default: []].append(handler)
        guard isFirst else { return }
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), nil,
            { _, _, name, _, _ in
                guard let key = name?.rawValue as String? else { return }
                DispatchQueue.main.async { SharedSettings.observers[key]?.forEach { $0() } }
            },
            name as CFString, nil, .deliverImmediately
        )
    }

    nonisolated(unsafe) private static var observers: [String: [() -> Void]] = [:]
}
