#!/usr/bin/env node
'use strict';

// Capture the original articulated boss segment as a per-sector texture atlas.
const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');

const web = path.resolve(__dirname, '../../iskra');
const assets = process.env.ISKRA_SERPENT_ART_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');
const sectors = ['rust', 'cryo', 'neon', 'hive'];
const headings = 8;
const samples = 6;
const tile = 160;
const scale = 2;

function renderBody({ sector, headings, samples, tile, scale }) {
  const view = 'front';
  G.sector = campaignSector(sector);
  RENDER.k = FLOOR_K[view];
  const encounter = campaignBossSchedule(sector).find(boss => boss.id === 'serpent');
  if (!encounter) throw new Error(`Missing Serpent encounter for ${sector}`);
  const pal = encounterBossPal({ bid: 'serpent', campaignEncounter: encounter });
  const atlas = makeCanvas(tile * headings, tile * samples * 2);
  const out = atlas.getContext('2d');
  const size = BOSS_VIS.serpent;
  for (const index of [0, 1]) {
    for (let frame = 0; frame < samples; frame++) {
      for (let heading = 0; heading < headings; heading++) {
        const yaw = -heading * TAU / headings;
        const t = (frame * TAU / samples - index * 0.85) / 11;
        const mesh = new Mesh();
        mesh.zc = 12 * size;
        mesh.push(); mesh.mul(m3yaw(yaw)); mesh.sc(size);
        BOSS_M.seg(mesh, { t, idx: index, flash: 0, pal, yaw });
        mesh.pop();
        const cell = makeCanvas(tile, tile);
        const ctx = cell.getContext('2d');
        ctx.setTransform(scale, 0, 0, scale, tile / 2, tile / 2);
        renderMesh(ctx, mesh, pal, view, { dpr: scale });
        const pixels = ctx.getImageData(0, 0, tile, tile).data;
        let opaque = 0;
        for (let y = 0; y < tile; y++) for (let x = 0; x < tile; x++) {
          if (pixels[(y * tile + x) * 4 + 3] < 40) continue;
          if (Math.min(x, y, tile - x - 1, tile - y - 1) < 3) throw new Error(`Clipped ${sector}/${index}/${frame}/${heading}`);
          opaque++;
        }
        if (opaque < 500) throw new Error(`Empty ${sector}/${index}/${frame}/${heading}`);
        out.drawImage(cell, heading * tile, (index * samples + frame) * tile);
      }
    }
  }
  return atlas.toDataURL('image/png').split(',')[1];
}

async function run() {
  const html = fs.readFileSync(path.join(web, 'index.html'), 'utf8');
  const scripts = [...html.matchAll(/<script src="([^"]+\.js)"><\/script>/g)]
    .map(match => match[1]).filter(script => script !== 'js/main.js');
  if (!scripts.length) throw new Error('Missing source renderer scripts');
  const browser = await chromium.launch({ executablePath: process.env.ISKRA_CHROMIUM, args: ['--disable-background-networking'] });
  try {
    const tab = await browser.newPage();
    const errors = [];
    tab.on('pageerror', error => errors.push(error.message));
    await tab.route('**/*', route => route.abort());
    for (const script of scripts) await tab.addScriptTag({ path: path.join(web, script) });
    if (errors.length) throw new Error(errors.join('\n'));
    for (const sector of sectors) {
      const png = Buffer.from(await tab.evaluate(renderBody, { sector, headings, samples, tile, scale }), 'base64');
      const file = `serpent-body-${sector}.png`;
      const location = path.join(assets, `serpent-body-${sector}.imageset`);
      if (process.argv.includes('--check')) {
        if (!png.equals(fs.readFileSync(path.join(location, file)))) throw new Error(`Stale ${file}`);
      } else {
        fs.mkdirSync(location, { recursive: true });
        fs.writeFileSync(path.join(location, file), png);
        fs.writeFileSync(path.join(location, 'Contents.json'), JSON.stringify({
          images: [{ filename: file, idiom: 'universal' }], info: { author: 'xcode', version: 1 }
        }, null, 2) + '\n');
      }
    }
    console.log(`Captured ${headings * samples * 2} source poses for each of ${sectors.length} Serpent atlases`);
  } finally {
    await browser.close();
  }
}

run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
