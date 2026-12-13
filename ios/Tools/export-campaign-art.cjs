#!/usr/bin/env node
'use strict';

// Export campaign actors and sector meshes that use the web game's models.
const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');

const web = path.resolve(__dirname, '../../iskra');
const assets = process.env.ISKRA_CAMPAIGN_ART_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');
const info = { author: 'xcode', version: 1 };

function renderSector({ sectorID, posesOnly, transitionsOnly, focusedMode, bossFilter, enemyPanelsOnly }) {
  const view = 'front';
  const pitch = VIEW_PITCH[view];
  const pixelsPerPoint = 3;
  const frames = {}, images = {};
  RENDER.k = FLOOR_K[view];
  const expedition = sectorID === 'foundry' || sectorID === 'dock';
  G.sector = expedition ? SECTORS.find(sector => sector.id === sectorID) : campaignSector(sectorID);
  G.ebullets = [];
  resetSectorRoute();

  function verifyFrame(name, context, x, y, width, height) {
    const rgba = context.getImageData(x, y, width, height).data;
    let opaque = 0;
    for (let row = 0; row < height; row++) for (let col = 0; col < width; col++) {
      if (rgba[(row * width + col) * 4 + 3] < 80) continue;
      if (Math.min(col, row, width - col - 1, height - row - 1) < 3) {
        throw new Error(`Clipped campaign sprite: ${name} at ${col},${row}`);
      }
      opaque++;
    }
    if (opaque < 100) throw new Error(`Empty campaign sprite: ${name}`);
  }

  function draw(name, mesh, palette, width, height, scale, x, y, dpr = pixelsPerPoint) {
    const canvas = makeCanvas(width, height);
    const context = canvas.getContext('2d');
    context.setTransform(scale, 0, 0, scale, x, y);
    renderMesh(context, mesh, palette, view, { dpr });
    verifyFrame(name, context, 0, 0, width, height);
    images[name] = canvas.toDataURL('image/png').split(',')[1];
  }

  function drawAnchoredTile(name, context, mesh, palette, tile, scale, anchorY = 0.27, appearance = {}) {
    context.clearRect(0, 0, tile, tile);
    context.save();
    context.setTransform(scale, 0, 0, scale, tile / 2, tile * (1 - anchorY));
    renderMesh(context, mesh, palette, view, { dpr: 4, ...appearance });
    context.restore();
    verifyFrame(name, context, 0, 0, tile, tile);
  }

  function fixture(name, mesh, palette) {
    const x = mesh.V.map(vertex => vertex[0] * pixelsPerPoint);
    const y = mesh.V.map(([, y, z]) => (-y * Math.sin(pitch) - z * Math.cos(pitch)) * pixelsPerPoint);
    const left = Math.floor(Math.min(0, ...x)) - 14, right = Math.ceil(Math.max(0, ...x)) + 14;
    const top = Math.floor(Math.min(0, ...y)) - 14, bottom = Math.ceil(Math.max(0, ...y)) + 14;
    const width = right - left, height = bottom - top;
    draw(name, mesh, palette, width, height, pixelsPerPoint, -left, -top);
    frames[name] = [width / pixelsPerPoint, height / pixelsPerPoint, -left / width, bottom / height];
  }

  function drawEnemyFamily(base, type, size) {
    const enemy = ENEMIES[type], model = EM[type];
    const palette = enemyPal(G.sector.pal, enemy.acc, false);
    function render(name, yaw, phase, pose = 'walk') {
      const mesh = eModelMesh(type, enemy.r, yaw,
        { ph: phase, mv: model.static ? 0 : 1, t: phase, pal: palette, pose }, 0);
      draw(name, mesh, palette, size, size, size / (enemy.r * 4), size / 2, size * 0.73);
    }
    render(base, Math.PI / 4, 0.15);
    for (let heading = 0; heading < 5; heading++) {
      const name = heading === 3 ? base : `${base}-heading-${heading}`;
      const yaw = (heading - 2) * Math.PI / 4;
      for (let frame = 0; frame < model.frames; frame++) {
        const phase = type === 'blinker' ? (frame + 0.5) / model.frames : frame / model.frames;
        render(`${name}-walk-${frame}`, yaw, phase);
      }
      if (type === 'saucer' || type === 'wingdrone') {
        for (const pose of ['windup', 'strike']) render(`${base}-${pose}-${heading}`, yaw, 0, pose);
      }
    }
  }

  if (enemyPanelsOnly) {
    const coreNames = { bug: 'skitter', tank: 'brute', kami: 'swarm' };
    const types = new Set(CAMPAIGN_WAVES[sectorID].flatMap(wave => Object.keys(wave.pool)));
    // Tanks and fragments can also enter in scripted formations outside the minute pools.
    types.add('tank').add('mini');
    for (const encounter of campaignBossSchedule(sectorID)) {
      if (encounter.id === 'hive') types.add('wingdrone');
      if (encounter.id === 'arachna') types.add('egg');
      if (encounter.id === 'core') types.add('kami');
    }
    if (sectorID === 'orbit') types.add('saucer').add('wingdrone');
    if (sectorID === 'hive') types.add('nest').add('charger').add('gunner');
    for (const type of types) drawEnemyFamily(`enemy-${sectorID}-${coreNames[type] || type}`, type, 192);

    // Catalog thumbnails and modes without a campaign palette use these families.
    const fallbackTypes = {
      rust: { bug: 'skitter', tank: 'brute', kami: 'swarm', gunner: 'gunner' },
      cryo: { charger: 'charger', shielder: 'shielder', egg: 'egg', mini: 'mini' },
      neon: { blinker: 'blinker', medic: 'medic' },
      orbit: { saucer: 'saucer', wingdrone: 'wingdrone' },
      hive: { splitter: 'splitter', spitter: 'spitter', eater: 'eater', nest: 'nest' },
    };
    for (const [type, name] of Object.entries(fallbackTypes[sectorID])) {
      drawEnemyFamily(`enemy-${name}`, type, 192);
    }
    if (sectorID === 'orbit') drawEnemyFamily('enemy-drone', 'wingdrone', 192);
    return { frames, images };
  }

  if (focusedMode === '--arachna-walk') {
    const legPieceCount = 16;
    function point(values) {
      if (values.length !== 3 || !values.every(Number.isFinite)) throw new Error('Invalid Arachna mesh coordinate');
      return values.map(value => Math.round(value * 1e6) / 1e6);
    }
    function original(sector, pose = {}) {
      const mesh = new Mesh(), matrices = [];
      const begin = mesh.beginPrim.bind(mesh);
      mesh.beginPrim = (...args) => {
        matrices.push(mesh.M.slice());
        return begin(...args);
      };
      BOSS_M.arachna(mesh, { sector, st: 'walk', t: 0, wp: 0, mv: 0, ...pose });
      return { mesh, matrices };
    }
    function slice(mesh, first, last, transform = point) {
      const start = mesh.prims[first], end = mesh.prims[last];
      return {
        vertices: mesh.V.slice(start.v0, end.v1).map(transform),
        faces: mesh.F.slice(start.f0, end.f1).map(face => ({
          corners: face.v.map(index => index - start.v0), tone: face.tone,
          edges: face.edges?.map(edge => edge.map(index => index - start.v0)),
          conditionalEdges: face.cond?.map(([a, b, adjacent]) => [a - start.v0, b - start.v0, adjacent.index - start.f0]),
        })),
      };
    }
    const { mesh, matrices } = original(null);
    function leg(index) {
      const matrix = matrices[index], primitive = mesh.prims[index];
      const local = ([x, y, z]) => {
        const dx = x - matrix[3], dy = y - matrix[7], dz = z - matrix[11];
        return [matrix[0] * dx + matrix[4] * dy + matrix[8] * dz,
          matrix[1] * dx + matrix[5] * dy + matrix[9] * dz,
          matrix[2] * dx + matrix[6] * dy + matrix[10] * dz];
      };
      const height = Math.max(...mesh.V.slice(primitive.v0, primitive.v1).map(value => local(value)[2]));
      return slice(mesh, index, index, value => {
        const [x, y, z] = local(value);
        return point([x, y, z / height]);
      });
    }
    function ventRig(base, open) {
      const bodyStart = base.mesh.prims[legPieceCount];
      const slides = new Map(), shutters = [];
      const position = matrix => [matrix[3], matrix[7], matrix[11]];
      const angle = matrix => Math.atan2(matrix[2], matrix[0]);
      const subtract = (a, b) => a.map((value, axis) => value - b[axis]);
      if (base.mesh.V.length !== open.mesh.V.length || base.mesh.F.length !== open.mesh.F.length ||
          base.mesh.prims.length !== open.mesh.prims.length) throw new Error('Arachna vent changes body topology');

      for (let index = legPieceCount; index < base.mesh.prims.length; index++) {
        const primitive = base.mesh.prims[index], exposed = open.mesh.prims[index];
        if (primitive.v0 !== exposed.v0 || primitive.v1 !== exposed.v1 ||
            primitive.f0 !== exposed.f0 || primitive.f1 !== exposed.f1) throw new Error('Arachna vent changes primitive layout');
        const from = base.matrices[index], to = open.matrices[index];
        const rotationY = angle(to) - angle(from);
        const vertices = [];
        if (Math.abs(rotationY) > 1e-6) {
          const pivot = position(from), delta = subtract(position(to), pivot);
          const c = Math.cos(rotationY), s = Math.sin(rotationY);
          for (let vertex = primitive.v0; vertex < primitive.v1; vertex++) {
            const [x, y, z] = subtract(base.mesh.V[vertex], pivot);
            const moved = [c * x + s * z, y, -s * x + c * z].map((value, axis) => value + pivot[axis] + delta[axis]);
            if (Math.hypot(...subtract(moved, open.mesh.V[vertex])) > 1e-6) throw new Error('Arachna shutter is not rigid');
            vertices.push(vertex - bodyStart.v0);
          }
          shutters.push({ vertices, pivot: point(pivot), delta: point(delta), rotationY });
        } else {
          for (let vertex = primitive.v0; vertex < primitive.v1; vertex++) {
            const delta = point(subtract(open.mesh.V[vertex], base.mesh.V[vertex]));
            if (delta.every(value => value === 0)) continue;
            const key = delta.join(',');
            if (!slides.has(key)) slides.set(key, { vertices: [], delta });
            slides.get(key).vertices.push(vertex - bodyStart.v0);
          }
        }
      }
      const signals = open.mesh.F.slice(bodyStart.f0).flatMap((face, index) => {
        const previous = base.mesh.F[bodyStart.f0 + index];
        if (face.v.length !== previous.v.length || face.v.some((vertex, offset) => vertex !== previous.v[offset])) {
          throw new Error('Arachna vent changes the body face layout');
        }
        return face.signalColor !== previous.signalColor ? [index] : [];
      });
      if (signals.length !== 1) throw new Error('Expected one illuminated Arachna reactor face');
      return { slides: [...slides.values()], shutters, reactorFace: signals[0] };
    }
    const partMotion = primitive => ({ center: primitive.c, reconfigureHash: hsh(primitive.k + 3, primitive.v0 % 89) });
    const lifecycle = { legs: mesh.prims.slice(0, legPieceCount).map(partMotion), bodies: {}, collarHosts: {} };
    frames.nominalRadius = BOSS_NOM.arachna;
    frames.magnification = BOSS_VIS.arachna;
    frames.pitch = pitch;
    frames.light = point(LIGHT);
    frames.thigh = leg(0);
    frames.shin = leg(1);
    frames.glows = mesh.O.map(decal => ({ center: point(decal.p), radius: decal.r, alpha: decal.al }));
    frames.bodies = {};
    const combat = {};
    for (const skin of ['common', 'cryo', 'neon', 'orbit', 'hive']) {
      const base = original(skin);
      const first = base.mesh.prims[legPieceCount];
      const bodyPieces = base.mesh.prims.slice(legPieceCount);
      if (base.mesh.F.some(face => face.dec?.length)) throw new Error('Arachna lifecycle has unsupported attached decals');
      frames.bodies[skin] = slice(base.mesh, legPieceCount, base.mesh.prims.length - 1);
      lifecycle.bodies[skin] = bodyPieces.map(primitive => ({
        vertexStart: primitive.v0 - first.v0, vertexCount: primitive.v1 - primitive.v0,
        faceStart: primitive.f0 - first.f0, faceCount: primitive.f1 - primitive.f0,
        ...partMotion(primitive),
      }));
      if (skin === 'orbit') {
        // The native collar surrounds the upper abdomen, above the lower bicone.
        const abdomen = bodyPieces.find(primitive => Math.abs(primitive.c[0]) < 1e-6 && primitive.c[1] < 0 &&
          base.mesh.F[primitive.f0].tone === 'l');
        if (!abdomen) throw new Error('Arachna collar is missing its upper abdomen');
        lifecycle.collarHosts[skin] = abdomen.i;
      }
      // Use a neutral brace to isolate movement driven by reactor exposure.
      combat[skin] = ventRig(base, original(skin, { st: 'crouch', brace: 0, expose: 1 }));
    }
    frames.palettes = Object.fromEntries(SECTORS.map(sector => {
      G.sector = campaignSector(sector);
      const campaignEncounter = campaignBossSchedule(sector.id).find(boss => boss.id === 'arachna');
      const palette = encounterBossPal({ bid: 'arachna', campaignEncounter });
      const color = rgb => [...hexToRgb(rgb), 1];
      const shades = Object.fromEntries(Object.entries(palette.FS).map(([tone, ramp]) =>
        [tone, ramp.map(step => step.slice(5, -1).split(',').map(Number))]));
      return [sector.id, { shades, edge: color(palette.ln), innerEdge: color(palette.ls), accentEdge: color(palette.ag),
        glow: color(campaignEncounter?.signature?.accent ?? BOSSES.arachna.color) }];
    }));
    frames.projectionCenter = BOSS_ZC.arachna;
    frames.combat = combat;
    frames.lifecycle = lifecycle;
    return { frames, images };
  }

  if (focusedMode === '--core-model') {
    const encounter = campaignBossSchedule('hive').find(candidate => candidate.id === 'core');
    P = { x: 0, y: -140 };
    const pose = bossPose({ bid: 'core', x: 0, y: 0, rot: 0, ai: { s: 'walk', ph: 1 }, campaignEncounter: encounter }, 0);
    // At this yaw and rotation the authored mesh is aligned to the local axes.
    const mesh = bossMesh('core', pose, 1);
    const center = BOSS_ZC.core;
    const eyeOffset = 40 + 1.5 + 3;
    const rings = mesh.O.filter(decoration => decoration.k === 'ring');
    if (mesh.prims.length !== ICO.f.length + 2 || rings.length !== 3) throw new Error('Unexpected Hive Core topology');
    function sourcePart(primitive, transform) {
      const vertices = mesh.V.slice(primitive.v0, primitive.v1).map(transform);
      const faces = mesh.F.slice(primitive.f0, primitive.f1).map(face => {
        const index = vertex => vertex - primitive.v0;
        const result = { indices: face.v.map(index), normal: face.n, tone: face.tone };
        if (face.edges) result.edges = face.edges.map(edge => edge.map(index));
        if (face.cond) result.conditionalEdges = face.cond.map(([a, b, adjacent]) => [index(a), index(b), adjacent.index - primitive.f0]);
        return result;
      });
      return { vertices, faces, spread: hsh(primitive.k + 3, primitive.v0 % 89) };
    }
    function color(css) {
      return css[0] === '#' ? [...hexToRgb(css), 1] : css.slice(5, -1).split(',').map(Number);
    }
    function direction([x, y, z]) {
      z -= center;
      const length = Math.hypot(x, y, z);
      return [x / length, y / length, z / length];
    }
    const eyePrimitive = mesh.prims.at(-1);
    const eye = sourcePart(eyePrimitive, ([x, y, z]) => [x, y - eyeOffset, z - center]);
    const lensFace = mesh.F.slice(eyePrimitive.f0, eyePrimitive.f1).findIndex(face => face.dec?.some(deco => deco.k === 'glow'));
    if (lensFace < 0) throw new Error('Missing Hive Core eye');
    const unTilt = m3rx(-1.05);
    const ringPoints = rings[0].pts.map(([x, y, z]) => m3ap(unTilt, [x / 60, y / 60, (z - center) / 60]));
    images['hive-core-soft-glow'] = glowSprite('#ffffff').toDataURL('image/png').split(',')[1];
    return { images, frames: {
      reactor: sourcePart(mesh.prims[0], direction),
      plates: mesh.prims.slice(1, -1).map(primitive => sourcePart(primitive, direction)),
      eye, lensFace, ringPoints, light: LIGHT,
      shades: Object.fromEntries(['m', 'l', 'a'].map(tone => [tone, pose.pal.FS[tone].map(color)])),
      outline: color(pose.pal.ln), accentOutline: color(pose.pal.ag),
      reactorGlow: color(BOSSES.core.color), ringColors: rings.map(ring => color(ring.col)),
    } };
  }

  if (focusedMode === '--core-node') {
    const tile = 160, columns = 16, diameter = 64, anchorY = 0.27, pivot = 22;
    const sprite = makeCanvas(tile, tile);
    const context = sprite.getContext('2d');
    const palette = bossPal('core');
    const strips = [['hive-core-shield-node', {}], ['hive-core-shield-node-hit', { flat: '#ffffff' }]]
      .map(([name, appearance]) => {
        const canvas = makeCanvas(tile * columns, tile);
        return { name, appearance, canvas, sheet: canvas.getContext('2d') };
      });
    // Keep the source pivot for decoration depth; shift the painted origin back to the ground.
    const paintAnchor = anchorY + pivot * Math.cos(pitch) / diameter;
    for (let frame = 0; frame < columns; frame++) {
      const t = frame * TAU / (columns * 1.5);
      const mesh = new Mesh();
      mesh.zc = pivot;
      BOSS_M.node(mesh, { t, idx: -3 * t });
      for (const { name, appearance, sheet } of strips) {
        drawAnchoredTile(`${name} tile ${frame}`, context, mesh, palette, tile, tile / diameter, paintAnchor, appearance);
        sheet.drawImage(sprite, tile * frame, 0);
      }
    }
    for (const { name, canvas } of strips) {
      images[name] = canvas.toDataURL('image/png').split(',')[1];
      frames[name] = [tile, tile, columns, diameter / 16, anchorY];
    }
    const portraitSize = 128;
    const portrait = makeCanvas(portraitSize, portraitSize);
    const x = 2 * tile + (tile - portraitSize) / 2;
    const y = Math.round(tile * (1 - paintAnchor) - portraitSize / 2);
    portrait.getContext('2d').drawImage(strips[0].canvas, x, y, portraitSize, portraitSize,
      0, 0, portraitSize, portraitSize);
    images['hive-core-shield-node-portrait'] = portrait.toDataURL('image/png').split(',')[1];
    return { frames, images };
  }

  if (focusedMode === '--hive-rotor' || focusedMode === '--brood-rotor') {
    const encounter = campaignBossSchedule(sectorID).find(candidate => candidate.id === 'hive');
    const model = BOSSES.hive;
    const scale = bossSc({ r: model.r, bid: 'hive' });
    const radius = HIVE_HATCH.radius * scale;
    const mouthHeight = (hiveHeight(0) + HIVE_HATCH.mouth) * scale;
    const canvas = 384;
    const poses = [['closed', 'walk', 0], ['fire', 'spiral', 2.6], ['open', 'launch', model.opening.time]];
    for (let frame = 0; frame < 4; frame++) {
      const progress = frame / 3;
      poses.push([`wind-${frame}`, 'unseal', HIVE_HATCH.unseal * (1 - progress)]);
      poses.push([`seal-${frame}`, 'seal', HIVE_HATCH.seal * (1 - progress)]);
    }
    P = { x: 0, y: 140 };
    // The six bays repeat every sixth turn; the sector's armour stays source-facing.
    for (let rotor = 0; rotor < 8; rotor++) {
      const rot = rotor * TAU / (6 * 8);
      for (const [name, state, remaining] of poses) {
        const enemy = { bid: 'hive', ai: { s: state, t: remaining }, x: 0, y: 0, rot, campaignEncounter: encounter };
        const pose = bossPose(enemy, 0);
        const mesh = bossMesh('hive', pose, scale);
        for (let bay = 0; bay < 6; bay++) {
          const angle = rot + bay * TAU / 6;
          const [x, y, z] = mesh.pa[`hiveBay${bay}`];
          if (Math.hypot(x + Math.cos(angle) * radius, y + Math.sin(angle) * radius, z - mouthHeight) > 1e-8) {
            throw new Error(`${sectorID} Hive bay ${bay} is out of place at ${rotor} ${name}`);
          }
        }
        mesh.zc = 0;
        const key = `boss-${sectorID}-hive-rotor-${rotor}-${name}`;
        draw(key, mesh, pose.pal, canvas, canvas,
          canvas / (model.r * 5), canvas / 2, canvas * 0.73, 4);
        frames[key] = [canvas, canvas];
      }
    }
    return { frames, images };
  }

  if (focusedMode === '--matriarch-leap' || focusedMode === '--colony-spider-leap') {
    const encounter = campaignBossSchedule(sectorID).find(candidate => candidate.id === 'arachna');
    const model = BOSSES.arachna;
    const scale = bossSc({ r: model.r, bid: 'arachna' });
    const canvas = 384;
    const poses = [['brace', 'crouch', 0], ['land', 'leap', 0]];
    [5, 35, 65, 95].forEach((height, frame) => poses.push([`flight-${frame}`, 'leap', height]));
    for (let heading = 0; heading < 8; heading++) {
      // SpriteKit headings are Y-up, while the web model aims in its Y-down world.
      const yaw = -heading * TAU / 8;
      const target = { tx: 140 * Math.cos(yaw), ty: 140 * Math.sin(yaw) };
      P = { x: target.tx, y: target.ty };
      for (const [name, state, height] of poses) {
        const enemy = { bid: 'arachna', ai: { s: state, ...target }, x: 0, y: 0, t: 0,
          leapH: height, campaignEncounter: encounter };
        const pose = bossPose(enemy, 0);
        const mesh = bossMesh('arachna', pose, scale);
        // The native scene supplies the arc. Export the joints at this height with the body pinned to its usual anchor.
        mesh.zc = height * scale;
        const key = `boss-${sectorID}-arachna-leap-${heading}-${name}`;
        draw(key, mesh, pose.pal, canvas, canvas,
          canvas / (model.r * 5), canvas / 2, canvas * 0.73, 4);
        frames[key] = [canvas, canvas];
      }
    }
    return { frames, images };
  }

  if (focusedMode === '--dockkeeper-gates') {
    const encounter = campaignBossSchedule('orbit').find(candidate => candidate.id === 'dockkeeper');
    const model = BOSSES.dockkeeper;
    const scale = bossSc({ r: model.r, bid: 'dockkeeper' });
    const warning = DOCKKEEPER_ATTACK.warnings[0];
    const recovery = model.opening.time;
    const canvas = 384;
    P = { x: 0, y: 140 };

    function renderGate(name, ai, attack) {
      const enemy = { bid: 'dockkeeper', x: 0, y: 0, ai, campaignEncounter: encounter, campaignAttack: attack };
      const pose = bossPose(enemy, 0);
      const mesh = bossMesh('dockkeeper', pose, scale);
      mesh.zc = 0;
      const key = `boss-orbit-dockkeeper-gate-${name}`;
      draw(key, mesh, pose.pal, canvas, canvas,
        canvas / (model.r * 5), canvas / 2, canvas * 0.73, 4);
      frames[key] = [canvas, canvas];
    }

    renderGate('idle', { s: 'walk' });
    for (let frame = 0; frame < 4; frame++) {
      const progress = frame / 3;
      for (const [index, side] of ['left', 'right'].entries()) {
        // The fixed source yaw turns the positive local hoist toward the left floor lane.
        const gates = { index, warning };
        renderGate(`${side}-warning-${frame}`, { s: 'gateWarning', t: warning * (1 - progress), gates });
        renderGate(`${side}-closed-${frame}`, { s: 'gateClosed', t: 0.14 * (1 - progress), gates });
        if (frame > 0) {
          const attack = { profile: encounter.signature, index, shapes: [], dur: encounter.signature.warning,
            t: encounter.signature.warning * progress };
          renderGate(`${side}-signature-warning-${frame}`, { s: 'walk' }, attack);
        }
      }
      if (frame > 0) {
        // Sample the drive exposure itself; the source holds maximum exposure for most of recovery.
        const openingProgress = 0.19 * (1 - Math.cbrt(1 - progress));
        renderGate(`recover-${frame}`, { s: model.opening.state, t: recovery * (1 - openingProgress) });
      }
    }
    return { frames, images };
  }

  if (focusedMode === '--reaper-routine' || focusedMode === '--core-blade-routine') {
    const encounter = campaignBossSchedule(sectorID).find(candidate => candidate.id === 'reaper');
    const model = BOSSES.reaper;
    const scale = bossSc({ r: model.r, bid: 'reaper' });
    const canvas = 384;
    const swingProgress = [0, 1 / 3, 2 / 3, 1];
    const brakeProgress = [0, 0.16, 0.38, 0.88];
    const signatureDuration = typeof encounter.signature.recovery === 'function'
      ? encounter.signature.recovery({ phase: 1 }) : encounter.signature.recovery;
    const poses = [{ action: 'idle', state: 'walk' }, { action: 'dash', state: 'dash' }];
    for (let frame = 0; frame < 4; frame++) {
      poses.push({ action: 'wind', frame, state: 'wind', remaining: 0.65 * (1 - swingProgress[frame]) });
      poses.push({ action: 'throw', frame, state: 'throw', remaining: 0.5 * (1 - swingProgress[frame]) });
      poses.push({ action: 'brake', frame, state: model.opening.state, remaining: model.opening.time * (1 - brakeProgress[frame]) });
      if (frame > 0) {
        const openingProgress = 0.19 * (1 - Math.cbrt(1 - frame / 3));
        const attack = { profile: encounter.signature, recovering: true,
          opening: { time: signatureDuration }, t: signatureDuration * openingProgress };
        poses.push({ action: 'signature-recover', frame, state: 'walk', attack });
      }
    }

    function renderRoutine(heading, headings, { state, remaining = 0, attack }, output) {
      const yaw = -heading * TAU / headings;
      P = { x: 140 * Math.cos(yaw), y: 140 * Math.sin(yaw) };
      const ai = { s: state, t: remaining, ang: yaw };
      const enemy = { bid: 'reaper', x: 0, y: 0, ai, campaignEncounter: encounter, campaignAttack: attack };
      for (const blades of ['held', 'detached']) {
        G.ebullets = blades === 'detached' ? [{ kind: 'scythe', host: enemy }] : [];
        const pose = bossPose(enemy, 0);
        // A heading bin already includes the projected effect of the local Z spin.
        pose.spin = 0;
        const mesh = bossMesh('reaper', pose, scale);
        mesh.zc = 0;
        output(mesh, pose.pal, blades);
      }
    }

    const tileScale = canvas / (model.r * 6.25);
    const whirl = { action: 'whirl', state: 'whirl' };
    // At 14 radians per second the whirl crosses more atlas poses than a normal turn.
    if (sectorID === 'orbit') {
      function renderOrbitPose(heading, headings, pose) {
        const name = pose.frame === undefined ? pose.action : `${pose.action}-${pose.frame}`;
        renderRoutine(heading, headings, pose, (mesh, palette, blades) => {
          const key = `boss-orbit-reaper-routine-${heading}-${name}-${blades}`;
          draw(key, mesh, palette, canvas, canvas, tileScale, canvas / 2, canvas * 0.73, 4);
          frames[key] = [canvas, canvas];
        });
      }
      for (let heading = 0; heading < 8; heading++) {
        for (const pose of poses) renderOrbitPose(heading, 8, pose);
      }
      for (let heading = 0; heading < 16; heading++) renderOrbitPose(heading, 16, whirl);
    } else {
      const sprite = makeCanvas(canvas, canvas);
      const context = sprite.getContext('2d');
      const actions = new Set(poses.map(pose => pose.action));
      function renderBladeStrip(heading, headings, action, tiles) {
        const key = `boss-hive-reaper-routine-${heading}-${action}`;
        const columns = tiles.length * 2;
        // The fixed scale and feet origin are preserved while giving the raised forks headroom.
        const anchorY = action === 'throw' ? 0.17 : 0.27;
        const strip = makeCanvas(canvas * columns, canvas);
        const sheet = strip.getContext('2d');
        let column = 0;
        for (const pose of tiles) {
          renderRoutine(heading, headings, pose, (mesh, palette) => {
            drawAnchoredTile(`${key} tile ${column}`, context, mesh, palette, canvas, tileScale, anchorY);
            sheet.drawImage(sprite, canvas * column, 0);
            column++;
          });
        }
        frames[key] = [canvas, canvas, columns, anchorY];
        images[key] = strip.toDataURL('image/png').split(',')[1];
      }
      for (const action of actions) {
        const tiles = poses.filter(pose => pose.action === action);
        for (let heading = 0; heading < 8; heading++) renderBladeStrip(heading, 8, action, tiles);
      }
      for (let heading = 0; heading < 16; heading++) renderBladeStrip(heading, 16, whirl.action, [whirl]);
    }
    return { frames, images };
  }

  if (focusedMode === '--warden-routine') {
    const encounter = campaignBossSchedule('orbit').find(candidate => candidate.id === 'warden');
    const model = BOSSES.warden;
    const scale = bossSc({ r: model.r, bid: 'warden' });
    const chargeDuration = WARDEN_PULSE.windup[0];
    const openingDuration = model.opening.time;
    const turnSamples = [0, 0.48, 0.50, TAU / 8, TAU / 4, TAU * 3 / 8, TAU / 2,
      -TAU * 3 / 8, -TAU / 4, -TAU / 8, -0.50, -0.48];
    const tile = 384;
    const tileScale = tile / (model.r * 5);
    const chargePoses = [0, 1 / 3, 2 / 3, 1].map(charge => ({ s: 'charge', t: chargeDuration * (1 - charge), chargeDuration }));
    const openPoses = [1 / 3, 2 / 3, 1].map(exposure => {
      const progress = 0.19 * (1 - Math.cbrt(1 - exposure));
      return { s: model.opening.state, t: openingDuration * (1 - progress) };
    });
    const poses = [...chargePoses, ...openPoses];
    const sprite = makeCanvas(tile, tile);
    const context = sprite.getContext('2d');
    for (let body = 0; body < 8; body++) {
      const yaw = -body * TAU / 8;
      for (const [direction, turn] of turnSamples.entries()) {
        const turret = yaw - turn;
        P = { x: 140 * Math.cos(turret), y: 140 * Math.sin(turret) };
        const key = `boss-orbit-warden-routine-${body}-${direction}`;
        // Adjacent tiles share the unchanged chassis and turret pixels in PNG scanlines.
        const strip = makeCanvas(tile * poses.length, tile);
        const sheet = strip.getContext('2d');
        const reach = WARDEN_PULSE.port * scale;
        const expectedX = reach * Math.cos(-turret);
        const expectedY = reach * Math.sin(-turret) * Math.sin(pitch) + BOSS_ZC.warden * scale * Math.cos(pitch);
        for (const [frame, fixture] of poses.entries()) {
          const ai = { ...fixture, yaw, ang: turret };
          const enemy = { bid: 'warden', x: 0, y: 0, ai, campaignEncounter: encounter };
          const pose = bossPose(enemy, 0);
          const mesh = bossMesh('warden', pose, scale);
          mesh.zc = 0;
          const [x, y, z] = mesh.pa.wardenPort;
          const portY = y * Math.sin(pitch) + z * Math.cos(pitch);
          if (Math.hypot(expectedX - x, expectedY - portY) > 1e-8) {
            throw new Error(`Warden emitter leaves the beam axis in ${key} tile ${frame}`);
          }
          if (frame === 0) frames[key] = [tile, tile, x, portY];
          drawAnchoredTile(`${key} tile ${frame}`, context, mesh, pose.pal, tile, tileScale);
          sheet.drawImage(sprite, tile * frame, 0);
        }
        images[key] = strip.toDataURL('image/png').split(',')[1];
      }
    }
    return { frames, images };
  }

  if (focusedMode === '--serpent-jaw') {
    const encounter = campaignBossSchedule('hive').find(candidate => candidate.id === 'serpent');
    const model = BOSSES.serpent;
    const scale = bossSc({ r: model.r, bid: 'serpent' });
    const tile = 384;
    const tileScale = tile / (model.r * 5);
    const recoveryPoses = [0.08, 0.19, 0.78, 0.88].map(progress => ({ s: model.opening.state,
      t: model.opening.time * (1 - progress) }));
    // Both the ordinary warning and lunge use exactly the same wide jaw in the source.
    const poses = [{ s: 'walk' }, { s: 'lunge' }, ...recoveryPoses];
    const sprite = makeCanvas(tile, tile);
    const context = sprite.getContext('2d');
    for (let heading = 0; heading < 8; heading++) {
      const yaw = -heading * TAU / 8;
      P = { x: 140 * Math.cos(yaw), y: 140 * Math.sin(yaw) };
      const key = `boss-hive-serpent-jaw-${heading}`;
      const strip = makeCanvas(tile * poses.length, tile);
      const sheet = strip.getContext('2d');
      for (const [frame, fixture] of poses.entries()) {
        const ai = { ...fixture, ang: yaw };
        const enemy = { bid: 'serpent', x: 0, y: 0, r: model.r, ai, campaignEncounter: encounter };
        const pose = bossPose(enemy, 0);
        const mesh = bossMesh('serpent', pose, scale);
        mesh.zc = 0;
        drawAnchoredTile(`${key} tile ${frame}`, context, mesh, pose.pal, tile, tileScale);
        sheet.drawImage(sprite, tile * frame, 0);
      }
      // The crystal siphon ends at the projected source bodyY, independent of head facing.
      frames[key] = [tile, tile, 0, model.r * 0.5 * Math.cos(pitch)];
      images[key] = strip.toDataURL('image/png').split(',')[1];
    }
    return { frames, images };
  }

  if (!bossFilter.length && !posesOnly && !transitionsOnly && (sectorID === 'neon' || sectorID === 'orbit' || sectorID === 'hive')) {
    for (const [index, obstacle] of G.sectorRoute.structures.entries()) {
      const mesh = new Mesh();
      mesh.zc = 0;
      buildStructure(mesh, obstacle, view);
      fixture(`${sectorID}-obstacle-${index + 1}`, mesh, structPal());
    }
    G.time = Math.PI / 60;
    for (const [phase, ph] of [['idle', 0], ['warning', 1], ['active', 2]]) {
      if (sectorID === 'neon') {
        for (const [end, side] of [['start', -1], ['end', 1]]) {
          const mesh = pylonMesh({ ...G.sectorRoute.hazard, ph }, HAZ.neon, side);
          fixture(`neon-pylon-${phase}-${end}`, mesh, hazPal('#8f7bff'));
        }
      } else if (sectorID === 'orbit') {
        const mesh = beaconMesh({ ...G.sectorRoute.hazard, ph }, HAZ.orbit);
        fixture(`orbit-beacon-${phase}`, mesh, hazPal('#8a96ff'));
      }
    }
    if (sectorID === 'hive') {
      const mesh = geyserMesh(G.sectorRoute.hazard, HAZ.hive, view);
      fixture('hive-geyser', mesh, hazPal('#d0486a'));
    }
  }

  const enemyTypes = {
    neon: ['blinker', 'medic'],
    cryo: ['charger', 'shielder', 'egg', 'mini'],
    orbit: ['saucer', 'wingdrone'],
    hive: ['splitter', 'spitter', 'eater', 'nest', 'coreNode'],
  }[sectorID];
  for (const id of bossFilter.length || posesOnly || transitionsOnly ? [] : enemyTypes ?? []) {
    const type = id === 'coreNode' ? 'shielder' : id;
    drawEnemyFamily(`enemy-${id}`, type, 256);
  }

  const encounters = expedition ? bossSchedule(sectorID) : campaignBossSchedule(sectorID);
  for (const id of bossFilter) {
    if (!encounters.some(encounter => encounter.id === id)) throw new Error(`No ${id} encounter in ${sectorID}`);
  }
  for (const encounter of encounters) {
    const id = encounter.id, model = BOSSES[id], profile = encounter.signature;
    if (bossFilter.length && !bossFilter.includes(id)) continue;
    const variants = (sectorID === 'rust' || sectorID === 'cryo' || expedition) && id === 'hammer' ? ['bays', 'fissures']
      : sectorID === 'cryo' && id === 'arachna' ? ['strike']
        : (sectorID === 'rust' || sectorID === 'orbit') && id === 'hive' ? ['launch'] : [];
    if (posesOnly && !variants.length) continue;
    const yaw = Math.PI / 2 - 0.55;
    const warning = profile?.warning ?? 0.96;
    const impact = profile?.activeTime ?? 0.23;
    const recovery = typeof profile?.recovery === 'number' ? profile.recovery : model.opening.time;
    P = { x: 140 * Math.cos(yaw), y: 140 * Math.sin(yaw) };
    const base = sectorID === 'rust' ? `boss-${id}` : `boss-${sectorID}-${id}`;
    const scale = BOSS_VIS[id] * model.r / BOSS_NOM[id];

    if (transitionsOnly) {
      const baseDiameter = model.r * (sectorID !== 'rust' && id === 'reaper' ? 6.25 : 5);
      const enemy = { bid: id, ai: { s: 'walk', ph: 1, ang: yaw }, x: 0, y: 0, ang: yaw, t: 0.32, rot: 0.4,
        campaignEncounter: expedition ? null : encounter };
      const pose = { ...bossPose(enemy, 0), yaw };
      function transition(kind, index, progress, size, padding, transform) {
        const mesh = bossMesh(id, pose, scale);
        mesh.zc = 0;
        transform(progress)(mesh);
        draw(`${base}-${kind}-${index}`, mesh, pose.pal, size, size,
          size / (baseDiameter * padding), size / 2, size * 0.73, 4);
      }
      [0.18, 0.28, 0.4, 0.52, 0.65, 0.79, 0.93, 1].forEach((progress, index) => {
        transition('arrival', index, progress, 672, 2.5, value => skyAssemble(value, 73));
      });
      [0.12, 0.32, 0.50, 0.68, 0.88].forEach((progress, index) => {
        transition('reconfigure', index, progress, 480, 1.4, value => explodeAnim(0.45 * Math.sin(Math.PI * value)));
      });
      continue;
    }

    function renderBoss(suffix, stage, progress, variant) {
      const rustHiveLaunch = sectorID === 'rust' && id === 'hive' && variant === 'launch';
      const basePhase = expedition ? {
        warden: [WARDEN_PULSE.windup[0], WARDEN_PULSE.impact],
        dockkeeper: [DOCKKEEPER_ATTACK.warnings[0], DOCKKEEPER_ATTACK.closed],
        reaper: [0.65, (140 + 190) / 760],
        hammer: [warning, HAMMER_CHARGE.duration],
      }[id] : null;
      const duration = rustHiveLaunch
        ? stage === 'wind' ? HIVE_HATCH.unseal : stage === 'active' ? model.opening.time : HIVE_HATCH.seal
        : stage === 'wind' ? basePhase?.[0] ?? warning : stage === 'active' ? basePhase?.[1] ?? impact : recovery;
      const elapsed = progress * duration;
      const shapeKind = variant === 'launch' ? 'beacon' : variant === 'strike' ? 'circle'
        : id === 'warden' && sectorID === 'neon' || id === 'arachna' && sectorID === 'cryo'
          || id === 'hive' && sectorID === 'orbit' && stage === 'active' ? 'beacon' : 'lane';
      const attack = !stage ? null : {
        profile, heading: yaw, index: 0, dur: warning,
        shapes: [{ kind: shapeKind, len: 140, ang: yaw }],
        t: stage === 'active' ? warning + elapsed : elapsed,
        fired: stage !== 'wind', recovering: stage === 'recover', opening: { time: recovery },
      };
      const ai = { s: stage === 'recover' && id === 'reaper' ? 'brake' : 'walk', ang: yaw,
        t: recovery - elapsed, brakeSpin: 1.4, ph: id === 'core' ? 2 : 1, laserOn: id === 'core' && stage === 'active' };
      if (rustHiveLaunch) {
        ai.s = stage === 'wind' ? 'unseal' : stage === 'active' ? 'launch' : 'seal';
        ai.t = duration - elapsed;
      }
      if (expedition && stage) {
        if (stage === 'recover') {
          ai.s = model.opening.state;
          ai.openingDuration = duration;
        }
        else if (id === 'hammer') {
          ai.s = stage === 'wind' ? 'wind' : 'charge';
          ai.windDuration = duration;
          ai.charge = { travel: progress, len: 1 };
        } else if (id === 'warden') {
          ai.s = stage === 'wind' ? 'charge' : 'impact';
          ai.chargeDuration = duration;
        } else if (id === 'dockkeeper') {
          ai.s = stage === 'wind' ? 'gateWarning' : 'gateClosed';
          ai.gates = { index: 0, warning: DOCKKEEPER_ATTACK.warnings[0] };
        } else if (id === 'reaper') ai.s = stage === 'wind' ? 'wind' : 'dash';
        ai.t = duration - elapsed;
      }
      const enemy = { bid: id, ai, x: 0, y: 0, ang: yaw, t: elapsed + 0.32, rot: 0.4,
        campaignEncounter: expedition ? null : encounter, campaignAttack: rustHiveLaunch || expedition ? null : attack };
      const pose = { ...bossPose(enemy, elapsed), yaw };
      if (stage === 'active') {
        if (!expedition && id === 'dockkeeper') pose.press = 1 - 0.38 * ease.inOutCubic(progress);
        if (!expedition && id === 'warden') pose.charge = 1 - 0.62 * ease.outCubic(progress);
        if (id === 'serpent') pose.open = lerp(1.02, 0.46, ease.inOutCubic(progress));
        if (id === 'arachna') pose.brace = 1 - 0.44 * progress;
      }
      if (variant === 'bays') {
        pose.st = 'summon';
        pose.q = stage === 'wind' ? progress : 1;
      } else if (variant === 'fissures') {
        pose.st = stage === 'recover' ? 'recover' : 'slam';
        pose.q = stage === 'wind' ? progress * 0.64 : stage === 'active' ? 0.67 + 0.33 * progress : progress;
        pose.recoverFromSlam = stage === 'recover';
      } else if (variant === 'strike' && stage === 'wind') {
        const lift = clamp((progress - 0.4) / 0.6, 0, 1);
        pose.leapH = 17 * Math.sin(lift * Math.PI);
      }
      const mesh = bossMesh(id, pose, scale);
      mesh.zc = 0;
      const size = variant === 'fissures' ? 512 : 384;
      // The finishing scythe sweeps reach farther above the feet than other chassis.
      const diameter = model.r * (id === 'reaper' ? 6.25 : 5) * size / 384;
      draw(base + suffix, mesh, pose.pal, size, size, size / diameter, size / 2, size * 0.73, 4);
    }

    if (!posesOnly) {
      renderBoss('', null, 0);
      renderBoss('-opening', 'recover', 0.42);
    }
    for (const variant of posesOnly ? variants : ['', ...variants]) {
      const stages = variant === 'bays' ? ['wind', 'active'] : ['wind', 'active', 'recover'];
      for (const stage of stages) {
        const progress = stage === 'recover' ? [0.08, 0.42, 0.83, 0.94] : [0.08, 0.32, 0.62, 0.9];
        const prefix = variant ? `-${variant}` : '';
        progress.forEach((value, frame) => renderBoss(`${prefix}-${stage}-${frame}`, stage, value, variant));
      }
    }
  }
  return { frames, images };
}

