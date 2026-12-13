#!/usr/bin/env node
'use strict';

const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const root = path.resolve(__dirname, '../..');
const read = file => fs.readFileSync(path.join(root, 'iskra/js', file), 'utf8');
const data = read('data.js');
const util = read('util.js');
const workshop = read('workshop-weapons.js');

function section(source, first, last) {
  const start = source.indexOf(first);
  const end = source.indexOf(last, start);
  if (start < 0 || end < 0) throw new Error(`Missing source section ${first}`);
  return source.slice(start, end);
}

function weaponColor(definitions, weapon) {
  const pattern = new RegExp(`\\b${weapon}:\\s*\\{[\\s\\S]*?\\bcolor:\\s*'(#\\w+)'`);
  const result = definitions.match(pattern);
  if (!result) throw new Error(`Missing source color for ${weapon}`);
  return result[1];
}

const context = vm.createContext({});
const ordinary = section(data, 'const WEAPONS =', 'const WEAPON_ORDER');
const evolutions = section(data, 'const EVOS =', 'const WEAPON_EVOLUTIONS');
const colors = {
  trigon: weaponColor(ordinary, 'trigon'),
  triad: weaponColor(evolutions, 'triad'),
  longcurve: weaponColor(evolutions, 'longcurve'),
};
const styles = [
  { id: 'rank1', stage: 1, source: 'trigon' },
  { id: 'rank2', stage: 2, source: 'trigon' },
  { id: 'rank3', stage: 3, source: 'trigon' },
  { id: 'rank4', stage: 4, source: 'triad' },
  { id: 'secondary', stage: 4, source: 'triad', secondary: true },
  { id: 'longcurve', stage: 4, source: 'longcurve', long: true },
];
const declarations = [
  section(util, 'const lerp =', '\n') + '\n',
  section(util, 'const _rgbCache', 'function shade'),
  section(data, 'const MODULE_RARITIES', 'const MODULE_VARIANTS'),
  section(workshop, 'function trigonFrameColor', 'function workshopTrigonFrame'),
].join('\n');
vm.runInContext(declarations, context);
const layouts = vm.runInContext(`
  Object.fromEntries(${JSON.stringify(styles)}.map(({ id, stage, source, secondary, long }) => {
    const { blocks, traces } = trigonFrameLayout(stage, secondary, long);
    const color = trigonFrameColor(${JSON.stringify(colors)}[source], secondary, long);
    const palettes = Object.fromEntries(['unfitted', ...Object.keys(MODULE_RARITIES)].map(grade => {
      const tones = trigonFrameTones(color, secondary, long, grade);
      return [grade, { ...tones, color, edge: mixHex(tones.outline, '#657d94', 0.62),
        wake: mixHex(color, long ? '#fff1be' : '#87cfff', 0.49), trailCore: mixHex(color, '#ffffff', 0.55) }];
    }));
    return [id, { blocks, traces: traces.map(({ points, kind }) => ({ points, kind })), palettes }];
  }))
`, context);

const directory = path.join(root, 'ios/IskraIOS/Assets.xcassets/TrigonFlightGeometry.dataset');
const files = {
  'TrigonFlightGeometry.json': JSON.stringify(layouts) + '\n',
  'Contents.json': JSON.stringify({
    data: [{ filename: 'TrigonFlightGeometry.json', idiom: 'universal' }],
    info: { author: 'xcode', version: 1 }
  }, null, 2) + '\n',
};
if (process.argv.includes('--check')) {
  for (const [file, contents] of Object.entries(files)) {
    if (fs.readFileSync(path.join(directory, file), 'utf8') !== contents) throw new Error(`Stale ${file}`);
  }
} else {
  fs.mkdirSync(directory, { recursive: true });
  for (const [file, contents] of Object.entries(files)) fs.writeFileSync(path.join(directory, file), contents);
}
