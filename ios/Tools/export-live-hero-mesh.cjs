#!/usr/bin/env node
'use strict';

const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');

const web = path.resolve(__dirname, '../../iskra');
const catalog = process.env.ISKRA_LIVE_MESH_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');

// Both stock rigs and authored workshop fits use the same projected geometry format.
function collectLiveHeroGeometry(look, meshes, label, requiredSockets, dynamicFreeDepth = false) {
  const pal = look.pal;
  const groups = part => part.g === 'legs' || part.g === 'head' ? part.g : 'upper';
  const rounded = value => Math.round(value * 10000) / 10000;
  const point = values => values.map(rounded);

  function edgeTriples(mesh, face, faceIndices) {
    if (face.edges) {
      return [...face.edges.flatMap(([a, b]) => [a, b, -1]),
        ...(face.cond || []).flatMap(([a, b, other]) => {
          const adjacent = faceIndices.get(other.index);
          return [a, b, adjacent === undefined ? -1 : -adjacent - 3];
        })];
    }
    if (face.folds) {
      // One cut on a working joint remains a crease even if its other
      // half moves out of view. -1 is an outline, -2 an authored fold.
      return face.folds.flatMap(([a, b, mode]) => [a,b,mode]);
    }
    const primitive = mesh.prims[face.pi];
    const local = face.index - primitive.f0;
    const layout = primitive.edgeLayout?.[local];
    if (!layout) return face.v.flatMap((vertex, index) => [vertex, face.v[(index + 1) % face.v.length], -1]);
    const triples = [];
    for (let index = 0; index < layout.length; index += 3) {
      const [a, b, near] = layout.slice(index, index + 3);
      const roundSide = primitive.roundSides !== undefined && local >= primitive.roundSides && near >= primitive.roundSides;
      const adjacent = near < 0 ? undefined : faceIndices.get(primitive.f0 + near);
      triples.push(primitive.v0 + a, primitive.v0 + b, adjacent === undefined ? -1 : roundSide ? -adjacent - 3 : adjacent);
    }
    return triples;
  }

  function decalPoints(decal) {
    switch (decal.k) {
    case 'line': return [decal.a, decal.b];
    case 'glow': return decal.pts ? [decal.p,...decal.pts] : [decal.p];
    case 'flame': return [decal.p, decal.q];
    case 'armorPanel':
    case 'inlay':
    case 'ring': return decal.pts;
    default: throw new Error(`Unsupported live hero decal ${decal.k}`);
    }
  }

  function listDecals(mesh, faceIndices) {
    const attached = mesh.F.filter(face => !face.hid).flatMap(face =>
      (face.dec || []).map(decal => ({ decal, face: faceIndices.get(face.index) })));
    const center = (mesh.lift || 0) * Math.sin(VIEW_PITCH.front) + mesh.zc * Math.sin(VIEW_PITCH.front);
    const free = mesh.O.filter(decal => !decal.hid).map(decal => {
      const ref = decal.c || decal.p || decal.a;
      const depth = ref ? -ref[1] * Math.cos(VIEW_PITCH.front) + ref[2] * Math.sin(VIEW_PITCH.front) : 0;
      const under = decal.under || !dynamicFreeDepth && (decal.k === 'ring' || decal.auto) && depth < center;
      return { decal, face: under ? -2 : -1 };
    });
    const seen = new Map();
    return new Map([...attached, ...free].map(entry => {
      const { decal, face } = entry;
      const owner = dynamicFreeDepth && face < 0 ? `:${decal.g}:${decal.slot ?? ''}` : '';
      const kind = `${face}:${decal.k}${owner}`;
      const ordinal = seen.get(kind) || 0;
      seen.set(kind, ordinal + 1);
      return [`${kind}:${ordinal}`, entry];
    }));
  }

  const idleMesh = meshes[0];
  const visibleFaces = idleMesh.F.filter(face => !face.hid);
  const faceIndices = new Map(visibleFaces.map((face, index) => [face.index, index]));
  const materials = [], materialIndices = new Map();
  const material = colors => {
    const identity = colors.join('|');
    if (!materialIndices.has(identity)) {
      materialIndices.set(identity, materials.length);
      materials.push(colors);
    }
    return materialIndices.get(identity);
  };
  const faces = visibleFaces.map(face => {
    const head = face.g === 'head';
    const recessed = face.tone === 'd' || face.tone === 'r';
    const contour = face.signalColor || face.ink?.contour || (head ? (recessed ? '#627687' : '#c1d0dd') :
      face.tone === 'a' ? pal.ag : recessed ? rgba(pal.ls, .57) : pal.ln);
    const crease = face.signalColor || face.ink?.crease || (head ? (recessed ? '#354351' : '#6e8192') :
      recessed ? rgba(pal.ls, .23) : rgba(pal.ln, .32));
    const paint = face.armorPanel ? null : face.modulePaint;
    const graphite = head ? HEAD_GRAPHITE_STEPS[face.tone] : null;
    const tint = face.signalColor ? Array(16).fill(face.signalColor) :
      paint?.steps || graphite || pal.FS[face.tone] || pal.FS.m;
    return { indices: face.v, group: groups(face), material: material(tint), contour, crease,
      edges: edgeTriples(idleMesh, face, faceIndices) };
  });
  const poseDecals = meshes.map(mesh => listDecals(mesh, faceIndices));
  const referenceDecals = new Map();
  for (const collection of poseDecals) for (const [id, entry] of collection) {
    if (!referenceDecals.has(id)) referenceDecals.set(id, entry);
  }
  let nextPoint = idleMesh.V.length;
  const decals = [...referenceDecals.values()].map(({ decal, face }) => {
    const entry = {
      kind: decal.k, face, group: groups(decal), color: decal.col || '#ffffff',
      points: decalPoints(decal).map(() => nextPoint++),
      alpha: decal.al ?? decal.reveal ?? 1, width: decal.w || 0,
      radius: decal.r || (decal.k === 'flame' ? decal.w : 0),
    };
    // Helmet light stays inside its owning plane, including during a side turn.
    if (entry.group === 'head' && face >= 0 && decal.k === 'glow') entry.role = 'shellLight';
    if (entry.group === 'head' && decal.helmetMotion) {
      entry.role = decal.helmetMotion;
      if (decal.phase) entry.phase = decal.phase;
    }
    if (decal.motorLight) entry.role = decal.motorLight;
    if (decal.trackOffset !== undefined) {
      entry.role = 'trackSeam';
      entry.phase = decal.trackOffset;
    }
    if (decal.k === 'armorPanel') entry.material = material(visibleFaces[face].modulePaint?.steps || pal.FS.armorPanel);
    if (dynamicFreeDepth && face < 0 && !decal.under && (decal.k === 'ring' || decal.auto)) {
      entry.automaticDepth = true;
      if (decal.c) entry.depthPoint = nextPoint++;
    }
    return entry;
  });

  function frame(mesh, entries) {
    if (mesh.V.length !== idleMesh.V.length || mesh.F.length !== idleMesh.F.length || mesh.F.some((face, index) => {
      const base = idleMesh.F[index];
      return !!face.hid !== !!base.hid || face.v.length !== base.v.length || face.v.some((vertex, offset) => vertex !== base.v[offset]);
    })) {
      throw new Error(`${label} changes face topology between sampled poses`);
    }
    for (const socket of requiredSockets) {
      if (!mesh.anchors[socket]) throw new Error(`Missing live muzzle ${socket} for ${label}`);
    }
    const sockets = Object.fromEntries([...Object.entries(mesh.pa),
      ...Object.entries(mesh.anchors).map(([name, anchor]) => [name, anchor.p])].map(([name, p]) => [name, point(p)]));
    const vertices = mesh.V.map(point), decalAlpha = [], decalRadius = [];
    let index = 0;
    for (const [id, base] of referenceDecals) {
      const live = entries.get(id)?.decal;
      const decal = live || base.decal;
      const points = decalPoints(decal);
      if (points.length !== decalPoints(base.decal).length) throw new Error(`Live decal topology changed at ${id}`);
      vertices.push(...points.map(point));
      if (decals[index++].depthPoint !== undefined) vertices.push(point(decal.c ?? base.decal.c));
      decalAlpha.push(live ? rounded(live.al ?? live.reveal ?? 1) : 0);
      decalRadius.push(rounded(decal.r || (decal.k === 'flame' ? decal.w : 0)));
    }
    return { vertices, sockets, decalAlpha, decalRadius };
  }

  const frames = meshes.map((mesh, index) => frame(mesh, poseDecals[index]));
  return { geometry: { scale: robotK(look, 'front'), materials, faces, decals }, frames, faceIndices,
    referenceDecals: [...referenceDecals.values()] };
}

