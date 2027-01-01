// Rules and state for The Pit of SPLORR!!. No browser imports: tested natively.
// The player is the pit. Pieces fall on their own in a fixed column and turn; the player slides the pit's
// rows, which wrap around. Row 0 is the bottom; bit c of a row mask is column c.
package game

COLS :: 12
ROWS :: 17
FULL :: u16(1 << COLS - 1)

START_ROWS :: 5 // rubble already in the pit
LOCK_TIME :: 0.5 // seconds a piece rests before it stays
CLEAR_TIME :: 0.35
REPEAT_DELAY :: 0.2
REPEAT_EVERY :: 0.055
ROWS_PER_LEVEL :: 8
POINTS := [5]int{0, 1, 3, 6, 10} // by rows cleared with one piece

KINDS :: 9

Phase :: enum u8 {
	Title,
	Play,
	Over,
}

// Order matches SOUNDS in web/index.html.
Sound :: enum u8 {
	Slide,
	Blocked,
	Land,
	Clear,
	Big_Clear,
	Level,
	Over,
}

Dir :: enum u8 {
	Left,
	Right,
	Up,
	Down,
}

Piece :: struct {
	rows: [4]u16, // from the bottom, already in their columns
	kind: int,
	col:  int, // leftmost column
	w, h: int,
	y:    int, // the pit row its bottom is in
}

Game :: struct {
	phase:       Phase,
	paused:      bool,
	cells:       [ROWS][COLS]u8, // 0 empty, else kind + 1
	piece, next: Piece,
	bag:         [KINDS]int,
	bag_left:    int,
	fall_t:      f32,
	rest_t:      f32,
	row:         int, // the row in hand
	held:        [Dir]bool,
	held_t:      [Dir]f32, // until it repeats
	slip:        [ROWS]f32, // drawing only: columns a row has yet to travel
	clearing:    u32, // rows on their way out, one bit each
	clear_t:     f32,
	cleared:     int,
	pieces:      int,
	score, best: int,
	new_best:    bool,
	over_t:      f32,
	time:        f32,
	message:     string,
	message_t:   f32,
	sounds:      [8]Sound,
	sound_count: int,
	rng:         u32,
}

// Said by the pieces on the way down.
QUIPS := [?]string {
	"Is this the queue?",
	"Going down.",
	"I was told there would be room.",
	"I cannot turn. I have tried.",
	"Nobody asked me which way up.",
	"Is it deep?",
	"I am not with the others.",
	"Mind my corners.",
	"I only came to look.",
	"Left a bit. No, yer other left.",
	"I have a reservation.",
	"Does anybody ever leave?",
}

CLEARED := [5]string {
	"",
	"One row gone. Ye feel lighter.",
	"Two rows. That was a meal.",
	"Three rows at once. Excuse ye.",
	"Four rows! The abyss burps.",
}

// Cells of each piece before turning: two of three cells, seven of four.
SHAPES := [KINDS][4][2]int {
	{{0, 0}, {1, 0}, {2, 0}, {-1, -1}},
	{{0, 0}, {1, 0}, {0, 1}, {-1, -1}},
	{{0, 0}, {1, 0}, {2, 0}, {3, 0}},
	{{0, 0}, {1, 0}, {0, 1}, {1, 1}},
	{{0, 0}, {1, 0}, {2, 0}, {1, 1}},
	{{0, 0}, {1, 0}, {1, 1}, {2, 1}},
	{{1, 0}, {2, 0}, {0, 1}, {1, 1}},
	{{0, 0}, {1, 0}, {2, 0}, {0, 1}},
	{{0, 0}, {1, 0}, {2, 0}, {2, 1}},
}

new_game :: proc(seed: u32, best := 0) -> Game {
	g: Game
	g.rng = seed if seed != 0 else 1
	g.best = best
	return g
}

start :: proc(g: ^Game) {
	held := g.held
	g^ = new_game(g.rng, g.best)
	g.held = held
	for &t in g.held_t {t = REPEAT_DELAY}
	g.phase = .Play
	for y in 0 ..< START_ROWS {
		// Two gaps, of two or three columns each, never touching.
		for &c in g.cells[y] {c = u8(1 + random(g, KINDS))}
		at := random(g, COLS)
		first := 2 + random(g, 2)
		for i in 0 ..< first {g.cells[y][(at + i) % COLS] = 0}
		at += first + 1 + random(g, 4)
		for i in 0 ..< 2 {g.cells[y][(at + i) % COLS] = 0}
	}
	g.row = START_ROWS - 1
	g.next = deal(g)
	spawn(g)
}

