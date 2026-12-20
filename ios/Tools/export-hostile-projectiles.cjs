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
    const inks = {
      shell: ['#ff4a7c','#6a163d'], needle: ['#ff88bb','#761445'],
      'core-shell': ['#ff5257','#7a1521'], 'core-fan': ['#ffe6e3','#ad3849'],
      'lieutenant-shell': ['#ffb854','#773213'], 'hive-shell': ['#ffd247','#73450b'],
      'matriarch-shell': ['#c5f747','#415f0a'], 'reaper-whirl-shell': ['#ff6ad3','#671b61'],
      venom: ['#90f769','#1c5420'], frost: ['#9de9ff','#20496d'],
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
      trace(path,'#100e23',9,shade);
      trace(path,rim,4.8);
    }
    ctx.lineJoin='round'; ctx.lineCap='round';
    switch(id){
      case 'needle':
        hull('M17 33L70 48L17 63L31 48Z');
        panel('M28 39L70 48L32 48Z'); panel('M43 45L70 48L43 51Z',white); break;
      case 'core-shell':
        hull('M25 48L39 30H56L74 48L56 66H39Z');
        panel('M25 48L39 30H56L40 48Z M56 30L74 48L56 66L61 48Z');
        panel('M39 48L49 38L59 48L49 58Z',white);break;
      case 'core-fan':
        hull('M24 33H52L74 48L52 63H24L36 48Z');
        panel('M30 35H52L69 48L42 43Z');
        panel('M44 39L63 48L44 57L50 48Z',white); break;
      case 'lieutenant-shell':
        hull('M26 30H55L73 48L55 66H26Z');
        panel('M26 31H55L73 48H57L49 40H26Z M27 55H50V64H27Z');
        trace('M38 31V65',white,5); panel('M56 37L71 48L56 52Z',white); break;
      case 'hive-shell':
        hull('M24 48L35 30H63L74 48L63 66H35Z');
        panel('M24 48L35 30H63L55 40H40L33 48Z M63 66L74 48H65L55 57Z');
        panel('M39 48L44 40H55L60 48L55 56H44Z',white); break;
      case 'matriarch-shell':
        hull('M25 30H54L74 48L54 66H25L35 48Z');
        panel('M27 31H38L50 48L38 65H27L39 48Z');
        panel('M45 32H54L71 48L54 64H45L58 48Z',white);break;
      case 'venom':
        hull('M25 48L48 31L62 32L74 48L62 64L48 65Z');
        panel('M25 48L48 31H61L49 44Z M45 58L70 48L62 64H48Z');
        panel('M47 48L55 38H62L67 48L57 53Z',white); break;
      case 'frost':
        hull('M21 48L35 29H61L75 48L61 67H35Z');
        panel('M21 48L35 29L44 48L35 67Z M75 48L61 29L52 48L61 67Z');
        panel('M47 31L54 46L48 65L42 49Z',white);break;
      case 'reaper-whirl-shell':
        hull('M24 40L42 30H63L74 56L56 66H35Z');
        panel('M24 40L42 30H63L43 39L33 55Z M35 66L57 56L68 42L74 56L56 66Z');
        panel('M37 53L63 38L54 53L41 58Z',white);break;
      default:
        hull('M25 48L32 31H57L74 48L57 65H32Z');
        panel('M25 48L32 31H57L49 41H33Z M57 31L74 48L57 65Z');
        trace('M36 48H58',white,5.4);break;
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
