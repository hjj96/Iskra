#!/usr/bin/env node
'use strict';

// Read-only geometry checks against the same workshop scripts used to bake iOS.
// ISKRA_CHROMIUM=/path/to/chromium node ios/Tools/check-blueprint.cjs
const { withLiveHeroExportPage } = require('./export-live-hero-mesh.cjs');
const fs = require('node:fs');
const path = require('node:path');

function checkBlueprint() {
  const assets = [];
  const counts = { stages: 0, evolutions: 0, weaponVariants: 0, partVariants: 0,
    branches: 0, forms: 0, builds: 0, batteries: 0, frames: 0 };
  const ready = Object.fromEntries(WORKSHOP_READY_BUILDS.map(build => [build.id, build.state]));
  const subtract = (a, b) => a.map((v, i) => v - b[i]);
  const dot = (a, b) => a.reduce((sum, v, i) => sum + v * b[i], 0);
  const cross = ([x, y, z], [u, v, w]) => [y * w - z * v, z * u - x * w, x * v - y * u];
  const length = v => Math.hypot(...v);
  const distance = (a, b) => length(subtract(a, b));
  const vector = v => v?.length === 3 && v.every(Number.isFinite);
  const midpoint = (a, b) => a.map((v, i) => (v + b[i]) / 2);
  const epsilon = 1e-4;
  let context = 'catalog';
  function check(condition, message) {
    if (!condition) throw new Error(`${context}: ${message}`);
  }
  function near(actual, expected, description) {
    check(Math.abs(actual - expected) < epsilon, `${description} expected ${expected}, got ${actual}`);
  }

  // Ignore lighting and pigments. Stages must change the solid geometry;
  // rarity may also be expressed as an engraved pattern on the host plate.
  function uniqueShape(mesh, include, seen, key, withInlays = false) {
    const points = [];
    for (const p of mesh.prims.filter(include)) {
      for (let i = p.v0; i < p.v1; i++) points.push(mesh.V[i]);
      if (withInlays) for (let i = p.f0; i < p.f1; i++) {
        for (const d of mesh.F[i].dec || []) if (d.k === 'inlay') points.push(...d.pts);
      }
    }
    const shape = points.map(v => v.map(x => Math.round(x * 20)).join(',')).join(';');
    check(shape && !seen.has(shape), key + ' reuses another geometry');
    seen.add(shape);
  }

  // Verify geometry as well as sockets: a named marker at the origin must
  // not hide a module whose whole model is still offset to the side.
  function reachesSeat(mesh, slot, seat, axes) {
    return mesh.prims.some(p => {
      if (p.slot !== slot || p.airborne) return false;
      const local = mesh.V.slice(p.v0, p.v1).map(v => subtract(v, seat));
      return axes.every(axis => local.some(v => dot(v, axis) <= epsilon)
        && local.some(v => dot(v, axis) >= -epsilon));
    });
  }

  function checkArm(mesh, slot, item) {
    const side = slot.slice(-1), points = mesh.pa;
    const wrist = points['wr' + side], elbow = points['e' + side], seat = points['dock' + side];
    const along = subtract(wrist, elbow).map(v => v / 9);
    const across = subtract(points['wristAcross' + side], seat);
    const up = subtract(points['wristUp' + side], seat);
    const expected = !item ? 'empty' : item.id === 'saw' ? 'fork' : 'inline';
    check(workshopWristProfile(item?.id) === expected, slot + ' attachment profile');
    near(distance(elbow, points['j' + side]), 9, slot + ' upper arm');
    near(distance(points['socket_' + slot], seat), 0, slot + ' receiver');
    for (const axis of [along, across, up]) near(length(axis), 1, slot + ' unit axis');
    for (const [a, b] of [[along, across], [along, up], [across, up]]) {
      near(dot(a, b), 0, slot + ' perpendicular axes');
    }
    near(dot(cross(across, along), up), 1, slot + ' wrist handedness');
    const fromWrist = subtract(seat, wrist);
    near(length(fromWrist), item ? 1.85 : 0, slot + ' wrist offset');
    near(dot(fromWrist, along), item ? 1.85 : 0, slot + ' forward offset');
    const point = suffix => mesh.anchors[slot + suffix].p;
    if (!item) {
      near(distance(point(''), seat), 0, slot + ' empty hand');
      return;
    }
    check(reachesSeat(mesh, slot, seat, [along, across, up]), slot + ' detached model');
    const profile = workshopWeaponForSlot(slot, item);
    let center = point('');
    if (item.id === 'beltgun') {
      // Ports sit on a moving drum. Its centre, not an individual barrel,
      // lies on the wrist axis. Five barrels do not form diametrical pairs.
      const burst = profile.id === 'burstBelt';
      const radius = burst ? 1.65 : [0, 1.09, 1.26, 1.53, 1.76][item.stage];
      near(distance(point('Belt0'), center), 0, slot + ' primary rotary port');
      center = center.map((v, i) => v - up[i] * radius);
      if (item.stage >= 3 && !burst) {
        const second = subtract(point('Belt1'), seat);
        near(Math.hypot(dot(second, across), dot(second, up)), radius, slot + ' secondary radius');
        check(distance(point('Belt0'), point('Belt1')) > 1, slot + ' merged pair');
      }
    } else if (profile.id === 'barrage') {
      center = midpoint(point('Grenade0'), point('Grenade1'));
    } else if (profile.id === 'cryofork') {
      center = point('CryoForkAxis');
    } else if (profile.id === 'supernova') {
      // These ports turn as a group around the central wrist.
      center = center.map((v, i) => (v + point('Jet1')[i] + point('Jet2')[i]) / 3);
    } else if (profile.id === 'triad') {
      const wings = midpoint(point('VoltL'), point('VoltR'));
      near(distance(point('VoltL'), point('VoltR')), 5.04, slot + ' storm width');
      const peak = subtract(center, wings);
      near(dot(peak, up), .60, slot + ' storm crown');
      near(dot(peak, across), 0, slot + ' storm centred');
      near(dot(peak, along), 1.76, slot + ' storm offset');
      center = wings;
    }
    const local = subtract(center, seat);
    check(dot(local, along) > 0, slot + ' tip behind receiver');
    near(dot(local, across), 0, slot + ' lateral drift');
    // The rotating head and the split optic use raised central pivots.
    if (!['supernova', 'cryofork'].includes(profile.id)) near(dot(local, up), 0, slot + ' vertical drift');
  }

  function sample(input, label, options) {
    context = label + ' ' + options.action + ' @' + options.t;
    const { mesh } = workshopScene(input, options);
    counts.frames++;
    check(mesh.V.length && mesh.V.every(vector), 'non-finite or empty geometry');
    check(mesh.F.length && mesh.F.every(face => face.v.length >= 3 &&
      face.v.every(i => mesh.V[i] !== undefined)), 'invalid face');
    // At mid-assembly both sides of the joint may be moving independently.
    if (options.action === 'transform') return mesh;
    for (const [name, position] of Object.entries(mesh.pa)) check(vector(position), name);
    for (const [name, { p, d }] of Object.entries(mesh.anchors)) {
      check(vector(p) && vector(d) && length(d) > 0, 'bad emitter ' + name);
    }
    for (const slot of SLOTS) {
      const item = input.slots[slot];
      check(vector(mesh.pa['socket_' + slot]) && mesh.anchors[slot], 'missing ' + slot);
      if (item) check(mesh.prims.some(p => p.slot === slot && p.v1 > p.v0), 'empty module ' + slot);
      if (slot.startsWith('arm')) checkArm(mesh, slot, item);
      if (slot.startsWith('sh')) {
        near(distance(mesh.pa['bearing_' + slot], mesh.pa['socket_' + slot]),
          Math.hypot(3.05, 3.82), slot + ' disconnected axle');
      }
      if (item?.id === 'missiles') {
        const rack = workshopMissileRack(workshopWeaponForSlot(slot, item));
        rack.stations.forEach((_, i) => check(mesh.anchors[workshopMissilePort(slot, i)], 'missing rack position ' + i));
      }
    }
    near(distance(mesh.pa.chestSeat, mesh.pa.socket_chest), input.slots.chest ? 4.25 : .73, 'belt offset');
    return mesh;
  }

  function poses(build, label, focus) {
    const rest = sample(build, label, { action: 'idle', t: 0, static: true });
    sample(build, label, { action: 'walk', t: .62, yaw: .45 });
    sample(build, label, { action: 'fire', t: .06, yaw: 2.7 });
    sample(build, label, { action: 'fire', t: .51, yaw: -1.6 });
    sample(build, label, { action: 'transform', transformPart: focus, t: 1.1 });
    return rest;
  }

  function checkMotion(build, label, slot, rest) {
    const weapon = workshopWeaponForSlot(slot, build.slots[slot]);
    const stats = weaponLevelStats(weapon);
    const fired = t => sample(build, label, { action: 'fire', t });
    const reach = (mesh, port) => distance(mesh.pa['socket_' + slot], mesh.anchors[port].p);
    if (baseOf(weapon) === 'cannon') {
      const charge = fired(stats.windup * .8);
      near(reach(charge, slot), reach(rest, slot), 'tip moved before release');
      check(charge.F.some(f => f.slot === slot && f.dec?.some(d => d.k === 'glow' && d.al > 0)),
        'missing charge animation');
      check(reach(fired(stats.windup + .03), slot) < reach(rest, slot), 'missing recoil');
    } else {
      for (const index of [0, 1]) {
        const key = slot + 'Belt' + index;
        if (rest.anchors[key]) {
          check(reach(fired(stats.interval * (index + .1)), key) < reach(rest, key), 'stationary ' + key);
        }
      }
    }
  }

  // A valid mesh can still silently lose the attachment used by combat FX.
  function checkPartPorts(mesh, part, { branch, rank }) {
    const pair = base => [base + 'L', base + 'R'];
    const pairs = rank - 2;
    const ports = {
      legsF: rank === 3 ? ['interruptPadR'] : pair('interruptPad'),
      armsC: Array.from({ length: 2 * pairs }, (_, i) => 'mg' + i),
      armsE: rank === 3 ? ['shovePadR'] : pair('shovePad'),
      armsF: rank === 5 ? pair('grenadePort') : ['grenadePortL'],
      headC: pair('eye'), headE: ['hackEmitter'], headF: ['cascadeEmitter'],
      backA: pair('cell').flatMap(base => Array.from({ length: pairs }, (_, i) => base + i)),
      backC: pair('repulsor'), backF: ['radiatorVent'], backG: ['slowFieldEmitter'],
      backH: ['decoyOutlet'], backI: rank === 3 ? ['mineLayerDrop'] : pair('mineLayerDrop'),
      backJ: rank === 5 ? ['cryoFieldPort', 'cryoFieldAux'] : ['cryoFieldPort'],
    }[part + branch] || [];
    for (const name of ports) check(mesh.anchors[name], 'missing emitter ' + name);
  }

  for (const slot of SLOTS) for (const id of WORKSHOP_ALLOWED[slot]) {
    const variants = MODULE_VARIANTS[weaponVariantGroup(id)]?.variants || [];
    const stages = [
      ...[1, 2, 3].map(stage => ({ id, stage })),
      ...weaponEvolutionIds(id).map(evolution => ({ id, stage: 4, evolution })),
      ...variants.map(v => ({ id, stage: 3, variant: v.id })),
    ];
    const signatures = new Set(), editions = new Set();
    // Cover every legal edition at each tier, including both evolutions.
    // Unlike the pose checks, this list also exercises the native asset keys.
    for (const step of stages.filter(item => !item.variant)) {
      const options = [null, ...variants.filter(v => workshopWeaponVariant(id, step.stage, v.id)).map(v => v.id)];
      const offsets = slot !== 'back' ? [''] : id === 'rail' ? ['', '-left', '-centre'] : ['', '-left'];
      for (const variant of options) for (const offset of offsets) {
        const type = slot.startsWith('arm') ? 'tool' : 'mount';
        const name = [type, slot, id, step.evolution || step.stage, variant].filter(Boolean).join('-') + offset;
        assets.push({ name, slot, id, stage: step.stage, evolution: step.evolution });
      }
    }
    for (const item of stages) {
      const build = { ...ready.tank, slots: { [slot]: item } };
      const key = [slot, id, item.variant || item.evolution || item.stage].join('/');
      const equipped = workshopWeaponForSlot(slot, workshopNormalize(build).slots[slot]);
      check(equipped.id === (item.evolution || id) && equipped.variant === item.variant, 'lost choice ' + key);
      const mesh = poses(build, key, 'slot:' + slot);
      if (id === 'cannon' || id === 'beltgun') checkMotion(build, key, slot, mesh);
      if (variants.length && item.stage === 3) {
        uniqueShape(mesh, p => p.slot === slot || p.hostSlot === slot, editions, key, true);
      }
      if (item.variant) { counts.weaponVariants++; continue; }
      if (item.evolution) counts.evolutions++; else counts.stages++;
      uniqueShape(mesh, p => p.slot === slot, signatures, key);
    }
  }

  const forward = ['armL', 'armR', 'shL', 'shR'];
  const families = WORKSHOP_ALLOWED.armL.filter(id => forward.every(slot => WORKSHOP_ALLOWED[slot].includes(id)));
  check(families.length === 8, 'expected eight four-mount families');
  for (const id of families) {
    for (const tier of [1, 2, 3, ...weaponEvolutionIds(id)]) {
      const seed = typeof tier === 'number' ? { id, stage: tier } : { id, stage: 4, evolution: tier };
      const slots = Object.fromEntries(forward.map(slot => [slot, { ...seed }]));
      // Keep the intended copies even if web loadout normalisation is stricter.
      const mesh = poses({ ...ready.tank, slots }, 'battery/' + id + '/' + tier, 'slot:armL');
      const tips = forward.map(slot => mesh.anchors[slot].p);
      for (let i=0; i<tips.length; i++) for (let j=i+1; j<tips.length; j++)
        check(distance(tips[i], tips[j]) > 2, 'coincident endpoints ' + forward[i] + '/' + forward[j]);
      counts.batteries++;
    }
  }

  const full = { ...ready.tank.slots, ...ready.rocket.slots, ...ready.pulse.slots };
  check(SLOTS.every(slot => full[slot]), 'incomplete six-slot fixture');
  for (const robot of ROBOTS) poses({ base: robot.id, parts: {}, slots: {} }, robot.id + '/bare');
  for (const head of ['B', 'E']) {
    const parts = { ...ready.snake.parts, head: { rank: 5, branch: head }, arms: { rank: 5, branch: 'C' } };
    poses({ ...ready.snake, parts, slots: { ...full, back: { id: 'rail', stage: 3 } } }, 'central rail/' + head);
  }
  for (const [id, build] of Object.entries(ready)) {
    counts.builds++;
    poses({ ...build, slots: {} }, id + '/empty');
    poses({ ...build, slots: full }, id + '/six');
    for (let i = 0; i < 24; i++) sample(build, id, {
      action: ['idle', 'walk', 'fire'][i % 3], t: i / 12, yaw: i * Math.PI / 12,
    });
  }

  // Keep archived branches loadable without changing progression eligibility.
  const stock = { ...workshopDefault(), slots: full };
  for (const part of PART_ORDER) for (const branch of Object.keys(WORKSHOP_PARTS[part])) {
    const variants = MODULE_VARIANTS[partVariantGroup(part, branch)]?.variants || [];
    const signatures = new Set(), editions = new Set();
    counts.branches++;
    for (const value of [
      ...[3, 4, 5].map(rank => ({ rank, branch })),
      ...variants.map(v => ({ rank: 5, branch, variant: v.id })),
    ]) {
      const build = { ...stock, parts: { ...stock.parts, [part]: value } };
      const label = [part, branch, value.variant || value.rank].join('/');
      const normalized = workshopNormalize(build).parts[part];
      check(normalized.branch === branch && normalized.variant === value.variant, 'lost choice ' + label);
      poses(build, label, part);
      // Check the part itself with the sockets clear. Wrist modules replace
      // the entire hand, including the upgraded claws on the legacy branch.
      const mesh = sample({ ...build, slots: {} }, label + '/bare', { action: 'idle', t: 0, static: true });
      checkPartPorts(mesh, part, value);
      if (!value.variant) uniqueShape(mesh, p => p.g === part, signatures, label);
      if (variants.length && value.rank === 5) uniqueShape(mesh, p => p.g === part, editions, label, true);
      if (value.variant) counts.partVariants++;
    }
  }
  for (const family of Object.keys(activeFormFamilies())) for (const path of ['A', 'B']) {
    const parts = { ...stock.parts };
    for (const { part, branch } of workshopFamilyRequirements(family)) parts[part] = { rank: 5, branch };
    poses({ ...stock, parts, family, path }, family + '/' + path);
    counts.forms++;
  }
  context = 'coverage';
  for (const [key, count] of Object.entries({ stages: 165, evolutions: 106, weaponVariants: 84, batteries: 40,
    partVariants: 30, branches: 32, forms: 10, builds: 6 })) near(counts[key], count, key);
  return { counts, assets };
}

