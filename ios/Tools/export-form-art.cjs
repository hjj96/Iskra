#!/usr/bin/env node
'use strict';

// Rasterize only the authored v34 form trim. The live chassis renderer seats
// these transparent layers above the installed lower frame and equipment.
const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');
const sharp = require('sharp');

const source = path.resolve(__dirname, '../../iskra');
const assets = process.env.ISKRA_FORM_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');
const info = { author: 'xcode', version: 1 };
const robots = ['iskra', 'osa', 'razryad', 'goliath', 'pepel', 'omega'];

function renderFormTrims([robotID, heading]) {
  const robot = ROBOTS.find(value => value.id === robotID);
  const headingAngle = -heading * Math.PI / 4;
  const pitch = VIEW_PITCH.front;
  const sine = Math.sin(pitch), cosine = Math.cos(pitch);
  const pixelsPerPoint = 3;
  const images = {}, frames = {}, depths = {};
  const round = number => Math.round(number * 1e6) / 1e6;

  function partsFor(family, form) {
    const parts = startPartsFor(robot);
    for (const { part, branch, rank } of workshopFamilyRequirements(family)) parts[part] = { rank, branch };
    // Reach the source threshold without replacing the family pair.
    let total = Object.values(parts).reduce((sum, part) => sum + part.rank, 0);
    while (total < [0, 4, 9, 15, 22][form]) {
      const part = PART_ORDER.filter(id => parts[id].rank < 5).sort((a, b) => parts[a].rank - parts[b].rank)[0];
      const rank = parts[part].rank + 1;
      parts[part] = { rank, branch: rank < 3 ? null : parts[part].branch || Object.keys(activePartBranches(part))[0] };
      total++;
    }
    return parts;
  }

  function capture(family, form, profile, centerRail = false) {
    const parts = partsFor(family, form);
    const look = makeLook(robot, parts, form, 0);
    look.workshopFamily = family === 'base' ? null : family;
    look.workshopPath = profile;
    const mounts = centerRail ? [['shR', 'missiles'], ['shL', 'arc'], ['back', 'rail']].map(([slot, id]) =>
      ({ id, slot, lvl: 1, st: {}, t: 0.2, anim: {} })) : [];
    const pose = robotPose(look, 0.19, { static: true, aim: headingAngle, hd: headingAngle, mounts });
    const mesh = buildRobot(look, pose);
    const primitives = mesh.prims.filter(primitive => primitive.formTrim);
    if (!primitives.length) throw new Error(`Missing ${family} ${form} ${profile}`);
    // Form growth is applied once by the sprite compositor. Keep the
    // prototype's own build scale in the source projection.
    const worldScale = robotK(look, 'front') / FORMS[form].scale;
    const scale = worldScale * pixelsPerPoint;
    let left = Infinity, top = Infinity, right = -Infinity, bottom = -Infinity;
    for (const primitive of primitives) {
      for (let index = primitive.v0; index < primitive.v1; index++) {
        const [x, y, z] = mesh.V[index];
        const px = scale * x, py = -scale * (y * sine + z * cosine);
        left = Math.min(left, px); right = Math.max(right, px);
        top = Math.min(top, py); bottom = Math.max(bottom, py);
      }
    }
    left = Math.floor(left) - 8; right = Math.ceil(right) + 8;
    top = Math.floor(top) - 8; bottom = Math.ceil(bottom) + 8;
    const canvas = makeCanvas(right - left, bottom - top);
    const context = canvas.getContext('2d');
    for (const face of mesh.F) if (!mesh.prims[face.pi]?.formTrim) face.hid = true;
    for (const decal of mesh.O) if (!mesh.prims[decal.pi]?.formTrim) decal.hid = true;
    mesh.zc = 0;
    context.setTransform(scale, 0, 0, scale, -left, -top);
    renderMesh(context, mesh, look.pal, 'front', { pitch, dpr: pixelsPerPoint });
    const alpha = context.getImageData(0, 0, canvas.width, canvas.height).data;
    let minX = canvas.width, minY = canvas.height, maxX = -1, maxY = -1;
    for (let y = 0; y < canvas.height; y++) for (let x = 0; x < canvas.width; x++) {
      if (alpha[(y * canvas.width + x) * 4 + 3] < 5) continue;
      if (x === 0 || y === 0 || x === canvas.width - 1 || y === canvas.height - 1) throw new Error(`Clipped ${family}`);
      minX = Math.min(minX, x); maxX = Math.max(maxX, x);
      minY = Math.min(minY, y); maxY = Math.max(maxY, y);
    }
    if (maxX < minX || maxY < minY) throw new Error(`Unpainted ${family}`);
    minX -= 2;
    minY -= 2;
    const width = maxX - minX + 3, height = maxY - minY + 3;
    const image = makeCanvas(width, height);
    image.getContext('2d').drawImage(canvas, minX, minY, width, height, 0, 0, width, height);
    const key = `form-trim-${robotID}-${family}-${form}-${profile}-${heading}${centerRail ? '-center-rail' : ''}`;
    images[key] = image.toDataURL('image/png').split(',')[1];
    // The fitted chassis supplies its own lift when the layer is seated.
    const liftPixels = (mesh.lift || 0) * cosine * scale;
    frames[key] = [width / pixelsPerPoint, height / pixelsPerPoint,
      -(left + minX) / width, (top + minY + height + liftPixels) / height].map(round);
    const depth = primitives.reduce((sum, { c }) => sum - c[1] * cosine + c[2] * sine, 0) / primitives.length;
    depths[key] = [round(depth - (mesh.lift || 0) * sine)];
  }

  for (const family of ['base', ...Object.keys(WORKSHOP_FORM_CATALOG)]) {
    for (const form of [2, 3, 4]) {
      for (const profile of form === 2 || family === 'base' ? ['A'] : ['A', 'B']) capture(family, form, profile);
    }
  }
  capture('mirror', 4, 'A', true);
  return { images, frames, depths };
}

