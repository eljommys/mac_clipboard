#if DEBUG
import AppKit
import SwiftUI

/// Pruebas desde la terminal, solo en Debug. Uso: Clipboard --selftest <prueba> [argumentos]
///   estado            historial, permiso y carpetas de capturas
///   captura <archivo> dice si macOS marcó ese archivo como captura de pantalla
///   abrir             hace lo mismo que el atajo
///   ventana           muestra la ventana de la app
///   imagen <archivo>  dibuja la ventana en un PNG (claro y oscuro)
///   historial         guarda, repite, ignora, borra y relee elementos en una carpeta temporal
///   lista <archivo>   dibuja el menú del historial con ejemplos en un PNG (claro y oscuro)
enum SelfTest {
    static func run(arguments: [String], delegate: AppDelegate) {
        func done(_ code: Int32 = 0) -> Never { fflush(stdout); exit(code) }
        switch arguments.first {
        case "estado":
            print("historial:", HistoryStore.shared.entries.count, "elementos en", HistoryStore.shared.folder.path)
            print("permiso de Accesibilidad:", Permissions.canPaste)
            print("carpetas de capturas:", ScreenshotWatcher.screenshotFolders().map(\.path))
            print("atajo:", HotKeySettings.shared.displayString ?? "ninguno")
            done()
        case "captura":
            guard arguments.count > 1 else { print("falta el archivo"); done(2) }
            print(ScreenshotWatcher.isScreenCapture(URL(fileURLWithPath: arguments[1])))
            done()
        case "abrir":
            delegate.setUpStatusItem()
            delegate.setUpPopover()
            delegate.openHistory()
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { done() }
        case "ventana":
            delegate.setUpStatusItem()
            delegate.setUpPopover()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { delegate.showWindow() }
        case "imagen":
            guard arguments.count > 1 else { print("falta el archivo"); done(2) }
            let state = SystemState()
            state.refresh()
            render(ClipboardWindow(state: state, openHistory: {}).background(Color(nsColor: .windowBackgroundColor)),
                   to: arguments[1])
            done()
        case "historial":
            done(runHistory() ? 0 : 1)
        case "lista":
            guard arguments.count > 1 else { print("falta el archivo"); done(2) }
            let store = HistoryStore(folder: temporaryFolder())
            fillExamples(store)
            let model = HistoryPanelModel(store: store)
            model.reset()
            model.move(1)
            render(HistoryView(model: model), to: arguments[1])
            done()
        default:
            print("pruebas: estado | captura <archivo> | abrir | ventana | imagen <archivo> | historial | lista <archivo>")
            done(2)
        }
    }

