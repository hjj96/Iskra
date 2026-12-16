#!/usr/bin/env node
'use strict';

// Export the original v34 builders as independently replaceable chassis parts.
// Run with Node.js, Playwright, Chromium and sharp for lossless PNG compression.
const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');
const sharp = require('sharp');

const web = path.resolve(__dirname, '../../iskra');
const bundledAssets = path.resolve(__dirname, '../IskraIOS/Assets.xcassets');
const assets = process.env.ISKRA_CHASSIS_OUTPUT || bundledAssets;
const nativeRobots = ['iskra', 'osa'];
const info = { author: 'xcode', version: 1 };

function chassisExporter() {
  const pixelsPerPoint = 3;
  const pitch = VIEW_PITCH.front, sine = Math.sin(pitch), cosine = Math.cos(pitch);
  const round = value => Math.round(value * 1e6) / 1e6;
  const project = ([x, y, z], scale) => [round(x * scale), round((y * sine + z * cosine) * scale)];
  const projectDelta = (after, before, scale) => project(after.map((value, axis) => value - before[axis]), scale);
  const pixelPoint = ([x, y, z], scale) => [x * scale * pixelsPerPoint, (-y * sine - z * cosine) * scale * pixelsPerPoint];
  const armorName = (key, selection) => selection?.armorRobot ? `${key}-armor-${selection.armorRobot}` : key;
  let editionSweep = null;

  function selectedPart(base, part, rank, branch = null) {
    const selection = { rank, branch };
    const group = editionSweep && MODULE_VARIANTS[partVariantGroup(part, branch)];
    const variant = group && rank >= group.minRank && group.variants.find(candidate => candidate.rarity === editionSweep.rarity);
    if (variant) selection.variant = variant.id;
    return { ...base, [part]: selection };
  }

  function partsList(part, selection = null) {
    const base = [{ rank: 0 }, { rank: 1 }, { rank: 2 }];
    const branches = Object.keys(activePartBranches(part, { includeArchived: part === 'legs' }));
    let parts = base.concat(branches.flatMap(branch => [3, 4, 5].map(rank => ({ rank, branch }))));
    if (selection) {
      const selected = selection[part];
      if (!selected) return [];
      if (Array.isArray(selected)) parts = parts.filter(({ branch }) => selected.includes(branch));
    }
    if (!editionSweep) return parts;
    if (editionSweep.parts && !editionSweep.parts.includes(part)) return [];
    return parts.filter(({ rank, branch }) => {
      const group = MODULE_VARIANTS[partVariantGroup(part, branch)];
      return group && rank >= group.minRank;
    });
  }

  function capture(output, name, mesh, palette, scale, selected, trails = []) {
    let left = Infinity, right = -Infinity, top = Infinity, bottom = -Infinity;
    function include(x, y, pad = 0) {
      left = Math.min(left, x - pad); right = Math.max(right, x + pad);
      top = Math.min(top, y - pad); bottom = Math.max(bottom, y + pad);
    }
    function decalBounds(decal) {
      const spread = decal.k === 'glow' ? decal.r : decal.k === 'flame' ? decal.w * 2.2 : 0;
      for (const point of [decal.a, decal.b, decal.p, decal.q, ...(decal.pts || [])]) {
        if (point) include(...pixelPoint(point, scale), spread * scale * pixelsPerPoint);
      }
    }
    const primitives = mesh.prims.filter(piece => selected(piece, piece));
    for (const primitive of primitives) {
      for (let index = primitive.v0; index < primitive.v1; index++) include(...pixelPoint(mesh.V[index], scale));
      for (let index = primitive.f0; index < primitive.f1; index++) {
        for (const decal of mesh.F[index].dec || []) decalBounds(decal);
      }
    }
    for (const decal of mesh.O) if (selected(decal, mesh.prims[decal.pi])) decalBounds(decal);
    for (const [x, y] of trails.flat()) include(x * pixelsPerPoint, y * pixelsPerPoint);
    if (!Number.isFinite(left)) throw new Error(`Missing geometry for ${name}`);
    left = Math.floor(left) - 7; right = Math.ceil(right) + 7;
    top = Math.floor(top) - 7; bottom = Math.ceil(bottom) + 7;
    const width = right - left, height = bottom - top;
    const canvas = makeCanvas(width, height), context = canvas.getContext('2d');
    context.setTransform(pixelsPerPoint, 0, 0, pixelsPerPoint, -left, -top);
    for (const trail of trails) {
      context.beginPath();
      for (const [index, [x, y]] of trail.entries()) index ? context.lineTo(x, y) : context.moveTo(x, y);
      context.lineCap = 'round';
      context.strokeStyle = 'rgba(70,227,255,0.28)'; context.lineWidth = 2.4; context.stroke();
      context.strokeStyle = 'rgba(234,246,255,0.55)'; context.lineWidth = 0.8; context.stroke();
    }
    const hidden = [];
    for (const piece of [...mesh.F, ...mesh.O]) {
      if (!piece.hid && !selected(piece, mesh.prims[piece.pi])) {
        piece.hid = true;
        hidden.push(piece);
      }
    }
    mesh.zc = 0;
    context.setTransform(scale * pixelsPerPoint, 0, 0, scale * pixelsPerPoint, -left, -top);
    renderMesh(context, mesh, palette, 'front', { pitch, dpr: pixelsPerPoint });
    for (const piece of hidden) piece.hid = false;

    const alpha = context.getImageData(0, 0, width, height).data;
    let x0 = width, x1 = -1, y0 = height, y1 = -1, painted = 0;
    for (let y = 0; y < height; y++) for (let x = 0; x < width; x++) {
      const amount = alpha[(y * width + x) * 4 + 3];
      if (amount < 5) continue;
      x0 = Math.min(x0, x); x1 = Math.max(x1, x); y0 = Math.min(y0, y); y1 = Math.max(y1, y);
      if (amount < 80) continue;
      if (Math.min(x, y, width - x - 1, height - y - 1) < 2) throw new Error(`Clipped ${name}`);
      painted++;
    }
    if (painted < 16) throw new Error(`Empty ${name}`);
    x0 = Math.max(0, x0 - 2); y0 = Math.max(0, y0 - 2);
    const cropW = Math.min(width, x1 + 3) - x0, cropH = Math.min(height, y1 + 3) - y0;
    const crop = makeCanvas(cropW, cropH);
    crop.getContext('2d').drawImage(canvas, x0, y0, cropW, cropH, 0, 0, cropW, cropH);
    output.images[name] = crop.toDataURL('image/png').split(',')[1];
    output.ChassisFrames[name] = [cropW / pixelsPerPoint, cropH / pixelsPerPoint,
      -(left + x0) / cropW, (top + y0 + cropH) / cropH].map(round);
    output.ChassisDepths[name] = [round(primitives.reduce((sum, { c }) => sum - c[1] * cosine + c[2] * sine, 0) / primitives.length)];
  }

  function splitPose(mesh, progress, yaw, scale) {
    if (progress === 0 || progress === 1) return [];
    const matrices = new Map(), trails = [];
    const dx = Math.cos(yaw), dy = Math.sin(yaw);
    const distance = 640 * 0.22;
    const group = piece => piece.g === 'arms' ? (piece.side ? `arms${piece.side}` : 'core') : piece.g;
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
      const key = group({ g: section.only, side: section.armSide });
      const hinge = section.only === 'arms' ? (section.armSide > 0 ? 'jR' : 'jL') : section.only;
      const center = mesh.pa[hinge] || [0, 0, ZC];
      matrices.set(key, animMat(center, x / scale, -y / (scale * sine), lift * 7,
        ...axis, lift * spin * 1.4, 1));
    }
    mesh.animate(piece => ({ m: matrices.get(group(piece)) }), decal => matrices.get(group(decal)));
    return trails;
  }

  function metadata(output, name, mesh, scale, part = null, slots = []) {
    for (const slot of slots) {
      const socket = mesh.pa[`socket_${slot}`];
      if (!socket) continue;
      const pivot = slot.startsWith('arm') ? mesh.pa[`j${slot.slice(-1)}`] : socket;
      output.ChassisSockets[`${name}#${slot}`] = project(socket, scale);
      output.ChassisPivots[`${name}#${slot}`] = project(pivot, scale);
    }
    for (const [key, anchor] of Object.entries(mesh.anchors)) {
      if (SLOTS.some(slot => key.startsWith(slot))) continue;
      const owner = mesh.prims.find(primitive => primitive.anchors?.includes(anchor));
      if (owner && owner.g !== part) continue;
      output.ChassisEmitters[`${name}#${key}`] = project(anchor.p, scale);
    }
  }

  function poses() {
    const result = [{ suffix: '', time: 0.19 }];
    for (let index = 0; index < 8; index++) {
      const stride = index / 8, dash = index / 7, time = dash * 0.85;
      const expansion = time < 0.55 ? 0.05 * seg(time, 0.1, 0.55)
        : odOpen(time) + 0.22 * (1 - ease.outBack(seg(time, 0.55, 0.85)));
      result.push({ suffix: `-walk-${index}`, time: stride * 0.7, stride });
      result.push({ suffix: `-dash-${index}`, time: dash * 0.22, dash });
      result.push({ suffix: `-overdrive-${index}`, time, power: ease.inOutCubic(seg(time, 0.1, 0.55)), expansion });
      result.push({ suffix: `-overdrive-walk-${index}`, time: stride * 0.7, stride, power: 1, expansion: odOpen(stride * 0.7) });
    }
    return result;
  }

  function renderHands(output, robot, direction, token, parts, build, yaw, motion, recoil = false) {
    for (const spider of (recoil ? [false] : [false, true])) {
      const fitted = spider ? selectedPart(parts, 'legs', 3, 'C') : parts;
      // The occupied sleeve ends at the wrist. Forks belong to the separate module layer.
      for (const pose of (recoil ? ['inline'] : spider ? ['free'] : ['free', 'inline'])) {
        const mounts = pose === 'free' ? [] : ['armL', 'armR'].map(slot => ({ id: 'blaster',
          slot, lvl: 1, anim: recoil ? { fire: 1 } : {} }));
        // The free-arm walk follows the source wrist and shoulder motion.
        const samples = pose === 'free' ? motion.filter(sample => sample.suffix === '' || sample.suffix.startsWith('-walk-'))
          : [{ suffix: '', time: 0.19 }];
        for (const sample of samples) {
          const { mesh, look, scale } = build(fitted, { ...sample, mounts });
          for (const [slot, side] of [['armL', -1], ['armR', 1]]) {
            const sideOf = (piece, primitive) => piece.side || (primitive?.c
              ? Math.sign(-Math.sin(yaw) * primitive.c[0] - Math.cos(yaw) * primitive.c[1]) : 0);
            const rest = `chassis-arm-${robot}-${token}-${slot}-${direction}${spider ? '-spider' : ''}${pose === 'free' ? '' : `-${pose}`}${sample.suffix}`;
            const name = recoil ? `mechanism-arm-fit-${rest}` : rest;
            capture(output, name, mesh, look.pal, scale, (piece, primitive) =>
              piece.g === 'arms' && !piece.slot && sideOf(piece, primitive) === side);
            metadata(output, name, mesh, scale, 'arms', [slot]);
          }
        }
      }
    }
  }

  function renderDirection(robotID, direction, spiderLeapOnly = false, selection = null, sawCradles = false) {
    const output = { images: {}, ChassisFrames: {}, ChassisLifts: {}, ChassisSockets: {}, ChassisPivots: {},
      ChassisDepths: {}, ChassisEmitters: {}, ChassisWidths: {} };
    const robot = ROBOTS.find(candidate => candidate.id === robotID);
    const starting = startPartsFor(robot);
    const yaw = -direction * Math.PI / 4;
    const motion = poses();
    const upperKey = `chassis-upper-${robotID}-${direction}`;
    const build = (parts, { time = 0.19, stride, dash, spiderFold = 0, power = 0, expansion = 0, form = 0, family = null, mounts = [] } = {}) => {
      const look = makeLook(robot, parts, form, power);
      if (family) look.workshopFamily = family;
      const walking = stride !== undefined;
      const pose = robotPose(look, time, { static: !walking, aim: yaw, hd: yaw, mvDir: yaw,
        wp: walking ? stride * TAU : 0, dist: walking ? stride * 5 / 0.36 : 0, moving: walking ? 1 : 0, spiderFold, mounts });
      const mesh = buildRobot(look, pose);
      if (expansion) explodeAnim(expansion)(mesh);
      const scale = robotK(look, 'front');
      const trails = dash === undefined ? [] : splitPose(mesh, dash, yaw, scale);
      return { mesh, look, scale, trails };
    };
    function renderWeapons(ids, anim) {
      for (const id of ids) for (const slot of SLOT_PREF[id].filter(key => key.startsWith('arm'))) {
        // Volt uses the live mesh. The old ID remains only for saved equipment and native icon keys.
        if (id === 'trigon') continue;
        for (let stage = 1; stage <= 4; stage++) for (const evolution of (stage === 4 ? weaponEvolutionIds(id) : [null])) {
          const weapon = { id: evolution || id, slot, lvl: [1, 4, 8, WEAPON_MAX_LEVEL][stage - 1], evo: stage === 4, st: {}, t: 0.2, anim: { ...anim } };
          const { mesh, look, scale } = build(starting, { mounts: [weapon] });
          const alternate = evolution && evolution !== WEAPONS[id].evo ? `-${evolution}` : '';
          const name = `chassis-weapon-${robotID}-${id}-${slot}-${stage}${alternate}-${direction}`;
          capture(output, name, mesh, look.pal, scale, piece => piece.slot === slot);
          metadata(output, name, mesh, scale, 'weapon', [slot]);
          for (const [key, anchor] of Object.entries(mesh.anchors)) {
            if (!key.startsWith(slot)) continue;
            output.ChassisEmitters[key === slot ? name : `${name}#${key}`] = project(anchor.p, scale);
          }
        }
      }
    }
    if (sawCradles) {
      renderWeapons(['saw'], { out: 1 });
      return output;
    }
    function renderSpiderLeap() {
      const spider = selectedPart(starting, 'legs', 5, 'C');
      for (const flying of [false, true]) {
        const parts = flying ? selectedPart(spider, 'back', 3, 'C') : spider;
        const root = `chassis-part-${robotID}-legs-5C-${direction}${flying ? '-repulsor' : ''}`;
        for (let frame = 0; frame < 8; frame++) {
          const progress = frame / 7;
          const { mesh, look, scale } = build(parts, { time: progress * 0.36, spiderFold: Math.sin(Math.PI * progress) });
          const key = `${root}-dash-${frame}`;
          capture(output, key, mesh, look.pal, scale, piece => piece.g === 'legs');
          output.ChassisLifts[key] = project([0, 0, mesh.lift], scale);
        }
      }
    }
    if (spiderLeapOnly) {
      renderSpiderLeap();
      return { images: output.images, ChassisFrames: output.ChassisFrames,
        ChassisDepths: output.ChassisDepths, ChassisLifts: output.ChassisLifts };
    }
    const upperLifts = new Map();
    for (const sample of editionSweep || (selection && !selection.legs) ? [] : motion) {
      const { mesh, look, scale, trails } = build(starting, sample);
      upperLifts.set(sample.suffix, mesh.lift);
      if (!selection) {
        capture(output, upperKey + sample.suffix, mesh, look.pal, scale,
          piece => piece.g !== 'legs' && (piece.g !== 'arms' || !piece.side), trails);
      }
    }

    for (const part of PART_ORDER) for (const { rank, branch } of partsList(part, selection)) {
      const parts = selectedPart(starting, part, rank, branch);
      const token = `${rank}${branch || ''}`;
      const base = `chassis-part-${robotID}-${part}-${token}-${direction}`;
      const name = armorName(base, selection);
      if (part === 'legs') {
        for (const repulsor of [false, true]) {
          const installed = repulsor ? selectedPart(parts, 'back', 3, 'C') : parts;
          const key = name + (repulsor ? '-repulsor' : '');
          for (const sample of motion) {
            // Active chassis also have an authored set of split and held overdrive poses.
            const archived = branch && !isActivePartBranch('legs', branch);
            if (rank === 5 && branch === 'C' && sample.suffix.startsWith('-dash-')) continue;
            if (archived && sample.suffix !== '' && !sample.suffix.startsWith('-walk-')) continue;
            if (sample.suffix.startsWith('-overdrive') && sample.suffix !== '-overdrive-7') continue;
            if (repulsor && sample.suffix !== '' && !sample.suffix.startsWith('-walk-')) continue;
            const { mesh, look, scale } = build(installed, sample);
            capture(output, key + sample.suffix, mesh, look.pal, scale, piece => piece.g === 'legs');
            if (!editionSweep) output.ChassisLifts[key + sample.suffix] = project([0, 0, mesh.lift - upperLifts.get(sample.suffix)], scale);
            metadata(output, key + sample.suffix, mesh, scale, part);
          }
        }
      } else {
        const { mesh, look, scale } = build(parts);
        capture(output, name, mesh, look.pal, scale, piece => piece.g === part);
        const slots = part === 'core' ? ['shL', 'shR', 'chest'] : part === 'back' ? ['back'] : part === 'arms' ? ['armL', 'armR'] : [];
        metadata(output, name, mesh, scale, part, part === 'core' ? [...slots, 'armL', 'armR'] : slots);
        if (part === 'core') output.ChassisWidths[name] = [round(robotLayout(look).tw / robotLayout(makeLook(robot, starting, 0, 0)).tw)];
        if (part === 'arms') renderHands(output, robotID, direction, token, parts, build, yaw, motion);
      }
    }

    if (!selection && (!editionSweep || !editionSweep.parts || editionSweep.parts.includes('legs'))) renderSpiderLeap();

    if (selection?.wristFittings) renderWeapons(WEAPON_ORDER, {});
    if (editionSweep || selection) return output;

    renderWeapons(WEAPON_ORDER, {});

    Object.assign(output.ChassisSockets, formPoints(robotID, direction, output));
    return output;
  }

  function formPoints(robotID, direction, output = null) {
    const robot = ROBOTS.find(candidate => candidate.id === robotID);
    const yaw = -direction * Math.PI / 4;
    const result = {};
    const references = [
      [[0], [0], [0], [0], [0]],
      [[1], [1], [1], [1], [0]],
      [[3, 'D'], [3, 'E'], [1], [1], [1]],
      [[4, 'D'], [4, 'E'], [3, 'A'], [2], [2]],
      [[5, 'D'], [5, 'E'], [5, 'A'], [4, 'C'], [3, 'A']],
    ];
    for (const [form, slots] of references.entries()) {
      const parts = Object.fromEntries(PART_ORDER.map((part, index) => {
        const [rank, branch = null] = slots[index];
        return [part, { rank, branch }];
      }));
      if (workshopFormIndex(parts) !== form) throw new Error(`Invalid form reference: ${form}`);
      const look = makeLook(robot, parts, form, 0);
      if (form >= 2) look.workshopFamily = 'flywheel';
      const mesh = buildRobot(look, robotPose(look, 0.19, { static: true, aim: yaw, hd: yaw, mounts: [] }));
      const scale = robotK(look, 'front');
      const name = `chassis-form-${robotID}-${form}-${direction}`;
      if (output) capture(output, name, mesh, look.pal, scale, () => true);
      for (const part of PART_ORDER) {
        const depth = point => -point[1] * cosine + point[2] * sine;
        const point = part === 'arms' ? [mesh.pa.jL, mesh.pa.jR].sort((a, b) => depth(b) - depth(a))[0] : mesh.pa[part];
        if (point) result[`${name}#${part}`] = project(point, scale);
      }
    }
    return result;
  }

  function renderArmRecoil(robotID, direction, selection = null) {
    const output = { images: {}, ChassisFrames: {}, ChassisSockets: {}, ChassisPivots: {}, ChassisDepths: {}, ChassisEmitters: {} };
    const robot = ROBOTS.find(candidate => candidate.id === robotID);
    const starting = startPartsFor(robot);
    const yaw = -direction * Math.PI / 4;
    const build = (parts, { mounts }) => {
      const look = makeLook(robot, parts, 0, 0);
      const mesh = buildRobot(look, robotPose(look, 0.19, { static: true, aim: yaw, hd: yaw, mounts }));
      return { mesh, look, scale: robotK(look, 'front') };
    };
    for (const { rank, branch } of partsList('arms', selection)) {
      const parts = selectedPart(starting, 'arms', rank, branch);
      renderHands(output, robotID, direction, `${rank}${branch || ''}`, parts, build, yaw, [], true);
    }
    return { images: output.images, frames: output.ChassisFrames, sockets: output.ChassisSockets };
  }

  function renderRearFittings(robotID, direction, selection = null) {
    const output = { images: {}, ChassisFrames: {}, ChassisDepths: {}, ChassisSockets: {} };
    const robot = ROBOTS.find(candidate => candidate.id === robotID);
    const starting = startPartsFor(robot);
    const roster = robotID !== 'iskra' && robotID !== 'osa';
    const yaw = -direction * Math.PI / 4;
    const mounts = [['rail', 'back'], ['arc', 'shL'], ['arc', 'shR']].map(([id, slot]) => ({ id, slot, lvl: 1, st: {}, anim: {} }));
    const partKey = (part, rank, branch) => `${roster ? 'roster' : 'chassis'}-part-${robotID}-${part}-${rank}${branch || ''}-${direction}`;
    const build = (parts, mounts = []) => {
      const look = makeLook(robot, parts, 0, 0);
      const mesh = buildRobot(look, robotPose(look, 0.19, { static: true, aim: yaw, hd: yaw, mounts }));
      return { mesh, look, scale: robotK(look, 'front') };
    };
    for (const { rank, branch } of roster ? [starting.back] : partsList('back', selection)) {
      const { mesh, look, scale } = build(selectedPart(starting, 'back', rank, branch));
      const key = 'chassis-rear-clear-' + partKey('back', rank, branch);
      capture(output, key, mesh, look.pal, scale, (piece, primitive) => piece.g === 'back' && primitive?.hostSlot !== 'back');
    }
    if (editionSweep || selection) return { images: output.images, RearMountFrames: output.ChassisFrames };
    for (const { rank, branch } of roster ? [starting.head] : partsList('head')) {
      for (const broad of robotID === 'osa' ? [false, true] : [false]) {
        const parts = selectedPart(starting, 'head', rank, branch);
        if (broad) parts.core = { rank: 3, branch: 'A' };
        const { mesh, look, scale } = build(parts, mounts);
        const name = 'chassis-rail-carrier-' + partKey('head', rank, branch) + (broad ? '-broad' : '');
        capture(output, name, mesh, look.pal, scale, (piece, primitive) => primitive?.hostSlot === 'back');
        output.ChassisSockets[name] = project(mesh.pa.socket_back, scale);
      }
    }
    return { images: output.images, RearMountFrames: output.ChassisFrames, RearMountSeats: output.ChassisSockets };
  }

  function renderRightRailFittings(robotID, direction) {
    const output = { images: {}, ChassisFrames: {}, ChassisDepths: {}, ChassisSockets: {} };
    const muzzles = {};
    const robot = ROBOTS.find(candidate => candidate.id === robotID);
    const starting = startPartsFor(robot);
    const roster = robotID !== 'iskra' && robotID !== 'osa';
    const yaw = -direction * Math.PI / 4;
    const mounts = ['back', 'shR'].map(slot => ({ id: 'rail', slot, lvl: 1, st: {}, anim: {}, hidden: slot !== 'back' }));
    for (const { rank, branch } of roster ? [starting.core] : partsList('core')) {
      const parts = selectedPart(starting, 'core', rank, branch);
      const look = makeLook(robot, parts, 0, 0), scale = robotK(look, 'front');
      const mesh = buildRobot(look, robotPose(look, 0.19, { static: true, aim: yaw, hd: yaw, mounts }));
      const host = `${roster ? 'roster' : 'chassis'}-part-${robotID}-core-${rank}${branch || ''}-${direction}`;
      const name = 'chassis-right-rail-carrier-' + host;
      capture(output, name, mesh, look.pal, scale, (piece, primitive) => primitive?.hostSlot === 'back');
      output.ChassisSockets[name] = project(mesh.pa.socket_back, scale);
    }
    if (robotID === 'osa') {
      const look = makeLook(robot, starting, 0, 0), scale = robotK(look, 'front');
      for (let stage = 1; stage <= 4; stage++) for (const evolution of (stage === 4 ? weaponEvolutionIds('rail') : [null])) {
        const weapon = { id: evolution || 'rail', slot: 'back', lvl: [1, 4, 8, WEAPON_MAX_LEVEL][stage - 1],
          evo: stage === 4, st: {}, t: 0.2, anim: {} };
        const alternate = evolution && evolution !== WEAPONS.rail.evo ? `-${evolution}` : '';
        const name = `chassis-weapon-osa-rail-back-${stage}${alternate}-${direction}`;
        const mesh = buildRobot(look, robotPose(look, 0.19, { static: true, aim: yaw, hd: yaw, mounts: [weapon] }));
        capture(output, name, mesh, look.pal, scale, piece => piece.slot === 'back');
        output.ChassisSockets[name + '#back'] = project(mesh.pa.socket_back, scale);
        muzzles[name] = project(mesh.anchors.back.p, scale);
      }
    }
    return { images: output.images, RightRailFrames: output.ChassisFrames, RightRailSeats: output.ChassisSockets,
      RightRailMuzzles: muzzles };
  }

  function renderRocketShoulders(robotID, direction, selection = null) {
    const output = { images: {}, ChassisFrames: {}, ChassisDepths: {}, RocketShoulderFits: {} };
    const robot = ROBOTS.find(candidate => candidate.id === robotID);
    const starting = startPartsFor(robot);
    const yaw = -direction * Math.PI / 4;
    const donor = robotID === 'iskra' || robotID === 'osa';
    const variants = [null, ...MODULE_VARIANTS.rockets.variants.map(variant => variant.id)];
    for (const { rank, branch } of donor ? partsList('core') : [starting.core]) {
      const parts = selectedPart(starting, 'core', rank, branch);
      const look = makeLook(robot, parts, 0, 0);
      const scale = robotK(look, 'front');
      const build = mounts => buildRobot(look, robotPose(look, 0.19, { static: true, aim: yaw, hd: yaw, mounts }));
      const neutral = build([]);
      const host = `${donor ? 'chassis' : 'roster'}-part-${robotID}-core-${rank}${branch || ''}-${direction}`;
      // The fixed shell is determined by the body's current width, the roof
      // profile, and the prototype palette. Several branches share that seat.
      const profile = `${Math.round(robotLayout(look).tw * 1e5)}-${branch === 'A' ? 'bastion' : 'flat'}`;
      for (const slot of ['shL', 'shR']) {
        function rackDepth(mesh) {
          const rack = mesh.prims.filter(piece => piece.slot === slot);
          return round(rack.reduce((sum, { c }) => sum - c[1] * cosine + c[2] * sine, 0) / rack.length);
        }
        const id = `${host}#${slot}`;
        const clear = armorName(`chassis-rocket-clear-${slot}-${host}`, selection);
        capture(output, clear, neutral, look.pal, scale,
          (piece, primitive) => piece.g === 'core' && primitive?.hostSlot !== slot);
        if (editionSweep || selection?.torsoLayersOnly) continue;
        // The interceptor rotates the same fixed fork farther around its axle.
        // Its module origin is above the axle, so rotation also moves the socket.
        const interceptor = build([{ id: 'skyguard', slot, lvl: WEAPON_MAX_LEVEL, evo: true, st: {}, anim: {} }]);
        const fit = { clear, socket: null, depth: 0, interceptorSocket: project(interceptor.pa['socket_' + slot], scale),
          interceptorDepth: rackDepth(interceptor), saddles: {} };
        for (const variant of variants) {
          const weapon = { id: 'missiles', slot, lvl: 4, variant, st: {}, anim: {} };
          const mesh = build([weapon]);
          const edition = variant || 'default';
          const saddle = `chassis-rocket-saddle-${robotID}-${profile}-${slot}-${edition}-${direction}`;
          if (!output.ChassisFrames[saddle]) {
            capture(output, saddle, mesh, look.pal, scale,
              (piece, primitive) => primitive?.hostSlot === slot && !piece.slot);
          }
          const socket = project(mesh.pa['socket_' + slot], scale);
          if (fit.socket && fit.socket.some((value, index) => value !== socket[index])) {
            throw new Error(`Edition moved the launcher seat: ${id}`);
          }
          fit.socket = socket;
          fit.saddles[edition] = saddle;
          if (!variant) fit.depth = rackDepth(mesh);
        }
        output.RocketShoulderFits[id] = fit;
      }
    }
    return { images: output.images, RocketShoulderFrames: output.ChassisFrames, RocketShoulderDepths: output.ChassisDepths,
      RocketShoulderFits: output.RocketShoulderFits };
  }

  function partCenter(mesh, select) {
    const sum = [0, 0, 0];
    let count = 0;
    for (const primitive of mesh.prims.filter(piece => select(piece, piece))) {
      for (let index = primitive.v0; index < primitive.v1; index++) {
        mesh.V[index].forEach((value, axis) => { sum[axis] += value; });
        count++;
      }
    }
    return sum.map(value => value / count);
  }

  function attachSample(mesh, point, select) {
    if (!point) return null;
    let owner = null, closest = Infinity;
    for (const primitive of mesh.prims.filter(select)) {
      const gap = Math.hypot(...primitive.c.map((value, axis) => value - point[axis]));
      if (gap >= closest) continue;
      owner = primitive;
      closest = gap;
    }
    if (!owner) return null;
    const anchor = { p: point, d: [0, 0, 1] };
    (owner.anchors ||= []).push(anchor);
    return anchor;
  }

  function overdriveOffsets(mesh, part, ports = ['eyeL', 'eyeR', 'repulsorL', 'repulsorR', 'cascadeEmitter']) {
    const attachments = {};
    if (part === 'core') {
      for (const [slot, side] of [['armL', -1], ['armR', 1]]) {
        attachments[slot] = attachSample(mesh, mesh.pa[`j${slot.slice(-1)}`], piece => piece.g === 'arms' && piece.side === side);
      }
      for (const slot of ['shL', 'shR', 'chest']) {
        const seat = mesh.pa[`bearing_${slot}`] ?? mesh.pa[`socket_${slot}`];
        attachments[slot] = attachSample(mesh, seat, piece => piece.hostSlot === slot);
      }
    } else if (part === 'back') {
      const seat = mesh.pa.haloCenter ?? mesh.pa.socket_back;
      const onCarrier = mesh.pa.haloCenter ? piece => piece.backPiece === 'haloOuter' : piece => piece.hostSlot === 'back';
      attachments.back = attachSample(mesh, seat, onCarrier);
    }
    for (const port of ports) {
      const anchor = mesh.anchors[port];
      if (!anchor) continue;
      const owner = mesh.prims.find(piece => piece.anchors?.includes(anchor));
      if (owner?.g === part) attachments[port] = anchor;
      else if (!owner && part === 'head' && port.startsWith('eye')) {
        // The beam origin is an unbound point on the source visor glass.
        attachments[port] = attachSample(mesh, anchor.p, piece => piece.g === part &&
          mesh.F.slice(piece.f0, piece.f1).some(face => face.tone === 'r' && face.signalColor));
      }
    }
    return Object.entries(attachments).filter(([, anchor]) => anchor);
  }

  function renderOverdrive(robotID, direction, selection = null) {
    const output = { images: {}, ChassisFrames: {}, ChassisDepths: {}, OverdrivePartOffsets: {} };
    const robot = ROBOTS.find(candidate => candidate.id === robotID);
    const starting = startPartsFor(robot);
    const donor = robotID === 'iskra' || robotID === 'osa';
    const yaw = -direction * Math.PI / 4;
    const expansion = odOpen(0);
    for (const part of selection?.torsoLayersOnly ? ['core'] : ['core', 'head', 'back']) {
      for (const { rank, branch } of donor ? partsList(part, selection) : [starting[part]]) {
        const parts = selectedPart(starting, part, rank, branch);
        const look = makeLook(robot, parts, 0, 1);
        const scale = robotK(look, 'front');
        const pose = mounts => robotPose(look, 0.19, { static: true, aim: yaw, hd: yaw, mounts });
        const mesh = buildRobot(look, pose([]));
        const host = `${donor ? 'chassis' : 'roster'}-part-${robotID}-${part}-${rank}${branch || ''}-${direction}`;
        const layers = [[host, piece => piece.g === part]];
        const coveredSlots = part === 'core' ? ['shL', 'shR'] : part === 'back' ? ['back'] : [];
        for (const slot of coveredSlots) {
          const prefix = slot === 'back' ? 'chassis-rear-clear-' : `chassis-rocket-clear-${slot}-`;
          layers.push([prefix + host, (piece, primitive) => piece.g === part && primitive?.hostSlot !== slot]);
        }
        const centers = layers.map(([, select]) => partCenter(mesh, select));
        const attachments = overdriveOffsets(mesh, part).map(([tag, anchor]) => ({ tag, anchor, before: anchor.p }));
        explodeAnim(expansion)(mesh);
        for (const { tag, anchor, before } of attachments) {
          output.OverdrivePartOffsets[`${host}#${tag}`] = projectDelta(anchor.p, before, scale);
        }
        for (const [index, [name, select]] of layers.entries()) {
          capture(output, armorName(name + '-overdrive', selection), mesh, look.pal, scale, select);
          output.OverdrivePartOffsets[`${name}#center`] = projectDelta(partCenter(mesh, select), centers[index], scale);
        }
        for (const slot of selection?.torsoLayersOnly ? [] : coveredSlots.filter(slot => slot !== 'back')) {
          // A loaded saddle can sit farther out than the empty fork. Follow
          // that saddle's bearing so its overlay and the launcher move together.
          const mounted = buildRobot(look, pose([{ id: 'missiles', slot, lvl: 4, st: {}, anim: {} }]));
          const bearing = mounted.pa[`bearing_${slot}`];
          const anchor = attachSample(mounted, bearing, piece => piece.hostSlot === slot);
          explodeAnim(expansion)(mounted);
          output.OverdrivePartOffsets[`chassis-rocket-clear-${slot}-${host}#${slot}`] = projectDelta(anchor.p, bearing, scale);
        }
      }
    }
    return { images: output.images, OverdrivePartFrames: output.ChassisFrames, OverdrivePartOffsets: output.OverdrivePartOffsets };
  }

  function renderHeadFacing(robotID, direction) {
    const neutral = { images: {}, ChassisFrames: {}, ChassisDepths: {} };
    const powered = { images: neutral.images, ChassisFrames: {}, ChassisDepths: {} };
    const emitters = {}, offsets = {};
    const select = piece => piece.g === 'head';
    const ports = ['eyeL', 'eyeR', 'hackEmitter', 'cascadeEmitter'];
    const robot = ROBOTS.find(candidate => candidate.id === robotID);
    const starting = startPartsFor(robot);
    const donor = robotID === 'iskra' || robotID === 'osa';
    const yaw = -(direction + 0.5) * Math.PI / 4;
    for (const { rank, branch } of donor ? partsList('head') : [starting.head]) {
      const parts = selectedPart(starting, 'head', rank, branch);
      const name = `${donor ? 'chassis' : 'roster'}-part-${robotID}-head-${rank}${branch || ''}-${direction}-half`;
      const look = makeLook(robot, parts, 0, 0);
      const scale = robotK(look, 'front');
      const pose = robotPose(look, 0.19, { static: true, aim: yaw, hd: yaw, mounts: [] });
      const model = buildRobot(look, pose);
      capture(neutral, name, model, look.pal, scale, select);
      for (const port of ports) {
        const anchor = model.anchors[port];
        if (anchor) emitters[`${name}#${port}`] = project(anchor.p, scale);
      }

      const overdrive = makeLook(robot, parts, 0, 1);
      const charged = buildRobot(overdrive, pose);
      const attachments = overdriveOffsets(charged, 'head', ports);
      const center = partCenter(charged, select);
      explodeAnim(odOpen(0))(charged);
      capture(powered, name + '-overdrive', charged, overdrive.pal, scale, select);
      offsets[`${name}#center`] = projectDelta(partCenter(charged, select), center, scale);
      for (const [port, anchor] of attachments) {
        offsets[`${name}#${port}`] = projectDelta(anchor.p, model.anchors[port].p, scale);
      }
    }
    return { images: neutral.images, HeadFacingFrames: neutral.ChassisFrames, HeadFacingDepths: neutral.ChassisDepths,
      HeadFacingEmitters: emitters, HeadFacingOverdriveFrames: powered.ChassisFrames, HeadFacingOverdriveOffsets: offsets };
  }

  function renderHeadRig(robotID, direction, branch, half) {
    const output = { images: {}, ChassisFrames: {}, ChassisDepths: {}, ports: {}, offsets: {} };
    const robot = ROBOTS.find(candidate => candidate.id === robotID);
    const initial = startPartsFor(robot);
    const donor = robotID === 'iskra' || robotID === 'osa';
    const ranks = branch ? [3, 4, 5] : [0, 1, 2];
    const yaw = -(direction + (half ? 0.5 : 0)) * Math.PI / 4;
    const samples = branch === 'B'
      ? [null, ...Array.from({ length: 12 }, (_, index) => index * TAU / (1.45 * 12))]
      : branch ? [null, 0.085, branch === 'C' ? 0.175 : 0.27] : [null];
    const variants = branch === 'E' ? [null, ...MODULE_VARIANTS.hacker.variants] : [null];
    const portNames = ['eyeL', 'eyeR', 'hackEmitter', 'cascadeEmitter'];
    for (const rank of ranks) for (const variant of variants) {
      if (variant && rank < MODULE_VARIANTS.hacker.minRank) continue;
      const parts = selectedPart(initial, 'head', rank, branch);
      if (variant) parts.head.variant = variant.id;
      const stem = `${donor ? 'chassis' : 'roster'}-part-${robotID}-head-${rank}${branch || ''}-${direction}${half ? '-half' : ''}`;
      const draw = (elapsed, index, { powered = false, radarPulse = false } = {}) => {
        const time = branch === 'B' && elapsed !== null ? elapsed : 2;
        const active = elapsed !== null && branch !== 'B';
        const look = makeLook(robot, parts, 0, powered ? 1 : 0);
        if (active) {
          for (const event of ['visorFiredAt', 'hackFiredAt', 'cascadeFiredAt', 'tacticalFiredAt']) {
            look[event] = time - elapsed;
          }
        }
        if (radarPulse) look.radarFiredAt = time - elapsed;
        const pose = robotPose(look, time, { static: elapsed === null, aim: yaw, hd: yaw,
          hurt: branch === 'D' && active ? 1 - elapsed * 2 : 0, mounts: [] });
        // The native torso carries the head on a separate node. Animate the
        // helmet mechanism without baking an additional whole-body motion.
        pose.breath = 0;
        const mesh = buildRobot(look, pose);
        const key = stem + (powered ? '-overdrive' : '') + (variant ? '~' + variant.rarity : '') + (index ? '~' + index : '');
        const scale = robotK(look, 'front');
        const select = piece => piece.g === 'head';
        if (powered) {
          const center = partCenter(mesh, select);
          explodeAnim(0.11)(mesh);
          output.offsets[key] = projectDelta(partCenter(mesh, select), center, scale);
        }
        capture(output, key, mesh, look.pal, scale, select);
        const ports = {};
        for (const port of portNames) {
          if (mesh.anchors[port]) ports[port] = project(mesh.anchors[port].p, scale);
        }
        if (Object.keys(ports).length) output.ports[key] = ports;
      };
      samples.forEach((time, index) => draw(time, index));
      draw(null, 0, { powered: true });
      if (branch === 'B' && rank >= 4) {
        [0.06, 0.23].forEach((age, index) => {
          const sample = 'pulse' + index;
          draw(age, sample, { radarPulse: true });
          draw(age, sample, { radarPulse: true, powered: true });
        });
      }
    }
    return output;
  }

  function renderGoliathNeck(robotID, direction) {
    const output = { images: {}, ChassisFrames: {}, ChassisDepths: {} };
    const robot = ROBOTS.find(candidate => candidate.id === robotID);
    const look = makeLook(robot, startPartsFor(robot), 0, 0);
    const scale = robotK(look, 'front');
    for (const [offset, facing] of [[0, ''], [0.5, '-half']]) {
      const yaw = -(direction + offset) * Math.PI / 4;
      const pose = robotPose(look, 0.19, { static: true, aim: yaw, hd: yaw, mounts: [] });
      for (let rise = 1; rise <= 6; rise++) {
        // Keep the source cylinder rooted at z=32.6. Its upper end
        // overlaps the baked collar that rises with the helmet.
        const neckLift = rise * 0.6 + 0.4;
        const rig = { ...ROBOT_RIG, head(model, appearance, layout, sourcePose) {
          WORKSHOP_NATIVE.head(model, appearance, layout, { ...sourcePose, neckLift });
        } };
        const mesh = buildRobot(look, pose, rig);
        const shaft = mesh.prims.find(piece => piece.g === 'head');
        const name = `chassis-neck-${robotID}-${direction}${facing}-rise-${rise}`;
        capture(output, name, mesh, look.pal, scale, (piece, primitive) => primitive === shaft);
      }
    }
    return { images: output.images, GoliathNeckFrames: output.ChassisFrames };
  }

  function renderEditions(robotID, direction, parts = null, selection = null) {
    const methods = [
      () => renderDirection(robotID, direction, false, selection),
      () => renderArmRecoil(robotID, direction, selection),
      () => renderRearFittings(robotID, direction, selection),
      () => renderOverdrive(robotID, direction, selection),
    ];
    if (selection?.core) methods.push(() => renderRocketShoulders(robotID, direction, { ...selection, torsoLayersOnly: true }));
    if (!selection) methods.push(
      () => renderRocketShoulders(robotID, direction),
      () => renderHeadFacing(robotID, direction),
    );
    try {
      return ['standard', 'rare', 'epic', 'legendary'].map(rarity => {
        editionSweep = { rarity, parts };
        const images = {}, frames = {};
        for (const method of methods) {
          const output = method();
          Object.assign(images, output.images);
          for (const [key, values] of Object.entries(output)) {
            if (key === 'frames' || key.endsWith('Frames')) Object.assign(frames, values);
          }
        }
        return { rarity, images, frames };
      });
    } finally {
      editionSweep = null;
    }
  }

  function renderPrototypeTorsoFittings(robotID, direction, armorRobot = null) {
    const selection = { core: true, torsoLayersOnly: true, armorRobot };
    return { ...renderRocketShoulders(robotID, direction, selection).images,
      ...renderOverdrive(robotID, direction, selection).images };
  }

  function renderCoreRig(core, direction) {
    const output = { images: {}, ChassisFrames: {}, ChassisDepths: {} };
    const { finish } = core;
    const yaw = -direction * Math.PI / 4;
    for (const robot of ROBOTS) {
      const starting = startPartsFor(robot);
      const donor = robot.id === 'iskra' || robot.id === 'osa';
      // Other prototypes use the Iskra donor unless the component is stock.
      if (!donor && (core.branch || core.rank !== starting.core.rank)) continue;
      const host = `${donor ? 'chassis' : 'roster'}-part-${robot.id}-core-${core.rank}${core.branch || ''}-${direction}`;
      for (const power of [0, 1]) {
        const look = makeLook(robot, { ...starting, core }, 0, power);
        function build(mounts) {
          const mesh = buildRobot(look, robotPose(look, 0.19, { static: true, aim: yaw, hd: yaw, mounts }));
          if (!mesh.fittedShell || mesh.fittedRank !== core.rank || mesh.fittedFinish !== finish) {
            throw new Error(`Missing fitted shell for ${finish} on ${host}`);
          }
          for (const slot of ['shL', 'shR']) {
            if (!mesh.F.some(face => mesh.prims[face.pi]?.hostSlot === slot && face.armorPanel &&
                face.modulePaint === CHASSIS_FINISH_PAINTS[finish])) {
              throw new Error(`Missing shoulder paint for ${finish} on ${host} (${slot})`);
            }
          }
          return mesh;
        }
        const mesh = build([]);
        if (core.branch === 'E' && (!mesh.pa.stabilizerPadL || !mesh.pa.stabilizerPadR)) {
          throw new Error(`Missing integrated stabilizer pads for ${host}`);
        }
        const scale = robotK(look, 'front');
        if (power) explodeAnim(odOpen(0))(mesh);
        for (const slot of [null, 'shL', 'shR']) {
          const base = slot ? `chassis-rocket-clear-${slot}-${host}` : host;
          const name = `${base}${power ? '-overdrive' : ''}#finish-${finish}`;
          capture(output, name, mesh, look.pal, scale,
            (piece, primitive) => piece.g === 'core' && (!slot || primitive?.hostSlot !== slot));
          // A loaded saddle sits farther out than an empty one. Its overdrive
          // movement comes from the launcher's existing bearing offset.
          if (slot && !power) {
            const loaded = build([{ id: 'missiles', slot, lvl: 4, st: {}, anim: {} }]);
            capture(output, `${base}-saddle#finish-${finish}`, loaded, look.pal, scale,
              (piece, primitive) => primitive?.hostSlot === slot && !piece.slot);
          }
        }
      }
    }
    return output;
  }

  function spiderGeometry() {
    const color = (hex, alpha = 1) => [...hexToRgb(hex), alpha];
    function point(values) {
      if (values.length !== 3 || !values.every(Number.isFinite)) throw new Error('Invalid spider mesh coordinate');
      return values.map(round);
    }
    const hip = 5;
    const robot = ROBOTS.find(candidate => candidate.id === 'iskra');
    const variants = [[null, 'standard'], ...MODULE_VARIANTS.spider.variants.map(variant => [variant.id, variant.rarity])];
    function original(rank, variant) {
      const mesh = new Mesh(), matrices = [];
      const begin = mesh.beginPrim.bind(mesh);
      mesh.beginPrim = (...args) => {
        matrices.push(mesh.M.slice());
        return begin(...args);
      };
      mesh.workshop = true;
      mesh.g = 'legs';
      mesh.lift = 0;
      const parts = { ...startPartsFor(robot), legs: { rank, branch: 'C', variant } };
      const look = makeLook(robot, parts, 0, 0);
      workshopSpider(mesh, look, { tw: hip / 0.46, repulsorFlight: false }, robotPose(look, 0, { static: true }), rank);
      function piece(i, stretchZ = false) {
        const primitive = mesh.prims[i], matrix = matrices[i];
        const local = ([x, y, z]) => {
          const dx = x - matrix[3], dy = y - matrix[7], dz = z - matrix[11];
          return [matrix[0] * dx + matrix[4] * dy + matrix[8] * dz,
            matrix[1] * dx + matrix[5] * dy + matrix[9] * dz,
            matrix[2] * dx + matrix[6] * dy + matrix[10] * dz];
        };
        const vertices = mesh.V.slice(primitive.v0, primitive.v1).map(local);
        const height = stretchZ ? Math.max(...vertices.map(vertex => vertex[2])) : 1;
        return {
          vertices: vertices.map(([x, y, z]) => point([x, y, z / height])),
          roundSides: primitive.roundSides,
          faces: mesh.F.slice(primitive.f0, primitive.f1).map((face, index) => ({
            corners: face.v.map(corner => corner - primitive.v0), tone: face.tone,
            edges: primitive.edgeLayout[index],
            coat: face.rarityPlate ? { color: color(face.rarityPlate.accent), strength: face.rarityPlate.strength } : undefined,
            details: face.dec?.map(decal => decal.k === 'inlay'
              ? { points: decal.pts.map(p => point(local(p))), color: color(decal.col) }
              : { points: [decal.a, decal.b].map(p => point(local(p))), color: color(decal.col, decal.al), width: decal.w }),
          })),
        };
      }
      return piece;
    }
    const six = original(3), stinger = original(4)(6);
    const shells = Object.fromEntries([3, 5].map(rank => [rank, Object.fromEntries(variants.map(([id, rarity]) =>
      [rarity, original(rank, id)(1)]))]));
    const palettes = Object.fromEntries(ROBOTS.map(({ id }) => {
      const palette = ISKRA_STEEL;
      const ramps = Object.fromEntries(['d', 'm', 'l'].map(tone => [tone,
        palette.FS[tone].map(value => value.slice(5, -1).split(',').map(Number))]));
      return [id, { ramps, edge: color(palette.ln), recessedEdge: color(palette.ls, 0.57),
        fold: color(palette.ln, 0.32), recessedFold: color(palette.ls, 0.23) }];
    }));
    return { hip, pitch, light: point(LIGHT), rows: { six: SPIDER_SIX_ROWS, eight: SPIDER_EIGHT_ROWS }, palettes, shells,
      spindle: six(0), mounting: six(2, true), thigh: six(3, true), knee: six(4), shin: six(5, true), toe: six(6, true), stinger };
  }

  function renderAbilityArchives() {
    const output = { images: {}, ChassisFrames: {}, ChassisDepths: {} };
    const robot = ROBOTS.find(candidate => candidate.id === 'iskra');
    const starting = startPartsFor(robot);
    const missing = { core: ['D'], arms: ['D', 'F'], head: ['D', 'F'], back: ['A', 'B', 'F', 'I'] };
    for (const [part, branches] of Object.entries(missing)) {
      const direction = part === 'back' ? 3 : 7;
      const yaw = -direction * Math.PI / 4;
      for (const branch of branches) {
        if (!PARTS[part].branches[branch] || isActivePartBranch(part, branch)) throw new Error(`Not an archived module: ${part} ${branch}`);
        const parts = selectedPart(starting, part, 3, branch);
        const look = makeLook(robot, parts, 0, 0);
        const mesh = buildRobot(look, robotPose(look, 0.19, { static: true, aim: yaw, hd: yaw, mvDir: yaw, mounts: [] }));
        capture(output, `ability-archive-${part}-${branch}`, mesh, look.pal, robotK(look, 'front'), piece => piece.g === part);
      }
    }
    return output.images;
  }

  return { renderDirection, formPoints, renderArmRecoil, renderRearFittings, renderRightRailFittings, renderRocketShoulders,
    renderOverdrive, renderHeadFacing, renderGoliathNeck, renderEditions, spiderGeometry, renderAbilityArchives,
    renderPrototypeTorsoFittings, renderHeadRig, renderCoreRig };
}

