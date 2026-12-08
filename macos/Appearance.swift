import AppKit
import SwiftUI

struct Cover: View {
    let image: NSImage?
    var radius: CGFloat = 12

    var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(colors: [Color(red: 0.34, green: 0.30, blue: 0.24), Color(white: 0.14)],
                               startPoint: .topTrailing, endPoint: .bottomLeading)
                if let image {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: geo.size.width, height: geo.size.height)
                } else {
                    Image(systemName: "music.note").font(.system(size: geo.size.width * 0.29, weight: .light))
                        .foregroundColor(Color(red: 0.91, green: 0.84, blue: 0.71))
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: radius))
        .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(.primary.opacity(0.10), lineWidth: 1))
        .accessibilityHidden(true)
    }
}

enum Theme {
    /// Restrained accent: soft white. The colour in the window comes from the album cover instead.
    static let accent = Color(white: 0.94)
    static let ink = Color(red: 0.10, green: 0.09, blue: 0.08)
}

extension View {
    /// Liquid Glass on macOS 26 and later; frosted material with a light rim on older systems.
    @ViewBuilder
    func glass<S: Shape>(_ shape: S, interactive: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            self.glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(Color.white.opacity(0.10), lineWidth: 1))
        }
        #else
        self.background(.ultraThinMaterial, in: shape)
            .overlay(shape.stroke(Color.white.opacity(0.10), lineWidth: 1))
        #endif
    }
}

/// Capsule buttons: gold for the main action, glass for the rest.
struct PillButtonStyle: ButtonStyle {
    var prominent = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let label = configuration.label
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 16)
            .frame(height: 32)
            .contentShape(Capsule())
        return Group {
            if prominent {
                label.foregroundColor(Theme.ink).background(Capsule().fill(Theme.accent))
                    .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
            } else {
                label.foregroundColor(.primary)
                    .background(Capsule().fill(Color.white.opacity(0.08)))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.09)))
            }
        }
        .opacity(enabled ? (configuration.isPressed ? 0.78 : 1) : 0.45)
        .scaleEffect(configuration.isPressed ? 0.97 : 1)
        .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Empty space you can drag the window by (and double-click to zoom), used behind the toolbar row
/// and the sidebar now that the title bar has no text.
struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 { window?.performZoom(nil) } else { window?.performDrag(with: event) }
        }
    }
    func makeNSView(context: Context) -> NSView { DragView() }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

struct VisualGlass: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    var blending: NSVisualEffectView.BlendingMode = .withinWindow
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        updateNSView(view, context: context)
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = blending
        view.state = .followsWindowActiveState
    }
}

struct CoverShade {
    let hue: Double
    let saturation: Double
    let brightness: Double

    static let neutral = [CoverShade(hue: 0.08, saturation: 0.2, brightness: 0.55),
        CoverShade(hue: 0.12, saturation: 0.23, brightness: 0.53),
        CoverShade(hue: 0.04, saturation: 0.13, brightness: 0.42)]

    @MainActor static func extract(_ image: NSImage?) -> [CoverShade] {
        let size = 40
        guard let image, let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let graphics = NSGraphicsContext(bitmapImageRep: bitmap) else { return neutral }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        image.draw(in: NSRect(x: 0, y: 0, width: CGFloat(size), height: CGFloat(size)))
        NSGraphicsContext.restoreGraphicsState()

        struct Bucket { var score = 0.0; var saturation = 0.0; var brightness = 0.0 }
        var buckets = Array(repeating: Bucket(), count: 24)
        for y in 0..<size {
            for x in 0..<size {
                guard let pixel = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                let s = Double(pixel.saturationComponent), b = Double(pixel.brightnessComponent)
                if pixel.alphaComponent < 0.5 || s < 0.16 || b < 0.13 { continue }
                let bucket = Int((pixel.hueComponent * 24).rounded()) % 24
                let weight = s * s * (0.25 + b)
                buckets[bucket].score += weight
                buckets[bucket].saturation += s * weight
                buckets[bucket].brightness += b * weight
            }
        }
        let sorted = buckets.indices.sorted { buckets[$0].score > buckets[$1].score }
        guard let first = sorted.first, buckets[first].score > 2.5 else { return neutral }
        var chosen: [Int] = [first]
        for index in sorted.dropFirst() where buckets[index].score >= buckets[first].score * 0.07 {
            if chosen.allSatisfy({ min(abs($0 - index), 24 - abs($0 - index)) >= 3 }) { chosen.append(index) }
            if chosen.count == 3 { break }
        }
        while chosen.count < 3 { chosen.append(chosen.last!) }
        return chosen.map {
            CoverShade(hue: Double($0) / 24, saturation: buckets[$0].saturation / buckets[$0].score,
                       brightness: buckets[$0].brightness / buckets[$0].score)
        }
    }

