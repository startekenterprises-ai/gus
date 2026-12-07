import SwiftUI

/// Mouth patches (v0.73.0 — the avatar panel's option B,
/// 8 of 9 seats, Glenn's 👍): the ellipse rig's successor.
/// The base portrait stays LOCKED; only the mouth region
/// swaps, as a set of still patches — one per viseme —
/// composited over the base at a fixed rect. The panel's
/// reasoning: the eye forgives a cut faster than a melt,
/// and the warp is what always failed. The phoneme timing
/// was already solved (VisemeSync); what was missing was
/// a mouth worth timing.
///
/// The set is keyed by PORTRAIT, never by persona: a
/// Wildcard custom borrows a shipped portrait and inherits
/// its patches, and a face with no set in the table — a
/// custom photo, a future portrait — keeps the ellipse
/// rig, which remains in CallView as the per-portrait
/// fallback the panel required. Rest has no patch: the
/// base portrait IS the resting mouth.
///
/// The rects are the extraction rects from the offline
/// patch pipeline (rects.json in the avatar assets): the
/// mouth bbox expanded to cover the lips, the smile-crease
/// zone, and the jaw's travel, recorded in 0–1000 portrait
/// space and carried here normalized to 0–1 over the full
/// portrait. Each patch PNG was cropped from exactly this
/// rect of its viseme variant and given an elliptical
/// alpha feather, so compositing is a plain draw at this
/// rect over the locked base — pixel-registered, no seam.
/// Placement therefore does not ride the landmark mouth
/// center the ellipse used; the landmark GATE still
/// applies in full — no placed face, no patches drawn
/// (see AvatarFaceView in CallView.swift).
enum MouthPatchSet {
    /// One portrait's patch rect, normalized 0–1 over
    /// the full portrait image: origin at the patch's
    /// top-left, size as a fraction of the portrait.
    struct PatchRect: Equatable {
        let x: Double
        let y: Double
        let width: Double
        let height: Double
    }

    /// The ten shipped portraits' rects, from the
    /// extraction table. A portrait absent here has no
    /// patch set and keeps the ellipse.
    static let rects: [String: PatchRect] = [
        "Avatar": PatchRect(x: 0.2365, y: 0.6540, width: 0.5260, height: 0.3460),
        "AvatarGirl": PatchRect(x: 0.3600, y: 0.5042, width: 0.3000, height: 0.2520),
        "AvatarPriest": PatchRect(x: 0.3215, y: 0.5324, width: 0.3620, height: 0.2464),
        "AvatarDevil": PatchRect(x: 0.3085, y: 0.5256, width: 0.3580, height: 0.3248),
        "AvatarTherapist": PatchRect(x: 0.3315, y: 0.4994, width: 0.3300, height: 0.2660),
        "AvatarDebbie": PatchRect(x: 0.3610, y: 0.4888, width: 0.2840, height: 0.2940),
        "AvatarDoctor": PatchRect(x: 0.3575, y: 0.4758, width: 0.3300, height: 0.2940),
        "AvatarShield": PatchRect(x: 0.3125, y: 0.5180, width: 0.3500, height: 0.3080),
        "AvatarNicole": PatchRect(x: 0.2695, y: 0.4796, width: 0.4100, height: 0.3444),
        "AvatarSanta": PatchRect(x: 0.3465, y: 0.5389, width: 0.3340, height: 0.2436),
    ]

    /// The patch rect for a portrait, or nil when the
    /// portrait has no set (the ellipse fallback).
    static func rect(for portrait: String) -> PatchRect? {
        rects[portrait]
    }

    /// The asset-catalog name of one viseme's patch for a
    /// portrait — "<Portrait>Mouth<Viseme>", the imageset
    /// the build script decodes. Nil for rest (the base
    /// portrait is the resting mouth) and for a portrait
    /// with no set.
    static func assetName(portrait: String, viseme: Viseme) -> String? {
        guard rects[portrait] != nil else { return nil }
        switch viseme {
        case .rest: return nil
        case .closed: return "\(portrait)MouthClosed"
        case .open: return "\(portrait)MouthOpen"
        case .wide: return "\(portrait)MouthWide"
        case .round: return "\(portrait)MouthRound"
        case .teeth: return "\(portrait)MouthTeeth"
        case .small: return "\(portrait)MouthSmall"
        }
    }
}

/// The patch player's state (v0.73.0): which patch is up,
/// which one it is crossfading from, and when the switch
/// landed. Advanced once per patch-layer tick, the same
/// no-publishing pattern as MouthFlap — the TimelineView's
/// clock is the redraw, nothing here invalidates a view.
///
/// Two panel conditions live here. THE CROSSFADE: a
/// switch blends over 40 ms — the outgoing patch fades as
/// the incoming one lands — so a swap reads as motion,
/// not a cut. THE HOLD: a shape, once up, stays at least
/// 60 ms before the next switch may land. Timeline mode
/// arrives pre-held (VisemeSync.heldSegments merges the
/// short segments away), so the hold here is the guard
/// for the segment-less amplitude path, where buckets
/// could otherwise strobe at syllable edges.
final class MouthPatchPlayer: ObservableObject {
    /// The flicker guard: a shape's minimum time on the
    /// face before the next switch may land.
    static let minHold: Double = 0.06
    /// The blend window after a switch.
    static let crossfade: Double = 0.04

    private(set) var current: Viseme = .rest
    private(set) var previous: Viseme = .rest
    private var switchedAt: Date?

    /// Advance toward `desired` at `date` and report the
    /// frame to draw: the current shape, the shape it is
    /// fading from, and the blend (0 at the switch, 1 when
    /// the crossfade completes). A switch the hold has not
    /// released yet simply does not happen this tick; the
    /// next tick re-asks with the then-current desire.
    func advance(desired: Viseme, at date: Date)
        -> (current: Viseme, previous: Viseme, blend: Double) {
        if desired != current {
            let held = switchedAt.map {
                date.timeIntervalSince($0) < Self.minHold
            } ?? false
            if !held {
                previous = current
                current = desired
                switchedAt = date
            }
        }
        guard let switchedAt else { return (current, current, 1) }
        let elapsed = date.timeIntervalSince(switchedAt)
        let blend = min(max(elapsed / Self.crossfade, 0), 1)
        return (current, previous, blend)
    }
}
