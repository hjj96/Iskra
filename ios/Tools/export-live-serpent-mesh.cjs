#!/usr/bin/env node
'use strict';

const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');

const web = path.resolve(__dirname, '../../iskra');
const catalog = process.env.ISKRA_LIVE_SERPENT_MESH_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');

function exportLiveSerpentMesh() {
  const pitch = VIEW_PITCH.front, heading = -Math.PI / 2;
  const scale = BOSS_VIS.serpent, projectionCenter = BOSS_ZC.serpent;
  const round = value => Math.round(value * 10000) / 10000;
  const point = coordinates => coordinates.map(round);
  const subtract = (a, b) => a.map((value, axis) => value - b[axis]);
  const indices = (start, end) => Array.from({ length: end - start }, (_, index) => index + start);
  const jawMaximum = 1.22;

  function faceEdges(face) {
    if (face.edges) {
      return [...face.edges.flatMap(([a, b]) => [a, b, -1]),
        ...face.cond.flatMap(([a, b, other]) => [a, b, -other.index - 3])];
    }
    return face.v.flatMap((vertex, index) => [vertex, face.v[(index + 1) % face.v.length], -1]);
  }

  function pack(palette, rest, frames, recoil, radius, { roles = {}, lowerPanels = {}, vent = {}, ...extras } = {}) {
    const materials = [], materialIndices = new Map();
    function material(colors) {
      const key = colors.join('|');
      if (!materialIndices.has(key)) {
        materialIndices.set(key, materials.length);
        materials.push(colors);
      }
      return materialIndices.get(key);
    }
    const faces = rest.F.map(face => {
      if (face.hid || face.dec?.length) throw new Error('Unsupported Serpent face or attached effect');
      const recessed = face.tone === 'd' || face.tone === 'r';
      const contour = face.signalColor || (face.tone === 'a' ? palette.ag : recessed ? palette.ls : palette.ln);
      const colors = face.signalColor ? Array(16).fill(face.signalColor) : palette.FS[face.tone] || palette.FS.m;
      return { indices: face.v, material: material(colors), group: 'upper', contour, crease: contour, edges: faceEdges(face) };
    });
    const decals = rest.O.map((decal, index) => {
      if (decal.k !== 'glow') throw new Error(`Unsupported Serpent effect ${decal.k}`);
      const entry = { kind: 'glow', face: -1, group: 'upper', color: decal.col,
        points: [rest.V.length + index], alpha: decal.al, width: 0, radius: decal.r,
        automaticDepth: Boolean(decal.auto) };
      if (roles[index]) entry.role = roles[index];
      return entry;
    });
    function frame(mesh, seated = true) {
      if (mesh.V.length !== rest.V.length || mesh.O.length !== decals.length || mesh.F.length !== rest.F.length ||
          mesh.F.some((face, index) => {
            const base = rest.F[index];
            return face.hid || base.tone !== face.tone || base.signalColor !== face.signalColor ||
              face.v.length !== base.v.length || face.v.some((vertex, i) => vertex !== base.v[i]);
          })) throw new Error('Serpent changes topology between combat poses');
      const vertices = mesh.V.map((p, index) => {
        const offset = seated ? lowerPanels[index] : undefined;
        return point(offset ? p.map((value, axis) => value + offset[axis]) : p);
      });
      const sockets = {};
      const decalAlpha = [], decalRadius = [];
      for (const [index, decal] of mesh.O.entries()) {
        if (decal.k !== 'glow' || decal.col !== decals[index].color) throw new Error('Serpent changes its glow layout');
        vertices.push(point(decal.p));
        decalAlpha.push(roles[index] === 'reactor' ? 0.35 : round(decal.al));
        decalRadius.push(round(decal.r));
        if (roles[index] === 'turret') sockets.muzzle = point(decal.p);
      }
      return { vertices, sockets, decalAlpha, decalRadius };
    }
    const idle = frame(rest);
    return { pitch, light: LIGHT, referenceRadius: radius, projectionCenter,
      model: { scale, materials, faces, decals, idle, walk: frames.map(mesh => frame(mesh)),
        fire: recoil ? frame(recoil, false) : idle, ...vent, ...extras } };
  }

  function head(appearance) {
    const sampleJaw = (open, expose = 1, t = 0) => bossMesh('serpent', { ...appearance, yaw: heading, open, expose, t }, 1);
    const rest = sampleJaw(0.15);
    const closed = sampleJaw(0.15, 0);
    const core = rest.F.find(face => face.signalColor === '#ddffb8');
    const addedPieces = rest.prims.length - closed.prims.length;
    if (!core || addedPieces <= 0) throw new Error('Serpent exposure is missing its enclosed reactor');
    const corePieces = rest.prims.slice(core.pi, core.pi + addedPieces);
    const ventFaces = corePieces.flatMap(part => indices(part.f0, part.f1));
    const lowerPanels = {};
    for (const [index, part] of rest.prims.slice(0, core.pi).entries()) {
      const closedPart = closed.prims[index];
      const offset = subtract(closedPart.c, part.c);
      if (offset.every(value => Math.abs(value) < 1e-8)) continue;
      for (const vertex of indices(part.v0, part.v1)) lowerPanels[vertex] = offset;
    }
    // Assembly operates on the planted source rig. Keep its order and hashes while addressing
    // the packed combat mesh, which also contains four temporarily hidden reactor parts.
    const packedParts = rest.prims.filter(part => part.i < core.pi || part.i >= core.pi + addedPieces);
    if (packedParts.length !== closed.prims.length) throw new Error('Serpent assembly part count does not match the planted head');
    const primitives = packedParts.map((packed, index) => {
      const planted = closed.prims[index];
      if (packed.v1 - packed.v0 !== planted.v1 - planted.v0 || packed.f1 - packed.f0 !== planted.f1 - planted.f0) {
        throw new Error(`Serpent assembly part ${index} changes planted topology`);
      }
      const vertices = indices(packed.v0, packed.v1);
      const faces = indices(packed.f0, packed.f1);
      for (const [offset, vertex] of vertices.entries()) {
        const displacement = lowerPanels[vertex] || [0, 0, 0];
        const seated = rest.V[vertex].map((value, axis) => value + displacement[axis]);
        if (Math.hypot(...subtract(seated, closed.V[planted.v0 + offset])) > 1e-8) {
          throw new Error(`Serpent assembly vertex ${vertex} does not match the planted head`);
        }
      }
      for (const [offset, face] of faces.entries()) {
        const authored = closed.F[planted.f0 + offset];
        if (rest.F[face].v.length !== authored.v.length || rest.F[face].v.some((vertex, corner) =>
          vertex - packed.v0 !== authored.v[corner] - planted.v0)) {
          throw new Error(`Serpent assembly face ${face} changes planted winding`);
        }
      }
      return { vertices, faces, decals: [], center: planted.c, reconfigureHash: hsh(planted.k + 3, planted.v0 % 89) };
    });

    // The foreleg stride continues on its own clock while the jaw and dorsal panels articulate.
    const gaitSamples = 16;
    const gait = indices(0, gaitSamples).map(index => sampleJaw(0.15, 1, index / gaitSamples * TAU / 12));
    const moving = rest.V.flatMap((coordinate, index) =>
      gait.some(mesh => Math.hypot(...subtract(mesh.V[index], coordinate)) > 1e-8) ? [index] : []);
    const secondaryCycle = { vertices: moving, frames: gait.map(mesh => moving.map(index => point(mesh.V[index]))) };
    const jaws = indices(0, 25).map(index => sampleJaw(index / 24 * jawMaximum));
    return pack(appearance.pal, rest, jaws, rest, BOSS_NOM.serpent,
      { lowerPanels, vent: { ventFaces }, secondaryCycle, primitives });
  }

  function link(pal, idx) {
    const sampleLink = phase => {
      const mesh = new Mesh();
      mesh.zc = projectionCenter;
      mesh.push(); mesh.mul(m3yaw(heading));
      BOSS_M.seg(mesh, { t: (phase * TAU - idx * 0.85) / 11, idx, flash: 0, pal, yaw: heading });
      mesh.pop();
      return mesh;
    };
    const cycle = indices(0, 24).map(index => sampleLink(index / 24));
    const turret = idx % 3 === 1;
    if (cycle[0].O.length !== (turret ? 2 : 1)) throw new Error('Unexpected Serpent link emitters');
    const roles = turret ? { 0: 'turret', 1: 'reactor' } : { 0: 'reactor' };
    return { ...pack(pal, cycle[0], cycle, null, 17, { roles }), framePeriod: TAU / 11 };
  }

  const assets = {};
  for (const sector of SECTORS) {
    const campaignEncounter = campaignBossSchedule(sector.id).find(boss => boss.id === 'serpent');
    if (!campaignEncounter) continue;
    G.sector = campaignSector(sector);
    P = { x: 0, y: -1 };
    const appearance = bossPose({ bid: 'serpent', ai: { s: 'walk' }, x: 0, y: 0, campaignEncounter }, 0);
    assets[`${sector.id}-head`] = head(appearance);
    assets[`${sector.id}-link`] = link(appearance.pal, 0);
    assets[`${sector.id}-turret`] = link(appearance.pal, 1);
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
    const assets = await page.evaluate(exportLiveSerpentMesh);
    const filename = 'LiveSerpentMesh.json';
    const contents = JSON.stringify({
      data: [{ filename, idiom: 'universal' }], info: { author: 'xcode', version: 1 },
    }, null, 2) + '\n';
    for (const [key, asset] of Object.entries(assets)) {
      const output = path.join(catalog, `LiveSerpentMesh-${key}.dataset`);
      fs.mkdirSync(output, { recursive: true });
      fs.writeFileSync(path.join(output, filename), JSON.stringify(asset));
      fs.writeFileSync(path.join(output, 'Contents.json'), contents);
    }
    console.log(`Exported ${Object.keys(assets).length} live Serpent meshes to ${catalog}`);
  } finally {
    await browser.close();
  }
}

if (require.main === module) run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});

module.exports = { exportLiveSerpentMesh };
