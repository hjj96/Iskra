#!/usr/bin/env node
'use strict';

// Capture the four remaining stock prototypes from v34 at authoring time.
// Run export-art.cjs first when rebuilding the entire asset catalog. This
// exporter merges new actor records into the shared floor/muzzle datasets.
const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');
const sharp = require('sharp');

const web = path.resolve(__dirname, '../../iskra');
const assets = process.env.ISKRA_ROSTER_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');
const roster = ['razryad', 'goliath', 'pepel', 'omega'];
const info = { author: 'xcode', version: 1 };

function rosterExporter() {
  const pitch = VIEW_PITCH.front, sine = Math.sin(pitch), cosine = Math.cos(pitch);
  const texels = 3;
  const round = (point, precision = 1e6) => point.map(value => Math.round(value * precision) / precision);
  const project = ([x, y, z], scale) => round([x * scale, (y * sine + z * cosine) * scale]);

  function draw(canvas, model, palette, scale, x, y, dpr = texels) {
    const context = canvas.getContext('2d');
    context.setTransform(scale, 0, 0, scale, x, y);
    renderMesh(context, model, palette, 'front', { pitch, dpr });
    context.resetTransform();
  }

  function bounds(models, includeDecals = false, select = null) {
    let left = Infinity, right = -Infinity, top = Infinity, bottom = -Infinity;
    for (const model of models) {
      const add = ([x, y, z], padding = 0) => {
        const projectedY = -y * sine - (z - model.zc) * cosine;
        left = Math.min(left, x - padding); right = Math.max(right, x + padding);
        top = Math.min(top, projectedY - padding); bottom = Math.max(bottom, projectedY + padding);
      };
      if (select) {
        for (const part of model.prims) if (select(part, part)) {
          for (let index = part.v0; index < part.v1; index++) add(model.V[index]);
        }
      } else {
        for (const vertex of model.V) add(vertex);
      }
      if (!includeDecals) continue;
      const faces = select ? model.F.filter(face => select(face, model.prims[face.pi])) : model.F;
      const free = select ? model.O.filter(decal => select(decal, model.prims[decal.pi])) : model.O;
      for (const decal of [...free, ...faces.flatMap(face => face.dec || [])]) {
        const padding = decal.k === 'glow' ? decal.r : decal.k === 'flame' ? decal.w * 2.2 : 0;
        for (const point of [decal.a, decal.b, decal.p, decal.q, ...(decal.pts || [])]) {
          if (point) add(point, padding);
        }
      }
    }
    if (![left, right, top, bottom].every(Number.isFinite)) throw new Error('Empty model bounds');
    return { left, right, top, bottom };
  }

  function save(images, name, canvas) {
    const { width, height } = canvas;
    const pixels = canvas.getContext('2d').getImageData(0, 0, width, height).data;
    let painted = 0;
    for (let y = 0; y < height; y++) for (let x = 0; x < width; x++) {
      if (pixels[(y * width + x) * 4 + 3] < 80) continue;
      if (Math.min(x, y, width - x - 1, height - y - 1) < 3) throw new Error(`Clipped ${name}`);
      painted++;
    }
    if (painted < 16) throw new Error(`Empty ${name}`);
    images[name] = canvas.toDataURL('image/png').split(',')[1];
  }

  function bindAnchor(model, slot, anchor) {
    if (model.prims.some(primitive => primitive.anchors?.includes(anchor))) return;
    // Several blocks place an emitter at a coordinate without attaching it
    // to a face. Follow the closest surface on that source weapon in split/OD.
    let owner, distance = Infinity;
    for (const primitive of model.prims) {
      if (primitive.slot !== slot) continue;
      for (let index = primitive.f0; index < primitive.f1; index++) {
        const face = model.F[index];
        if (!face.v.length) continue;
        const center = face.v.reduce((sum, vertex) => sum.map((value, axis) =>
          value + model.V[vertex][axis] / face.v.length), [0, 0, 0]);
        const separation = Math.hypot(...center.map((value, axis) => value - anchor.p[axis]));
        if (separation >= distance) continue;
        distance = separation;
        owner = primitive;
      }
    }
    if (owner) (owner.anchors ||= []).push(anchor);
  }

  function splitPose(model, progress, yaw, scale) {
    const matrices = new Map(), trails = [];
    if (progress === 0 || progress === 1) return { matrices, trails };
    const dx = Math.cos(yaw), dy = Math.sin(yaw);
    const distance = 640 * 0.22;
    for (const [index, section] of SPLIT_PARTS.entries()) {
      const step = ease.inOutCubic(clamp((progress - section.d) / 0.9, 0, 1));
      const bend = (index % 2 ? 1 : -1) * lerp(28, 64, hsh(index, 41));
      const spin = lerp(-2.4, 2.4, hsh(index, 49));
      const axis = [lerp(-1, 1, hsh(index, 13)), lerp(-1, 1, hsh(index, 21)), lerp(-0.4, 0.4, hsh(index, 29))];
      const position = phase => {
        const forward = distance * (phase - progress), lateral = 2 * (1 - phase) * phase * bend;
        return [dx * forward - dy * lateral, (dy * forward + dx * lateral) * FLOOR_K.front];
      };
      if (step > 0.02 && step < 0.99) {
        trails.push(Array.from({ length: 9 }, (_, sample) => position(Math.max(0, step - sample * 0.04))));
      }
      const [x, y] = position(step), lift = Math.sin(step * Math.PI);
      const joint = section.only === 'arms' ? (section.armSide > 0 ? 'jR' : 'jL') : section.only;
      const tag = section.only === 'arms' ? `arms${section.armSide}` : section.only;
      matrices.set(tag, animMat(model.pa[joint] || [0, 0, ZC], x / scale, -y / (scale * sine),
        lift * 7, ...axis, lift * spin * 1.4, 1));
    }
    const group = piece => piece.g === 'arms' ? `arms${piece.side}` : piece.g;
    model.animate(piece => ({ m: matrices.get(group(piece)) }), decal => matrices.get(group(decal)));
    return { matrices, trails };
  }

  function drawParts(canvas, model, palette, scale, left, top, select) {
    const hidden = [];
    for (const piece of [...model.F, ...model.O]) {
      if (!piece.hid && !select(piece, model.prims[piece.pi])) {
        piece.hid = true;
        hidden.push(piece);
      }
    }
    draw(canvas, model, palette, scale, left, top);
    for (const piece of hidden) piece.hid = false;
  }

  function saveActor(output, name, model, palette, scale, trails, table = output.ActorFrames, select = null) {
    model.zc = 0;
    const frame = bounds([model], true, select);
    const margin = 18, trailPoints = trails.flat();
    const left = Math.floor(Math.min(0, scale * frame.left, ...trailPoints.map(point => point[0])) * texels) - margin;
    const right = Math.ceil(Math.max(0, scale * frame.right, ...trailPoints.map(point => point[0])) * texels) + margin;
    const top = Math.floor(Math.min(0, scale * frame.top, ...trailPoints.map(point => point[1])) * texels) - margin;
    const bottom = Math.ceil(Math.max(0, scale * frame.bottom, ...trailPoints.map(point => point[1])) * texels) + margin;
    const canvas = makeCanvas(right - left, bottom - top), context = canvas.getContext('2d');
    context.setTransform(texels, 0, 0, texels, -left, -top);
    for (const trail of trails) {
      context.beginPath();
      for (const [index, [x, y]] of trail.entries()) index ? context.lineTo(x, y) : context.moveTo(x, y);
      context.lineCap = 'round';
      context.strokeStyle = 'rgba(70,227,255,0.28)'; context.lineWidth = 2.4; context.stroke();
      context.strokeStyle = 'rgba(234,246,255,0.55)'; context.lineWidth = 0.8; context.stroke();
    }
    if (select) drawParts(canvas, model, palette, texels * scale, -left, -top, select);
    else draw(canvas, model, palette, texels * scale, -left, -top);
    save(output.images, name, canvas);
    table[name] = round([canvas.width / texels, canvas.height / texels, -left / canvas.width, bottom / canvas.height]);
  }

  function stockSockets(output, name, model, scale, matrices, expansion) {
    // The exported armed pose retains the real socket location. Also expose
    // each arm hinge so modular reuse can translate a linked arm correctly.
    const center = bodyAxis(model), centerZ = ZC + (model.lift || 0);
    for (const slot of SLOTS) {
      const socket = model.pa[`socket_${slot}`], arm = slot.startsWith('arm');
      const pivot = arm ? model.pa[`j${slot.slice(-1)}`] : socket;
      if (!socket || !pivot) throw new Error(`Missing ${slot} on ${name}`);
      const section = arm ? (slot === 'armL' ? 'arms-1' : 'arms1') : slot === 'back' ? 'back' : 'core';
      const transform = matrices.get(section);
      const position = point => {
        if (transform) return m3ap(transform, point);
        if (!expansion) return point;
        const delta = [point[0] - center[0], point[1] - center[1], (point[2] - centerZ) * 0.9];
        const length = Math.hypot(...delta) || 1;
        return point.map((value, index) => value + delta[index] / length * expansion * (4 + length * 0.6));
      };
      output.RosterSockets[`${name}#${slot}`] = project(position(socket), scale);
      output.RosterPivots[`${name}#${slot}`] = project(position(pivot), scale);
    }
  }

  function portraits(images, robot, parts) {
    const size = 512;
    // The v34 hangar always displays Form I even when Omega starts combat at Form II.
    const look = makeLook(robot, parts, 0, 0);
    const pose = yaw => buildRobot(look, robotPose(look, 0, { static: true, aim: yaw, hd: yaw }));
    const still = pose(Math.PI / 2 - 0.5);
    const turns = Array.from({ length: 24 }, (_, index) => pose(Math.PI / 2 + index * Math.PI / 12));
    const frame = bounds([still, ...turns]);
    const scale = size * 0.82 / Math.max(frame.right - frame.left, frame.bottom - frame.top);
    const x = size / 2 - (frame.left + frame.right) * scale / 2;
    const y = size / 2 - (frame.top + frame.bottom) * scale / 2;
    for (const [name, model] of [[`robot-${robot.id}`, still],
      ...turns.map((model, index) => [`robot-${robot.id}-turn-${index}`, model])]) {
      const canvas = makeCanvas(size, size);
      draw(canvas, model, look.pal, scale, x, y, 4);
      save(images, name, canvas);
    }
  }

  function renderPortraits(id) {
    const images = {};
    const robot = ROBOTS.find(candidate => candidate.id === id);
    portraits(images, robot, startPartsFor(robot));
    return images;
  }

  const bodyPart = piece => !piece.slot && (piece.g !== 'arms' || !piece.side);

  function partDepth(model, include) {
    const parts = model.prims.filter(piece => include(piece, piece));
    return [round([parts.reduce((sum, { c }) => sum - c[1] * cosine + c[2] * sine, 0) / parts.length])[0]];
  }

  function armLayer(output, name, model, palette, scale, slot) {
    model.zc = 0;
    const side = slot === 'armL' ? -1 : 1;
    const includeArm = piece => piece.g === 'arms' && piece.side === side && !piece.slot;
    const frame = bounds([model], true, includeArm);
    const margin = 12;
    const left = Math.floor(frame.left * scale * texels) - margin, right = Math.ceil(frame.right * scale * texels) + margin;
    const top = Math.floor(frame.top * scale * texels) - margin, bottom = Math.ceil(frame.bottom * scale * texels) + margin;
    const width = right - left, height = bottom - top;
    const canvas = makeCanvas(width, height), underlay = makeCanvas(width, height);
    drawParts(underlay, model, palette, scale * texels, -left, -top, bodyPart);
    drawParts(canvas, model, palette, scale * texels, -left, -top, piece => bodyPart(piece) || includeArm(piece));
    const context = canvas.getContext('2d');
    const target = context.getImageData(0, 0, width, height);
    const base = underlay.getContext('2d').getImageData(0, 0, width, height).data;
    let x0 = width, x1 = -1, y0 = height, y1 = -1;
    for (let offset = 0; offset < target.data.length; offset += 4) {
      const next = target.data;
      const targetAlpha = next[offset + 3] / 255, underAlpha = base[offset + 3] / 255;
      if (!targetAlpha || (next[offset + 3] === base[offset + 3] && next[offset] === base[offset] &&
        next[offset + 1] === base[offset + 1] && next[offset + 2] === base[offset + 2])) {
        next[offset + 3] = 0;
        continue;
      }
      if (underAlpha > 0) {
        // Recreate the visible layer in premultiplied space, preserving source
        // depth occlusion without baking a second torso into the arm overlay.
        const color = [0, 1, 2].map(channel => [next[offset + channel] / 255 * targetAlpha,
          base[offset + channel] / 255 * underAlpha]);
        let blend = underAlpha < 1 ? (targetAlpha - underAlpha) / (1 - underAlpha) : 0;
        for (const [above, below] of color) {
          if (above < below) blend = Math.max(blend, (below - above) / below);
          if (above > below) blend = Math.max(blend, (above - below) / (1 - below));
        }
        next[offset + 3] = Math.ceil(clamp(blend, 0, 1) * 255);
        const alpha = next[offset + 3] / 255;
        if (alpha > 0) for (const [channel, [above, below]] of color.entries()) {
          next[offset + channel] = Math.round(clamp((above - below * (1 - alpha)) / alpha, 0, 1) * 255);
        }
      }
      if (next[offset + 3] < 5) continue;
      const pixel = offset / 4, x = pixel % width, y = Math.floor(pixel / width);
      x0 = Math.min(x0, x); x1 = Math.max(x1, x); y0 = Math.min(y0, y); y1 = Math.max(y1, y);
    }
    context.putImageData(target, 0, 0);
    // A distant arm can legitimately be entirely hidden by a broad torso.
    if (x1 < 0) { x0 = 3; x1 = 3; y0 = 3; y1 = 3; }
    x0 = Math.max(0, x0 - 2); y0 = Math.max(0, y0 - 2);
    const cropW = Math.min(width, x1 + 3) - x0, cropH = Math.min(height, y1 + 3) - y0;
    const crop = makeCanvas(cropW, cropH);
    crop.getContext('2d').drawImage(canvas, x0, y0, cropW, cropH, 0, 0, cropW, cropH);
    output.images[name] = crop.toDataURL('image/png').split(',')[1];
    output.RosterFrames[name] = round([cropW / texels, cropH / texels, -(left + x0) / cropW, (top + y0 + cropH) / cropH]);
    output.RosterDepths[name] = partDepth(model, includeArm);
    output.RosterSockets[`${name}#${slot}`] = project(model.pa[`socket_${slot}`], scale);
    output.RosterPivots[`${name}#${slot}`] = project(model.pa[`j${slot.slice(-1)}`], scale);
  }

  function partCenters(model) {
    const groups = {};
    for (const piece of model.prims) {
      const key = piece.g === 'arms' && piece.side ? (piece.side > 0 ? 'armR' : 'armL') : piece.g === 'arms' ? 'core' : piece.g;
      const group = groups[key] ||= { sums: [0, 0, 0], count: 0 };
      for (let index = piece.v0; index < piece.v1; index++) {
        const point = model.V[index];
        point.forEach((value, axis) => { group.sums[axis] += value; });
        group.count++;
      }
    }
    return Object.fromEntries(Object.entries(groups).map(([key, group]) => [key, group.sums.map(value => value / group.count)]));
  }

  function module(id, slot, stage, evolution) {
    return { id: evolution || id, slot, lvl: [1, 4, 8, WEAPON_MAX_LEVEL][stage - 1], evo: stage === 4,
      t: 0.3, st: {}, anim: {} };
  }

  function box() {
    return { images: {}, ActorFrames: {}, ActorMuzzles: {}, RosterFrames: {}, RosterDepths: {}, RosterSockets: {},
      RosterPivots: {}, RosterFits: {}, RosterScales: {}, RosterPartMotion: {}, RosterEmitters: {}, RosterArmWidths: {} };
  }

  function renderRobot(id, motionOnly = false, rearRail = false, heading = null) {
    const output = box();
    const robot = ROBOTS.find(candidate => candidate.id === id);
    const parts = startPartsFor(robot);
    if (!motionOnly && !rearRail) portraits(output.images, robot, parts);
    const form = formFor(Object.values(parts).reduce((sum, part) => sum + part.rank, 0));
    const weapon = robot.weapon;
    // Omega's weapon is randomly selected by the run. Its reusable stock
    // frame has the authored empty sockets and leaves the weapon to the rig.
    const slot = weapon ? SLOT_PREF[weapon][0] : null;
    const mounts = weapon ? [module(weapon, slot, 1, null)] : [];
    const railMounts = rearRail === 'right' ? ['back', 'shR'] : ['back', 'shR', 'shL'];
    const rail = rearRail ? railMounts.map(slot => ({ ...module('rail', slot, 1, null), hidden: slot !== 'back' })) : [];
    output.RosterScales[id] = [round([robotK(makeLook(robot, parts, form, 0), 'front') / (VIEW_K.front * ROBOT_BASE_SCALE)])[0]];
    for (let direction = 0; direction < 8; direction++) {
      if (heading !== null && direction !== heading) continue;
      const yaw = -direction * Math.PI / 4;
      const base = `actor-${id}-${direction}`;
      const bodyKey = `roster-body-${id}-${direction}`;
      function pose(suffix, time, { stride, dash, power = 0, expansion = 0, firing = false } = {}) {
        if (firing && (motionOnly || rearRail)) return;
        const look = makeLook(robot, parts, form, power);
        const scale = robotK(look, 'front');
        const walking = stride !== undefined;
        const gear = firing ? mounts.map(mount => ({ ...mount, anim: { fire: 1 } })) : mounts;
        const actorPose = robotPose(look, time, { static: !walking, aim: yaw, hd: yaw, moving: walking ? 1 : 0,
          mvDir: yaw, wp: walking ? stride * TAU : 0, mounts: gear });
        if (firing) actorPose.kick = KICK[weapon] || 0;
        if (rearRail) {
          const model = buildRobot(look, { ...actorPose, mounts: rail });
          if (expansion) explodeAnim(expansion)(model);
          const { matrices, trails } = splitPose(model, dash === undefined ? 0 : dash, yaw, scale);
          const name = `${bodyKey}-${rearRail === 'right' ? 'right' : 'center'}-rail${suffix}`;
          saveActor(output, name, model, look.pal, scale, trails, output.RosterFrames, bodyPart);
          stockSockets(output, name, model, scale, matrices, expansion);
          return;
        }
        if (!motionOnly) {
          const model = buildRobot(look, actorPose);
          const muzzle = model.anchors[slot];
          if (weapon && !muzzle) throw new Error(`Missing ${weapon} emitter for ${base + suffix}`);
          if (muzzle) bindAnchor(model, slot, muzzle);
          if (expansion) explodeAnim(expansion)(model);
          const { matrices, trails } = splitPose(model, dash === undefined ? 0 : dash, yaw, scale);
          const name = base + suffix;
          saveActor(output, name, model, look.pal, scale, trails);
          stockSockets(output, name, model, scale, matrices, expansion);
          if (muzzle) output.ActorMuzzles[name] = round(project(muzzle.p, scale), 1000);
          if (firing) return;
        }

        const bare = buildRobot(look, { ...actorPose, mounts: [] });
        const centers = partCenters(bare);
        if (expansion) explodeAnim(expansion)(bare);
        const action = splitPose(bare, dash === undefined ? 0 : dash, yaw, scale);
        const fittedBody = bodyKey + suffix;
        for (const [part, center] of Object.entries(partCenters(bare))) {
          const original = centers[part];
          output.RosterPartMotion[`${fittedBody}#${part}`] = project(center.map((value, index) => value - original[index]), scale);
        }
        if (motionOnly) return;
        saveActor(output, fittedBody, bare, look.pal, scale, action.trails, output.RosterFrames, bodyPart);
        stockSockets(output, fittedBody, bare, scale, action.matrices, expansion);
        for (const arm of ['armL', 'armR']) {
          const key = `roster-arm-${id}-${arm}-${direction}${suffix}`;
          armLayer(output, key, bare, look.pal, scale, arm);
          output.RosterSockets[`${key}#${arm}`] = output.RosterSockets[`${fittedBody}#${arm}`];
          output.RosterPivots[`${key}#${arm}`] = output.RosterPivots[`${fittedBody}#${arm}`];
        }
      }
      pose('', 0.19);
      if (!motionOnly && !rearRail) renderFittings(output, robot, parts, form, direction, yaw);
      if (weapon) pose('-fire', 0.19, { firing: true });
      for (let frame = 0; frame < 8; frame++) {
        const stride = frame / 8, dash = frame / 7, time = dash * 0.85;
        const expansion = time < 0.55 ? 0.05 * seg(time, 0.1, 0.55)
          : odOpen(time) + 0.22 * (1 - ease.outBack(seg(time, 0.55, 0.85)));
        pose(`-walk-${frame}`, stride * 0.7, { stride });
        if (weapon) pose(`-walk-${frame}-fire`, stride * 0.7, { stride, firing: true });
        pose(`-dash-${frame}`, dash === 0 || dash === 1 ? 0.19 : dash * 0.22, { dash });
        pose(`-overdrive-${frame}`, time, { power: ease.inOutCubic(seg(time, 0.1, 0.55)), expansion });
        pose(`-overdrive-walk-${frame}`, stride * 0.7, { stride, power: 1, expansion: odOpen(stride * 0.7) });
      }
    }
    return output;
  }

  function renderFittings(output, robot, parts, form, direction, yaw, recoil = false) {
    const id = robot.id;
    const bodyKey = `roster-body-${id}-${direction}`;
    const look = makeLook(robot, parts, form, 0);
    const scale = robotK(look, 'front');
    const modelFor = gear => buildRobot(look, robotPose(look, 0.19, { static: true, aim: yaw, hd: yaw, mounts: gear }));
    {
      // All occupied poses share the same receiver, including fork-mounted modules.
      const weapon = 'blaster';
      const arms = ['armL', 'armR'];
      const armsModel = modelFor(arms.map(arm => ({ ...module(weapon, arm, 1, null), anim: recoil ? { fire: 1 } : {} })));
      for (const arm of arms) {
        const name = `roster-arm-${id}-${arm}-${direction}-inline`;
        armLayer(output, recoil ? `mechanism-arm-fit-${name}` : name, armsModel, look.pal, scale, arm);
      }
    }
    if (recoil) return;
    for (const weapon of WEAPON_ORDER) for (const mount of SLOT_PREF[weapon].filter(candidate => !candidate.startsWith('arm'))) {
      for (const evolution of [null, ...weaponEvolutionIds(weapon)]) {
        const installed = modelFor([module(weapon, mount, evolution ? 4 : 1, evolution)]);
        output.RosterFits[`${bodyKey}#${mount}#${evolution || weapon}`] = project(installed.pa[`socket_${mount}`], scale);
      }
    }
  }

  function renderFieldCache() {
    const size = 192, combatPivot = 0.73;
    const palette = enemyPal(campaignSector('rust').pal, ENEMIES.prop.acc, false);
    const radius = ENEMIES.prop.r;
    const model = eModelMesh('prop', radius, Math.PI / 4, { ph: 0, mv: 0, t: 0, pal: palette, pose: 'walk' }, 0);
    const canvas = makeCanvas(size, size), images = {};
    draw(canvas, model, palette, size / (radius * 4), size / 2, size * combatPivot);
    save(images, 'field-cache', canvas);
    return images;
  }

  function renderSharedWeapons() {
    const output = box();
    const robot = ROBOTS.find(candidate => candidate.id === 'iskra');
    const look = makeLook(robot, startPartsFor(robot), 0, 0);
    const scale = robotK(look, 'front');
    for (let direction = 0; direction < 8; direction++) {
      const yaw = -direction * Math.PI / 4;
      for (const id of WEAPON_ORDER) for (const slot of SLOT_PREF[id].filter(key => !key.startsWith('arm'))) {
        for (let stage = 1; stage <= 4; stage++) for (const evolution of (stage === 4 ? weaponEvolutionIds(id) : [null])) {
          const mounts = [module(id, slot, stage, evolution)];
          const pose = robotPose(look, 0.19, { static: true, aim: yaw, hd: yaw, mounts });
          const model = buildRobot(look, pose);
          const suffix = evolution && evolution !== WEAPONS[id].evo ? `-${evolution}` : '';
          const name = `chassis-weapon-iskra-${id}-${slot}-${stage}${suffix}-${direction}`;
          const select = piece => piece.slot === slot;
          saveActor(output, name, model, look.pal, scale, [], output.RosterFrames, select);
          output.RosterSockets[`${name}#${slot}`] = project(model.pa[`socket_${slot}`], scale);
          output.RosterDepths[name] = partDepth(model, select);
          for (const [key, anchor] of Object.entries(model.anchors)) {
            if (key.startsWith(slot)) output.RosterEmitters[key === slot ? name : `${name}#${key}`] = project(anchor.p, scale);
          }
        }
      }
    }
    return output;
  }

  function renderStockComponents(ids, components = PART_ORDER) {
    const output = box();
    const relevantSockets = { core: ['armL', 'armR', 'shL', 'shR', 'chest'], back: ['back'], arms: ['armL', 'armR'] };
    for (const id of ids) {
      const robot = ROBOTS.find(candidate => candidate.id === id);
      const parts = startPartsFor(robot);
      // Match the other chassis component exports at prototype form scale.
      // The app supplies form scaling when it assembles a customized robot.
      const look = makeLook(robot, parts, 0, 0), scale = robotK(look, 'front');
      const armStyle = styleOf(look).arms, rank = parts.arms.rank;
      output.RosterArmWidths[id] = round([[1.8, 2.1, 2.38][rank] * armStyle, [1.9, 2.3, 2.65][rank] * armStyle]);
      for (let direction = 0; direction < 8; direction++) {
        const yaw = -direction * Math.PI / 4;
        const model = buildRobot(look, robotPose(look, 0.19, { static: true, aim: yaw, hd: yaw, mounts: [] }));
        for (const part of components) {
          const name = `roster-part-${id}-${part}-${parts[part].rank}-${direction}`;
          // Modular arm images already carry their own fixed shoulder cylinders.
          // The torso slice must not also show the original arm's cylinders.
          const select = piece => piece.g === part && (part !== 'arms' || !!piece.side);
          saveActor(output, name, model, look.pal, scale, [], output.RosterFrames, select);
          output.RosterDepths[name] = partDepth(model, select);
          for (const slot of relevantSockets[part] || []) {
            const joint = slot.startsWith('arm') ? model.pa[`j${slot.slice(-1)}`] : model.pa[`socket_${slot}`];
            output.RosterSockets[`${name}#${slot}`] = project(model.pa[`socket_${slot}`], scale);
            output.RosterPivots[`${name}#${slot}`] = project(joint, scale);
          }
        }
      }
    }
    return output;
  }

  function renderStockLegGaits(ids) {
    const output = box();
    const selectLegs = piece => piece.g === 'legs';
    for (const id of ids) {
      const robot = ROBOTS.find(candidate => candidate.id === id);
      const parts = startPartsFor(robot);
      const look = makeLook(robot, parts, 0, 0), scale = robotK(look, 'front');
      for (let direction = 0; direction < 8; direction++) {
        const yaw = -direction * Math.PI / 4;
        for (let frame = 0; frame < 8; frame++) {
          const stride = frame / 8;
          const pose = robotPose(look, stride * 0.7, { aim: yaw, hd: yaw, mvDir: yaw,
            moving: 1, wp: stride * TAU, dist: stride * 5 / 0.36, mounts: [] });
          const name = `roster-part-${id}-legs-${parts.legs.rank}-${direction}-walk-${frame}`;
          saveActor(output, name, buildRobot(look, pose), look.pal, scale, [], output.RosterFrames, selectLegs);
        }
      }
    }
    return { images: output.images, RosterFrames: output.RosterFrames };
  }

  function renderArmRecoil(id, direction) {
    const output = box();
    const robot = ROBOTS.find(candidate => candidate.id === id);
    const parts = startPartsFor(robot);
    const form = formFor(Object.values(parts).reduce((sum, part) => sum + part.rank, 0));
    renderFittings(output, robot, parts, form, direction, -direction * Math.PI / 4, true);
    return { images: output.images, frames: output.RosterFrames, sockets: output.RosterSockets };
  }

  return { renderRobot, renderFieldCache, renderSharedWeapons, renderStockComponents, renderStockLegGaits, renderArmRecoil,
    renderPortraits };
}

