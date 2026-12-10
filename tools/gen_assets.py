#!/usr/bin/env python3
"""Generates every portable asset of KOROBLOX from code.

Run from the project folder:  python3 tools/gen_assets.py

It writes the palettes, the palette config, the tileset (block, frame and
font tiles), the title and game screens, the instruments, the songs and
the sound effects as Clementina JSON assets, plus src/pieces.inc (the
tetromino rotation tables the game uses).

The font is drawn from the shapes of the machine's own console glyphs
(MIA's clascii set, recorded in the SDK's specs/video.json), recoloured
with a three-tone gradient and a drop shadow.
"""
import json
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
A = os.path.join(ROOT, "assets")


def write(path, obj):
    full = os.path.join(ROOT, path)
    os.makedirs(os.path.dirname(full), exist_ok=True)
    with open(full, "w") as f:
        json.dump(obj, f, separators=(",", ":"))
        f.write("\n")


def rgb(hexstr):
    v = int(hexstr.lstrip("#"), 16)
    r, g, b = (v >> 16) & 255, (v >> 8) & 255, v & 255
    return ((r >> 3) << 11) | ((g >> 2) << 5) | (b >> 3)


# ---------------------------------------------------------------------------
# Palettes. Every bank: 0 backdrop, 1-4 block shades (highlight, main,
# shadow, outline) or frame shades, 5-7 the text gradient.
# ---------------------------------------------------------------------------
NAVY = "#0a0a22"
TEXT = ["#ffffff", "#ffe060", "#ff9020"]
UI = [NAVY, "#181848", "#2c2c7c", "#5c5cd8", "#b4b4ff"] + TEXT

PIECES = [  # highlight, main, shadow, outline
    ("cyan", ["#c8ffff", "#10d0f0", "#0080b0", "#003858"]),
    ("yellow", ["#ffffc0", "#f8d800", "#b08c00", "#584400"]),
    ("purple", ["#f4c8ff", "#b040e8", "#6c1c94", "#340848"]),
    ("green", ["#c8ffc0", "#38d040", "#108020", "#003c10"]),
    ("red", ["#ffc8c8", "#f03838", "#a01414", "#500808"]),
    ("blue", ["#c8d4ff", "#3464f4", "#1830a4", "#081650"]),
    ("orange", ["#ffe4b8", "#ff9428", "#b05800", "#582800"]),
]
palettes = []
palettes.append(("ui", UI))
for name, shades in PIECES:
    palettes.append((name, [NAVY] + shades + TEXT))
palettes.append(("gray", [NAVY, "#e8e8e8", "#a8a8a8", "#646464", "#303030"] + TEXT))           # 8
palettes.append(("label", UI[:5] + ["#d0ffff", "#50c8ff", "#2468ff"]))                         # 9
palettes.append(("flash", [NAVY, "#ffffff", "#ffffff", "#e0e0ff", "#a0a0e0"] + TEXT))           # 10
palettes.append(("hidden", [NAVY] * 8))                                                        # 11
palettes.append(("shadow", ["#06061a"] * 5 + TEXT))                                             # 12
palettes.append(("dim", UI[:5] + ["#c8c8f0", "#9c9cd8", "#7878c0"]))                            # 13
palettes.append(("gold", UI[:5] + ["#fff8c0", "#ffd030", "#e07000"]))                           # 14
palettes.append(("pink", UI[:5] + ["#ffd8f0", "#ff70c0", "#c02080"]))                           # 15
assert len(palettes) == 16

bank_ids = []
for i, (name, colors) in enumerate(palettes):
    assert len(colors) == 8, name
    pid = "palette:%s" % name
    bank_ids.append(pid)
    write("assets/palettes/%s.palette.json" % name, {
        "format": "clementina-palette", "version": 1, "id": pid, "name": name.capitalize(),
        "colors": [rgb(c) for c in colors]})