function writeJSON(filename, value, compactEntries = false) {
  const body = compactEntries ? `{\n${Object.keys(value).sort().map(key =>
    `  ${JSON.stringify(key)}: ${JSON.stringify(value[key])}`).join(',\n')}\n}` : JSON.stringify(value, null, 2);
  fs.writeFileSync(filename, `${body}\n`);
}

async function writeImages(images) {
  const items = Object.entries(images);
  for (let start = 0; start < items.length; start += 12) {
    await Promise.all(items.slice(start, start + 12).map(async ([name, data]) => {
      const directory = path.join(assets, `${name}.imageset`), filename = `${name}.png`;
      fs.mkdirSync(directory, { recursive: true });
      const png = Buffer.from(data, 'base64');
      const encoded = await sharp(png).png({ compressionLevel: 9, adaptiveFiltering: true }).toBuffer();
      fs.writeFileSync(path.join(directory, filename), encoded.length <= png.length ? encoded : png);
      writeJSON(path.join(directory, 'Contents.json'), { images: [{ filename, idiom: 'universal' }], info });
    }));
  }
  return items.length;
}

async function writeRig(tab, core) {
  const registry = {};
  const limit = 1536, padding = 2;
  const groups = [];
  if (core) {
    const stages = await tab.evaluate(() => workshopShellStages());
    if (!stages.length) throw new Error('Empty shell matrix');
    for (const finish of new Set(stages.map(stage => stage.finish))) {
      const samples = stages.filter(stage => stage.finish === finish)
        .flatMap(stage => Array.from({ length: 8 }, (_, index) => [stage, index]));
      groups.push({ prefix: `core-rig-${finish}`, samples });
    }
  } else {
    for (const robot of [...nativeRobots, 'razryad', 'goliath', 'pepel', 'omega']) {
      const branches = nativeRobots.includes(robot) ? [null, 'A', 'B', 'C', 'D', 'E', 'F'] : [null, 'A', 'B', 'C', 'E'];
      for (const branch of branches) {
        const samples = [];
        for (let direction = 0; direction < 8; direction++) for (const half of [false, true]) {
          samples.push([robot, direction, branch, half]);
        }
        groups.push({ prefix: `head-rig-${robot}-${(branch || 'stock').toLowerCase()}`, samples });
      }
    }
  }
  for (const { prefix, samples } of groups) {
    let page = 0, x = 0, y = 0, row = 0, right = 0, bottom = 0;
    let inputs = [];
    const sheetName = () => `${prefix}-${page}`;
    async function flush() {
      if (!inputs.length) return;
      const name = sheetName(), filename = name + '.png';
      const directory = path.join(assets, name + '.imageset');
      fs.mkdirSync(directory, { recursive: true });
      await sharp({ create: { width: right, height: bottom, channels: 4, background: '#00000000' } })
        .composite(inputs).png({ compressionLevel: 9, adaptiveFiltering: true })
        .toFile(path.join(directory, filename));
      writeJSON(path.join(directory, 'Contents.json'), { images: [{ filename, idiom: 'universal' }], info });
      page++; x = 0; y = 0; row = 0; right = 0; bottom = 0; inputs = [];
    }
    for (const args of samples) {
      const frames = await tab.evaluate(([method, args]) => window.chassis[method](...args),
        [core ? 'renderCoreRig' : 'renderHeadRig', args]);
      for (const [key, base64] of Object.entries(frames.images)) {
        const input = Buffer.from(base64, 'base64');
        if (core && registry[key]) throw new Error(`Duplicate core pose ${key}`);
        const { width, height } = await sharp(input).metadata();
        if (width > limit || height > limit) throw new Error(`Oversized rig crop ${key}`);
        if (x + width > limit) { x = 0; y += row + padding; row = 0; }
        if (y + height > limit) await flush();
        inputs.push({ input, left: x, top: y });
        registry[key] = { sheet: sheetName(), rect: [x, y, width, height],
          frame: frames.ChassisFrames[key], depth: frames.ChassisDepths[key][0],
          ports: frames.ports?.[key], offset: frames.offsets?.[key] };
        right = Math.max(right, x + width);
        bottom = Math.max(bottom, y + height);
        x += width + padding;
        row = Math.max(row, height);
      }
    }
    await flush();
    console.log(`Rendered ${prefix} in ${page} pages`);
  }
  const name = core ? 'CoreRigFrames' : 'HeadRigFrames', filename = name + '.json';
  const directory = path.join(assets, name + '.dataset');
  fs.mkdirSync(directory, { recursive: true });
  writeJSON(path.join(directory, filename), registry, true);
  writeJSON(path.join(directory, 'Contents.json'), { data: [{ filename, idiom: 'universal' }], info });
  console.log(`Exported ${Object.keys(registry).length} ${core ? 'torso' : 'head'} poses`);
}

