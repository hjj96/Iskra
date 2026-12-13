#!/usr/bin/env node
'use strict';

const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');
const sharp = require('sharp');
const { armoryExporter } = require('./export-armory-art.cjs');
const { chassisExporter } = require('./export-chassis-art.cjs');

const source = path.resolve(__dirname, '../../iskra');
const catalog = path.resolve(__dirname, '../IskraIOS/Assets.xcassets');
const output = process.env.ISKRA_SAW_CRADLE_OUTPUT || catalog;
const info = { author: 'xcode', version: 1 };
const donors = ['iskra', 'osa'];
const pixelsPerPoint = 3;

function pixelFrame([width, height, anchorX, anchorY]) {
  const w = Math.round(width * pixelsPerPoint);
  const h = Math.round(height * pixelsPerPoint);
  return { w, h, x: -Math.round(w * anchorX), y: Math.round(h * (anchorY - 1)) };
}

function loadedFrames(family) {
  const name = family === 'chassis' ? 'ChassisFrames' : 'ArmoryFrames';
  const relative = path.join(`${name}.dataset`, `${name}.json`);
  const staged = path.join(output, relative);
  return JSON.parse(fs.readFileSync(fs.existsSync(staged) ? staged : path.join(catalog, relative), 'utf8'));
}

async function renderCradles(page, family, donor) {
  const fitted = loadedFrames(family);
  const tiles = [];
  for (let heading = 0; heading < 8; heading++) {
    const batch = await page.evaluate(([family, donor, heading]) => family === 'chassis'
      ? window.sawCradleChassis.renderDirection(donor, heading, false, null, true)
      : window.sawCradleArmory.renderDirection(donor, heading, false, true), [family, donor, heading]);
    const frames = batch.ChassisFrames || batch.ArmoryFrames;
    for (const [name, png] of Object.entries(batch.images)) {
      if (!fitted[name]) throw new Error(`Missing loaded cradle frame ${name}`);
      const { w, h, x, y } = pixelFrame(fitted[name]);
      const empty = pixelFrame(frames[name]);
      let left = empty.x - x, top = empty.y - y;
      let input = Buffer.from(png, 'base64');
      if (left < 0 || top < 0 || left + empty.w > w || top + empty.h > h) {
        // Anchor rounding can move transparent padding across the loaded
        // tile's edge. Only discard fully transparent texels, never the fork.
        const rgba = await sharp(input).ensureAlpha().raw().toBuffer();
        for (let row = 0; row < empty.h; row++) for (let col = 0; col < empty.w; col++) {
          if (left + col >= 0 && left + col < w && top + row >= 0 && top + row < h) continue;
          if (rgba[(row * empty.w + col) * 4 + 3]) throw new Error(`Empty cradle exceeds loaded frame ${name}`);
        }
        const cropX = Math.max(0, -left), cropY = Math.max(0, -top);
        input = await sharp(input).extract({ left: cropX, top: cropY,
          width: Math.min(w - left, empty.w) - cropX, height: Math.min(h - top, empty.h) - cropY }).png().toBuffer();
        left += cropX;
        top += cropY;
      }
      tiles.push({ name, w, h, left, top, png: input });
    }
  }
  if (tiles.length !== 80) throw new Error(`Expected 80 ${family} ${donor} cradle frames, got ${tiles.length}`);
  return tiles;
}

async function saveAtlas(name, tiles, manifest) {
  tiles.sort((a, b) => b.h - a.h || b.w - a.w || a.name.localeCompare(b.name));
  const rowLimit = 1280;
  const gutter = 2;
  let x = gutter, y = gutter, rowHeight = 0, width = 0;
  for (const tile of tiles) {
    if (x + tile.w + gutter > rowLimit) { x = gutter; y += rowHeight + gutter; rowHeight = 0; }
    tile.x = x;
    tile.y = y;
    x += tile.w + gutter;
    rowHeight = Math.max(rowHeight, tile.h);
    width = Math.max(width, x);
  }
  const height = y + rowHeight + gutter;
  const overlays = tiles.map(tile => ({ input: tile.png, left: tile.x + tile.left, top: tile.y + tile.top }));
  const directory = path.join(output, `${name}.imageset`), filename = `${name}.png`;
  fs.mkdirSync(directory, { recursive: true });
  await sharp({ create: { width, height, channels: 4, background: '#00000000' } })
    .composite(overlays).png({ compressionLevel: 9 }).toFile(path.join(directory, filename));
  fs.writeFileSync(path.join(directory, 'Contents.json'), `${JSON.stringify({ images: [{ filename, idiom: 'universal' }], info }, null, 2)}\n`);
  for (const tile of tiles) {
    // Keep the loaded frame size and pivot. SpriteKit reads texture coordinates from the bottom.
    manifest[tile.name] = { sheet: name, x: tile.x / width, y: (height - tile.y - tile.h) / height,
      width: tile.w / width, height: tile.h / height };
  }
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
    await page.addScriptTag({ content: `window.sawCradleChassis = (${chassisExporter.toString()})();
      window.sawCradleArmory = (${armoryExporter.toString()})();` });
    const manifest = {};
    for (const family of ['chassis', 'armory']) for (const donor of donors) {
      await saveAtlas(`saw-cradle-${family}-${donor}`, await renderCradles(page, family, donor), manifest);
    }
    const directory = path.join(output, 'SawCradleAtlases.dataset'), filename = 'SawCradleAtlases.json';
    fs.mkdirSync(directory, { recursive: true });
    const rows = Object.entries(manifest).sort(([a], [b]) => a.localeCompare(b))
      .map(([key, frame]) => `  ${JSON.stringify(key)}: ${JSON.stringify(frame)}`);
    fs.writeFileSync(path.join(directory, filename), `{\n${rows.join(',\n')}\n}\n`);
    fs.writeFileSync(path.join(directory, 'Contents.json'), `${JSON.stringify({ data: [{ filename, idiom: 'universal' }], info }, null, 2)}\n`);
    console.log(`Exported ${rows.length} empty saw cradles`);
  } finally {
    await browser.close();
  }
}

run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
