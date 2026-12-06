import AppKit
import Observation
import UniformTypeIdentifiers

/// Copia al portapapeles cada captura de pantalla que se guarda como archivo, para que entre en el
/// historial igual que lo que se copia a mano.
///
/// macOS ya copia al portapapeles las capturas hechas con ⌃ (⌃⇧⌘3, ⌃⇧⌘4…); las normales solo las
/// guarda como archivo. La app vigila las carpetas donde se guardan y, cuando aparece una captura nueva,
/// la pone en el portapapeles: la imagen (para pegarla en cualquier app) y el archivo (para el Finder,
/// Mail o mensajería). Reconoce las capturas por la marca que les pone macOS
/// (`kMDItemIsScreenCapture`), no por el nombre, que cambia con el idioma.
@Observable
final class ScreenshotWatcher {
    static let shared = ScreenshotWatcher()

    /// Copiar las capturas al portapapeles. Activado por defecto.
    private(set) var isEnabled: Bool
    /// Carpetas vigiladas ahora mismo.
    private(set) var folders: [URL] = []
    /// Última captura copiada, para mostrarla en la ventana.
    private(set) var lastCopied: (name: String, date: Date)?

    @ObservationIgnored private let enabledKey = "copyScreenshots"
    @ObservationIgnored private var sources: [URL: DispatchSourceFileSystemObject] = [:]
    @ObservationIgnored private var seen: Set<String> = []
    /// Solo se copian las capturas posteriores a esta fecha (no las que ya había al arrancar).
    @ObservationIgnored private var since = Date()
    @ObservationIgnored private var scanWork: DispatchWorkItem?
    @ObservationIgnored private var refreshTimer: Timer?
    @ObservationIgnored private var hasLogged = false

    private init() {
        isEnabled = UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    func start() {
        refreshFolders()
        // La carpeta de las capturas se puede cambiar en cualquier momento (⇧⌘5 › Opciones) y los
        // discos externos van y vienen: se revisa cada poco.
        let timer = Timer(timeInterval: 20, repeats: true) { [weak self] _ in self?.refreshFolders() }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification, NSWorkspace.didWakeNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.refreshFolders() }
        }
    }

    func set(_ enabled: Bool) {
        isEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: enabledKey)
        Diagnostics.log("capturas al portapapeles: \(enabled ? "activado" : "desactivado")")
        since = Date()
        refreshFolders()
    }

    // MARK: Carpetas

    /// Dónde guarda macOS las capturas: la carpeta elegida en ⇧⌘5 › Opciones o, si no hay, el Escritorio.
    /// También se vigila la última «otra ubicación» elegida, que es donde las guarda en algunas versiones.
    static func screenshotFolders() -> [URL] {
        let defaults = UserDefaults(suiteName: "com.apple.screencapture")
        defaults?.synchronize()
        var candidates: [URL] = []
        for key in ["location", "location-last"] {
            if let path = defaults?.string(forKey: key), !path.isEmpty {
                candidates.append(URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true))
            }
        }
        candidates.append(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop", isDirectory: true))

        var result: [URL] = []
        var paths = Set<String>()
        for url in candidates {
            let resolved = url.resolvingSymlinksInPath().standardizedFileURL
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: resolved.path, isDirectory: &isDirectory), isDirectory.boolValue,
                  paths.insert(resolved.path).inserted else { continue }
            result.append(resolved)
        }
        return result
    }

    private func refreshFolders() {
        let wanted = isEnabled ? Self.screenshotFolders() : []
        guard wanted != folders else { return }

        for (url, source) in sources where !wanted.contains(url) {
            source.cancel()
            sources[url] = nil
        }
        for url in wanted where sources[url] == nil {
            let descriptor = Darwin.open(url.path, O_EVTONLY)
            guard descriptor >= 0 else {
                Diagnostics.log("capturas: no se puede vigilar \(url.path) (errno \(errno))")
                continue
            }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write], queue: .main)
            source.setEventHandler { [weak self] in self?.scheduleScan() }
            source.setCancelHandler { close(descriptor) }
            source.resume()
            sources[url] = source
        }
        let watching = wanted.filter { sources[$0] != nil }
        if watching != folders || !hasLogged {
            hasLogged = true
            Diagnostics.log("capturas: vigilando \(watching.map(\.path))")
        }
        folders = watching
        if isEnabled { scheduleScan() }
    }

    // MARK: Capturas nuevas

    /// macOS escribe la captura en un archivo oculto y luego le cambia el nombre: llegan varios avisos
    /// seguidos, y se mira la carpeta una sola vez cuando se calman.
    private func scheduleScan() {
        scanWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.scan() }
        scanWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    private func scan() {
        guard isEnabled else { return }
        let keys: [URLResourceKey] = [.creationDateKey, .contentTypeKey, .isRegularFileKey]
        var newest: URL?
        var newestDate = since
        for folder in folders {
            guard let files = try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles, .skipsSubdirectoryDescendants]
            ) else { continue }
            for file in files {
                guard let values = try? file.resourceValues(forKeys: Set(keys)),
                      values.isRegularFile == true,
                      let created = values.creationDate, created > since,
                      values.contentType?.conforms(to: .image) == true,
                      !seen.contains(file.path),
                      Self.isScreenCapture(file) else { continue }
                seen.insert(file.path)
                if created >= newestDate {
                    newestDate = created
                    newest = file
                }
            }
        }
        // Si llegan varias a la vez (p. ej. una por pantalla), se queda en el portapapeles la última.
        if let newest { copy(newest) }
    }

    /// macOS marca las capturas con el atributo extendido `com.apple.metadata:kMDItemIsScreenCapture`.
    static func isScreenCapture(_ url: URL) -> Bool {
        let name = "com.apple.metadata:kMDItemIsScreenCapture"
        let size = getxattr(url.path, name, nil, 0, 0, 0)
        guard size > 0 else { return false }
        var data = Data(count: size)
        let read = data.withUnsafeMutableBytes { getxattr(url.path, name, $0.baseAddress, size, 0, 0) }
        guard read > 0,
              let value = try? PropertyListSerialization.propertyList(from: data, format: nil) else { return true }
        return (value as? Bool) ?? ((value as? NSNumber)?.boolValue ?? true)
    }

    private func copy(_ file: URL) {
        guard let data = try? Data(contentsOf: file), !data.isEmpty else {
            Diagnostics.log("capturas: no se pudo leer \(file.lastPathComponent)")
            return
        }
        let item = NSPasteboardItem()
        // La imagen tal cual (las capturas son PNG salvo que se haya cambiado el formato).
        let type = (try? file.resourceValues(forKeys: [.contentTypeKey]).contentType) ?? .png
        if type.conforms(to: .png) {
            item.setData(data, forType: .png)
        } else if let image = NSImage(data: data), let tiff = image.tiffRepresentation {
            item.setData(tiff, forType: .tiff)
        }
        item.setString(file.absoluteString, forType: .fileURL)
        // Para que el historial la guarde como imagen (y no como un archivo más).
        item.setString("1", forType: HistoryStore.screenshotType)

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects([item])
        lastCopied = (file.lastPathComponent, Date())
        Diagnostics.log("capturas: copiada \(file.lastPathComponent)")
    }
}
