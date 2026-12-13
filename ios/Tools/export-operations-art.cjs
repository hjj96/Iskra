#!/usr/bin/env node
'use strict';

// Capture source-authored Operation landmarks and floor markings at 3×.
const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');

const web = path.resolve(__dirname, '../../iskra');
const assets = process.env.ISKRA_OPERATIONS_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');
const info = { author: 'xcode', version: 1 };

function renderOperationArt() {
  const images = {}, frames = {};
  const size = 440, scale = 3, center = size / 2;
  VIEW.dpr = scale;
  VIEW.hw = VIEW.hh = 1000;
  RENDER.z = scale;
  RENDER.k = FLOOR_K.front;
  function capture(name, draw, position = { x: 0, y: 0 }, part = 'all') {
    const canvas = makeCanvas(size, size), context = canvas.getContext('2d');
    const x = center - position.x * scale, y = center - position.y * scale * RENDER.k;
    RENDER.e0 = x; RENDER.f0 = y;
    worldT(context);
    draw(context, x, y);
    context.resetTransform();
    // The source leader function renders the marker at two distinct depths.
    const divider = center - (ENEMIES.saucer.r * RENDER.k + 2.25) * scale;
    if (part === 'floor') context.clearRect(0, 0, size, divider);
    if (part === 'chevron') context.clearRect(0, divider, size, size - divider);
    const pixels = context.getImageData(0, 0, size, size).data;
    let left = size, right = -1, top = size, bottom = -1;
    for (let py = 0; py < size; py++) for (let px = 0; px < size; px++) {
      if (pixels[(py * size + px) * 4 + 3] < 4) continue;
      left = Math.min(left, px); right = Math.max(right, px); top = Math.min(top, py); bottom = Math.max(bottom, py);
    }
    if (right < 0 || Math.min(left, top, size - 1 - right, size - 1 - bottom) < 3) throw new Error(`Missing or clipped ${name}`);
    // Keep the registration origin inside the crop, including raised markers.
    left = Math.min(center, left) - 2; right = Math.max(center, right) + 2;
    top = Math.min(center, top) - 2; bottom = Math.max(center, bottom) + 2;
    const width = right - left + 1, height = bottom - top + 1;
    const crop = makeCanvas(width, height);
    crop.getContext('2d').drawImage(canvas, left, top, width, height, 0, 0, width, height);
    images[name] = crop.toDataURL('image/png').split(',')[1];
    frames[name] = [width / scale, height / scale, (center - left) / width, (top + height - center) / height];
  }
  G.sector = campaignSector('rust');
  resetSectorRoute();
  const beaconRoute = G.sectorRoute;
  G.operation = newOperation(OPERATION_MISSIONS.find(mission => mission.id === 'beacon'));
  for (const reached of [false, true]) {
    beaconRoute.reached = reached;
    const landmarks = [];
    sectorRouteDrawables(landmarks, 'front');
    const name = reached ? 'operation-beacon-linked' : 'operation-beacon-idle';
    capture(name, (context, x, y) => landmarks[0].dz(context, scale, x, y), beaconRoute.spec.exit);
    if (!reached) capture('operation-route-cache', (context, x, y) => landmarks[1].dz(context, scale, x, y), beaconRoute.spec.cache);
  }

  G.sector = campaignSector('spillway');
  resetSectorRoute();
  const hold = G.sectorRoute.hazard;
  G.operation = newOperation(OPERATION_MISSIONS.find(mission => mission.id === 'distributor'));
  for (const phase of ['idle', 'flow', 'holding']) {
    hold.ph = phase === 'idle' ? 0 : 2;
    P = phase === 'holding' ? { x: hold.x, y: hold.y } : { x: hold.x + 100, y: hold.y };
    capture(`operation-hold-${phase}`, drawOperationHoldZone, hold);
  }

  G.sector = campaignSector('orbit');
  SPR.enemies.saucer = buildTypeSprites('saucer', G.sector.pal, 'front');
  G.airRaid = { state: 'approach', ang: 0, leader: { tid: 'saucer', r: ENEMIES.saucer.r, x: 0, y: 0, t: 1, alive: true } };
  capture('operation-intercept-rim', drawAirRaidLeaderCue, { x: 0, y: 0 }, 'floor');
  capture('operation-intercept-chevron', drawAirRaidLeaderCue, { x: 0, y: 0 }, 'chevron');
  // Project each heading separately so ellipse compression remains on the
  // world Y axis even when the leader changes direction.
  for (let heading = 0; heading < 8; heading++) {
    G.airRaid.ang = -heading * Math.PI / 4;
    capture(`operation-intercept-rim-${heading}`, drawAirRaidLeaderCue, { x: 0, y: 0 }, 'floor');
  }
  return { images, frames };
}

function writeJSON(filename, value) { fs.writeFileSync(filename, `${JSON.stringify(value, null, 2)}\n`); }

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
    exported = await tab.evaluate(renderOperationArt);
  } finally {
    await browser.close();
  }
  for (const [name, data] of Object.entries(exported.images)) {
    const directory = path.join(assets, `${name}.imageset`), filename = `${name}.png`;
    fs.mkdirSync(directory, { recursive: true });
    fs.writeFileSync(path.join(directory, filename), Buffer.from(data, 'base64'));
    writeJSON(path.join(directory, 'Contents.json'), { images: [{ filename, idiom: 'universal' }], info });
  }
  const dataset = path.join(assets, 'OperationFrames.dataset');
  const filename = 'OperationFrames.json';
  fs.mkdirSync(dataset, { recursive: true });
  writeJSON(path.join(dataset, 'Contents.json'), { data: [{ filename, idiom: 'universal' }], info });
  writeJSON(path.join(dataset, filename), exported.frames);
  console.log(`Exported ${Object.keys(exported.images).length} authored Operation markers`);
}

run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