    private static func render<V: View>(_ root: V, to path: String) {
        for (suffix, name) in [("claro", NSAppearance.Name.aqua), ("oscuro", NSAppearance.Name.darkAqua)] {
            let view = NSHostingView(rootView: root)
            view.appearance = NSAppearance(named: name)
            view.frame.size = view.fittingSize
            let window = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.contentView = view
            window.appearance = NSAppearance(named: name)
            window.backgroundColor = name == .aqua ? NSColor(white: 0.85, alpha: 1) : NSColor(white: 0.2, alpha: 1)
            view.layoutSubtreeIfNeeded()
            view.display()
            guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: rep)
            let url = URL(fileURLWithPath: path).deletingPathExtension().appendingPathExtension("\(suffix).png")
            try? rep.representation(using: .png, properties: [:])?.write(to: url)
            print(url.path)
        }
    }

    private static func temporaryFolder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("clipboard-prueba-\(UUID().uuidString)")
    }

    /// Escribe en un portapapeles aparte (nunca en el de verdad) y se lo pasa al historial.
    private static func copy(_ store: HistoryStore, _ fill: (NSPasteboardItem) -> Void) {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("com.rackslabs.clipboard.prueba"))
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        fill(item)
        pasteboard.writeObjects([item])
        store.capture(from: pasteboard)
    }

    private static func samplePNG(width: Int, height: Int) -> Data {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGradient(colors: [.systemTeal, .systemIndigo])!.draw(in: NSRect(x: 0, y: 0, width: width, height: height), angle: 45)
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])!
    }

    private static func fillExamples(_ store: HistoryStore) {
        copy(store) { $0.setString("/Users/jommys/GitHub/mac_clipboard", forType: .fileURL) }
        copy(store) { $0.setData(samplePNG(width: 1600, height: 1000), forType: .png) }
        copy(store) {
            $0.setData(samplePNG(width: 3456, height: 2234), forType: .png)
            $0.setString("file:///Users/jommys/Desktop/Captura%20de%20pantalla%202026-12-06%20a%20las%2012.04.11.png", forType: .fileURL)
            $0.setString("1", forType: HistoryStore.screenshotType)
        }
        copy(store) { $0.setString("https://eljommys.github.io/mac-audio-mixer/", forType: .string) }
        copy(store) { $0.setString("Quedamos el jueves a las 17:00 en la oficina.\nTrae el portátil cargado.", forType: .string) }
        copy(store) { $0.setString("git push origin main", forType: .string) }
    }

    private static func runHistory() -> Bool {
        var failures = 0
        func check(_ condition: Bool, _ name: String) {
            print(condition ? "ok   " : "FALLO", name)
            if !condition { failures += 1 }
        }
        let folder = temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = HistoryStore(folder: folder)

        copy(store) { $0.setString("hola mundo", forType: .string) }
        check(store.entries.count == 1 && store.entries[0].kind == .text, "guarda un texto")
        copy(store) {
            $0.setString("negrita", forType: .string)
            $0.setData(Data("{\\rtf1 {\\b negrita}}".utf8), forType: .rtf)
        }
        check(store.entries[0].types.contains(NSPasteboard.PasteboardType.rtf.rawValue), "conserva el formato (RTF)")
        copy(store) { $0.setString("hola mundo", forType: .string) }
        check(store.entries.count == 2 && store.entries[0].preview == "hola mundo", "copiar lo mismo lo sube sin repetirlo")
        copy(store) { $0.setString("https://racks.es/curso", forType: .string) }
        check(store.entries[0].kind == .link, "reconoce un enlace")
        copy(store) {
            $0.setString("contraseña-secreta", forType: .string)
            $0.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        }
        check(!store.entries.contains { $0.preview == "contraseña-secreta" }, "no guarda lo marcado como privado")
        copy(store) { $0.setString("   \n  ", forType: .string) }
        check(store.entries[0].kind == .link, "no guarda texto vacío")
        copy(store) { $0.setData(samplePNG(width: 40, height: 30), forType: .png) }
        check(store.entries[0].kind == .image && store.entries[0].imageWidth == 40, "guarda una imagen con su tamaño")
        check(store.thumbnail(for: store.entries[0]) != nil, "hace la miniatura de la imagen")
        copy(store) {
            $0.setData(samplePNG(width: 20, height: 20), forType: .png)
            $0.setString("file:///tmp/Captura.png", forType: .fileURL)
            $0.setString("1", forType: HistoryStore.screenshotType)
        }
        check(store.entries[0].kind == .image && store.entries[0].preview == "Captura.png", "una captura se guarda como imagen")
        copy(store) { $0.setString("file:///Applications/", forType: .fileURL) }
        check(store.entries[0].kind == .files, "guarda un archivo copiado")
        check(store.fullText(of: store.entries.first { $0.preview == "hola mundo" }!) == "hola mundo", "lee el texto guardado")

        let before = store.entries.count
        let doomed = store.entries.first { $0.preview == "hola mundo" }!.id
        store.delete(doomed)
        check(store.entries.count == before - 1 && !store.entries.contains { $0.id == doomed }, "borra un elemento suelto")
        check(!FileManager.default.fileExists(atPath: folder.appendingPathComponent(doomed.uuidString).path)
              || { Thread.sleep(forTimeInterval: 0.2); return !FileManager.default.fileExists(atPath: folder.appendingPathComponent(doomed.uuidString).path) }(),
              "borra sus datos del disco")

        store.flush()
        let reread = HistoryStore(folder: folder)
        check(reread.entries.map(\.id) == store.entries.map(\.id), "al volver a abrir sigue todo igual")

        let model = HistoryPanelModel(store: reread)
        model.reset()
        model.query = "racks"
        check(model.results.count == 1 && model.results[0].kind == .link, "busca")
        model.query = ""
        model.move(2)
        let third = model.selection
        model.delete(third)
        check(model.selection != nil && model.selection != third && !reread.entries.contains { $0.id == third },
              "borrar desde la lista elige el siguiente")

        var chosen: (UUID, Bool)?
        model.onChoose = { entry, andDelete in chosen = (entry.id, andDelete) }
        model.chooseSelected(andDelete: true)
        check(chosen?.0 == model.selection && chosen?.1 == true, "«Pegar y borrar» pide borrar el elegido")
        model.chooseSelected()
        check(chosen?.1 == false, "«Pegar» no borra")

        reread.deleteAll()
        check(reread.entries.isEmpty, "borra todo")
        print(failures == 0 ? "todo bien" : "\(failures) fallos")
        return failures == 0
    }
}
#endif
