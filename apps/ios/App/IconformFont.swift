import CoreText
import Foundation
import SwiftUI

/// Iconform (v0.94.17, Glenn): our own GUS font —
/// squared ring letterforms matching the app icon,
/// A-Z, 0-9, space, period, hyphen, exclamation;
/// lowercase maps to the uppercase glyphs (v1).
/// The TTF masters ride the repo as base64 text
/// (the push path is text-only, same as the icon),
/// bundled as .b64 resources and registered with
/// CoreText at launch — no build-script decode, so
/// GUI and CLI builds behave identically. OFL 1.1,
/// StarTek; see assets/fonts/iconform/LICENSE.txt.
enum IconformFont {
    private static var registered = false

    static func register() {
        guard !registered else { return }
        registered = true
        for name in ["Iconform-Regular", "Iconform-Bold"] {
            guard let url = Bundle.main.url(
                forResource: name + ".ttf", withExtension: "b64"),
                  let text = try? String(contentsOf: url, encoding: .utf8),
                  let data = Data(base64Encoded: text,
                                  options: .ignoreUnknownCharacters)
            else { continue }
            let tmp = FileManager.default.temporaryDirectory
                .appendingPathComponent(name + ".ttf")
            guard (try? data.write(to: tmp)) != nil else { continue }
            CTFontManagerRegisterFontsForURL(tmp as CFURL, .process, nil)
        }
    }

    /// Board font for a family pick; Iconform has two
    /// real weights, the rest are system designs.
    static func board(family: String, size: Double,
                      weight: String) -> Font {
        if family == "iconform" {
            register()
            return .custom(weight == "regular"
                           ? "Iconform-Regular" : "Iconform-Bold",
                           size: size)
        }
        let w: Font.Weight
        switch weight {
        case "regular": w = .regular
        case "semibold": w = .semibold
        case "heavy": w = .heavy
        default: w = .bold
        }
        let design: Font.Design
        switch family {
        case "rounded": design = .rounded
        case "serif": design = .serif
        case "monospaced": design = .monospaced
        default: design = .default
        }
        return .system(size: size, weight: w, design: design)
    }
}
