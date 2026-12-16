#!/usr/bin/env node
'use strict';

// Export the same geometry used by v34's workshop and combat renderer.
// The iOS app consumes only the generated PNGs and asset-catalog metadata.
// Run with Node.js, Playwright and Chromium. ISKRA_CHROMIUM and
// ISKRA_ARMORY_OUTPUT can select a local browser or a separate catalog directory.
const { chromium } = require('playwright');
const fs = require('node:fs');
const http = require('node:http');
const path = require('node:path');

const web = path.resolve(__dirname, '../../iskra');
const assets = process.env.ISKRA_ARMORY_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');
const nativeRobots = ['iskra', 'osa'];
const info = { author: 'xcode', version: 1 };

// Runs inside Chromium after the original source renderers initialize.
function armoryExporter() {
  const pitch = VIEW_PITCH.front;
  const sine = Math.sin(pitch), cosine = Math.cos(pitch);
  const texels = 3;
  const arms = ['armL', 'armR'];
  const maxLevel = WEAPON_MAX_LEVEL;
  const armSlot = part => part.g === 'arms' && part.side ? (part.side < 0 ? 'armL' : 'armR') : null;
  const depth = point => -point[1] * cosine + point[2] * sine;
  const project = ([x, y, z], scale) => [scale * x, scale * (y * sine + z * cosine)];
  const number = value => Math.round(value * 1e6) / 1e6;

  function batch() {
    return { images: {}, ArmoryFrames: {}, ArmorySockets: {}, ArmoryPivots: {}, ArmoryMuzzles: {}, ArmoryDepths: {} };
  }

  function variants(id, stage) {
    return stage === 4 ? weaponEvolutionIds(id) : [null];
  }

  function stageSuffix(id, stage, evolution) {
    return `${stage}${evolution && evolution !== WEAPONS[id].evo ? `-${evolution}` : ''}`;
  }

  function module(id, slot, stage, evolution, anim = {}) {
    const lvl = [1, 4, 8, maxLevel][stage - 1];
    return { id: evolution || id, slot, lvl, evo: stage === 4, st: {}, t: 0.2, anim };
  }

  function alphaBounds(pixels, width, height, minimumAlpha = 6) {
    let left = width, right = -1, top = height, bottom = -1, count = 0;
    for (let y = 0; y < height; y++) {
      for (let x = 0; x < width; x++) {
        if (pixels[(y * width + x) * 4 + 3] < minimumAlpha) continue;
        left = Math.min(left, x); right = Math.max(right, x);
        top = Math.min(top, y); bottom = Math.max(bottom, y);
        count++;
      }
    }
    return { left, right, top, bottom, count };
  }

  function render(context, mesh, palette, scale, left, top, options = {}) {
    context.setTransform(scale, 0, 0, scale, -left, -top);
    renderMesh(context, mesh, palette, 'front', { pitch, dpr: texels, ...options });
    context.resetTransform();
  }

  function meshBounds(meshes, scale, parts = mesh => mesh.prims, projection = project) {
    let left = Infinity, right = -Infinity, top = Infinity, bottom = -Infinity;
    for (const mesh of meshes) {
      for (const primitive of parts(mesh)) {
        for (let index = primitive.v0; index < primitive.v1; index++) {
          const [x, y] = projection(mesh.V[index], scale);
          left = Math.min(left, x); right = Math.max(right, x);
          top = Math.min(top, -y); bottom = Math.max(bottom, -y);
        }
      }
    }
    if (![left, right, top, bottom].every(Number.isFinite)) throw new Error('Empty source geometry');
    return { left, right, top, bottom };
  }

  function drawFiltered(context, mesh, palette, scale, left, top, include) {
    // Keep source face/primitive indices intact, including adjacent contour tests.
    const skipped = [];
    for (const piece of [...mesh.F, ...mesh.O]) {
      if (!piece.hid && !include(piece, mesh.prims[piece.pi])) {
        skipped.push(piece);
        piece.hid = true;
      }
    }
    render(context, mesh, palette, scale, left, top);
    for (const piece of skipped) piece.hid = false;
  }

  function pushLayer(output, name, canvas, x, y, allowOccluded = false) {
    const context = canvas.getContext('2d');
    const pixels = context.getImageData(0, 0, canvas.width, canvas.height).data;
    const hard = alphaBounds(pixels, canvas.width, canvas.height, 80);
    if ((!allowOccluded && hard.count < 16) || (hard.count > 0 && Math.min(hard.left, hard.top,
      canvas.width - 1 - hard.right, canvas.height - 1 - hard.bottom) < 2)) {
      throw new Error(`Missing or clipped artwork: ${name} (${JSON.stringify(hard)}, ${canvas.width}×${canvas.height})`);
    }
    let edges = alphaBounds(pixels, canvas.width, canvas.height);
    if (!edges.count) edges = { left: 3, right: 3, top: 3, bottom: 3 };
    const left = Math.max(0, edges.left - 2), top = Math.max(0, edges.top - 2);
    const width = Math.min(canvas.width, edges.right + 3) - left;
    const height = Math.min(canvas.height, edges.bottom + 3) - top;
    const cropped = makeCanvas(width, height);
    cropped.getContext('2d').drawImage(canvas, left, top, width, height, 0, 0, width, height);
    output.images[name] = cropped.toDataURL('image/png').split(',')[1];
    // Units match the native actor export. Anchors may lie outside a cropped layer.
    output.ArmoryFrames[name] = [width / texels, height / texels, -(x + left) / width,
      (y + top + height) / height].map(number);
  }

  function scratch(mesh, select, scale, trails = []) {
    const box = meshBounds([mesh], scale * texels, model => model.prims.filter(part => select(part)));
    for (const [x, y] of trails.flat()) {
      box.left = Math.min(box.left, x * texels); box.right = Math.max(box.right, x * texels);
      box.top = Math.min(box.top, y * texels); box.bottom = Math.max(box.bottom, y * texels);
    }
    const left = Math.floor(box.left) - 25, top = Math.floor(box.top) - 25;
    const width = Math.ceil(box.right) + 25 - left, height = Math.ceil(box.bottom) + 25 - top;
    return { canvas: makeCanvas(width, height), left, top };
  }

  function difference(context, under, width, height, region) {
    // Derive a source-over layer from two full depth-sorted renders. Original
    // weapon pixels, smoke and highlights keep their own opacity on open space.
    const result = context.getImageData(0, 0, width, height);
    const background = under.getImageData(0, 0, width, height).data;
    const pixels = result.data;
    for (let index = 0; index < pixels.length; index += 4) {
      const targetAlpha = pixels[index + 3] / 255, underAlpha = background[index + 3] / 255;
      if ((region && region[index + 3] < 2) || targetAlpha === 0 || (pixels[index + 3] === background[index + 3] &&
        pixels[index] === background[index] && pixels[index + 1] === background[index + 1] &&
        pixels[index + 2] === background[index + 2])) {
        pixels[index + 3] = 0;
        continue;
      }
      if (underAlpha === 0) continue;
      const color = [0, 1, 2].map(channel => {
        const source = pixels[index + channel] / 255 * targetAlpha;
        const base = background[index + channel] / 255 * underAlpha;
        return [source, base];
      });
      let alpha = underAlpha < 1 ? (targetAlpha - underAlpha) / (1 - underAlpha) : 0;
      for (const [source, base] of color) {
        if (source < base) alpha = Math.max(alpha, (base - source) / base);
        if (source > base) alpha = Math.max(alpha, (source - base) / (1 - base));
      }
      pixels[index + 3] = Math.ceil(clamp(alpha, 0, 1) * 255);
      const effectiveAlpha = pixels[index + 3] / 255;
      if (effectiveAlpha > 0) for (const [channel, [source, base]] of color.entries()) {
        pixels[index + channel] = Math.round(clamp((source - base * (1 - effectiveAlpha)) / effectiveAlpha, 0, 1) * 255);
      }
    }
    context.putImageData(result, 0, 0);
  }

  function renderLayer(output, name, mesh, palette, scale, target, baseMesh = mesh) {
    const { canvas, left, top } = scratch(mesh, target, scale);
    const context = canvas.getContext('2d');
    const under = makeCanvas(canvas.width, canvas.height).getContext('2d');
    const body = (piece, primitive) => !armSlot(piece) && !piece.slot && !target(piece, primitive);
    drawFiltered(under, baseMesh, palette, scale * texels, left, top, baseMesh === mesh ? body : piece => !armSlot(piece));
    drawFiltered(context, mesh, palette, scale * texels, left, top, (piece, primitive) =>
      body(piece, primitive) || target(piece, primitive));
    let region;
    if (baseMesh !== mesh) {
      const silhouette = makeCanvas(canvas.width, canvas.height).getContext('2d');
      drawFiltered(silhouette, mesh, palette, scale * texels, left, top, target);
      region = silhouette.getImageData(0, 0, canvas.width, canvas.height).data;
    }
    difference(context, under, canvas.width, canvas.height, region);
    pushLayer(output, name, canvas, left, top, true);
    const geometry = mesh.prims.filter(part => target(part));
    output.ArmoryDepths[name] = [number(geometry.reduce((sum, part) => sum + depth(part.c), 0) / geometry.length)];
  }

  function splitPose(mesh, progress, yaw, scale) {
    if (progress <= 0 || progress >= 1) return { trails: [], matrices: new Map() };
    const matrices = new Map(), trails = [];
    const dx = Math.cos(yaw), dy = Math.sin(yaw);
    const distance = 640 * 0.22;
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
      const [x, y] = position(step), lift = Math.sin(step * Math.PI);
      const arm = section.only === 'arms' ? armSlot({ g: 'arms', side: section.armSide }) : null;
      const center = mesh.pa[arm ? `j${arm.slice(-1)}` : section.only] || [0, 0, ZC];
      matrices.set(arm || section.only, animMat(center, x / scale, -y / (scale * sine),
        lift * 7, ...axis, lift * spin * 1.4, 1));
    }
    const transform = part => matrices.get(armSlot(part) || part.g);
    mesh.animate(part => ({ m: transform(part) }), transform);
    return { trails, matrices };
  }

  // All points are positive-X right and positive-Y up from the actor's floor root.
  // Sockets are the actual docking points. Pivots let a rigid layer follow the
  // body pose without inheriting the free arm's independent wrist swing.
  function socketData(output, name, mesh, scale, slots, matrices = new Map(), expansion = 0) {
    const axis = bodyAxis(mesh), centerZ = ZC + (mesh.lift || 0);
    for (const slot of slots) {
      const socket = mesh.pa[`socket_${slot}`];
      const arm = arms.includes(slot);
      const pivot = arm ? mesh.pa[`j${slot.slice(-1)}`] : socket;
      const transform = matrices.get(arm ? slot : slot === 'back' ? 'back' : 'core');
      const position = point => {
        if (transform) return m3ap(transform, point);
        if (!expansion) return point;
        // Move the rigid weapon layer along the authored overdrive expansion.
        const dist = [point[0] - axis[0], point[1] - axis[1], (point[2] - centerZ) * 0.9];
        const length = Math.hypot(...dist) || 1;
        return point.map((value, index) => value + dist[index] / length * expansion * (4 + length * 0.6));
      };
      output.ArmorySockets[`${name}#${slot}`] = project(position(socket), scale).map(number);
      output.ArmoryPivots[`${name}#${slot}`] = project(position(pivot), scale).map(number);
    }
  }

  function bodyLayer(output, name, mesh, palette, scale, trails) {
    const body = piece => !armSlot(piece);
    const { canvas, left, top } = scratch(mesh, body, scale, trails);
    const context = canvas.getContext('2d');
    context.setTransform(texels, 0, 0, texels, -left, -top);
    for (const trail of trails) {
      context.beginPath();
      for (const [index, [x, y]] of trail.entries()) index ? context.lineTo(x, y) : context.moveTo(x, y);
      context.lineCap = 'round';
      context.strokeStyle = 'rgba(70,227,255,0.28)'; context.lineWidth = 2.4; context.stroke();
      context.strokeStyle = 'rgba(234,246,255,0.55)'; context.lineWidth = 0.8; context.stroke();
    }
    drawFiltered(context, mesh, palette, scale * texels, left, top, body);
    pushLayer(output, name, canvas, left, top);
  }

  function renderIcons() {
    const output = batch();
    const robot = ROBOTS.find(item => item.id === 'iskra');
    const look = makeLook(robot, startPartsFor(robot), 0, 0);
    const size = 160;
    // Paired parts must remain distinct in the small portrait. Look down at
    // the two flight bays, across the press, and into each optical face.
    // These are camera angles only. The equipped mesh retains its own pose.
    const views = {
      wingpair: [1.04, .65], circuitbreaker: [1.08, .39],
      supernova: [.93, .35], zero: [.95, .38], magRail: [.98, .55],
      anchorwell: [1.04, .38], repairSwarm: [1.07, .35], faultline: [Math.PI / 2, .28],
    };
    for (const id of WEAPON_ORDER) {
      const entries = [];
      const slot = SLOT_PREF[id][0];
      function add(suffix, weapon) {
        const mesh = new Mesh();
        mesh.workshop = true;
        mesh.slot = slot;
        mesh.zc = 0;
        const [yaw, elevation] = views[weapon.id] || [id === 'missiles' ? 0.9 : 0.72, pitch];
        mesh.mul(m3yaw(yaw));
        buildModule3(mesh, weapon, look.pal, { t: 0.19, mounts: [weapon] });
        coatChassisModules(mesh);
        const bounds = meshBounds([mesh], 1, undefined,
          ([x, y, z]) => [x, y * Math.sin(elevation) + z * Math.cos(elevation)]);
        const span = Math.max(bounds.right - bounds.left, bounds.bottom - bounds.top);
        entries.push({ name: `armory-icon-${id}-${suffix}`, mesh, bounds, span, elevation, stage: workshopWeaponStage(weapon) });
      }
      for (let stage = 1; stage <= 4; stage++) for (const evolution of variants(id, stage)) {
        add(stageSuffix(id, stage, evolution), module(id, slot, stage, evolution));
      }
      const editions = MODULE_VARIANTS[weaponVariantGroup(id)];
      if (editions) for (const variant of editions.variants) {
        const base = module(id, slot, workshopWeaponLevelStage(editions.minRank), null);
        add('edition-' + variant.id, { ...base, lvl: editions.minRank, variant: variant.id });
      }
      // Independent auto-fit erased size changes at HUD scale. Reserve about
      // three points per step on a 36 pt card. Both evolutions keep full size
      // so their distinct silhouettes and ports carry the comparison.
      const coverage = [0.67, 0.755, 0.84, 0.86];
      let previousSpan = 0;
      const ss = 2;
      const scratch = makeCanvas(size * ss, size * ss), ctx = scratch.getContext('2d');
      for (const { name, mesh, bounds, span, stage, elevation } of entries) {
        const scale = size * ss * coverage[stage - 1] / span;
        const left = (bounds.left + bounds.right) * scale / 2 - size * ss / 2;
        const top = (bounds.top + bounds.bottom) * scale / 2 - size * ss / 2;
        ctx.clearRect(0, 0, scratch.width, scratch.height);
        render(ctx, mesh, look.pal, scale, left, top, { pitch: elevation, dpr: ss * 2.8 });
        const canvas = makeCanvas(size, size), context = canvas.getContext('2d');
        context.imageSmoothingQuality = 'high';
        context.drawImage(scratch, 0, 0, size, size);
        const mask = alphaBounds(context.getImageData(0, 0, size, size).data, size, size, 80);
        if (mask.count < 16 || Math.min(mask.left, mask.top, size - 1 - mask.right, size - 1 - mask.bottom) < 3) {
          throw new Error(`Missing or clipped icon: ${name}`);
        }
        if (stage < 4 && !name.includes('-edition-')) {
          const visible = (Math.max(mask.right - mask.left, mask.bottom - mask.top) + 1) * 36 / size;
          if (visible - previousSpan < 2) throw new Error(`Indistinct icon sizes: ${name}`);
          previousSpan = visible;
        }
        output.images[name] = canvas.toDataURL('image/png').split(',')[1];
      }
      if (new Set(entries.map(({ name }) => output.images[name])).size !== entries.length) {
        throw new Error(`Duplicate authored stages: ${id}`);
      }
    }
    return output;
  }

  function renderDirection(robotID, direction, rightRail = false, sawCradles = false) {
    const output = batch();
    const robot = ROBOTS.find(item => item.id === robotID);
    const parts = startPartsFor(robot);
    const yaw = -direction * Math.PI / 4;
    const look = makeLook(robot, parts, 0, 0);
    const scale = robotK(look, 'front');
    const base = `armory-body-${robotID}-${direction}`;
    const fit = rightRail ? ['back', 'shR'].map(slot => ({ ...module('rail', slot, 1, null), hidden: true })) : [];
    const build = (state, time, mounts, stride) => {
      const walking = stride !== undefined;
      const pose = robotPose(state, time, { static: !walking, aim: yaw, hd: yaw,
        mvDir: yaw, mounts, moving: walking ? 1 : 0, wp: walking ? stride * TAU : 0 });
      const mesh = buildRobot(state, pose);
      mesh.zc = 0;
      return mesh;
    };
    function pose(suffix, time, { stride, dash, power = 0, expansion = 0 } = {}) {
      const state = power ? makeLook(robot, parts, 0, power) : look;
      const mesh = build(state, time, fit, stride);
      if (expansion) explodeAnim(expansion)(mesh);
      const { trails, matrices } = dash === undefined ? { trails: [], matrices: new Map() }
        : splitPose(mesh, dash, yaw, scale);
      const name = base + (rightRail ? '-right-rail' : '') + suffix;
      bodyLayer(output, name, mesh, state.pal, scale, trails);
      socketData(output, name, mesh, scale, SLOTS, matrices, expansion);
      if (rightRail) return;
      for (const arm of arms) {
        renderLayer(output, `armory-free-${robotID}-${arm}-${direction}${suffix}`, mesh, state.pal, scale,
          piece => armSlot(piece) === arm);
      }
    }
    if (!sawCradles) {
      pose('', 0.19);
      for (let index = 0; index < 8; index++) {
        const stride = index / 8, dash = index / 7, elapsed = dash * 0.85;
        const expansion = elapsed < 0.55 ? 0.05 * seg(elapsed, 0.1, 0.55)
          : odOpen(elapsed) + 0.22 * (1 - ease.outBack(seg(elapsed, 0.55, 0.85)));
        pose(`-walk-${index}`, stride * 0.7, { stride });
        pose(`-dash-${index}`, dash === 0 || dash === 1 ? 0.19 : dash * 0.22, { dash });
        pose(`-overdrive-${index}`, elapsed, { power: ease.inOutCubic(seg(elapsed, 0.1, 0.55)), expansion });
        pose(`-overdrive-walk-${index}`, stride * 0.7, { stride, power: 1, expansion: odOpen(stride * 0.7) });
      }
    }

    if (rightRail) return output;
    const baseMesh = build(look, 0.19, []);
    for (const id of sawCradles ? ['saw'] : WEAPON_ORDER) for (const slot of SLOT_PREF[id]) {
      // Volt uses the live mesh. The old ID remains only for saved equipment and native icon keys.
      if (id === 'trigon') continue;
      for (let stage = 1; stage <= 4; stage++) for (const evolution of variants(id, stage)) {
        const time = 0.19;
        const weapon = module(id, slot, stage, evolution, sawCradles ? { out: 1 } : {});
        const mesh = build(look, time, [weapon]);
        const name = `armory-mount-${robotID}-${id}-${slot}-${stageSuffix(id, stage, evolution)}-${direction}`;
        const arm = arms.includes(slot);
        const target = (piece, primitive = piece) => piece.slot === slot ||
          (arm ? armSlot(piece) === slot : primitive.hostSlot === slot);
        renderLayer(output, name, mesh, look.pal, scale, target, arm ? mesh : baseMesh);
        socketData(output, name, mesh, scale, [slot]);
        const muzzle = mesh.anchors[slot];
        if (!muzzle) throw new Error(`Missing authored emitter coordinate: ${name}`);
        output.ArmoryMuzzles[name] = project(muzzle.p, scale).map(number);
        for (const [key, anchor] of Object.entries(mesh.anchors)) {
          if (key !== slot && key.startsWith(slot)) output.ArmoryMuzzles[`${name}#${key}`] = project(anchor.p, scale).map(number);
        }
      }
    }
    return output;
  }

  return { renderIcons, renderDirection };
}

