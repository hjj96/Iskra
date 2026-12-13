#!/usr/bin/env node
'use strict';

// The right-only shoulder fit moves the rear rail and its physical carrier to
// the opposite side. Stock bodies retain their original texture and receive a
// small source-derived replacement patch for each existing animated pose.
const fs = require('node:fs');
const path = require('node:path');
const { chromium } = require('playwright');
const { PNG } = require('pngjs');
const { armoryExporter } = require('./export-armory-art.cjs');
const { chassisExporter } = require('./export-chassis-art.cjs');
const { rosterExporter } = require('./export-roster-art.cjs');

const original = path.resolve(__dirname, '../IskraIOS/Assets.xcassets');
const output = process.env.ISKRA_RIGHT_RAIL_OUTPUT || original;
const web = path.resolve(__dirname, '../../iskra');
const info = { author: 'xcode', version: 1 };
const roster = new Set(['razryad', 'goliath', 'pepel', 'omega']);
const basename = name => name.replace('-right-rail', '');
function readBase(relative) {
  const staged = path.join(output, relative);
  return fs.readFileSync(fs.existsSync(staged) ? staged : path.join(original, relative));
}
const readMetric = name => JSON.parse(readBase(path.join(`${name}.dataset`, `${name}.json`)).toString('utf8'));
const readTexture = name => PNG.sync.read(readBase(path.join(`${name}.imageset`, `${name}.png`)));

function writeImage(name, png) {
  const directory = path.join(output, `${name}.imageset`), filename = `${name}.png`;
  fs.mkdirSync(directory, { recursive: true });
  fs.writeFileSync(path.join(directory, filename), png);
  fs.writeFileSync(path.join(directory, 'Contents.json'), `${JSON.stringify({ images: [{ filename, idiom: 'universal' }], info }, null, 2)}\n`);
}

function origin(image, frame) {
  return [Math.round(-image.width * frame[2]), Math.round(image.height * (frame[3] - 1))];
}

function replacement(base, baseFrame, corrected, correctedFrame) {
  const [baseX, baseY] = origin(base, baseFrame);
  const [correctedX, correctedY] = origin(corrected, correctedFrame);
  const x = baseX - correctedX, y = baseY - correctedY;
  let left = corrected.width, top = corrected.height, right = -1, bottom = -1;
  for (let row = 0; row < corrected.height; row++) for (let col = 0; col < corrected.width; col++) {
    const baseCol = col - x, baseRow = row - y;
    const before = baseCol >= 0 && baseCol < base.width && baseRow >= 0 && baseRow < base.height
      ? base.data.readUInt32BE((baseRow * base.width + baseCol) * 4) : 0;
    const after = corrected.data.readUInt32BE((row * corrected.width + col) * 4);
    if (before === after) continue;
    left = Math.min(left, col); right = Math.max(right, col);
    top = Math.min(top, row); bottom = Math.max(bottom, row);
  }
  if (right < 0) throw new Error('The right-only body must differ from the stock carrier');
  const crop = new PNG({ width: right - left + 1, height: bottom - top + 1 });
  PNG.bitblt(corrected, crop, left, top, crop.width, crop.height, 0, 0);
  return { crop, offset: [x, y, left, top] };
}

async function run() {
  const stockFrames = { ...readMetric('ArmoryFrames'), ...readMetric('RosterFrames') };
  const metadata = { RightRailFrames: {}, RightRailSeats: {}, RightRailPatches: {}, RightRailMuzzles: {} };
  const html = fs.readFileSync(path.join(web, 'index.html'), 'utf8');
  const scripts = [...html.matchAll(/<script src="([^\"]+\.js)"><\/script>/g)]
    .map(match => match[1]).filter(script => script !== 'js/main.js');
  const browser = await chromium.launch({ executablePath: process.env.ISKRA_CHROMIUM });
  try {
    const page = await browser.newPage();
    for (const script of scripts) await page.addScriptTag({ path: path.join(web, script) });
    await page.evaluate(exporters => {
      window.rightRail = Object.fromEntries(exporters.map(([id, source]) => [id, (0, eval)(`(${source})`)()]));
    }, [['chassis', chassisExporter.toString()], ['roster', rosterExporter.toString()], ['armory', armoryExporter.toString()]]);
    for (const id of ['iskra', 'osa', ...roster]) for (let heading = 0; heading < 8; heading++) {
      const built = await page.evaluate(([robot, direction]) => window.rightRail.chassis.renderRightRailFittings(robot, direction), [id, heading]);
      for (const [name, png] of Object.entries(built.images)) writeImage(name, Buffer.from(png, 'base64'));
      Object.assign(metadata.RightRailFrames, built.RightRailFrames);
      Object.assign(metadata.RightRailSeats, built.RightRailSeats);
      Object.assign(metadata.RightRailMuzzles, built.RightRailMuzzles);
      const stock = await page.evaluate(([robot, direction, useRoster]) => useRoster
        ? window.rightRail.roster.renderRobot(robot, false, 'right', direction)
        : window.rightRail.armory.renderDirection(robot, direction, true), [id, heading, roster.has(id)]);
      const { RosterFrames, RosterSockets, ArmoryFrames, ArmorySockets } = stock;
      for (const [name, png] of Object.entries(stock.images)) {
        const frame = (RosterFrames ?? ArmoryFrames)[name], base = basename(name);
        const corrected = PNG.sync.read(Buffer.from(png, 'base64'));
        const { crop, offset } = replacement(readTexture(base), stockFrames[base], corrected, frame);
        writeImage(name, PNG.sync.write(crop));
        metadata.RightRailFrames[name] = frame;
        metadata.RightRailSeats[name] = (RosterSockets ?? ArmorySockets)[`${name}#back`];
        metadata.RightRailPatches[name] = offset;
      }
    }
  } finally {
    await browser.close();
  }
  for (const [name, entries] of Object.entries(metadata)) {
    const directory = path.join(output, `${name}.dataset`), filename = `${name}.json`;
    fs.mkdirSync(directory, { recursive: true });
    const lines = Object.keys(entries).sort().map(key => `  ${JSON.stringify(key)}: ${JSON.stringify(entries[key])}`);
    fs.writeFileSync(path.join(directory, filename), `{\n${lines.join(',\n')}\n}\n`);
    fs.writeFileSync(path.join(directory, 'Contents.json'), `${JSON.stringify({ data: [{ filename, idiom: 'universal' }], info }, null, 2)}\n`);
  }
  console.log(`Exported ${Object.keys(metadata.RightRailPatches).length} stock rail patches and ${Object.keys(metadata.RightRailFrames).length - Object.keys(metadata.RightRailPatches).length} modular carrier and rail crops`);
}

run().catch(error => { console.error(error); process.exitCode = 1; });
