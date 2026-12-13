#!/usr/bin/env node
'use strict';

const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');

const web = path.resolve(__dirname, '../../iskra');
const catalog = process.env.ISKRA_LIVE_HIVE_MESH_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');

function exportLiveHiveMesh() {
  const id = 'hive', pitch = VIEW_PITCH.front, scale = BOSS_VIS[id];
  const round = value => Math.round(value * 1000000) / 1000000;
  function point(coordinates) {
    if (coordinates.length !== 3 || !coordinates.every(Number.isFinite)) throw new Error('Invalid authored Hive vertex');
    return coordinates.map(round);
  }
  const indices = (start, end) => Array.from({ length: end - start }, (_, index) => start + index);
  const distance = (a, b) => Math.hypot(...a.map((value, index) => value - b[index]));

  function edges(face) {
    if (face.edges) {
      return [...face.edges.flatMap(([a, b]) => [a, b, -1]),
        ...face.cond.flatMap(([a, b, adjacent]) => [a, b, -adjacent.index - 3])];
    }
    return face.v.flatMap((vertex, index) => [vertex, face.v[(index + 1) % face.v.length], -1]);
  }

  function build(sector, encounter) {
    const pal = encounterBossPal({ bid: id, campaignEncounter: encounter }, sector);
    function sample(open, rot = 0, st = 'walk') {
      const mesh = new Mesh(), bases = [], spokes = [];
      const begin = mesh.beginPrim.bind(mesh), strut = mesh.strut.bind(mesh);
      mesh.beginPrim = (...args) => {
        bases.push(mesh.M.slice());
        return begin(...args);
      };
      mesh.strut = (start, end, ...args) => {
        if (start[2] === 0 && end[2] === 0) spokes.push({ part: mesh.prims.length, start, end });
        return strut(start, end, ...args);
      };
      BOSS_M.hive(mesh, { t: 0, sector: sector.id, accent: encounter.signature?.accent,
        open, rot, st, expose: 0, fire: 0 });
      return { mesh, bases, spokes };
    }
    const neutral = sample(0), opened = sample(1, 0, 'launch');
    const { mesh } = neutral;
    const rotated = sample(0, 0.37).mesh;
    const launchClosed = sample(0, 0, 'launch').mesh;
    for (const authored of [opened.mesh, rotated, launchClosed]) {
      if (authored.prims.length !== mesh.prims.length || authored.V.length !== mesh.V.length ||
          authored.F.length !== mesh.F.length || authored.F.some((face, index) => {
            const base = mesh.F[index];
            return face.hid || face.tone !== base.tone || face.v.length !== base.v.length ||
              face.v.some((vertex, corner) => vertex !== base.v[corner]);
          })) throw new Error(`${sector.id} Hive changes topology through combat`);
    }
    const rotorParts = new Set(mesh.prims.filter(part => indices(part.v0, part.v1)
      .some(index => distance(mesh.V[index], rotated.V[index]) > 1e-8)).map(part => part.i));
    const group = face => rotorParts.has(face.pi) ? 'head' : 'upper';
    const innerFaces = launchClosed.F.filter(face => face.signalColor === '#754125');
    const socketFaces = opened.mesh.F.filter(face => face.signalColor === '#ac662e');
    if (innerFaces.length !== 6 || socketFaces.length !== 6 || Object.keys(mesh.pa).length !== 6) {
      throw new Error(`${sector.id} Hive is missing a bay`);
    }
    const hiveBayFaces = socketFaces.map((face, index) => ({ socket: face.index, lidInner: innerFaces[index].index }));

    const materials = [], materialIndices = new Map();
    function material(colors) {
      const key = colors.join('|');
      if (!materialIndices.has(key)) {
        materialIndices.set(key, materials.length);
        materials.push(colors);
      }
      return materialIndices.get(key);
    }
    const faces = mesh.F.map(face => {
      const recessed = face.tone === 'd' || face.tone === 'r';
      const contour = face.signalColor || (face.tone === 'a' ? pal.ag : recessed ? pal.ls : pal.ln);
      const colors = face.signalColor ? Array(16).fill(face.signalColor) : pal.FS[face.tone] || pal.FS.m;
      return { indices: face.v, group: group(face), material: material(colors), contour, crease: contour, edges: edges(face) };
    });

    const vertices = mesh.V.map(point), decals = [], decalAlpha = [], decalRadius = [];
    function addDecal(decal, face, points, extras = {}) {
      const entry = { kind: decal.k, face: face?.index ?? -1, group: face ? group(face) : 'upper',
        color: decal.col, points: points.map(p => vertices.push(point(p)) - 1),
        alpha: decal.al ?? 1, width: decal.w || 0, radius: decal.r || 0, ...extras };
      decalAlpha.push(entry.role === 'hiveBayBar' || entry.role === 'hiveLidInner' ? 0 : entry.alpha);
      decalRadius.push(entry.radius);
      decals.push(entry);
    }
    const innerIDs = new Set(innerFaces.map(face => face.index)), socketIDs = new Set(socketFaces.map(face => face.index));
    for (const face of mesh.F) {
      let source = face;
      let role = null;
      if (innerIDs.has(face.index)) {
        source = launchClosed.F[face.index];
        role = 'hiveLidInner';
      } else if (socketIDs.has(face.index)) {
        source = opened.mesh.F[face.index];
        role = 'hiveBayBar';
      }
      for (const decal of source.dec || []) {
        if (decal.k !== 'line') throw new Error(`Unexpected attached Hive effect ${decal.k}`);
        addDecal(decal, face, [decal.a, decal.b], role ? { role } : {});
      }
    }
    let engine = 0;
    for (const decal of mesh.O) {
      switch (decal.k) {
      case 'glow':
        addDecal(decal, null, [decal.p], { role: 'hiveCoreGlow', automaticDepth: Boolean(decal.auto) });
        break;
      case 'ring': {
        const depthPoint = vertices.push(point(decal.c)) - 1;
        addDecal(decal, null, decal.pts, { role: 'hiveRing', automaticDepth: Boolean(decal.auto), depthPoint });
        break;
      }
      case 'flame': {
        const [x, y, z] = decal.p;
        addDecal(decal, null, [decal.p, [x, y, z - 9]], { face: -2, role: 'hiveEngine', phase: engine++ });
        break;
      }
      default: throw new Error(`Unexpected free Hive effect ${decal.k}`);
      }
    }
    if (engine !== 3) throw new Error(`${sector.id} Hive is missing an engine`);

    const hinges = innerFaces.map(face => {
      const lid = mesh.prims[face.pi], hinge = mesh.prims[face.pi - 1];
      const from = neutral.bases[lid.i], to = opened.bases[lid.i];
      const attachedPoints = decals.flatMap(decal => decal.face >= lid.f0 && decal.face < lid.f1 ? decal.points : []);
      return { vertices: [...indices(lid.v0, lid.v1), ...attachedPoints], pivot: point(hinge.c),
        axis: point([from[1], from[5], from[9]]), radians: round(Math.atan2(-to[8], to[10])) };
    });
    // The source rebuilds the radial tubes at their turned endpoints. Counter-rotate each
    // cross-section around its own length before the shared rotor yaw to preserve this roll.
    const hiveSpokes = neutral.spokes.map(({ part, start, end }) => {
      const primitive = mesh.prims[part], length = distance(start, end);
      if (!rotorParts.has(part) || length <= 0) throw new Error(`${sector.id} Hive is missing a rotor spoke`);
      return { vertices: indices(primitive.v0, primitive.v1), pivot: point(primitive.c),
        axis: point(end.map((value, index) => (value - start[index]) / length)), radians: -1 };
    });
    if (hiveSpokes.length !== 6) throw new Error(`${sector.id} Hive has an unexpected spoke count`);
    const sockets = { neck: [0, 0, 0], waist: [0, 0, -1],
      ...Object.fromEntries(Object.entries(mesh.pa).map(([name, p]) => [name, point(p)])) };
    const idle = { vertices, sockets, decalAlpha, decalRadius };
    // Assembly follows the closed author's part order. Launch-only bay bars and underside
    // strips stay in the combat mesh but have no visible attachment on the neutral model.
    const primitives = mesh.prims.map(part => ({
      vertices: indices(part.v0, part.v1), faces: indices(part.f0, part.f1),
      decals: decals.flatMap((decal, index) =>
        decal.face >= part.f0 && decal.face < part.f1 && decalAlpha[index] > 0 ? [index] : []),
      center: part.c, reconfigureHash: hsh(part.k + 3, part.v0 % 89),
      group: rotorParts.has(part.i) ? 'head' : 'upper',
    }));

    // Bound the complete lid sweep in world points. Swapping the fixed chassis and the rotating
    // pieces through headings cannot exceed the radial envelope.
    const sweep = [0.25, 0.5, 0.75, 1].flatMap(open => sample(open).mesh.V);
    const occupied = vertices.concat(sweep), sn = Math.sin(pitch), cs = Math.cos(pitch);
    const reach = Math.max(...occupied.map(([x, y]) => Math.hypot(x, y)));
    const low = Math.min(...occupied.map(([, , z]) => z)) - 4;
    const high = Math.max(...occupied.map(([, , z]) => z)) + 2;
    const padding = 18;
    const halfWidth = Math.ceil(reach * scale + padding);
    const bottom = Math.floor((low * cs - reach * sn) * scale - padding);
    const top = Math.ceil((high * cs + reach * sn) * scale + padding);
    const canvas = [-halfWidth, bottom, 2 * halfWidth, top - bottom];
    return { pitch, light: LIGHT, referenceRadius: BOSS_NOM[id], projectionCenter: BOSS_ZC[id], canvas,
      model: { scale, materials, faces, decals, idle, walk: [idle], fire: idle, hinges, hiveSpokes, hiveBayFaces, primitives } };
  }

  return Object.fromEntries(['rust', 'orbit', 'hive'].map(id => {
    const sector = campaignSector(id);
    const encounter = campaignBossSchedule(id).find(candidate => candidate.id === 'hive');
    if (!encounter) throw new Error(`Missing Hive encounter for ${id}`);
    return [id, build(sector, encounter)];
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
    const assets = await page.evaluate(exportLiveHiveMesh);
    const filename = 'LiveHiveMesh.json';
    const contents = JSON.stringify({
      data: [{ filename, idiom: 'universal' }], info: { author: 'xcode', version: 1 },
    }, null, 2) + '\n';
    for (const [sector, asset] of Object.entries(assets)) {
      const output = path.join(catalog, `LiveHiveMesh-${sector}.dataset`);
      fs.mkdirSync(output, { recursive: true });
      fs.writeFileSync(path.join(output, filename), JSON.stringify(asset));
      fs.writeFileSync(path.join(output, 'Contents.json'), contents);
    }
    console.log(`Exported ${Object.keys(assets).length} live Hive meshes to ${catalog}`);
  } finally {
    await browser.close();
  }
}

if (require.main === module) run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});

module.exports = { exportLiveHiveMesh };
