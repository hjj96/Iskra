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
  // Keep the web emitter, size, anchor and life cycle. At Retina scale a
  // smooth oval reads as a pellet. A tapered tongue has a hot fold, a
  // split tip and a transparent wake. Down the bitmap is downrange.
  function tongue(color, phase) {
    const canvas=makeCanvas(72,144);
    const c=canvas.getContext('2d');
    const heat=c.createLinearGradient(36,4,36,142);
    heat.addColorStop(0,rgba(color,0));
    heat.addColorStop(.21,rgba(mixHex(color,'#ffb13a',.26),.65));
    heat.addColorStop(.47,rgba(color,.97));
    heat.addColorStop(.84,rgba(mixHex(color,'#ff4a0f',.4),.84));
    heat.addColorStop(1,rgba(color,.18));
    c.fillStyle=heat;
    c.beginPath();c.moveTo(37,3);
    c.bezierCurveTo(22,29,53,55,17,78);
    c.quadraticCurveTo(22,67,13,51);
    c.bezierCurveTo(9,88,18,102,25,118);
    c.lineTo(27,95);c.bezierCurveTo(35,119,42,128,34,144);
    c.bezierCurveTo(48,137,67,98,55,80);
    c.lineTo(48,95);c.bezierCurveTo(69,50,34,29,37,3);c.fill();
    const hot=c.createLinearGradient(36,7,36,121);
    hot.addColorStop(.1,'rgba(255,244,184,0)');
    hot.addColorStop(.55,phase==='hot'?'#ffface':phase==='warm'?'#ffae43':'#f46626');
    hot.addColorStop(1,rgba(color,0));
    c.fillStyle=hot;c.beginPath();c.moveTo(39,23);
    c.bezierCurveTo(46,64,15,70,37,105);
    c.lineTo(35,87);c.quadraticCurveTo(46,99,39,127);
    c.bezierCurveTo(61,94,41,49,39,23);c.fill();
    return canvas;
  }
  const save = (name, canvas) => { images[name] = canvas.toDataURL('image/png').split(',')[1]; };
  for (const [phase, color] of Object.entries(stages)) {
    save(`shot-flame-tongue-${phase}`, tongue(color,phase));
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
