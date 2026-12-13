#!/usr/bin/env node
'use strict';

// Export the original models for SpriteKit and SwiftUI. The app only ships the PNGs.
// Run with Node.js, Playwright, pngjs and Playwright Chromium installed.
// ISKRA_CHROMIUM can point to an existing Chromium executable.
const { chromium } = require('playwright');
const { PNG } = require('pngjs');
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');

const app = path.resolve(__dirname, '../IskraIOS');
const assets = path.join(app, 'Assets.xcassets');
const web = path.resolve(__dirname, '../../iskra');

// This function runs only in the export browser, with the original renderers loaded.
function renderAssets() {
  const images = {};
  const actorMuzzles = {};
  const actorFrames = {};
  const portraitSize = 512;
  const combatPitch = VIEW_PITCH.front;
  const combatPivot = 0.73;
  const pixelsPerPoint = 3;
  const actorPhases = 8;
  const rust = campaignSector('rust');
  const nativeRobots = ['iskra', 'osa'];
  const enemyTypes = { skitter: 'bug', brute: 'tank', gunner: 'gunner', swarm: 'kami', drone: 'wingdrone' };

  function draw(canvas, mesh, palette, scale, x, y, options = {}) {
    const context = canvas.getContext('2d');
    context.setTransform(scale, 0, 0, scale, x, y);
    // Match Retina outlines after the exported texture is downscaled by UIKit/SpriteKit.
    renderMesh(context, mesh, palette, 'front', { dpr: 3, ...options });
    context.resetTransform();
  }

  function bounds(meshes, pitch, only) {
    const sine = Math.sin(pitch), cosine = Math.cos(pitch);
    let left = Infinity, right = -Infinity, top = Infinity, bottom = -Infinity;
    for (const mesh of meshes) {
      const vertices = only ? mesh.prims.filter(part => part.g === only)
        .flatMap(part => mesh.V.slice(part.v0, part.v1)) : mesh.V;
      for (const [x, y, z] of vertices) {
        const projectedY = -y * sine - (z - mesh.zc) * cosine;
        left = Math.min(left, x); right = Math.max(right, x);
        top = Math.min(top, projectedY); bottom = Math.max(bottom, projectedY);
      }
    }
    if (![left, right, top, bottom].every(Number.isFinite)) throw new Error('Empty model bounds');
    return { left, right, top, bottom };
  }

  function fit(meshes, size, pitch, coverage, only) {
    const b = bounds(meshes, pitch, only);
    const scale = size * coverage / Math.max(b.right - b.left, b.bottom - b.top);
    return { scale, x: size / 2 - (b.left + b.right) * scale / 2, y: size / 2 - (b.top + b.bottom) * scale / 2 };
  }

  function save(name, canvas, minimumMargin = 3) {
    const w = canvas.width, h = canvas.height;
    const pixels = canvas.getContext('2d').getImageData(0, 0, w, h).data;
    // Reject empty renders and hard clipping. Very faint emitter halos may touch a margin.
    let painted = 0, left = w, right = -1, top = h, bottom = -1;
    for (let y = 0; y < h; y++) {
      for (let x = 0; x < w; x++) {
        if (pixels[(y * w + x) * 4 + 3] < 80) continue;
        painted++;
        left = Math.min(left, x); right = Math.max(right, x);
        top = Math.min(top, y); bottom = Math.max(bottom, y);
      }
    }
    if (painted < 16 || (name !== 'AppIcon' && Math.min(left, top, w - 1 - right, h - 1 - bottom) < minimumMargin)) {
      throw new Error(`${name} has invalid alpha bounds ${[left, top, right, bottom]} (${painted} pixels)`);
    }
    images[name] = canvas.toDataURL('image/png').split(',')[1];
  }

  function bindMuzzle(mesh, slot) {
    const anchor = mesh.anchors[slot];
    if (!anchor || mesh.prims.some(primitive => primitive.anchors?.includes(anchor))) return anchor;
    // The basic blaster records the muzzle without a face. Move it with the closest
    // actual weapon surface when the source mesh animation separates the plates.
    let owner, distance = Infinity;
    for (const primitive of mesh.prims) {
      if (primitive.slot !== slot) continue;
      for (let index = primitive.f0; index < primitive.f1; index++) {
        const face = mesh.F[index];
        if (!face.v.length) continue;
        const center = face.v.reduce((sum, vertex) => sum.map((value, axis) =>
          value + mesh.V[vertex][axis] / face.v.length), [0, 0, 0]);
        const separation = Math.hypot(...center.map((value, axis) => value - anchor.p[axis]));
        if (separation >= distance) continue;
        distance = separation;
        owner = primitive;
      }
    }
    if (!owner) throw new Error(`Missing emitter surface for ${slot}`);
    (owner.anchors ||= []).push(anchor);
    return anchor;
  }

  function splitPose(mesh, progress, yaw, scale) {
    // At departure and after reassembly the mesh is exactly the standing pose.
    if (progress <= 0 || progress >= 1) return [];
    const matrices = new Map(), trails = [];
    const dx = Math.cos(yaw), dy = Math.sin(yaw);
    const distance = 640 * 0.22;
    // The original split follows one staggered quadratic arc per body section.
    // Seed the bend and hinge spin so all frames share the same trajectories.
    for (const [index, section] of SPLIT_PARTS.entries()) {
      const step = ease.inOutCubic(clamp((progress - section.d) / 0.9, 0, 1));
      const bend = (index % 2 ? 1 : -1) * lerp(28, 64, hsh(index, 41));
      const spin = lerp(-2.4, 2.4, hsh(index, 49));
      const axis = [lerp(-1, 1, hsh(index, 13)), lerp(-1, 1, hsh(index, 21)), lerp(-0.4, 0.4, hsh(index, 29))];
      const position = phase => {
        const forward = distance * (phase - progress);
        const lateral = 2 * (1 - phase) * phase * bend;
        return [dx * forward - dy * lateral, (dy * forward + dx * lateral) * FLOOR_K.front];
      };
      if (step > 0.02 && step < 0.99) {
        trails.push(Array.from({ length: 9 }, (_, sample) => position(Math.max(0, step - sample * 0.04))));
      }
      const [x, y] = position(step);
      const lift = Math.sin(step * Math.PI);
      const joint = section.only === 'arms' ? (section.armSide > 0 ? 'jR' : 'jL') : section.only;
      const name = section.only === 'arms' ? `arms${section.armSide}` : section.only;
      const center = mesh.pa[joint] || [0, 0, ZC];
      matrices.set(name, animMat(center, x / scale, -y / (scale * Math.sin(combatPitch)),
        lift * 7, ...axis, lift * spin * 1.4, 1));
    }
    const group = piece => piece.g === 'arms' ? `arms${piece.side}` : piece.g;
    mesh.animate(piece => ({ m: matrices.get(group(piece)) }), decal => matrices.get(group(decal)));
    return trails;
  }

  function saveActor(texture, mesh, palette, scale, muzzle, trails) {
    mesh.zc = 0;
    const b = bounds([mesh], combatPitch);
    const margin = 18;
    const trailPoints = trails.flat();
    const left = Math.floor(Math.min(0, scale * b.left, ...trailPoints.map(point => point[0])) * pixelsPerPoint) - margin;
    const right = Math.ceil(Math.max(0, scale * b.right, ...trailPoints.map(point => point[0])) * pixelsPerPoint) + margin;
    const top = Math.floor(Math.min(0, scale * b.top, ...trailPoints.map(point => point[1])) * pixelsPerPoint) - margin;
    const bottom = Math.ceil(Math.max(0, scale * b.bottom, ...trailPoints.map(point => point[1])) * pixelsPerPoint) + margin;
    const canvas = makeCanvas(right - left, bottom - top);
    const context = canvas.getContext('2d');
    context.setTransform(pixelsPerPoint, 0, 0, pixelsPerPoint, -left, -top);
    for (const trail of trails) {
      context.beginPath();
      for (const [index, [x, y]] of trail.entries()) index ? context.lineTo(x, y) : context.moveTo(x, y);
      context.lineCap = 'round';
      context.strokeStyle = 'rgba(70,227,255,0.28)'; context.lineWidth = 2.4; context.stroke();
      context.strokeStyle = 'rgba(234,246,255,0.55)'; context.lineWidth = 0.8; context.stroke();
    }
    draw(canvas, mesh, palette, pixelsPerPoint * scale, -left, -top, { pitch: combatPitch });
    save(texture, canvas);
    // Position each tightly cropped image at the same floor point in SpriteKit.
    actorFrames[texture] = [canvas.width / pixelsPerPoint, canvas.height / pixelsPerPoint,
      -left / canvas.width, bottom / canvas.height].map(value => Math.round(value * 1e6) / 1e6);
    actorMuzzles[texture] = [muzzle.p[0] * scale,
      (muzzle.p[1] * Math.sin(combatPitch) + muzzle.p[2] * Math.cos(combatPitch)) * scale]
      .map(value => Math.round(value * 1000) / 1000);
  }

  for (const robot of ROBOTS) {
    const parts = startPartsFor(robot);
    const look = makeLook(robot, parts, 0, 0);
    const primaryYaw = Math.PI / 2 - 0.5;
    const makePose = yaw => buildRobot(look, robotPose(look, 0, { static: true, aim: yaw, hd: yaw }));
    const turnAngles = Array.from({ length: 24 }, (_, frame) => Math.PI / 2 + frame * Math.PI / 12);
    const portrait = makePose(primaryYaw);
    const turns = nativeRobots.includes(robot.id) ? turnAngles.map(makePose) : [];
    const frame = fit([portrait, ...turns], portraitSize, VIEW_PITCH.front, 0.82);
    const drawPortrait = (name, mesh) => {
      const canvas = makeCanvas(portraitSize, portraitSize);
      draw(canvas, mesh, look.pal, frame.scale, frame.x, frame.y, { dpr: 4 });
      save(name, canvas);
    };
    drawPortrait(`robot-${robot.id}`, portrait);
    turns.forEach((mesh, index) => drawPortrait(`robot-${robot.id}-turn-${index}`, mesh));

    if (!nativeRobots.includes(robot.id)) continue;
    const mounts = robot.weapon ? [{ id: robot.weapon, lvl: 1, slot: SLOT_PREF[robot.weapon][0] }] : [];
    const firingMounts = mounts.map(mount => ({ ...mount, anim: { fire: 1 } }));
    for (let direction = 0; direction < 8; direction++) {
      // Canvas points down while SpriteKit points up.
      const yaw = -direction * Math.PI / 4;
      const base = `actor-${robot.id}-${direction}`;
      const actor = (suffix, time, { stride, dash, power = 0, expansion = 0, firing = false } = {}) => {
        const state = power ? makeLook(robot, parts, 0, power) : look;
        const walking = stride !== undefined;
        const pose = robotPose(state, time, {
          static: !walking, aim: yaw, hd: yaw, moving: walking ? 1 : 0, mvDir: yaw,
          wp: walking ? stride * TAU : 0, mounts: firing ? firingMounts : mounts,
        });
        // Keep a standing robot's feet fixed and use the same weapon and body recoil as the live model.
        if (firing) pose.kick = KICK[robot.weapon];
        const mesh = buildRobot(state, pose);
        const texture = base + suffix;
        const scale = robotK(state, 'front');
        const muzzle = bindMuzzle(mesh, mounts[0]?.slot);
        if (!muzzle) throw new Error(`Missing muzzle for ${texture}`);
        if (expansion) explodeAnim(expansion)(mesh);
        const trails = dash === undefined ? [] : splitPose(mesh, dash, yaw, scale);
        saveActor(texture, mesh, state.pal, scale, muzzle, trails);
      };
      actor('', 0.19);
      if (robot.weapon === 'blaster') actor('-fire', 0.19, { firing: true });
      for (let index = 0; index < actorPhases; index++) {
        const stride = index / actorPhases;
        const progress = index / (actorPhases - 1);
        const overdriveTime = progress * 0.85;
        const expansion = overdriveTime < 0.55 ? 0.05 * seg(overdriveTime, 0.1, 0.55)
          : odOpen(overdriveTime) + 0.22 * (1 - ease.outBack(seg(overdriveTime, 0.55, 0.85)));
        actor(`-walk-${index}`, stride * 0.7, { stride });
        if (robot.weapon === 'blaster') actor(`-walk-${index}-fire`, stride * 0.7, { stride, firing: true });
        const dashTime = progress === 0 || progress === 1 ? 0.19 : progress * 0.22;
        actor(`-dash-${index}`, dashTime, { dash: progress });
        actor(`-overdrive-${index}`, overdriveTime, { power: ease.inOutCubic(seg(overdriveTime, 0.1, 0.55)), expansion });
        actor(`-overdrive-walk-${index}`, stride * 0.7, { stride, power: 1, expansion: odOpen(stride * 0.7) });
      }
    }
  }

  for (const [kind, type] of Object.entries(enemyTypes)) {
    const definition = ENEMIES[type];
    const palette = enemyPal(rust.pal, definition.acc, false);
    const model = EM[type];
    const drawEnemyTexture = (name, yaw, ph, mv, t, size = 192) => {
      const mesh = eModelMesh(type, definition.r, yaw, { ph, mv, t, pal: palette, pose: 'walk' }, 0);
      const canvas = makeCanvas(size, size);
      draw(canvas, mesh, palette, size / (definition.r * 4), size / 2, size * combatPivot, { pitch: combatPitch });
      save(name, canvas, size === 192 ? 3 : 1);
    };
    drawEnemyTexture(`enemy-${kind}`, Math.PI / 4, 0.15, 0.5, 1);
    // Right-facing half of the source yaw range; SpriteKit mirrors it on the left.
    for (let heading = 0; heading < 5; heading++) {
      const yaw = (heading - 2) * Math.PI / 4;
      const name = heading === 3 ? `enemy-${kind}` : `enemy-${kind}-heading-${heading}`;
      for (let frame = 0; frame < model.frames; frame++) {
        // The spark drone's blades are symmetric across half a turn.
        const ph = frame / model.frames * (type === 'kami' ? 0.5 : 1);
        drawEnemyTexture(`${name}-walk-${frame}`, yaw, ph, model.static ? 0 : 1, 0, 256);
      }
    }
  }

  // Match drawDrones and drawOdSwarm. Both use the low hexagonal source
  // body, with the original weapon and wasp accents and the lens at +x.
  for (const [name, accent] of [['drone', WEAPONS.drones.color], ['wasp', '#ffef5c']]) {
    const mesh = new Mesh();
    mesh.zc = 0;
    droneMesh(mesh, 0, 16, false, deepen(accent));
    const size = 96;
    const frame = fit([mesh], size, combatPitch, 0.78);
    const canvas = makeCanvas(size, size);
    draw(canvas, mesh, vpal(accent), frame.scale, frame.x, frame.y, { pitch: combatPitch, dpr: 3 });
    save(`orbit-${name}`, canvas);
  }

  function bossAttackPose(encounter, base, phase, progress) {
    const yaw = base.yaw;
    const warning = encounter.signature?.warning || 0.96;
    const active = encounter.signature?.activeTime || (encounter.id === 'hive' ? 1.13 : 0.62);
    const recovery = encounter.signature?.recovery || BOSSES[encounter.id].opening.time;
    const elapsed = phase === 'wind' ? warning * progress : phase === 'active' ? active * progress : recovery * progress;
    const attack = {
      profile: { ...encounter.signature, recovery }, heading: yaw,
      shapes: [{ len: 140, ang: yaw }], index: 0, dur: warning,
      t: phase === 'active' ? warning + elapsed : elapsed,
      fired: phase !== 'wind', recovering: phase === 'recover', opening: { time: recovery },
    };
    const hammer = encounter.id === 'hammer';
    const ai = {
      s: hammer ? { wind: 'wind', active: 'charge', recover: 'recover' }[phase] : 'walk',
      ang: yaw, yaw, windDuration: warning, openingDuration: recovery,
      t: (phase === 'wind' ? warning : recovery) - elapsed,
      charge: { len: 140, travel: 140 * progress },
    };
    if (encounter.id === 'hive' && phase === 'active') ai.s = 'spiral';
    P = { x: 140 * Math.cos(yaw), y: 140 * Math.sin(yaw) };
    const enemy = {
      bid: encounter.id, ai, x: 0, y: 0, ang: yaw, t: elapsed, rot: base.rot + elapsed * 1.07,
      campaignEncounter: encounter, campaignAttack: hammer ? null : attack,
    };
    const action = { ...base, ...bossPose(enemy, elapsed), yaw };
    if (phase === 'active') {
      // The 2D capture advances the native mechanism during held-impact states.
      if (encounter.id === 'dockkeeper') action.press = 1 - 0.38 * ease.inOutCubic(progress);
      if (encounter.id === 'warden') action.charge = 1 - 0.62 * ease.outCubic(progress);
      if (encounter.id === 'serpent') action.open = lerp(1.02, 0.46, ease.inOutCubic(progress));
    }
    return action;
  }

  G.sector = rust;
  for (const encounter of campaignBossSchedule('rust')) {
    const id = encounter.id;
    const definition = BOSSES[id];
    const accent = encounter.signature?.accent || definition.color;
    // This is the campaign tint and weak-point pose used by the native web encounter.
    const palette = encounterBossPal({ bid: id, campaignEncounter: encounter }, rust);
    const pose = { sector: rust.id, accent, st: 'walk', q: 0, wp: 0.6, t: 1, rot: 0.4,
      open: id === 'serpent' ? 0.18 : 0, fire: 0, ph: 1, idx: 1, pal: palette, yaw: Math.PI / 2 - 0.55 };
    const scale = BOSS_VIS[id] * definition.r / BOSS_NOM[id];
    const size = 384;
    const drawBossTexture = (name, currentPose) => {
      const mesh = bossMesh(id, currentPose, scale);
      mesh.zc = 0;
      const canvas = makeCanvas(size, size);
      draw(canvas, mesh, currentPose.pal, size / (definition.r * 5), size / 2, size * combatPivot, { pitch: combatPitch, dpr: 4 });
      save(name, canvas);
    };
    drawBossTexture(`boss-${id}`, pose);
    drawBossTexture(`boss-${id}-opening`, { ...pose, st: id === 'hive' ? 'launch' : 'recover', q: 0.45,
      expose: 0.82, open: 0.82, press: 0.23, recoverFromSlam: id === 'hammer' });
    for (const phase of ['wind', 'active', 'recover']) {
      // Capture the rise, open hold, and both steps of the closing movement.
      const samples = phase === 'recover' ? [0.08, 0.42, 0.83, 0.94] : [0.08, 0.32, 0.62, 0.9];
      samples.forEach((progress, index) => {
        drawBossTexture(`boss-${id}-${phase}-${index}`, bossAttackPose(encounter, pose, phase, progress));
      });
    }
  }

  buildItemSprites();
  save('pickup-experience', SPR.gems[0].cv);
  save('pickup-scrap', SPR.items.scrap.cv);
  save('pickup-repair', SPR.items.heal.cv);

  const robot = ROBOTS.find(item => item.id === 'iskra');
  const look = makeLook(robot, startPartsFor(robot), 0, 0);
  const mesh = buildRobot(look, robotPose(look, 0, { static: true, aim: Math.PI / 2 - 0.24 }));
  const size = 1024;
  const icon = makeCanvas(size, size);
  const context = icon.getContext('2d', { alpha: false });
  const glow = context.createRadialGradient(512, 460, 48, 512, 512, 650);
  glow.addColorStop(0, '#133b54'); glow.addColorStop(1, '#070e1c');
  context.fillStyle = glow;
  context.fillRect(0, 0, size, size);
  context.strokeStyle = '#25556a';
  context.lineWidth = 3;
  for (let offset = 48; offset < size; offset += 96) {
    context.beginPath(); context.moveTo(offset, 0); context.lineTo(offset, size); context.stroke();
    context.beginPath(); context.moveTo(0, offset); context.lineTo(size, offset); context.stroke();
  }
  context.strokeStyle = '#37798e'; context.lineWidth = 8;
  context.beginPath(); context.arc(512, 500, 372, 0, 2 * Math.PI); context.stroke();
  context.strokeStyle = '#80d9e7'; context.lineWidth = 12;
  for (const angle of [0, Math.PI / 2, Math.PI, 3 * Math.PI / 2]) {
    context.beginPath();
    context.moveTo(512 + Math.cos(angle) * 388, 500 + Math.sin(angle) * 388);
    context.lineTo(512 + Math.cos(angle) * 420, 500 + Math.sin(angle) * 420);
    context.stroke();
  }
  const iconPitch = 0.29;
  const iconFrame = fit([mesh], size, iconPitch, 0.57, 'head');
  draw(icon, mesh, look.pal, iconFrame.scale, iconFrame.x, iconFrame.y, { pitch: iconPitch, dpr: 11, only: 'head' });
  save('AppIcon', icon);

  document.getElementById('export').textContent = JSON.stringify({ images, actorMuzzles, actorFrames });
}

