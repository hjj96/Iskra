#!/usr/bin/env node
'use strict';

// Draw the original route props and hazard mechanisms as separate sprites.
// Collision footprints and lane phases are provided by the native snapshot.
const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');
const sharp = require('sharp');

const source = path.resolve(__dirname, '../../iskra');
const assets = process.env.ISKRA_SUPPLEMENTAL_ARENA_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');
const info = { author: 'xcode', version: 1 };

function renderArenaArt() {
  const view = 'front', pitch = VIEW_PITCH[view], texels = 3;
  const sine = Math.sin(pitch), cosine = Math.cos(pitch);
  RENDER.k = FLOOR_K[view];
  P = { x: 0, y: 0, r: 20, view };
  G.cam.x = 0;
  G.cam.y = -240;
  const images = {}, frames = {};
  const round = values => values.map(value => Math.round(value * 1e6) / 1e6);

  function capture(name, mesh, palette) {
    mesh.zc = 0;
    let left = Infinity, right = -Infinity, top = Infinity, bottom = -Infinity;
    for (const [x, y, z] of mesh.V) {
      const p = -y * sine - z * cosine;
      left = Math.min(left, x); right = Math.max(right, x);
      top = Math.min(top, p); bottom = Math.max(bottom, p);
    }
    left = Math.floor(left * texels) - 24; right = Math.ceil(right * texels) + 24;
    top = Math.floor(top * texels) - 24; bottom = Math.ceil(bottom * texels) + 24;
    const canvas = makeCanvas(right - left, bottom - top), context = canvas.getContext('2d');
    context.setTransform(texels, 0, 0, texels, -left, -top);
    renderMesh(context, mesh, palette, view, { pitch, dpr: texels });
    const { width, height } = canvas, bytes = context.getImageData(0, 0, width, height).data;
    let x0 = width, x1 = -1, y0 = height, y1 = -1;
    for (let y = 0; y < height; y++) for (let x = 0; x < width; x++) {
      if (bytes[(y * width + x) * 4 + 3] < 4) continue;
      x0 = Math.min(x0, x); x1 = Math.max(x1, x); y0 = Math.min(y0, y); y1 = Math.max(y1, y);
    }
    if (x1 < x0 || Math.min(x0, y0, width - x1 - 1, height - y1 - 1) < 3) throw new Error(`Missing or clipped ${name}`);
    const cropped = makeCanvas(x1 - x0 + 5, y1 - y0 + 5);
    cropped.getContext('2d').drawImage(canvas, 2 - x0, 2 - y0);
    const w = cropped.width, h = cropped.height;
    images[name] = cropped.toDataURL('image/png').split(',')[1];
    frames[name] = round([w / texels, h / texels, -(left + x0 - 2) / w, (top + y0 - 2 + h) / h]);
  }

  for (const id of ['foundry', 'dock']) {
    G.sector = SECTORS.find(sector => sector.id === id);
    resetSectorRoute();
    const route = G.sectorRoute;
    if (route.structures.length !== 6) throw new Error(`Changed fixture count for ${id}`);
    const palette = structPal();
    for (const [index, obstacle] of route.structures.entries()) {
      const model = new Mesh();
      buildStructure(model, obstacle, view);
      capture(`supplemental-${id}-obstacle-${index + 1}`, model, palette);
    }
    if (id === 'dock') {
      // Traverse every source cell that can be visible inside the expedition.
      // The original placement rejects cells reserved by the authored route.
      const procedural = new Map();
      for (const x of [-1920, -960, 0, 960, 1920]) for (const y of [-1920, -960, 0, 960, 1920]) {
        P.x = x; P.y = y;
        for (const building of structuresAround()) {
          if (!route.structures.includes(building) && Math.abs(building.x) <= 1920 && Math.abs(building.y) <= 1920) {
            procedural.set(building.key, building);
          }
        }
      }
      for (const [key, obstacle] of [...procedural].sort(([a], [b]) => a - b)) {
        const x = Math.round(key / 65536), y = key - x * 65536;
        const model = new Mesh();
        buildStructure(model, obstacle, view);
        capture(`supplemental-dock-cell-${x}-${y}`, model, palette);
      }
      P.x = 0; P.y = 0;
    }
    if (id === 'foundry') {
      capture('supplemental-foundry-induction-post', inductionPost(route.hazard), hazPal(hazDef().col));
      sectorRouteDrawables([], view);
      route.reached = true;
      sectorRouteDrawables([], view);
      for (const [type, color] of [['beacon', ROUTE_SAFE], ['linked', ROUTE_SAFE], ['cache', ROUTE_RISK]]) {
        capture(`supplemental-route-${type}`, route.models[type], hazPal(color));
      }
    } else {
      const zone = route.hazard.zones[0];
      const poses = [['open', 0, 'open'], ['closed', 0, 'closed']];
      for (let index = 0; index <= 8; index++) poses.push(['warning', index / 8, `warning-${index}`]);
      for (const [state, progress, key] of poses) {
        const model = dockShutterMesh({ ...zone, state, progress }, view);
        capture(`supplemental-dock-shutter-${key}`, model, hazPal(DOCK_SHUTTER_COLORS[state]));
      }
    }
  }
  return { images, frames };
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
    const { images, frames } = await page.evaluate(renderArenaArt);
    for (const [name, raw] of Object.entries(images)) {
      const directory = path.join(assets, `${name}.imageset`), filename = `${name}.png`;
      fs.mkdirSync(directory, { recursive: true });
      const png = Buffer.from(raw, 'base64');
      const optimized = await sharp(png).png({ compressionLevel: 9, adaptiveFiltering: true }).toBuffer();
      fs.writeFileSync(path.join(directory, filename), optimized.length < png.length ? optimized : png);
      fs.writeFileSync(path.join(directory, 'Contents.json'), `${JSON.stringify({ images: [{ filename, idiom: 'universal' }], info }, null, 2)}\n`);
    }
    const name = 'SupplementalArenaFrames', directory = path.join(assets, `${name}.dataset`), filename = `${name}.json`;
    fs.mkdirSync(directory, { recursive: true });
    fs.writeFileSync(path.join(directory, filename), `${JSON.stringify(frames, null, 2)}\n`);
    fs.writeFileSync(path.join(directory, 'Contents.json'), `${JSON.stringify({ data: [{ filename, idiom: 'universal' }], info }, null, 2)}\n`);
    console.log(`Exported ${Object.keys(images).length} authored arena sprites`);
  } finally {
    await browser.close();
  }
}

run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