function writeJSON(filename, value) {
  fs.writeFileSync(filename, `${JSON.stringify(value, null, 2)}\n`);
}

function renderTerrain() {
  const images = {};
  const originalRandom = Math.random;
  const operationSectors = new Set(OPERATION_MISSIONS.map(mission => mission.sector));

  function renderTile(sector, seed) {
    let state = seed;
    Math.random = () => {
      state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
      return state / 0x100000000;
    };
    buildBackground(sector);
    const tile = SPR.bgTile, size = tile.width, ctx = tile.getContext('2d');
    const frame = ctx.getImageData(0, 0, size, size);
    // The web tile clips the randomized gradients at its edges. Blend only that narrow seam.
    for (const vertical of [false, true]) {
      for (let d = 0; d < 16; d++) for (let along = 0; along < size; along++) {
        const x = vertical ? along : d, y = vertical ? d : along;
        const oppositeX = vertical ? x : size - 1 - x, oppositeY = vertical ? size - 1 - y : y;
        const a = (y * size + x) * 4, b = (oppositeY * size + oppositeX) * 4;
        const mix = (1 - d / 16) / 2;
        for (let channel = 0; channel < 3; channel++) {
          const first = frame.data[a + channel], second = frame.data[b + channel];
          frame.data[a + channel] = Math.round(first + (second - first) * mix);
          frame.data[b + channel] = Math.round(second + (first - second) * mix);
        }
      }
    }
    ctx.putImageData(frame, 0, 0);
    return tile.toDataURL('image/png').split(',')[1];
  }

  try {
    for (const [index, sector] of SECTORS.entries()) {
      const campaign = campaignSector(sector);
      const seed = 0x7343A851 + index;
      const name = `arena-floor-${sector.id}`;
      images[name] = renderTile(campaign, seed);
      if (operationSectors.has(sector.id) && campaign !== sector) {
        images[`${name}-operation`] = renderTile(sector, seed);
      }
    }
  } finally {
    Math.random = originalRandom;
  }
  return { images, frames: {} };
}