function writeJSON(filename, value) {
  fs.writeFileSync(filename, `${JSON.stringify(value, null, 2)}\n`);
}

async function exportAssets() {
  const index = fs.readFileSync(path.join(web, 'index.html'), 'utf8');
  const scripts = [...index.matchAll(/<script src="([^\"]+\.js)"><\/script>/g)]
    .map(match => match[1]).filter(script => script !== 'js/main.js');
  if (!scripts.length) throw new Error('Missing source renderer scripts');
  const tags = scripts.map(script => `<script src="/${script}"></script>`);
  const page = ['<!doctype html><meta charset="utf-8">', '<pre id="error"></pre>',
    '<script type="application/json" id="export"></script>', ...tags,
    `<script>try { (${renderAssets.toString()})(); } catch (error) { document.getElementById('error').textContent = error.stack; }</script>`].join('\n');
  const allowedScripts = new Map(scripts.map(script => [`/${script}`, fs.readFileSync(path.join(web, script))]));
  const server = http.createServer((request, response) => {
    if (request.url === '/') {
      response.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' }).end(page);
    } else if (allowedScripts.has(request.url)) {
      response.writeHead(200, { 'Content-Type': 'text/javascript; charset=utf-8' }).end(allowedScripts.get(request.url));
    } else {
      response.writeHead(404).end();
    }
  });
  await new Promise((resolve, reject) => server.once('error', reject).listen(0, '127.0.0.1', resolve));
  const origin = `http://127.0.0.1:${server.address().port}/`;
  let renderedAssets;
  let browser;
  try {
    browser = await chromium.launch({ executablePath: process.env.ISKRA_CHROMIUM,
      args: ['--disable-background-networking'] });
    const tab = await browser.newPage();
    const errors = [];
    tab.on('pageerror', error => errors.push(error.message));
    await tab.route('**/*', route => route.request().url().startsWith(origin) ? route.continue() : route.abort());
    await tab.goto(origin, { waitUntil: 'load' });
    const renderError = await tab.locator('#error').textContent();
    if (renderError || errors.length) throw new Error([renderError, ...errors].filter(Boolean).join('\n'));
    const rendered = await tab.locator('#export').textContent();
    if (!rendered) throw new Error('The renderer did not return any PNGs');
    renderedAssets = JSON.parse(rendered);
  } finally {
    await browser?.close();
    server.close();
  }
  fs.mkdirSync(assets, { recursive: true });
  const info = { author: 'xcode', version: 1 };
  writeJSON(path.join(assets, 'Contents.json'), { info });
  for (const [name, data] of Object.entries(renderedAssets.images)) {
    const icon = name === 'AppIcon';
    const directory = path.join(assets, `${name}.${icon ? 'appiconset' : 'imageset'}`);
    const filename = `${name}.png`;
    fs.mkdirSync(directory, { recursive: true });
    const source = Buffer.from(data, 'base64');
    // Canvas can emit an RGBA PNG even from an opaque context. App Store icons require RGB.
    const png = icon ? PNG.sync.write(PNG.sync.read(source), { colorType: 2 }) : source;
    fs.writeFileSync(path.join(directory, filename), png);
    const image = icon ? { filename, idiom: 'universal', platform: 'ios', size: '1024x1024' }
      : { filename, idiom: 'universal' };
    writeJSON(path.join(directory, 'Contents.json'), { images: [image], info });
  }
  for (const [name, data] of Object.entries({ ActorMuzzles: renderedAssets.actorMuzzles, ActorFrames: renderedAssets.actorFrames })) {
    const dataset = path.join(assets, `${name}.dataset`);
    const filename = `${name}.json`;
    fs.mkdirSync(dataset, { recursive: true });
    writeJSON(path.join(dataset, 'Contents.json'), { data: [{ filename, idiom: 'universal' }], info });
    writeJSON(path.join(dataset, filename), data);
  }
  console.log(`Exported ${Object.keys(renderedAssets.images).length} native image assets`);
}

exportAssets().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
