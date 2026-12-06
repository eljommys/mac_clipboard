# Portapapeles by Racks

Historial del portapapeles para macOS, en la barra de menús. En inglés se llama *Clipboard by Racks*; en el Mac aparece como «Portapapeles» o «Clipboard», según el idioma del sistema.

**Descarga:** [eljommys.github.io/mac_clipboard](https://eljommys.github.io/mac_clipboard/) (español e inglés), firmada con Developer ID y notarizada por Apple.

- Guarda todo lo que copias: texto (con su formato), enlaces, imágenes y archivos.
- **⇧⌘V** en cualquier sitio abre el historial en un menú flotante **donde está el ratón**, para que quede cerca. Cada elemento tiene tres botones: **Pegar** (lo pega en la app en la que estabas y lo deja en el historial), **Pegar y borrar** (lo pega y lo quita del historial) y **Borrar** (lo quita sin pegarlo). Pulsar en el elemento también lo pega, y el clic derecho ofrece lo mismo.
- Con el teclado: escribe para buscar, **↑↓** para moverte, **↩** pega, **⇧↩** pega y borra, **⌥↩** solo copia, **⌘1…⌘9** pega uno de los nueve primeros, **⌘⌫** borra el elegido y **esc** cierra.
- **Las capturas de pantalla también entran.** macOS solo copia al portapapeles las capturas hechas con ⌃ (⌃⇧⌘4…); las normales solo las guarda como archivo. La app copia cada captura nueva al portapapeles en cuanto se guarda, y queda en el historial como imagen.
- Se conserva un día, una semana, un mes (por defecto) o sin límite, hasta 500 elementos. Se puede borrar entero.
- **El icono de la barra de menús es opcional.** «Mostrar el icono en la barra de menús» (en la ventana de ajustes, o «Ocultar el icono…» con clic derecho) lo quita para que no ocupe sitio. En su lugar se puede usar el control **«Portapapeles»**, que abre la misma ventana que el icono, colgando de donde se pulse, y se pone a la derecha de la barra de menús o en el Centro de Control (macOS 26). Sin icono, la app también se abre con el atajo o abriéndola otra vez; los ajustes, con la rueda del menú del historial.
- **Se pone en pausa desde la barra de menús**: con clic derecho en el icono («Guardar lo que copio») o con el control «Historial del portapapeles». En pausa, el icono se ve atenuado.
- Todo se guarda solo en el Mac. No guarda lo que las apps marcan como privado (gestores de contraseñas) ni nada copiado desde Llaveros, Contraseñas, 1Password, Bitwarden, KeePassXC, LastPass o Dashlane.

Requiere macOS 14.2 o posterior (el control de la barra de menús, macOS 26).

## Compilar

Hace falta Xcode y [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

```bash
scripts/build.sh            # compila en Debug → "build.noindex/Build/Products/Debug/Clipboard.app"
scripts/build.sh Release    # compila en Release
scripts/install.sh          # compila en Release, instala en /Applications y abre la app
```

También se puede abrir `Clipboard.xcodeproj` en Xcode. El proyecto se genera desde `project.yml`; tras cambiarlo, ejecuta `xcodegen generate`.

El identificador (`com.rackslabs.clipboard`) y el nombre en inglés se definen en `project.yml`; el nombre en español, en `App/InfoPlist.xcstrings`. Los textos de la interfaz, en español e inglés, están en `App/Localizable.xcstrings`.

Pruebas desde la terminal (solo en Debug):

```bash
APP="build.noindex/Build/Products/Debug/Clipboard.app/Contents/MacOS/Clipboard"
"$APP" --selftest estado              # historial, permiso, carpetas de capturas y atajo
"$APP" --selftest captura <archivo>   # ¿macOS marcó este archivo como captura?
"$APP" --selftest historial           # guardar, repetir, ignorar, buscar y borrar (en una carpeta temporal)
"$APP" --selftest abrir               # lo mismo que pulsar el atajo
"$APP" --selftest imagen /tmp/v.png   # dibuja la ventana de ajustes en claro y en oscuro
"$APP" --selftest lista /tmp/l.png    # dibuja el menú del historial con ejemplos
```

## Publicar una versión

```bash
scripts/release-dmg.sh --archive   # archiva, firma con Developer ID, notariza y crea docs/descargas/Clipboard-<versión>.dmg
```

El script espera a que Apple devuelva la app notarizada, comprueba que Gatekeeper la acepta, crea el DMG (con un acceso a Aplicaciones) y cambia el enlace y el número de versión de `docs/index.html`. La versión sale de `MARKETING_VERSION` en `project.yml`. Al subir `docs/` a `main`, GitHub Pages publica la web.

La web (`docs/`) es una sola página en español e inglés: cada texto está en los dos idiomas (`lang="es"` y `lang="en"`) y `docs/idioma.js` muestra el del navegador (cualquier idioma que no sea español, en inglés), el de `?lang=es|en` o el elegido con los botones ES/EN, que se recuerda.

## Cómo funciona

| Pieza | Dónde | Qué hace |
| --- | --- | --- |
| Historial | `App/History/HistoryStore.swift` | Vigila el portapapeles, guarda cada elemento en disco, evita repetidos, conserva el tiempo elegido y borra. |
| Menú del historial | `App/History/HistoryPanel.swift`, `App/UI/HistoryView.swift` | Menú flotante junto al ratón que no le quita el foco a la app en la que estás; búsqueda, botones de pegar y borrar, y teclado. |
| Pegar | `App/Permissions.swift` | Pone el elemento en el portapapeles y pulsa ⌘V en la app de antes (con el permiso de Accesibilidad). |
| Capturas | `App/ScreenshotWatcher.swift` | Vigila la carpeta de las capturas y copia cada una nueva al portapapeles: la imagen PNG y el archivo. |
| Atajo | `App/HotKey.swift` | Atajo global con la API de Carbon, sin permisos. Por defecto ⇧⌘V. |
| Controles | `Controls/`, `Shared/SharedSettings.swift` | Extensión de WidgetKit con el botón «Portapapeles» (abre la ventana de la app) y el interruptor «Guardar lo que copio», para la barra de menús y el Centro de Control. |
| Siempre abierta | `App/KeepAlive.swift` | Agente de macOS que la abre al iniciar sesión y la reabre si se cierra; una sola copia en marcha; registro técnico. |
| Interfaz | `App/UI`, `App/ClipboardApp.swift` | Ventana de SwiftUI que se abre desde el icono de la barra de menús, o en un panel flotante si el icono está tras la cámara. |

Decisiones que conviene conocer:

- **macOS no avisa cuando cambia el portapapeles.** La app mira su contador cada 0,4 s (leer un número, sin coste apreciable) y, cuando cambia, guarda lo nuevo. Copiar algo que ya estaba lo sube al principio en vez de repetirlo.
- **Dónde se guarda:** `~/Library/Application Support/Clipboard/Historial/`: `indice.json` con la lista y una carpeta por elemento con su contenido. Borrar un elemento borra su carpeta. No se guarda nada de más de 40 MB.
- **El menú del historial no activa la app.** Es un panel que recibe el teclado sin quitarle el primer plano a la app en la que estás, así que al elegir algo basta con pulsar ⌘V ahí. Se abre con la esquina en el ratón, hacia abajo o, si no cabe, hacia arriba, y sin salirse de la pantalla; al buscar encoge sin separarse del ratón. Si se abre desde la ventana de ajustes (sin app detrás), solo copia.
- **Las capturas se reconocen por la marca de macOS**, el atributo `com.apple.metadata:kMDItemIsScreenCapture`, no por el nombre (que cambia con el idioma). Solo se copian las posteriores al arranque de la app. Se vigilan la carpeta elegida en ⇧⌘5 › Opciones (`location` y `location-last` de `com.apple.screencapture`) y el Escritorio, y se revisan cada 20 s y al conectar discos, por si cambian.
- **Sin sandbox.** Hace falta para leer los ajustes de las capturas, vigilar su carpeta esté donde esté y pulsar ⌘V por ti. Por eso la app no puede ir a la App Store: se distribuye firmada con Developer ID.

## Permisos

- **Accesibilidad** (Ajustes del Sistema › Privacidad y seguridad › Accesibilidad): para pegar directamente. La ventana de ajustes lo pide con «Dar permiso». Sin él, lo que eliges queda copiado y lo pegas con ⌘V. macOS solo deja usar este permiso a los procesos que arrancan con él (`CGPreflightPostEventAccess` sigue diciendo que no hasta reiniciar), así que la app lo vigila con `AXIsProcessTrusted`, que sí se entera al momento, y en cuanto se da se reinicia sola y vuelve a mostrar su ventana.
- **Escritorio** (o la carpeta donde se guarden las capturas): macOS lo pide la primera vez. La app no lee ningún archivo que no sea una captura nueva.

macOS 26 también guarda lo que copias en Spotlight (Ajustes del Sistema › Spotlight › «Resultados del portapapeles»), sin poder borrar elementos sueltos. Si no se quiere tener dos historiales, se desactiva ahí; la ventana de ajustes de la app lleva a ese ajuste desde su menú «…».

## Controles de la barra de menús

Hay dos controles (macOS 26). Se añaden desde el Centro de Control › «Editar controles», buscando «Portapapeles», y desde ahí se pueden arrastrar a la barra de menús, a la derecha:

- **Portapapeles**: botón que abre (y cierra) la ventana de la app, la misma que abre su icono, justo debajo del control. Sustituye al icono si se oculta.
- **Historial del portapapeles**: interruptor que activa o pone en pausa el historial; muestra «Guardando» o «En pausa».

Los controles son una extensión aparte (`ClipboardControls.appex`, dentro de la app) que corre en otro proceso y en sandbox. Para hablar con la app usan:

- **Ajustes compartidos** en el grupo de apps `25G3Q8388L.com.rackslabs.clipboard` (clave `historyPaused`). Con el prefijo del equipo, macOS no pide registrarlo aparte.
- **Notificaciones de Darwin**: `com.rackslabs.clipboard.recording-changed` para que la app se entere al momento de la pausa (por si se perdiera, la vuelve a mirar cada 2 s) y `com.rackslabs.clipboard.open-window` para pedirle que abra su ventana.
- Cuando se cambia desde la app (casilla o clic derecho en el icono), la app le pide al control que se redibuje (`ControlCenter.reloadControls`).

Para probarlos sin los controles: `notifyutil -p com.rackslabs.clipboard.open-window` abre la ventana, y `defaults write ~/Library/Group\ Containers/25G3Q8388L.com.rackslabs.clipboard/Library/Preferences/25G3Q8388L.com.rackslabs.clipboard historyPaused -bool true && notifyutil -p com.rackslabs.clipboard.recording-changed`.

## Siempre abierta

Igual que en el Mezclador de audio: la casilla «Mantener siempre abierto» registra un agente de macOS (`SMAppService.agent`, archivo `App/LaunchAgents/com.rackslabs.clipboard.agent.plist`) que abre la app al iniciar sesión y la vuelve a abrir si se cierra por cualquier motivo: un fallo, otra app que la cierra o el sistema. La única forma de cerrarla del todo es «Salir del portapapeles», que termina con código 0; cualquier otro cierre termina con 1 y macOS la reabre en segundos.

Solo hay una copia en marcha: la que vigila macOS. Si se abre otra a mano, le pide mostrar su ventana y se cierra.

La app guarda un registro técnico en `~/Library/Application Support/Clipboard/registro.log`: arranques, cierres con su motivo, señales, reposo, carpetas vigiladas, el atajo (si se registró y cada vez que se abre el historial), capturas copiadas, cambios del historial y la posición del icono. `vivo.txt`, en la misma carpeta, se actualiza cada minuto y dice hasta cuándo estuvo viva.

## Mac con notch

Como en el Mezclador: si la barra de menús está llena y macOS esconde el icono tras la cámara, la ventana se abre en un panel flotante arriba a la derecha y avisa de cómo hacer sitio (⌘ + arrastrar). La primera vez, el icono se coloca a la derecha, junto al Centro de Control. El atajo funciona igual aunque no se vea el icono.

## Limitaciones conocidas

- ⇧⌘V es, en algunas apps (Chrome, Slack, Google Docs…), «pegar sin formato». Mientras la app esté abierta, el atajo global tiene preferencia. Si se echa de menos, se cambia el atajo en la ventana de ajustes.
- Con la miniatura flotante de las capturas activada, macOS no guarda el archivo hasta que la miniatura desaparece (unos 5 s), y la captura llega al portapapeles en ese momento. Se puede desactivar en ⇧⌘5 › Opciones › «Mostrar miniatura flotante».
- De los archivos copiados se guarda la ruta, no una copia: si se mueven o se borran, ya no se pueden pegar.
- Las imágenes se guardan como PNG; las apps que solo aceptan TIFF (muy pocas) no las pegarán.
- Las grabaciones de pantalla no se copian: solo las capturas de imagen.
