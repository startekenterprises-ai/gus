import AppKit
import SwiftUI

/// The clickable hand (v0.90.2, the operator's direction):
/// hovering anything clickable in the chat window turns
/// the arrow into a secure-AI hand — the system's own
/// pointing-hand symbol in brand navy, laced with gold
/// circuit traces and nodes, a tiny gold shield on the
/// palm, white-outlined (with a gold edge peeking past
/// the white) so it reads on any background. Borg-tech
/// lacing, but still instantly a hand at cursor size:
/// the fingertip is the hot spot, exactly where the
/// plain near-black rail hand it replaces (v0.75.0)
/// put it. Falls back to the standard pointing hand
/// wherever the symbol can't be had.
///
/// Push/pop, the rail's existing convention: entering a
/// clickable pushes the hand, leaving pops it, and the
/// arrow underneath is whatever it was. The SwiftUI
/// door is `.gusHandCursor()` below — one modifier,
/// balanced by construction.
enum GusHandCursor {
    private static let cursor: NSCursor = make()

    static func push() { cursor.push() }
    static func pop() { NSCursor.pop() }

    /// Brand pair, cursor-bright: the theme's navy, and
    /// a gold lifted toward the dark-mode value so the
    /// traces read against the navy at 28 pt.
    private static let navy = NSColor(
        red: 0x14 / 255, green: 0x26 / 255, blue: 0x4A / 255, alpha: 1)
    private static let gold = NSColor(
        red: 0xD4 / 255, green: 0xAF / 255, blue: 0x37 / 255, alpha: 1)

    private static func make() -> NSCursor {
        guard let symbol = NSImage(systemSymbolName: "hand.point.up.fill",
                                   accessibilityDescription: "Pointing hand")
        else { return .pointingHand }
        let configured = symbol.withSymbolConfiguration(
            NSImage.SymbolConfiguration(pointSize: 28, weight: .semibold)) ?? symbol
        let drawn = configured.size
        let canvas = NSSize(width: drawn.width + 6, height: drawn.height + 6)
        let origin = NSPoint(x: (canvas.width - drawn.width) / 2,
                             y: (canvas.height - drawn.height) / 2)
        let outline = tinted(configured, color: .white)
        let edge = tinted(configured, color: gold)
        let hand = tinted(configured, color: navy)
        let lacing = circuitLacing(over: configured)
        // The drawing handler re-runs at the display's
        // backing scale, so the hand stays crisp on
        // Retina instead of shipping a 1x bitmap.
        let image = NSImage(size: canvas, flipped: false) { _ in
            // Gold edge first, a step wider, then the
            // white outline over it, then the navy hand
            // and its lacing on top.
            for (dx, dy) in Self.ringOffsets(1.7) {
                edge.draw(at: NSPoint(x: origin.x + dx, y: origin.y + dy),
                          from: .zero, operation: .sourceOver, fraction: 1)
            }
            for (dx, dy) in Self.ringOffsets(1.05) {
                outline.draw(at: NSPoint(x: origin.x + dx, y: origin.y + dy),
                             from: .zero, operation: .sourceOver, fraction: 1)
            }
            hand.draw(at: origin, from: .zero,
                      operation: .sourceOver, fraction: 1)
            lacing.draw(at: origin, from: .zero,
                        operation: .sourceOver, fraction: 1)
            return true
        }
        // The fingertip is the business end: just under
        // the glyph's top edge, a little left of center
        // (hot spots read from the image's top-left).
        let hotSpot = NSPoint(
            x: origin.x + drawn.width * 0.44,
            y: (canvas.height - (origin.y + drawn.height)) + drawn.height * 0.05)
        return NSCursor(image: image, hotSpot: hotSpot)
    }

    /// Eight nudges around a point — the outline passes.
    private static func ringOffsets(_ step: CGFloat) -> [(CGFloat, CGFloat)] {
        let diag = step * 0.72
        return [(step, 0), (-step, 0), (0, step), (0, -step),
                (diag, diag), (diag, -diag), (-diag, diag), (-diag, -diag)]
    }

