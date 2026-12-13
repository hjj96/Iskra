#!/usr/bin/env node
'use strict';

// Export the v34 relay mast palette variants and its five reward plates.
const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');

const web = path.resolve(__dirname, '../../iskra');
const assets = process.env.ISKRA_RELAY_ART_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');
const info = { author: 'xcode', version: 1 };

function renderRelays() {
  const scale = 3, size = 240, origin = 174;
  const images = {}, frames = {};
  function capture(name, draw, width = size, height = size, x = width / 2, y = origin) {
    const canvas = makeCanvas(width, height), context = canvas.getContext('2d');
    context.setTransform(scale, 0, 0, scale, x, y);
    draw(context);
    context.resetTransform();
    const rgba = context.getImageData(0, 0, width, height).data;
    let left = width, right = -1, top = height, bottom = -1;
    for (let py = 0; py < height; py++) for (let px = 0; px < width; px++) {
      if (rgba[(py * width + px) * 4 + 3] < 4) continue;
      left = Math.min(left, px); right = Math.max(right, px); top = Math.min(top, py); bottom = Math.max(bottom, py);
    }
    if (right < 0 || Math.min(left, top, width - 1 - right, height - 1 - bottom) < 3) {
      throw new Error(`Missing or clipped relay texture: ${name}`);
    }
    left = Math.min(left, x) - 2; right = Math.max(right, x) + 2;
    top = Math.min(top, y) - 2; bottom = Math.max(bottom, y) + 2;
    const cropped = makeCanvas(right - left + 1, bottom - top + 1);
    cropped.getContext('2d').drawImage(canvas, left, top, cropped.width, cropped.height, 0, 0, cropped.width, cropped.height);
    images[name] = cropped.toDataURL('image/png').split(',')[1];
    frames[name] = [cropped.width / scale, cropped.height / scale, (x - left) / cropped.width, (top + cropped.height - y) / cropped.height];
  }
  function mast(name, state) {
    capture(`relay-mast-${name}`, context => renderMesh(context, relayMesh(), relayPal(state), 'front', { dpr: scale }));
  }
  mast('capturing', { st: 'cap' });
  mast('offline', { st: 'off' });
  for (const [source, reward] of Object.entries(RELAY_REW)) {
    const key = source === 'od' ? 'overdrive' : source;
    mast(key, { st: 'idle', rew: source });
    capture(`relay-reward-${key}`, context => {
      context.translate(-8, -8);
      context.fillStyle = '#0b1520';
      context.fillRect(0, 0, 16, 16);
      context.strokeStyle = rgba(reward.color, 0.55);
      context.lineWidth = 0.9;
      context.strokeRect(0.5, 0.5, 15, 15);
      context.strokeStyle = reward.color;
      context.lineWidth = 1.65;
      context.lineJoin = context.lineCap = 'round';
      context.stroke(new Path2D(RELAY_REWARD_PATHS[reward.icon]));
    }, 64, 64, 32, 32);
  }
  return { images, frames };
}

function writeJSON(filename, value) {
  fs.writeFileSync(filename, `${JSON.stringify(value, null, 2)}\n`);
}

async function run() {
  const html = fs.readFileSync(path.join(web, 'index.html'), 'utf8');
  const scripts = [...html.matchAll(/<script src="([^"]+\.js)"><\/script>/g)]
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
    exported = await tab.evaluate(renderRelays);
  } finally {
    await browser.close();
  }
  for (const [name, data] of Object.entries(exported.images)) {
    const directory = path.join(assets, `${name}.imageset`), filename = `${name}.png`;
    fs.mkdirSync(directory, { recursive: true });
    fs.writeFileSync(path.join(directory, filename), Buffer.from(data, 'base64'));
    writeJSON(path.join(directory, 'Contents.json'), { images: [{ filename, idiom: 'universal' }], info });
  }
  const dataset = path.join(assets, 'RelayFrames.dataset');
  const filename = 'RelayFrames.json';
  fs.mkdirSync(dataset, { recursive: true });
  writeJSON(path.join(dataset, 'Contents.json'), { data: [{ filename, idiom: 'universal' }], info });
  writeJSON(path.join(dataset, filename), exported.frames);
  console.log(`Exported ${Object.keys(exported.images).length} relay textures`);
}

run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