function checkAssets(items) {
  const dir = process.env.ISKRA_LIVE_MESH_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');
  for (const { name, slot, id, stage, evolution } of items) {
    const file = path.join(dir, 'LiveMixedHeroMesh-' + name + '.dataset', 'LiveMixedHeroMesh.json');
    const { model } = JSON.parse(fs.readFileSync(file, 'utf8'));
    const key = (slot.startsWith('arm') ? 'tool_' : 'slot_') + slot;
    const part = model.components[key];
    if (!part?.faces.length) throw new Error(name + ': no geometry for ' + key);
    const required = [slot];
    if (id === 'beltgun' && (stage === 3 || evolution === 'crossbelt')) required.push(slot + 'Belt0', slot + 'Belt1');
    if (id === 'trigon' && evolution === 'triad') required.push(slot + 'VoltL', slot + 'VoltR');
    if (model.visibilityGroups.some(g => g.kind === 'triangle')) throw new Error(name + ': retired triangle');
    if (id === 'beltgun') {
      const drum = model.visibilityGroups.find(g => g.slot === slot && g.kind === 'rotary');
      if (!drum?.vertices.length || !drum.faces.length) throw new Error(name + ': no rotating block');
      required.push(slot + 'Belt0', slot + 'DrumPivot', slot + 'DrumAxis');
    }
    const kind = { missiles: 'rocket', saw: 'saw' }[id];
    if (kind) {
      const count = id === 'missiles' ? (evolution === 'skyguard' ? 2 : [1, 2, 2, 3][stage - 1])
        : 1;
      for (let port = 0; port < count; port++) {
        if (!model.visibilityGroups.some(g => g.kind === kind && g.slot === slot && g.port === port && g.faces.length)) {
          throw new Error(name + ': missing detachable ' + kind + ' ' + port);
        }
        if (kind === 'rocket' && port) required.push(slot + 'Rocket' + (port + 1));
      }
    }
    for (const socket of required) {
      if (!part.sockets.includes(socket) || !model.idle.sockets[socket]?.every(Number.isFinite)) {
        throw new Error(name + ': missing native combat anchor ' + socket);
      }
    }
  }
  return items.length;
}

withLiveHeroExportPage(page => page.evaluate(checkBlueprint))
  .then(({ counts, assets }) => {
    if (process.argv.includes('--assets')) counts.installedModules = checkAssets(assets);
    console.log('Blueprint geometry passed', counts);
  })
  .catch(error => { console.error(error); process.exitCode = 1; });