write("assets/palette-configs/main.palette-config.json", {
    "format": "clementina-palette-config", "version": 1, "id": "palette-config:main",
    "name": "Main", "banks": bank_ids})

PAL_UI, PAL_GRAY, PAL_LABEL, PAL_FLASH, PAL_HIDDEN, PAL_SHADOW, PAL_DIM, PAL_GOLD, PAL_PINK = 0, 8, 9, 10, 11, 12, 13, 14, 15

# ---------------------------------------------------------------------------
# Tileset (3bpp). tiles[n] is 8 rows of 8 colour indexes.
# ---------------------------------------------------------------------------
tiles = [[[0] * 8 for _ in range(8)] for _ in range(256)]
tile_banks = [0] * 256

T_BLANK, T_BACK, T_WELL, T_BLOCK, T_FLASH, T_GHOST = 0, 1, 2, 3, 4, 5
T_TL, T_T, T_TR, T_L, T_R, T_BL, T_B, T_BR = 6, 7, 8, 9, 10, 11, 12, 13
T_MINI = 16  # 16 mini-block tiles: a 2x2 grid of 4x4 blocks, bit per quadrant


def put(t, fn):
    for y in range(8):
        for x in range(8):
            tiles[t][y][x] = fn(x, y)


# backdrop: a quiet diagonal lattice
put(T_BACK, lambda x, y: 1 if (x + y) % 8 == 0 or (x - y) % 8 == 4 else 0)
# well floor: a dot in each cell
put(T_WELL, lambda x, y: 1 if (x, y) in ((3, 3), (4, 4), (3, 4), (4, 3)) else 0)


def block(x, y):
    if x == 7 or y == 7:
        return 4
    if y == 0 or x == 0:
        return 1
    if y == 6 or x == 6:
        return 3
    if (x, y) in ((1, 1), (2, 1), (1, 2)):
        return 1
    return 2


put(T_BLOCK, block)
for b in range(1, 8):
    tile_banks[T_BLOCK] = 1
put(T_FLASH, lambda x, y: 4 if (x == 7 or y == 7) else 1)
put(T_GHOST, lambda x, y: (2 if (x + y) % 2 == 0 else 3) if (x in (0, 6) or y in (0, 6)) and x < 7 and y < 7 else 0)

PROFILE = [2, 3, 4, 4, 3, 2, 2, 0]
put(T_T, lambda x, y: PROFILE[y])
put(T_B, lambda x, y: PROFILE[7 - y])
put(T_L, lambda x, y: PROFILE[x])
put(T_R, lambda x, y: PROFILE[7 - x])
put(T_TL, lambda x, y: PROFILE[min(x, y)])
put(T_TR, lambda x, y: PROFILE[min(7 - x, y)])
put(T_BL, lambda x, y: PROFILE[min(x, 7 - y)])
put(T_BR, lambda x, y: PROFILE[min(7 - x, 7 - y)])


def mini(x, y):
    # a 4x4 block: highlight top-left, shadow bottom-right
    if x == 3 or y == 3:
        return 4
    if x == 0 or y == 0:
        return 1
    return 2


for m in range(16):
    def f(x, y, m=m):
        q = (1 if x >= 4 else 0) + (2 if y >= 4 else 0)
        return mini(x & 3, y & 3) if m & (1 << q) else 0
    put(T_MINI + m, f)

# font: ASCII 32-95 from the console glyphs, three-tone gradient + shadow
# The SDK checkout: CLEMENTINA_SDK, else a clementina-sdk beside this repo or beside its folder.
repo = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sdk = os.environ.get("CLEMENTINA_SDK") or next(
    (d for d in (os.path.join(repo, "..", "clementina-sdk"), os.path.join(repo, "..", "..", "clementina-sdk"))
     if os.path.isdir(d)), os.path.join(repo, "..", "clementina-sdk"))
