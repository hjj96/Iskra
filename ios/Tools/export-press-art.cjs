#!/usr/bin/env node
'use strict';

// Capture the original Rust Press with its four authored mesh layers. The app
// ships only PNGs and a shared floor anchor. Run with Node.js and Playwright.
const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');

const web = path.resolve(__dirname, '../../iskra');
const assets = process.env.ISKRA_PRESS_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');
const info = { author: 'xcode', version: 1 };

// Invoked in Chromium where the source mesh and Canvas renderers are loaded.
function renderPress() {
  const hazard = HAZ.rust;
  const view = 'front', pitch = VIEW_PITCH[view];
  const pixelsPerPoint = 3;
  const spine = Math.sin(pitch), rise = Math.cos(pitch);
  RENDER.k = FLOOR_K[view];
  const palette = hazPal('#c9a46a');
  const samples = [];
  // Sample the original linear strike curve to get evenly spaced heights, used
  // in reverse for the eased ascent. The idle signal stays amber at all heights.
  for (let frame = 0; frame < 9; frame++) {
    const u = hazard.t1 + 0.07 * (1 - frame / 8);
    samples.push({ name: `rust-press-${frame}`, meshes: pressMeshes({ ph: 2, u }, hazard, view) });
  }
  for (const [name, time] of [['rust-press-warning', Math.PI / 140], ['rust-press-warning-dim', 7 * Math.PI / 140]]) {
    G.time = time;
    samples.push({ name, meshes: pressMeshes({ ph: 1, u: (hazard.t0 + hazard.t1) / 2 }, hazard, view) });
  }

  // Each image has the same crop, with the ground-level strike center at (0,0).
  let minX = Infinity, maxX = -Infinity, minY = Infinity, maxY = -Infinity;
  for (const { meshes } of samples) for (const mesh of meshes) {
    for (const [x, y, z] of mesh.V) {
      const viewY = -y * spine - z * rise;
      minX = Math.min(minX, x); maxX = Math.max(maxX, x);
      minY = Math.min(minY, viewY); maxY = Math.max(maxY, viewY);
    }
  }
  const margin = 12;
  const left = Math.floor(minX * pixelsPerPoint) - margin;
  const right = Math.ceil(maxX * pixelsPerPoint) + margin;
  const top = Math.floor(minY * pixelsPerPoint) - margin;
  const bottom = Math.ceil(maxY * pixelsPerPoint) + margin;
  const width = right - left, height = bottom - top;
  const frame = [width / pixelsPerPoint, height / pixelsPerPoint, -left / width, bottom / height];
  const images = {};
  for (const { name, meshes } of samples) {
    const canvas = makeCanvas(width, height);
    const context = canvas.getContext('2d');
    context.setTransform(pixelsPerPoint, 0, 0, pixelsPerPoint, -left, -top);
    for (const mesh of meshes) renderMesh(context, mesh, palette, view, { dpr: pixelsPerPoint });
    const pixels = context.getImageData(0, 0, width, height).data;
    let opaque = 0;
    for (let y = 0; y < height; y++) for (let x = 0; x < width; x++) {
      if (pixels[(y * width + x) * 4 + 3] < 80) continue;
      if (Math.min(x, y, width - x - 1, height - y - 1) < 3) throw new Error(`Clipped press frame: ${name}`);
      opaque++;
    }
    if (opaque < 100) throw new Error(`Empty press frame: ${name}`);
    images[name] = canvas.toDataURL('image/png').split(',')[1];
  }
  if (new Set(Object.values(images)).size !== samples.length) throw new Error('Duplicate press frames');
  return { frame, images };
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
    exported = await tab.evaluate(renderPress);
  } finally {
    await browser.close();
  }
  for (const [name, data] of Object.entries(exported.images)) {
    const directory = path.join(assets, `${name}.imageset`), filename = `${name}.png`;
    fs.mkdirSync(directory, { recursive: true });
    fs.writeFileSync(path.join(directory, filename), Buffer.from(data, 'base64'));
    writeJSON(path.join(directory, 'Contents.json'), { images: [{ filename, idiom: 'universal' }], info });
  }
  const dataset = path.join(assets, 'RustPressFrame.dataset');
  const filename = 'RustPressFrame.json';
  fs.mkdirSync(dataset, { recursive: true });
  writeJSON(path.join(dataset, 'Contents.json'), { data: [{ filename, idiom: 'universal' }], info });
  writeJSON(path.join(dataset, filename), exported.frame);
  console.log(`Exported ${Object.keys(exported.images).length} Rust Press frames at ${exported.frame.join(', ')}`);
}

run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
