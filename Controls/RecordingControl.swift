import AppIntents
import SwiftUI
import WidgetKit

@main
struct ClipboardControls: WidgetBundle {
    var body: some Widget {
        AppControl()
        RecordingControl()
    }
}

/// Botón para la barra de menús y el Centro de Control que abre la ventana de la app, la misma que abre
/// su icono. Sirve de sustituto del icono cuando se oculta para que no ocupe sitio.
struct AppControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: SharedSettings.appControlKind) {
            ControlWidgetButton(action: OpenWindowIntent()) {
                Label("Portapapeles", systemImage: "doc.on.clipboard")
            }
        }
        .displayName("Portapapeles")
        .description("Abre el portapapeles, como su icono de la barra de menús.")
    }
}

/// Lo que hace el botón: pedirle a la app que abra su ventana, debajo del control.
struct OpenWindowIntent: AppIntent {
    static let title: LocalizedStringResource = "Abrir el portapapeles"
    static let description = IntentDescription("Abre la ventana del portapapeles: el historial y sus ajustes.")

    init() {}

    func perform() async throws -> some IntentResult {
        SharedSettings.post(SharedSettings.openWindowRequest)
        return .result()
    }
}

/// Interruptor para la barra de menús y el Centro de Control: guardar o no lo que se copia.
/// Se añade desde el Centro de Control › Editar controles, y se puede arrastrar a la barra de menús.
struct RecordingControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: SharedSettings.recordingControlKind, provider: Provider()) { isRecording in
            ControlWidgetToggle("Historial del portapapeles", isOn: isRecording, action: SetRecordingIntent()) { isOn in
                Label(isOn ? "Guardando" : "En pausa", systemImage: isOn ? "list.clipboard.fill" : "list.clipboard")
            }
        }
        .displayName("Historial del portapapeles")
        .description("Guarda lo que copias o lo pone en pausa.")
    }

    struct Provider: ControlValueProvider {
        var previewValue: Bool { true }

        func currentValue() async throws -> Bool {
            SharedSettings.isRecording
        }
    }
}

/// Lo que hace el interruptor: lo apunta en los ajustes compartidos y avisa a la app.
struct SetRecordingIntent: SetValueIntent {
    static let title: LocalizedStringResource = "Guardar lo que copio"
    static let description = IntentDescription("Activa o pone en pausa el historial del portapapeles.")

    @Parameter(title: "Guardar")
    var value: Bool

    init() {}

    func perform() async throws -> some IntentResult {
        SharedSettings.isRecording = value
        return .result()
    }
}
