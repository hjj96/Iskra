#!/usr/bin/env node
'use strict';

// Bake the light and solid faces into one retina sprite per collectible.
// The coordinate system is in battle points. Keep the opaque hatch over the
// 13 pt cache hit radius and project its footprint with the arena's Y scale.
const fs = require('node:fs');
const path = require('node:path');
const sharp = require('sharp');

const catalog = path.resolve(__dirname, '../IskraIOS/Assets.xcassets');
const hexagon = (r) => Array.from({length:6}, (_, i) => {
  const a = i * Math.PI / 3;
  return [r * Math.sin(a), r * Math.cos(a)].join(',');
}).join(' ');

function sprite(size, color, shape, strength = 0.6) {
  const r = size / 2;
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="${size*4}" height="${size*4}" viewBox="-${r} -${r} ${size} ${size}">
    <defs><radialGradient id="light">
      <stop stop-color="#ffffff"/>
      <stop offset=".21" stop-color="${color}" stop-opacity=".96"/>
      <stop offset=".49" stop-color="${color}" stop-opacity=".53"/>
      <stop offset=".78" stop-color="${color}" stop-opacity=".14"/>
      <stop offset="1" stop-color="${color}" stop-opacity="0"/>
    </radialGradient></defs>
    <circle r="${r}" fill="url(#light)" opacity="${strength}"/>
    <g stroke-linejoin="round" stroke-linecap="round">${shape}</g>
  </svg>`;
  return sharp(Buffer.from(svg)).png({compressionLevel:9}).toBuffer();
}

function core(gold) {
  const rim = gold ? '#ffe49a' : '#a0e8ff', light = gold ? '#ffa82d' : '#30c5ff';
  return sprite(gold ? 34 : 30, light, `
    <polygon points="${hexagon(10)}" fill="#19283d" stroke="${rim}" stroke-width="1.25"/>
    <polygon points="${hexagon(6.6)}" fill="${light}" fill-opacity=".4" stroke="${light}"/>
    <path d="M-8.6 0H-5.8M5.8 0H8.6" stroke="${rim}"/>
    <path fill="${rim}" d="${gold ? 'M0 -5L3.5 0L0 5L-3.5 0Z' : 'M-3.4 -2.6H3.4V-.8H-3.4Z'}"/>
    ${gold ? '<path d="M0 -4L3 0H0Z" fill="#fff"/>' : '<path d="M-3.4 .8H3.4V2.6H-3.4Z" fill="#d6faff"/>'}
  `);
}

async function exportFieldLoot(out = catalog, check = false) {
  const graphics = {
    'field-cache': sprite(40, '#55d6ff', `
      <ellipse cx="0" cy="2" rx="15" ry="8" fill="#02070e" opacity=".58"/>
      <path d="M-13 0L0 -7L13 0V3L5 7H-5L-13 3Z" fill="#101c2c" stroke="#698296" stroke-width=".8"/>
      <path d="M-13 -2L-5 -6H5L13 -2V1L5 5H-5L-13 1Z" fill="#3c526a" stroke="#b3cde0" stroke-width=".85"/>
      <path d="M-12 -1L-5 -5H5L0 -1Z" fill="#62788d"/>
      <path d="M-8 -.6L-4 -3H4L8 -.6L4 2H-4Z" fill="#112239" stroke="#83accc" stroke-width=".8"/>
      <path d="M-4 -.5H4" stroke="#60e9ff" stroke-width="1.8"/>
      <path d="M-2 -.75H2" stroke="#fff" stroke-width=".8"/>
      <path d="M-11 0L-6 2.6M11 0L6 2.6" stroke="#ffca70" stroke-width="1.3"/>
    `, .18),
    'pickup-experience': sprite(24, '#23e5ff', `
      <path fill="#21c3ea" stroke="#7cfaff" stroke-width=".85" d="M0 -5L3.25 0L0 5L-3.25 0Z"/>
      <path fill="#97ffff" d="M0 -5L3.25 0H0Z"/>
      <path fill="#56f8ff" d="M0 5L-3.25 0H0Z"/>
      <path fill="#fff" d="M0 -2L1.45 0L0 2L-1.45 0Z"/>
    `, .82),
    'pickup-repair': sprite(24, '#46ff9d', `
      <path d="M-2 -6H2V-2H6V2H2V6H-2V2H-6V-2H-2Z" fill="#32d88c" stroke="#9affc4"/>
      <path d="M0 -4.7V4.7M-4.7 0H4.7" stroke="#e0fff0" stroke-width="1.7"/>
    `),
    'pickup-scrap': sprite(22, '#ffb43d', `
      <polygon points="${Array.from({length:16}, (_, i) => {
        const a = i * Math.PI / 8, r = i%2 ? 4.3 : 6.6;
        return [r * Math.cos(a),r * Math.sin(a)].join(',');
      }).join(' ')}" fill="#8a481b" stroke="#ffc65b" stroke-width="1.2"/>
      <circle r="2" stroke="#fff2bb" fill="#ffb43d" stroke-width=".95"/>
    `, .46),
    'pickup-emp': sprite(28, '#ce79ff', `
      <path d="M-7 -6Q-12 0 -7 6M7 -6Q12 0 7 6" fill="none" stroke="#db98ff" stroke-width="1.2"/>
      <path d="M-4.8 -3.6Q-8 0 -4.8 3.6M4.8 -3.6Q8 0 4.8 3.6" fill="none" stroke="#f1d6ff" stroke-width="1.3"/>
      <path d="M0 -5L3.6 0L0 5L-3.6 0Z" fill="#af57eb" stroke="#f5cfff"/>
      <path d="M0 -4L3.2 0L0 1.4L-3.2 0Z" fill="#fff"/>
    `),
    'pickup-attractor': sprite(28, '#ff566b', `
      <path d="M-5 5V-2A5 5 0 0 1 5 -2V5" fill="none" stroke="#ff667a" stroke-width="3.2" stroke-linecap="butt"/>
      <path d="M-5 4V7M5 4V7" stroke="#87f6ff" stroke-width="3.2" stroke-linecap="butt"/>
      <path d="M-5 -.5V-2A5 5 0 0 1 5 -2V-.5" fill="none" stroke="#ffe0e4" stroke-width=".9"/>
    `),
    'pickup-freeze': sprite(28, '#52baff', `
      ${Array.from({length:6}, (_,i) => `<path transform="rotate(${i * 60})" d="M0 0V-8M-2 -6L0 -4L2 -6" fill="none" stroke="#bcf7ff" stroke-width="1.3"/>`).join('')}
      <circle r="1.8" fill="white"/>
    `),
    'pickup-supply': core(false),
    'pickup-trophy': core(true)
  };
  for (const [name, buffer] of Object.entries(graphics)) {
    const png = await buffer;
    const directory = path.join(out, name + '.imageset'), filename = name + '.png';
    const metadata = {images:[{filename, idiom:'universal'}], info:{author:'xcode', version:1}};
    const file = path.join(directory, filename), manifest = path.join(directory, 'Contents.json');
    if (check) {
      const expected = await sharp(png).raw().toBuffer();
      const actual = await sharp(file).raw().toBuffer();
      if (!expected.equals(actual) || JSON.parse(fs.readFileSync(manifest)).images[0].filename !== filename) {
        throw new Error('Stale field art: ' + name);
      }
    } else {
      fs.mkdirSync(directory, {recursive:true});
      fs.writeFileSync(file, png);
      fs.writeFileSync(manifest, JSON.stringify(metadata, null, 2) + '\n');
    }
  }
  console.log((check ? 'Verified ' : 'Exported ') + Object.keys(graphics).length + ' native field sprites');
}

if (require.main === module) {
  exportFieldLoot(catalog, process.argv.includes('--check')).catch(error => {
    console.error(error);
    process.exitCode = 1;
  });
}
module.exports = { exportFieldLoot };
