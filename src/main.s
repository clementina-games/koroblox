; KOROBLOX - a falling-block puzzle for the Clementina 6502 computer.
;
; The generated BASIC loader (BOOT.BAS) BRUNs this program, which then owns
; the machine. Assets (palettes, tiles, screens, songs and sound effects)
; are loaded from the card's ASSETS folder through the Clementina library.
;
; Video: the background layer (table 0, CHR bank 2) holds the screens, the
; locked blocks and all text; sprites (also CHR bank 2) draw the falling
; piece, its ghost and the next piece. The overlay (the console) is off.
; Audio: voices 0-2 play the songs, voice 3 the sound effects.
.setcpu "65C02"
.include "assets.inc"
.include "clementina.inc"
.include "layout.inc"
.import __BSS_RUN__, __BSS_SIZE__
.import cl_wait
.export game_start, frame_wait, fw_after

; ---------------------------------------------------------------------------
; Constants
; ---------------------------------------------------------------------------
WELL_W      = 10
WELL_H      = 20
WELL_CELLS  = WELL_W * WELL_H

NT0         = MIA_VIDEO_BG_NT_OFFSET          ; background table 0 tiles
AT0         = MIA_VIDEO_BG_ATTR_OFFSET        ; ... and attributes
IDX_T       = $00                             ; our descriptor for tiles (window A)
IDX_C       = $01                             ; ... for attributes (window B)
IDX_P       = $02                             ; ... for palette RAM (window A)
PAL_RAM     = $000100
IDX_OAM     = MIA_VIDEO_INDEX_OAM_SPRITE_0    ; sprite n's record: IDX_OAM + n

SPR_GHOST   = 0                               ; sprites 0-3: ghost
SPR_PIECE   = 4                               ; 4-7: falling piece
SPR_NEXT    = 8                               ; 8-11: next piece
SPR_TITLE   = 12                              ; 12-27: the title's falling pieces
SPR_COUNT   = 28
TP_N        = 4

DAS_DELAY   = 12                              ; frames before auto-repeat
DAS_REPEAT  = 4                               ; frames between repeats
LOCK_DELAY  = 30                              ; frames a grounded piece waits
LOCK_RESETS = 12                              ; moves that may restart that wait
ARE_FRAMES  = 8                               ; pause before the next piece
SOFT_RATE   = 2                               ; frames per row while Down is held
CLEAR_FRAMES = 30                             ; line clear animation
VOICE_SFX   = 3
SIGNATURE   = $0280                           ; 'K','B', mode (1 title, 2 game, 3 over) for checks

; states
ST_FALL     = 0
ST_ARE      = 1
ST_CLEAR    = 2
ST_PAUSE    = 3
ST_OVER     = 4

; songs
MUS_NONE    = 0
MUS_GAME    = 1
MUS_FAST    = 2
MUS_TITLE   = 3
MUS_OVER    = 4

; ---------------------------------------------------------------------------
; Zero page
; ---------------------------------------------------------------------------
.segment "ZEROPAGE"
ptr:        .res 2
tmp:        .res 4
cnt:        .res 1
cellc:      .res 1
fcnt:       .res 1
kick_i:     .res 1
drops:      .res 1
ctmp:       .res 2
tidx:       .res 1
trow:       .res 1
tpi:        .res 1
t_type:     .res 1                ; piece being tested by fits
t_rot:      .res 1
t_x:        .res 1
t_y:        .res 1
pad:        .res 1
pad_new:    .res 1
pad_prev:   .res 1
seed:       .res 2

; ---------------------------------------------------------------------------
; Variables (cleared at start)
; ---------------------------------------------------------------------------
.segment "BSS"
well:       .res WELL_CELLS       ; 0 empty, 1-7 piece palette, 8 gray
state:      .res 1
timer:      .res 1
cur_type:   .res 1
cur_rot:    .res 1
cur_x:      .res 1
cur_y:      .res 1
next_type:  .res 1
ghost_y:    .res 1
ghost_on:   .res 1
bag:        .res 7
bag_pos:    .res 1
level:      .res 1                ; binary
start_level: .res 1
to_next:    .res 1                ; lines until the next level
lines:      .res 2                ; BCD, low first
score:      .res 3                ; BCD, low first
top:        .res 3                ; BCD, low first
tally:      .res 8                ; BCD counts of 1-4 line clears, 2 bytes each
fall_timer: .res 1
lock_timer: .res 1
lock_resets: .res 1
das_timer:  .res 1
grounded:   .res 1
soft_rows:  .res 1
clear_rows: .res 4
clear_n:    .res 1
music:      .res 1
frames:     .res 1
ticks:      .res 1
s_tile:     .res 1                ; sprite to write
s_x:        .res 2
s_y:        .res 2
s_attr:     .res 1
s_hide:     .res 1
text_attr:  .res 1
new_top:    .res 1
over_row:   .res 1
spawned:    .res 1
paused_from: .res 1
tp_type:    .res TP_N             ; the title's falling pieces
tp_rot:     .res TP_N
tp_xl:      .res TP_N
tp_xh:      .res TP_N
tp_yl:      .res TP_N
tp_yh:      .res TP_N
tp_slow:    .res TP_N                ; pieces so far (wraps)

.segment "RODATA"
.include "pieces.inc"
.include "themes.inc"

; row * 10, for the well
mul10:
  .repeat WELL_H, i
    .byte i * WELL_W
  .endrepeat
; screen row * 40
mul40_lo:
  .repeat 25, i
    .byte <(i * 40)
  .endrepeat
mul40_hi:
  .repeat 25, i
    .byte >(i * 40)
  .endrepeat

; frames per row for levels 0-29
gravity:
  .byte 48,43,38,33,28,23,18,13,8,6, 5,5,5,4,4,4,3,3,3,2, 2,2,2,2,2,2,2,2,2,1

