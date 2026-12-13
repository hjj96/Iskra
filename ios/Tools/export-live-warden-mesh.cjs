#!/usr/bin/env node
'use strict';

const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');

const web = path.resolve(__dirname, '../../iskra');
const catalog = process.env.ISKRA_LIVE_WARDEN_MESH_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');

function exportLiveWardenMesh() {
  const pitch = VIEW_PITCH.front, heading = -Math.PI / 2;
  const sectors = ['rust', 'cryo', 'neon', 'orbit', 'foundry', 'dock'];
  const round = value => Math.round(value * 10000) / 10000;
  const point = value => value.map(round);
  const distance = (a, b) => Math.hypot(...a.map((value, axis) => value - b[axis]));
  const indices = (start, end) => Array.from({ length: end - start }, (_, offset) => start + offset);

  function edgeTriples(face) {
    if (face.edges) {
      return [...face.edges.flatMap(([a, b]) => [a, b, -1]),
        ...face.cond.flatMap(([a, b, other]) => [a, b, -other.index - 3])];
    }
    return face.v.flatMap((vertex, index) => [vertex, face.v[(index + 1) % face.v.length], -1]);
  }

  function decalPoints(decal) {
    switch (decal.k) {
    case 'glow': return [decal.p];
    case 'line': return [decal.a, decal.b];
    default: throw new Error(`Unsupported Warden decal: ${decal.k}`);
    }
  }

  function build(appearance) {
    const sample = (expose, charge = 0, turn = 0) => bossMesh('warden', {
      ...appearance, yaw: heading, expose, charge, turn,
    }, 1);
    const closed = sample(0);
    const opened = sample(1);
    const charged = sample(1, 1);
    const rotated = sample(1, 0, 0.64);
    const lens = charged.F.find(face => face.signalColor === mixHex('#653a25', '#ffeba8', 0.8));
    const coreColor = mixHex(appearance.accent || BOSSES.warden.color, '#fff6c9', 0.6);
    const core = opened.F.find(face => face.signalColor === coreColor);
    if (!lens || !core || charged.O.length || opened.O.length || closed.O.length) throw new Error('Unexpected Warden effect layout');
    const omitted = opened.prims.length - closed.prims.length;
    if (omitted !== 3) throw new Error('Warden reactor must have a housing and two bars');
    const ventFaces = opened.prims.slice(core.pi, core.pi + omitted).flatMap(part => indices(part.f0, part.f1));
    const turretParts = new Set(opened.prims.filter(part => {
      for (let vertex = part.v0; vertex < part.v1; vertex++) {
        if (distance(opened.V[vertex], rotated.V[vertex]) > 1e-8) return true;
      }
      return false;
    }).map(part => part.i));
    const group = face => turretParts.has(face.pi) ? 'head' : 'upper';

    const materials = [], materialIndices = new Map();
    function material(colors) {
      const key = colors.join('|');
      if (!materialIndices.has(key)) {
        materialIndices.set(key, materials.length);
        materials.push(colors);
      }
      return materialIndices.get(key);
    }
    const pal = appearance.pal;
    const faces = opened.F.map(face => {
      if (face.hid) throw new Error('Unexpected hidden face in the authoring Warden mesh');
      const recessed = face.tone === 'd' || face.tone === 'r';
      const contour = face.signalColor || (face.tone === 'a' ? pal.ag : recessed ? pal.ls : pal.ln);
      const tint = face.signalColor ? Array(16).fill(face.signalColor) : pal.FS[face.tone] || pal.FS.m;
      return { indices: face.v, group: group(face), material: material(tint), contour, crease: contour, edges: edgeTriples(face) };
    });

    const attached = charged.F.flatMap(face => (face.dec || []).map((decal, index) => ({ face, decal, index })));
    let nextVertex = opened.V.length;
    const decals = attached.map(({ face, decal }) => {
      const entry = {
        kind: decal.k, face: face.index, group: group(face), color: decal.col,
        points: decalPoints(decal).map(() => nextVertex++), alpha: decal.al ?? 1, width: decal.w || 0, radius: decal.r || 0,
      };
      if (face.index === lens.index) entry.role = decal.k === 'glow' ? 'wardenLensGlow' : 'wardenLensLine';
      if (face.index === core.index) entry.role = 'wardenCoreGlow';
      return entry;
    });

    function frame(mesh, missingCore) {
      const vertices = Array(opened.V.length);
      const localFaces = Array(opened.F.length);
      for (const [index, part] of opened.prims.entries()) {
        if (missingCore && index >= core.pi && index < core.pi + omitted) {
          for (let vertex = part.v0; vertex < part.v1; vertex++) vertices[vertex] = point(opened.V[vertex]);
          continue;
        }
        const local = mesh.prims[missingCore && index >= core.pi + omitted ? index - omitted : index];
        if (!local || part.v1 - part.v0 !== local.v1 - local.v0 || part.f1 - part.f0 !== local.f1 - local.f0) {
          throw new Error(`Warden part ${index} changes shape through combat`);
        }
        for (let offset = 0; offset < part.v1 - part.v0; offset++) {
          vertices[part.v0 + offset] = point(mesh.V[local.v0 + offset]);
        }
        for (let offset = 0; offset < part.f1 - part.f0; offset++) {
          const source = mesh.F[local.f0 + offset], base = opened.F[part.f0 + offset];
          if (source.hid || source.tone !== base.tone || source.v.length !== base.v.length ||
              source.v.some((vertex, i) => vertex - local.v0 !== base.v[i] - part.v0)) {
            throw new Error(`Warden face ${base.index} changes topology through combat`);
          }
          localFaces[base.index] = source;
        }
      }
      const decalAlpha = [], decalRadius = [];
      for (const [i, { face, decal: base, index }] of attached.entries()) {
        const active = localFaces[face.index]?.dec?.[index];
        const decal = active || base;
        const positions = decalPoints(decal);
        if (decal.k !== base.k || decal.col !== base.col || positions.length !== decals[i].points.length) {
          throw new Error(`Warden decal ${i} changes through combat`);
        }
        vertices.push(...positions.map(point));
        decalAlpha.push(active ? round(active.al ?? 1) : 0);
        decalRadius.push(active ? round(active.r || 0) : 0);
      }
      // These two helper points provide the turret's source rotation axis through x=y=0.
      const sockets = { neck: [0, 0, 0], waist: [0, 0, -1],
        ...Object.fromEntries(Object.entries(mesh.pa).map(([name, p]) => [name, point(p)])) };
      if (!sockets.wardenPort) throw new Error('Missing Warden lens origin');
      return { data: { vertices, sockets, decalAlpha, decalRadius }, sourceFaces: localFaces };
    }

    const { data: idle, sourceFaces } = frame(closed, true);
    // The closed source has no core parts or charge glows. Keep its part order and hashes while
    // addressing the intact combat rig, whose exposure-only faces retain their original indices.
    const packedParts = opened.prims.filter(part => part.i < core.pi || part.i >= core.pi + omitted);
    if (packedParts.length !== closed.prims.length) throw new Error('Warden assembly part count does not match the seated model');
    const primitives = packedParts.map((packed, index) => {
      const planted = closed.prims[index];
      const owners = attached.flatMap(({ face, index }, decal) =>
        face.pi === packed.i && sourceFaces[face.index]?.dec?.[index] ? [decal] : []);
      return {
        vertices: indices(packed.v0, packed.v1), faces: indices(packed.f0, packed.f1), decals: owners,
        center: planted.c, reconfigureHash: hsh(planted.k + 3, planted.v0 % 89),
        group: turretParts.has(packed.i) ? 'head' : 'upper',
      };
    });
    return { pitch, light: LIGHT, referenceRadius: BOSS_NOM.warden, projectionCenter: BOSS_ZC.warden,
      model: { scale: BOSS_VIS.warden, materials, faces, decals, idle, walk: [idle], fire: frame(opened, false).data,
        ventFaces, lensFace: lens.index, primitives } };
  }

  const assets = {};
  for (const sector of sectors) {
    const world = SECTORS.find(entry => entry.id === sector);
    const campaignEncounter = campaignBossSchedule(sector).find(encounter => encounter.id === 'warden');
    if (!campaignEncounter && !BOSS_LINEUP[sector]?.includes('warden')) throw new Error(`Missing Warden encounter for ${sector}`);
    G.sector = campaignEncounter ? campaignSector(world) : world;
    P = { x: 0, y: -1 };
    const appearance = bossPose({ bid: 'warden', ai: { s: 'walk' }, x: 0, y: 0, ang: heading, campaignEncounter }, 0);
    assets[sector] = build(appearance);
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
    const assets = await page.evaluate(exportLiveWardenMesh);
    const filename = 'LiveWardenMesh.json';
    const contents = JSON.stringify({
      data: [{ filename, idiom: 'universal' }], info: { author: 'xcode', version: 1 },
    }, null, 2) + '\n';
    for (const [sector, asset] of Object.entries(assets)) {
      const output = path.join(catalog, `LiveWardenMesh-${sector}.dataset`);
      fs.mkdirSync(output, { recursive: true });
      fs.writeFileSync(path.join(output, filename), JSON.stringify(asset));
      fs.writeFileSync(path.join(output, 'Contents.json'), contents);
    }
    console.log(`Exported ${Object.keys(assets).length} live Warden meshes to ${catalog}`);
  } finally {
    await browser.close();
  }
}

if (require.main === module) run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});

module.exports = { exportLiveWardenMesh };
