#!/usr/bin/env python3
# Copyright (C) 2026 Gernot Tutner
# SPDX-License-Identifier: GPL-3.0-or-later
"""Generate docs/banner.svg, with all text converted to paths.

usage: <venv>/bin/python -I tools/make-banner.py [--layout banner|social] [--fonts DIR] [--out FILE]

  --layout  banner: 1280x360 for the README (default)
            social: 1280x640 for GitHub's social preview
  --fonts   directory with IBMPlexMono-400-latin.woff2 and IBMPlexMono-600-latin.woff2
            (default: ~/.local/share/venvs/fonttools/fonts)
  --out     output file (default: docs/banner.svg or docs/social-preview.svg)

GitHub's social preview must be a PNG, JPG or GIF, uploaded under Settings ->
Social preview. Render the SVG with a browser, e.g. headless Chromium:
    chromium --headless --hide-scrollbars --window-size=1280,640 \
        --screenshot=docs/social-preview.png file://$PWD/docs/social-preview.svg

Setup, once per machine:
    python3 -m venv ~/.local/share/venvs/fonttools
    ~/.local/share/venvs/fonttools/bin/pip install --only-binary :all: --no-deps \\
        --require-hashes -r tools/requirements-banner.txt
The fonts are IBM Plex Mono, weights 400 and 600, latin subset, as served by
Google Fonts (https://fonts.google.com/specimen/IBM+Plex+Mono), saved under the
names above. They are not part of this repository; the SVG contains no font,
only glyph outlines, so GitHub renders it the same everywhere.
Palette and effects follow gernottutner.net.
"""
import argparse
import os

from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ap = argparse.ArgumentParser(description="Generate docs/banner.svg")
ap.add_argument("--fonts", default=os.path.expanduser("~/.local/share/venvs/fonttools/fonts"))
ap.add_argument("--layout", choices=("banner", "social"), default="banner")
ap.add_argument("--out")
args = ap.parse_args()
if not args.out:
    args.out = os.path.join(REPO, "docs", "banner.svg" if args.layout == "banner" else "social-preview.svg")

W, H = (1280, 360) if args.layout == "banner" else (1280, 640)
BG, BG_DEEP = "#12100d", "#0a0806"
AMBER, AMBER_DIM = "#ffb347", "#cc8b3c"
INK, INK_FAINT, OK = "#7a6f5d", "#4c4438", "#8bd17c"

fonts = {w: TTFont(os.path.join(args.fonts, f"IBMPlexMono-{w}-latin.woff2")) for w in (400, 600)}


def advance(weight, size):
    f = fonts[weight]
    return f["hmtx"][f.getBestCmap()[ord("0")]][0] * size / f["head"].unitsPerEm


def run_path(text, x, y, size, weight, spacing=0.0):
    """Path data for text with its baseline at (x, y); returns (d, next_x)."""
    f = fonts[weight]
    cmap, gs = f.getBestCmap(), f.getGlyphSet()
    s = size / f["head"].unitsPerEm
    pen = SVGPathPen(gs, ntos=lambda v: f"{v:.1f}".rstrip("0").rstrip("."))
    for ch in text:
        gname = cmap[ord(ch)]
        gs[gname].draw(TransformPen(pen, (s, 0, 0, -s, x, y)))
        x += f["hmtx"][gname][0] * s + spacing
    return pen.getCommands(), x - spacing


def width(text, size, weight, spacing=0.0):
    return len(text) * advance(weight, size) + spacing * (len(text) - 1)


plain, glowing = [], []


def draw(segments, x, y, size, weight=400, spacing=0.0):
    """Draw [(text, colour, glow)] left to right from (x, y)."""
    for text, colour, glow in segments:
        d, x = run_path(text, x, y, size, weight, spacing)
        if d:
            (glowing if glow else plain).append(f'<path fill="{colour}" d="{d}"/>')
    return x


A, D, G = AMBER, AMBER_DIM, True
ROBOT = [                         # one column grid; the head centres on column 4
    [("    o", A, G)],
    [("   _|_", D, 0)],
    [("  [", D, 0), ("o", A, G), (" ", D, 0), ("o", A, G), ("]", D, 0)],
    [(" /|_=_|\\", D, 0), ("o-=", A, G)],
    [("   / \\", D, 0)],
]
TITLE = "A Git Credential Helper for My Agents"
CONSOLE = [
    [("$", AMBER_DIM, 0), (" git gtn-pass-agent check", INK_FAINT, 0)],
    [("  ok   ", OK, 0), ("entry     ", INK_FAINT, 0), ("tokens/my-project, bound to https://github.com", INK, 0)],
    [("  ok   ", OK, 0), ("push      ", INK_FAINT, 0), ("authenticated", INK, 0)],
]
EYEBROW = "CREDENTIAL HELPER READY"
FOOTER = "gernottutner.net · git-credential-pass-agent · GPL-3.0"


def line_w(ln, size):
    return width("".join(t for t, _, _ in ln), size, 400)


