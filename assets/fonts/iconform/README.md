# Iconform

A squared display typeface by StarTek: continuous squared ring
letterforms with curved corners, each glyph filling ~95% of its em
square (bold weight pulls the counter in to ~90%). Designed to match
the GUS app icon geometry — the letter is the icon shape.

- Glyphs: A-Z, 0-9, space, period, hyphen, exclamation (v1).
  Lowercase maps to the uppercase glyphs (display font).
- Weights: Regular (stroke 110/1000 em), Bold (165/1000 em).
- Files ride the repo as base64 text (`Iconform-*.ttf.b64`, decode to
  TTF) like the icon masters, because the push path is text-only.
- Regenerate with `python3 generate.py <specimen.png>`
  (needs fontTools + shapely).
- License: SIL OFL 1.1, see LICENSE.txt. Not yet wired into the apps'
  name tags — bundling into iOS/Watch targets is a follow-up build.
