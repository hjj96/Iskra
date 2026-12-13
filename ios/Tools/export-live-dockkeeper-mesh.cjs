#!/usr/bin/env node
'use strict';

const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');

const web = path.resolve(__dirname, '../../iskra');
const catalog = process.env.ISKRA_LIVE_DOCKKEEPER_MESH_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');

function exportLiveDockkeeperMesh() {
  const id = 'dockkeeper';
  const round = value => Math.round(value * 1000000) / 1000000;
  const point = coordinates => coordinates.map(round);
  const indices = (first, last) => Array.from({ length: last - first }, (_, index) => index + first);

  function faceEdges(face) {
    if (face.edges) {
      return [...face.edges.flatMap(([a, b]) => [a, b, -1]),
        ...face.cond.flatMap(([a, b, other]) => [a, b, -other.index - 3])];
    }
    return face.v.flatMap((vertex, index) => [vertex, face.v[(index + 1) % face.v.length], -1]);
  }

  function build(region, campaignEncounter) {
    const pal = encounterBossPal({ bid: id, campaignEncounter }, region);
    function sample(press, side, expose) {
      const mesh = new Mesh();
      BOSS_M.dockkeeper(mesh, { sector: campaignEncounter && region.id,
        accent: campaignEncounter?.signature?.accent, press, side, expose, closed: false });
      return mesh;
    }

    const neutral = sample(0, 0, 0), opened = sample(0, 0, 1);
    const pressed = [-1, 0, 1].map(side => sample(1, side, 0));
    function changedSignal(mesh) {
      const changed = mesh.F.filter(face => face.signalColor !== neutral.F[face.index]?.signalColor);
      if (changed.length !== 1) throw new Error('Dockkeeper must change exactly one authored signal for this track');
      return changed[0];
    }
    const drive = changedSignal(opened);
    const hoistFaces = [changedSignal(pressed[0]).index, changedSignal(pressed[2]).index];

    const materials = [], materialIndices = new Map();
    function material(colors) {
      const key = colors.join('|');
      if (!materialIndices.has(key)) {
        materialIndices.set(key, materials.length);
        materials.push(colors);
      }
      return materialIndices.get(key);
    }
    const faces = neutral.F.map(face => {
      const recessed = face.tone === 'd' || face.tone === 'r';
      const contour = face.signalColor || (face.tone === 'a' ? pal.ag : recessed ? pal.ls : pal.ln);
      const colors = face.signalColor ? Array(16).fill(face.signalColor) : pal.FS[face.tone] || pal.FS.m;
      return { indices: face.v, group: 'upper', material: material(colors), contour, crease: contour, edges: faceEdges(face) };
    });

    const attached = opened.F.flatMap(face => (face.dec || []).map((decal, index) => ({ face, decal, index })));
    let nextPoint = neutral.V.length;
    const decals = attached.map(({ face, decal }) => {
      if (decal.k !== 'line') throw new Error(`Unsupported Dockkeeper decal ${decal.k}`);
      const entry = { kind: decal.k, face: face.index, group: 'upper', color: decal.col,
        points: [nextPoint++, nextPoint++], alpha: decal.al ?? 1, width: decal.w, radius: 0 };
      if (face.index === drive.index) entry.role = 'dockDriveLine';
      return entry;
    });

    function frame(mesh) {
      if (mesh.O.length || mesh.V.length !== neutral.V.length || mesh.F.length !== neutral.F.length ||
          mesh.prims.length !== neutral.prims.length || mesh.F.some((face, index) => {
            const base = neutral.F[index];
            return face.hid || base.tone !== face.tone || base.v.length !== face.v.length ||
              face.v.some((vertex, corner) => vertex !== base.v[corner]);
          })) throw new Error('Dockkeeper changes topology through combat');
      const vertices = mesh.V.map(point), decalAlpha = [];
      for (const [index, { face, decal: ref, index: localIndex }] of attached.entries()) {
        const active = mesh.F[face.index].dec?.[localIndex];
        const decal = active || ref;
        if (decal.k !== ref.k || decal.col !== ref.col || decal.w !== ref.w) throw new Error(`Dockkeeper decal ${index} changes layout`);
        vertices.push(point(decal.a), point(decal.b));
        decalAlpha.push(active ? round(active.al ?? 1) : 0);
      }
      const sockets = Object.fromEntries(Object.entries(mesh.pa).map(([name, p]) => [name, point(p)]));
      if (!['dockDrive', 'dockHoistL', 'dockHoistR'].every(name => sockets[name])) throw new Error('Dockkeeper is missing a marked part');
      return { vertices, sockets, decalAlpha, decalRadius: decals.map(() => 0) };
    }

    const primitives = neutral.prims.map(part => ({
      vertices: indices(part.v0, part.v1), faces: indices(part.f0, part.f1),
      decals: attached.flatMap(({ face, index }, decal) => face.pi === part.i && neutral.F[face.index].dec?.[index] ? [decal] : []),
      center: part.c, reconfigureHash: hsh(part.k + 3, part.v0 % 89), group: 'upper',
    }));
    return { pitch: VIEW_PITCH.front, light: LIGHT, referenceRadius: BOSS_NOM[id], projectionCenter: BOSS_ZC[id],
      model: { scale: BOSS_VIS[id], materials, faces, decals, idle: frame(neutral), walk: pressed.map(frame),
        fire: frame(opened), hoistFaces, driveFace: drive.index, driveOpenColor: drive.signalColor, primitives } };
  }

  return Object.fromEntries(['rust', 'neon', 'orbit', 'dock'].map(sector => {
    const world = SECTORS.find(entry => entry.id === sector);
    const encounter = campaignBossSchedule(sector).find(candidate => candidate.id === id);
    if (!encounter && !BOSS_LINEUP[sector]?.includes(id)) throw new Error(`Missing Dockkeeper encounter for ${sector}`);
    return [sector, build(encounter ? campaignSector(world) : world, encounter)];
  }));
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
    const assets = await page.evaluate(exportLiveDockkeeperMesh);
    const filename = 'LiveDockkeeperMesh.json';
    const contents = JSON.stringify({
      data: [{ filename, idiom: 'universal' }], info: { author: 'xcode', version: 1 },
    }, null, 2) + '\n';
    for (const [sector, asset] of Object.entries(assets)) {
      const output = path.join(catalog, `LiveDockkeeperMesh-${sector}.dataset`);
      fs.mkdirSync(output, { recursive: true });
      fs.writeFileSync(path.join(output, filename), JSON.stringify(asset));
      fs.writeFileSync(path.join(output, 'Contents.json'), contents);
    }
    console.log(`Exported ${Object.keys(assets).length} live Dockkeeper meshes to ${catalog}`);
  } finally {
    await browser.close();
  }
}

if (require.main === module) run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});

module.exports = { exportLiveDockkeeperMesh };
