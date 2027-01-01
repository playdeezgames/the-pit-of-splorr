// Browser layer: drawing, sounds and input routing. Rules and state live in package game.
#+build js
package main

import "base:runtime"
import "core:fmt"
import "core:math"
import "pit:game"

foreign import canvas "canvas"
@(default_calling_convention = "contextless")
foreign canvas {
	// rgb is 0xRRGGBB; coordinates are logical pixels, y down.
	clear_screen :: proc(rgb: u32) ---
	// A filled polygon of n points (x, y pairs), outlined. fill_alpha 0 leaves it hollow.
	poly :: proc(pts: [^]f32, n: i32, fill: u32, fill_alpha: f32, line: u32, dashed: bool) ---
	line :: proc(x1, y1, x2, y2: f32, rgb: u32) ---
	play_sound :: proc(sound: i32) ---
	// Bitmap text (m5x7). y is the baseline; x is the centre when centered.
	draw_text :: proc(x, y: f32, text: string, rgb: u32, scale: i32, centered: bool) ---
	random_seed :: proc() -> u32 ---
	load_best :: proc() -> i32 ---
	save_best :: proc(best: i32) ---
	touch_screen :: proc() -> b32 --- // a phone or tablet: the hints name touches, not keys
}

W :: 200
H :: 252
CELL :: 12
PIT_X :: (W - game.COLS * CELL) / 2
PIT_Y :: 27
FLOOR :: PIT_Y + game.ROWS * CELL

BG :: 0x0c0907
HOLLOW :: 0x16100c
EARTH :: 0x2b2018
EDGE :: 0x6b5340
HILITE :: 0xffffff
TEXT :: 0xe8dccb
DIM :: 0x9a8a78
HAND :: 0xffc94a
GREEN :: 0x9bd07a

// By kind: fill and edge.
STONE := [game.KINDS][2]u32 {
	{0x7a4a32, 0xc98a62},
	{0x5f6b3a, 0xa9ba6c},
	{0x3f6470, 0x7db4c4},
	{0x84692c, 0xd8b45a},
	{0x6b4668, 0xb584b0},
	{0x6e3535, 0xc97272},
	{0x3d6652, 0x77b596},
	{0x52565f, 0x9aa1ae},
	{0x80552a, 0xd9975a},
}

ctx: runtime.Context
state: game.Game
saved: int // the best score in the browser's storage

main :: proc() {
	ctx = context
	saved = int(load_best())
	state = game.new_game(random_seed(), saved)
}

// 0 left, 1 right, 2 up, 3 down.
@(export)
hold :: proc "c" (dir: i32, down: b32) {
	context = ctx
	game.hold(&state, game.Dir(dir), bool(down))
}

// A finger or the mouse: takes hold of the row at a height on the canvas, then drags it column by column.
@(export)
grab :: proc "c" (y: f32) {
	context = ctx
	if game.live(&state) {game.pick_row(&state, int((FLOOR - y) / CELL))}
}

@(export)
drag :: proc "c" (dir: i32) {
	context = ctx
	game.slide(&state, int(dir))
}

@(export)
action :: proc "c" () {
	context = ctx
	game.action(&state)
}

@(export)
pause :: proc "c" (only_on: b32) {
	context = ctx
	if only_on && state.paused {return}
	game.toggle_pause(&state)
}

// False on the title, the closing card and while paused, when any tap is the action.
@(export)
playing :: proc "c" () -> b32 {return state.phase == .Play && !state.paused}

// QA: advance the game by secs in 60 Hz frames and draw, for a browser that is not running frames.
@(export)
qa_advance :: proc "c" (secs: f32) {
	context = ctx
	for t: f32 = 0; t < secs; t += 1.0 / 60 {tick(1.0 / 60)}
	draw()
}

// QA: a new game from this seed, so a script sees the same pieces every time.
@(export)
qa_start :: proc "c" (seed: u32) {
	context = ctx
	state = game.new_game(seed, state.best)
	game.start(&state)
}

// QA. 0: the piece's pit row; 1: the row in hand; 2: score; 3: rows cleared; 4: pieces; 5: rows in the pit.
@(export)
qa_get :: proc "c" (what: i32) -> i32 {
	context = ctx
	switch what {
	case 0: return i32(state.piece.y)
	case 1: return i32(state.row)
	case 2: return i32(state.score)
	case 3: return i32(state.cleared)
	case 4: return i32(state.pieces)
	}
	return i32(game.height(&state))
}

// QA, for pictures: fills a row by its mask (bit 0 is the left column), and puts a piece at the top.
@(export)
qa_row :: proc "c" (y: i32, filled: u32) {
	for &c, x in state.cells[y] {c = u8(1 + (x / 2 + int(y) * 4) % game.KINDS) if filled >> uint(x) & 1 != 0 else 0}
}