random :: proc(g: ^Game, n: int) -> int {
	g.rng ~= g.rng << 13
	g.rng ~= g.rng >> 17
	g.rng ~= g.rng << 5
	return int((g.rng >> 8) % u32(n))
}

make_piece :: proc(kind, turns, col: int) -> Piece {
	cells := SHAPES[kind]
	n := 3 if cells[3].x < 0 else 4
	for _ in 0 ..< turns {
		for &c in cells[:n] {c = {c.y, -c.x}}
	}
	lo, hi := cells[0], cells[0]
	for c in cells[:n] {
		lo = {min(lo.x, c.x), min(lo.y, c.y)}
		hi = {max(hi.x, c.x), max(hi.y, c.y)}
	}
	p := Piece{kind = kind, w = hi.x - lo.x + 1, h = hi.y - lo.y + 1}
	p.col = clamp(col, 0, COLS - p.w)
	for c in cells[:n] {p.rows[c.y - lo.y] |= 1 << uint(p.col + c.x - lo.x)}
	p.y = ROWS - p.h
	return p
}

// Every kind comes once before any comes again.
deal :: proc(g: ^Game) -> Piece {
	if g.bag_left == 0 {
		for &k, i in g.bag {k = i}
		g.bag_left = KINDS
	}
	i := random(g, g.bag_left)
	g.bag_left -= 1
	kind := g.bag[i]
	g.bag[i] = g.bag[g.bag_left]
	return make_piece(kind, random(g, 4), random(g, COLS))
}

mask :: proc(g: ^Game, y: int) -> u16 {
	m: u16
	for c, x in g.cells[y] {
		if c != 0 {m |= 1 << uint(x)}
	}
	return m
}

// The row moved one column: dir -1 left, 1 right.
turned :: proc(m: u16, dir: int) -> u16 {
	if dir > 0 {return (m << 1 | m >> (COLS - 1)) & FULL}
	return (m >> 1 | m << (COLS - 1)) & FULL
}

fits :: proc(g: ^Game, p: ^Piece, y: int) -> bool {
	if y < 0 {return false}
	for i in 0 ..< p.h {
		if y + i < ROWS && mask(g, y + i) & p.rows[i] != 0 {return false}
	}
	return true
}

// Where the piece would come to rest if nothing slid.
landing :: proc(g: ^Game) -> int {
	y := g.piece.y
	for fits(g, &g.piece, y - 1) {y -= 1}
	return y
}

// Rows with anything in them, counted from the bottom.
height :: proc(g: ^Game) -> int {
	for y := ROWS - 1; y >= 0; y -= 1 {
		if mask(g, y) != 0 {return y + 1}
	}
	return 0
}

level :: proc(g: ^Game) -> int {return g.cleared / ROWS_PER_LEVEL}

// Seconds a piece takes to fall one row.
fall_time :: proc(lvl: int) -> f32 {
	t: f32 = 0.6
	for _ in 0 ..< lvl {t *= 0.86}
	return max(t, 0.05)
}

play_sound :: proc(g: ^Game, s: Sound) {
	if g.sound_count < len(g.sounds) {
		g.sounds[g.sound_count] = s
		g.sound_count += 1
	}
}

take_sounds :: proc(g: ^Game) -> []Sound {
	n := g.sound_count
	g.sound_count = 0
	return g.sounds[:n]
}

say :: proc(g: ^Game, s: string) {g.message, g.message_t = s, 3}

spawn :: proc(g: ^Game) {
	g.piece = g.next
	g.next = deal(g)
	g.fall_t, g.rest_t = 0, 0
	g.pieces += 1
	if !fits(g, &g.piece, g.piece.y) {
		g.phase = .Over
		g.over_t = 0
		g.new_best = g.score > g.best
		g.best = max(g.best, g.score)
		play_sound(g, .Over)
		return
	}
	if g.pieces % 4 == 1 && g.message_t <= 0 {say(g, QUIPS[random(g, len(QUIPS))])}
}

// Ready for input: in play, and no rows on their way out.
live :: proc(g: ^Game) -> bool {return g.phase == .Play && !g.paused && g.clearing == 0}

