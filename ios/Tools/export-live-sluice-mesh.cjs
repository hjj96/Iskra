#!/usr/bin/env node
'use strict';

const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');

const web = path.resolve(__dirname, '../../iskra');
const catalog = process.env.ISKRA_LIVE_SLUICE_MESH_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');

function exportLiveSluiceMesh() {
  const sector = campaignSector('cryo');
  const campaignEncounter = campaignBossSchedule(sector.id).find(encounter => encounter.id === 'sluice');
  if (!campaignEncounter) throw new Error('Missing the Polar Sluice campaign encounter');
  const pal = encounterBossPal({ bid: 'sluice', campaignEncounter }, sector);
  const round = value => Math.round(value * 1000000) / 1000000;
  const point = coordinates => coordinates.map(round);
  const subtract = (a, b) => a.map((value, index) => value - b[index]);
  const indices = (first, last) => Array.from({ length: last - first }, (_, index) => index + first);

  function sample(press, expose) {
    const mesh = new Mesh(), bases = [], struts = new Map();
    const begin = mesh.beginPrim.bind(mesh), strut = mesh.strut.bind(mesh);
    mesh.beginPrim = (...args) => {
      bases.push(mesh.M.slice());
      return begin(...args);
    };
    mesh.strut = (start, end, ...args) => {
      struts.set(mesh.prims.length, { start, end });
      return strut(start, end, ...args);
    };
    BOSS_M.sluice(mesh, { press, expose });
    return { mesh, bases, struts };
  }

  const neutral = sample(0, 0), pressed = sample(1, 0), exposed = sample(0, 1);
  const { mesh } = neutral;
  if (mesh.prims.length !== 23 || mesh.O.length) throw new Error('Unexpected Polar Sluice geometry');
  const drive = exposed.mesh.F.find(face => face.signalColor !== mesh.F[face.index].signalColor);
  if (!drive || drive.signalColor !== '#cafff5') throw new Error('Missing Polar Sluice drive face');

  function edges(face) {
    if (face.edges) {
      return [...face.edges.flatMap(([a, b]) => [a, b, -1]),
        ...face.cond.flatMap(([a, b, other]) => [a, b, -other.index - 3])];
    }
    return face.v.flatMap((vertex, index) => [vertex, face.v[(index + 1) % face.v.length], -1]);
  }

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
    const shades = face.signalColor ? Array(16).fill(face.signalColor) : pal.FS[face.tone] || pal.FS.m;
    return { indices: face.v, group: 'upper', material: material(shades), contour, crease: contour, edges: edges(face) };
  });

  function decalPoints(decal) {
    switch (decal.k) {
    case 'line': return [decal.a, decal.b];
    case 'glow': return [decal.p];
    default: throw new Error(`Unsupported Polar Sluice decal: ${decal.k}`);
    }
  }

  const attached = exposed.mesh.F.flatMap(face => (face.dec || []).map((decal, index) => ({ face, decal, index })));
  let nextVertex = mesh.V.length;
  const decals = attached.map(({ face, decal }) => ({
    kind: decal.k, face: face.index, group: 'upper', color: decal.col,
    points: decalPoints(decal).map(() => nextVertex++), alpha: decal.al ?? 1, width: decal.w || 0, radius: decal.r || 0,
    role: decal.k === 'line' ? 'sluiceOutletLine' : 'sluiceDriveGlow',
  }));

  function frame(source) {
    if (source.V.length !== mesh.V.length || source.F.length !== mesh.F.length || source.prims.length !== mesh.prims.length ||
        source.F.some((face, index) => {
          const base = mesh.F[index];
          return face.hid || base.tone !== face.tone || base.v.length !== face.v.length ||
            face.v.some((vertex, corner) => vertex !== base.v[corner]);
        })) throw new Error('Polar Sluice changes topology through a combat pose');
    const vertices = source.V.map(point), decalAlpha = [], decalRadius = [];
    for (const [index, { face, decal: ref, index: localIndex }] of attached.entries()) {
      const active = source.F[face.index].dec?.[localIndex];
      const decal = active || ref;
      const positions = decalPoints(decal);
      if (decal.k !== ref.k || decal.col !== ref.col || positions.length !== decals[index].points.length) {
        throw new Error(`Polar Sluice decal ${index} changes layout`);
      }
      vertices.push(...positions.map(point));
      decalAlpha.push(active ? round(active.al ?? 1) : 0);
      decalRadius.push(active ? round(active.r || 0) : 0);
    }
    const sockets = Object.fromEntries(Object.entries(source.pa).map(([name, p]) => [name, point(p)]));
    if (!['sluicePortL', 'sluicePortR', 'sluiceGateL', 'sluiceGateR', 'sluiceDrive'].every(name => sockets[name])) {
      throw new Error('Polar Sluice is missing a mechanical socket');
    }
    return { vertices, sockets, decalAlpha, decalRadius };
  }

  const linkages = [];
  for (const [index, { start, end }] of neutral.struts) {
    const down = pressed.struts.get(index), out = exposed.struts.get(index);
    if (!down || !out || Math.hypot(...subtract(down.start, start)) > 1e-8 || Math.hypot(...subtract(out.start, start)) > 1e-8) {
      throw new Error('Polar Sluice actuator root moves through combat');
    }
    const pressDelta = subtract(down.end, end), exposureDelta = subtract(out.end, end);
    if (Math.hypot(...pressDelta) < 1e-8 && Math.hypot(...exposureDelta) < 1e-8) continue;
    // Keep the tapered authored profiles and orient them to the true joint endpoints at runtime.
    const basis = neutral.bases[index], length = Math.hypot(...subtract(end, start));
    const primitive = mesh.prims[index];
    const vertices = indices(primitive.v0, primitive.v1);
    const points = vertices.map(vertex => {
      const [x, y, z] = subtract(mesh.V[vertex], start);
      return point([basis[0] * x + basis[4] * y + basis[8] * z,
        basis[1] * x + basis[5] * y + basis[9] * z,
        (basis[2] * x + basis[6] * y + basis[10] * z) / length]);
    });
    linkages.push({ vertices, points, start: point(start), end: point(end),
      pressDelta: point(pressDelta), exposureDelta: point(exposureDelta) });
  }
  if (linkages.length !== 2) throw new Error('Expected two moving Polar Sluice actuators');

  const primitives = mesh.prims.map(part => ({
    vertices: indices(part.v0, part.v1), faces: indices(part.f0, part.f1),
    decals: attached.flatMap(({ face, index }, decal) => face.pi === part.i && mesh.F[face.index].dec?.[index] ? [decal] : []),
    center: part.c, reconfigureHash: hsh(part.k + 3, part.v0 % 89), group: 'upper',
  }));
  return { pitch: VIEW_PITCH.front, light: LIGHT, referenceRadius: BOSS_NOM.sluice, projectionCenter: BOSS_ZC.sluice,
    model: { scale: BOSS_VIS.sluice, materials, faces, decals, idle: frame(mesh), walk: [frame(pressed.mesh)],
      fire: frame(exposed.mesh), driveFace: drive.index, linkages, primitives } };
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
    const asset = await page.evaluate(exportLiveSluiceMesh);
    const filename = 'LiveSluiceMesh.json';
    const output = path.join(catalog, 'LiveSluiceMesh-cryo.dataset');
    fs.mkdirSync(output, { recursive: true });
    fs.writeFileSync(path.join(output, filename), JSON.stringify(asset));
    fs.writeFileSync(path.join(output, 'Contents.json'), JSON.stringify({
      data: [{ filename, idiom: 'universal' }], info: { author: 'xcode', version: 1 },
    }, null, 2) + '\n');
    console.log(`Exported the live Polar Sluice mesh to ${catalog}`);
  } finally {
    await browser.close();
  }
}

if (require.main === module) run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});

module.exports = { exportLiveSluiceMesh };
