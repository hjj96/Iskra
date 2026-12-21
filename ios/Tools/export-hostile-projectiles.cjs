#!/usr/bin/env node
'use strict';

// Keep the original v34 projectile geometry at a neutral heading and cut a distinct face for each family.
// The native projectile nodes retain their simulated centers and headings.
const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');
const sharp = require('sharp');

const source = path.resolve(__dirname, '../../iskra');
const assets = process.env.ISKRA_HOSTILE_PROJECTILE_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');
const info = { author: 'xcode', version: 1 };

function renderHostileProjectiles() {
  // Match the authored 24-point canvas and trajectory. Deep facets separate
  // a hot tip from the ground and from a second shell crossing behind it.
  function bolt(ctx, id) {
    // Red leading bevel + dark seam = hostile. Amber hexagons are
    // reserved for salvage. The payload retains the firing unit's hue.
    // The local exhaust always trails the velocity, including frost.
    const inks = {
      shell: ['#ff4a70','#881233'], needle: ['#ff5681','#921439'],
      'core-shell': ['#ff6446','#921c2a'], 'core-fan': ['#ff5178','#9b1533'],
      'lieutenant-shell': ['#ff5b50','#961622'], 'hive-shell': ['#ff4767','#8d1330'],
      'matriarch-shell': ['#ff4386','#841442'], 'reaper-whirl-shell': ['#ff55b5','#84104f'],
      venom: ['#ff5662','#7d1b3d'], frost: ['#ff6384','#8d123e'],
    };
    const [rim,shade] = inks[id];
    const white = '#fff6f1';
    function trace(points,col,w,fill) {
      const curve = new Path2D(points);
      if (fill) { ctx.fillStyle=fill; ctx.fill(curve); }
      if (w) { ctx.strokeStyle=col; ctx.lineWidth=w; ctx.stroke(curve); }
    }
    const panel=(path,ink=rim)=>trace(path,null,0,ink);
    function hull(path) {
      trace(path,'#100919',11,shade);
      trace(path,rim,5);
    }
    ctx.lineJoin='round'; ctx.lineCap='round';
    const penumbra = ctx.createRadialGradient(43,48,10,46,48,43);
    penumbra.addColorStop(0,rim+'79');
    penumbra.addColorStop(0.48,rim+'33');
    penumbra.addColorStop(1,rim+'00');
    ctx.fillStyle = penumbra;
    ctx.fillRect(4,4,88,88);
    // Flat taper baked into the same 24-point sprite so even a full
    // Hive spiral has one draw item per round. Keep the nose opaque.
    const exhaust = ctx.createLinearGradient(3,48,43,48);
    exhaust.addColorStop(0, rim+'00');
    exhaust.addColorStop(1, rim+'e0');
    panel('M4 48L42 37V59Z',exhaust);
    switch(id){
      case 'needle':
        hull('M17 33L70 48L17 63L31 48Z');
        panel('M23 37L70 48L32 48Z');
        panel('M35 42L70 48L35 54L41 48Z',white); break;
      case 'core-shell':
        hull('M25 48L39 30H56L74 48L56 66H39Z');
        panel('M25 48L39 30H56L40 48Z M56 30L74 48L56 66L61 48Z');
        panel('M36 48L49 36L64 48L49 60Z',white);break;
      case 'core-fan':
        hull('M24 33H52L74 48L52 63H24L36 48Z');
        panel('M30 35H52L69 48L42 43Z');
        panel('M40 36L67 48L40 60L47 48Z',white); break;
      case 'lieutenant-shell':
        hull('M25 30H55L73 48L55 66H25Z');
        panel('M25 31H55L73 48H57L49 40H26Z M27 55H50V64H27Z');
        panel('M34 34H41V62H34Z','#ffb868'); panel('M49 35L69 48L49 55Z',white); break;
      case 'hive-shell':
        // Paired swept fins point away from an incandescent sting. Leave a
        // small dark notch between them at the scale of a phone.
        hull('M24 27L57 34L72 48L57 62L24 69L36 48Z');
        panel('M25 28L57 34L70 48L44 43Z','#ff7084');
        panel('M25 68L58 61L70 48L44 55Z','#dc183f');
        panel('M40 37L70 48L40 59L48 48Z','#ffbb86');
        panel('M41 41L68 48L41 54Z',white); break;
      case 'matriarch-shell':
        hull('M25 30H54L74 48L54 66H25L35 48Z');
        panel('M27 31H38L50 48L38 65H27L39 48Z','#d4fa73');
        panel('M45 32H54L71 48L54 64H45L58 48Z',white);break;
      case 'venom':
        hull('M25 48L48 31L62 32L74 48L62 64L48 65Z');
        panel('M31 48L50 36H59L67 48L58 60H50Z','#a0f964');
        panel('M47 48L55 38H59L66 48L57 53Z',white); break;
      case 'frost':
        hull('M24 48L31 27L59 32L74 48L59 64L31 69Z');
        panel('M34 36L58 37L70 48L58 59L34 60L41 48Z','#73cdff');
        panel('M34 36L68 48L35 58L48 48Z',white);break;
      case 'reaper-whirl-shell':
        hull('M24 40L42 30H63L74 56L56 66H35Z');
        panel('M24 40L42 30H63L43 39L33 55Z M35 66L57 56L68 42L74 56L56 66Z');
        panel('M37 53L63 38L54 53L41 58Z',white);break;
      default:
        hull('M24 35L38 29H56L73 48L56 67H38L24 61L30 48Z');
        panel('M25 35L38 29H56L44 42H30Z M56 29L73 48L56 67L61 48Z');
        panel('M34 47L53 37L63 48L53 59L34 50Z',white);break;
    }
  }
  const texels = 4;
  VIEW.dpr = texels;
  RENDER.z = texels;
  RENDER.k = 1;
  const images = {};
  const types = {
    needle: { kind: 'needle', r: GUNNER_SHOT.radius, col: GUNNER_SHOT.color },
    'core-shell': { col: '#ff3d5a' },
    'core-fan': { col: '#ffffff' },
    'lieutenant-shell': { col: '#ffd36b' },
    'hive-shell': { col: '#ffd23f' },
    'matriarch-shell': { col: '#c6ff3d' },
    venom: { col: '#8dff6a' },
    frost: { kind: 'frost', rot: 0 },
    'reaper-scythe': { kind: 'scythe', r: 13, rot: 0 },
    'reaper-whirl-shell': { col: '#ff4fd8' },
    shell: {},
  };
  for (const [type, properties] of Object.entries(types)) {
    const size = type === 'reaper-scythe' ? 36 : 24;
    const center = size / 2;
    G.ebullets.length = 0;
    eBullet(center, center, 0, 1, 0, { r: 6, ...properties });
    const canvas = makeCanvas(size * texels, size * texels);
    const context = canvas.getContext('2d');
    if (type === 'reaper-scythe') drawEnemyBullets(context);
    else bolt(context, type);
    const pixels = context.getImageData(0, 0, canvas.width, canvas.height).data;
    let opaque = 0;
    for (let y = 0; y < canvas.height; y++) for (let x = 0; x < canvas.width; x++) {
      const alpha = pixels[(y * canvas.width + x) * 4 + 3];
      if (alpha >= 230) opaque++;
      if (alpha && Math.min(x, y, canvas.width - 1 - x, canvas.height - 1 - y) < 3) throw new Error(`Clipped ${type}`);
    }
    if (opaque < 250) throw new Error(`Unpainted ${type}`);
    images[`projectile-hostile-${type}`] = canvas.toDataURL('image/png').split(',')[1];
  }
  return images;
}

