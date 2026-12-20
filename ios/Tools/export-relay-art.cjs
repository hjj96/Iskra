#!/usr/bin/env node
'use strict';

// Build the iOS station and its five reward glyphs from the shared v34 palette.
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
  // Width of the foot, antenna height and origin match the obstacle.
  // Reserve one square recess between the footing and the fork. The
  // separate symbol also serves the off-screen locator.
  const body = new Mesh();
  body.zc = 0;
  body.rv = 1;
  body.prism([[-13,-12],[13,-12],[18,-7],[18,7],[13,12],[-13,12],[-18,7],[-18,-7]], 0, 4, 'z', 'd');
  body.box(-10,-6,4,10,6,7,'r');
  body.prism([[-10.8,-8],[10.8,-8],[14.5,-4.3],[14.5,4.3],[10.8,8],[-10.8,8],[-14.5,4.3],[-14.5,-4.3]],7,30,'z','m');
  body.box(-4,-3.3,30,4,3.3,36,'d');
  body.prism([[-8,35],[8,35],[11,38],[11,RELAY_ANTENNA_HEIGHT],[7,RELAY_ANTENNA_HEIGHT],
    [5.5,40],[-5.5,40],[-7,RELAY_ANTENNA_HEIGHT],[-11,RELAY_ANTENNA_HEIGHT],[-11,38]],-4,4,'y','l');
  body.box(-4.4,-2.5,40,4.4,2.5,44,'a');
  const panel = new Path2D('M-6-8.5H6L8.5-6V6L6 8.5H-6L-8.5 6V-6Z');
  function mast(name, state) {
    capture('relay-mast-' + name, context => {
      renderMesh(context, body, relayPal(state), 'front', { dpr: scale });
      context.setTransform(scale,0,0,scale,size/2,origin-14*scale);
      context.fillStyle = '#091524';
      context.fill(panel);
      context.lineWidth = 0.8;
      context.strokeStyle = '#88a3bf';
      context.stroke(panel);
      if (state.st === 'off') {
        context.lineWidth = 2;
        context.strokeStyle = '#8095ac';
        context.stroke(new Path2D('M-4 0H4'));
      }
    });
  }
  mast('capturing', { st: 'cap' });
  mast('offline', { st: 'off' });
  const marks = {
    repair: 'M6 2H10V6H14V10H10V14H6V10H2V6H6Z',
    od: 'M9.6 1.6L3.5 8.9H7.6L6.4 14.4L12.5 7.1H8.4Z',
    cache: 'M8 2L13.5 5V11L8 14L2.5 11V5Z M6.8 7L8 6.4L9.2 7V9L8 9.6L6.8 9Z',
    strike: 'M8 2V9M4.6 6L8 9.5L11.4 6 M2.5 12.5H13.5',
    surge: 'M3 9L8 4L13 9 M3 13L8 8L13 13'
  };
  for (const [source, reward] of Object.entries(RELAY_REW)) {
    const key = source === 'od' ? 'overdrive' : source;
    mast(key, { st: 'idle', rew: source });
    capture('relay-reward-'+key, context => {
      if (!marks[source]) throw new Error('Undefined relay mark ' + key);
      context.translate(-8, -8);
      context.strokeStyle = reward.color;
      context.lineWidth = source === 'od' ? 1.15 : source === 'cache' ? 1.56 : 1.8;
      context.lineJoin = context.lineCap = 'round';
      const glyph = new Path2D(marks[source]);
      if (source === 'od') {
        context.fillStyle = reward.color;
        context.fill(glyph);
      }
      context.stroke(glyph);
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
