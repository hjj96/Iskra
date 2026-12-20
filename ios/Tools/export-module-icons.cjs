#!/usr/bin/env node
'use strict';

// Native cards and HUD symbols are portraits of the same meshes as the workshop.
const { withLiveHeroExportPage } = require('./export-live-hero-mesh.cjs');
const fs = require('node:fs');
const path = require('node:path');
const output = process.env.ISKRA_MODULE_ICON_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');

function renderCards(frames) {
  const pitch = VIEW_PITCH.front, sin = Math.sin(pitch), cos = Math.cos(pitch);
  const icons = {};

  // Static HUD and preset thumbnails mirror the neutral iOS graphite ramp.
  // This is applied only to the throwaway icon mesh, never to the web game.
  const steel = ['#08121e','#0b1522','#101d2d','#152233','#19283c','#1d2d42','#233349','#293950',
    '#2f4157','#35485f','#3d5068','#455973','#4f627b','#5c6e87','#6b7e96','#8092aa'];
  const shades = bias => steel.map((_,i) => steel[Math.max(0, Math.min(15, i+bias))]);
  const socket = shades(-4), recess = shades(-8), edge = shades(1), light = steel.map(() => '#b8f4ff');
  function graphite(mesh, pal) {
    mesh.blueprintScale = 1.36;
    for (const f of mesh.F) {
      const ramp = f.modulePaint?.steps || (f.g === 'head' && HEAD_GRAPHITE_STEPS[f.tone]) || pal.FS[f.tone] || pal.FS.m;
      const rgb = ramp[7].startsWith('#') ? hexToRgb(ramp[7]) : ramp[7].match(/[0-9.]+/g).map(Number);
      const luma = (rgb[0]*.21 + rgb[1]*.72 + rgb[2]*.07) / 255;
      const hot = ramp[0] === ramp[15] && Math.max(...rgb.slice(0,3)) > 216;
      const steps = hot ? light : luma < .09 ? recess : luma < .17 ? socket : luma > .40 ? edge : steel;
      const up = Math.round(Math.max(0, f.n[2]) * 3.6);
      f.modulePaint = { steps: steps.map((_,i)=>steps[Math.min(i+up,15)]) };
      f.ink = { contour: luma < .17 ? '#92acc5' : '#f2f8ff', crease: 'rgba(184,213,234,0.64)' };
      if (f.signalColor) f.signalColor = '#b8f4ff';
      for (const d of f.dec || []) {
        // On a small card the hub is a point light. Let the eight
        // mechanical facets and the blades carry the shape of the intake.
        if (d.motorLight === 'reactorPlenum' || d.motorLight === 'reactorCorona') d.al *= .09;
        if (d.motorLight === 'reactorGlow') d.al *= .62;
        if (d.k === 'glow' || d.k === 'line') d.col = f.g === 'head' ? '#9beaff' : '#88e2ff';
      }
    }
  }

  function portrait(key, build, heading, part) {
    const robot = ROBOTS.find(item => item.id === build.base);
    const form = formFor(Object.values(build.parts).reduce((sum, item) => sum + item.rank, 0));
    const look = makeLook(robot, build.parts, form, 0);
    look.workshopFamily = null;
    look.workshopPath = 'A';
    const mounts = SLOTS.flatMap(slot => {
      const entry = build.slots[slot];
      return entry ? [{ id: entry.id, lvl: WORKSHOP_WEAPON_LEVELS[entry.stage - 1], slot, anim: {} }] : [];
    });
    const pose = robotPose(look, .96, { static: true, aim: heading, hd: heading, mounts });
    // Bend the isolated elbow so the bearing, sleeve and wrist can be read.
    if (part === 'arms') pose.layout = { ...robotLayout(look), spider: true };
    const mesh = buildRobot(look, pose);
    graphite(mesh, look.pal);
    // The rear weapon carrier belongs to the opposite rail on the torso.
    // An isolated generator would otherwise show a floating block beside it.
    if (part === 'back') for (const primitive of mesh.prims) {
      if (primitive.hostSlot !== 'back') continue;
      for (let i = primitive.f0; i < primitive.f1; i++) mesh.F[i].hid = true;
    }
    const armSide = part === 'arms' ? 1 : 0;
    let left = Infinity, right = -Infinity, top = Infinity, bottom = -Infinity;
    for (const face of mesh.F) {
      if (face.hid || (part && face.g !== part) || (armSide && face.side !== armSide)) continue;
      for (const index of face.v) {
        const [x, y, z] = mesh.V[index];
        const py = -y * sin - (z - mesh.zc) * cos;
        left = Math.min(left, x); right = Math.max(right, x);
        top = Math.min(top, py); bottom = Math.max(bottom, py);
      }
    }
    // Exhaust is drawn before the hull and has no solid face of its own.
    // Include its projected mouth and tip in the framing calculation.
    for (const plume of mesh.O) {
      if (plume.hid || plume.motorLight !== 'turbinePlume' || (part && part !== 'legs')) continue;
      for (const t of [0, .65]) {
        const [x,y,z] = plume.p.map((p,i)=>p+t*(plume.q[i]-p));
        const py = -y * sin - (z - mesh.zc) * cos, w = t ? 0 : plume.w;
        left = Math.min(left,x-w); right = Math.max(right,x+w);
        top = Math.min(top,py-w); bottom = Math.max(bottom,py+w);
      }
    }
    const roster = key.startsWith('robot-');
    const size = part ? 144 : 216;
    const inset = part ? 10 : roster ? 12 : 9;
    const scale = (size - 2 * inset) / Math.max(right - left, bottom - top);
    if (!Number.isFinite(scale) || scale <= 0) throw new Error('Empty model for ' + key);
    const ss = 3;
    const scratch = makeCanvas(size * ss, size * ss);
    const ctx = scratch.getContext('2d');
    ctx.translate(scratch.width / 2, scratch.height / 2);
    ctx.scale(scale * ss, scale * ss);
    ctx.translate(-(left + right) / 2, -(top + bottom) / 2);
    renderMesh(ctx, mesh, look.pal, 'front', { pitch, only: part, armSide, dpr: ss * (part ? 2.6 : 1.51) });

    const canvas = makeCanvas(size, size), dst = canvas.getContext('2d');
    dst.imageSmoothingQuality = 'high';
    dst.drawImage(scratch, 0, 0, size, size);
    const rgba = dst.getImageData(0, 0, size, size).data;
    let opaque = 0;
    for (let i = 3; i < rgba.length; i += 4) {
      const x = (i >> 2) % size, y = Math.floor((i >> 2) / size);
      if (rgba[i] >= 230) opaque++;
      if (rgba[i] > 80 && Math.min(x, y, size - x - 1, size - y - 1) < 2) {
        throw new Error('Clipped artwork for ' + key);
      }
    }
    if (opaque < 250) throw new Error('Unexpected alpha coverage for ' + key);
    icons[key] = canvas.toDataURL('image/png').split(',')[1];
  }

  for (const part of PART_ORDER) {
    const parts = startPartsFor(ROBOTS.find(r => r.id === 'iskra'));
    parts[part] = { rank: part === 'head' ? 0 : 2, branch: null };
    portrait('module-icon-' + part, { base: 'iskra', parts, slots: {} }, part === 'back' ? -1.1 : 1.02, part);
  }
  for (const { id, state } of WORKSHOP_READY_BUILDS) {
    portrait('ready-build-thumb-' + id, state, 1.02);
  }
  for (const study of frames) {
    // The hangar selector and the decoy used to show a legacy coloured
    // shell. Rebuild them from each character's equipped starting model.
    const key = study.id.startsWith('start-') ? 'robot-' + study.base : 'ready-build-thumb-' + study.id;
    portrait(key, study, 1.02);
  }
  return icons;
}