; the next-piece preview, top-left pixel of the 4x4 box, per piece
next_px:    .byte 248, 248, 252, 252, 252, 252, 252
next_py:    .byte 30, 34, 34, 34, 34, 34, 34

; points for 1-4 lines, BCD (low, high): 40, 100, 300, 1200
line_pts_lo: .byte $40, $00, $00, $00
line_pts_hi: .byte $00, $01, $03, $12

; wall kicks tried when a rotation does not fit: dx, dy
kick_dx:    .byte 0, 1, $FF, 0, 2, $FE
kick_dy:    .byte 0, 0, 0, $FF, 0, 0
KICKS = 6

str_pause:  .byte " PAUSE  ", 0
str_blank8: .byte "        ", 0
str_game:   .byte "  GAME  ", 0
str_over:   .byte "  OVER  ", 0
str_record: .byte "NEW TOP!", 0
str_push:   .byte "PUSH START", 0
str_press:  .byte "  START ", 0

.segment "CODE"

; ===========================================================================
; Start
; ===========================================================================
game_start:
  sei                               ; we own the machine: no kernel IRQ
  cld
  ldx #$FF
  txs
  jsr clear_bss
  lda #$FF
  sta pad_prev
  lda #1
  sta ghost_on
  lda #$A5
  sta seed
  lda #$5A
  sta seed+1

  ; assets
  Load PAL_MAIN
  UsePalettes PAL_MAIN
  Load CHR_GAME
  UseTileset CHR_GAME, #2
  Load BG_TITLE
  Load BG_GAME
  Load SONG_KOROBEINIKI
  Load SONG_KOROFAST
  Load SONG_PRELUDE
  Load SONG_GAMEOVER
  Load SFX_MOVE
  Load SFX_ROTATE
  Load SFX_LOCK
  Load SFX_DROP
  Load SFX_CLEAR
  Load SFX_QUAD
  Load SFX_LEVEL
  Load SFX_START
  Load SFX_PAUSE

  ; video
  SetChrBanks #2, #2, #0, #1, #2
  SetViewport #0, #0
  SetScroll #0, #0
  jsr setup_indexes
  jsr hide_all_sprites
  SetSpriteCount #SPR_COUNT
  SetLayers #(MIA_VIDEO_LAYER_BACKGROUND | MIA_VIDEO_LAYER_SPRITES)

; ===========================================================================
; Title
; ===========================================================================
title:
  lda #1
  jsr set_mode
  jsr hide_all_sprites
  DrawScreen BG_TITLE, #0, #0, #0
  jsr cl_wait
  jsr setup_indexes
  ldx #TITLE_TOP_COL
  ldy #TITLE_TOP_ROW
  lda #PAL_GOLD
  jsr print_score_top
  jsr show_start_level
  lda #0
  jsr set_theme
  jsr title_init_pieces
  lda #MUS_TITLE
  jsr play_music
  lda #$FF
  sta pad_prev
@loop:
  jsr frame_wait
  jsr random                        ; stir the generator while waiting
  jsr title_update
  ; blink PUSH START
  lda frames
  and #$20
  beq :+
  lda #PAL_HIDDEN
  bra :++
: lda #PAL_UI
: sta text_attr
  lda #<str_push
  ldy #>str_push
  ldx #15
  phy
  ldy #PUSH_ROW
  sta ptr
  pla
  sta ptr+1
  jsr print_at
  ; level select
  lda pad_new
  bit #CL_PAD_LEFT
  beq @right
  lda start_level
  beq @start
  dec start_level
  jsr show_start_level
  jsr sfx_move
  bra @start
@right:
  bit #CL_PAD_RIGHT
  beq @start
  lda start_level
  cmp #9
  beq @start
  inc start_level
  jsr show_start_level
  jsr sfx_move
@start:
  lda pad_new
  and #(CL_PAD_START | CL_PAD_A)
  beq @loop
  jmp new_game

show_start_level:
  lda #PAL_UI
  sta text_attr
  ldx #LEVEL_COL
  ldy #LEVEL_ROW
  jsr cell_at
  lda start_level
  ora #'0'
  jmp put_char

; ===========================================================================
; A game
; ===========================================================================
new_game:
  ; the generator: mix in MIA's free-running time
  lda frames
  eor seed
  sta seed
  jsr random
  ; clear the game state
  ldx #WELL_CELLS-1
: stz well,x
  dex
  bne :-
  stz well
  ldx #0
: stz score,x
  inx
  cpx #3
  bne :-
  stz lines
  stz lines+1
  ldx #7
: stz tally,x
  dex
  bpl :-
  stz new_top
  lda start_level
  sta level
  ; lines to the first level-up: 10 per level from the start level, as in
  ; the classic rules, at least 10
  lda #10
  sta to_next
  ldx start_level
  beq :++
: clc
  adc #10
  dex
  bne :-
  ; but never more than 100
  cmp #101
  bcc :+
  lda #100
: sta to_next
  stz bag_pos
  jsr fill_bag
  lda #2
  jsr set_mode
  jsr draw_game_screen
  lda level
  jsr set_theme
  jsr sfx_start
  lda #MUS_GAME
  jsr play_music
  jsr bag_next
  sta next_type
  jsr spawn
  lda #$FF
  sta pad_prev

game_loop:
  jsr frame_wait
  ; one game tick per elapsed 60 Hz tick, at most three
  lda ticks
  cmp #4
  bcc :+
  lda #3
: sta ticks
  lda pad_new
  bit #CL_PAD_START
  beq @tick
  lda state
  cmp #ST_PAUSE
  beq @tick                         ; tick_pause resumes
  cmp #ST_CLEAR
  bcs @tick                         ; not during a clear or game over
  sta paused_from
  lda #ST_PAUSE
  sta state
  jsr stop_music_keep
  jsr sfx_pause
  jsr hide_piece_sprites
  jsr draw_pause
  stz pad_new
  bra game_loop