video = json.load(open(os.path.join(sdk, "specs/video.json")))
glyphs = video["chr"]["default"]["glyphs"]
GRAD = [5, 5, 5, 6, 6, 7, 7, 7]
for code in range(32, 96):
    rows = bytes.fromhex(glyphs[code])
    on = lambda x, y: 0 <= x < 8 and 0 <= y < 8 and (rows[y] >> x) & 1
    for y in range(8):
        for x in range(8):
            if on(x, y):
                tiles[code][y][x] = GRAD[y]
            elif on(x - 1, y - 1):
                tiles[code][y][x] = 2

chr_bytes = [0] * 6144
for t in range(256):
    for y in range(8):
        for p in range(3):
            v = 0
            for x in range(8):
                if (tiles[t][y][x] >> p) & 1:
                    v |= 1 << x
            chr_bytes[p * 2048 + t * 8 + y] = v
write("assets/tilesets/game.tileset.json", {
    "format": "clementina-tileset", "version": 1, "id": "tileset:game", "name": "Game",
    "bpp": 3, "chr": chr_bytes,
    "authoring": {"tilePaletteBanks": tile_banks, "compositions": []}})

# ---------------------------------------------------------------------------
# Screens
# ---------------------------------------------------------------------------
W, H = 40, 25


class Screen:
    def __init__(self, fill=T_BACK, bank=PAL_UI):
        self.t = [[fill] * W for _ in range(H)]
        self.b = [[bank] * W for _ in range(H)]

    def set(self, c, r, tile, bank=PAL_UI):
        if 0 <= c < W and 0 <= r < H:
            self.t[r][c] = tile
            self.b[r][c] = bank

    def text(self, c, r, s, bank=PAL_UI):
        for i, ch in enumerate(s):
            self.set(c + i, r, ord(ch), bank)

    def center(self, r, s, bank=PAL_UI):
        self.text((W - len(s)) // 2, r, s, bank)

    def box(self, c0, r0, c1, r1, fill=T_BLANK):
        for r in range(r0, r1 + 1):
            for c in range(c0, c1 + 1):
                if r == r0:
                    t = T_TL if c == c0 else T_TR if c == c1 else T_T
                elif r == r1:
                    t = T_BL if c == c0 else T_BR if c == c1 else T_B
                else:
                    t = T_L if c == c0 else T_R if c == c1 else fill
                self.set(c, r, t)

    def asset(self, ident, name):
        cells = []
        for r in range(H):
            for c in range(W):
                cells.append({"tile": self.t[r][c], "paletteBank": self.b[r][c],
                              "flipX": False, "flipY": False, "priority": False, "chrAlt": False})
        return {"format": "clementina-background", "version": 1, "id": ident, "name": name,
                "width": W, "height": H, "tilesetId": "tileset:game", "altTilesetId": "tileset:game",
                "cells": cells}


# Layout shared with src/layout.inc
WELL_COL, WELL_ROW = 15, 2  # inner top-left cell; 10 x 20
layout = {}

# --- game screen ---
g = Screen()
g.box(WELL_COL - 1, WELL_ROW - 1, WELL_COL + 10, WELL_ROW + 20, fill=T_WELL)
for r in range(WELL_ROW, WELL_ROW + 20):
    for c in range(WELL_COL, WELL_COL + 10):
        g.set(c, r, T_WELL, PAL_UI)
# left panel: score, top, lines, level
g.box(1, 1, 12, 16)
g.text(3, 3, "SCORE", PAL_LABEL)
g.text(3, 4, "000000")
g.text(3, 6, "TOP", PAL_LABEL)
g.text(3, 7, "000000", PAL_GOLD)
g.text(3, 9, "LINES", PAL_LABEL)
g.text(3, 10, "000")
g.text(3, 12, "LEVEL", PAL_LABEL)
g.text(3, 13, "00")
# left lower: line tally
g.box(1, 17, 12, 23)
g.text(3, 18, "1X", PAL_DIM)
g.text(3, 19, "2X", PAL_DIM)
g.text(3, 20, "3X", PAL_DIM)
g.text(3, 21, "4X", PAL_PINK)
for r in range(18, 22):
    g.text(7, r, "000")
# right: next box
g.box(27, 1, 38, 8)
g.text(31, 2, "NEXT", PAL_LABEL)
# right lower: controls
g.box(27, 10, 38, 23)
g.text(29, 11, "CONTROLS", PAL_LABEL)
g.text(29, 13, "<> MOVE", PAL_DIM)
g.text(29, 14, "V  SOFT", PAL_DIM)
g.text(29, 15, "^  DROP", PAL_DIM)
g.text(29, 16, "Z  TURN", PAL_DIM)
g.text(29, 17, "X  BACK", PAL_DIM)
g.text(29, 19, "ENTER", PAL_DIM)
g.text(30, 20, "PAUSE", PAL_DIM)
g.text(29, 21, "TAB", PAL_DIM)
g.text(30, 22, "GHOST", PAL_DIM)
g.center(24, "KOROBLOX", PAL_DIM)
write("assets/backgrounds/game.background.json", g.asset("background:game", "Game"))

# --- title screen ---
LOGO = {
    "K": ["X..X", "X.X.", "XX..", "X.X.", "X..X"],
    "O": [".XX.", "X..X", "X..X", "X..X", ".XX."],
    "R": ["XXX.", "X..X", "XXX.", "X.X.", "X..X"],
    "B": ["XXX.", "X..X", "XXX.", "X..X", "XXX."],
    "L": ["X...", "X...", "X...", "X...", "XXXX"],
    "X": ["X..X", "X..X", ".XX.", "X..X", "X..X"],
}
t = Screen()
word = "KOROBLOX"
colors = [5, 7, 2, 4, 1, 6, 3, 5]
LOGO_ROW = 3
filled = set()
for i, ch in enumerate(word):
    for r, line in enumerate(LOGO[ch]):
        for c, px in enumerate(line):
            if px == "X":
                filled.add((1 + i * 5 + c, LOGO_ROW + r, colors[i]))
cells = {(c, r) for c, r, _ in filled}
for c, r, _ in filled:  # drop shadow first
    if (c + 1, r + 1) not in cells:
        t.set(c + 1, r + 1, T_BLANK, PAL_SHADOW)
for c, r, b in filled:
    t.set(c, r, T_BLOCK, b)
t.center(1, "- A CLEMENTINA ARCADE PUZZLE -", PAL_LABEL)
t.box(8, 10, 31, 16)
t.center(12, "PUSH START", PAL_UI)
layout["PUSH_ROW"] = 12
t.center(14, "LEVEL  < 0 >", PAL_LABEL)
layout["LEVEL_COL"] = (W - len("LEVEL  < 0 >")) // 2 + 9
layout["LEVEL_ROW"] = 14
t.center(18, "ARROWS MOVE    UP HARD DROP", PAL_DIM)
t.center(19, "Z / SPACE TURN    X BACK", PAL_DIM)
t.center(20, "ENTER PAUSE    TAB GHOST", PAL_DIM)
t.text(13, 22, "TOP", PAL_LABEL)
t.text(17, 22, "000000", PAL_GOLD)
layout["TITLE_TOP_COL"] = 17
layout["TITLE_TOP_ROW"] = 22
t.center(24, "MUSIC: KOROBEINIKI (TRAD.) & CHOPIN", PAL_DIM)
write("assets/backgrounds/title.background.json", t.asset("background:title", "Title"))

# ---------------------------------------------------------------------------
# Pieces: I O T S Z J L, four rotations of four (x, y) cells in a 4x4 box.
# ---------------------------------------------------------------------------
P = {
    "I": [[(0, 1), (1, 1), (2, 1), (3, 1)], [(2, 0), (2, 1), (2, 2), (2, 3)],
          [(0, 2), (1, 2), (2, 2), (3, 2)], [(1, 0), (1, 1), (1, 2), (1, 3)]],
    "O": [[(1, 0), (2, 0), (1, 1), (2, 1)]] * 4,
    "T": [[(1, 0), (0, 1), (1, 1), (2, 1)], [(1, 0), (1, 1), (2, 1), (1, 2)],
          [(0, 1), (1, 1), (2, 1), (1, 2)], [(1, 0), (0, 1), (1, 1), (1, 2)]],
    "S": [[(1, 0), (2, 0), (0, 1), (1, 1)], [(1, 0), (1, 1), (2, 1), (2, 2)],
          [(1, 1), (2, 1), (0, 2), (1, 2)], [(0, 0), (0, 1), (1, 1), (1, 2)]],
    "Z": [[(0, 0), (1, 0), (1, 1), (2, 1)], [(2, 0), (1, 1), (2, 1), (1, 2)],
          [(0, 1), (1, 1), (1, 2), (2, 2)], [(1, 0), (0, 1), (1, 1), (0, 2)]],
    "J": [[(0, 0), (0, 1), (1, 1), (2, 1)], [(1, 0), (2, 0), (1, 1), (1, 2)],
          [(0, 1), (1, 1), (2, 1), (2, 2)], [(1, 0), (1, 1), (0, 2), (1, 2)]],
    "L": [[(2, 0), (0, 1), (1, 1), (2, 1)], [(1, 0), (1, 1), (1, 2), (2, 2)],
          [(0, 1), (1, 1), (2, 1), (0, 2)], [(0, 0), (1, 0), (1, 1), (1, 2)]],
}
order = "IOTSZJL"
xs, ys = [], []
for k in order:
    for rot in P[k]:
        for x, y in rot:
            xs.append(x)
            ys.append(y)
with open(os.path.join(ROOT, "src/pieces.inc"), "w") as f:
    f.write("; Generated by tools/gen_assets.py. Do not edit.\n")
    f.write("; Pieces I O T S Z J L; per piece 4 rotations of 4 cells in a 4x4 box.\n")
    f.write("; Index: piece * 16 + rotation * 4 + cell.\n")
    for name, arr in (("piece_x", xs), ("piece_y", ys)):
        f.write("%s:\n" % name)
        for i in range(0, len(arr), 16):
            f.write("  .byte " + ",".join(str(v) for v in arr[i:i + 16]) + "\n")
with open(os.path.join(ROOT, "src/layout.inc"), "w") as f:
    f.write("; Generated by tools/gen_assets.py. Do not edit.\n")
    f.write("WELL_COL = %d\nWELL_ROW = %d\n" % (WELL_COL, WELL_ROW))
    for k, v in layout.items():
        f.write("%s = %d\n" % (k, v))
    consts = dict(T_BLANK=T_BLANK, T_BACK=T_BACK, T_WELL=T_WELL, T_BLOCK=T_BLOCK, T_FLASH=T_FLASH,
                  T_GHOST=T_GHOST, T_MINI=T_MINI, PAL_UI=PAL_UI, PAL_GRAY=PAL_GRAY, PAL_LABEL=PAL_LABEL,
                  PAL_FLASH=PAL_FLASH, PAL_HIDDEN=PAL_HIDDEN, PAL_SHADOW=PAL_SHADOW, PAL_DIM=PAL_DIM,
                  PAL_GOLD=PAL_GOLD, PAL_PINK=PAL_PINK)
    for k, v in consts.items():
        f.write("%s = %d\n" % (k, v))

# ---------------------------------------------------------------------------
# Music. pitch: semitones from C0 (A4 = 57).
# ---------------------------------------------------------------------------
NAMES = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}


