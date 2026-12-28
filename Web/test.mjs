// What the shared browser test (BBCGameKit/Web/test.mjs) needs to know about this game.
export default {
  // How far the ship must move across the fortress, which is 48 wide.
  stepRight: 8, mouseRight: 8, stickRight: 8,
  // One of the Mac's --snapshot scenes, so that nothing is about to hit the ship while something else is being tested.
  steady: 'webGame.game.test_set(1, 0)',
  mouseSteady: true,       // before each of the mouse's moves too
  // Everything worth shooting is on the deck, so the ship has to dive for it.
  async play({ js, key, state, check, sleep }) {
    await js('webGame.game.test_set(1, 1)');
    const before = await js('webGame.game.test_state(8)');
    await key('ArrowDown', 'ArrowDown', true); await sleep(500); await key('ArrowDown', 'ArrowDown', false);
    check('down arrow dives', (await js('webGame.game.test_state(8)')) < before);
    await js('webGame.game.test_set(1, 4)');
    const s0 = (await state()).score;
    await key('Space', ' ', true); await sleep(2500); await key('Space', ' ', false);
    const s = await state();
    check('firing scores points', s.score > s0, s0 + ' to ' + JSON.stringify(s));
  },
  // F11 ends a game, and asks for a name if the score is good enough.
  goodScore: 'webGame.game.test_set(0, 30000); webGame.game.game_key(103, 1, 0); webGame.step(1 / 60); webGame.game.game_key(103, 0, 0)',
  // Every frame of the forty minutes: up and down as well, and each of the scenes in turn, including space and both bosses.
  keepGoing: `if (g.test_state(4) === 1) {
    if (i % 2400 === 1200) g.test_set(1, i / 2400 % 6 | 0);
    if (i % 200 === 40) { g.game_key(126, 0, 0); g.game_key(125, 1, 0); }
    if (i % 200 === 140) { g.game_key(125, 0, 0); g.game_key(126, 1, 0); }
  }
  if (i % 9000 === 8999) press(101);`,
};