async function run() {
  const sectorID = process.argv[2] ?? 'neon';
  const posesOnly = process.argv.includes('--poses-only');
  const transitionsOnly = process.argv.includes('--transitions-only');
  const terrainOnly = process.argv.includes('--terrain');
  const enemyPanelsOnly = process.argv.includes('--enemy-panels');
  const bossFilter = process.argv.find(arg => arg.startsWith('--bosses='))?.slice(9).split(',').filter(Boolean) ?? [];
  const focusedExports = {
    '--arachna-walk': ['cryo', 'ArachnaWalkModel'],
    '--hive-rotor': ['orbit', 'OrbitHiveRotorFrames'],
    '--matriarch-leap': ['orbit', 'OrbitMatriarchLeapFrames'],
    '--dockkeeper-gates': ['orbit', 'OrbitDockkeeperGateFrames'],
    '--reaper-routine': ['orbit', 'OrbitReaperRoutineFrames'],
    '--warden-routine': ['orbit', 'OrbitWardenRoutineFrames'],
    '--brood-rotor': ['hive', 'HiveBroodRotorFrames'],
    '--colony-spider-leap': ['hive', 'HiveColonySpiderLeapFrames'],
    '--serpent-jaw': ['hive', 'HiveSerpentJawFrames'],
    '--core-blade-routine': ['hive', 'HiveCoreBladeRoutineFrames'],
    '--core-model': ['hive', 'HiveCoreModel'],
    '--core-node': ['hive', 'HiveCoreShieldNodeFrames'],
  };
  const focusedModes = Object.keys(focusedExports).filter(mode => process.argv.includes(mode));
  const [focusedMode] = focusedModes;
  if (focusedMode && (focusedExports[focusedMode][0] !== sectorID || focusedModes.length > 1)) {
    throw new Error('Choose one focused export for its matching sector');
  }
  if (bossFilter.length && (terrainOnly || focusedMode)) throw new Error('--bosses applies to sector boss textures');
  const datasetName = focusedMode ? focusedExports[focusedMode][1]
    : { cryo: 'CryoWorldFrames', neon: 'NeonWorldFrames', orbit: 'OrbitWorldFrames', hive: 'HiveWorldFrames' }[sectorID];
  if (enemyPanelsOnly && (terrainOnly || focusedMode || posesOnly || transitionsOnly || bossFilter.length
      || !['rust', 'cryo', 'neon', 'orbit', 'hive'].includes(sectorID))) {
    throw new Error('Choose a single campaign sector for --enemy-panels');
  }
  if (!enemyPanelsOnly && !terrainOnly && !datasetName && !['foundry', 'dock'].includes(sectorID) &&
      !(sectorID === 'rust' && (bossFilter.length || posesOnly || transitionsOnly))) {
    throw new Error('Choose cryo, neon, orbit, hive, foundry, dock or a Rust pose export');
  }
  const html = fs.readFileSync(path.join(web, 'index.html'), 'utf8');
  const scripts = [...html.matchAll(/<script src="([^"]+\.js)"><\/script>/g)]
    .map(match => match[1]).filter(script => script !== 'js/main.js');
  if (!scripts.length) throw new Error('Missing source renderer scripts');
  const browser = await chromium.launch({ executablePath: process.env.ISKRA_CHROMIUM,
    args: ['--disable-background-networking'] });
  let exported;
  try {
    const tab = await browser.newPage();
    const errors = [];
    tab.on('pageerror', error => errors.push(error.message));
    await tab.route('**/*', route => route.abort());
    for (const script of scripts) await tab.addScriptTag({ path: path.join(web, script) });
    if (errors.length) throw new Error(errors.join('\n'));
    exported = terrainOnly ? await tab.evaluate(renderTerrain)
      : await tab.evaluate(renderSector, { sectorID, posesOnly, transitionsOnly, focusedMode, bossFilter, enemyPanelsOnly });
  } finally {
    await browser.close();
  }
  const terrainCompression = terrainOnly ? require('sharp') : null;
  for (const [name, data] of Object.entries(exported.images)) {
    const directory = path.join(assets, `${name}.imageset`), filename = `${name}.png`;
    fs.mkdirSync(directory, { recursive: true });
    const png = Buffer.from(data, 'base64');
    const output = terrainCompression ? await terrainCompression(png).removeAlpha()
      .png({ compressionLevel: 9, adaptiveFiltering: true }).toBuffer() : png;
    fs.writeFileSync(path.join(directory, filename), output);
    writeJSON(path.join(directory, 'Contents.json'), { images: [{ filename, idiom: 'universal' }], info });
  }
  if (Object.keys(exported.frames).length) {
    const dataset = path.join(assets, `${datasetName}.dataset`);
    const filename = `${datasetName}.json`;
    fs.mkdirSync(dataset, { recursive: true });
    writeJSON(path.join(dataset, 'Contents.json'), { data: [{ filename, idiom: 'universal' }], info });
    writeJSON(path.join(dataset, filename), exported.frames);
  }
  console.log(terrainOnly ? `Exported ${Object.keys(exported.images).length} floor textures`
    : focusedMode === '--arachna-walk' ? 'Exported Arachna walking geometry'
    : focusedMode === '--core-model' ? 'Exported Hive Core geometry'
    : `Exported ${Object.keys(exported.images).length} ${sectorID} campaign textures`);
}

run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