async function run() {
  const html = fs.readFileSync(path.join(source, 'index.html'), 'utf8');
  const scripts = [...html.matchAll(/<script src="([^\"]+\.js)"><\/script>/g)]
    .map(match => match[1]).filter(script => script !== 'js/main.js');
  const browser = await chromium.launch({ executablePath: process.env.ISKRA_CHROMIUM });
  try {
    const page = await browser.newPage();
    await page.route('**/*', route => route.abort());
    for (const script of scripts) await page.addScriptTag({ path: path.join(source, script) });
    const images = await page.evaluate(renderHostileProjectiles);
    for (const [name, raw] of Object.entries(images)) {
      const directory = path.join(assets, `${name}.imageset`), filename = `${name}.png`;
      fs.mkdirSync(directory, { recursive: true });
      const png = Buffer.from(raw, 'base64');
      const optimized = await sharp(png).png({ compressionLevel: 9, adaptiveFiltering: true }).toBuffer();
      fs.writeFileSync(path.join(directory, filename), optimized.length < png.length ? optimized : png);
      fs.writeFileSync(path.join(directory, 'Contents.json'), `${JSON.stringify({ images: [{ filename, idiom: 'universal' }], info }, null, 2)}\n`);
    }
    console.log(`Exported ${Object.keys(images).length} authored hostile projectile sprites`);
  } finally {
    await browser.close();
  }
}

run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
