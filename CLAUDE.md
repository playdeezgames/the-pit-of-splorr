# CLAUDE.md

Guidance for Claude Code when working in this repository.

## Project

**The Pit of SPLORR!!** is a browser game: a falling-block puzzle in which the player is the pit and slides its
rows. Odin compiled to `js_wasm32`, drawn on a 2D canvas. Started January 1, 2027. `DESIGN.md` separates the
user's decisions from the agent's provisional choices; record any new rule there with the date. Never call it by
the trademarked name of the game it turns inside out.

## Layout

- `game/`: all rules and state. No JS. `game_test.odin` is `#+build !js` and includes a bot that plays whole
  games at four speeds.
- `src/web/main.odin` (`#+build js`): drawing and input routing; imports `pit:game` via `-collection:pit=.`.
- `web/index.html`: canvas shim, m5x7 text, Web Audio sounds in `SOUNDS` (ordered like `game.Sound`), keys,
  dragging, gamepad, footer back links, and a "Send feedback" link hidden while `LL_KEY` is empty (creating a
  LootLocker game is the user's call).
- `web/lootlocker.js`: the shared kit, copied unchanged from the vault.
- `tools/make_shots.py`: cover and screenshots from the real build in `build/web`, scenes set up by `tools/shot.js`.
- `ITCH_DESCRIPTION.md`, `assets/`, `devlog/20270224/`, `tools/ship.sh`: the itch.io release (see below).

## Build and run

```bash
tools/test.sh
tools/build.sh      # --size for shipping
python3 -m http.server -d build/web 8347
```

For scripts and pictures: `qa_start(seed)`, `qa_row(y, mask)`, `qa_piece(kind, turns, col)`, `qa_get(0..5)` and
`qa_advance(secs)`, all on `memory.exports`. The screenshots, the cover and the trailer
(`videos-of-splorr/trailers/the-pit-of-splorr`) depend on them.

## Rules (from the vault's `Home.md`, `/home/yermom/git/bok-of-splorr/splorr`)

- Never `git push` or ship unless the user says so ("push" is `git push`; "ship" is itch.io).
- GitHub Pages: the repo is public (https://github.com/playdeezgames/the-pit-of-splorr) and Pages serves `main`
  `/docs` at https://playdeezgames.github.io/the-pit-of-splorr/ (since January 1, 2027). To update it, run
  `tools/pages.sh`, commit `docs/`, and push only when the user says push.
- itch.io: a draft page since January 1, 2027 (https://thegrumpygamedev.itch.io/the-pit-of-splorr); first release booked for February 24, 2027 (Coxswain 123); materials approved by the user January 1, 2027 ("Approve all"). Ship only on
  the user's "ship".
