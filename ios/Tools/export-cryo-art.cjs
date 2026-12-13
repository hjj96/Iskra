#!/usr/bin/env node
'use strict';

// Capture the original Cryo vent and six collision-bearing route structures.
const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');

const web = path.resolve(__dirname, '../../iskra');
const assets = process.env.ISKRA_CRYO_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');
const info = { author: 'xcode', version: 1 };

function renderCryo() {
  const view = 'front', pitch = VIEW_PITCH[view];
  const sine = Math.sin(pitch), cosine = Math.cos(pitch);
  const pixelsPerPoint = 3;
  RENDER.k = FLOOR_K[view];
  G.sector = SECTORS.find(sector => sector.id === 'cryo');
  resetSectorRoute();
  const route = G.sectorRoute;
  const entries = [{ name: 'cryo-vent', mesh: ventMesh(route.hazard, HAZ.cryo, view), palette: hazPal('#7fd0ff') }];
  for (const [index, obstacle] of route.structures.entries()) {
    const mesh = new Mesh();
    mesh.zc = 0;
    buildStructure(mesh, obstacle, view);
    entries.push({ name: `cryo-obstacle-${index + 1}`, mesh, palette: structPal() });
  }
  const images = {}, frames = {};
  for (const { name, mesh, palette } of entries) {
    const x = mesh.V.map(vertex => vertex[0] * pixelsPerPoint);
    const y = mesh.V.map(([, y, z]) => (-y * sine - z * cosine) * pixelsPerPoint);
    const left = Math.floor(Math.min(0, ...x)) - 12, right = Math.ceil(Math.max(0, ...x)) + 12;
    const top = Math.floor(Math.min(0, ...y)) - 12, bottom = Math.ceil(Math.max(0, ...y)) + 12;
    const width = right - left, height = bottom - top;
    const canvas = makeCanvas(width, height), context = canvas.getContext('2d');
    context.setTransform(pixelsPerPoint, 0, 0, pixelsPerPoint, -left, -top);
    renderMesh(context, mesh, palette, view, { dpr: pixelsPerPoint });
    const pixels = context.getImageData(0, 0, width, height).data;
    let opaque = 0;
    for (let row = 0; row < height; row++) for (let col = 0; col < width; col++) {
      if (pixels[(row * width + col) * 4 + 3] < 80) continue;
      if (Math.min(col, row, width - col - 1, height - row - 1) < 3) throw new Error(`Clipped Cryo sprite: ${name}`);
      opaque++;
    }
    if (opaque < 100) throw new Error(`Empty Cryo sprite: ${name}`);
    // Texture dimensions and the normalized floor origin, using SpriteKit Y up.
    frames[name] = [width / pixelsPerPoint, height / pixelsPerPoint, -left / width, bottom / height];
    images[name] = canvas.toDataURL('image/png').split(',')[1];
  }
  return { frames, images };
}

function writeJSON(filename, value) {
  fs.writeFileSync(filename, `${JSON.stringify(value, null, 2)}\n`);
}

async function run() {
  const html = fs.readFileSync(path.join(web, 'index.html'), 'utf8');
  const scripts = [...html.matchAll(/<script src="([^\"]+\.js)"><\/script>/g)]
    .map(match => match[1]).filter(script => script !== 'js/main.js');
  if (!scripts.length) throw new Error('Missing source renderer scripts');
  const browser = await chromium.launch({ executablePath: process.env.ISKRA_CHROMIUM,
    args: ['--disable-background-networking'] });
  let exported;
  try {
    const tab = await browser.newPage();
    const errors = [];
    tab.on('pageerror', error => errors.push(error.message));
    await tab.route('**/*', route => route.abort());
    for (const script of scripts) await tab.addScriptTag({ path: path.join(web, script) });
    if (errors.length) throw new Error(errors.join('\n'));
    exported = await tab.evaluate(renderCryo);
  } finally {
    await browser.close();
  }
  for (const [name, data] of Object.entries(exported.images)) {
    const directory = path.join(assets, `${name}.imageset`), filename = `${name}.png`;
    fs.mkdirSync(directory, { recursive: true });
    fs.writeFileSync(path.join(directory, filename), Buffer.from(data, 'base64'));
    writeJSON(path.join(directory, 'Contents.json'), { images: [{ filename, idiom: 'universal' }], info });
  }
  const dataset = path.join(assets, 'CryoWorldFrames.dataset');
  const filename = 'CryoWorldFrames.json';
  fs.mkdirSync(dataset, { recursive: true });
  writeJSON(path.join(dataset, 'Contents.json'), { data: [{ filename, idiom: 'universal' }], info });
  writeJSON(path.join(dataset, filename), exported.frames);
  console.log(`Exported ${Object.keys(exported.images).length} Cryo world textures`);
}

run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