// Run in a headless export page after the game's workshop rig has been installed.
// Coordinates stay in the model's 3D space so the app projects the same solid at any heading.
function exportLiveHeroMesh() {
  const heading = -Math.PI / 2;
  const stepCount = 12;
  const specs = ROBOTS.filter(robot => robot.weapon && robot.id !== 'iskra').map(robot =>
    ({ robot, weapon: robot.weapon, slot: SLOT_PREF[robot.weapon][0], level: 1 }));
  specs.push({ robot: ROBOTS.find(robot => robot.id === 'omega'), weapon: 'blaster', slot: 'armR', level: 1 });
  const iskra = ROBOTS.find(robot => robot.id === 'iskra');
  // Only wrists have a standalone hero asset. The native armory also
  // offers shoulder blasters, built from interchangeable mount donors.
  for (const slot of ['armL', 'armR']) {
    for (const level of [1, 4, 7]) specs.push({ robot: iskra, weapon: 'blaster', slot, level });
    for (const evolution of ['annihilator', 'needleline']) {
      specs.push({ robot: iskra, weapon: 'blaster', slot, level: WEAPON_MAX_LEVEL, evolution });
    }
  }

  function buildModel({ robot, weapon, slot, level, evolution }) {
    const parts = startPartsFor(robot);
    const form = formFor(Object.values(parts).reduce((sum, part) => sum + part.rank, 0));
    const look = makeLook(robot, parts, form, 0);
    const meshFor = (phase, moving, firing) => {
      const mounts = [{ id: evolution || weapon, evo: Boolean(evolution), lvl: level, slot,
        anim: { fire: firing ? 1 : 0 } }];
      const pose = robotPose(look, phase * 0.7, {
        static: !moving, aim: heading, hd: heading, mvDir: heading, moving: moving ? 1 : 0,
        wp: phase * TAU, dist: phase * 5 / 0.36, mounts,
      });
      if (firing) pose.kick = KICK[weapon] || 0;
      return buildRobot(look, pose);
    };
    const meshes = [meshFor(0, false, false),
      ...Array.from({ length: stepCount }, (_, index) => meshFor(index / stepCount, true, false)),
      meshFor(0, false, true)];
    const { geometry, frames } = collectLiveHeroGeometry(look, meshes, `${robot.id}/${weapon}/${slot}/${level}`, [slot]);
    return { ...geometry, idle: frames[0], walk: frames.slice(1, -1), fire: frames[frames.length - 1] };
  }

  const models = Object.fromEntries(specs.map(spec => {
    const { robot, weapon, slot, level, evolution } = spec;
    const stage = evolution ? `4-${evolution}` : workshopWeaponLevelStage(level);
    return [`${robot.id}-${weapon}-${slot}-${stage}`, buildModel(spec)];
  }));
  return { pitch: VIEW_PITCH.front, light: LIGHT, models };
}

