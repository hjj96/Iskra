#!/usr/bin/env node
'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { chromium } = require('playwright');

const web = path.resolve(__dirname, '../../iskra');
const assets = process.env.ISKRA_PHASE_FX_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');

function renderBlink() {
  const width = 224, height = 180, ground = 96;
  const density = 1.5, columns = 6, rows = 6, frames = 32;
  const normal = makeCanvas(width * columns * density, height * rows * density);
  const additive = makeCanvas(normal.width, normal.height);
  const light = makeCanvas(width * density, height * density);
  const raster = (surface, slot) => {
    const ctx = surface.getContext('2d');
    const x = (slot % columns) * width, y = Math.floor(slot / columns) * height;
    ctx.save();
    ctx.scale(density, density);
    ctx.beginPath(); ctx.rect(x, y, width, height); ctx.clip();
    ctx.translate(x + width / 2, y + ground);
    ctx.scale(1, RENDER.k);
    return ctx;
  };

  // Canvas switches blend modes midway through drawGlow. Preserve the two
  // passes separately so SpriteKit can blend them against the live arena.
  function drawPass(ctx, pass) {
    let mode = 'source-over';
    const painter = new Proxy(ctx, {
      get(target, key) {
        if (key === 'globalCompositeOperation') return mode;
        const member = target[key];
        if (typeof member !== 'function') return member;
        if (key === 'drawImage' || key === 'fill' || key === 'stroke' || key === 'fillRect') {
          return (...args) => { if (mode === pass) member.apply(target, args); };
        }
        return member.bind(target);
      },
      set(target, key, value) {
        if (key === 'globalCompositeOperation') mode = value;
        target[key] = value;
        return true;
      },
    });
    FX.drawGlow(painter, 1);
    ctx.restore();
  }

  const tileWidth = width * density, tileHeight = height * density;
  canvas = makeCanvas(tileWidth, tileHeight);
  const bloomSource = canvas.getContext('2d', { alpha: false });
  buildBloom();
  function drawLocalBloom(frame) {
    const tileX = frame % columns * tileWidth, tileY = Math.floor(frame / columns) * tileHeight;
    bloomSource.globalCompositeOperation = 'source-over';
    bloomSource.fillStyle = '#000000';
    bloomSource.fillRect(0, 0, tileWidth, tileHeight);
    bloomSource.drawImage(normal, tileX, tileY, tileWidth, tileHeight, 0, 0, tileWidth, tileHeight);
    bloomSource.globalCompositeOperation = 'lighter';
    bloomSource.drawImage(additive, tileX, tileY, tileWidth, tileHeight, 0, 0, tileWidth, tileHeight);
    applyBloom(bloomSource);
    const halo = RENDER.bloom.mix;
    const glow = halo.getContext('2d');
    const pixels = glow.getImageData(0, 0, halo.width, halo.height);
    for (let offset = 0; offset < pixels.data.length; offset += 4) {
      if (!(pixels.data[offset] || pixels.data[offset + 1] || pixels.data[offset + 2])) pixels.data[offset + 3] = 0;
    }
    glow.putImageData(pixels, 0, 0);
    const layer = additive.getContext('2d');
    layer.save();
    layer.globalCompositeOperation = 'lighter';
    layer.drawImage(halo, tileX, tileY, tileWidth, tileHeight);
    layer.restore();
  }

  P = { view: 'front' };
  VIEW.scale = 1;
  VIEW.dpr = density;
  RENDER.k = 0.74;
  FX.clear();
  const saveRandom = Math.random;
  seedGameRandom(0xB38BFF);
  Math.random = gameRandom;
  try {
    FX.explosion(0, 0, 50, '#b38bff');
    const floor = raster(light, 0);
    FX.drawLights(floor);
    floor.restore();
    FX.update(1 / 60);
    for (let frame = 0; frame < frames; frame++) {
      drawPass(raster(normal, frame), 'source-over');
      drawPass(raster(additive, frame), 'lighter');
      drawLocalBloom(frame);
      FX.update(1 / 60);
      FX.update(1 / 60);
    }
  } finally {
    Math.random = saveRandom;
  }
  return Object.fromEntries(Object.entries({ normal, additive, light }).map(([name, canvas]) =>
    [name, canvas.toDataURL('image/png').split(',')[1]]));
}

async function run() {
  const html = fs.readFileSync(path.join(web, 'index.html'), 'utf8');
  const scripts = [...html.matchAll(/<script src="([^\"]+\.js)"><\/script>/g)]
    .map(match => match[1]).filter(script => script !== 'js/main.js');
  const browser = await chromium.launch({ executablePath: process.env.ISKRA_CHROMIUM,
    args: ['--disable-background-networking'] });
  let exported;
  try {
    const tab = await browser.newPage();
    await tab.route('**/*', route => route.abort());
    for (const script of scripts) await tab.addScriptTag({ path: path.join(web, script) });
    exported = await tab.evaluate(renderBlink);
  } finally {
    await browser.close();
  }
  for (const [layer, data] of Object.entries(exported)) {
    const name = `phase-blink-${layer}`, filename = `${name}.png`;
    const directory = path.join(assets, `${name}.imageset`);
    fs.mkdirSync(directory, { recursive: true });
    fs.writeFileSync(path.join(directory, filename), Buffer.from(data, 'base64'));
    fs.writeFileSync(path.join(directory, 'Contents.json'), JSON.stringify({
      images: [{ filename, idiom: 'universal' }], info: { author: 'xcode', version: 1 },
    }, null, 2) + '\n');
  }
}

run().catch(error => { console.error(error); process.exitCode = 1; });
