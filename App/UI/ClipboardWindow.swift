import AppKit
import SwiftUI

/// La ventana que se abre desde la barra de menús: ajustes del historial, del permiso para pegar y de
/// las capturas. El historial en sí se abre con el atajo, en su propia ventana.
struct ClipboardWindow: View {
    let state: SystemState
    let openHistory: () -> Void
    @AppStorage(Preferences.hasSeenWelcome) private var hasSeenWelcome = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if state.isIconHidden {
                HiddenIconCard()
                    .padding(.horizontal, 12)
                    .padding(.top, 12)
            } else if !hasSeenWelcome {
                WelcomeCard { hasSeenWelcome = true }
                    .padding(.horizontal, 12)
                    .padding(.top, 12)
            }

            SectionHeader("Historial")
            HistorySection(state: state, openHistory: openHistory)

            Divider().padding(.vertical, 8)

            SectionHeader("Capturas de pantalla")
            ScreenshotSection()

            Divider().padding(.top, 8)
            Footer()
        }
        .frame(width: 340)
        .fixedSize(horizontal: false, vertical: true)
        // Estética en blanco y negro: los controles no toman el color de acento del sistema.
        .tint(.primary)
    }
}

private struct SectionHeader: View {
    let title: LocalizedStringKey

    init(_ title: LocalizedStringKey) {
        self.title = title
    }

    var body: some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 4)
    }
}

// MARK: Historial

private struct HistorySection: View {
    let state: SystemState
    let openHistory: () -> Void
    private let store = HistoryStore.shared
    @State private var confirmingDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button(action: openHistory) {
                HStack {
                    Label("Abrir el historial", systemImage: "list.clipboard")
                    Spacer()
                    if let shortcut = HotKeySettings.shared.displayString {
                        Text(shortcut)
                            .font(.callout.monospaced())
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .controlSize(.large)

            Toggle("Guardar lo que copio", isOn: Binding(
                get: { !store.isPaused },
                set: { store.setPaused(!$0) }
            ))
            .toggleStyle(.checkbox)
            .font(.callout)

            HStack {
                Text("Conservar")
                    .font(.callout)
                Spacer()
                Picker("Conservar", selection: Binding(
                    get: { store.retentionDays },
                    set: { store.setRetention(days: $0) }
                )) {
                    Text("Un día").tag(1)
                    Text("Una semana").tag(7)
                    Text("Un mes").tag(30)
                    Text("Sin límite").tag(0)
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .fixedSize()
                .controlSize(.small)
            }

            HStack {
                Text("\(store.entries.count) elementos, solo en este Mac")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                // Dos pasos: un diálogo cerraría la ventana, y borrar todo no se puede deshacer.
                if confirmingDelete {
                    Button("Cancelar") { confirmingDelete = false }
                    Button("Borrar todo", role: .destructive) {
                        store.deleteAll()
                        confirmingDelete = false
                    }
                    .foregroundStyle(.red)
                } else {
                    Button("Borrar todo…") { confirmingDelete = true }
                        .disabled(store.entries.isEmpty)
                }
            }
            .controlSize(.small)

            CheckRow(
                isDone: state.canPaste,
                title: "Pegar directamente",
                detail: state.canPaste
                    ? "Al elegir algo del historial se pega en la app en la que estabas."
                    : "Sin permiso de Accesibilidad, lo que elijas queda copiado y lo pegas tú con ⌘V.",
                actionTitle: state.canPaste ? nil : "Dar permiso",
                action: Permissions.request
            )
        }
        .padding(.horizontal, 16)
    }
}

/// Una comprobación con su marca, su explicación y, si falta, el botón para arreglarla.
private struct CheckRow: View {
    let isDone: Bool
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let actionTitle: LocalizedStringKey?
    let action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: isDone ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(isDone ? Color.secondary : Color.orange)
                .font(.body)
                .accessibilityLabel(isDone ? Text("Listo") : Text("Falta"))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.callout.weight(.medium))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            if let actionTitle {
                Button(actionTitle, action: action)
                    .controlSize(.small)
            }
        }
    }
}

// MARK: Capturas

private struct ScreenshotSection: View {
    private let watcher = ScreenshotWatcher.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle("Copiar cada captura al portapapeles", isOn: Binding(
                get: { watcher.isEnabled },
                set: { watcher.set($0) }
            ))
            .toggleStyle(.checkbox)
            .font(.callout)