// A 17–24 pt equipment strip needs a stable silhouette. Keep weapon
// rank, duplicate count and the rarity key as native text outside it.
function renderWeaponMarks() {
  const images = {};
  const bright='#e3f3ff', plane='#32495f', cut='#142436', ice='#86efff';
  const marks = {
    blaster(p,l,a) {
      p('M2 7H12L15 10H20V16H14L11 18H2Z');l('M10 7V17 M15 10V16');
      a('M20 9V17 M5 10H7');
    },
    beltgun(p,l,a) {
      p('M2 6H9V18H2Z');l('M10 6H20 M10 12H20 M10 18H20 M18 6V18');
      a('M21 5V7 M21 11V13 M21 17V19');
    },
    cannon(p,l,a) {
      p('M3 11L15 5L18 11L6 17L3 15Z');
      p('M14 5L18 3L22 11L18 13Z',cut);a('M18 3L22 11');
      l('M10 15L6 21H16L12 15 M5 21H17');
    },
    flamer(p,l,a) {
      p('M11 2L17 9L19 7L21 14L18 19L13 22H9L4 18L3 12L7 7L8 12Z');
      a('M9 18L12 12L15 17L13 20H10Z',true);
    },
    cryo(p,l,a) {
      l('M12 2V22 M3 7L21 17 M21 7L3 17 M9 4L12 7L15 4 M9 20L12 17L15 20');
      p('M8 10L12 8L16 10V14L12 16L8 14Z',ice);
    },
    rail(p,l,a) {
      p('M2 6H20V9H7V15H20V18H2Z');
      a('M10 12H22');
    },
    missiles(p,l,a) {
      p('M14 4L21 3L20 10L11 19L5 13Z');
      l('M9 9L4 9L2 13H5 M15 15V20L11 22V19');
      a('M14 5L19 10 M6 18L3 21');
    },
    grenadeLauncher(p,l,a) {
      p('M2 16L5 13H10L13 16V20H2Z');
      l('M5 10L7 6L10 4 M14 4L17 6');
      p('M17 11L20 9L22 12L20 15L17 14Z',ice);a('M6 17H10');
    },
    saw(p,l,a) {
      p('M12 2L15 6L20 5L19 10L22 14L18 15L17 21L13 19L8 22L7 18L2 16L5 12L3 7L9 7Z');
      a('M8 12L10 9H14L16 12L14 15H10Z');
    },
    arc(p,l,a) {
      p('M2 4H6L8 20H3Z M22 4H18L16 20H21Z');
      a('M7 9L13 6L11 14L17 11');
    },
    nanites(p,l,a) {
      p('M8 6L12 2L16 6L12 10Z M3 16L7 12L11 16L7 20Z M13 16L17 12L21 16L17 20Z');
      a('M11 6H13 M6 16H8 M16 16H18');
    },
    gravity(p,l,a) {
      p('M7 3H17L22 10L19 18L13 21L6 20L2 14L3 7Z');
      p('M10 8L16 9L17 14L12 17L7 14L7 10Z',cut);a('M5 8L9 5H15');
    },
    shock(p,l,a) {
      p('M8 12L12 8L16 12L12 16Z',ice);
      l('M7 5L3 9V15L7 19 M17 5L21 9V15L17 19');
    },
    drones(p,l,a) {
      p('M6 10L12 7L18 10V14L12 17L6 14Z');
      l('M2 7V17 M22 7V17 M3 12H6 M18 12H21');a('M10 12H14');
    },
    mines(p,l,a) {
      p('M3 15L8 9H16L21 15V19H3Z');
      l('M3 15H21 M12 6V2 M6 8L3 5 M18 8L21 5');a('M10 12H14');
    },
    magnet(p,l,a) {
      p('M3 4H9V14L12 17L15 14V4H21V15L15 21H9L3 15Z');
      a('M3 7H9 M15 7H21');
    },
    deflector(p,l,a) {
      p('M3 6L12 2L21 6V13L17 19L12 22L7 19L3 13Z');
      l('M6 8V13L12 18');a('M12 6V16L17 12V8Z',true);
    },
    trigon(p,l,a) {
      p('M13 2H20L14 10H19L6 22L10 14H4Z',plane);
      a('M15 5L10 11H14L10 16');
    },
  };
  for (const [id, paint] of Object.entries(marks)) {
    const canvas=makeCanvas(96,96), c=canvas.getContext('2d');
    c.scale(4,4);
    c.lineJoin='round'; c.lineCap='round';
    function trace(points,color,width,fill) {
      const curve=new Path2D(points);
      if (fill) { c.fillStyle=fill; c.fill(curve); }
      c.strokeStyle=color; c.lineWidth=width; c.stroke(curve);
    }
    paint((path,fill=plane)=>trace(path,bright,1.58,fill),
          path=>trace(path,bright,1.61), (path,full)=>trace(path,ice,1.86,full&&ice));
    const pixels=c.getImageData(0,0,96,96).data;
    let opaque=0;
    for(let i=3;i<pixels.length;i+=4) if (pixels[i]>80) {
      const x=(i>>2)%96,y=(i>>2)/96|0;
      if(Math.min(x,y,95-x,95-y)<3) throw new Error('Clipped HUD mark '+id);
      if(pixels[i]>225) opaque++;
    }
    if(opaque<700) throw new Error('Faint HUD mark '+id);
    images['equipment-mark-'+id]=canvas.toDataURL('image/png').split(',')[1];
  }
  return images;
}

