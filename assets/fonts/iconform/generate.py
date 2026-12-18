#!/usr/bin/env python3
"""Iconform: squared ring letterforms with curved corners, filling ~95% of
the em square (bold counter ~90%). StarTek, 2026. Generates TTFs via
fontTools from geometric outlines (shapely booleans), plus a specimen PNG.
Lowercase maps to uppercase glyphs in v1 (display font)."""
import math, os, sys
from shapely.geometry import box, LineString, Polygon
from shapely.ops import unary_union

X0, X1, Y0, Y1 = 25, 975, 0, 950   # glyph box: 95% of 1000-unit em
CX, CY = 500, 475
R = 200                            # outer corner radius

def RR(x0, y0, x1, y1, r):
    r = max(1, min(r, (x1-x0)/2-1, (y1-y0)/2-1))
    return box(x0+r, y0+r, x1-r, y1-r).buffer(r, resolution=24)

def glyphs(s):
    """s = stroke width. Returns dict char -> shapely geometry."""
    def ring(x0=X0, y0=Y0, x1=X1, y1=Y1, r=R):
        return RR(x0, y0, x1, y1, r).difference(RR(x0+s, y0+s, x1-s, y1-s, max(20, r-s)))
    def vb(x, y0=Y0, y1=Y1): return box(x, y0, x+s, y1)
    def hb(y, x0=X0, x1=X1): return box(x0, y, x1, y+s)
    def diag(p1, p2, w=None):
        return LineString([p1, p2]).buffer((w or s)/2, cap_style=2, join_style=1, resolution=16)
    def poly(pts): return Polygon(pts)
    def cut(g, x0, y0, x1, y1): return g.difference(box(x0, y0, x1, y1))
    def U(*gs): return unary_union(list(gs))
    mid = CY - s/2
    G = {}
    G['A'] = U(diag((X0+s/2, Y0), (CX, Y1)), diag((X1-s/2, Y0), (CX, Y1)), hb(280, 220, 780))
    G['B'] = U(vb(X0), ring(X0, CY, X1, Y1, 170), ring(X0, Y0, X1, CY+s, 170))
    G['C'] = cut(ring(), 600, 300, X1+10, 650)
    G['D'] = U(vb(X0), ring())
    G['E'] = U(vb(X0), hb(Y1-s), hb(mid, X0, 800), hb(Y0))
    G['F'] = U(vb(X0), hb(Y1-s), hb(mid, X0, 800))
    G['G'] = U(cut(ring(), 610, CY+s, X1+10, 770), hb(mid, CX, X1))
    G['H'] = U(vb(X0), vb(X1-s), hb(mid))
    G['I'] = U(hb(Y1-s), hb(Y0), vb(CX-s/2))
    G['J'] = U(hb(Y1-s, 560, X1), vb(X1-s), cut(ring(X0, Y0, X1, 560, 200), X0-10, 300, X1-s, 580))
    G['K'] = U(vb(X0), diag((X1-40, Y1), (X0+s, CY)), diag((X0+s, CY-40), (X1-40, Y0)))
    G['L'] = U(vb(X0), hb(Y0))
    G['M'] = U(vb(X0), vb(X1-s), diag((X0+s/2, Y1), (CX, 430)), diag((X1-s/2, Y1), (CX, 430)))
    G['N'] = U(vb(X0), vb(X1-s), diag((X0+s/2, Y1), (X1-s/2, Y0)))
    G['O'] = ring()
    G['P'] = U(vb(X0), ring(X0, CY, X1, Y1, 180))
    G['Q'] = U(ring(), diag((640, 190), (X1-10, Y0+10), s*1.05))
    G['R'] = U(vb(X0), ring(X0, CY, X1, Y1, 180), diag((CX, CY), (X1-40, Y0)))
    top = cut(ring(X0, CY, X1, Y1, 180), 610, CY-10, X1+10, 700)
    bot = cut(ring(X0, Y0, X1, CY+s, 180), X0-10, 250, 390, CY+s+10)
    G['S'] = U(top, bot, hb(mid))
    G['T'] = U(hb(Y1-s), vb(CX-s/2))
    G['U'] = cut(ring(), X0+s, 640, X1-s, Y1+10)
    G['V'] = U(diag((X0+s/2, Y1), (CX, Y0)), diag((X1-s/2, Y1), (CX, Y0)))
    G['W'] = LineString([(X0+s/2, Y1), (262, Y0), (CX, 590), (738, Y0), (X1-s/2, Y1)]).buffer(s/2, cap_style=2, join_style=1, resolution=16)
    G['X'] = U(diag((X0+30, Y1), (X1-30, Y0)), diag((X0+30, Y0), (X1-30, Y1)))
    G['Y'] = U(diag((X0+s/2, Y1), (CX, CY)), diag((X1-s/2, Y1), (CX, CY)), vb(CX-s/2, Y0, CY+s/2))
    G['Z'] = U(hb(Y1-s), hb(Y0), diag((X1-s/2, Y1-s), (X0+s/2, s)))
    G['0'] = ring()
    G['1'] = U(diag((300, 700), (CX, Y1)), vb(CX-s/2), hb(Y0, 220, 780))
    G['2'] = U(cut(ring(X0, CY, X1, Y1, 180), X0-10, CY-10, 390, 700),
               diag((X1-s, CY+60), (X0+s/2, s)), hb(Y0))
    G['3'] = U(cut(ring(X0, CY, X1, Y1, 180), X0-10, CY, 400, 720),
               cut(ring(X0, Y0, X1, CY+s, 180), X0-10, 230, 400, CY+s))
    G['4'] = U(vb(620), hb(330), diag((620+s/2, Y1), (X0+s/2, 330+s/2)))
    G['5'] = U(hb(Y1-s), vb(X0, CY, Y1), cut(ring(X0, Y0, X1, CY+s, 180), X0-10, 300, 390, CY+s+10))
    G['6'] = U(ring(X0, Y0, X1, 580, 190), cut(ring(X0, 380, X1, Y1, 190), 610, 560, X1+10, 800))
    G['7'] = U(hb(Y1-s), diag((X1-s/2, Y1-s), (360, Y0)))
    G['8'] = U(ring(X0, CY, X1, Y1, 180), ring(X0, Y0, X1, CY+s, 180))
    G['9'] = U(ring(X0, 370, X1, Y1, 190), cut(ring(X0, Y0, X1, 570, 190), X0-10, 150, 390, 390))
    G[' '] = Polygon()
    G['.'] = RR(CX-s/2, Y0, CX+s/2, s, s/2)
    G['-'] = hb(mid, 220, 780)
    G['!'] = U(vb(CX-s/2, 260, Y1), RR(CX-s/2, Y0, CX+s/2, s, s/2))
    return G