    func color(light: Bool, ground: Bool = false) -> Color {
        if light {
            return Color(hue: hue, saturation: ground ? 0.06 + saturation * 0.1 : 0.12 + saturation * 0.28,
                         brightness: ground ? 0.97 : 0.83 + brightness * 0.12)
        }
        return Color(hue: hue, saturation: ground ? 0.10 + saturation * 0.22 : 0.22 + saturation * 0.45,
                     brightness: ground ? 0.11 : 0.22 + brightness * 0.16)
    }
}

/// A tiny copy of the cover. Scaled up and blurred it turns into soft colour fields.
enum CoverWash {
    @MainActor static func make(_ image: NSImage?) -> NSImage? {
        guard let image else { return nil }
        let size = 18
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let graphics = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        graphics.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: CGFloat(size), height: CGFloat(size)))
        NSGraphicsContext.restoreGraphicsState()
        let wash = NSImage(size: NSSize(width: size, height: size))
        wash.addRepresentation(bitmap)
        return wash
    }
}

/// Fine film grain, made once and tiled over the background for texture.
enum Grain {
    @MainActor static let image: NSImage = {
        let size = 180
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                      bitsPerSample: 8, samplesPerPixel: 1, hasAlpha: false, isPlanar: false,
                                      colorSpaceName: .deviceWhite, bytesPerRow: size, bitsPerPixel: 8)!
        if let pixels = bitmap.bitmapData {
            for index in 0..<(size * size) { pixels[index] = UInt8.random(in: 0...255) }
        }
        let image = NSImage(size: NSSize(width: size, height: size))
        image.addRepresentation(bitmap)
        return image
    }()
}

