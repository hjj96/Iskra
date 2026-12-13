#!/usr/bin/env node
'use strict';

// Draw the paired final profiles at the same scale and heading on the original
// Iskra. Pick the view that best reveals their authored differences at card size.
const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');
const sharp = require('sharp');

const source = path.resolve(__dirname, '../../iskra');
const assets = process.env.ISKRA_FORM_TREE_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');
const info = { author: 'xcode', version: 1 };

function renderFormTree(family) {
  const size = 144, sampleSize = 48, margin = 8, form = 4;
  const robot = ROBOTS.find(value => value.id === 'iskra');
  const parts = startPartsFor(robot);
  const requirements = workshopFamilyRequirements(family);
  for (const { part, branch, rank } of requirements) parts[part] = { rank, branch };
  // The atlas shows an attainable Omega build. Equalize the ranks while
  // retaining the two branches that identify this family.
  const threshold = FORMS[form].at;
  const ranks = () => Object.values(parts).reduce((sum, item) => sum + item.rank, 0);
  while (ranks() < threshold) {
    const part = PART_ORDER.filter(id => parts[id].rank < 5).sort((a, b) => parts[a].rank - parts[b].rank)[0];
    const rank = parts[part].rank + 1;
    parts[part] = { rank, branch: rank < 3 ? null : parts[part].branch || Object.keys(activePartBranches(part))[0] };
  }
  if (formFor(ranks()) !== form) throw new Error(`Invalid final form for ${family}`);
  const pitch = VIEW_PITCH.front, sine = Math.sin(pitch), cosine = Math.cos(pitch);

  function models(heading) {
    return ['A', 'B'].map(profile => {
      const look = makeLook(robot, parts, form, 0);
      look.workshopFamily = family;
      look.workshopPath = profile;
      const yaw = -heading * Math.PI / 4;
      const pose = robotPose(look, 0.19, { static: true, aim: yaw, hd: yaw, mounts: [] });
      const mesh = buildRobot(look, pose);
      mesh.zc = 0;
      if (!mesh.prims.some(piece => piece.formTrim)) throw new Error(`No ${family} ${profile} trim`);
      return { mesh, palette: look.pal };
    });
  }

  function capture(pair) {
    let left = Infinity, top = Infinity, right = -Infinity, bottom = -Infinity;
    for (const { mesh } of pair) for (const [x, y, z] of mesh.V) {
      const py = -y * sine - z * cosine;
      left = Math.min(left, x); right = Math.max(right, x);
      top = Math.min(top, py); bottom = Math.max(bottom, py);
    }
    const scale = (size - margin * 2) / Math.max(right - left, bottom - top);
    const x = (size - (left + right) * scale) / 2, y = (size - (top + bottom) * scale) / 2;
    return pair.map(({ mesh, palette }) => {
      const canvas = makeCanvas(size, size), context = canvas.getContext('2d');
      context.setTransform(scale, 0, 0, scale, x, y);
      renderMesh(context, mesh, palette, 'front', { pitch, dpr: 3 });
      return canvas;
    });
  }

  function pairDifference(images) {
    const reduced = images.map(image => {
      const canvas = makeCanvas(sampleSize, sampleSize), context = canvas.getContext('2d');
      context.drawImage(image, 0, 0, sampleSize, sampleSize);
      return context.getImageData(0, 0, sampleSize, sampleSize).data;
    });
    let difference = 0;
    for (let index = 0; index < reduced[0].length; index += 4) {
      const alphaA = reduced[0][index + 3] / 255, alphaB = reduced[1][index + 3] / 255;
      for (let channel = 0; channel < 3; channel++) {
        difference += Math.abs(reduced[0][index + channel] * alphaA - reduced[1][index + channel] * alphaB);
      }
    }
    return difference / (sampleSize * sampleSize * 3);
  }

  let best;
  for (const heading of [7, 1, 3, 5]) {
    const images = capture(models(heading));
    const difference = pairDifference(images);
    // Prefer a view of the visor when the two angles expose comparable detail.
    const score = heading === 7 || heading === 1 ? difference * 1.15 : difference;
    if (!best || score > best.score) best = { images, heading, difference, score };
  }
  if (best.difference < 0.9) throw new Error(`Indistinct ${family} profile silhouettes`);
  return { heading: best.heading, difference: best.difference,
    images: best.images.map(canvas => canvas.toDataURL('image/png').split(',')[1]) };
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
    const families = await page.evaluate(() => Object.keys(WORKSHOP_FORM_CATALOG));
    if (families.length !== 11) throw new Error('Expected all eleven source form families');
    for (const family of families) {
      const { heading, difference, images } = await page.evaluate(renderFormTree, family);
      for (const [index, raw] of images.entries()) {
        const name = `form-tree-${family}-${index === 0 ? 'A' : 'B'}`;
        const directory = path.join(assets, `${name}.imageset`), filename = `${name}.png`;
        fs.mkdirSync(directory, { recursive: true });
        const png = Buffer.from(raw, 'base64');
        const optimized = await sharp(png).png({ compressionLevel: 9, adaptiveFiltering: true }).toBuffer();
        fs.writeFileSync(path.join(directory, filename), optimized.length < png.length ? optimized : png);
        fs.writeFileSync(path.join(directory, 'Contents.json'), `${JSON.stringify({ images: [{ filename, idiom: 'universal' }], info }, null, 2)}\n`);
      }
      console.log(`${family}: heading ${heading}, contrast ${difference.toFixed(2)}`);
    }
  } finally {
    await browser.close();
  }
}

run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