function writeJSON(filename, value, compactEntries = false) {
  const body = compactEntries ? `{\n${Object.entries(value).map(([key, data]) =>
    `  ${JSON.stringify(key)}: ${JSON.stringify(data)}`).join(',\n')}\n}` : JSON.stringify(value, null, 2);
  fs.writeFileSync(filename, `${body}\n`);
}

async function run() {
  const index = fs.readFileSync(path.join(web, 'index.html'), 'utf8');
  const scripts = [...index.matchAll(/<script src="([^\"]+\.js)"><\/script>/g)]
    .map(match => match[1]).filter(script => script !== 'js/main.js');
  if (!scripts.length) throw new Error('Missing source renderer scripts');
  const page = ['<!doctype html><meta charset="utf-8">', ...scripts.map(script => `<script src="/${script}"></script>`),
    `<script>window.armory = (${armoryExporter.toString()})();</script>`].join('\n');
  const allowed = new Map(scripts.map(script => [`/${script}`, fs.readFileSync(path.join(web, script))]));
  const server = http.createServer((request, response) => {
    if (request.url === '/') response.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' }).end(page);
    else if (allowed.has(request.url)) response.writeHead(200, { 'Content-Type': 'text/javascript; charset=utf-8' }).end(allowed.get(request.url));
    else response.writeHead(404).end();
  });
  await new Promise((resolve, reject) => server.once('error', reject).listen(0, '127.0.0.1', resolve));
  let browser;
  const notes = {};
  let count = 0;
  function writeBatch({ images, ...metadata }) {
    for (const [name, data] of Object.entries(images)) {
      const directory = path.join(assets, `${name}.imageset`), filename = `${name}.png`;
      fs.mkdirSync(directory, { recursive: true });
      fs.writeFileSync(path.join(directory, filename), Buffer.from(data, 'base64'));
      writeJSON(path.join(directory, 'Contents.json'), { images: [{ filename, idiom: 'universal' }], info });
      count++;
    }
    for (const [name, data] of Object.entries(metadata)) Object.assign(notes[name] ||= {}, data);
  }
  try {
    browser = await chromium.launch({ executablePath: process.env.ISKRA_CHROMIUM,
      args: ['--disable-background-networking'] });
    const origin = `http://127.0.0.1:${server.address().port}/`;
    const tab = await browser.newPage();
    const errors = [];
    tab.on('pageerror', error => errors.push(error.message));
    await tab.route('**/*', route => route.request().url().startsWith(origin) ? route.continue() : route.abort());
    await tab.goto(origin, { waitUntil: 'load' });
    await tab.addScriptTag({ path: path.join(__dirname, 'native-armory-mesh.js') });
    if (errors.length) throw new Error(errors.join('\n'));
    writeBatch(await tab.evaluate(() => window.armory.renderIcons()));
    if (process.argv.includes('--icons-only')) {
      console.log(`Exported ${count} armory icons`);
      return;
    }
    for (const robot of nativeRobots) {
      for (let heading = 0; heading < 8; heading++) {
        writeBatch(await tab.evaluate(([id, direction]) => window.armory.renderDirection(id, direction), [robot, heading]));
      }
      console.log(`Rendered eight ${robot} headings`);
    }
    for (const [name, data] of Object.entries(notes)) {
      const directory = path.join(assets, `${name}.dataset`), filename = `${name}.json`;
      fs.mkdirSync(directory, { recursive: true });
      writeJSON(path.join(directory, 'Contents.json'), { data: [{ filename, idiom: 'universal' }], info });
      writeJSON(path.join(directory, filename), data, true);
    }
    console.log(`Exported ${count} armory images`);
  } finally {
    await browser?.close();
    server.close();
  }
}

module.exports = { armoryExporter };

if (require.main === module) run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