@(export)
qa_piece :: proc "c" (kind, turns, col: i32) {
	context = ctx
	state.piece = game.make_piece(int(kind), int(turns), int(col))
	state.fall_t, state.rest_t = 0, 0
}

tick :: proc(dt: f32) {
	game.update(&state, dt)
	// Compared with what is stored, because a dropped piece can end the game between frames.
	if state.best > saved {
		saved = state.best
		save_best(i32(saved))
	}
	for s in game.take_sounds(&state) {play_sound(i32(s))}
}

@(export)
step :: proc(dt: f64, c: runtime.Context) -> bool {
	context = ctx
	tick(f32(min(dt, 0.1)))
	draw()
	free_all(context.temp_allocator)
	return true
}

text :: proc(x, y: f32, s: string, rgb: u32 = TEXT, scale: i32 = 1, centered := false) {
	draw_text(x, y, s, rgb, scale, centered)
}

rect :: proc(x, y, w, h: f32, rgb: u32, alpha: f32 = 1, outline: u32 = 0) {
	p := [8]f32{x, y, x + w, y, x + w, y + h, x, y + h}
	poly(&p[0], 4, rgb, alpha, outline if outline != 0 else rgb, false)
}

// Half way to the background.
faded :: proc(rgb: u32) -> u32 {return (rgb >> 2 & 0x3f3f3f) + (BG >> 1 & 0x7f7f7f)}

row_y :: proc(y: int) -> f32 {return f32(FLOOR - (y + 1) * CELL)}

// One row of the pit: runs of one kind are a single slab, so a row reads as something that slides whole.
// The columns past either edge are the other side of the pit, drawn faded.
draw_row :: proc(y: int) {
	row := &state.cells[y]
	top := row_y(y)
	going := state.clearing >> uint(y) & 1 != 0
	h: f32 = CELL
	if going {
		h *= 1 - state.clear_t / game.CLEAR_TIME
		top += (CELL - h) / 2
	}
	for x in -3 ..= game.COLS + 2 {
		c := row[(x + game.COLS) % game.COLS]
		if c == 0 {continue}
		left := f32(PIT_X) + (f32(x) + state.slip[y]) * CELL
		outside := left < PIT_X - CELL / 2 || left > PIT_X + (game.COLS - 0.5) * CELL
		if left < PIT_X - 2 * CELL - 1 || left > PIT_X + (game.COLS + 1) * CELL + 1 {continue}
		fill, edge := STONE[c - 1][0], STONE[c - 1][1]
		if going {fill, edge = HILITE, HILITE}
		if outside {fill, edge = faded(fill), faded(edge)}
		rect(left, top, CELL, h, fill)
		line(left, top, left + CELL, top, edge)
		line(left, top + h, left + CELL, top + h, edge)
		if row[(x + game.COLS - 1) % game.COLS] != c {line(left, top, left, top + h, edge)}
		if row[(x + 1 + game.COLS) % game.COLS] != c {line(left + CELL, top, left + CELL, top + h, edge)}
	}
}

has :: proc(p: ^game.Piece, i, x: int) -> bool {
	return i >= 0 && i < p.h && x >= 0 && x < game.COLS && p.rows[i] & (1 << uint(x)) != 0
}

// Cells of a piece with its outline; hollow for the mark of where it will land.
draw_piece :: proc(p: ^game.Piece, ox, bottom, cell: f32, hollow: bool) {
	fill, edge := STONE[p.kind][0], STONE[p.kind][1]
	if hollow {edge = DIM}
	for i in 0 ..< p.h {
		for x in 0 ..< game.COLS {
			if !has(p, i, x) {continue}
			l, t := ox + f32(x) * cell, bottom - f32(i + 1) * cell
			if !hollow {rect(l, t, cell, cell, fill)}
			if !has(p, i, x - 1) {line(l, t, l, t + cell, edge)}
			if !has(p, i, x + 1) {line(l + cell, t, l + cell, t + cell, edge)}
			if !has(p, i + 1, x) {line(l, t, l + cell, t, edge)}
			if !has(p, i - 1, x) {line(l, t + cell, l + cell, t + cell, edge)}
		}
	}
}

// The pit looks at whatever is coming.
draw_eye :: proc(x, y: f32) {
	look: [2]f32 = {0, 1.5}
	if state.phase == .Play {
		px := f32(PIT_X) + (f32(state.piece.col) + f32(state.piece.w) / 2) * CELL
		look = {clamp((px - x) / 30, -3, 3), clamp((row_y(state.piece.y) - y) / 60, 0, 2)}
	}
	shut := math.mod(state.time, 4.3) < 0.13 || state.phase == .Over
	if shut {
		line(x - 7, y, x + 7, y, DIM)
		return
	}
	rect(x - 7, y - 4, 14, 8, TEXT, 1, EDGE)
	rect(x - 2 + look.x, y - 2 + look.y, 4, 4, BG)
}

fill_band :: proc(y, h: f32) {rect(-2, y, W + 4, h, BG, 0.92)}

