#!/usr/bin/env node
'use strict';

// Capture only the v34 weapon mechanisms. SpriteKit seats these transparent
// frames on the existing armory rig using exported sockets and muzzle points.
const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');
const sharp = require('sharp');

const web = path.resolve(__dirname, '../../iskra');
const assets = process.env.ISKRA_MECHANISM_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');
const info = { author: 'xcode', version: 1 };
const mechanisms = ['blaster', 'beltgun', 'cannon', 'rail', 'missiles', 'flamer', 'trigon'];

function mechanismExporter(robotID = 'iskra') {
  const pitch = VIEW_PITCH.front, sine = Math.sin(pitch), cosine = Math.cos(pitch);
  const texels = 3;
  const round = values => values.map(value => Math.round(value * 1e6) / 1e6);
  const robot = ROBOTS.find(candidate => candidate.id === robotID);
  const look = makeLook(robot, startPartsFor(robot), 0, 0);
  const scale = robotK(look, 'front');
  const project = ([x, y, z]) => [x * scale, (y * sine + z * cosine) * scale];
  const time = 0.6;

  function build(weapon, direction) {
    const yaw = -direction * Math.PI / 4;
    const mesh = buildRobot(look, robotPose(look, time, { static: true, aim: yaw, hd: yaw, mounts: [weapon] }));
    mesh.zc = 0;
    return mesh;
  }

  function capture(output, name, model, include) {
    let left = Infinity, right = -Infinity, top = Infinity, bottom = -Infinity;
    function add(point, pad = 0) {
      const [x, y] = project(point);
      left = Math.min(left, (x - pad) * texels); right = Math.max(right, (x + pad) * texels);
      top = Math.min(top, (-y - pad) * texels); bottom = Math.max(bottom, (-y + pad) * texels);
    }
    function includeDecal(decal) {
      const pad = (decal.k === 'glow' ? decal.r : decal.k === 'flame' ? decal.w * 2.2 : 0) * scale;
      for (const point of [decal.a, decal.b, decal.p, decal.q, ...(decal.pts || [])]) if (point) add(point, pad);
    }
    const selected = model.prims.filter(piece => include(piece, piece));
    for (const piece of selected) {
      for (let index = piece.v0; index < piece.v1; index++) add(model.V[index]);
      for (let index = piece.f0; index < piece.f1; index++) {
        for (const decal of model.F[index].dec || []) includeDecal(decal);
      }
    }
    for (const decal of model.O) if (include(decal, model.prims[decal.pi])) includeDecal(decal);
    if (!selected.length) throw new Error(`Missing geometry for ${name}`);
    left = Math.floor(left) - 7; right = Math.ceil(right) + 7;
    top = Math.floor(top) - 7; bottom = Math.ceil(bottom) + 7;
    const width = right - left, height = bottom - top;
    const canvas = makeCanvas(width, height), context = canvas.getContext('2d');
    context.setTransform(texels * scale, 0, 0, texels * scale, -left, -top);
    const hidden = [];
    for (const piece of [...model.F, ...model.O]) {
      if (!piece.hid && !include(piece, model.prims[piece.pi])) {
        piece.hid = true;
        hidden.push(piece);
      }
    }
    renderMesh(context, model, look.pal, 'front', { pitch, dpr: texels });
    for (const piece of hidden) piece.hid = false;
    const pixels = context.getImageData(0, 0, width, height).data;
    let painted = 0;
    for (let y = 0; y < height; y++) for (let x = 0; x < width; x++) {
      if (pixels[(y * width + x) * 4 + 3] < 60) continue;
      if (Math.min(x, y, width - x - 1, height - y - 1) < 2) throw new Error(`Clipped mechanism ${name}`);
      painted++;
    }
    if (painted < 10) throw new Error(`Empty mechanism ${name}`);
    output.images[name] = canvas.toDataURL('image/png').split(',')[1];
    output.MechanismFrames[name] = round([width / texels, height / texels, -left / width, bottom / height]);
    output.MechanismDepths[name] = round([selected.reduce((sum, { c }) => sum - c[1] * cosine + c[2] * sine, 0) / selected.length]);
  }

  function anchors(output, name, model, neutral, slot) {
    const seat = model.pa[`socket_${slot}`], rest = neutral.pa[`socket_${slot}`];
    output.MechanismSockets[`${name}#${slot}`] = round(project(seat));
    output.MechanismDeltas[name] = round(project(seat.map((value, index) => value - rest[index])));
    for (const [key, anchor] of Object.entries(model.anchors)) {
      if (!key.startsWith(slot)) continue;
      output.MechanismMuzzles[key === slot ? name : `${name}#${key}`] = round(project(anchor.p));
    }
    for (const [key, point] of Object.entries(model.pa)) {
      if (key.startsWith('trigonSeat' + slot) || key.startsWith('cannonCell' + slot) ||
          key === 'cannonBearing' + slot || key === 'bearing_' + slot) {
        output.MechanismMarks[`${name}#${key}`] = round(project(point));
      }
    }
    if (slot.startsWith('arm')) {
      const side = slot.slice(-1);
      const vector = model => {
        const offset = model.pa[`wr${side}`].map((value, axis) => value - model.pa[`j${side}`][axis]);
        const [x, y] = project(offset);
        return Math.atan2(y, x);
      };
      const delta = vector(model) - vector(neutral);
      const angle = Math.atan2(Math.sin(delta), Math.cos(delta));
      output.MechanismArmMotion[name] = round([...project(model.pa[`j${side}`]), angle]);
    }
  }

  function motionActions(id, weapon, stage) {
    switch (id) {
      case 'blaster': return [['recoil', { fire: 1 }]];
      case 'beltgun': return [['recoil', { fire: 1, beltShot0: 1, beltFeed: 0.4 }],
        ...(stage >= 3 && weapon.id !== 'burstBelt' ? [['recoil-1', { fire: 1, beltShot1: 1, beltFeed: 0.6 }]] : [])];
      case 'cannon': return [['recoil', { fire: 1, cannonRecoil: 1, cannonFlash: 0.8 }],
        ['charge', { cannonCharge: 0.86 }],
        ...(weapon.id === 'twinchamber' ? [['recoil-1', { fire: 1, cannonRecoil: 1, cannonFlash: 0.8, cannonCell: 1 }],
          ['charge-1', { cannonCharge: 0.86, cannonCell: 1 }]] : [])];
      case 'rail': return [['recoil', { fire: 1 }], ['charge', {}, { charge: (EVOS.longrail.base.windup || 1) * 0.16 }]];
      case 'flamer': return [['ignite', { fire: 1 }],
        ...(weapon.id === 'supernova' ? Array.from({ length: 8 }, (_, index) =>
          [`spin-${index}`, { fire: 1 }, { a: index * TAU / 8 }]) : [])];
      case 'trigon': return [['out-0', { out: 1, triangleIndex: 0 }],
        ...(weapon.id === 'triad' ? [['out-1', { out: 1, triangleIndex: 1 }]] : [])];
      case 'missiles': return workshopMissileRack(weapon).stations.flatMap((_, index) => [
        [`empty-${index}`, { rackShots: rocketShots(weapon, index, 0.105) }],
        [`rise-${index}`, { rackShots: rocketShots(weapon, index, 0.36) }],
      ]);
      default: return [];
    }
  }

  function rocketShots(weapon, index, age) {
    return workshopMissileRack(weapon).stations.map((_, tube) => tube === index ? { time: time - age, reload: 0.56 } : null);
  }

  function missileLayers(output, base, weapon, neutral, direction) {
    const tubes = workshopMissileRack(weapon).stations;
    function rack(age) {
      const anim = age === null ? {} : { rackShots: tubes.map(() => ({ time: time - age, reload: 0.56 })) };
      const original = workshopRocketRound;
      let index = 0;
      workshopRocketRound = function captureRocket(model, ...args) {
        const start = model.prims.length;
        original(model, ...args);
        for (const primitive of model.prims.slice(start)) primitive.mechanismTube = index;
        index++;
      };
      try { return build({ ...weapon, anim }, direction); }
      finally { workshopRocketRound = original; }
    }
    const slot = weapon.slot;
    const empty = rack(0);
    capture(output, `${base}-rack-base`, empty, piece => piece.slot === slot);
    anchors(output, `${base}-rack-base`, empty, neutral, slot);
    const loaded = rack(null), rising = rack(0.36);
    for (const [index] of tubes.entries()) {
      for (const [action, model] of [['pod', loaded], ['pod-rise', rising]]) {
        const name = `${base}-${action}-${index}`;
        capture(output, name, model, (piece, primitive) => piece.slot === slot && primitive?.mechanismTube === index);
        anchors(output, name, model, neutral, slot);
      }
    }
  }

  function renderFamily(id) {
    const output = { images: {}, MechanismFrames: {}, MechanismDepths: {}, MechanismSockets: {}, MechanismMuzzles: {},
      MechanismDeltas: {}, MechanismArmMotion: {}, MechanismMarks: {} };
    for (const slot of SLOT_PREF[id]) for (let stage = 1; stage <= 4; stage++) {
      for (const evolution of (stage === 4 ? weaponEvolutionIds(id) : [null])) {
        const weapon = { id: evolution || id, slot, lvl: [1, 4, 8, WEAPON_MAX_LEVEL][stage - 1], evo: stage === 4, st: {}, t: 0.3, anim: {} };
        const alternate = evolution && evolution !== WEAPONS[id].evo ? `-${evolution}` : '';
        for (let direction = 0; direction < 8; direction++) {
          const base = `mechanism-${id}-${slot}-${stage}${alternate}-${direction}`;
          const neutral = build(weapon, direction);
          anchors(output, `${base}-neutral`, neutral, neutral, slot);
          for (const [action, anim, state = {}] of motionActions(id, weapon, stage)) {
            const model = build({ ...weapon, anim, st: state }, direction);
            const name = `${base}-${action}`;
            capture(output, name, model, piece => piece.slot === slot);
            anchors(output, name, model, neutral, slot);
          }
          if (id === 'missiles') missileLayers(output, base, weapon, neutral, direction);
          if (weapon.id === 'triad') {
            // Both native flights can overlap. Keep the two source docks and
            // receiver while removing the inserted triangle geometry itself.
            const original = workshopTrigonFrame;
            workshopTrigonFrame = () => {};
            try {
              const model = build(weapon, direction), name = `${base}-out-both`;
              capture(output, name, model, piece => piece.slot === slot);
              anchors(output, name, model, neutral, slot);
            } finally { workshopTrigonFrame = original; }
          }
        }
      }
    }
    return output;
  }

  function renderEditions(id, direction) {
    const output = { images: {}, MechanismFrames: {}, MechanismDepths: {}, MechanismSockets: {}, MechanismMuzzles: {},
      MechanismDeltas: {}, MechanismArmMotion: {}, MechanismMarks: {} };
    const slots = ['blaster', 'beltgun'].includes(id) ? SLOT_PREF[id].filter(slot => slot.startsWith('arm')) : SLOT_PREF[id];
    for (const slot of slots) for (let stage = 2; stage <= 4; stage++) {
      for (const evolution of (stage === 4 ? weaponEvolutionIds(id) : [null])) {
        const alternate = evolution && evolution !== WEAPONS[id].evo ? `-${evolution}` : '';
        for (const variant of MODULE_VARIANTS[weaponVariantGroup(id)].variants) {
          const weapon = { id: evolution || id, slot, lvl: [1, 4, 8, WEAPON_MAX_LEVEL][stage - 1], evo: stage === 4,
            variant: variant.id, st: {}, t: 0.3, anim: {} };
          const neutral = build(weapon, direction);
          const actions = [['neutral', {}], ...motionActions(id, weapon, stage)];
          for (const [action, anim, state = {}] of actions) {
            const model = action === 'neutral' ? neutral : build({ ...weapon, anim, st: state }, direction);
            const name = `mechanism-edition-${robotID}-${variant.id}-${id}-${slot}-${stage}${alternate}-${direction}-${action}`;
            capture(output, name, model, piece => piece.slot === slot);
            anchors(output, name, model, neutral, slot);
          }
          if (evolution === 'triad') {
            const original = workshopTrigonFrame;
            workshopTrigonFrame = () => {};
            try {
              const model = build(weapon, direction);
              const name = `mechanism-edition-${robotID}-${variant.id}-${id}-${slot}-${stage}${alternate}-${direction}-out-both`;
              capture(output, name, model, piece => piece.slot === slot);
              anchors(output, name, model, neutral, slot);
            } finally { workshopTrigonFrame = original; }
          }
        }
      }
    }
    return { images: output.images, WeaponEditionFrames: output.MechanismFrames,
      WeaponEditionSockets: output.MechanismSockets, WeaponEditionMuzzles: output.MechanismMuzzles,
      WeaponEditionMarks: output.MechanismMarks };
  }

  function renderRocketSaddles(direction) {
    const output = { images: {}, MechanismFrames: {}, MechanismDepths: {}, MechanismSockets: {} };
    for (const slot of ['shL', 'shR']) for (const variant of MODULE_VARIANTS.rockets.variants) {
      for (const id of ['missiles', 'skyguard']) {
        const weapon = { id, slot, lvl: id === 'missiles' ? 4 : WEAPON_MAX_LEVEL, evo: id === 'skyguard',
          variant: variant.id, st: {}, t: 0.3, anim: {} };
        const model = build(weapon, direction);
        const name = `mechanism-saddle-${robotID}-${variant.id}-${id}-${slot}-${direction}`;
        capture(output, name, model, (piece, primitive) => !piece.slot && primitive?.hostSlot === slot);
        output.MechanismSockets[name + '#' + slot] = round(project(model.pa['socket_' + slot]));
      }
    }
    return { images: output.images, WeaponSaddleFrames: output.MechanismFrames, WeaponSaddleSockets: output.MechanismSockets,
      WeaponSaddleScales: { [robotID]: round([scale / (VIEW_K.front * ROBOT_BASE_SCALE)]) } };
  }

  return { renderFamily, renderEditions, renderRocketSaddles };
}

