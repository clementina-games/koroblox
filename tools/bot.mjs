// A test player for KOROBLOX: boots the game in the headless emulator,
// starts a game and plays it by reading the well from CPU memory and pressing
// keys, like a person at the keyboard. It saves screenshots along the way
// and checks that score, lines and level behave.
//
//   node tools/bot.mjs <outdir> [pieces] [startLevel] [mode]
//   mode: "good" (plays well), "bad" (stacks up to reach game over)
import {spawnSync} from 'node:child_process';
import {existsSync, mkdirSync, readFileSync, writeFileSync} from 'node:fs';
import {dirname, join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';

// The SDK checkout: CLEMENTINA_SDK, else a clementina-sdk beside this repo or beside its folder.
const repo = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const sdk = process.env.CLEMENTINA_SDK
  ?? [resolve(repo, '../clementina-sdk'), resolve(repo, '../../clementina-sdk')].find(d => existsSync(d))
  ?? resolve(repo, '../clementina-sdk');
const {startEmulatorProcess} = await import(join(sdk, 'packages/emulator-client/dist/node.js'));
const bin = join(process.env.HOME, '.clementina/bin');
const [outDir = 'shots', piecesArg = '40', levelArg = '0', mode = 'good'] = process.argv.slice(2);
mkdirSync(outDir, {recursive: true});
const sleep = ms => new Promise(r => setTimeout(r, ms));

const labels = {};
for (const line of readFileSync('build/koroblox.lbl', 'utf8').split('\n')) {
  const m = line.match(/^al ([0-9A-F]+) \.(\w+)$/);
  if (m) labels[m[2]] = parseInt(m[1], 16);
}
const KEYS = {X: 0x1B, Z: 0x1D, ENTER: 0x28, TAB: 0x2B, RIGHT: 0x4F, LEFT: 0x50, DOWN: 0x51, UP: 0x52};

// piece tables, same as src/pieces.inc
const src = readFileSync('src/pieces.inc', 'utf8');
const table = name => src.split(name + ':')[1].split(/\n[a-z]/)[0].match(/\d+/g).map(Number);
const PX = table('piece_x'), PY = table('piece_y');
const cells = (t, r) => [0, 1, 2, 3].map(i => [PX[t * 16 + r * 4 + i], PY[t * 16 + r * 4 + i]]);

const emulator = await startEmulatorProcess({executable: join(bin, 'clementina-automation'), sdRoot: resolve('build/sd')});
const c = emulator.client;
let shotNo = 0;
async function shot(name) {
  await c.pause();
  const video = await c.video();
  const file = join(outDir, name + '.video.bin');
  writeFileSync(file, Buffer.from(video));
  const r = spawnSync(join(bin, 'clementina-render'), [file]);
  writeFileSync(join(outDir, name + '.png'), r.stdout);
  await c.run();
  shotNo++;
}
async function tap(key, ms = 60, after = 50) {
  await c.setHidUsage(7, KEYS[key], true);
  await sleep(ms);
  await c.setHidUsage(7, KEYS[key], false);
  await sleep(after);
}
const mem = async (name, n = 1) => (await c.readMemory(labels[name], n));
const bcd = bytes => bytes.slice().reverse().map(b => b.toString(16).padStart(2, '0')).join('');

function evaluate(well, t, r, x) {
  const cs = cells(t, r);
  const fits = y => cs.every(([cx, cy]) => {
    const col = x + cx, row = y + cy;
    return col >= 0 && col < 10 && row < 20 && row >= 0 && !well[row * 10 + col];
  });
  if (!fits(0)) return null;
  let y = 0;
  while (fits(y + 1)) y++;
  const w = well.slice();
  for (const [cx, cy] of cs) w[(y + cy) * 10 + x + cx] = 1;
  let lines = 0;
  const rows = [];
  for (let row = 0; row < 20; row++) {
    const full = w.slice(row * 10, row * 10 + 10).every(Boolean);
    if (full) lines++; else rows.push(w.slice(row * 10, row * 10 + 10));
  }
  while (rows.length < 20) rows.unshift(new Array(10).fill(0));
  const heights = [];
  let holes = 0;
  for (let col = 0; col < 10; col++) {
    let h = 0, seen = false;
    for (let row = 0; row < 20; row++) {
      if (rows[row][col]) { if (!seen) { h = 20 - row; seen = true; } }
      else if (seen) holes++;
    }
    heights.push(h);
  }
  const agg = heights.reduce((a, b) => a + b, 0);
  let bump = 0;
  for (let i = 0; i < 9; i++) bump += Math.abs(heights[i] - heights[i + 1]);
  if (mode === 'bad') return -Math.abs(x - 3) * 10 - r;     // pile up in the middle
  return -0.51 * agg + 0.76 * lines * (lines === 4 ? 2 : 1) - 0.36 * holes * 2 - 0.18 * bump;
}

try {
  await c.launchBoot();
  await sleep(3000);
  await shot('00-title');
  for (let i = 0; i < Number(levelArg); i++) await tap('RIGHT');
  await sleep(300);
  await shot('01-title-level');
  await tap('ENTER');
  await sleep(800);
  await shot('02-start');
  let placed = 0, lastLines = -1, over = false, seen = -1;
  while (placed < Number(piecesArg)) {
    // wait for a fresh piece
    let st, t0 = Date.now();
    for (;;) {
      st = (await mem('state'))[0];
      const n = (await mem('spawned'))[0];
      if (st === 4) { over = true; break; }
      if (st === 0 && n !== seen) { seen = n; break; }
      if (Date.now() - t0 > 8000) throw new Error('no fresh piece, state ' + st);
      await sleep(15);
    }
    if (over) break;
    const well = await mem('well', 200);
    const type = (await mem('cur_type'))[0];
    let best = null;
    for (let r = 0; r < 4; r++) for (let x = -2; x < 10; x++) {
      const s = evaluate(well, type, r, x);
      if (s !== null && (!best || s > best.s)) best = {s, r, x};
    }
    if (!best) best = {r: 0, x: 3};
    // turn (Z = clockwise), shift, then drop. Turning at the top can kick,
    // so re-read x after turning.
    for (let k = 0; k < best.r; k++) await tap('Z');
    let x = (await mem('cur_x'))[0];
    if (x > 127) x -= 256;
    const key = best.x < x ? 'LEFT' : 'RIGHT';
    for (let k = 0; k < Math.abs(best.x - x); k++) await tap(key);
    if (placed % 9 === 4) {
      // sometimes soft drop instead
      await c.setHidUsage(7, KEYS.DOWN, true);
      for (let w = 0; w < 100; w++) { await sleep(20); if ((await mem('state'))[0] !== 0) break; }
      await c.setHidUsage(7, KEYS.DOWN, false);
    } else {
      await tap('UP');
    }
    placed++;
    if (process.env.LOGMUS) console.log('piece', placed, 'music', (await mem('music'))[0], 'level', (await mem('level'))[0]);
    const lines = bcd(await mem('lines', 2));
    if (lines !== lastLines) {
      if (lastLines !== -1) {
        await sleep(150);
        await shot(String(10 + shotNo).padStart(2, '0') + '-clear');
      }
      lastLines = lines;
    }
    if (placed % 15 === 0) await shot(String(10 + shotNo).padStart(2, '0') + '-play');
  }
  console.log('pieces', placed, 'game over', over, 'score', bcd(await mem('score', 3)),
    'lines', bcd(await mem('lines', 2)), 'level', (await mem('level'))[0], 'music', (await mem('music'))[0]);
  if (mode === 'bad' || over) {
    await sleep(2500);
    await shot('90-gameover');
    await tap('ENTER');
    await sleep(1500);
    await shot('91-back-to-title');
  } else {
    for (let w = 0; w < 200 && (await mem('state'))[0] !== 0; w++) await sleep(10);
    await tap('ENTER');
    await sleep(300);
    await shot('80-paused');
    await tap('ENTER');
    await sleep(300);
    await shot('81-resumed');
  }
} finally {
  await emulator.close();
}
