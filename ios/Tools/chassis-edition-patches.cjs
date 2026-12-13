'use strict';

const fs = require('node:fs/promises');
const path = require('node:path');
const sharp = require('sharp');
const { PNG } = require('pngjs');

const atlasEdge = 1024;
const gutter = 1;
const pixelsPerPoint = 3;
const rarityNames = ['rare', 'epic', 'legendary'];
const info = { author: 'xcode', version: 1 };

function imageBox(frame, image) {
  if (!Array.isArray(frame) || frame.length !== 4 || !frame.every(Number.isFinite)) return null;
  const [width, height, anchorX, anchorY] = frame;
  if (Math.round(width * pixelsPerPoint) !== image.width || Math.round(height * pixelsPerPoint) !== image.height) return null;
  const x = Math.round(-anchorX * image.width);
  const y = Math.round(anchorY * image.height - image.height);
  return { x, y, width: image.width, height: image.height };
}

function rgbaAt(image, box, x, y) {
  const column = x - box.x;
  const row = y - box.y;
  if (column < 0 || column >= box.width || row < 0 || row >= box.height) return 0;
  const rgba = image.data.readUInt32LE((row * box.width + column) * 4);
  return rgba & 0xFF000000 ? rgba : 0;
}

function compareBaseline(base, actual, box) {
  if (!box || base.width !== actual.width || base.height !== actual.height) return { matches: false };
  if (base.data.equals(actual.data)) return { matches: true };
  let driftPixel;
  for (let index = 0; index < base.data.length; index += 4) {
    const alpha = base.data[index + 3];
    const actualAlpha = actual.data[index + 3];
    if (alpha === 0 && actualAlpha === 0) continue;
    const channelDeltas = [0, 1, 2, 3].map(channel => Math.abs(base.data[index + channel] - actual.data[index + channel]));
    const maxDelta = Math.max(...channelDeltas);
    if (maxDelta === 0) continue;
    // Chromium can round a single translucent edge pixel differently between captures.
    if (driftPixel || maxDelta > 2 || alpha === 0 || alpha === 255 || actualAlpha === 0 || actualAlpha === 255) {
      return { matches: false };
    }
    const pixel = index / 4;
    driftPixel = { x: box.x + pixel % box.width, y: box.y + Math.floor(pixel / box.width), color: actual.data.readUInt32LE(index) };
  }
  return { matches: true, driftPixel };
}

function diffBox(base, baseBox, painted, paintedBox) {
  const unionLeft = Math.min(baseBox.x, paintedBox.x);
  const unionTop = Math.min(baseBox.y, paintedBox.y);
  const unionRight = Math.max(baseBox.x + baseBox.width, paintedBox.x + paintedBox.width);
  const unionBottom = Math.max(baseBox.y + baseBox.height, paintedBox.y + paintedBox.height);
  let left = unionRight, top = unionBottom, right = unionLeft, bottom = unionTop;
  for (let y = unionTop; y < unionBottom; y++) {
    for (let x = unionLeft; x < unionRight; x++) {
      if (rgbaAt(base, baseBox, x, y) === rgbaAt(painted, paintedBox, x, y)) continue;
      left = Math.min(left, x);
      top = Math.min(top, y);
      right = Math.max(right, x + 1);
      bottom = Math.max(bottom, y + 1);
    }
  }
  return right > left ? { x: left, y: top, width: right - left, height: bottom - top } : null;
}

function patchPixels(painted, paintedBox, rect, driftPixel) {
  const output = Buffer.alloc(rect.width * rect.height * 4);
  for (let y = 0; y < rect.height; y++) {
    for (let x = 0; x < rect.width; x++) {
      const color = rgbaAt(painted, paintedBox, rect.x + x, rect.y + y);
      output.writeUInt32LE(color, (y * rect.width + x) * 4);
    }
  }
  if (driftPixel) {
    const x = driftPixel.x - rect.x;
    const y = driftPixel.y - rect.y;
    if (x >= 0 && x < rect.width && y >= 0 && y < rect.height) {
      output.writeUInt32LE(driftPixel.color, (y * rect.width + x) * 4);
    }
  }
  return output;
}

function makePages(patches) {
  const pages = [];
  for (const patch of patches) {
    const width = patch.entry.width + 2 * gutter;
    const height = patch.entry.height + 2 * gutter;
    let page = pages[pages.length - 1];
    let shelf = page?.shelves.find(candidate => candidate.height >= height && candidate.nextX + width <= atlasEdge);
    if (!shelf) {
      if (!page || page.height + height > atlasEdge) {
        page = { width: 0, height: 0, patches: [], shelves: [] };
        pages.push(page);
      }
      shelf = { y: page.height, height, nextX: 0 };
      page.height += height;
      page.shelves.push(shelf);
    }
    patch.entry.x = shelf.nextX + gutter;
    patch.entry.y = shelf.y + gutter;
    shelf.nextX += width;
    page.width = Math.max(page.width, shelf.nextX);
    page.patches.push(patch);
  }
  return pages;
}

