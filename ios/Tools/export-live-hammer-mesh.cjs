#!/usr/bin/env node
'use strict';

const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');

const web = path.resolve(__dirname, '../../iskra');
const catalog = process.env.ISKRA_LIVE_HAMMER_MESH_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');

function exportLiveHammerMesh() {
  const id = 'hammer';
  const pitch = VIEW_PITCH.front;
  const heading = -Math.PI / 2;
  const referenceRadius = BOSS_NOM[id];
  const projectionCenter = BOSS_ZC[id];
  const scale = BOSS_VIS[id];
  const sine = Math.sin(pitch), cosine = Math.cos(pitch);
  const round = value => Math.round(value * 10000) / 10000;
  const roundPoint = values => values.map(round);
  const clips = [
    { name: 'walk', state: 'walk', samples: 24, gait: 4.2 },
    { name: 'wind', state: 'wind', samples: 20 },
    { name: 'charge', state: 'charge', samples: 24, gait: 9 },
    { name: 'summon', state: 'summon', samples: 24 },
    // The steep part of the swing turns the long arm through a large angle in a few frames.
    { name: 'slam', state: 'slam', samples: 96 },
    { name: 'recover', state: 'recover', samples: 48 },
    { name: 'slam-recover', state: 'recover', samples: 48, recoverFromSlam: true },
    { name: 'transition', state: 'idle', samples: 1 },
  ];

  function edgeTriples(face) {
    if (!face.edges) {
      return face.v.flatMap((vertex, index) => [vertex, face.v[(index + 1) % face.v.length], -1]);
    }
    return [...face.edges.flatMap(([a, b]) => [a, b, -1]),
      ...face.cond.flatMap(([a, b, other]) => [a, b, -other.index - 3])];
  }

  function decalPoints(decal) {
    switch (decal.k) {
    case 'line': return [decal.a, decal.b];
    case 'glow': return [decal.p];
    default: throw new Error(`Unsupported live Hammer decal ${decal.k}`);
    }
  }

  // The web model inserts the vent grilles when their lids cross a small angle. The two meshes
  // on either side of that threshold let us identify the omitted primitives by their centers.
  function closedPrimitiveMap(meshFor, openMesh) {
    let low = 0, high = 0.5;
    const closedCount = meshFor(low).prims.length;
    if (closedCount === openMesh.prims.length) throw new Error('Hammer recovery has no open vent geometry');
    for (let step = 0; step < 28; step++) {
      const middle = (low + high) / 2;
      if (meshFor(middle).prims.length === closedCount) low = middle;
      else high = middle;
    }
    const below = meshFor(low), above = meshFor(high);
    if (above.prims.length !== openMesh.prims.length) throw new Error('Unexpected Hammer vent state');
    let closed = 0;
    const map = above.prims.map(primitive => {
      const counterpart = below.prims[closed];
      if (!counterpart || primitive.f1 - primitive.f0 !== counterpart.f1 - counterpart.f0 ||
          primitive.v1 - primitive.v0 !== counterpart.v1 - counterpart.v0 ||
          Math.hypot(...primitive.c.map((value, index) => value - counterpart.c[index])) > 0.001) return -1;
      return closed++;
    });
    if (closed !== closedCount) throw new Error('Unable to match closed Hammer vent primitives');
    return map;
  }

  function packClip(appearance, clip) {
    const { pal } = appearance;
    const transition = clip.name === 'transition';
    const meshFor = (phase, state = clip.state) => bossMesh(id, {
      ...appearance, st: state, yaw: heading, t: 0, q: clip.gait ? 0 : phase,
      wp: clip.gait ? phase * TAU : 0, recoverFromSlam: Boolean(clip.recoverFromSlam),
    }, 1);
    const referenceMesh = meshFor(clip.state === 'recover' ? 0.5 : clip.state === 'summon' ? 1 : 0);
    const omitted = clip.state === 'recover' ? closedPrimitiveMap(meshFor, referenceMesh) : null;
    const closedCount = omitted?.filter(index => index >= 0).length;
    const materials = [], materialIndices = new Map();
    function material(colors) {
      const key = colors.join('|');
      if (!materialIndices.has(key)) {
        materialIndices.set(key, materials.length);
        materials.push(colors);
      }
      return materialIndices.get(key);
    }
    const faces = referenceMesh.F.map(face => {
      if (face.hid) throw new Error('Unexpected hidden face in authored Hammer combat rig');
      const recessed = face.tone === 'd' || face.tone === 'r';
      const contour = face.signalColor || (face.tone === 'a' ? pal.ag : recessed ? pal.ls : pal.ln);
      const shades = face.signalColor ? Array(16).fill(face.signalColor) : pal.FS[face.tone] || pal.FS.m;
      return { indices: face.v, group: 'upper', material: material(shades), contour, crease: contour, edges: edgeTriples(face) };
    });

    const attached = referenceMesh.F.flatMap(face => (face.dec || []).map((decal, index) =>
      ({ decal, face: face.index, index })));
    // The claw is always the last free glow; summoning can insert a second at the back hatch.
    const free = referenceMesh.O.map((decal, index) => ({ decal, face: -1, index: referenceMesh.O.length - index }));
    const accents = [...attached, ...free];
    let nextPoint = referenceMesh.V.length;
    const decals = accents.map(({ decal, face }) => {
      const entry = { kind: decal.k, face, group: 'upper', color: decal.col,
        points: decalPoints(decal).map(() => nextPoint++),
        alpha: decal.al ?? 1, width: decal.w || 0, radius: decal.r || 0 };
      if (face < 0 && decal.k === 'glow' && decal.auto && !decal.under) entry.automaticDepth = true;
      return entry;
    });

    function frame(mesh) {
      const vertices = Array(referenceMesh.V.length);
      const sourceFaces = Array(referenceMesh.F.length);
      const useClosed = mesh.prims.length !== referenceMesh.prims.length;
      if (useClosed && (!omitted || mesh.prims.length !== closedCount)) {
        throw new Error(`Hammer ${clip.name} changes primitive topology`);
      }
      for (const [index, base] of referenceMesh.prims.entries()) {
        const primitive = mesh.prims[useClosed ? omitted[index] : index];
        if (!primitive) {
          // The absent grille keeps its addresses for later poses and contributes zero face area.
          vertices.fill(roundPoint(base.c), base.v0, base.v1);
          continue;
        }
        if (base.v1 - base.v0 !== primitive.v1 - primitive.v0 || base.f1 - base.f0 !== primitive.f1 - primitive.f0) {
          throw new Error(`Hammer ${clip.name} changes primitive shape at ${index}`);
        }
        for (let offset = 0; offset < base.v1 - base.v0; offset++) {
          vertices[base.v0 + offset] = roundPoint(mesh.V[primitive.v0 + offset]);
        }
        for (let offset = 0; offset < base.f1 - base.f0; offset++) {
          const reference = referenceMesh.F[base.f0 + offset], source = mesh.F[primitive.f0 + offset];
          if (source.hid || reference.tone !== source.tone || reference.signalColor !== source.signalColor ||
              source.v.length !== reference.v.length ||
              source.v.some((vertex, index) => vertex - primitive.v0 !== reference.v[index] - base.v0)) {
            throw new Error(`Hammer ${clip.name} changes face layout at ${reference.index}`);
          }
          sourceFaces[reference.index] = source;
        }
      }

      const decalAlpha = [], decalRadius = [];
      for (const [index, { decal: base, face, index: sourceIndex }] of accents.entries()) {
        const live = face < 0 ? mesh.O.at(-sourceIndex) : sourceFaces[face]?.dec?.[sourceIndex];
        const decal = live || base;
        const points = decalPoints(decal);
        if (decal.k !== base.k || decal.col !== base.col || points.length !== decals[index].points.length) {
          throw new Error(`Hammer ${clip.name} changes decal layout at ${face}:${sourceIndex}`);
        }
        vertices.push(...points.map(roundPoint));
        decalAlpha.push(live ? round(live.al ?? 1) : 0);
        decalRadius.push(live ? round(live.r || 0) : 0);
      }
      const sockets = Object.fromEntries(Object.entries(mesh.pa).map(([name, point]) => [name, roundPoint(point)]));
      if (!sockets.hammerStrike) throw new Error('Missing authored Hammer contact socket');
      return { vertices, sockets, decalAlpha, decalRadius };
    }

    const walk = transition ? [frame(referenceMesh)] : Array.from({ length: clip.samples }, (_, index) =>
      frame(meshFor(index / (clip.gait ? clip.samples : clip.samples - 1))));
    const idle = clip.name === 'walk' ? frame(meshFor(0, 'idle')) : walk[0];
    const model = { scale, materials, faces, decals, idle, walk, fire: idle };
    if (transition) {
      const indexRange = (start, end) => Array.from({ length: end - start }, (_, index) => start + index);
      model.primitives = referenceMesh.prims.map(primitive => ({
        vertices: indexRange(primitive.v0, primitive.v1), faces: indexRange(primitive.f0, primitive.f1),
        decals: decals.flatMap((decal, index) => decal.face >= primitive.f0 && decal.face < primitive.f1 ? [index] : []),
        center: primitive.c, reconfigureHash: hsh(primitive.k + 3, primitive.v0 % 89),
      }));
    }
    return { pitch, light: LIGHT, referenceRadius, projectionCenter, loop: Boolean(clip.gait),
      framePeriod: clip.gait ? TAU / clip.gait : 1, model };
  }

  function canvasFor(assets) {
    let reach = 0, low = 0, high = 0, glow = 0;
    for (const { model } of assets) {
      for (const frame of [model.idle, ...model.walk]) {
        for (const [x, y, z] of frame.vertices) {
          reach = Math.max(reach, Math.hypot(x, y));
          low = Math.min(low, z);
          high = Math.max(high, z);
        }
        glow = Math.max(glow, ...frame.decalRadius);
      }
    }
    const padding = Math.ceil(5 + glow * scale);
    const across = Math.ceil(reach * scale + padding);
    const bottom = Math.floor((low * cosine - reach * sine) * scale - padding);
    const top = Math.ceil((high * cosine + reach * sine) * scale + padding);
    return [-across, bottom, 2 * across, top - bottom];
  }

  const assets = {};
  for (const sector of SECTORS) {
    const campaignEncounter = campaignBossSchedule(sector.id).find(encounter => encounter.id === id);
    const expedition = !campaignEncounter && BOSS_LINEUP[sector.id]?.includes(id);
    if (!campaignEncounter && !expedition) continue;
    G.sector = expedition ? sector : campaignSector(sector);
    P = { x: 0, y: -1 };
    const appearance = bossPose({ bid: id, ai: { s: 'walk' }, x: 0, y: 0, t: 0, campaignEncounter }, 0);
    const tracks = clips.map(clip => packClip(appearance, clip));
    const canvas = canvasFor(tracks.filter(asset => !asset.model.primitives));
    clips.forEach(({ name }, index) => {
      const track = tracks[index];
      assets[`${sector.id}-${name}`] = track.model.primitives ? track : { ...track, canvas };
    });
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
    const assets = await page.evaluate(exportLiveHammerMesh);
    const filename = 'LiveHammerMesh.json';
    const contents = JSON.stringify({
      data: [{ filename, idiom: 'universal' }], info: { author: 'xcode', version: 1 },
    }, null, 2) + '\n';
    for (const [key, asset] of Object.entries(assets)) {
      const output = path.join(catalog, `LiveHammerMesh-${key}.dataset`);
      fs.mkdirSync(output, { recursive: true });
      fs.writeFileSync(path.join(output, filename), JSON.stringify(asset));
      fs.writeFileSync(path.join(output, 'Contents.json'), contents);
    }
    console.log(`Exported ${Object.keys(assets).length} live Hammer clips to ${catalog}`);
  } finally {
    await browser.close();
  }
}

if (require.main === module) run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});

module.exports = { exportLiveHammerMesh };
