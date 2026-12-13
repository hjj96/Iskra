#!/usr/bin/env node
'use strict';

const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');

const web = path.resolve(__dirname, '../../iskra');
const catalog = process.env.ISKRA_LIVE_ENEMY_MESH_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');

// Run after loading the game's renderer scripts. Keep each mesh in the local coordinates
// of its web authoring rig so SpriteKit can draw it from any heading.
function exportLiveEnemyMesh() {
  const pitch = VIEW_PITCH.front;
  const heading = -Math.PI / 2;
  const rounded = value => Math.round(value * 10000) / 10000;
  const point = values => values.map(rounded);

  function edgeTriples(face, faceIndices) {
    if (!face.edges) {
      return face.v.flatMap((vertex, index) => [vertex, face.v[(index + 1) % face.v.length], -1]);
    }
    return [...face.edges.flatMap(([a, b]) => [a, b, -1]), ...face.cond.flatMap(([a, b, other]) => {
      const adjacent = faceIndices.get(other.index);
      return [a, b, adjacent === undefined ? -1 : -adjacent - 3];
    })];
  }

  function listDecals(mesh, faceIndices, projectionCenter) {
    const attached = mesh.F.filter(face => !face.hid && !face.nodec).flatMap(face =>
      (face.dec || []).map(decal => ({ decal, face: faceIndices.get(face.index) })));
    const center = ((mesh.lift || 0) + projectionCenter) * Math.sin(pitch);
    const free = mesh.O.filter(decal => !decal.hid).map(decal => {
      const ref = decal.c || decal.p || decal.a;
      const depth = ref ? -ref[1] * Math.cos(pitch) + ref[2] * Math.sin(pitch) : 0;
      const under = decal.under || (decal.k === 'ring' || decal.auto) && depth < center;
      return { decal, face: under ? -2 : -1 };
    });
    return [...attached, ...free];
  }

  function decalPoints(decal) {
    switch (decal.k) {
    case 'line': return [decal.a, decal.b];
    case 'glow': return [decal.p];
    case 'inlay':
    case 'ring': return decal.pts;
    default: throw new Error(`Unsupported live enemy decal ${decal.k}`);
    }
  }

  function buildAsset(id, sector, pose) {
    const definition = ENEMIES[id];
    const source = EM[id];
    const referenceRadius = definition.r;
    const projectionCenter = eModelDim(id).zc;
    const pal = enemyPal(sector.pal, definition.acc, false);
    const meshFor = (phase, movement) => eModelMesh(id, referenceRadius, heading,
      { ph: phase, mv: movement, t: 0, pal, pose }, 0);
    const idleMesh = meshFor(0, 0);
    // The charger's short, bent legs rotate their linkage faster than the other walkers.
    const stepCount = id === 'charger' ? 48 : 12;
    const phaseMeshes = pose === 'walk'
      ? Array.from({ length: stepCount }, (_, index) => meshFor(index / stepCount, 1))
      : [meshFor(0, 1)];
    const visibleFaces = idleMesh.F.filter(face => !face.hid);
    // The live target-lock marker attaches to the same solid as the air-raid body.
    const hullIndex = source.floorShadow ? visibleFaces.find(face => face.tone === 'p')?.pi : undefined;
    if (source.floorShadow && hullIndex === undefined) throw new Error(`${id} is missing the aircraft armor primitive`);
    const faceIndices = new Map(visibleFaces.map((face, index) => [face.index, index]));
    const materials = [], materialIndices = new Map();
    function material(colors) {
      const identity = colors.join('|');
      if (!materialIndices.has(identity)) {
        materialIndices.set(identity, materials.length);
        materials.push(colors);
      }
      return materialIndices.get(identity);
    }
    const faces = visibleFaces.map(face => {
      const recessed = face.tone === 'd' || face.tone === 'r';
      const contour = face.signalColor || (face.tone === 'a' ? pal.ag : recessed ? pal.ls : pal.ln);
      const tint = face.signalColor ? Array(16).fill(face.signalColor) : pal.FS[face.tone] || pal.FS.m;
      return { indices: face.v, group: 'upper', material: material(tint), contour, crease: contour,
        edges: edgeTriples(face, faceIndices) };
    });
    const referenceDecals = listDecals(idleMesh, faceIndices, projectionCenter);
    let nextPoint = idleMesh.V.length;
    const decals = referenceDecals.map(({ decal, face }) => {
      const entry = {
        kind: decal.k, face, group: 'upper', color: decal.col || '#ffffff',
        points: decalPoints(decal).map(() => nextPoint++),
        alpha: decal.al ?? decal.reveal ?? 1, width: decal.w || 0, radius: decal.r || 0,
      };
      if (face < 0 && decal.k === 'glow' && decal.auto && !decal.under) entry.automaticDepth = true;
      return entry;
    });

    function frame(mesh) {
      if (mesh.V.length !== idleMesh.V.length || mesh.F.length !== idleMesh.F.length || mesh.F.some((face, index) => {
        const base = idleMesh.F[index];
        return Boolean(face.hid) !== Boolean(base.hid) || face.tone !== base.tone || face.signalColor !== base.signalColor ||
          face.v.length !== base.v.length || face.v.some((vertex, offset) => vertex !== base.v[offset]);
      })) throw new Error(`${sector.id}/${id}/${pose} changes face topology or materials between sampled poses`);

      const entries = listDecals(mesh, faceIndices, projectionCenter);
      if (entries.length !== decals.length) throw new Error(`${sector.id}/${id}/${pose} changes decal count`);
      const vertices = mesh.V.map(point), decalAlpha = [], decalRadius = [];
      for (const [index, { decal, face }] of entries.entries()) {
        const base = referenceDecals[index];
        const points = decalPoints(decal);
        // An automatic decal may cross the camera plane as the rig moves. The owning face, if any,
        // and its shape still have to match the base frame for interpolation.
        if (decal.k !== base.decal.k || decal.col !== base.decal.col || points.length !== decals[index].points.length ||
            ((face >= 0 || base.face >= 0) && face !== base.face)) {
          throw new Error(`${sector.id}/${id}/${pose} changes decal topology or materials at ${index}`);
        }
        vertices.push(...points.map(point));
        decalAlpha.push(rounded(decal.al ?? decal.reveal ?? 1));
        decalRadius.push(rounded(decal.r || 0));
      }
      const sockets = Object.fromEntries(Object.entries(mesh.anchors).map(([name, anchor]) => [name, point(anchor.p)]));
      if (hullIndex !== undefined) sockets.hull = point(mesh.prims[hullIndex].c);
      return { vertices, sockets, decalAlpha, decalRadius };
    }

    const idle = frame(idleMesh);
    return { pitch, light: LIGHT, referenceRadius, framePeriod: source.frames / source.fps,
      floorShadow: Boolean(source.floorShadow), projectionCenter,
      model: { scale: 1, materials, faces, decals, idle, walk: phaseMeshes.map(frame), fire: idle } };
  }

  const assets = {};
  for (const entry of SECTORS) {
    const sector = campaignSector(entry);
    for (const [id, source] of Object.entries(EM)) {
      if (ENEMIES[id].prop) continue;
      for (const pose of source.poses || ['walk']) {
        // The native simulation has no nest-opening presentation state yet.
        if (id === 'nest' && pose === 'open') continue;
        const name = `${sector.id}-${id}${pose === 'walk' ? '' : `-${pose}`}`;
        assets[name] = buildAsset(id, sector, pose);
      }
    }
  }
  return assets;
}