@tick:
  jsr game_tick
  lda state
  cmp #ST_OVER
  beq @over
  stz pad_new                       ; edges count once
  dec ticks
  bne @tick
  jsr draw_piece
  bra game_loop
@over:
  jmp game_over

; One 60 Hz tick of play.
game_tick:
  lda state
  cmp #ST_FALL
  bne :+
  jmp tick_fall
: cmp #ST_ARE
  bne :+
  jmp tick_are
: cmp #ST_CLEAR
  bne :+
  jmp tick_clear
: cmp #ST_PAUSE
  bne :+
  jmp tick_pause
: rts

tick_are:
  dec timer
  bne :+
  jsr spawn
: rts

tick_pause:
  lda pad_new
  bit #CL_PAD_START
  beq :+
  lda paused_from
  sta state
  jsr draw_well
  jsr sfx_pause
  lda music
  stz music
  jsr play_music
: rts

; ---------------------------------------------------------------------------
; A falling piece
; ---------------------------------------------------------------------------
tick_fall:
  lda pad_new
  bit #CL_PAD_SELECT
  beq :+
  lda ghost_on
  eor #1
  sta ghost_on
: lda pad_new
  bit #CL_PAD_A
  beq :+
  lda #1
  jsr rotate
  bra @move
: bit #CL_PAD_B
  beq @move
  lda #3
  jsr rotate
@move:
  ; horizontal movement with auto-repeat
  lda pad
  bit #CL_PAD_LEFT
  beq @notLeft
  lda pad_new
  bit #CL_PAD_LEFT
  bne @leftNow
  dec das_timer
  bne @hdone
  lda #DAS_REPEAT
  sta das_timer
  bra @leftGo
@leftNow:
  lda #DAS_DELAY
  sta das_timer
@leftGo:
  lda #$FF
  jsr shift
  bra @hdone
@notLeft:
  bit #CL_PAD_RIGHT
  beq @hdone
  lda pad_new
  bit #CL_PAD_RIGHT
  bne @rightNow
  dec das_timer
  bne @hdone
  lda #DAS_REPEAT
  sta das_timer
  bra @rightGo
@rightNow:
  lda #DAS_DELAY
  sta das_timer
@rightGo:
  lda #1
  jsr shift
@hdone:
  ; hard drop
  lda pad_new
  bit #CL_PAD_UP
  beq @gravity
  jsr hard_drop
  jmp lock_piece
@gravity:
  ; grounded?
  jsr test_down
  bcc @air
  ; on the ground: Down locks at once, otherwise the lock delay runs
  lda pad
  bit #CL_PAD_DOWN
  beq :+
  lda pad_new                       ; only a fresh press, or a held one after a soft drop
  bit #CL_PAD_DOWN
  bne @lockNow
  lda soft_rows
  bne @lockNow
: inc lock_timer
  lda lock_timer
  cmp #LOCK_DELAY
  bcc @done
@lockNow:
  jmp lock_piece
@air:
  stz lock_timer
  inc fall_timer
  lda pad
  bit #CL_PAD_DOWN
  beq @normal
  lda fall_timer
  cmp #SOFT_RATE
  bcc @done
  stz fall_timer
  inc cur_y
  inc soft_rows
  jsr update_ghost
  rts
@normal:
  stz soft_rows
  ldx level
  cpx #29
  bcc :+
  ldx #29
: lda fall_timer
  cmp gravity,x
  bcc @done
  stz fall_timer
  inc cur_y
  jsr update_ghost
@done:
  rts

; C = 1 when the piece cannot move down.
test_down:
  jsr load_test
  inc t_y
  jmp fits

; Copy the current piece into the test variables.
load_test:
  lda cur_type
  sta t_type
  lda cur_rot
  sta t_rot
  lda cur_x
  sta t_x
  lda cur_y
  sta t_y
  rts

; A = 1 (clockwise) or 3 (counter-clockwise).
rotate:
  ldx cur_type
  cpx #1                            ; the O piece does not turn
  beq @no
  clc
  adc cur_rot
  and #3
  sta tmp+3
  ldx #0
@kick:
  stx kick_i
  lda cur_type
  sta t_type
  lda tmp+3
  sta t_rot
  lda cur_x
  clc
  adc kick_dx,x
  sta t_x
  lda cur_y
  clc
  adc kick_dy,x
  bmi @next                         ; never above the top row
  sta t_y
  ; the long kicks are for the I piece only
  cpx #4
  bcc :+
  lda cur_type
  bne @next
: jsr fits
  bcc @ok
@next:
  ldx kick_i
  inx
  cpx #KICKS
  bne @kick
@no:
  rts
@ok:
  lda t_rot
  sta cur_rot
  lda t_x
  sta cur_x
  lda t_y
  sta cur_y
  jsr moved
  jmp sfx_rotate

; A = -1 or 1.
shift:
  sta tmp+3
  jsr load_test
  lda t_x
  clc
  adc tmp+3
  sta t_x
  jsr fits
  bcs @no
  lda t_x
  sta cur_x
  jsr moved
  jmp sfx_move
@no:
  rts

; After a successful move or turn: maybe restart the lock delay.
moved:
  jsr update_ghost
  lda lock_timer
  beq :+
  lda lock_resets
  cmp #LOCK_RESETS
  bcs :+
  inc lock_resets
  stz lock_timer
: rts

hard_drop:
  stz drops
@down:
  jsr test_down
  bcs @landed
  inc cur_y
  inc drops
  bra @down
@landed:
  lda drops                           ; 2 points a row
  asl a
  jsr add_score_bin
  jmp sfx_drop