struct MovingCoverBackdrop: View {
    let shades: [CoverShade]
    var wash: NSImage? = nil
    @Environment(\.colorScheme) var scheme
    @Environment(\.accessibilityReduceMotion) var motionOff
    var animated = true
    /// When given, the flow follows this clock (slower while paused) instead of the wall clock.
    var pace: EasedClock? = nil

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: motionOff || !animated)) { tick in
            scene(at: tick.date)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func scene(at date: Date) -> some View {
        let light = scheme == .light
        let ground = shades[0].color(light: light, ground: true)
        let time: Double = (motionOff || !animated) ? 0
            : (pace?.value(at: date) ?? date.timeIntervalSinceReferenceDate).truncatingRemainder(dividingBy: 36_000)
        return ZStack {
            ground
            if let wash {
                GeometryReader { area in
                    let side = max(area.size.width, area.size.height) * 1.5
                    ZStack {
                        Image(nsImage: wash).resizable().interpolation(.high)
                            .frame(width: side, height: side)
                            .rotationEffect(.degrees((time * 4.5).truncatingRemainder(dividingBy: 360)))
                            .offset(x: CGFloat(cos(time / 9)) * area.size.width * 0.09,
                                    y: CGFloat(sin(time / 11)) * area.size.height * 0.09)
                            .opacity(animated ? 0.62 : 0.30)
                        Image(nsImage: wash).resizable().interpolation(.high)
                            .frame(width: side * 0.78, height: side * 0.78)
                            .rotationEffect(.degrees(90 - (time * 6.5).truncatingRemainder(dividingBy: 360)))
                            .offset(x: CGFloat(sin(time / 7)) * area.size.width * 0.12,
                                    y: CGFloat(cos(time / 13)) * area.size.height * 0.1)
                            .opacity(animated ? 0.45 : 0.18)
                    }
                    .frame(width: area.size.width, height: area.size.height)
                    .saturation(1.5)
                    .blur(radius: 46)
                    .drawingGroup()
                }
            }
            Canvas { context, size in paint(context, size: size, time: time, light: light) }
                .opacity(wash == nil ? 1 : 0.62)
            // Darken the edges so the lyrics stay easy to read.
            RadialGradient(colors: [.clear, .black.opacity(0.48)], center: .center, startRadius: 120, endRadius: 1100)
            LinearGradient(colors: [.clear, ground.opacity(light ? 0.25 : 0.38)], startPoint: .leading, endPoint: .trailing)
            Image(nsImage: Grain.image).resizable(resizingMode: .tile)
                .blendMode(.overlay).opacity(0.075)
        }
        .clipped()
    }

    private func paint(_ context: GraphicsContext, size: CGSize, time: Double, light: Bool) {
        let origins = [CGPoint(x: 0.15, y: 0.28), CGPoint(x: 0.82, y: 0.33), CGPoint(x: 0.49, y: 0.98)]
        let bounds = Path(CGRect(origin: .zero, size: size))
        let radius = max(size.width, size.height) * 0.64
        for (index, shade) in shades.enumerated() {
            let phase: Double = time / (3.4 + Double(index) * 0.65) + Double(index) * 2.1
            let x = origins[index].x + CGFloat(sin(phase)) * 0.16
            let y = origins[index].y + CGFloat(cos(phase + 0.6)) * 0.19
            let center = CGPoint(x: x * size.width, y: y * size.height)
            let color = shade.color(light: light)
            let gradient = Gradient(stops: [
                Gradient.Stop(color: color.opacity(0.92), location: 0),
                Gradient.Stop(color: color.opacity(0.63), location: 0.34),
                Gradient.Stop(color: color.opacity(0), location: 1),
            ])
            let fill = GraphicsContext.Shading.radialGradient(gradient, center: center, startRadius: 8, endRadius: radius)
            context.fill(bounds, with: fill)
        }
    }
}

/// Colours and colour wash of one cover, worked out once and remembered.
@MainActor
final class CoverLook {
    let shades: [CoverShade]
    let wash: NSImage?
    private static var cache: [String: CoverLook] = [:]

    init(shades: [CoverShade], wash: NSImage?) {
        self.shades = shades
        self.wash = wash
    }

    static func of(_ cover: String?, store: PlayerStore) -> CoverLook {
        guard let cover else { return CoverLook(shades: CoverShade.neutral, wash: nil) }
        if let known = cache[cover] { return known }
        let image = store.thumbnail(cover, side: 256)
        let look = CoverLook(shades: CoverShade.extract(image), wash: CoverWash.make(image))
        if cache.count > 300 { cache.removeAll() }
        cache[cover] = look
        return look
    }
}

/// Background coloured by a cover. A new cover fades in over the old one instead of switching at once.
struct ArtworkPalette: ViewModifier {
    let cover: String?
    let store: PlayerStore
    let animated: Bool
    var pace: EasedClock? = nil
    /// Paused: the light is turned down — darker, paler. Eased slowly in and out.
    var dimmed = false

    func body(content: Content) -> some View {
        content.background(
            ZStack {
                let look = CoverLook.of(cover, store: store)
                MovingCoverBackdrop(shades: look.shades, wash: look.wash, animated: animated, pace: pace)
                    .id(cover ?? "none")
                    .transition(.opacity)
            }
            .animation(.easeInOut(duration: 0.6), value: cover)
            .saturation(dimmed ? 0.55 : 1)
            .overlay(Color.black.opacity(dimmed ? 0.3 : 0).allowsHitTesting(false))
            .animation(.easeInOut(duration: 1.6), value: dimmed)
            .ignoresSafeArea()
        )
    }
}

extension View {
    func artworkPalette(_ cover: String?, store: PlayerStore, animated: Bool = true,
                        pace: EasedClock? = nil, dimmed: Bool = false) -> some View {
        modifier(ArtworkPalette(cover: cover, store: store, animated: animated, pace: pace, dimmed: dimmed))
    }
}