pick_row :: proc(g: ^Game, row: int) {
	g.row = clamp(row, 0, max(height(g) - 1, 0))
}

// Slides the row in hand one column. A piece part way into the row can be in the way.
slide :: proc(g: ^Game, dir: int) -> bool {
	if !live(g) {return false}
	y := g.row
	m := mask(g, y)
	if m == 0 {return false}
	i := y - g.piece.y
	if i >= 0 && i < g.piece.h && turned(m, dir) & g.piece.rows[i] != 0 {
		play_sound(g, .Blocked)
		return false
	}
	was := g.cells[y]
	for c, x in was {g.cells[y][(x + dir + COLS) % COLS] = c}
	g.slip[y] = clamp(g.slip[y] - f32(dir), -1.5, 1.5)
	play_sound(g, .Slide)
	return true
}

lock :: proc(g: ^Game) {
	p := &g.piece
	for i in 0 ..< p.h {
		for x in 0 ..< COLS {
			if p.rows[i] & (1 << uint(x)) != 0 {g.cells[p.y + i][x] = u8(p.kind + 1)}
		}
		if mask(g, p.y + i) == FULL {g.clearing |= 1 << uint(p.y + i)}
	}
	play_sound(g, .Land)
	if g.clearing == 0 {
		spawn(g)
		return
	}
	n := 0
	for y in 0 ..< ROWS {n += int(g.clearing >> uint(y) & 1)}
	g.clear_t = 0
	was := level(g)
	g.cleared += n
	g.score += POINTS[n]
	say(g, CLEARED[n])
	play_sound(g, .Big_Clear if n > 1 else .Clear)
	if level(g) > was {play_sound(g, .Level)}
}

collapse :: proc(g: ^Game) {
	to := 0
	for y in 0 ..< ROWS {
		if g.clearing >> uint(y) & 1 != 0 {continue}
		g.cells[to], g.slip[to] = g.cells[y], g.slip[y]
		to += 1
	}
	for y in to ..< ROWS {g.cells[y], g.slip[y] = {}, 0}
	// The row in hand keeps hold of what it had, as far as it can.
	below := 0
	for y in 0 ..< g.row {below += int(g.clearing >> uint(y) & 1)}
	g.clearing = 0
	pick_row(g, g.row - below)
	spawn(g)
}

// The one button: start, drop the piece, or go again.
action :: proc(g: ^Game) {
	switch g.phase {
	case .Title:
		start(g)
	case .Over:
		if g.over_t > 0.8 {start(g)}
	case .Play:
		if g.paused {
			g.paused = false
		} else if live(g) {
			g.piece.y = landing(g)
			lock(g)
		}
	}
}

toggle_pause :: proc(g: ^Game) {
	if g.phase == .Play {g.paused = !g.paused}
}

move :: proc(g: ^Game, d: Dir) {
	switch d {
	case .Left:
		slide(g, -1)
	case .Right:
		slide(g, 1)
	case .Up:
		pick_row(g, g.row + 1)
	case .Down:
		pick_row(g, g.row - 1)
	}
}

hold :: proc(g: ^Game, d: Dir, down: bool) {
	if down && !g.held[d] {
		g.held_t[d] = REPEAT_DELAY
		if live(g) {move(g, d)}
	}
	g.held[d] = down
}

update :: proc(g: ^Game, dt: f32) {
	if g.paused {return}
	g.time += dt
	g.message_t = max(0, g.message_t - dt)
	for &s in g.slip {s -= clamp(s, -18 * dt, 18 * dt)}
	if g.phase == .Over {g.over_t += dt}
	if g.phase != .Play {return}
	if g.clearing != 0 {
		g.clear_t += dt
		if g.clear_t >= CLEAR_TIME {collapse(g)}
		return
	}
	for d in Dir {
		if !g.held[d] {continue}
		g.held_t[d] -= dt
		for g.held_t[d] <= 0 {
			g.held_t[d] += REPEAT_EVERY
			move(g, d)
		}
	}
	if !fits(g, &g.piece, g.piece.y - 1) {
		// Resting. Slide the row out from under it and it falls again.
		g.fall_t = 0
		g.rest_t += dt
		if g.rest_t >= LOCK_TIME {lock(g)}
		return
	}
	g.rest_t = 0
	g.fall_t += dt
	if g.fall_t >= fall_time(level(g)) {
		g.fall_t = 0
		g.piece.y -= 1
	}
}