; ---------------------------------------------------------------------------
; C = 1 unless the piece in t_type/t_rot/t_x/t_y fits the well.
; ---------------------------------------------------------------------------
fits:
  lda t_type
  asl a
  asl a
  asl a
  asl a
  sta tmp
  lda t_rot
  asl a
  asl a
  ora tmp
  tax
  lda #4
  sta fcnt
  phy
@cell:
  lda piece_x,x
  clc
  adc t_x
  cmp #WELL_W                       ; also catches negative columns
  bcs @fail
  sta cellc
  lda piece_y,x
  clc
  adc t_y
  cmp #WELL_H
  bcs @fail
  tay
  lda mul10,y
  clc
  adc cellc
  tay
  lda well,y
  bne @fail
  inx
  dec fcnt
  bne @cell
  ply
  clc
  rts
@fail:
  ply
  sec
  rts

; The ghost: where a hard drop would land.
update_ghost:
  jsr load_test
@down:
  inc t_y
  jsr fits
  bcc @down
  ldx t_y
  dex
  stx ghost_y
  rts

; ---------------------------------------------------------------------------
; A new piece at the top, or game over.
; ---------------------------------------------------------------------------
spawn:
  inc spawned
  lda next_type
  sta cur_type
  jsr bag_next
  sta next_type
  stz cur_rot
  lda #3
  sta cur_x
  stz cur_y
  stz fall_timer
  stz lock_timer
  stz lock_resets
  stz soft_rows
  lda #ST_FALL
  sta state
  jsr draw_next
  jsr check_danger
  jsr load_test
  jsr fits
  bcc :+
  lda #ST_OVER
  sta state
  rts
: jsr update_ghost
  jmp draw_piece

; The music speeds up while the stack is high.
check_danger:
  ldx #0
: lda well,x
  bne @found
  inx
  cpx #WELL_CELLS
  bne :-
@found:
  ; X = first filled cell; rows 0-5 are the top 60 cells
  lda music
  cmp #MUS_FAST
  beq @isFast
  cpx #60
  bcs @rts
  lda #MUS_FAST
  jmp play_music
@isFast:
  cpx #90
  bcc @rts
  lda #MUS_GAME
  jmp play_music
@rts:
  rts

; ---------------------------------------------------------------------------
; Lock the piece into the well, then look for full lines.
; ---------------------------------------------------------------------------
lock_piece:
  lda soft_rows                     ; a point per soft-dropped row
  jsr add_score_bin
  jsr hide_piece_sprites
  jsr load_test
  lda t_type
  asl a
  asl a
  asl a
  asl a
  sta tmp
  lda t_rot
  asl a
  asl a
  ora tmp
  tax
  lda #4
  sta cnt
@cell:
  lda piece_x,x
  clc
  adc t_x
  sta cellc
  lda piece_y,x
  clc
  adc t_y
  sta tmp+1                         ; row
  tay
  lda mul10,y
  clc
  adc cellc
  tay
  lda cur_type
  inc a
  sta well,y
  phx
  sta tmp+2
  ; draw it
  lda cellc
  clc
  adc #WELL_COL
  tax
  lda tmp+1
  clc
  adc #WELL_ROW
  tay
  jsr cell_at
  lda #T_BLOCK
  sta IDXA_PORT
  lda tmp+2
  sta IDXB_PORT
  plx
  inx
  dec cnt
  bne @cell
  ; full rows, top to bottom, among the four the piece covers
  stz clear_n
  lda cur_y
  sta tmp+1
  lda #4
  sta cnt
@row:
  lda tmp+1
  cmp #WELL_H
  bcs @rowNext
  tay
  ldx mul10,y
  ldy #WELL_W
: lda well,x
  beq @rowNext
  inx
  dey
  bne :-
  ldx clear_n                       ; full
  lda tmp+1
  sta clear_rows,x
  inc clear_n
@rowNext:
  inc tmp+1
  dec cnt
  bne @row
  lda clear_n
  beq @none
  lda #ST_CLEAR
  sta state
  lda #CLEAR_FRAMES
  sta timer
  lda clear_n
  cmp #4
  beq :+
  jmp sfx_clear
: jmp sfx_quad
@none:
  jsr sfx_lock
  lda #ST_ARE
  sta state
  lda #ARE_FRAMES
  sta timer
  rts

; The line clear: a flash, then the rows wipe out from the middle.
tick_clear:
  dec timer
  beq @collapse
  lda timer
  cmp #21
  bcc @wipe
  ; flash: white on even frames of four
  and #4
  beq :+
  lda #T_FLASH
  ldx #PAL_FLASH
  jmp draw_clear_rows
: lda #T_BLOCK
  ldx #0                            ; 0: the rows' own colours
  jmp draw_clear_rows
@wipe:
  ; 20 frames, five steps of four: erase columns 4-5, 3-6, ... 0-9
  and #3
  bne @rts
  lda timer
  lsr a
  lsr a
  dec a                             ; 4..0
  sta tmp+3
  ldx #0
@each:
  phx
  lda clear_rows,x
  clc
  adc #WELL_ROW
  tay
  lda tmp+3                         ; left column: 4 - (4 - step) ... = step
  clc
  adc #WELL_COL
  tax
  phy
  jsr cell_at
  lda #T_WELL
  sta IDXA_PORT
  lda #PAL_UI
  sta IDXB_PORT
  ply
  lda #WELL_COL + 9
  sec
  sbc tmp+3
  tax
  jsr cell_at
  lda #T_WELL
  sta IDXA_PORT
  lda #PAL_UI
  sta IDXB_PORT
  plx
  inx
  cpx clear_n
  bne @each
@rts:
  rts
@collapse:
  ; drop every row above each cleared one (top to bottom order)
  ldx #0
@cr:
  phx
  lda clear_rows,x
  tay
  lda mul10,y
  clc
  adc #WELL_W - 1
  tax                               ; last cell of the cleared row
