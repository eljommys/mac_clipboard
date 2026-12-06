import AppKit
import SwiftUI

/// El historial como menú flotante junto al ratón: buscador arriba y, en cada fila, sus botones
/// para pegar o borrar ese elemento.
struct HistoryView: View {
    let model: HistoryPanelModel
    @FocusState private var searchFocused: Bool

    static let width: CGFloat = 500
    static let rowHeight: CGFloat = 50
    static let maxListHeight: CGFloat = 400

    var body: some View {
        let results = model.results
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Buscar en el portapapeles", text: Binding(
                    get: { model.query },
                    set: { model.query = $0 }
                ))
                .textFieldStyle(.plain)
                .focused($searchFocused)
                Button(action: model.onOpenSettings) {
                    Image(systemName: "gearshape")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Ajustes del portapapeles")
                .accessibilityLabel("Ajustes del portapapeles")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)

            Divider()

            if results.isEmpty {
                EmptyState(isSearching: !model.query.isEmpty, isPaused: model.store.isPaused)
                    .frame(height: 110)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 1) {
                            ForEach(results) { entry in
                                EntryRow(
                                    entry: entry,
                                    isSelected: entry.id == model.selection,
                                    pastesDirectly: model.pastesDirectly,
                                    store: model.store,
                                    paste: { model.onChoose(entry, false) },
                                    pasteAndDelete: { model.onChoose(entry, true) },
                                    delete: { model.delete(entry.id) }
                                )
                                .id(entry.id)
                            }
                        }
                        .padding(4)
                    }
                    .frame(height: min(CGFloat(results.count) * (Self.rowHeight + 1) + 8, Self.maxListHeight))
                    .onChange(of: model.selection) { _, selection in
                        guard let selection else { return }
                        proxy.scrollTo(selection)
                    }
                }
            }

            Divider()
            KeyHints(pastesDirectly: model.pastesDirectly)
        }
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .tint(.primary)
        .onAppear { searchFocused = true }
        .onChange(of: model.focusToken) { _, _ in searchFocused = true }
    }
}

private struct EntryRow: View {
    let entry: ClipEntry
    let isSelected: Bool
    let pastesDirectly: Bool
    let store: HistoryStore
    let paste: () -> Void
    let pasteAndDelete: () -> Void
    let delete: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 8) {
            // Pulsar en el elemento también lo pega, como en un menú.
            Button(action: paste) {
                HStack(spacing: 8) {
                    Leading(entry: entry, store: store)
                        .frame(width: 30, height: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(pastesDirectly ? "Pegar" : "Copiar")

            Button(action: paste) {
                Label(pastesDirectly ? "Pegar" : "Copiar", systemImage: "doc.on.clipboard")
                    .labelStyle(.titleAndIcon)
                    .font(.caption)
            }
            .controlSize(.small)
            .help(pastesDirectly ? "Pegar en la app en la que estabas" : "Copiar al portapapeles")

            Button(action: pasteAndDelete) {
                Label(pastesDirectly ? "Pegar y borrar" : "Copiar y borrar", systemImage: "arrow.up.trash")
                    .labelStyle(.titleAndIcon)
                    .font(.caption)
            }
            .controlSize(.small)
            .help(pastesDirectly ? "Pegar y quitarlo del historial (⇧↩)" : "Copiar y quitarlo del historial (⇧↩)")

            Button(action: delete) {
                Label("Borrar", systemImage: "trash")
                    .labelStyle(.titleAndIcon)
                    .font(.caption)
            }
            .controlSize(.small)
            .help("Borrar del historial sin pegarlo (⌘⌫)")
        }
        .padding(.horizontal, 8)
        .frame(height: HistoryView.rowHeight)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isSelected ? Color.primary.opacity(0.12) : isHovered ? Color.primary.opacity(0.05) : .clear)
        )
        .onHover { isHovered = $0 }
        .contextMenu {
            Button(pastesDirectly ? "Pegar" : "Copiar", action: paste)
            Button(pastesDirectly ? "Pegar y borrar" : "Copiar y borrar", action: pasteAndDelete)
            Button("Borrar del historial", role: .destructive, action: delete)
        }
    }

    private var title: String {
        switch entry.kind {
        case .text, .link:
            // En una sola línea: los saltos de línea se marcan con ⏎.
            return entry.preview
                .split(whereSeparator: \.isNewline)
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
                .joined(separator: " ⏎ ")
        case .image:
            if !entry.preview.isEmpty { return entry.preview }
            if let width = entry.imageWidth, let height = entry.imageHeight {
                return String(localized: "Imagen de \(String(width)) × \(String(height))")
            }
            return String(localized: "Imagen")
        case .files:
            return entry.preview
        }
    }

    private var subtitle: String {
        var parts: [String] = []
        if entry.kind == .files, let count = entry.fileURLs?.count, count > 1 {
            parts.append(String(localized: "\(count) archivos"))
        }
        if entry.kind == .image, let width = entry.imageWidth, let height = entry.imageHeight, !entry.preview.isEmpty {
            parts.append("\(String(width)) × \(String(height))")
        }
        if let app = entry.appName { parts.append(app) }
        parts.append(entry.date.formatted(.relative(presentation: .named)))
        return parts.joined(separator: " · ")
    }
}

/// Miniatura de la imagen o del archivo, o el icono de lo que es.
private struct Leading: View {
    let entry: ClipEntry
    let store: HistoryStore

    var body: some View {
        if let image = store.thumbnail(for: entry, maxPixels: 120) {
            Image(nsImage: image)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 30, height: 30)
                .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
        } else if entry.kind == .files, entry.fileURLs?.count == 1,
                  let url = entry.fileURLs?.first.flatMap(URL.init(string:)) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 28, height: 28)
        } else {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: 30, height: 30)
                .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
    }

    private var symbol: String {
        switch entry.kind {
        case .text: return "text.alignleft"
        case .link: return "link"
        case .image: return "photo"
        case .files: return "doc.on.doc"
        }
    }
}

private struct EmptyState: View {
    let isSearching: Bool
    let isPaused: Bool

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: isSearching ? "magnifyingglass" : "doc.on.clipboard")
                .font(.title2)
                .foregroundStyle(.tertiary)
            Group {
                if isSearching {
                    Text("Nada coincide con la búsqueda")
                } else if isPaused {
                    Text("El historial está en pausa: lo que copies no se guarda")
                } else {
                    Text("Lo que copies aparecerá aquí")
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
    }
}

private struct KeyHints: View {
    let pastesDirectly: Bool

    var body: some View {
        HStack(spacing: 10) {
            Hint(keys: "↩", label: pastesDirectly ? "Pegar" : "Copiar")
            Hint(keys: "⇧↩", label: pastesDirectly ? "Pegar y borrar" : "Copiar y borrar")
            Hint(keys: "⌘⌫", label: "Borrar")
            Hint(keys: "esc", label: "Cerrar")
            Spacer()
        }
        .font(.caption2)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }
}

private struct Hint: View {
    let keys: String
    let label: LocalizedStringKey

    var body: some View {
        HStack(spacing: 3) {
            Text(keys)
                .font(.caption2.monospaced())
                .padding(.horizontal, 3)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 3))
            Text(label)
                .foregroundStyle(.secondary)
        }
    }
}
