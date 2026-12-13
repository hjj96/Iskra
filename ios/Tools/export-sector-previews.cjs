#!/usr/bin/env node
'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { chromium } = require('playwright');

const web = path.resolve(__dirname, '../../iskra');
const assets = process.env.ISKRA_SECTOR_PREVIEW_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');

function captureRoutes() {
  const previews = {};
  for (const id of ['foundry', 'dock']) {
    G.sector = SECTORS.find(sector => sector.id === id);
    G.time = id === 'foundry' ? 1.1 : 2.45;
    G.cam.x = 0;
    G.cam.y = -240;
    P = { x: 0, y: 0, r: 20, view: 'front' };
    VIEW.dpr = 1;
    G.operation = null;
    G.bossIdx = 0;
    G.bossesAlive = 0;
    resetWorld();
    const route = G.sectorRoute;
    if (!route) throw new Error(`Missing authored route for ${id}`);
    addHazardForFrame(route.hazard, hazDef());
    BLD_LIST.push(...route.structures);
    const ambientRandom = Math.random;
    seedGameRandom(id === 'foundry' ? 0x464f554e : 0x444f434b);
    Math.random = gameRandom;
    try { buildBackground(G.sector); }
    finally { Math.random = ambientRandom; }

    const width = 780, height = 472;
    const image = makeCanvas(width, height), context = image.getContext('2d');
    const z = 1.11, k = floorK();
    const e0 = width / 2 - G.cam.x * z, f0 = height / 2 - G.cam.y * z * k;
    Object.assign(RENDER, { z, k, e0, f0 });
    VIEW.hw = width / (2 * z);
    VIEW.hh = height / (2 * z * k);

    context.fillStyle = G.sector.pal.ground;
    context.fillRect(0, 0, width, height);
    worldT(context);
    drawGround(context, G.cam.x - VIEW.hw, G.cam.y - VIEW.hh, G.cam.x + VIEW.hw, G.cam.y + VIEW.hh);
    drawWorldGround(context);
    const props = [];
    worldDrawables(props);
    for (const prop of props.sort((a, b) => a.y - b.y)) prop.dz(context, z, e0, f0);
    previews[id] = image.toDataURL('image/png').split(',')[1];
  }
  return previews;
}

async function main() {
  const html = fs.readFileSync(path.join(web, 'index.html'), 'utf8');
  const scripts = [...html.matchAll(/<script src="([^\"]+\.js)"><\/script>/g)]
    .map(match => match[1]).filter(script => script !== 'js/main.js');
  const browser = await chromium.launch({ executablePath: process.env.ISKRA_CHROMIUM,
    args: ['--disable-background-networking'] });
  try {
    const tab = await browser.newPage();
    await tab.route('**/*', route => route.abort());
    for (const script of scripts) await tab.addScriptTag({ path: path.join(web, script) });
    const previews = await tab.evaluate(captureRoutes);
    for (const [id, data] of Object.entries(previews)) {
      const name = `sector-${id}-preview`, filename = `${name}.png`;
      const directory = path.join(assets, `${name}.imageset`);
      fs.mkdirSync(directory, { recursive: true });
      fs.writeFileSync(path.join(directory, filename), Buffer.from(data, 'base64'));
      const catalog = { images: [{ filename, idiom: 'universal' }], info: { author: 'xcode', version: 1 } };
      fs.writeFileSync(path.join(directory, 'Contents.json'), `${JSON.stringify(catalog, null, 2)}\n`);
      console.log(`${id}: ${name}`);
    }
  } finally {
    await browser.close();
  }
}

main().catch(error => { console.error(error); process.exitCode = 1; });