            Group {
                if !watcher.isEnabled {
                    Text("macOS solo copia al portapapeles las capturas hechas con ⌃ (por ejemplo, ⌃⇧⌘4).")
                } else if watcher.folders.isEmpty {
                    Text("No se encuentra la carpeta de las capturas. Si macOS ha pedido permiso para el Escritorio, acéptalo.")
                } else if let last = watcher.lastCopied {
                    Text("Última: \(last.name), \(last.date.formatted(.relative(presentation: .named))).")
                } else {
                    Text("Al guardarse, cada captura pasa al portapapeles y al historial. Vigilando: \(folderNames).")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
    }

    private var folderNames: String {
        watcher.folders.map { FileManager.default.displayName(atPath: $0.path) }
            .formatted(.list(type: .and))
    }
}

// MARK: Avisos

private struct WelcomeCard: View {
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Tu historial del portapapeles, a un atajo")
                .font(.headline)
            Group {
                if let shortcut = HotKeySettings.shared.displayString {
                    Text("Todo lo que copias se guarda aquí. Pulsa \(shortcut) en cualquier sitio para verlo: busca, pega con ↩ y borra con ⌘⌫. Las capturas de pantalla también entran.")
                } else {
                    Text("Todo lo que copias se guarda aquí. Ponle un atajo abajo para verlo desde cualquier sitio. Las capturas de pantalla también entran.")
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            HStack {
                // Una app de barra de menús solo sirve si está en marcha: se ofrece, pero lo decide el usuario.
                // Se abre al iniciar sesión y macOS la reabre si se cierra por algo que no sea «Salir».
                if !LoginItem.shared.isEnabled {
                    Button("Mantener siempre abierto") {
                        LoginItem.shared.set(true)
                        dismiss()
                    }
                    .keyboardShortcut(.defaultAction)
                }
                Button(LoginItem.shared.isEnabled ? "Entendido" : "Ahora no", action: dismiss)
            }
            .controlSize(.small)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
    }
}

/// El icono no cabe en la barra de menús y macOS lo ha escondido detrás de la cámara.
private struct HiddenIconCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("El icono del portapapeles está detrás de la cámara", systemImage: "eye.slash")
                .font(.headline)
            Group {
                if let shortcut = HotKeySettings.shared.displayString {
                    Text("La barra de menús está llena y macOS esconde los iconos que no caben. El atajo \(shortcut) sigue funcionando. Para ver el icono, mantén pulsada ⌘ y arrastra fuera de la barra los iconos que no uses.")
                } else {
                    Text("La barra de menús está llena y macOS esconde los iconos que no caben. Ábrelo desde Spotlight o ponle un atajo abajo, o haz sitio: mantén pulsada ⌘ y arrastra fuera de la barra los iconos que no uses.")
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.blue.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
    }
}

// MARK: Pie

private struct Footer: View {
    private let loginItem = LoginItem.shared
    private let hotKeys = HotKeySettings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Atajo para abrir el historial")
                    .font(.callout)
                Spacer()
                ShortcutRecorder()
            }
            if let problem = hotKeys.problem {
                Text(problem)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 2) {
                Toggle("Mostrar el icono en la barra de menús", isOn: Binding(
                    get: { MenuBarIcon.shared.isShown },
                    set: { MenuBarIcon.shared.set($0) }
                ))
                .toggleStyle(.checkbox)
                .font(.callout)
                if !MenuBarIcon.shared.isShown {
                    Group {
                        if let shortcut = hotKeys.displayString {
                            Text("Ábrelo con \(shortcut), con el control «Portapapeles» (Centro de Control › Editar controles, y arrástralo a la barra de menús) o abriendo la app otra vez.")
                        } else {
                            Text("Ábrelo con el control «Portapapeles» (Centro de Control › Editar controles, y arrástralo a la barra de menús) o abriendo la app otra vez.")
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 20)
                }
            }

            HStack {
                Toggle("Mantener siempre abierto", isOn: Binding(
                    get: { loginItem.isEnabled },
                    set: { loginItem.set($0) }
                ))
                .toggleStyle(.checkbox)
                .font(.callout)
                .onAppear { loginItem.refresh() }

                Spacer()

                Menu {
                    Button("Ajustes de Accesibilidad…", action: Permissions.openAccessibilitySettings)
                    // macOS 26 también guarda lo copiado en Spotlight; ahí se puede desactivar.
                    Button("Ajustes de Spotlight…", action: Permissions.openSpotlightSettings)
                    Divider()
                    // Sin ⌘Q: el panel flotante recibe el teclado aunque estés en otra app, y un ⌘Q pensado
                    // para esa app cerraría el portapapeles. Salir solo con un clic explícito.
                    Button("Salir del portapapeles") {
                        AppLifecycle.shared.userRequestedQuit = true
                        NSApp.terminate(nil)
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Más opciones")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}
