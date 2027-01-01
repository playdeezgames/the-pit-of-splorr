#+build !js
package game

import "core:fmt"
import "core:testing"

DT :: f32(1.0 / 60)

// An empty pit in play, with rows given as strings from the top down ('#' filled).
scene :: proc(rows: []string, kind, turns, col: int) -> Game {
	g := new_game(7)
	start(&g)
	g.cells = {}
	for r, i in rows {
		for ch, x in r {
			if ch == '#' {g.cells[len(rows) - 1 - i][x] = 1}
		}
	}
	g.piece = make_piece(kind, turns, col)
	g.row = 0
	return g
}

count :: proc(g: ^Game) -> int {
	n := 0
	for r in g.cells {
		for c in r {n += int(c != 0)}
	}
	return n
}

@(test)
pieces_are_well_made :: proc(t: ^testing.T) {
	for kind in 0 ..< KINDS {
		for turns in 0 ..< 4 {
			for col in 0 ..< COLS {
				p := make_piece(kind, turns, col)
				n := 0
				for r in p.rows {
					testing.expect(t, r & ~FULL == 0)
					for x in 0 ..< COLS {n += int(r >> uint(x) & 1)}
				}
				testing.expect(t, n == (3 if kind < 2 else 4))
				testing.expect(t, p.col + p.w <= COLS && p.y + p.h == ROWS)
			}
		}
	}
}

@(test)
rows_slide_and_wrap :: proc(t: ^testing.T) {
	g := scene({"#..........."}, 3, 0, 5)
	testing.expect(t, slide(&g, -1))
	testing.expect(t, mask(&g, 0) == 1 << (COLS - 1))
	testing.expect(t, slide(&g, 1))
	testing.expect(t, mask(&g, 0) == 1)
	for _ in 0 ..< COLS {slide(&g, 1)}
	testing.expect(t, mask(&g, 0) == 1)
	// Only rows with something in them can be picked.
	pick_row(&g, 9)
	testing.expect(t, g.row == 0)
}

@(test)
a_piece_blocks_the_row_it_is_in :: proc(t: ^testing.T) {
	g := scene({"#####..#####"}, 3, 0, 5)
	g.piece.y = 0
	testing.expect(t, !slide(&g, 1) && !slide(&g, -1))
	testing.expect(t, mask(&g, 0) == 0b111110011111)
}

@(test)
a_shaft_swallows_a_piece :: proc(t: ^testing.T) {
	// The three-long bar, upright, through gaps that have to be lined up first.
	g := scene({"#####.######", "####.#######", "######.#####"}, 0, 1, 5)
	pick_row(&g, 0)
	slide(&g, -1)
	pick_row(&g, 1)
	slide(&g, 1)
	action(&g)
	testing.expect(t, g.cleared == 3 && g.score == POINTS[3])
	for _ in 0 ..< 60 {update(&g, DT)}
	testing.expect(t, height(&g) == 0 && g.clearing == 0 && g.phase == .Play)
}

@(test)
resting_piece_falls_again_when_the_row_moves :: proc(t: ^testing.T) {
	g := scene({"####.#######"}, 0, 1, 5)
	g.piece.y = 1
	update(&g, 0.3)
	testing.expect(t, g.rest_t > 0)
	slide(&g, 1)
	for _ in 0 ..< 60 {update(&g, DT)}
	testing.expect(t, g.piece.y == 0 || g.cleared == 1)
}

@(test)
collapse_keeps_the_rest :: proc(t: ^testing.T) {
	g := scene({"#.#.#.......", "##########..", "..####......"}, 3, 0, 10)
	pick_row(&g, 2)
	before := count(&g)
	action(&g)
	testing.expect(t, g.cleared == 1)
	for _ in 0 ..< 30 {update(&g, DT)}
	testing.expect(t, count(&g) == before + 4 - COLS)
	testing.expect(t, g.row <= height(&g) - 1)
}

@(test)
a_full_pit_ends_it :: proc(t: ^testing.T) {
	g := new_game(3)
	start(&g)
	for _ in 0 ..< 400 {
		if g.phase != .Play {break}
		action(&g)
		for _ in 0 ..< 30 {update(&g, DT)}
	}
	testing.expect(t, g.phase == .Over)
	fmt.printfln("never sliding: score %d, %d pieces", g.score, g.pieces)
}

// --- A player ---------------------------------------------------------------------------------------

