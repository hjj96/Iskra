#!/usr/bin/env node
'use strict';

const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');

const source = path.resolve(__dirname, '../../iskra');
const assets = process.env.ISKRA_HERO_FLAME_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');

function renderFlameTextures() {
  const stages = { hot: '#ffc04d', warm: '#ff7a2e', fading: '#c8361a' };
  const images = {};
  const save = (name, canvas) => { images[name] = canvas.toDataURL('image/png').split(',')[1]; };
  for (const [phase, color] of Object.entries(stages)) {
    save(`shot-flame-tongue-${phase}`, flameSprite(color));
    save(`shot-flame-halo-${phase}`, dotSprite(color));
  }
  save('shot-flame-tip', dotSprite('#fff2c8'));
  save('shot-flame-smoke', smokeSprite());
  save('shot-flame-floor-light', glowSprite('#ff7a2e'));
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
    const images = await page.evaluate(renderFlameTextures);
    for (const [name, raw] of Object.entries(images)) {
      const directory = path.join(assets, `${name}.imageset`), filename = `${name}.png`;
      fs.mkdirSync(directory, { recursive: true });
      fs.writeFileSync(path.join(directory, filename), Buffer.from(raw, 'base64'));
      const metadata = { images: [{ filename, idiom: 'universal' }], info: { author: 'xcode', version: 1 } };
      fs.writeFileSync(path.join(directory, 'Contents.json'), `${JSON.stringify(metadata, null, 2)}\n`);
    }
    console.log(`Exported ${Object.keys(images).length} authored flame textures`);
  } finally {
    await browser.close();
  }
}

run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
