# KOROBLOX

An arcade-style falling-block puzzle game for the Clementina 6502 computer,
written entirely in 65C02 assembly. The only BASIC is the loader
(`BOOT.BAS`), which the SDK generates: it `BRUN`s `KOROBLOX.PRG`, and the
game then loads its graphics, screens, music and sound effects from the
card's `ASSETS` folder and takes over the machine.

## Play it

The ready-to-use card is in `build/sd`. Copy its contents to an SD card,
or mount it in the emulator:

```sh
clementina-emulator --sd build/sd     # then type RUN "BOOT.BAS"
```

or `clementina run .` from this folder (builds first).

| Key (or gamepad) | Action |
| --- | --- |
| Left / Right (A / D) | Move (hold to auto-repeat) |
| Down (S) | Soft drop (1 point per row); on the floor, locks at once |
| Up (W) | Hard drop (2 points per row) |
| Z or Space (button A) | Turn clockwise |
| X (button B) | Turn counter-clockwise |
| Enter (Start) | Start game / pause |
| Tab (Select) | Ghost piece on/off |

On the title screen, Left/Right choose the start level (0-9).

## Rules

- 10 x 20 well, the seven tetrominoes from shuffled bags of seven, next
  piece preview, ghost piece, wall kicks, lock delay (30 frames, restarted
  by up to 12 moves).
- Lines score 40 / 100 / 300 / 1200 x (level + 1).
- A level every 10 lines (the first level-up from start level N comes after
  10 x (N + 1) lines, at most 100). Gravity follows a classic 30-level table.
  Each level changes the frame colours.
- The music speeds up while the stack reaches the top six rows.
- The top score is kept until the machine is reset.

## Music

- Game: *Korobeiniki* (Russian folk song, public domain), arranged for three
  voices (pulse lead, off-beat chords, triangle bass), normal and fast.
- Title: after Chopin's Prelude Op. 28 No. 20 in C minor (public domain),
  arranged as a three-voice chorale.
- Game over: a short original lament.
- Voice 3 plays nine sound effects (move, turn, lock, hard drop, line,
  four lines, level up, start, pause).

## Source layout

- `src/main.s`: the whole game.
- `src/pieces.inc`, `src/layout.inc`, `src/themes.inc`: generated tables.
- `tools/gen_assets.py`: generates every asset (palettes, tileset, title and
  game screens, instruments, songs, sound effects) and the tables above.
  Run it after changing art or music, then `clementina build`.
- `tools/bot.mjs`: a test player that boots the game in the headless
  emulator, plays it by reading the well from memory, and saves screenshots.
  `tools/drive.mjs` runs a scripted key sequence; `tools/measure.mjs`
  measures CPU cycles per frame (about 3,500 on average, 18,000 at most,
  within the 20,000 a 60 Hz tick has at the default 1.2 MHz).
- `checks/code.json`: `clementina check` boots the game and expects the
  title screen's marker ("KB", mode 1) at `$0280`.
- `screenshots/`: frames captured from the emulator.

The art (block tiles, frame, gradient font based on the console glyph
shapes, the block-letter logo) is original to this project.

## License

GPLv3. See [LICENSE](LICENSE).
