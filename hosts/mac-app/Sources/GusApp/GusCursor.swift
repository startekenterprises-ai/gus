import AppKit
import SwiftUI

/// The clickable spear (v0.90.3, the operator's
/// direction): hovering anything clickable in the
/// chat window turns the arrow into an Agent-Shield
/// jousting spear — a slim navy spearhead where the
/// arrow's point was (the tip is the hot spot), a
/// gold shaft running down to the tail, and a small
/// knight's shield there, navy with a gold border
/// and cross, like the wall decoration. Reads
/// instantly as a pointer, clearly Shield.
///
/// It replaces the v0.90.2 circuit-laced hand, which
/// was too much — visually and for an older patched
/// iMac mid-build, where it blipped. This one is
/// deliberately light:
///  - The image is drawn ONCE into a bitmap (2x for
///    Retina) and cached in a singleton cursor; no
///    drawing handler re-runs on hover, no symbol
///    tinting passes, no masking composite — a
///    handful of bezier fills, ever.
///  - Push/pop is depth-counted: moving between
///    adjacent or nested clickables never pops back
///    to the arrow in between (that pop-push pair
///    was the visible blip); only the outermost
///    enter pushes and the outermost leave pops.
///  - The hover modifier tracks inside-ness in a
///    reference box, so hover never toggles @State
///    and never re-renders the view under the
///    pointer.
enum GusHandCursor {
    private static let cursor: NSCursor = make()

    /// How many clickables the pointer is currently
    /// inside. Hover callbacks land on the main
    /// thread, so a plain counter is safe.
    private static var depth = 0

    static func push() {
        depth += 1
        if depth == 1 { cursor.push() }
    }

    static func pop() {
        guard depth > 0 else { return }
        depth -= 1
        if depth == 0 { NSCursor.pop() }
    }

    /// Brand pair, cursor-bright: the theme's navy,
    /// and a gold lifted so the shaft and shield
    /// border read against it at cursor size.
    private static let navy = NSColor(
        red: 0x14 / 255, green: 0x26 / 255, blue: 0x4A / 255, alpha: 1)
    private static let gold = NSColor(
        red: 0xD4 / 255, green: 0xAF / 255, blue: 0x37 / 255, alpha: 1)

    /// Canvas in points; the bitmap is drawn at twice
    /// this and scaled down, so Retina stays crisp
    /// without a drawing handler.
    private static let side: CGFloat = 28

    private static func make() -> NSCursor {
        let image = NSImage(size: NSSize(width: side * 2, height: side * 2))
        image.lockFocus()
        let scale = NSAffineTransform()
        scale.scale(by: 2)
        scale.concat()
        draw()
        image.unlockFocus()
        image.size = NSSize(width: side, height: side)
        // The spear tip is the business end (hot spots
        // read from the image's top-left; the tip sits
        // at (3.5, 24.5) in bottom-left drawing space).
        return NSCursor(image: image, hotSpot: NSPoint(x: 3.5, y: side - 24.5))
    }

    /// One pass, bottom-left origin, 28x28 points:
    /// white halo so it reads on any background, gold
    /// shaft, navy spearhead with a gold edge, and
    /// the knight's shield at the tail.
    private static func draw() {
        let tip = NSPoint(x: 3.5, y: 24.5)
        let shaftEnd = NSPoint(x: 19.5, y: 8.5)

        // Halo: a fat white stroke under the shaft —
        // one pass, no offset rings.
        NSColor.white.setStroke()
        let halo = NSBezierPath()
        halo.move(to: tip)
        halo.line(to: shaftEnd)
        halo.lineWidth = 6
        halo.lineCapStyle = .round
        halo.stroke()

        // Gold shaft.
        gold.setStroke()
        let shaft = NSBezierPath()
        shaft.move(to: NSPoint(x: 10.5, y: 17.5))
        shaft.line(to: shaftEnd)
        shaft.lineWidth = 3
        shaft.lineCapStyle = .round
        shaft.stroke()

        // Navy spearhead: a leaf along the diagonal,
        // tip at the hot spot, gold edge.
        let head = NSBezierPath()
        head.move(to: tip)
        head.curve(to: NSPoint(x: 13.5, y: 18.9),
                   controlPoint1: NSPoint(x: 7.5, y: 23.5),
                   controlPoint2: NSPoint(x: 11.5, y: 21.5))
        head.line(to: NSPoint(x: 11.3, y: 16.7))
        head.line(to: NSPoint(x: 9.0, y: 14.4))
        head.curve(to: tip,
                   controlPoint1: NSPoint(x: 6.5, y: 16.5),
                   controlPoint2: NSPoint(x: 4.5, y: 20.5))
        head.close()
        navy.setFill()
        head.fill()
        gold.setStroke()
        head.lineWidth = 1.2
        head.lineJoinStyle = .round
        head.stroke()

        // The knight's shield at the tail: navy field,
        // gold border, gold cross.
        let shield = NSBezierPath()
        shield.move(to: NSPoint(x: 15, y: 14.5))
        shield.line(to: NSPoint(x: 25, y: 14.5))
        shield.curve(to: NSPoint(x: 20, y: 2),
                     controlPoint1: NSPoint(x: 25, y: 8),
                     controlPoint2: NSPoint(x: 23.5, y: 4.5))
        shield.curve(to: NSPoint(x: 15, y: 14.5),
                     controlPoint1: NSPoint(x: 16.5, y: 4.5),
                     controlPoint2: NSPoint(x: 15, y: 8))
        shield.close()
        NSColor.white.setStroke()
        shield.lineWidth = 3
        shield.stroke()
        navy.setFill()
        shield.fill()
        gold.setStroke()
        shield.lineWidth = 1.4
        shield.stroke()

        gold.setStroke()
        let cross = NSBezierPath()
        cross.move(to: NSPoint(x: 20, y: 13.2))
        cross.line(to: NSPoint(x: 20, y: 5.2))
        cross.move(to: NSPoint(x: 16.8, y: 10.6))
        cross.line(to: NSPoint(x: 23.2, y: 10.6))
        cross.lineWidth = 1.6
        cross.lineCapStyle = .round
        cross.stroke()
    }
}

/// Inside-ness without @State churn: mutating a
/// reference box never invalidates the view, so
/// hovering costs no re-render. @State only holds
/// the box itself, set once and never changed.
private final class GusHoverBox {
    var inside = false
}

/// The spear on hover, balanced by construction:
/// the modifier remembers whether it holds a push,
/// so a view that disappears mid-hover (a section
/// switch under the pointer) pops on the way out
/// instead of stranding the spear, and the depth
/// counter in GusHandCursor keeps nested and
/// adjacent clickables from blipping through the
/// arrow between them.
struct GusHandCursorModifier: ViewModifier {
    @State private var box = GusHoverBox()

    func body(content: Content) -> some View {
        content
            .onHover { hovering in
                if hovering && !box.inside {
                    box.inside = true
                    GusHandCursor.push()
                } else if !hovering && box.inside {
                    box.inside = false
                    GusHandCursor.pop()
                }
            }
            .onDisappear {
                if box.inside {
                    box.inside = false
                    GusHandCursor.pop()
                }
            }
    }
}

extension View {
    /// Hovering this view wears the Shield spear;
    /// leaving restores the arrow underneath.
    func gusHandCursor() -> some View {
        modifier(GusHandCursorModifier())
    }
}