function writeJSON(filename, value) { fs.writeFileSync(filename, JSON.stringify(value, null, 2) + '\n'); }

async function run() {
  const html = fs.readFileSync(path.join(source, 'index.html'), 'utf8');
  const scripts = [...html.matchAll(/<script src="([^\"]+\.js)"><\/script>/g)]
    .map(match => match[1]).filter(script => script !== 'js/main.js');
  const browser = await chromium.launch({ executablePath: process.env.ISKRA_CHROMIUM,
    args: ['--disable-background-networking'] });
  const metadata = { FormFrames: {}, FormDepths: {} };
  let count = 0;
  try {
    const page = await browser.newPage();
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    await page.route('**/*', route => route.abort());
    for (const script of scripts) await page.addScriptTag({ path: path.join(source, script) });
    if (errors.length) throw new Error(errors.join('\n'));
    const chosen = process.argv.includes('--iskra-only') ? robots.slice(0, 1) : robots;
    for (const robot of chosen) {
      for (let heading = 0; heading < 8; heading++) {
        const { images, frames, depths } = await page.evaluate(renderFormTrims, [robot, heading]);
        Object.assign(metadata.FormFrames, frames);
        Object.assign(metadata.FormDepths, depths);
        await Promise.all(Object.entries(images).map(async ([name, encoded]) => {
          const directory = path.join(assets, `${name}.imageset`), filename = `${name}.png`;
          fs.mkdirSync(directory, { recursive: true });
          const png = Buffer.from(encoded, 'base64');
          const packed = await sharp(png).png({ compressionLevel: 9, adaptiveFiltering: true }).toBuffer();
          fs.writeFileSync(path.join(directory, filename), packed.length < png.length ? packed : png);
          writeJSON(path.join(directory, 'Contents.json'), { images: [{ filename, idiom: 'universal' }], info });
          count++;
        }));
      }
      console.log(`Rendered form trim for ${robot}`);
    }
  } finally {
    await browser.close();
  }
  for (const [name, values] of Object.entries(metadata)) {
    const directory = path.join(assets, `${name}.dataset`), filename = `${name}.json`;
    fs.mkdirSync(directory, { recursive: true });
    writeJSON(path.join(directory, 'Contents.json'), { data: [{ filename, idiom: 'universal' }], info });
    writeJSON(path.join(directory, filename), values);
  }
  console.log(`Exported ${count} form trims`);
}

if (require.main === module) run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
