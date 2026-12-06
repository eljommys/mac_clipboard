// Dibuja el icono de la app (blanco y negro) y lo guarda como PNG de 1024 px.
// Uso: swift scripts/make-icon.swift salida.png [--flat]
//   --flat  sin margen ni sombra: el cuadrado completo, para usos fuera de macOS (web, redes).
import AppKit

let arguments = CommandLine.arguments
let output = arguments.count > 1 ? arguments[1] : "icon.png"
let flat = arguments.contains("--flat")
let size: CGFloat = 1024

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let context = NSGraphicsContext.current!.cgContext

func gray(_ white: CGFloat, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(calibratedWhite: white, alpha: alpha)
}

// Forma: el «squircle» de los iconos de macOS (824 px dentro de 1024, con sombra).
let inset: CGFloat = flat ? 0 : 100
let body = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
let radius = flat ? 0 : body.width * 0.225
let shape = NSBezierPath(roundedRect: body, xRadius: radius, yRadius: radius)

if !flat {
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: gray(0, 0.35).cgColor)
    gray(0).setFill()
    shape.fill()
    context.restoreGState()
}

// Fondo negro con un degradado muy sutil y un filo de luz arriba.
context.saveGState()
shape.addClip()
NSGradient(colors: [gray(0.17), gray(0.04)])!.draw(in: body, angle: 270)
NSGradient(colors: [gray(1, 0.10), gray(1, 0)])!
    .draw(in: CGRect(x: body.minX, y: body.maxY - body.height * 0.45, width: body.width, height: body.height * 0.45), angle: 270)
context.restoreGState()
if !flat {
    gray(1, 0.14).setStroke()
    let rim = NSBezierPath(roundedRect: body.insetBy(dx: 1.5, dy: 1.5), xRadius: radius - 1.5, yRadius: radius - 1.5)
    rim.lineWidth = 3
    rim.stroke()
}

// Un portapapeles: tablilla blanca con su pinza y tres líneas de texto, y detrás una hoja en gris
// (lo copiado antes: el historial).
let scale = body.width / 824
let boardWidth = 400 * scale
let boardHeight = 500 * scale
let boardRadius = 56 * scale
let board = CGRect(x: body.midX - boardWidth / 2 + 30 * scale, y: body.midY - boardHeight / 2 - 40 * scale,
                   width: boardWidth, height: boardHeight)

// La hoja de detrás, desplazada arriba a la izquierda.
let back = board.offsetBy(dx: -70 * scale, dy: 70 * scale)
gray(1, 0.22).setFill()
NSBezierPath(roundedRect: back, xRadius: boardRadius, yRadius: boardRadius).fill()

context.saveGState()
context.setShadow(offset: CGSize(width: 0, height: -10 * scale), blur: 30 * scale, color: gray(0, 0.6).cgColor)
gray(0.96).setFill()
NSBezierPath(roundedRect: board, xRadius: boardRadius, yRadius: boardRadius).fill()
context.restoreGState()

// Líneas de texto en negro.
let lineHeight = 34 * scale
let lineInset = 70 * scale
let widths: [CGFloat] = [1.0, 0.78, 0.9]
for (index, fraction) in widths.enumerated() {
    let y = board.maxY - 150 * scale - CGFloat(index) * 82 * scale - lineHeight
    let rect = CGRect(x: board.minX + lineInset, y: y,
                      width: (board.width - lineInset * 2) * fraction, height: lineHeight)
    gray(0.08).setFill()
    NSBezierPath(roundedRect: rect, xRadius: lineHeight / 2, yRadius: lineHeight / 2).fill()
}

// La pinza: negra con borde blanco, montada sobre el borde de arriba.
let clipWidth = 200 * scale
let clipHeight = 96 * scale
let clip = CGRect(x: board.midX - clipWidth / 2, y: board.maxY - clipHeight * 0.55, width: clipWidth, height: clipHeight)
gray(0.06).setFill()
let clipPath = NSBezierPath(roundedRect: clip, xRadius: 30 * scale, yRadius: 30 * scale)
clipPath.fill()
gray(0.96).setStroke()
clipPath.lineWidth = 14 * scale
clipPath.stroke()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