function writeJSON(filename, value) {
  fs.writeFileSync(filename, `${JSON.stringify(value, null, 2)}\n`);
}

async function writeImages(images) {
  const entries = Object.entries(images);
  for (let start = 0; start < entries.length; start += 12) {
    await Promise.all(entries.slice(start, start + 12).map(async ([name, data]) => {
      const directory = path.join(assets, `${name}.imageset`), filename = `${name}.png`;
      fs.mkdirSync(directory, { recursive: true });
      const png = Buffer.from(data, 'base64');
      const optimized = await sharp(png).png({ compressionLevel: 9, adaptiveFiltering: true }).toBuffer();
      fs.writeFileSync(path.join(directory, filename), optimized.length < png.length ? optimized : png);
      writeJSON(path.join(directory, 'Contents.json'), { images: [{ filename, idiom: 'universal' }], info });
    }));
  }
}

async function run() {
  const motionOnly = process.argv.includes('--motion');
  const partsOnly = process.argv.includes('--stock-components');
  const legGaitsOnly = process.argv.includes('--stock-leg-gaits');
  const prototypePanelsOnly = process.argv.includes('--prototype-panels');
  const html = fs.readFileSync(path.join(web, 'index.html'), 'utf8');
  const scripts = [...html.matchAll(/<script src="([^\"]+\.js)"><\/script>/g)]
    .map(match => match[1]).filter(script => script !== 'js/main.js');
  if (!scripts.length) throw new Error('Missing source renderer scripts');
  const metadata = {};
  const browser = await chromium.launch({ executablePath: process.env.ISKRA_CHROMIUM,
    args: ['--disable-background-networking'] });
  try {
    const tab = await browser.newPage();
    const errors = [];
    tab.on('pageerror', error => errors.push(error.message));
    await tab.route('**/*', route => route.abort());
    for (const script of scripts) await tab.addScriptTag({ path: path.join(web, script) });
    if (errors.length) throw new Error(errors.join('\n'));
    await tab.evaluate(exporter => { window.nativeRoster = (0, eval)(`(${exporter})`)(); }, rosterExporter.toString());
    if (prototypePanelsOnly) {
      for (const id of ['iskra', 'osa', ...roster]) {
        await writeImages(await tab.evaluate(robot => window.nativeRoster.renderPortraits(robot), id));
      }
      const { images } = await tab.evaluate(ids => window.nativeRoster.renderStockComponents(ids, ['core']), roster);
      await writeImages(images);
      console.log(`Refreshed prototype portraits and ${Object.keys(images).length} stock torso textures`);
      return;
    }
    if (!motionOnly && !partsOnly && !legGaitsOnly) {
      await writeImages(await tab.evaluate(() => window.nativeRoster.renderFieldCache()));
      for (const id of roster) {
        const { images, ...notes } = await tab.evaluate(robot => window.nativeRoster.renderRobot(robot), id);
        await writeImages(images);
        for (const [name, data] of Object.entries(notes)) Object.assign(metadata[name] ||= {}, data);
        console.log(`Exported ${Object.keys(images).length} ${id} textures`);
      }
      const { images, ...notes } = await tab.evaluate(() => window.nativeRoster.renderSharedWeapons());
      await writeImages(images);
      for (const [name, data] of Object.entries(notes)) Object.assign(metadata[name] ||= {}, data);
      console.log(`Exported ${Object.keys(images).length} shared torso weapon textures`);
    }
    if (!partsOnly && !legGaitsOnly) {
      const motion = metadata.RosterPartMotion ||= {};
      for (const id of ['iskra', 'osa']) {
        Object.assign(motion, await tab.evaluate(robot => window.nativeRoster.renderRobot(robot, true).RosterPartMotion, id));
      }
    }
    if (!motionOnly && !legGaitsOnly) {
      const { images, ...notes } = await tab.evaluate(ids => window.nativeRoster.renderStockComponents(ids), roster);
      await writeImages(images);
      for (const [name, data] of Object.entries(notes)) {
        if (Object.keys(data).length) Object.assign(metadata[name] ||= {}, data);
      }
      console.log(`Exported ${Object.keys(images).length} stock component textures`);
    }
    if (!motionOnly || legGaitsOnly) {
      const { images, RosterFrames } = await tab.evaluate(ids => window.nativeRoster.renderStockLegGaits(ids), roster);
      await writeImages(images);
      Object.assign(metadata.RosterFrames ||= {}, RosterFrames);
      console.log(`Exported ${Object.keys(images).length} stock walking leg textures`);
    }
  } finally {
    await browser.close();
  }
  for (const [name, data] of Object.entries(metadata)) {
    const directory = path.join(assets, `${name}.dataset`), filename = `${name}.json`;
    const output = path.join(directory, filename);
    const preserveExisting = name.startsWith('Actor') || motionOnly || partsOnly || legGaitsOnly;
    const existing = preserveExisting && fs.existsSync(output) ? JSON.parse(fs.readFileSync(output, 'utf8')) : {};
    fs.mkdirSync(directory, { recursive: true });
    writeJSON(path.join(directory, 'Contents.json'), { data: [{ filename, idiom: 'universal' }], info });
    writeJSON(output, { ...existing, ...data });
  }
}

module.exports = { rosterExporter };

if (require.main === module) run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