async function run() {
  // The verifier emits the actual Swift rack configurations with --style --export.
  const index = process.argv.indexOf('--frames');
  const frames = index < 0 ? [] : JSON.parse(fs.readFileSync(process.argv[index+1], 'utf8'));
  const names = new Set([
    ...[...'0ABCDE'].flatMap(id => ['frame-' + id, 'loaded-frame-' + id]),
    ...['iskra', 'razryad', 'goliath', 'osa', 'pepel', 'omega'].map(id => 'start-' + id),
  ]);
  if (index >= 0 && (frames.length !== names.size || frames.some(f =>
    !names.delete(f.id) || (f.id.startsWith('start-') && f.id !== 'start-' + f.base)))) {
    throw new Error('incomplete workshop frame study');
  }
  const icons = await withLiveHeroExportPage(async tab => ({
    ...await tab.evaluate(renderCards, frames), ...await tab.evaluate(renderWeaponMarks),
  }));
  for (const [key, png] of Object.entries(icons)) {
    const directory = path.join(output, key + '.imageset'), filename = key + '.png';
    fs.mkdirSync(directory, { recursive: true });
    fs.writeFileSync(path.join(directory, filename), Buffer.from(png, 'base64'));
    const contents = { images: [{ filename, idiom: 'universal' }], info: { author: 'xcode', version: 1 } };
    fs.writeFileSync(path.join(directory, 'Contents.json'), JSON.stringify(contents, null, 2) + '\n');
  }
  console.log('Exported ' + Object.keys(icons).length + ' chassis portraits, ready builds and equipment marks');
}

run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