    /// The gold lacing, drawn in the glyph's own
    /// coordinate space (origin bottom-left, fractions
    /// of the glyph so it tracks any symbol size):
    /// right-angled circuit traces running fingertip to
    /// wrist, a node at every trace end and junction,
    /// and the tiny shield on the palm. The whole
    /// overlay is masked to the hand's silhouette
    /// (destinationIn against the symbol), so no trace
    /// ever strays onto the background — the lacing
    /// lives on the hand or nowhere.
    private static func circuitLacing(over symbol: NSImage) -> NSImage {
        let size = symbol.size
        func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint {
            NSPoint(x: size.width * x, y: size.height * y)
        }
        let overlay = NSImage(size: size)
        overlay.lockFocus()
        let lineWidth = max(1.4, size.width * 0.055)
        gold.setStroke()
        // Fingertip down the index finger, bending into
        // the palm and out to a node on the left.
        trace([point(0.44, 0.94), point(0.44, 0.70),
               point(0.36, 0.62), point(0.36, 0.40),
               point(0.28, 0.32)], lineWidth: lineWidth)
        // A branch across the palm toward the shield.
        trace([point(0.36, 0.48), point(0.52, 0.48),
               point(0.60, 0.42)], lineWidth: lineWidth)
        // The wrist trace, rising to meet the palm.
        trace([point(0.50, 0.05), point(0.50, 0.18),
               point(0.62, 0.18)], lineWidth: lineWidth)
        // Nodes: trace ends and the palm junction, gold
        // rings with navy hearts.
        for node in [point(0.44, 0.94), point(0.28, 0.32),
                     point(0.36, 0.48), point(0.62, 0.18)] {
            let radius = lineWidth * 0.95
            gold.setFill()
            NSBezierPath(ovalIn: NSRect(
                x: node.x - radius, y: node.y - radius,
                width: radius * 2, height: radius * 2)).fill()
            navy.setFill()
            let heart = radius * 0.45
            NSBezierPath(ovalIn: NSRect(
                x: node.x - heart, y: node.y - heart,
                width: heart * 2, height: heart * 2)).fill()
        }
        // The tiny shield on the palm — the same mark
        // the Shield receipts wear, in gold.
        if let shield = NSImage(systemSymbolName: "shield.fill",
                                accessibilityDescription: "Shield") {
            let configured = shield.withSymbolConfiguration(
                NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)) ?? shield
            let side = size.width * 0.34
            let center = point(0.62, 0.30)
            tinted(configured, color: gold).draw(
                in: NSRect(x: center.x - side / 2, y: center.y - side / 2,
                           width: side, height: side),
                from: .zero, operation: .sourceOver, fraction: 1)
        }
        // Mask to the silhouette: keep the lacing only
        // where the hand itself is.
        symbol.draw(at: .zero, from: .zero,
                    operation: .destinationIn, fraction: 1)
        overlay.unlockFocus()
        return overlay
    }

    /// One right-angled circuit trace.
    private static func trace(_ points: [NSPoint], lineWidth: CGFloat) {
        guard let first = points.first else { return }
        let path = NSBezierPath()
        path.move(to: first)
        for point in points.dropFirst() {
            path.line(to: point)
        }
        path.lineWidth = lineWidth
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.stroke()
    }

    /// A copy of a template symbol, tinted: draw the
    /// silhouette, then flood it with the color —
    /// sourceAtop keeps the flood inside the shape.
    private static func tinted(_ symbol: NSImage, color: NSColor) -> NSImage {
        let copy = NSImage(size: symbol.size)
        copy.lockFocus()
        symbol.draw(at: .zero, from: .zero, operation: .sourceOver, fraction: 1)
        color.set()
        NSRect(origin: .zero, size: symbol.size).fill(using: .sourceAtop)
        copy.unlockFocus()
        return copy
    }
}

/// The hand on hover, balanced by construction: the
/// modifier remembers whether it holds a push, so a
/// view that disappears mid-hover (a section switch
/// under the pointer) pops on the way out instead of
/// stranding the hand over the next screen, and
/// nested clickables push and pop in pairs.
struct GusHandCursorModifier: ViewModifier {
    @State private var inside = false

    func body(content: Content) -> some View {
        content
            .onHover { hovering in
                if hovering && !inside {
                    inside = true
                    GusHandCursor.push()
                } else if !hovering && inside {
                    inside = false
                    GusHandCursor.pop()
                }
            }
            .onDisappear {
                if inside {
                    inside = false
                    GusHandCursor.pop()
                }
            }
    }
}

extension View {
    /// Hovering this view wears the secure-AI hand;
    /// leaving restores the arrow underneath.
    func gusHandCursor() -> some View {
        modifier(GusHandCursorModifier())
    }
}
