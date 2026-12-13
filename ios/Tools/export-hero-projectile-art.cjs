#!/usr/bin/env node
'use strict';

const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');

const source = path.resolve(__dirname, '../../iskra');
const assets = process.env.ISKRA_HERO_PROJECTILE_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');

function renderAtlases() {
  VIEW.scale = 1;
  VIEW.dpr = 2;
  const sheets = {};
  function add(name, frames) {
    const columns = Math.min(8, frames.n);
    const rows = Math.ceil(frames.n / columns);
    const sheet = makeCanvas(columns * frames.pw, rows * frames.ph);
    const context = sheet.getContext('2d');
    frames.cv.forEach((canvas, index) => {
      context.drawImage(canvas, index % columns * frames.pw, Math.floor(index / columns) * frames.ph);
    });
    sheets[name] = {
      png: sheet.toDataURL('image/png').split(',')[1],
      layout: { columns, rows, frames: frames.n,
        width: frames.pw / frames.res, height: frames.ph / frames.res,
        anchorX: frames.ax / frames.pw, anchorY: 1 - frames.ay / frames.ph },
    };
  }

  function saw(stage, relay, color) {
    const name = relay ? 'saw-relay' : `saw-${stage}`;
    add(name, vfxSprites(name, 24, (mesh, frame) => {
      mesh.rx(SAW_FLIGHT_TILT);
      workshopSawRotor(mesh, stage, 10, frame / 24 * TAU, relay);
    }, steelPal(color)));
  }

  for (let stage = 1; stage <= 4; stage++) saw(stage, false, stage === 4 ? '#ffb36b' : '#ff9a3d');
  saw(4, true, EVOS.relaySaw.color);

  // Capture the same mesh cache populated by the authored draw routines.
  const capture = makeCanvas(128, 128).getContext('2d');
  drawOrb3D(capture, { x: 64, y: 64, r: 10, col: EVOS.annihilator.color });
  add('orb', VFX.cache.orb);
  drawShard3D(capture, { x: 64, y: 64, vx: 1, vy: 0 });
  add('shard', VFX.cache.shard);
  drawBomblet3D(capture, { x: 64, y: 64, t: 0 });
  add('bomblet', VFX.cache.bomblet);
  return sheets;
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
    const atlases = await page.evaluate(renderAtlases);
    const info = { author: 'xcode', version: 1 };
    const layouts = {};
    for (const [family, atlas] of Object.entries(atlases)) {
      const name = `hero-projectile-${family}`;
      const directory = path.join(assets, `${name}.imageset`), filename = `${name}.png`;
      fs.mkdirSync(directory, { recursive: true });
      fs.writeFileSync(path.join(directory, filename), Buffer.from(atlas.png, 'base64'));
      const metadata = { images: [{ filename, idiom: 'universal' }], info };
      fs.writeFileSync(path.join(directory, 'Contents.json'), `${JSON.stringify(metadata, null, 2)}\n`);
      layouts[family] = atlas.layout;
    }
    const directory = path.join(assets, 'HeroProjectileAtlases.dataset');
    const filename = 'HeroProjectileAtlases.json';
    fs.mkdirSync(directory, { recursive: true });
    fs.writeFileSync(path.join(directory, filename), `${JSON.stringify(layouts)}\n`);
    const metadata = { data: [{ filename, idiom: 'universal' }], info };
    fs.writeFileSync(path.join(directory, 'Contents.json'), `${JSON.stringify(metadata, null, 2)}\n`);
    console.log(`Exported ${Object.keys(atlases).length} authored projectile sheets`);
  } finally {
    await browser.close();
  }
}

run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
