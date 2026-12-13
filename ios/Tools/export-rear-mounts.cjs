#!/usr/bin/env node
'use strict';

// Capture the original rear carrier between two occupied shoulder mounts.
// Customized builds combine the alternate carrier with their chosen back plate.
const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');
const sharp = require('sharp');
const { chassisExporter } = require('./export-chassis-art.cjs');
const { rosterExporter } = require('./export-roster-art.cjs');

const web = path.resolve(__dirname, '../../iskra');
const assets = process.env.ISKRA_REAR_MOUNT_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');
const info = { author: 'xcode', version: 1 };
const writeJSON = (filename, value) => fs.writeFileSync(filename, `${JSON.stringify(value, null, 2)}\n`);

async function writeImages(images) {
  const entries = Object.entries(images);
  for (let start = 0; start < entries.length; start += 12) {
    await Promise.all(entries.slice(start, start + 12).map(async ([name, data]) => {
      const directory = path.join(assets, `${name}.imageset`), filename = `${name}.png`;
      fs.mkdirSync(directory, { recursive: true });
      const png = Buffer.from(data, 'base64');
      const optimized = await sharp(png).png({ compressionLevel: 9, adaptiveFiltering: true }).toBuffer();
      fs.writeFileSync(path.join(directory, filename), optimized.length < png.length ? optimized : png);
      writeJSON(path.join(directory, 'Contents.json'), { images: [{ filename, idiom: 'universal' }], info });
    }));
  }
}

async function run() {
  const html = fs.readFileSync(path.join(web, 'index.html'), 'utf8');
  const scripts = [...html.matchAll(/<script src="([^\"]+\.js)"><\/script>/g)]
    .map(match => match[1]).filter(script => script !== 'js/main.js');
  if (!scripts.length) throw new Error('Missing source renderer scripts');
  const metadata = { RearMountFrames: {}, RearMountSeats: {} };
  const browser = await chromium.launch({ executablePath: process.env.ISKRA_CHROMIUM,
    args: ['--disable-background-networking'] });
  try {
    const tab = await browser.newPage();
    const errors = [];
    tab.on('pageerror', error => errors.push(error.message));
    await tab.route('**/*', route => route.abort());
    for (const script of scripts) await tab.addScriptTag({ path: path.join(web, script) });
    if (errors.length) throw new Error(errors.join('\n'));
    await tab.evaluate(([chassis, roster]) => {
      window.rearArt = { chassis: (0, eval)(`(${chassis})`)(), roster: (0, eval)(`(${roster})`)() };
    }, [chassisExporter.toString(), rosterExporter.toString()]);
    for (const id of ['iskra', 'osa', 'razryad', 'goliath', 'pepel', 'omega']) {
      for (let heading = 0; heading < 8; heading++) {
        const { images, RearMountFrames, RearMountSeats } = await tab.evaluate(([id, heading]) =>
          window.rearArt.chassis.renderRearFittings(id, heading), [id, heading]);
        await writeImages(images);
        Object.assign(metadata.RearMountFrames, RearMountFrames);
        Object.assign(metadata.RearMountSeats, RearMountSeats);
      }
      if (id === 'iskra' || id === 'osa') continue;
      const { images, RosterFrames, RosterSockets } = await tab.evaluate(id =>
        window.rearArt.roster.renderRobot(id, false, true), id);
      await writeImages(images);
      Object.assign(metadata.RearMountFrames, RosterFrames);
      for (const [key, socket] of Object.entries(RosterSockets)) {
        if (key.endsWith('#back')) metadata.RearMountSeats[key.slice(0, -5)] = socket;
      }
    }
  } finally {
    await browser.close();
  }
  for (const [name, data] of Object.entries(metadata)) {
    const directory = path.join(assets, `${name}.dataset`), filename = `${name}.json`;
    fs.mkdirSync(directory, { recursive: true });
    writeJSON(path.join(directory, 'Contents.json'), { data: [{ filename, idiom: 'universal' }], info });
    const entries = Object.keys(data).sort().map(key => `  ${JSON.stringify(key)}: ${JSON.stringify(data[key])}`);
    fs.writeFileSync(path.join(directory, filename), `{\n${entries.join(',\n')}\n}\n`);
  }
  console.log(`Exported ${Object.keys(metadata.RearMountFrames).length} authored centered rear mount frames`);
}

run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