async function withLiveHeroExportPage(operation) {
  const html = fs.readFileSync(path.join(web, 'index.html'), 'utf8');
  const scripts = [...html.matchAll(/<script src="([^\"]+\.js)"><\/script>/g)]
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
    await page.addScriptTag({ path: path.join(__dirname, 'native-armory-mesh.js') });
    await page.addScriptTag({ path: path.join(__dirname, 'native-helmet-mesh.js') });
    await page.addScriptTag({ path: path.join(__dirname, 'native-limb-mesh.js') });
    await page.addScriptTag({ path: path.join(__dirname, 'native-reactor-mesh.js') });
    if (errors.length) throw new Error(errors.join('\n'));
    await page.addScriptTag({ content: collectLiveHeroGeometry.toString() });
    return await operation(page);
  } finally {
    await browser.close();
  }
}

async function run() {
  return withLiveHeroExportPage(async page => {
    const { pitch, light, models } = await page.evaluate(exportLiveHeroMesh);
    const filename = 'LiveHeroMesh.json';
    const contents = JSON.stringify({
      data: [{ filename, idiom: 'universal' }], info: { author: 'xcode', version: 1 },
    }, null, 2) + '\n';
    for (const [key, model] of Object.entries(models)) {
      const output = path.join(catalog, `LiveHeroMesh-${key}.dataset`);
      fs.mkdirSync(output, { recursive: true });
      fs.writeFileSync(path.join(output, filename), JSON.stringify({ pitch, light, model }));
      fs.writeFileSync(path.join(output, 'Contents.json'), contents);
    }
    console.log(`Exported ${Object.keys(models).length} live hero meshes to ${catalog}`);
  });
}

if (require.main === module) run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});

module.exports = { exportLiveHeroMesh, withLiveHeroExportPage };