def n(s):
    base = NAMES[s[0]]
    i = 1
    while s[i] in "#b":
        base += 1 if s[i] == "#" else -1
        i += 1
    return base + 12 * int(s[i:])


# WAVEFORM bits.
SINE, TRI, SAW, PULSE, NOISE = 0x08, 0x10, 0x20, 0x40, 0x80

INSTR = {
    "lead": dict(wave=PULSE, pulse=128, attack=0, decay=5, sustain=9, release=4, volume=190),
    "lead2": dict(wave=PULSE, pulse=96, attack=0, decay=4, sustain=8, release=3, volume=170),
    "chord": dict(wave=PULSE, pulse=48, attack=0, decay=3, sustain=3, release=2, volume=95),
    "bass": dict(wave=TRI, pulse=128, attack=0, decay=4, sustain=10, release=2, volume=240),
    "organ": dict(wave=TRI, pulse=128, attack=3, decay=8, sustain=11, release=7, volume=170),
    "organ_top": dict(wave=PULSE, pulse=40, attack=2, decay=8, sustain=9, release=7, volume=120),
    "organ_bass": dict(wave=TRI, pulse=128, attack=2, decay=8, sustain=12, release=8, volume=230),
}
instr_paths = []
for name, v in INSTR.items():
    path = "assets/instruments/%s.instrument.json" % name
    instr_paths.append(path)
    write(path, dict(format="clementina-instrument", version=2, id="instrument:" + name,
                     name=name.capitalize().replace("_", ""), **v))