Plan :: struct {
	shift: [ROWS]int, // columns each row still has to travel
}

runs :: proc(m: u16) -> int {
	n := 0
	for x in 0 ..< COLS {n += int(m >> uint(x) & 1 == 0 && m >> uint((x + 1) % COLS) & 1 != 0)}
	return n
}

// Looks for the depth and the slides that do the most good for the fewest keys.
plan_for :: proc(g: ^Game, reach: int) -> (best: Plan) {
	top := height(g)
	best_value: f32 = -1e9
	for r in 0 ..= min(top, ROWS - g.piece.h) {
		plan: Plan
		cost, lines, bad := 0, 0, 0
		ok := true
		last := g.row
		for y := top - 1; y >= r; y -= 1 {
			need, stay: u16
			for i in 0 ..< g.piece.h {
				if r + i <= y {need |= g.piece.rows[i]}
				if r + i == y {stay = g.piece.rows[i]}
			}
			m := mask(g, y)
			pick, pick_cost := 99, f64(1e6)
			for s in -COLS / 2 ..= COLS / 2 {
				turned_m := m
				for _ in 0 ..< abs(s) {turned_m = turned(turned_m, 1 if s > 0 else -1)}
				if turned_m & need != 0 {continue}
				c := f64(abs(s)) + 3 * f64(runs(turned_m | stay) - runs(m))
				if c < pick_cost {pick, pick_cost = s, c}
			}
			if pick == 99 {ok = false; break}
			plan.shift[y] = pick
			if pick != 0 {
				cost += abs(pick) + abs(last - y)
				last = y
			}
		}
		if !ok || cost > reach {continue}
		try := g^
		for s, y in plan.shift {
			try.row = y
			for _ in 0 ..< abs(s) {slide(&try, 1 if s > 0 else -1)}
		}
		if !fits(&try, &try.piece, try.piece.y) {continue}
		y := landing(&try)
		for i in 0 ..< try.piece.h {
			m := mask(&try, y + i) | try.piece.rows[i]
			if m == FULL {lines += 1} else {bad += runs(m) - runs(mask(&try, y + i))}
		}
		high := max(height(g), y + try.piece.h) - lines
		value := f32(lines * 6) - f32(high) * 1.2 - f32(bad) * 1.5 - f32(cost) * 0.08
		if value > best_value {best, best_value = plan, value}
	}
	return
}

// Plays with `rate` key presses a second, after `think` seconds looking at each piece.
play :: proc(seed: u32, rate, think: f32, limit: f32) -> Game {
	g := new_game(seed)
	start(&g)
	seen := 0
	plan: Plan
	wait: f32
	for g.phase == .Play && g.time < limit {
		update(&g, DT)
		wait -= DT
		if !live(&g) || wait > 0 {continue}
		if g.pieces != seen {
			seen = g.pieces
			wait = think
			// What can be done before the piece arrives.
			room := f32(g.piece.y - height(&g)) * fall_time(level(&g)) + LOCK_TIME - think
			plan = plan_for(&g, int(room * rate))
			continue
		}
		wait = 1 / rate
		near := -1
		for s, y in plan.shift {
			if s != 0 && (near < 0 || abs(y - g.row) < abs(near - g.row)) {near = y}
		}
		if near < 0 {
			action(&g)
		} else if near != g.row {
			pick_row(&g, g.row + (1 if near > g.row else -1))
		} else {
			s := 1 if plan.shift[near] > 0 else -1
			if slide(&g, s) {plan.shift[near] -= s} else {plan.shift[near] = 0}
		}
	}
	return g
}

@(test)
players_of_different_speeds :: proc(t: ^testing.T) {
	scores: [4]int
	for p, i in ([4][2]f32{{3, 1}, {5, 0.7}, {8, 0.4}, {14, 0.25}}) {
		score, rows, secs, over, n := 0, 0, f32(0), 0, 24
		for seed in 1 ..= n {
			g := play(u32(seed * 7919), p.x, p.y, 1200)
			score += g.score
			rows += g.cleared
			secs += g.time
			over += int(g.phase == .Over)
		}
		scores[i] = score / n
		fmt.printfln("%v keys/s, %v s to think: score %d, rows %d, level %d, %.0f s, %d of %d ended", p.x, p.y, score / n, rows / n, rows / n / ROWS_PER_LEVEL, secs / f32(n), over, n)
	}
	testing.expect(t, scores[0] < scores[3])
}