draw_hud :: proc() {
	g := &state
	mid :: f32(W / 2)
	switch g.phase {
	case .Title:
		fill_band(52, 148)
		text(mid, 74, "THE PIT", HILITE, 3, true)
		text(mid, 86, "OF SPLORR!!", DIM, 1, true)
		text(mid, 102, "You are the pit.", HAND, 1, true)
		text(mid, 118, "Things fall in. They cannot turn.", TEXT, 1, true)
		text(mid, 128, "Slide yer rows to make them fit.", TEXT, 1, true)
		text(mid, 138, "Fill a row and it is gone.", TEXT, 1, true)
		if touch_screen() {
			text(mid, 158, "Drag a row: slide it", DIM, 1, true)
			text(mid, 168, "Tap: drop the piece", DIM, 1, true)
			text(mid, 190, "Tap to start", HILITE, 1, true)
		} else {
			text(mid, 156, "Arrows or WASD: pick and slide a row", DIM, 1, true)
			text(mid, 166, "Space: drop   P: pause   M: sound", DIM, 1, true)
			text(mid, 176, "Or drag a row with the mouse", DIM, 1, true)
			text(mid, 192, "Press Space or click to start", HILITE, 1, true)
		}
	case .Over:
		if g.over_t > 0.8 {
			fill_band(80, 92)
			text(mid, 102, "FULL UP", HILITE, 2, true)
			text(mid, 118, "Ye could not manage another thing.", TEXT, 1, true)
			text(mid, 134, fmt.tprintf("Rows %d   Pieces %d", g.cleared, g.pieces - 1), TEXT, 1, true)
			text(mid, 146, fmt.tprintf("Score %d   %s", g.score, "A new best!" if g.new_best else fmt.tprintf("Best %d", g.best)), GREEN if g.new_best else TEXT, 1, true)
			text(mid, 163, "Tap to go again" if touch_screen() else "Press Space or click to go again", HILITE, 1, true)
		}
	case .Play:
		if g.paused {
			fill_band(104, 34)
			text(mid, 126, "PAUSED", HILITE, 2, true)
		}
	}
	text(4, 9, fmt.tprintf("SCORE %d", g.score))
	text(mid, 9, fmt.tprintf("BEST %d", g.best), DIM, 1, true)
	text(160, 9, fmt.tprintf("LEVEL %d", game.level(g) + 1))
	if g.phase == .Play && g.message_t > 0 {text(mid, 245, g.message, TEXT, 1, true)}
}

draw :: proc() {
	g := &state
	clear_screen(BG)
	rect(-2, PIT_Y, W + 4, H, EARTH, 1, EDGE)
	rect(PIT_X - 2 * CELL, PIT_Y, W - 2 * (PIT_X - 2 * CELL), game.ROWS * CELL, 0x120d0a)
	rect(PIT_X, PIT_Y, game.COLS * CELL, game.ROWS * CELL, HOLLOW)
	if g.phase == .Play {
		// The way down, and where it ends.
		p := &g.piece
		land := game.landing(g)
		l := f32(PIT_X + p.col * CELL)
		rect(l, row_y(p.y) + CELL, f32(p.w * CELL), f32((p.y - land) * CELL), 0x231a13)
		for y in 0 ..< game.ROWS {draw_row(y)}
		if g.clearing == 0 {
			if land != p.y {draw_piece(p, PIT_X, row_y(land) + CELL, CELL, true)}
			draw_piece(p, PIT_X, row_y(p.y) + CELL, CELL, false)
		}
		// Next, small, over the middle of its own way down.
		n := &g.next
		middle := f32(n.col) + f32(n.w) / 2
		draw_piece(n, PIT_X + middle * (CELL - 3), 25, 3, false)
	} else {
		for y in 0 ..< game.ROWS {draw_row(y)}
	}
	line(PIT_X, PIT_Y, PIT_X, FLOOR, EDGE)
	line(PIT_X + game.COLS * CELL, PIT_Y, PIT_X + game.COLS * CELL, FLOOR, EDGE)
	line(PIT_X, FLOOR, PIT_X + game.COLS * CELL, FLOOR, EDGE)
	if game.live(g) && game.height(g) > 0 {
		t := row_y(g.row)
		r := f32(PIT_X + game.COLS * CELL)
		for d in ([2]f32{0, 0.7}) {
			line(PIT_X, t + d, r, t + d, HAND)
			line(PIT_X, t + CELL - d, r, t + CELL - d, HAND)
		}
		a := [6]f32{PIT_X - 4, t + 2, PIT_X - 4, t + 10, PIT_X - 10, t + 6}
		b := [6]f32{r + 4, t + 2, r + 4, t + 10, r + 10, t + 6}
		poly(&a[0], 3, HAND, 1, HAND, false)
		poly(&b[0], 3, HAND, 1, HAND, false)
	}
	draw_eye(13, 19)
	draw_eye(W - 13, 19)
	draw_hud()
}