class Voice:
    def __init__(self, pan=0):
        self.pan = pan
        self.notes = []
        self.step = 0

    def add(self, seq, instr, gap=0):
        """seq: list of (pitch name or None for rest, steps)."""
        for p, length in seq:
            if p is not None:
                self.notes.append({"step": self.step, "length": max(1, length - gap), "pitch": n(p),
                                   "instrumentId": "instrument:" + instr})
            self.step += length

    def asset(self):
        return {"pan": self.pan, "notes": self.notes}


def song(ident, name, bpm, spb, length, voices, loop=None):
    s = {"format": "clementina-song", "version": 1, "id": "song:" + ident, "name": name, "bpm": bpm,
         "stepsPerBeat": spb, "beatsPerBar": 4, "length": length,
         "voices": [v.asset() for v in voices] + [{"pan": 0, "notes": []}] * (4 - len(voices))}
    if loop is not None:
        s["loopStart"] = loop
    write("assets/songs/%s.song.json" % ident, s)


# --- Korobeiniki (Russian folk song, public domain), arranged for 3 voices.
A1 = [("E5", 2), ("B4", 1), ("C5", 1), ("D5", 2), ("C5", 1), ("B4", 1),
      ("A4", 2), ("A4", 1), ("C5", 1), ("E5", 2), ("D5", 1), ("C5", 1),
      ("B4", 3), ("C5", 1), ("D5", 2), ("E5", 2),
      ("C5", 2), ("A4", 2), ("A4", 2), (None, 2),
      (None, 1), ("D5", 2), ("F5", 1), ("A5", 2), ("G5", 1), ("F5", 1),
      ("E5", 3), ("C5", 1), ("E5", 2), ("D5", 1), ("C5", 1),
      ("B4", 2), ("B4", 1), ("C5", 1), ("D5", 2), ("E5", 2),
      ("C5", 2), ("A4", 2), ("A4", 2), (None, 2)]
