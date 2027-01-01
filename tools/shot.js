// Screenshot harness (not shipped): tools/make_shots.py adds this to a copy of the real page. It sets up a
// scene with the game's QA exports, lets the game play it, and leaves the picture in the page as a PNG.
const scene = new URLSearchParams(location.search).get("scene");
// Seeds whose first piece says a certain thing: "Is this the queue?", "I cannot turn. I have tried.", "Mind my corners."
const SEED = { queue: 5, turn: 1, corners: 4 };
const shoot = () => {
  const E = ex();
  if (!E.qa_start || !fontAdvance.length) return setTimeout(shoot, 20);
  window.requestAnimationFrame = () => 0;
  document.querySelector("footer").style.display = "none";
  fit();
  const wait = (s) => E.qa_advance(s);
  // Rows from the bottom, each given by its gaps; the row in hand; the piece: kind, turns, column.
  const set = (seed, gaps, hand, piece) => {
    if (!E.qa_get(3)) E.qa_start(seed);
    for (let y = 0; y < 17; y++) E.qa_row(y, gaps[y] ? gaps[y].reduce((m, c) => m & ~(1 << c), 4095) : 0);
    E.grab(231 - 12 * hand - 6);
    E.qa_piece(...piece);
  };
  const eat = () => { E.action(); wait(0.5); };
  const fill = (seed, gaps, hand, piece) => {
    for (let y = 0; y < 17; y++) E.qa_row(y, gaps[y].reduce((m, c) => m & ~(1 << c), 4095));
    E.grab(231 - 12 * hand - 6);
    E.qa_piece(...piece);
  };
  const shaft = [[5], [5], [5], [5], [2, 5, 9], [1, 5, 6, 10, 11], [0, 4, 5, 6, 7, 11]];
  const SCENES = {
    title: () => wait(0.01),
    queue: () => { set(SEED.queue, [[1, 2, 8], [3, 9, 10], [5, 6], [2, 3, 11], [7, 8, 9]], 4, [4, 2, 6]); wait(1.9); },
    shaft: () => { set(SEED.turn, [[5], [5], [5], [7], [2, 5, 9], [1, 5, 6, 10, 11], [0, 4, 5, 6, 7, 11]], 3, [2, 1, 5]); wait(2.5); },
    burp: () => { set(1, shaft, 4, [2, 1, 5]); E.action(); wait(0.12); },
    nearly: () => { set(SEED.corners, [[1, 2], [6, 7], [3, 9], [5], [6, 7, 8], [1, 2, 6, 7], [0, 1, 5, 6, 10], [3, 4, 5, 9, 10, 11]], 5, [7, 1, 6]); wait(2.6); },
    cover: () => { set(1, [[5], [5], [5], [5], [5], [5], [2, 5, 9], [1, 5, 6, 10, 11], [0, 4, 5, 6, 7, 11]], 6, [2, 1, 5]); wait(3.1); },
    full: () => {
      // Three, two and four rows at a time, for a score worth losing.
      for (const n of [3, 2, 4, 1, 3, 2, 4, 1, 2]) { set(1, Array(n).fill([5]), 0, [2, 1, 5]); E.grab(0); eat(); }
      for (let i = 0; i < 85; i++) { for (let y = 0; y < 17; y++) E.qa_row(y, 0); E.action(); } // and pieces enough for it
      fill(1, [[1], [4], [9], [2], [7], [5], [10], [3], [8], [0], [6], [2], [9], [4], [0, 1, 7], [3, 4, 8, 9], [0, 1, 2, 6, 10, 11]], 9, [3, 0, 3]);
      E.action(); wait(1.5);
    },
  };
  SCENES[scene]();
  const pre = document.createElement("pre");
  pre.id = "shot";
  pre.textContent = cv.toDataURL("image/png");
  document.body.replaceChildren(pre);
};
shoot();