WEIGHTS = {"Regular": 110, "Bold": 165}

def build_ttf(weight, s, path):
    from fontTools.fontBuilder import FontBuilder
    from fontTools.pens.ttGlyphPen import TTGlyphPen
    gs = glyphs(s)
    order = [".notdef"] + [c for c in "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 .-!"]
    cmap = {}
    for c in order[1:]:
        cmap[ord(c)] = c if c != " " else "space"
        if c.isalpha(): cmap[ord(c.lower())] = c
    names = [".notdef"] + [("space" if c == " " else c) for c in order[1:]]
    fb = FontBuilder(1000, isTTF=True)
    fb.setupGlyphOrder(names)
    fb.setupCharacterMap(cmap)
    glyph_objs, metrics = {}, {}
    for name in names:
        pen = TTGlyphPen(None)
        if name != ".notdef":
            geom = gs[" " if name == "space" else name]
            if not geom.is_empty:
                geom = geom.simplify(2.0)
                polys = list(geom.geoms) if geom.geom_type == "MultiPolygon" else [geom]
                for p in polys:
                    for ring_coords, ccw in [(p.exterior, True)] + [(i, False) for i in p.interiors]:
                        pts = list(ring_coords.coords)[:-1]
                        # TrueType: outer contours clockwise (y-up), holes counter
                        area = sum((pts[(i+1) % len(pts)][0]-pts[i][0])*(pts[(i+1) % len(pts)][1]+pts[i][1]) for i in range(len(pts)))
                        if (area > 0) != ccw: pts.reverse()
                        pen.moveTo(pts[0])
                        for pt in pts[1:]: pen.lineTo(pt)
                        pen.closePath()
        glyph_objs[name] = pen.glyph()
        metrics[name] = (1000, 25)
    fb.setupGlyf(glyph_objs)
    fb.setupHorizontalMetrics(metrics)
    fb.setupHorizontalHeader(ascent=950, descent=0)
    fb.setupNameTable({
        "familyName": "Iconform", "styleName": weight,
        "uniqueFontIdentifier": f"Iconform {weight} 1.0 StarTek",
        "fullName": f"Iconform {weight}", "psName": f"Iconform-{weight}",
        "version": "Version 1.0",
        "copyright": "Copyright 2026 StarTek Enterprise Solutions LLC. Squared ring letterforms filling the icon grid.",
        "licenseDescription": "SIL Open Font License 1.1 (see LICENSE.txt).",
    })
    fb.setupOS2(sTypoAscender=950, sTypoDescender=0, usWinAscent=950, usWinDescent=0,
                fsSelection=0x20 if weight == "Bold" else 0x40,
                usWeightClass=700 if weight == "Bold" else 400)
    fb.setupHead(unitsPerEm=1000, macStyle=1 if weight=="Bold" else 0)
    fb.setupPost()
    fb.save(path)
    return path

def specimen(path):
    from PIL import Image, ImageDraw
    chars = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
    cell, cols = 190, 9
    rows_per = math.ceil(len(chars)/cols)
    img = Image.new("RGB", (cols*cell, rows_per*cell*2 + 90), (8, 24, 51))
    d = ImageDraw.Draw(img)
    d.text((20, 18), "ICONFORM — squared ring letterforms, 95% of em (Regular top, Bold bottom)", fill=(240, 205, 110))
    for wi, (weight, s) in enumerate(WEIGHTS.items()):
        gs = glyphs(s)
        for i, c in enumerate(chars):
            cx = (i % cols)*cell; cy = 70 + wi*rows_per*cell + (i//cols)*cell
            scale = (cell-24)/1000
            geom = gs[c].simplify(3)
            polys = list(geom.geoms) if geom.geom_type == "MultiPolygon" else [geom]
            for p in polys:
                pts = [(cx+12+x*scale, cy+cell-12-y*scale) for x, y in p.exterior.coords]
                holes = [[(cx+12+x*scale, cy+cell-12-y*scale) for x, y in h.coords] for h in p.interiors]
                d.polygon(pts, fill=(212, 175, 55))
                for h in holes: d.polygon(h, fill=(8, 24, 51))
    img.save(path)
    return path

if __name__ == "__main__":
    here = os.path.dirname(os.path.abspath(__file__))
    for weight, s in WEIGHTS.items():
        print(build_ttf(weight, s, os.path.join(here, f"Iconform-{weight}.ttf")))
    if len(sys.argv) > 1: print(specimen(sys.argv[1]))