B1 = [("E5", 4), ("C5", 4), ("D5", 4), ("B4", 4), ("C5", 4), ("A4", 4), ("G#4", 4), ("B4", 4),
      ("E5", 4), ("C5", 4), ("D5", 4), ("B4", 4), ("C5", 2), ("E5", 2), ("A5", 4), ("G#5", 6), (None, 2)]
# chords per bar: (bass root low, bass root high, off-beat tone 1, tone 2)
CH = {"E": ("E2", "E3", "G#3", "B3"), "Am": ("A2", "A3", "C4", "E4"), "Dm": ("D2", "D3", "F3", "A3"),
      "C": ("C3", "C4", "E3", "G3"), "G#": ("E2", "E3", "G#3", "B3")}
A_CH = ["E", "Am", "E", "Am", "Dm", "C", "E", "Am"]
B_CH = ["Am", "E", "Am", "E", "Am", "E", "Am", "E"]


def koro(ident, name, bpm):
    mel, har, bas = Voice(-12), Voice(18), Voice(0)
    for section, chords in ((A1, A_CH), (A1, A_CH), (B1, B_CH), (B1, B_CH)):
        mel.add(section, "lead")
        for ch in chords:
            lo, hi, t1, t2 = CH[ch]
            bas.add([(lo, 1), (hi, 1)] * 4, "bass")
            har.add([(None, 1), (t1, 1), (None, 1), (t2, 1)] * 2, "chord")
    assert mel.step == bas.step == har.step, (mel.step, bas.step)
    song(ident, name, bpm, 2, mel.step, [mel, har, bas], loop=0)