def eyebrow(x, base, size):
    sp = 0.3 * size
    plain.append(f'<circle cx="{x + 3:.1f}" cy="{base - 0.3 * size:.1f}" r="3" fill="{AMBER}" filter="url(#dot)"/>')
    draw([(EYEBROW, INK_FAINT, 0)], x + 6 + 0.6 * size, base, size, 400, sp)
    return 6 + 0.6 * size + width(EYEBROW, size, 400, sp)


def title(x, base, size):
    end = draw([(TITLE, AMBER, G)], x, base, size, 600)
    glowing.append(f'<rect fill="{AMBER}" x="{end + 0.06 * size:.1f}" y="{base - 0.875 * size:.1f}" '
                   f'width="{0.5 * size:.1f}" height="{size}"/>')


def title_w(size):
    return width(TITLE, size, 600) + 0.56 * size


def footer(base, size):
    sp = 0.08 * size
    draw([(FOOTER, INK_FAINT, 0)], (W - width(FOOTER, size, 400, sp)) / 2, base, size, 400, sp)


if args.layout == "banner":
    # robot on the left, text column on the right, centred together
    r_size, t_size, c_size = 26, 38, 17
    robot_w = max(line_w(ln, r_size) for ln in ROBOT)
    text_w = max(title_w(t_size), max(line_w(ln, c_size) for ln in CONSOLE))
    x0 = (W - (robot_w + 56 + text_w)) / 2
    tx = x0 + robot_w + 56
    for i, ln in enumerate(ROBOT):
        draw(ln, x0, 112 + i * 30, r_size)
    eyebrow(tx, 100, 13)
    title(tx, 158, t_size)
    for i, ln in enumerate(CONSOLE):
        draw(ln, tx, 206 + i * 28, c_size)
    footer(334, 12)
else:
    # everything stacked and centred, for link cards
    r_size, t_size, c_size = 34, 48, 20
    adv = advance(400, 34)
    rx = W / 2 - 4.5 * adv
    eb_w = 6 + 0.6 * 15 + width(EYEBROW, 15, 400, 0.3 * 15)
    eyebrow((W - eb_w) / 2, 104, 15)
    for i, ln in enumerate(ROBOT):
        draw(ln, rx, 172 + i * 40, r_size)
    title((W - title_w(t_size)) / 2, 424, t_size)
    cx = (W - max(line_w(ln, c_size) for ln in CONSOLE)) / 2
    for i, ln in enumerate(CONSOLE):
        draw(ln, cx, 482 + i * 32, c_size)
    footer(600, 15)

svg = f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {W} {H}" width="{W}" height="{H}" role="img" aria-label="{TITLE}: git-credential-pass-agent">
<!-- Text drawn from glyph outlines of IBM Plex Mono, Copyright 2017 IBM Corp.,
     SIL Open Font License 1.1. Generated by tools/make-banner.py. -->
<title>{TITLE}</title>
<defs>
  <radialGradient id="halo" cx="50%" cy="35%" r="60%">
    <stop offset="0" stop-color="{AMBER}" stop-opacity="0.07"/>
    <stop offset="1" stop-color="{AMBER}" stop-opacity="0"/>
  </radialGradient>
  <radialGradient id="vignette" cx="50%" cy="50%" r="75%">
    <stop offset="0.55" stop-color="{BG_DEEP}" stop-opacity="0"/>
    <stop offset="1" stop-color="{BG_DEEP}" stop-opacity="0.9"/>
  </radialGradient>
  <pattern id="scan" width="4" height="3" patternUnits="userSpaceOnUse">
    <rect width="4" height="1" fill="#fff" fill-opacity="0.014"/>
  </pattern>
  <filter id="glow" x="-10%" y="-40%" width="120%" height="180%">
    <feGaussianBlur in="SourceGraphic" stdDeviation="6" result="wide"/>
    <feComponentTransfer in="wide" result="wideA"><feFuncA type="linear" slope="0.35"/></feComponentTransfer>
    <feGaussianBlur in="SourceGraphic" stdDeviation="1" result="near"/>
    <feComponentTransfer in="near" result="nearA"><feFuncA type="linear" slope="0.6"/></feComponentTransfer>
    <feMerge><feMergeNode in="wideA"/><feMergeNode in="nearA"/><feMergeNode in="SourceGraphic"/></feMerge>
  </filter>
  <filter id="dot" x="-200%" y="-200%" width="500%" height="500%">
    <feGaussianBlur in="SourceGraphic" stdDeviation="3" result="b"/>
    <feMerge><feMergeNode in="b"/><feMergeNode in="SourceGraphic"/></feMerge>
  </filter>
</defs>
<rect width="{W}" height="{H}" fill="{BG}"/>
<rect width="{W}" height="{H}" fill="url(#halo)"/>
{chr(10).join(plain)}
<g filter="url(#glow)">
{chr(10).join(glowing)}
</g>
<rect width="{W}" height="{H}" fill="url(#vignette)"/>
<rect width="{W}" height="{H}" fill="url(#scan)"/>
</svg>
'''
with open(args.out, "w") as fh:
    fh.write(svg)
print(f"{args.out}: {len(svg)} bytes")
