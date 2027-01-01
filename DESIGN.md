# Design

Started January 1, 2027, from "Tetris" on the user's Fifty Games list. That name is a trademark: never use it
for this game, on any page.

## The user's decisions (January 1, 2027)

- You are the pit, not the pieces.
- The player moves one row at a time; rows wrap around the sides.
- Real time.
- The name: The Pit of SPLORR!!
- How it plays, after trying it: "keep it. is is as frustrating as anything!" The frustration is part of the game: do not soften or retune it unasked.

## The agent's provisional choices

- 12 columns by 17 rows. Nine pieces: two of three cells, seven of four, each dealt once before any repeats.
- A piece arrives in a random column and turn, and keeps both. The next one waits above its own column.
- A game starts with five rows of rubble, two gaps in each, so there is something to slide at once.
- A piece resting for half a second stays. Slide the row from under it and it falls again.
- A row cannot be slid through a piece that is part way into it.
- 1, 3, 6 or 10 points for one to four rows with one piece. A level every eight rows; each is 14% faster.
- The pit's eyes, its remarks, and the pieces' remarks.

## Balance (the bot in `game_test.odin`, 24 games each)

| Keys a second | Seconds to think | Score | Rows | Length |
|---|---|---|---|---|
| 3 | 1.0 | 33 | 31 | 5:22 |
| 5 | 0.7 | 65 | 60 | 6:42 |
| 8 | 0.4 | 106 | 97 | 6:33 |
| 14 | 0.25 | 165 | 150 | 6:46 |

Never sliding at all fills the pit in 17 pieces.