async function writePage(page, outputCatalog, atlas) {
  const pixels = Buffer.alloc(page.width * page.height * 4);
  for (const { entry, pixels: patch } of page.patches) {
    entry.atlas = atlas;
    const rowBytes = entry.width * 4;
    for (let row = 0; row < entry.height; row++) {
      patch.copy(pixels, ((entry.y + row) * page.width + entry.x) * 4, row * rowBytes, (row + 1) * rowBytes);
    }
  }
  const encoded = await sharp(pixels, { raw: { width: page.width, height: page.height, channels: 4 } })
    .png({ compressionLevel: 9, adaptiveFiltering: true }).toBuffer();
  const directory = path.join(outputCatalog, atlas + '.imageset');
  const filename = atlas + '.png';
  await fs.mkdir(directory, { recursive: true });
  await Promise.all([
    fs.writeFile(path.join(directory, filename), encoded),
    fs.writeFile(path.join(directory, 'Contents.json'), `${JSON.stringify({ images: [{ filename, idiom: 'universal' }], info }, null, 2)}\n`),
  ]);
  return encoded.length;
}

async function readInstalledFrame(actualCatalog, key) {
  try {
    return PNG.sync.read(await fs.readFile(path.join(actualCatalog, key + '.imageset', key + '.png')));
  } catch (error) {
    if (error.code === 'ENOENT') return null;
    throw error;
  }
}

async function packEditionViews(views, actualCatalog, outputCatalog, groupTag) {
  if (typeof groupTag !== 'string' || !/^[a-zA-Z0-9_-]+$/.test(groupTag)) throw new Error('Invalid edition atlas group tag');
  const byRarity = Object.fromEntries(views.map(view => [view.rarity, view]));
  const standard = byRarity.standard;
  if (!standard) throw new Error('Edition patch export requires the original standard render');
  const registry = {};
  const diagnostics = { bases: 0, patchCount: 0, noopCount: 0, atlasCount: 0, packedBytes: 0, baselineRoundingCount: 0,
    missing: [], mismatch: [], overflow: [], oversize: [] };
  const patches = [];

  for (const key of Object.keys(standard.images).sort()) {
    diagnostics.bases++;
    const actual = await readInstalledFrame(actualCatalog, key);
    if (!actual) { diagnostics.missing.push(key); continue; }
    const base = PNG.sync.read(Buffer.from(standard.images[key], 'base64'));
    const baseBox = imageBox(standard.frames[key], base);
    const { matches, driftPixel } = compareBaseline(base, actual, baseBox);
    if (!matches) {
      diagnostics.mismatch.push({ key, source: [base.width, base.height], installed: [actual.width, actual.height] });
      continue;
    }
    if (driftPixel) diagnostics.baselineRoundingCount++;
    for (const rarity of rarityNames) {
      const variant = byRarity[rarity];
      const image = variant?.images[key];
      if (!image) continue;
      const id = key + '#' + rarity;
      const painted = PNG.sync.read(Buffer.from(image, 'base64'));
      const paintedBox = imageBox(variant.frames[key], painted);
      if (!paintedBox) {
        diagnostics.mismatch.push({ key: id, reason: 'Painted crop and frame metadata differ' });
        continue;
      }
      if (driftPixel && rgbaAt(base, baseBox, driftPixel.x, driftPixel.y) !== rgbaAt(painted, paintedBox, driftPixel.x, driftPixel.y)) {
        diagnostics.mismatch.push({ key: id, reason: 'Edition changes the baseline rounding pixel' });
        continue;
      }
      const rect = diffBox(base, baseBox, painted, paintedBox);
      const entry = { atlas: '', x: 0, y: 0, width: 0, height: 0, offsetX: 0, offsetY: 0,
        baseWidth: baseBox.width, baseHeight: baseBox.height };
      if (!rect) {
        registry[id] = entry;
        diagnostics.noopCount++;
        continue;
      }
      const offsetX = rect.x - baseBox.x;
      const offsetY = rect.y - baseBox.y;
      if (offsetX < 0 || offsetY < 0 || offsetX + rect.width > baseBox.width || offsetY + rect.height > baseBox.height) {
        diagnostics.overflow.push({ key: id, offsetX, offsetY, width: rect.width, height: rect.height,
          baseWidth: baseBox.width, baseHeight: baseBox.height });
        continue;
      }
      if (rect.width + 2 * gutter > atlasEdge || rect.height + 2 * gutter > atlasEdge) {
        diagnostics.oversize.push({ key: id, width: rect.width, height: rect.height });
        continue;
      }
      Object.assign(entry, { width: rect.width, height: rect.height, offsetX, offsetY });
      registry[id] = entry;
      patches.push({ id, entry, pixels: patchPixels(painted, paintedBox, rect, driftPixel) });
    }
  }

  patches.sort((a, b) => b.entry.height - a.entry.height || b.entry.width - a.entry.width
    || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
  const pages = makePages(patches);
  for (const [index, page] of pages.entries()) {
    diagnostics.packedBytes += await writePage(page, outputCatalog, `chassis-edition-${groupTag}-${index}`);
  }
  diagnostics.patchCount = patches.length;
  diagnostics.atlasCount = pages.length;
  return { registry, diagnostics };
}

module.exports = { packEditionViews };