function writeJSON(filename, value, compactEntries = false) {
  const body = compactEntries ? `{\n${Object.keys(value).sort().map(key =>
    `  ${JSON.stringify(key)}: ${JSON.stringify(value[key])}`).join(',\n')}\n}` : JSON.stringify(value, null, 2);
  fs.writeFileSync(filename, `${body}\n`);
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
  const html = fs.readFileSync(path.join(web, 'index.html'), 'utf8');
  const scripts = [...html.matchAll(/<script src="([^\"]+\.js)"><\/script>/g)]
    .map(match => match[1]).filter(script => script !== 'js/main.js');
  if (!scripts.length) throw new Error('Missing source renderer scripts');
  const metadata = {};
  const rocketRacksOnly = process.argv.includes('--rocket-racks');
  const browser = await chromium.launch({ executablePath: process.env.ISKRA_CHROMIUM,
    args: ['--disable-background-networking'] });
  try {
    const tab = await browser.newPage();
    const errors = [];
    tab.on('pageerror', error => errors.push(error.message));
    await tab.route('**/*', route => route.abort());
    for (const script of scripts) await tab.addScriptTag({ path: path.join(web, script) });
    if (errors.length) throw new Error(errors.join('\n'));
    await tab.evaluate(exporter => {
      const create = (0, eval)(`(${exporter})`);
      window.weaponMechanisms = Object.fromEntries(ROBOTS.map(robot => [robot.id, create(robot.id)]));
    }, mechanismExporter.toString());
    async function record({ images, ...notes }) {
      await writeImages(images);
      for (const [name, data] of Object.entries(notes)) Object.assign(metadata[name] ||= {}, data);
      return Object.keys(images).length;
    }
    if (process.argv.includes('--editions')) {
      for (const robot of ['iskra', 'osa', 'razryad', 'goliath', 'pepel', 'omega']) {
        if (robot === 'iskra' || robot === 'osa') for (const id of ['blaster', 'beltgun', 'flamer', 'trigon']) {
          let count = 0;
          for (let direction = 0; direction < 8; direction++) {
            count += await record(await tab.evaluate(([robot, id, heading]) =>
              window.weaponMechanisms[robot].renderEditions(id, heading), [robot, id, direction]));
          }
          console.log(`Exported ${count} ${robot} ${id} edition textures`);
        }
        let saddles = 0;
        for (let direction = 0; direction < 8; direction++) {
          saddles += await record(await tab.evaluate(([robot, heading]) =>
            window.weaponMechanisms[robot].renderRocketSaddles(heading), [robot, direction]));
        }
        console.log(`Exported ${saddles} ${robot} rocket saddles`);
      }
    } else for (const id of rocketRacksOnly ? ['missiles'] : mechanisms) {
      const count = await record(await tab.evaluate(key => window.weaponMechanisms.iskra.renderFamily(key), id));
      console.log(`Exported ${count} ${id} mechanism textures`);
    }
  } finally {
    await browser.close();
  }
  for (const [name, data] of Object.entries(metadata)) {
    const directory = path.join(assets, `${name}.dataset`), filename = `${name}.json`;
    fs.mkdirSync(directory, { recursive: true });
    writeJSON(path.join(directory, 'Contents.json'), { data: [{ filename, idiom: 'universal' }], info });
    const file = path.join(directory, filename);
    const existing = rocketRacksOnly && fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, 'utf8')) : {};
    writeJSON(file, { ...existing, ...data }, true);
  }
}

run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