koro("korobeiniki", "Korobeiniki", 150)
koro("korofast", "KoroFast", 190)

# --- Chopin, Prelude Op. 28 No. 20 (public domain): its chorale, arranged
# for three voices (top, middle, bass). Quarter = 4 steps.
def beat(top, mid, bass, dotted=None):
    return (top, mid, bass, dotted)


PRE = [
    # bar 1: i - iv - V - i; the soprano climbs G-Ab and falls G-F-Eb
    [("G4", "Eb4", "C3"), ("Ab4", "C4", "F2"), ("G4", "B3", "G2", "F4"), ("Eb4", "C4", "C3")],
    # bar 2: the same in A-flat: I - IV - V7 - I
    [("Eb5", "C5", "Ab2"), ("F5", "Db5", "Db3"), ("Eb5", "Db5", "Eb3", "Db5"), ("C5", "Ab4", "Ab2")],
    # bar 3: G7 - C7 - F minor (G appoggiatura) - C
    [("D5", "F4", "G2"), ("E5", "Bb4", "C3"), ("G4", "C4", "F2", "Ab4"), ("G4", "E4", "C3")],
    # bar 4: D7 - G - D7 (B appoggiatura) - G, ending on the dominant
    [("A4", "C4", "D3"), ("B4", "D4", "G2"), ("B4", "F#4", "D3", "A4"), ("G4", "D4", "G2")],
]
top, mid, bas = Voice(-16), Voice(16), Voice(0)
for rep in range(2):
    for bar in PRE:
        for b in bar:
            if len(b) == 4:
                top.add([(b[0], 3), (b[3], 1)], "organ_top")
            else:
                top.add([(b[0], 4)], "organ_top")
            mid.add([(b[1], 4)], "organ")
            bas.add([(b[2], 4)], "organ_bass")
top.add([("C4", 14), (None, 2)], "organ_top")
mid.add([("G3", 14), (None, 2)], "organ")
bas.add([("C2", 14), (None, 2)], "organ_bass")
song("prelude", "Prelude", 50, 4, top.step, [top, mid, bas], loop=0)

# --- game over: a short lament of our own
m, h, b = Voice(-10), Voice(10), Voice(0)
m.add([("E5", 2), ("D5", 2), ("C5", 2), ("B4", 2), ("A4", 2), ("G#4", 2), ("A4", 8)], "lead2")
h.add([("C5", 4), ("A4", 4), ("E4", 4), ("E4", 8)], "organ")
b.add([("A2", 4), ("F2", 4), ("E2", 4), ("A2", 8)], "organ_bass")
song("gameover", "GameOver", 110, 2, 20, [m, h, b])

# ---------------------------------------------------------------------------
# Sound effects (60 frames a second). freq is Hz x 16.
# ---------------------------------------------------------------------------
def hz(f):
    return min(65535, int(round(f * 16)))


def fr(f, vol=160, wave=PULSE, pulse=128, gate=True):
    # Noise takes 16 new values a cycle; its f is how many it takes a second.
    freq = round(hz(f) / 16) if wave & NOISE else hz(f)
    return {"freq": freq, "volume": vol, "pulse": pulse, "wave": wave, "gate": gate}


