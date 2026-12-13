#!/usr/bin/env node
'use strict';

const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');

const web = path.resolve(__dirname, '../../iskra');
const catalog = process.env.ISKRA_LIVE_REAPER_MESH_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');

function exportLiveReaperMesh() {
  const id = 'reaper';
  const pitch = VIEW_PITCH.front;
  const scale = BOSS_VIS[id];
  const digits = 1000000;
  const round = value => Math.round(value * digits) / digits;
  const indices = (start, end) => Array.from({ length: end - start }, (_, offset) => start + offset);
  const normalize = (point, lift = 0) => {
    if (point.length !== 3 || !point.every(Number.isFinite)) throw new Error('Invalid authored Reaper vertex');
    return [round(point[0]), round(point[1]), round(point[2] + lift)];
  };
  const edgeTriples = face => face.edges
    ? [...face.edges.flatMap(([a, b]) => [a, b, -1]),
      ...face.cond.flatMap(([a, b, adjacent]) => [a, b, -adjacent.index - 3])]
    : face.v.flatMap((vertex, index) => [vertex, face.v[(index + 1) % face.v.length], -1]);

  function build(sector, encounter) {
    const skin = encounter ? sector.id : undefined;
    const accent = encounter?.signature?.accent;
    const pal = encounterBossPal({ bid: id, campaignEncounter: encounter }, sector);
    const sample = (options = {}) => bossMesh(id, { sector: skin, accent, yaw: -Math.PI / 2,
      st: 'walk', q: 0, t: 0, expose: 0, ...options }, 1);
    const idle = sample();
    const open = sample({ expose: 1 });
    const empty = sample({ thrown: true });
    const drive = open.F.find(face => face.signalColor === '#ffe4f6');
    const driveCount = 3;
    if (!drive || open.prims.length !== idle.prims.length + driveCount ||
        empty.prims.length !== idle.prims.length - 4 || idle.prims.length < 8) {
      throw new Error(`${sector.id} Reaper is missing a drive or scythe mount`);
    }

    const isDrive = index => index >= drive.pi && index < drive.pi + driveCount;
    const armPartCount = 4;
    const armStart = open.prims.length - 2 * armPartCount;
    const armGroups = ['Shoulder', 'Elbow', 'Scythe', 'Scythe'];
    function group(partIndex) {
      if (partIndex < armStart) return 'upper';
      const offset = partIndex - armStart;
      return `reaper${armGroups[offset % armPartCount]}${offset < armPartCount ? 'Left' : 'Right'}`;
    }
    const heldParts = [open.prims[armStart + 2], open.prims[armStart + 3],
      open.prims[armStart + 6], open.prims[armStart + 7]];
    const expectedDecals = skin === 'hive' ? 0 : 2;
    if (idle.O.length !== expectedDecals || open.O.length !== expectedDecals || empty.O.length !== 0 ||
        heldParts[0].f1 - heldParts[0].f0 !== 7 || heldParts[2].f1 - heldParts[2].f0 !== 7 ||
        heldParts[1].f1 - heldParts[1].f0 !== (skin === 'hive' ? 9 : 2) ||
        heldParts[3].f1 - heldParts[3].f0 !== (skin === 'hive' ? 9 : 2)) {
      throw new Error(`${sector.id} Reaper changes its held-scythe layout`);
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
    const faces = open.F.map(face => {
      const recessed = face.tone === 'd' || face.tone === 'r';
      const contour = face.signalColor || (face.tone === 'a' ? pal.ag : recessed ? pal.ls : pal.ln);
      const tint = face.signalColor ? Array(16).fill(face.signalColor) : pal.FS[face.tone] || pal.FS.m;
      return { indices: face.v, group: group(face.pi), material: material(tint), contour, crease: contour, edges: edgeTriples(face) };
    });

    // Both samples share a planted root at z=14. The runtime applies the continuous hover and drive descent.
    const plantedLift = 7.5;
    const idleVertices = Array(open.V.length);
    const openVertices = open.V.map(point => normalize(point, plantedLift));
    const idleFaces = Array(open.F.length);
    for (const part of open.prims) {
      if (isDrive(part.i)) {
        for (let vertex = part.v0; vertex < part.v1; vertex++) idleVertices[vertex] = openVertices[vertex];
        continue;
      }
      const source = idle.prims[part.i - (part.i > drive.pi ? driveCount : 0)];
      if (part.v1 - part.v0 !== source.v1 - source.v0 || part.f1 - part.f0 !== source.f1 - source.f0) {
        throw new Error(`${sector.id} Reaper part ${part.i} changes topology through combat`);
      }
      for (let vertex = part.v0; vertex < part.v1; vertex++) {
        idleVertices[vertex] = normalize(idle.V[source.v0 + vertex - part.v0]);
      }
      for (let index = part.f0; index < part.f1; index++) {
        const face = open.F[index], base = idle.F[source.f0 + index - part.f0];
        if (face.hid || base.hid || face.tone !== base.tone || face.v.length !== base.v.length ||
            face.v.some((vertex, corner) => vertex - part.v0 !== base.v[corner] - source.v0)) {
          throw new Error(`${sector.id} Reaper face ${index} changes topology through combat`);
        }
        idleFaces[index] = base;
      }
    }

    const decals = [], decalAlpha = [], decalRadius = [];
    function addGlow(closed, opened, face, owner) {
      if (closed?.k !== 'glow' || opened?.k !== 'glow' || closed.col !== opened.col ||
          closed.r !== opened.r || closed.al !== opened.al) throw new Error(`${sector.id} Reaper changes an authored glow`);
      const point = idleVertices.push(normalize(closed.p)) - 1;
      openVertices.push(normalize(opened.p, plantedLift));
      decals.push({ kind: 'glow', face, group: owner, color: closed.col, points: [point],
        alpha: closed.al, width: 0, radius: closed.r, automaticDepth: Boolean(closed.auto) });
      decalAlpha.push(closed.al);
      decalRadius.push(closed.r);
    }
    for (const face of open.F) {
      for (const [index, decal] of (face.dec || []).entries()) {
        addGlow(idleFaces[face.index]?.dec?.[index], decal, face.index, group(face.pi));
      }
    }
    for (const [index, decal] of open.O.entries()) {
      addGlow(idle.O[index], decal, -1, index === 0 ? 'reaperScytheLeft' : 'reaperScytheRight');
    }

    const sockets = { neck: [0, 0, 0], waist: [0, 0, -1] };
    for (const [side, name] of [[-1, 'reaperScytheLeft'], [1, 'reaperScytheRight']]) {
      const holder = new Mesh();
      holder.t(side * 10, 0, 43).rz(side * 0.35).rx(0.9).t(0, 0, -11).rx(0.3).t(0, 0, -10);
      sockets[name] = normalize(holder.P(0, 0, 0));
    }
    const neutral = { vertices: idleVertices, sockets, decalAlpha, decalRadius };
    const fire = { vertices: openVertices, sockets, decalAlpha, decalRadius };
    const ventFaces = open.prims.filter(part => isDrive(part.i)).flatMap(part => indices(part.f0, part.f1));
    const primitives = open.prims.filter(part => !isDrive(part.i)).map((part, index) => {
      const planted = idle.prims[index];
      return { vertices: indices(part.v0, part.v1), faces: indices(part.f0, part.f1),
        decals: decals.flatMap((decal, index) => decal.face >= part.f0 && decal.face < part.f1 ? [index] : []),
        center: normalize(planted.c), reconfigureHash: hsh(planted.k + 3, planted.v0 % 89), group: group(part.i) };
    });

    const reaperCloaks = skin === 'neon' || skin === 'orbit' ? [] : open.prims.slice(0, 7).map((part, index) => {
      if (part.v1 - part.v0 !== 4 || part.f1 - part.f0 !== 2) {
        throw new Error(`${sector.id} Reaper cape plate ${index} is missing`);
      }
      const angle = index * TAU / 7;
      const placement = new Mesh().t(0, 0, 14).rz(angle).t(0, 6.5, 14);
      return { vertices: indices(part.v0, part.v1), pivot: normalize(placement.P(0, 0, 0)),
        axis: normalize(placement.D(1, 0, 0)), radians: round(0.32 + Math.sin(index) * 0.1) };
    });

    // Cover the source's full pose sweep at every heading, including the free blade glow radius.
    const actionSamples = [
      { st: 'walk', t: Math.PI / 4 },
      { st: 'wind', q: 1 }, { st: 'dash' },
      { st: 'throw', q: 0 }, { st: 'throw', q: 1 }, { st: 'whirl' },
      { st: 'brake', q: 0 }, { st: 'brake', q: 0.38, expose: 1 },
      { recovering: true, expose: 1 },
    ];
    const occupied = idleVertices.concat(openVertices, ...actionSamples.map(options => sample(options).V));
    const reach = Math.max(...occupied.map(([x, y]) => Math.hypot(x, y)));
    const low = Math.min(...occupied.map(([, , z]) => z));
    const high = Math.max(...occupied.map(([, , z]) => z));
    const padding = 18;
    const halfWidth = Math.ceil(reach * scale + padding);
    const bottom = Math.floor((low * Math.cos(pitch) - reach * Math.sin(pitch)) * scale - padding);
    const top = Math.ceil((high * Math.cos(pitch) + reach * Math.sin(pitch)) * scale + padding);
    const canvas = [-halfWidth, bottom, 2 * halfWidth, top - bottom];

    return { pitch, light: LIGHT, referenceRadius: BOSS_NOM[id], projectionCenter: BOSS_ZC[id], canvas,
      model: { scale, materials, faces, decals, idle: neutral, walk: [neutral], fire, primitives, ventFaces, reaperCloaks } };
  }

  return Object.fromEntries(['neon', 'orbit', 'hive', 'foundry'].map(sectorID => {
    const encounter = campaignBossSchedule(sectorID).find(entry => entry.id === id);
    const sector = encounter ? campaignSector(sectorID) : SECTORS.find(entry => entry.id === sectorID);
    if (!sector || (!encounter && !BOSS_LINEUP[sectorID]?.includes(id))) {
      throw new Error(`Missing Reaper encounter for ${sectorID}`);
    }
    return [sectorID, build(sector, encounter)];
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
    const assets = await page.evaluate(exportLiveReaperMesh);
    const filename = 'LiveReaperMesh.json';
    const contents = JSON.stringify({
      data: [{ filename, idiom: 'universal' }], info: { author: 'xcode', version: 1 },
    }, null, 2) + '\n';
    for (const [sector, asset] of Object.entries(assets)) {
      const output = path.join(catalog, `LiveReaperMesh-${sector}.dataset`);
      fs.mkdirSync(output, { recursive: true });
      fs.writeFileSync(path.join(output, filename), JSON.stringify(asset));
      fs.writeFileSync(path.join(output, 'Contents.json'), contents);
    }
    console.log(`Exported ${Object.keys(assets).length} live Reaper meshes to ${catalog}`);
  } finally {
    await browser.close();
  }
}

if (require.main === module) run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});

module.exports = { exportLiveReaperMesh };