async function run() {
  const html = fs.readFileSync(path.join(web, 'index.html'), 'utf8');
  const scripts = [...html.matchAll(/<script src="([^"]+\.js)"><\/script>/g)]
    .map(match => match[1]).filter(script => script !== 'js/main.js');
  if (!scripts.length) throw new Error('Missing source renderer scripts');
  const browser = await chromium.launch({ executablePath: process.env.ISKRA_CHROMIUM,
    args: ['--disable-background-networking'] });
  try {
    const page = await browser.newPage();
    const errors = [];
    page.on('pageerror', error => errors.push(error.message));
    await page.route('**/*', route => route.abort());
    for (const script of scripts) await page.addScriptTag({ path: path.join(web, script) });
    if (errors.length) throw new Error(errors.join('\n'));
    const assets = await page.evaluate(exportLiveEnemyMesh);
    const filename = 'LiveEnemyMesh.json';
    const contents = JSON.stringify({
      data: [{ filename, idiom: 'universal' }], info: { author: 'xcode', version: 1 },
    }, null, 2) + '\n';
    for (const [key, asset] of Object.entries(assets)) {
      const output = path.join(catalog, `LiveEnemyMesh-${key}.dataset`);
      fs.mkdirSync(output, { recursive: true });
      fs.writeFileSync(path.join(output, filename), JSON.stringify(asset));
      fs.writeFileSync(path.join(output, 'Contents.json'), contents);
    }
    console.log(`Exported ${Object.keys(assets).length} live enemy meshes to ${catalog}`);
  } finally {
    await browser.close();
  }
}

if (require.main === module) run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});

module.exports = { exportLiveEnemyMesh };