@shift:
  cpx #WELL_W
  bcc @top
  lda well-WELL_W,x
  sta well,x
  dex
  bra @shift
@top:
  stz well,x
  dex
  bpl @top
  plx
  inx
  cpx clear_n
  bne @cr
  jsr draw_well
  jsr score_lines
  lda #ST_ARE
  sta state
  lda #ARE_FRAMES
  sta timer
  rts

; A = tile, X = palette (0: each cell's own) for every cell of the cleared rows.
draw_clear_rows:
  sta tmp+2
  stx tmp+3
  ldx #0
@row:
  phx
  lda clear_rows,x
  sta tmp+1
  clc
  adc #WELL_ROW
  tay
  ldx #WELL_COL
  jsr cell_at
  ldy tmp+1
  ldx mul10,y
  ldy #WELL_W
: lda tmp+2
  sta IDXA_PORT
  lda tmp+3
  bne :+
  lda well,x
: sta IDXB_PORT
  inx
  dey
  bne :--
  plx
  inx
  cpx clear_n
  bne @row
  rts

; Score the clear: points, lines, tally and level.
score_lines:
  ldx clear_n
  dex
  ; points: line_pts * (level + 1)
  lda level
  sta cnt
@pts:
  sed
  clc
  lda score
  adc line_pts_lo,x
  sta score
  lda score+1
  adc line_pts_hi,x
  sta score+1
  lda score+2
  adc #0
  sta score+2
  cld
  bcc :+
  lda #$99                          ; stop at 999999
  sta score
  sta score+1
  sta score+2
: dec cnt
  bpl @pts
  ; tally
  txa
  asl a
  tax
  sed
  clc
  lda tally,x
  adc #1
  sta tally,x
  lda tally+1,x
  adc #0
  sta tally+1,x
  ; lines
  clc
  lda lines
  adc clear_n
  sta lines
  lda lines+1
  adc #0
  sta lines+1
  cld
  ; level
  lda to_next
  sec
  sbc clear_n
  beq @up
  bcs @same
@up:
  clc
  adc #10
  sta to_next
  inc level
  lda level
  jsr set_theme
  jsr sfx_level
  bra @show
@same:
  sta to_next
@show:
  jmp draw_stats

; A = binary points (0-255) added to the score.
add_score_bin:
  tax
  beq @rts
@one:
  sed
  clc
  lda score
  adc #1
  sta score
  lda score+1
  adc #0
  sta score+1
  lda score+2
  adc #0
  sta score+2
  cld
  bcc :+
  lda #$99
  sta score
  sta score+1
  sta score+2
: dex
  bne @one
  jsr draw_score
@rts:
  rts

; ---------------------------------------------------------------------------
; Game over: the well fills with gray from the bottom, then GAME OVER.
; ---------------------------------------------------------------------------
game_over:
  lda #3
  jsr set_mode
  jsr hide_all_sprites
  lda #MUS_OVER
  jsr play_music
  ; a new top score?
  lda score+2
  cmp top+2
  bne :+
  lda score+1
  cmp top+1
  bne :+
  lda score
  cmp top
: bcc @fill
  beq @fill
  lda score
  sta top
  lda score+1
  sta top+1
  lda score+2
  sta top+2
  lda #1
  sta new_top
@fill:
  lda #WELL_H - 1
  sta over_row
@row:
  ldx #3
: phx
  jsr frame_wait
  plx
  dex
  bne :-
  lda over_row
  clc
  adc #WELL_ROW
  tay
  ldx #WELL_COL
  jsr cell_at
  ldx #WELL_W
: lda #T_BLOCK
  sta IDXA_PORT
  lda #PAL_GRAY
  sta IDXB_PORT
  dex
  bne :-
  dec over_row
  bpl @row
  ; the words
  lda #PAL_UI
  sta text_attr
  lda #<str_game
  sta ptr
  lda #>str_game
  sta ptr+1
  ldx #WELL_COL + 1
  ldy #WELL_ROW + 8
  jsr print_at
  lda #<str_over
  sta ptr
  lda #>str_over
  sta ptr+1
  ldx #WELL_COL + 1
  ldy #WELL_ROW + 10
  jsr print_at
  lda new_top
  beq :+
  lda #PAL_GOLD
  sta text_attr
  lda #<str_record
  sta ptr
  lda #>str_record
  sta ptr+1
  ldx #WELL_COL + 1
  ldy #WELL_ROW + 13
  jsr print_at
  jsr draw_top
:
  ; wait a second, then for Start
  lda #60
  sta timer
: jsr frame_wait
  dec timer
  bne :-
  lda #$FF
  sta pad_prev
@wait:
  jsr frame_wait
  lda pad_new
  and #(CL_PAD_START | CL_PAD_A)
  beq @wait
  jmp title

; ===========================================================================
; Drawing
; ===========================================================================

; The game screen with the HUD filled in.
draw_game_screen:
  jsr hide_all_sprites
  DrawScreen BG_GAME, #0, #0, #0
  jsr cl_wait
  jsr setup_indexes
  jsr draw_stats
  jmp draw_top

draw_stats:
  jsr draw_score
  ; lines: 3 digits
  lda #PAL_UI
  sta text_attr
  ldx #3
  ldy #10
  jsr cell_at
  lda lines+1
  jsr put_digit_lo
  lda lines
  jsr put_bcd
  ; level: 2 digits
  ldx #3
  ldy #13
  jsr cell_at
  lda level
  jsr bin_to_bcd
  jsr put_bcd
  ; tally
  ldx #0
  lda #18
  sta trow
@t:
  stx tidx
  ldx #7
  ldy trow
  jsr cell_at
  ldx tidx
  lda tally+1,x
  jsr put_digit_lo
  ldx tidx
  lda tally,x
  jsr put_bcd
  inc trow
  ldx tidx
  inx
  inx
  cpx #8
  bne @t
  rts

draw_score:
  lda #PAL_UI
  sta text_attr
  ldx #3
  ldy #4
  jsr cell_at
  lda score+2
  jsr put_bcd
  lda score+1
  jsr put_bcd
  lda score
  jmp put_bcd

draw_top:
  ldx #3
  ldy #7
  lda #PAL_GOLD
  ; fall through
; X, Y = column, row; A = palette: the top score in six digits.
print_score_top:
  sta text_attr
  jsr cell_at
  lda top+2
  jsr put_bcd
  lda top+1
  jsr put_bcd
  lda top
  jmp put_bcd

; The whole well from the well array.
draw_well:
  stz tmp+1
@row:
  lda tmp+1
  clc
  adc #WELL_ROW
  tay
  ldx #WELL_COL
  jsr cell_at
  ldy tmp+1
  ldx mul10,y
  ldy #WELL_W
@cell:
  lda well,x
  beq @empty
  sta IDXB_PORT
  lda #T_BLOCK
  sta IDXA_PORT
  bra @next
@empty:
  lda #T_WELL
  sta IDXA_PORT
  lda #PAL_UI
  sta IDXB_PORT
@next:
  inx
  dey
  bne @cell
  inc tmp+1
  lda tmp+1
  cmp #WELL_H
  bne @row
  rts

draw_pause:
  lda #PAL_UI
  sta text_attr
  ldy #WELL_ROW + 8
  lda #<str_blank8
  ldx #>str_blank8
  jsr @line
  ldy #WELL_ROW + 9
  lda #<str_pause
  ldx #>str_pause
  jsr @line
  ldy #WELL_ROW + 10
  lda #<str_blank8
  ldx #>str_blank8
@line:
  sta ptr
  stx ptr+1
  ldx #WELL_COL + 1
  jmp print_at

; ---------------------------------------------------------------------------
; Sprites
; ---------------------------------------------------------------------------

; The falling piece and its ghost.
draw_piece:
  lda state
  cmp #ST_FALL
  beq :+
  rts
: lda cur_type
  asl a
  asl a
  asl a
  asl a
  sta tmp
  lda cur_rot
  asl a
  asl a
  ora tmp
  sta tmp+3                         ; table index
  lda cur_type
  inc a
  sta s_attr
  ; ghost, sprites 0-3
  stz s_hide
  lda ghost_on
  bne :+
  inc s_hide
: lda ghost_y
  cmp cur_y
  bne :+
  lda #1
  sta s_hide
: lda #T_GHOST
  sta s_tile
  lda ghost_y
  sta tmp+2
  ldx #SPR_GHOST
  jsr draw_cells
  ; the piece, sprites 4-7
  stz s_hide
  lda #T_BLOCK
  sta s_tile
  lda cur_y
  sta tmp+2
  ldx #SPR_PIECE
  ; fall through
; Four sprites from X for the piece cells at table index tmp+3, well
; column cur_x, well row tmp+2.
draw_cells:
  lda #4
  sta cnt
  ldy tmp+3
@c:
  phx
  lda piece_x,y
  clc
  adc cur_x
  clc
  adc #WELL_COL
  asl a
  asl a
  asl a
  sta s_x
  stz s_x+1
  lda piece_y,y
  clc
  adc tmp+2
  clc
  adc #WELL_ROW
  asl a
  asl a
  asl a
  sta s_y
  stz s_y+1
  plx
  jsr write_sprite
  inx
  iny
  dec cnt
  bne @c
  rts

; The next piece in its box, sprites 8-11.
draw_next:
  lda next_type
  tax
  inc a
  sta s_attr
  lda #T_BLOCK
  sta s_tile
  stz s_hide
  lda next_px,x
  sta tmp+1
  lda next_py,x
  sta tmp+2
  txa
  asl a
  asl a
  asl a
  asl a
  tay                               ; rotation 0
  lda #4
  sta cnt
  ldx #SPR_NEXT
@c:
  lda piece_x,y
  asl a
  asl a
  asl a
  clc
  adc tmp+1
  sta s_x
  lda #0
  adc #0
  sta s_x+1
  lda piece_y,y
  asl a
  asl a
  asl a
  clc
  adc tmp+2
  sta s_y
  stz s_y+1
  jsr write_sprite
  inx
  iny
  dec cnt
  bne @c
  rts

hide_piece_sprites:
  lda #1
  sta s_hide
  ldx #SPR_GHOST
: jsr write_sprite
  inx
  cpx #SPR_PIECE + 4
  bne :-
  rts

hide_all_sprites:
  lda #1
  sta s_hide
  ldx #0
: jsr write_sprite
  inx
  cpx #32
  bne :-
  rts

; X = sprite (0-31): writes its record from s_tile, s_x, s_y, s_attr, s_hide.
; Keeps X and Y.
write_sprite:
  phy
  txa
  clc
  adc #IDX_OAM
  sta IDXB_SELECT
  lda s_tile
  sta IDXB_PORT
  lda s_x
  sta IDXB_PORT
  lda s_y
  sta IDXB_PORT
  lda s_attr
  sta IDXB_PORT
  lda s_y+1
  and #1
  asl a
  asl a
  sta tmp
  lda s_x+1
  and #3
  ora tmp
  ldy s_hide
  beq :+
  ora #MIA_VIDEO_SPRITE_EXT_DISABLE
: sta IDXB_PORT
  ply
  rts

; ---------------------------------------------------------------------------
; Background cells through our two descriptors: IDX_T in window A streams
; tiles, IDX_C in window B the matching attributes, both stepping by one.
; ---------------------------------------------------------------------------
setup_indexes:
  jsr cl_wait
  lda #IDX_T
  sta IDXA_SELECT
  lda #CFG_IDXA_FLAGS
  sta CFG_SELECT
  lda #(1 << IDX_FLAG_W_STP_ENA)
  sta CFG_PORT
  lda #CFG_IDXA_STP_L
  sta CFG_SELECT
  lda #1
  sta CFG_PORT
  lda #CFG_IDXA_STP_H
  sta CFG_SELECT
  stz CFG_PORT
  lda #IDX_C
  sta IDXB_SELECT
  lda #CFG_IDXB_FLAGS
  sta CFG_SELECT
  lda #(1 << IDX_FLAG_W_STP_ENA)
  sta CFG_PORT
  lda #CFG_IDXB_STP_L
  sta CFG_SELECT
  lda #1
  sta CFG_PORT
  lda #CFG_IDXB_STP_H
  sta CFG_SELECT
  stz CFG_PORT
  rts

; X = column, Y = row: points both windows at that cell of table 0.
; Keeps X? No: uses A, X, Y; keeps nothing but the windows.
cell_at:
  phx
  txa
  clc
  adc mul40_lo,y
  sta ctmp
  lda mul40_hi,y
  adc #0
  sta ctmp+1
  lda #IDX_T
  sta IDXA_SELECT
  lda #IDX_C
  sta IDXB_SELECT
  ; tiles
  lda #CFG_IDXA_ADDR_H
  sta CFG_SELECT
  lda #^NT0
  sta CFG_PORT
  clc
  lda ctmp
  adc #<NT0
  tax
  lda ctmp+1
  adc #>NT0
  ldy #CFG_IDXA_ADDR_M
  sty CFG_SELECT
  sta CFG_PORT
  lda #CFG_IDXA_ADDR_L
  sta CFG_SELECT
  stx CFG_PORT
  ; attributes
  lda #CFG_IDXB_ADDR_H
  sta CFG_SELECT
  lda #^AT0
  sta CFG_PORT
  clc
  lda ctmp
  adc #<AT0
  tax
  lda ctmp+1
  adc #>AT0
  ldy #CFG_IDXB_ADDR_M
  sty CFG_SELECT
  sta CFG_PORT
  lda #CFG_IDXB_ADDR_L
  sta CFG_SELECT
  stx CFG_PORT
  plx
  rts

; A = character, at the windows' cell, in text_attr.
put_char:
  sta IDXA_PORT
  lda text_attr
  sta IDXB_PORT
  rts

; A = BCD byte: two digits.
put_bcd:
  pha
  lsr a
  lsr a
  lsr a
  lsr a
  ora #'0'
  jsr put_char
  pla
put_digit_lo:
  and #$0F
  ora #'0'
  jmp put_char

; A = 0-99 -> BCD
bin_to_bcd:
  ldx #0
: cmp #10
  bcc :+
  sbc #10
  inx
  bra :-
: sta tmp
  txa
  asl a
  asl a
  asl a
  asl a
  ora tmp
  rts

; ptr = zero-terminated string, X = column, Y = row, text_attr = palette.
print_at:
  jsr cell_at
  ldy #0
: lda (ptr),y
  beq :+
  jsr put_char
  iny
  bra :-
: rts

; ===========================================================================
; Frame pacing, input and sound
; ===========================================================================

; Waits for the next 60 Hz tick; reads the pad; ticks the sound effect.
frame_wait:
  WaitTick
fw_after:
  sta ticks
  inc frames
  TickSound #VOICE_SFX
  ReadPad #0
  sta pad
  lda pad_prev
  eor #$FF
  and pad
  sta pad_new
  lda pad
  sta pad_prev
  jmp setup_after_lib

; The library leaves its own descriptors in the windows; ours are reselected
; by cell_at. Nothing to do here, but keep the hook in one place.
setup_after_lib:
  rts

; A = MUS_*: plays that song unless it is already playing.
play_music:
  cmp music
  beq @rts
  pha
  jsr stop_music
  pla
  sta music
  cmp #MUS_GAME
  bne :+
  PlaySong SONG_KOROBEINIKI
  rts
: cmp #MUS_FAST
  bne :+
  PlaySong SONG_KOROFAST
  rts
: cmp #MUS_TITLE
  bne :+
  PlaySong SONG_PRELUDE
  rts
: cmp #MUS_OVER
  bne @rts
  PlaySong SONG_GAMEOVER
@rts:
  rts

; Stops the song that is playing; music keeps its number (for pause).
stop_music_keep:
  lda music
  pha
  jsr stop_music
  pla
  sta music
  rts

stop_music:
  lda music
  cmp #MUS_GAME
  bne :+
  StopSong SONG_KOROBEINIKI
  bra @done
: cmp #MUS_FAST
  bne :+
  StopSong SONG_KOROFAST
  bra @done
: cmp #MUS_TITLE
  bne :+
  StopSong SONG_PRELUDE
  bra @done
: cmp #MUS_OVER
  bne @done
  StopSong SONG_GAMEOVER
@done:
  stz music
  rts

sfx_move:   PlaySound SFX_MOVE, #VOICE_SFX
            rts
sfx_rotate: PlaySound SFX_ROTATE, #VOICE_SFX
            rts
sfx_lock:   PlaySound SFX_LOCK, #VOICE_SFX
            rts
sfx_drop:   PlaySound SFX_DROP, #VOICE_SFX
            rts
sfx_clear:  PlaySound SFX_CLEAR, #VOICE_SFX
            rts
sfx_quad:   PlaySound SFX_QUAD, #VOICE_SFX
            rts
sfx_level:  PlaySound SFX_LEVEL, #VOICE_SFX
            rts
sfx_start:  PlaySound SFX_START, #VOICE_SFX
            rts
sfx_pause:  PlaySound SFX_PAUSE, #VOICE_SFX
            rts

; ===========================================================================
; Randomness: a 16-bit xorshift; pieces come from shuffled bags of seven.
; ===========================================================================
random:
  lda seed+1
  lsr a
  lda seed
  ror a
  eor seed+1
  sta seed+1                        ; x ^= x >> 7 (high byte part)
  ror a
  eor seed
  sta seed
  eor seed+1
  sta seed+1
  lda seed
  rts

; A = 0-6, the next piece.
bag_next:
  lda bag_pos
  cmp #7
  bcc :+
  jsr fill_bag
  stz bag_pos
: ldx bag_pos
  inc bag_pos
  lda bag,x
  rts

fill_bag:
  ldx #6
: txa
  sta bag,x
  dex
  bpl :-
  ; Fisher-Yates: for i = 6..1, swap bag[i] with bag[rand % (i+1)]
  ldx #6
@sw:
  stx tmp+2
  jsr random
  ; tmp = random % (i + 1) by repeated subtraction
  ldx tmp+2
  inx
  stx tmp+3
@mod:
  cmp tmp+3
  bcc :+
  sbc tmp+3
  bra @mod
: tay
  ldx tmp+2
  lda bag,x
  pha
  lda bag,y
  sta bag,x
  pla
  sta bag,y
  dex
  bne @sw
  rts

; ===========================================================================
; Level colours: A = level; theme (level mod 8) goes into palette 0 colours 1-4.
; ===========================================================================
set_mode:
  sta SIGNATURE+2
  lda #'K'
  sta SIGNATURE
  lda #'B'
  sta SIGNATURE+1
  rts

set_theme:
  and #7
  asl a
  asl a
  asl a
  tay
  jsr cl_wait
  lda #IDX_P
  sta IDXA_SELECT
  lda #CFG_IDXA_FLAGS
  sta CFG_SELECT
  lda #(1 << IDX_FLAG_W_STP_ENA)
  sta CFG_PORT
  lda #CFG_IDXA_STP_L
  sta CFG_SELECT
  lda #1
  sta CFG_PORT
  lda #CFG_IDXA_STP_H
  sta CFG_SELECT
  stz CFG_PORT
  lda #CFG_IDXA_ADDR_H
  sta CFG_SELECT
  lda #^(PAL_RAM + 2)
  sta CFG_PORT
  lda #CFG_IDXA_ADDR_M
  sta CFG_SELECT
  lda #>(PAL_RAM + 2)
  sta CFG_PORT
  lda #CFG_IDXA_ADDR_L
  sta CFG_SELECT
  lda #<(PAL_RAM + 2)
  sta CFG_PORT
  ldx #8
: lda themes,y
  sta IDXA_PORT
  iny
  dex
  bne :-
  rts

; ===========================================================================
; The title's falling pieces: sprites behind the lattice (priority bit).
; ===========================================================================
title_init_pieces:
  ldx #TP_N - 1
@p:
  jsr tp_respawn
  ; stagger them: y = -32 - X * 60
  txa
  asl a
  asl a
  sta tmp
  asl a
  asl a
  asl a
  asl a                             ; X * 64
  sec
  sbc tmp                           ; X * 60
  sta tmp
  lda #<-32
  sec
  sbc tmp
  sta tp_yl,x
  lda #$FF
  sta tp_yh,x
  dex
  bpl @p
  rts

; X = piece: new type, turn, column and speed, at y = -32. Keeps X.
tp_respawn:
  jsr random
@m7:
  cmp #7
  bcc :+
  sbc #7
  bra @m7
: sta tp_type,x
  jsr random
  and #3
  sta tp_rot,x
  jsr random
  and #1
  sta tp_slow,x
  jsr random
@m37:
  cmp #37
  bcc :+
  sbc #37
  bra @m37
: stz tp_xh,x
  asl a
  asl a
  asl a
  rol tp_xh,x
  sta tp_xl,x
  lda #<-32
  sta tp_yl,x
  lda #$FF
  sta tp_yh,x
  rts

title_update:
  ldx #0
@p:
  stx tpi
  lda tp_slow,x
  beq @move
  lda frames
  and #1
  bne @draw
@move:
  inc tp_yl,x
  bne :+
  inc tp_yh,x
: lda tp_yh,x
  bne @draw                         ; still above the top
  lda tp_yl,x
  cmp #208
  bcc @draw
  jsr tp_respawn
@draw:
  lda tp_type,x
  inc a
  ora #$10                          ; priority: behind the background's ink
  sta s_attr
  lda #T_BLOCK
  sta s_tile
  stz s_hide
  lda tp_type,x
  asl a
  asl a
  asl a
  asl a
  sta tmp
  lda tp_rot,x
  asl a
  asl a
  ora tmp
  tay
  txa
  asl a
  asl a
  clc
  adc #SPR_TITLE
  sta tmp+3                         ; first sprite
  lda #4
  sta cnt
@c:
  ldx tpi
  lda piece_x,y
  asl a
  asl a
  asl a
  clc
  adc tp_xl,x
  sta s_x
  lda tp_xh,x
  adc #0
  sta s_x+1
  lda piece_y,y
  asl a
  asl a
  asl a
  clc
  adc tp_yl,x
  sta s_y
  lda tp_yh,x
  adc #0
  sta s_y+1
  ldx tmp+3
  jsr write_sprite
  inc tmp+3
  iny
  dec cnt
  bne @c
  ldx tpi
  inx
  cpx #TP_N
  beq :+
  jmp @p
: rts

; ===========================================================================
; Zero the BSS segment (BRUN does not).
; ===========================================================================
clear_bss:
  lda #<__BSS_RUN__
  sta ptr
  lda #>__BSS_RUN__
  sta ptr+1
  ldx #>__BSS_SIZE__
  ldy #0
  lda #0
@pages:
  cpx #0
  beq @tail
  sta (ptr),y
  iny
  bne @pages
  inc ptr+1
  dex
  bra @pages
@tail:
  cpy #<__BSS_SIZE__
  beq @done
  sta (ptr),y
  iny
  bra @tail
@done:
  rts
