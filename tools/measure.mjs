// Measures CPU cycles of game work per frame (from WaitTick's return to the
// next frame_wait), while a script presses keys. Prints max and average.
import {existsSync, readFileSync} from 'node:fs';
import {dirname, join, resolve} from 'node:path';
import {fileURLToPath} from 'node:url';
// The SDK checkout: CLEMENTINA_SDK, else a clementina-sdk beside this repo or beside its folder.
const repo = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const sdk = process.env.CLEMENTINA_SDK
  ?? [resolve(repo, '../clementina-sdk'), resolve(repo, '../../clementina-sdk')].find(d => existsSync(d))
  ?? resolve(repo, '../clementina-sdk');
const {startEmulatorProcess} = await import(join(sdk, 'packages/emulator-client/dist/node.js'));
const labels = {};
for (const line of readFileSync('build/koroblox.lbl', 'utf8').split('\n')) {
  const m = line.match(/^al ([0-9A-F]+) \.(\w+)$/); if (m) labels[m[2]] = parseInt(m[1], 16);
}
const sleep = ms => new Promise(r => setTimeout(r, ms));
const e = await startEmulatorProcess({executable: join(process.env.HOME, '.clementina/bin/clementina-automation'), sdRoot: resolve('build/sd')});
const c = e.client;
const K = {ENTER: 0x28, UP: 0x52, LEFT: 0x50, RIGHT: 0x4F, Z: 0x1D};
try {
  await c.launchBoot();
  await sleep(3000);
  await c.setHidUsage(7, K.ENTER, true); await sleep(100); await c.setHidUsage(7, K.ENTER, false);
  await sleep(1000);
  await c.addBreakpoint(labels.fw_after);
  await c.addBreakpoint(labels.frame_wait);
  let start = null, max = 0, sum = 0, n = 0, maxAt = -1;
  const keys = ['UP', 'LEFT', 'Z', 'RIGHT', 'UP'];
  for (let i = 0; i < 1500; i++) {
    if (i % 40 === 0) await c.setHidUsage(7, K[keys[(i / 40) % keys.length | 0]], true);
    if (i % 40 === 6) await c.setHidUsage(7, K[keys[(i / 40) % keys.length | 0]], false);
    if (i === 0) await c.run(); else await c.resume();
    let st;
    do { st = await c.state(); } while (st.running);
    const cyc = Number(st.cycles);
    if (st.pc === labels.fw_after) start = cyc;
    else if (start !== null) { const d = cyc - start; sum += d; n++; if (d > max) { max = d; maxAt = i; } start = null; }
    if ((await c.readMemory(labels.state, 1))[0] === 4) break;
  }
  console.log('frames', n, 'avg cycles', Math.round(sum / n), 'max', max, 'at', maxAt, '(budget at 1.2 MHz: 20000 per 60 Hz tick)');
} finally { await e.close(); }