async function run() {
  const html = fs.readFileSync(path.join(web, 'index.html'), 'utf8');
  const scripts = [...html.matchAll(/<script src="([^\"]+\.js)"><\/script>/g)]
    .map(match => match[1]).filter(script => script !== 'js/main.js');
  if (!scripts.length) throw new Error('Missing source renderer scripts');
  const notes = {};
  const editionsOnly = process.argv.includes('--chassis-editions');
  const editionPacker = editionsOnly ? require('./chassis-edition-patches.cjs').packEditionViews : null;
  const spiderLeapOnly = process.argv.includes('--spider-leap');
  const rocketShouldersOnly = process.argv.includes('--rocket-shoulders');
  const overdriveOnly = process.argv.includes('--overdrive-components');
  const headFacingOnly = process.argv.includes('--head-facing');
  const goliathNeckOnly = process.argv.includes('--goliath-neck');
  const moduleFittingsOnly = process.argv.includes('--module-fittings');
  const coreComponentsOnly = process.argv.includes('--core-components');
  const torsoFittings = process.argv.find(arg => arg.startsWith('--prototype-torso-fittings='))?.split('=')[1];
  const selection = process.argv.includes('--wrist-fittings') ? { arms: true, wristFittings: true }
    : moduleFittingsOnly ? { arms: ['A', 'C'], legs: ['E'], back: ['C'] }
    : coreComponentsOnly ? { core: true } : null;
  const usesRoster = rocketShouldersOnly || overdriveOnly || headFacingOnly;
  const robots = goliathNeckOnly ? ['goliath'] : usesRoster ? [...nativeRobots, 'razryad', 'goliath', 'pepel', 'omega'] : nativeRobots;
  const render = goliathNeckOnly ? 'renderGoliathNeck' : headFacingOnly ? 'renderHeadFacing'
    : overdriveOnly ? 'renderOverdrive' : rocketShouldersOnly ? 'renderRocketShoulders' : 'renderDirection';
  let count = 0;
  const browser = await chromium.launch({ executablePath: process.env.ISKRA_CHROMIUM,
    args: ['--disable-background-networking'] });
  try {
    const tab = await browser.newPage();
    const errors = [];
    tab.on('pageerror', error => errors.push(error.message));
    await tab.route('**/*', route => route.abort());
    for (const script of scripts) await tab.addScriptTag({ path: path.join(web, script) });
    if (errors.length) throw new Error(errors.join('\n'));
    await tab.evaluate(exporter => { window.chassis = (0, eval)(`(${exporter})`)(); }, chassisExporter.toString());
    if (process.argv.includes('--head-rig') || process.argv.includes('--core-rig')) {
      await writeRig(tab, process.argv.includes('--core-rig'));
      return;
    }
    if (process.argv.includes('--ability-archives')) {
      const images = await tab.evaluate(() => window.chassis.renderAbilityArchives());
      console.log(`Exported ${await writeImages(images)} archived ability thumbnails`);
      return;
    }
    if (torsoFittings) {
      const roster = ['razryad', 'goliath', 'pepel', 'omega'];
      if (torsoFittings !== 'stock' && torsoFittings !== 'paint') throw new Error('Expected stock or paint torso fittings');
      for (const id of torsoFittings === 'stock' ? [...nativeRobots, ...roster] : roster) {
        for (let direction = 0; direction < 8; direction++) {
          const images = await tab.evaluate(([id, heading, recolor]) => window.chassis
            .renderPrototypeTorsoFittings(recolor ? 'iskra' : id, heading, recolor ? id : null),
          [id, direction, torsoFittings === 'paint']);
          count += await writeImages(images);
        }
      }
      console.log(`Exported ${count} fitted and overdrive torso paint textures`);
      return;
    }
    if (process.argv.includes('--prototype-armors')) {
      // These prototypes share the Iskra donor after a torso upgrade. The
      // alternate texture changes paint only, so the existing rig metadata fits.
      const prototypePatches = {};
      for (const id of ['razryad', 'goliath', 'pepel', 'omega']) {
        for (let direction = 0; direction < 8; direction++) {
          if (editionPacker) {
            const views = await tab.evaluate(([armorRobot, heading]) => window.chassis
              .renderEditions('iskra', heading, ['core'], { core: true, armorRobot })
              .map(view => ({ ...view, images: Object.fromEntries(Object.entries(view.images)
                .filter(([name]) => name.endsWith(`-armor-${armorRobot}`))) })), [id, direction]);
            const { registry, diagnostics } = await editionPacker(views, assets, assets, `armor-${id}-${direction}`);
            Object.assign(prototypePatches, registry);
            count += diagnostics.atlasCount;
          } else {
            const images = await tab.evaluate(([armorRobot, heading]) =>
              window.chassis.renderDirection('iskra', heading, false, { core: true, armorRobot }).images, [id, direction]);
            count += await writeImages(images);
          }
        }
      }
      if (editionPacker) {
        const dataset = path.join(assets, 'ChassisEditionPatches.dataset');
        const output = path.join(dataset, 'ChassisEditionPatches.json');
        const existing = fs.existsSync(output) ? JSON.parse(fs.readFileSync(output)) : {};
        fs.mkdirSync(dataset, { recursive: true });
        writeJSON(path.join(dataset, 'Contents.json'), { data: [{ filename: path.basename(output), idiom: 'universal' }], info });
        writeJSON(output, { ...existing, ...prototypePatches }, true);
      }
      console.log(`Exported ${count} prototype torso paint ${editionPacker ? 'edition atlases' : 'textures'}`);
      return;
    }
    if (process.argv.includes('--spider-geometry')) {
      const name = 'SpiderChassisModel';
      const directory = path.join(assets, `${name}.dataset`), filename = `${name}.json`;
      fs.mkdirSync(directory, { recursive: true });
      writeJSON(path.join(directory, 'Contents.json'), { data: [{ filename, idiom: 'universal' }], info });
      writeJSON(path.join(directory, filename), await tab.evaluate(() => window.chassis.spiderGeometry()), true);
      return;
    }
    const markerFile = path.join(assets, 'ChassisSockets.dataset/ChassisSockets.json');
    if (process.argv.includes('--form-markers') && fs.existsSync(markerFile)) {
      const points = JSON.parse(fs.readFileSync(markerFile));
      for (const robot of nativeRobots) for (let direction = 0; direction < 8; direction++) {
        Object.assign(points, await tab.evaluate(([id, heading]) => window.chassis.formPoints(id, heading), [robot, direction]));
      }
      writeJSON(markerFile, points, true);
      return;
    }
    async function record({ images, ...metadata }) {
      count += await writeImages(images);
      for (const [name, entries] of Object.entries(metadata)) Object.assign(notes[name] ||= {}, entries);
    }
    for (const robot of robots) {
      for (let direction = 0; direction < 8; direction++) {
        if (editionPacker) {
          const views = await tab.evaluate(([id, heading, parts]) => window.chassis.renderEditions(id, heading, null, parts),
            [robot, direction, selection]);
          const tag = `${coreComponentsOnly ? 'core-' : selection ? 'fitting-' : ''}${robot}-${direction}`;
          const { registry, diagnostics } = await editionPacker(views, selection ? assets : bundledAssets, assets, tag);
          Object.assign(notes.ChassisEditionPatches ||= {}, registry);
          count += diagnostics.atlasCount;
          console.log(`Packed ${diagnostics.patchCount} edition patches and ${diagnostics.noopCount} unpainted views for ${robot} heading ${direction}`);
          for (const kind of ['missing', 'mismatch', 'overflow', 'oversize']) {
            if (diagnostics[kind].length) {
              console.warn(`Skipped ${diagnostics[kind].length} ${kind} edition entries`, diagnostics[kind].slice(0, 3));
            }
          }
          continue;
        }
        const frames = await tab.evaluate(([method, id, heading, leapOnly, parts]) =>
          window.chassis[method](id, heading, leapOnly, parts), [render, robot, direction, spiderLeapOnly, selection]);
        await record(frames);
        if (moduleFittingsOnly) {
          const { images, frames, sockets } = await tab.evaluate(([id, heading, parts]) =>
            window.chassis.renderArmRecoil(id, heading, parts), [robot, direction, selection]);
          await record({ images, ArmFitFrames: frames, ArmFitSockets: sockets });
          await record(await tab.evaluate(([id, heading, parts]) => window.chassis.renderRearFittings(id, heading, parts),
            [robot, direction, selection]));
          await record(await tab.evaluate(([id, heading, parts]) => window.chassis.renderOverdrive(id, heading, parts),
            [robot, direction, selection]));
        }
      }
      console.log(`Rendered eight ${robot} chassis headings`);
    }
  } finally {
    await browser.close();
  }
  for (const [name, data] of Object.entries(notes)) {
    const directory = path.join(assets, `${name}.dataset`), filename = `${name}.json`;
    fs.mkdirSync(directory, { recursive: true });
    writeJSON(path.join(directory, 'Contents.json'), { data: [{ filename, idiom: 'universal' }], info });
    const output = path.join(directory, filename);
    const existing = (spiderLeapOnly || selection) && fs.existsSync(output) ? JSON.parse(fs.readFileSync(output)) : {};
    writeJSON(output, { ...existing, ...data }, true);
  }
  console.log(`Exported ${count} chassis textures`);
}

module.exports = { chassisExporter };

if (require.main === module) run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
