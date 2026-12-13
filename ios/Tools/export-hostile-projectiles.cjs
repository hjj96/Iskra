#!/usr/bin/env node
'use strict';

// Capture the original v34 projectile renderer at an upright, neutral heading.
// The native projectile nodes retain their simulated centers and headings.
const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');
const sharp = require('sharp');

const source = path.resolve(__dirname, '../../iskra');
const assets = process.env.ISKRA_HOSTILE_PROJECTILE_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');
const info = { author: 'xcode', version: 1 };

function renderHostileProjectiles() {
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
    drawEnemyBullets(context);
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
