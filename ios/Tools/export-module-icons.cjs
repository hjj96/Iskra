#!/usr/bin/env node
'use strict';

// Native cards and HUD symbols are portraits of the same meshes as the workshop.
const { withLiveHeroExportPage } = require('./export-live-hero-mesh.cjs');
const fs = require('node:fs');
const path = require('node:path');
const output = process.env.ISKRA_MODULE_ICON_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');

function renderCards() {
  const pitch = VIEW_PITCH.front, sin = Math.sin(pitch), cos = Math.cos(pitch);
  const icons = {};

  function portrait(key, build, heading, part) {
    const robot = ROBOTS.find(item => item.id === build.base);
    const form = formFor(Object.values(build.parts).reduce((sum, item) => sum + item.rank, 0));
    const look = makeLook(robot, build.parts, form, 0);
    look.workshopFamily = null;
    look.workshopPath = 'A';
    const mounts = SLOTS.flatMap(slot => {
      const entry = build.slots[slot];
      return entry ? [{ id: entry.id, lvl: WORKSHOP_WEAPON_LEVELS[entry.stage - 1], slot, anim: {} }] : [];
    });
    const pose = robotPose(look, .96, { static: true, aim: heading, hd: heading, mounts });
    const mesh = buildRobot(look, pose);
    // The rear weapon carrier belongs to the opposite rail on the torso.
    // An isolated generator would otherwise show a floating block beside it.
    if (part === 'back') for (const primitive of mesh.prims) {
      if (primitive.hostSlot !== 'back') continue;
      for (let i = primitive.f0; i < primitive.f1; i++) mesh.F[i].hid = true;
    }
    const armSide = part === 'arms' ? 1 : 0;
    let left = Infinity, right = -Infinity, top = Infinity, bottom = -Infinity;
    for (const face of mesh.F) {
      if (face.hid || (part && face.g !== part) || (armSide && face.side !== armSide)) continue;
      for (const index of face.v) {
        const [x, y, z] = mesh.V[index];
        const py = -y * sin - (z - mesh.zc) * cos;
        left = Math.min(left, x); right = Math.max(right, x);
        top = Math.min(top, py); bottom = Math.max(bottom, py);
      }
    }
    const size = part ? 96 : 117;
    const inset = part ? 8 : 5;
    const scale = (size - 2 * inset) / Math.max(right - left, bottom - top);
    if (!Number.isFinite(scale) || scale <= 0) throw new Error('Empty model for ' + key);
    const ss = 3;
    const scratch = makeCanvas(size * ss, size * ss);
    const ctx = scratch.getContext('2d');
    ctx.translate(scratch.width / 2, scratch.height / 2);
    ctx.scale(scale * ss, scale * ss);
    ctx.translate(-(left + right) / 2, -(top + bottom) / 2);
    renderMesh(ctx, mesh, look.pal, 'front', { pitch, only: part, armSide, dpr: ss * (part ? 2.4 : 1.25) });

    const canvas = makeCanvas(size, size), dst = canvas.getContext('2d');
    dst.imageSmoothingQuality = 'high';
    dst.drawImage(scratch, 0, 0, size, size);
    const rgba = dst.getImageData(0, 0, size, size).data;
    let opaque = 0;
    for (let i = 3; i < rgba.length; i += 4) {
      const x = (i >> 2) % size, y = Math.floor((i >> 2) / size);
      if (rgba[i] >= 230) opaque++;
      if (rgba[i] > 80 && Math.min(x, y, size - x - 1, size - y - 1) < 2) {
        throw new Error('Clipped artwork for ' + key);
      }
    }
    if (opaque < 250) throw new Error('Unexpected alpha coverage for ' + key);
    icons[key] = canvas.toDataURL('image/png').split(',')[1];
  }

  for (const part of PART_ORDER) {
    const parts = startPartsFor(ROBOTS.find(r => r.id === 'iskra'));
    parts[part] = { rank: part === 'head' ? 0 : 2, branch: null };
    portrait('module-icon-' + part, { base: 'iskra', parts, slots: {} }, part === 'back' ? -1.1 : 1.02, part);
  }
  for (const { id, state } of WORKSHOP_READY_BUILDS) {
    portrait('ready-build-thumb-' + id, state, 1.02);
  }
  return icons;
}

async function run() {
  const icons = await withLiveHeroExportPage(tab => tab.evaluate(renderCards));
  for (const [key, png] of Object.entries(icons)) {
    const directory = path.join(output, key + '.imageset'), filename = key + '.png';
    fs.mkdirSync(directory, { recursive: true });
    fs.writeFileSync(path.join(directory, filename), Buffer.from(png, 'base64'));
    const contents = { images: [{ filename, idiom: 'universal' }], info: { author: 'xcode', version: 1 } };
    fs.writeFileSync(path.join(directory, 'Contents.json'), JSON.stringify(contents, null, 2) + '\n');
  }
  console.log('Exported ' + Object.keys(icons).length + ' native chassis and build thumbnails');
}

run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