def note_hz(name):
    return 440 * 2 ** ((n(name) - 57) / 12)


SFX = {
    "move": [fr(1400, 90, PULSE, 64), fr(1400, 60, PULSE, 64, False)],
    "rotate": [fr(700, 120, PULSE, 96), fr(940, 120, PULSE, 96), fr(1250, 100, PULSE, 96, False)],
    "lock": [fr(180, 220, NOISE), fr(140, 180, NOISE), fr(110, 120, NOISE), fr(90, 70, NOISE, 128, False)],
    "drop": [fr(600, 160, SAW), fr(420, 170, SAW), fr(300, 180, NOISE), fr(200, 160, NOISE), fr(140, 110, NOISE),
             fr(100, 60, NOISE, 128, False)],
    "clear": [fr(400 + i * 110, 170 - i * 4, PULSE, 64 + i * 6) for i in range(14)] + [fr(2000, 60, PULSE, 128, False)],
    "quad": [fr(note_hz(p), 190, PULSE, 128) for p in ["A5", "C#6", "E6", "A6"] for _ in range(4)] * 2
            + [fr(note_hz("A6"), 120, PULSE, 128) for _ in range(8)] + [fr(note_hz("A6"), 60, PULSE, 128, False)],
    "level": [fr(note_hz(p), 170, PULSE, 64) for p in ["C5", "E5", "G5", "C6", "E6", "G6"] for _ in range(4)]
             + [fr(note_hz("C7"), 120, PULSE, 64) for _ in range(6)] + [fr(note_hz("C7"), 50, PULSE, 64, False)],
    "start": [fr(note_hz(p), 160, PULSE, 128) for p in ["E5", "B5", "E6"] for _ in range(5)]
             + [fr(note_hz("E6"), 60, PULSE, 128, False)],
    "pause": [fr(note_hz("A5"), 140, PULSE, 64) for _ in range(4)] + [fr(note_hz("E5"), 140, PULSE, 64) for _ in range(6)]
             + [fr(note_hz("E5"), 40, PULSE, 64, False)],
}
sfx_paths = []
for name, frames in SFX.items():
    path = "assets/sounds/%s.sound.json" % name
    sfx_paths.append(path)
    write(path, {"format": "clementina-sound", "version": 2, "id": "sound:" + name, "name": name.capitalize(),
                 "attack": 0, "decay": 2, "sustain": 14, "release": 2, "pan": 0, "frames": frames})

# Level colour themes: UI colours 1-4 (lattice, frame dark, mid, light).
THEMES = [
    ["#181848", "#2c2c7c", "#5c5cd8", "#b4b4ff"],
    ["#0c3038", "#145860", "#20a0a8", "#a0f0f0"],
    ["#301040", "#582078", "#9c40d0", "#e8b0ff"],
    ["#103018", "#1c5c28", "#38a848", "#b0f0b0"],
    ["#3c1010", "#702020", "#c84040", "#ffb0b0"],
    ["#383010", "#6c5418", "#c09830", "#fff0a0"],
    ["#282830", "#484858", "#8888a0", "#e0e0f0"],
    ["#381030", "#6c2058", "#c84098", "#ffb8e8"],
]
with open(os.path.join(ROOT, "src/themes.inc"), "w") as f:
    f.write("; Generated by tools/gen_assets.py. Do not edit.\n")
    f.write("; Per level (mod 8): palette 0 colours 1-4, RGB565 little-endian.\n")
    f.write("themes:\n")
    for th in THEMES:
        vals = []
        for col in th:
            v = rgb(col)
            vals += [v & 255, v >> 8]
        f.write("  .byte " + ",".join("$%02X" % b for b in vals) + "\n")

print("assets written:", len(palettes), "palettes,", len(INSTR), "instruments,", len(SFX), "sounds")
