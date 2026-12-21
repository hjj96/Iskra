#!/usr/bin/env node
'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { withLiveHeroExportPage } = require('./export-live-hero-mesh.cjs');

const catalog = process.env.ISKRA_LIVE_MESH_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');

function exportMixedModels({ mode, carrier, headsOnly = false, sawsOnly = false }) {
  // Split only the interchangeable wrist samples. A ready build is still a
  // single complete mesh, with the original component names and animations.
  let wrist = mode === 'modules' && (carrier === 'armL' || carrier === 'armR') ? carrier : null;
  const heading = -Math.PI / 2;
  const stepCount = 12;
  const poseTime = 0.96;
  const indexed = (first, last) => Array.from({ length: last - first }, (_, index) => first + index);
  const roundPoint = point => point.map(value => Math.round(value * 10000) / 10000);
  const ready = Object.fromEntries(WORKSHOP_READY_BUILDS.map(build => [build.id, build.state]));
  const fits = {
    ...ready,
    'bastion-snake': {
      ...ready.tank,
      parts: { ...ready.tank.parts, legs: ready.snake.parts.legs },
      slots: { ...ready.tank.slots, shR: ready.rocket.slots.shR, back: ready.snake.slots.back },
    },
  };
  const torsoSeats = ['armSeatL', 'armSeatR', 'neck', 'part_back', 'chestSeat', 'bearing_shL', 'bearing_shR',
    'socket_shL', 'socket_shR', 'socket_chest', 'socket_back'];
  // The barrel socket moves with recoil. Join a payload at its fixed axle/receiver instead.
  // The removable rear carrier includes the whole boom. Its socket is the
  // moving, outboard end. Index the carrier to the chassis centreline instead.
  const mountSeats = { armL: 'armSeatL', armR: 'armSeatR', shL: 'bearing_shL', shR: 'bearing_shR',
    chest: 'chestSeat', back: 'waist' };

  function ownerOf(part) {
    if (mode === 'run' && part.formTrim) return 'part_trim';
    if (wrist && part.slot === wrist) return `tool_${wrist}`;
    if (part.slot) return `slot_${part.slot}`;
    // The saddle spans from the torso to its shoulder fork. Keep its length
    // with the torso it was authored for, and move only the mounted payload.
    if (part.hostSlot === 'shL' || part.hostSlot === 'shR') return 'part_core';
    if (part.hostSlot) return `slot_${part.hostSlot}`;
    // The fixed sleeve bridges from the torso to the arm's movable pivot.
    // Carry it with that arm so heavy and light sides meet the same seat.
    const side = part.side || part.armSeatSide;
    if (part.g === 'arms' && side) return side < 0 ? 'slot_armL' : 'slot_armR';
    return `part_${part.g}`;
  }

  function withRecordedParts(operation) {
    const mark = Mesh.prototype.mark;
    const anchor = Mesh.prototype.anchor;
    const decal = Mesh.prototype.dec;
    const sawRotor = workshopSawRotor;
    const rotaryDrum = workshopRotaryDrum;
    const novaRotor = workshopNovaRotor;
    const rocketRound = workshopRocketRound;
    function recordSocket(mesh, name) {
      const owners = mesh.mixedSocketOwners ||= {};
      if (wrist && mesh.slot === wrist) {
        owners[name] = `tool_${wrist}`;
        return;
      }
      if (name === 'chestSeat') {
        owners[name] = 'part_core';
        return;
      }
      const assignedSlot = SLOTS.find(slot => name.startsWith(slot) || name === `socket_${slot}` || name === `bearing_${slot}`);
      owners[name] = assignedSlot ? `slot_${assignedSlot}` : ownerOf(mesh);
    }
    function record(mesh, kind, draw) {
      if (!mesh.slot) return draw();
      const groups = mesh.mixedVisibility ||= [];
      const slot = mesh.slot;
      const port = groups.filter(group => group.kind === kind && group.slot === slot).length;
      const group = { kind, slot, port, firstVertex: mesh.V.length, firstFace: mesh.F.length };
      if (kind === 'rotary') {
        group.pivotSocket = slot + 'DrumPivot';
        group.axisSocket = slot + 'DrumAxis';
        recordSocket(mesh, group.pivotSocket);
        recordSocket(mesh, group.axisSocket);
        mark.call(mesh, group.pivotSocket, 0, 4.8, 0);
        mark.call(mesh, group.axisSocket, 0, 5.8, 0);
      } else if (kind === 'saw') {
        group.pivotSocket = `${slot}SawPivot`;
        group.axisSocket = `${slot}SawAxis`;
        recordSocket(mesh, group.pivotSocket);
        recordSocket(mesh, group.axisSocket);
        mark.call(mesh, group.pivotSocket, 0, 0, 0);
        // The left weapon mirrors its local X axis and reverses the positive rotor turn.
        mark.call(mesh, group.axisSocket, 0, 0, slot === 'armL' ? -1 : 1);
      }
      const free = mesh.O.length;
      const result = draw();
      group.lastVertex = mesh.V.length;
      group.lastFace = mesh.F.length;
      group.free = mesh.O.slice(free);
      groups.push(group);
      return result;
    }
    Mesh.prototype.mark = function(name, ...point) {
      recordSocket(this, name);
      if (/^snakeJoint[0-4]$/.test(name)) {
        (this.mixedSnake ||= []).push({ firstVertex: this.V.length, firstFace: this.F.length, freeStart: this.O.length });
      }
      return mark.call(this, name, ...point);
    };
    Mesh.prototype.anchor = function(name, ...parameters) {
      recordSocket(this, name);
      return anchor.call(this, name, ...parameters);
    };
    Mesh.prototype.dec = function(face, detail) {
      detail.mixedOwner = ownerOf(this);
      return decal.call(this, face, detail);
    };
    workshopSawRotor = (mesh, stage, radius, phase, relay) =>
      record(mesh, 'saw', () => {
        if (mesh.slot) mesh.mark(mesh.slot + 'SawEdge', 0, radius, 0);
        return sawRotor(mesh, stage, radius, 0, relay);
      });
    workshopNovaRotor = (mesh, cycle, power) =>
      record(mesh, 'rotary', () => novaRotor(mesh, { ...cycle, flameSpin: 0 }, power));
    workshopRotaryDrum = (mesh, ...args) => record(mesh, 'rotary', () => rotaryDrum(mesh, ...args));
    workshopRocketRound = (mesh, ...args) => record(mesh, 'rocket', () => {
      if (mesh.slot) {
        const port = (mesh.mixedVisibility || []).filter(g => g.kind === 'rocket' && g.slot === mesh.slot).length;
        mesh.mark(mesh.slot + 'Nose' + port,0,0,args[1]*.5);
        mesh.mark(mesh.slot + 'Cup' + port,0,0,-args[1]*.5+.72);
      }
      return rocketRound(mesh, ...args);
    });
    try {
      return operation();
    } finally {
      Mesh.prototype.mark = mark;
      Mesh.prototype.anchor = anchor;
      Mesh.prototype.dec = decal;
      workshopSawRotor = sawRotor;
      workshopRotaryDrum = rotaryDrum;
      workshopNovaRotor = novaRotor;
      workshopRocketRound = rocketRound;
    }
  }

  // Shared mounts are baked on one carrier. Transfer just the authored
  // materials and outline when a different chassis supplies the metal.
  const receiverHost = ready.fire;
  function receiverPalette() {
    const robot = ROBOTS.find(r => r.id === receiverHost.base);
    const form = formFor(Object.values(receiverHost.parts).reduce((sum, p) => sum + p.rank, 0));
    const source = makeLook(robot, receiverHost.parts, form, 0).pal;
    const colors = {
      [source.ln]: ISKRA_OUTLINE.contour, [rgba(source.ln,.32)]: ISKRA_OUTLINE.crease,
      [rgba(source.ls,.57)]: ISKRA_JOINT.contour, [rgba(source.ls,.23)]: ISKRA_JOINT.crease,
      [source.ag]: ISKRA_OUTLINE.contour,
      [WEAPONS.drones.color]: ISKRA_STEEL.e, [WEAPONS.mines.color]: ISKRA_STEEL.e,
      [WEAPONS.shock.color]: ISKRA_STEEL.e,
    };
    for (const tone of ['m','l','d',...Object.keys(ISKRA_MOUNT_TONES)]) {
      const steel = ISKRA_STEEL.FS[ISKRA_MOUNT_TONES[tone] || tone];
      source.FS[tone].forEach((value,i) => { colors[value] = steel[i]; });
    }
    return colors;
  }
  function buildModel(id, fit) {
    const robot = ROBOTS.find(candidate => candidate.id === fit.base);
    if (!robot) throw new Error(`Unknown robot for ${id}`);
    const form = fit.form ?? formFor(Object.values(fit.parts).reduce((sum, part) => sum + part.rank, 0));
    const look = makeLook(robot, fit.parts, form, 0);
    look.workshopFamily = fit.family ?? null;
    look.workshopPath = fit.profile ?? 'A';
    const mounts = SLOTS.flatMap(slot => {
      const weapon = fit.slots[slot];
      if (!weapon) return [];
      if (!canMountWeapon(weapon.id, slot)) throw new Error(`Invalid ${id} fit: ${weapon.id}/${slot}`);
      return [workshopWeaponForSlot(slot, weapon)];
    });

    const usesSnake = fit.parts.legs.branch === 'G';
    const rig = usesSnake ? {
      ...ROBOT_RIG,
      legs(mesh, style, layout, pose) {
        ROBOT_RIG.legs(mesh, style, layout, { ...pose, mv: 0 });
        mesh.mixedSnakeEnd = { firstVertex: mesh.V.length, firstFace: mesh.F.length, freeStart: mesh.O.length };
      },
    } : ROBOT_RIG;
    const weaponTracks = mounts.flatMap(weapon => {
      const { slot } = weapon, id = baseOf(weapon);
      if (id === 'beltgun') {
        return Array.from({ length: weapon.lvl >= 7 && weapon.id !== 'burstBelt' ? 2 : 1 }, (_, barrel) => ({
          slot, key: `${slot}Belt${barrel}`, barrel,
        }));
      }
      const recoil = { slot, key: slot };
      return id === 'cannon' ? [recoil, { slot, key: `${slot}Charge`, charge: true }] : [recoil];
    });
    function weaponAnimation(id, time, track) {
      switch (id) {
        case 'cannon': return { fire: 1, cannonRecoil: 1, cannonFlash: 1 };
        case 'beltgun': return { fire: 1, [`beltShot${track.barrel}`]: 1 };
        case 'missiles': return { fire: 1, rackShots: [{ time: time - 0.09, reload: 0.06 }] };
        default: return { fire: 1 };
      }
    }
    function meshFor(phase, moving, track) {
      const time = moving ? phase * 0.7 : poseTime;
      const pose = robotPose(look, time, {
        static: !moving, aim: heading, hd: heading, mvDir: heading, moving: moving ? 1 : 0,
        wp: phase * TAU, dist: phase * 5 / 0.36,
        mounts: mounts.map(weapon => {
          const anim = track?.slot !== weapon.slot ? {} : track.charge ? { cannonCharge: 1 } : weaponAnimation(baseOf(weapon), time, track);
          return { ...weapon, anim };
        }),
      });
      // Keep the authored altitude in the mesh. The scene adds the hover oscillation to it.
      const layout = robotLayout(look);
      if (layout.hover) pose.lift = robotPoseLift(layout, { ...pose, static: true });
      return buildRobot(look, pose, rig);
    }

    const samples = withRecordedParts(() => [meshFor(0, false),
      ...Array.from({ length: stepCount }, (_, index) => meshFor(index / stepCount, true)),
      ...weaponTracks.map(track => meshFor(0, false, track))]);
    const neutral = samples[0];
    if (mode === 'core-ranks' && !neutral.fittedShell) throw new Error(`Missing fitted shell: ${id}`);
    const requiredSockets = mounts.flatMap(weapon => {
      const tier = workshopWeaponStage(weapon);
      switch (baseOf(weapon)) {
        case 'beltgun': return [weapon.slot, `${weapon.slot}Belt0`, ...(tier >= 3 && weapon.id !== 'burstBelt' ? [`${weapon.slot}Belt1`] : [])];
        case 'missiles': return Array.from({ length: weapon.id === 'skyguard' ? 2 : WORKSHOP_MISSILE_RACKS[tier].stations.length },
          (_, port) => workshopMissilePort(weapon.slot, port));
        default: return [weapon.slot];
      }
    });
    if (fit.parts.head.branch === 'C') requiredSockets.push('eyeL', 'eyeR');
    if (fit.parts.head.branch === 'E') requiredSockets.push('hackEmitter');
    const { geometry, frames, faceIndices, referenceDecals } = collectLiveHeroGeometry(look, samples, id, requiredSockets, true);
    for (const [index, frame] of frames.entries()) {
      for (const part of PART_ORDER) {
        const anchor = samples[index].pa[part];
        if (!anchor) throw new Error(`Missing ${part} origin in ${id}`);
        frame.sockets[`part_${part}`] = roundPoint(anchor);
      }
      for (const slot of SLOTS) {
        if (!frame.sockets[`socket_${slot}`]) throw new Error(`Missing ${slot} seat in ${id}`);
      }
    }
    function members(firstFace, lastFace, free) {
      const faces = indexed(firstFace, lastFace).flatMap(face => faceIndices.has(face) ? [faceIndices.get(face)] : []);
      const faceSet = new Set(faces);
      const freeSet = new Set(free);
      const decals = referenceDecals.flatMap((entry, index) => faceSet.has(entry.face) || freeSet.has(entry.decal) ? [index] : []);
      return { faces, decals };
    }
    function pointsFor(firstVertex, lastVertex, decals) {
      return [...indexed(firstVertex, lastVertex), ...decals.flatMap(index => {
        const { points, depthPoint } = geometry.decals[index];
        return depthPoint === undefined ? points : [...points, depthPoint];
      })];
    }
    const solids = neutral.F.filter(face => !face.hid).map(face => neutral.prims[face.pi]);
    const faceOwners = solids.map(ownerOf);
    // A solid belongs to one hinge. Store its first face *within the
    // component*, so compact donors and assembled slices keep identical IDs.
    function armJoints(key, faces) {
      if (key !== 'slot_armL' && key !== 'slot_armR') return undefined;
      const side = key.endsWith('L') ? -1 : 1;
      const start = neutral.forearmStarts?.[side];
      if (start === undefined) throw new Error('Missing elbow boundary on ' + key);
      const joints = {};
      let last;
      for (let i=0; i<faces.length; i++) {
        const solid = solids[faces[i]];
        if (solid === last) continue;
        last = solid;
        if (solid.armSeatSide || (solid.auxArm && solid.auxPivot === undefined)) continue;
        const joint = solid.feedRotor ? 'feed' + key.slice(-1)
          : solid.shoveSlide ? 'shovePad' + key.slice(-1)
          : solid.auxArm ? solid.auxJoint || 'auxShoulder' + solid.auxPivot
          : (solid.i < start ? 'j' : 'e') + key.slice(-1);
        (joints[joint] ||= []).push(i);
      }
      return joints;
    }
    const components = Object.fromEntries([
      // The optic on the chest moves with the shell. The waist stays on the
      // centreline of the undercarriage when the entire torso is exchanged.
      ...PART_ORDER.map(part => [`part_${part}`, { legs: 'pelvis', head: 'neck', core: 'waist', back: 'waist' }[part] ?? `part_${part}`]),
      ...SLOTS.map(slot => [`slot_${slot}`, mountSeats[slot] ?? `socket_${slot}`]),
      ...(mode === 'run' ? [['part_trim', 'waist']] : []),
      ...(wrist ? [[`tool_${wrist}`, `socket_${wrist}`]] : []),
    ].map(([key, anchor]) => {
      const faces = faceOwners.flatMap((owner, index) => owner === key ? [index] : []);
      const decals = referenceDecals.flatMap(({ decal, face }, index) =>
        (face >= 0 ? faceOwners[face] : decal.mixedOwner) === key ? [index] : []);
      const vertices = new Set();
      for (const face of faces) {
        const geometryFace = geometry.faces[face];
        for (const vertex of geometryFace.indices) vertices.add(vertex);
        // An edge references the two points on its own face and its neighbour by index.
        for (let i = 0; i < geometryFace.edges.length; i += 3) {
          vertices.add(geometryFace.edges[i]);
          vertices.add(geometryFace.edges[i + 1]);
        }
      }
      for (const index of decals) {
        const item = geometry.decals[index];
        for (const point of item.points) vertices.add(point);
        if (item.depthPoint !== undefined) vertices.add(item.depthPoint);
      }
      const sockets = Object.keys(frames[0].sockets).filter(name =>
        name === key || neutral.mixedSocketOwners[name] === key);
      if (!frames.every(frame => frame.sockets[anchor]?.length === 3)) {
        throw new Error(`Missing component anchor ${anchor} in ${id}`);
      }
      // Local face indices survive both donor compaction and remounts.
      const actuators = {};
      for (const [j,face] of faces.entries()) {
        const name = solids[face].motor;
        if (name) (actuators[name] ||= []).push(j);
      }
      return [key, { anchor, faces, decals, vertices: [...vertices].sort((a, b) => a - b), sockets,
        actuators: Object.keys(actuators).length ? actuators : undefined,
        armJoints: armJoints(key, faces) }];
    }));
    // Distinguish the low, flush blank from a module projecting off the belt.
    // The painter sorts it against the front casting only on the near side.
    if (neutral.fittedShell && !fit.slots.chest) {
      for (const index of components.slot_chest.faces) geometry.faces[index].beltCover = true;
    }
    // Light strips on the casting have a surface normal. Do not fade the
    // separate visor, mounted effects or free particles with the chest.
    for (const index of components.part_core.decals) {
      const decal = geometry.decals[index];
      if (decal.face >= 0 && !decal.role && (decal.kind === 'line' || decal.kind === 'glow')) decal.role = 'shellLight';
    }
    const visibilityGroups = (neutral.mixedVisibility || []).map(group => {
      const { kind, slot, port, pivotSocket, axisSocket } = group;
      const own = members(group.firstFace, group.lastFace, group.free);
      return { kind, slot, port, ...own, ...(kind === 'saw' || kind === 'rotary' ? {
        vertices: pointsFor(group.firstVertex, group.lastVertex, own.decals), pivotSocket, axisSocket,
      } : {}) };
    });
    const snakeLinks = (neutral.mixedSnake || []).map((link, index, links) => {
      const next = links[index + 1] || neutral.mixedSnakeEnd;
      const name = `snakeJoint${index}`;
      const nextName = index === links.length - 1 ? 'snakeTip' : `snakeJoint${index + 1}`;
      const start = neutral.pa[name], end = neutral.pa[nextName];
      const { decals } = members(link.firstFace, next.firstFace, neutral.O.slice(link.freeStart, next.freeStart));
      return {
        vertices: pointsFor(link.firstVertex, next.firstVertex, decals),
        sockets: index === links.length - 1 ? [name, nextName] : [name],
        pivot: roundPoint(start), heading: Math.atan2(end[1] - start[1], end[0] - start[0]),
        length: SNAKE_LINK_LENGTHS[index],
      };
    });
    if (usesSnake && snakeLinks.length !== SNAKE_LINK_LENGTHS.length) throw new Error(`Incomplete tail for ${id}`);
    const weaponRecoil = weaponTracks.flatMap((track, index) => {
      const frame = frames[stepCount + 1 + index];
      const rest = frames[0];
      const changes = frame.vertices.some((point, vertex) => point.some((value, axis) => value !== rest.vertices[vertex][axis]))
        || frame.decalAlpha.some((value, decal) => value !== rest.decalAlpha[decal])
        || frame.decalRadius.some((value, decal) => value !== rest.decalRadius[decal]);
      if (!changes) return [];
      return [{ slot: track.key, frame }];
    });

    // Sweep the raw mesh and widen the envelope for fully extended tail links and the spinning saw.
    const sine = Math.sin(VIEW_PITCH.front), cosine = Math.cos(VIEW_PITCH.front);
    let x = 0, bottom = 0, top = 0;
    for (const frame of frames) {
      for (const [px, py, pz] of frame.vertices) {
        const radius = Math.hypot(px, py);
        x = Math.max(x, radius);
        bottom = Math.min(bottom, pz * cosine - radius * sine);
        top = Math.max(top, pz * cosine + radius * sine);
      }
    }
    if (usesSnake) {
      const reach = SNAKE_LINK_LENGTHS.reduce((length, link) => length + link, 0) + 7;
      x = Math.max(x, reach);
      bottom = Math.min(bottom, -reach * sine);
    }
    const pad = 10;
    const side = Math.ceil(x * geometry.scale + pad);
    const minimum = Math.floor(bottom * geometry.scale - pad);
    const maximum = Math.ceil(top * geometry.scale + pad);
    return {
      lift: neutral.lift,
      canvas: [-side, minimum, side * 2, maximum - minimum],
      model: {
        ...geometry, idle: frames[0], walk: frames.slice(1, stepCount + 1), fire: frames[0],
        mountPalette: id === 'tank' ? receiverPalette() : undefined,
        weaponRecoil, visibilityGroups, snakeLinks, components,
      },
    };
  }

  // Donors carry the receiver and its moving ports. The other four chassis
  // modules and every unrelated mount stay in their original asset.
  function compact(build, key, structuralSockets = []) {
    const { model } = build;
    const component = model.components[key];
    const remap = values => new Map(values.map((index, offset) => [index, offset]));
    const point = remap(component.vertices), face = remap(component.faces), decal = remap(component.decals);
    const materials = [...new Set([
      ...component.faces.map(index => model.faces[index].material),
      ...component.decals.flatMap(index => model.decals[index].material ?? []),
    ])];
    const material = remap(materials);
    const sockets = [...new Set([...component.sockets, component.anchor, ...structuralSockets])];
    function compactFrame(frame) {
      return {
        vertices: component.vertices.map(index => frame.vertices[index]),
        sockets: Object.fromEntries(sockets.map(name => {
          if (!frame.sockets[name]) throw new Error(`Missing ${name} in ${key} donor`);
          return [name, frame.sockets[name]];
        })),
        decalAlpha: component.decals.map(index => frame.decalAlpha[index]),
        decalRadius: component.decals.map(index => frame.decalRadius[index]),
      };
    }
    function neighbour(index) {
      if (index < -2) {
        const mapped = face.get(-index - 3);
        return mapped === undefined ? -1 : -mapped - 3;
      }
      return index < 0 ? index : face.get(index) ?? -1;
    }
    const slot = key.startsWith('slot_') || key.startsWith('tool_') ? key.slice(5) : null;
    return {
      ...build,
      model: {
        scale: model.scale,
        materials: materials.map(index => model.materials[index]),
        faces: component.faces.map(index => {
          const source = model.faces[index];
          return {
            ...source, indices: source.indices.map(index => point.get(index)), material: material.get(source.material),
            edges: source.edges.map((value, index) => index % 3 === 2 ? neighbour(value) : point.get(value)),
          };
        }),
        decals: component.decals.map(index => {
          const source = model.decals[index];
          return {
            ...source, face: source.face < 0 ? source.face : face.get(source.face),
            points: source.points.map(index => point.get(index)),
            depthPoint: point.get(source.depthPoint), material: material.get(source.material),
          };
        }),
        idle: compactFrame(model.idle),
        walk: model.walk.map(compactFrame),
        fire: compactFrame(model.fire),
        weaponRecoil: model.weaponRecoil.filter(track => structuralSockets.length || (slot && track.slot.startsWith(slot)))
          .map(track => ({ ...track, frame: compactFrame(track.frame) })),
        visibilityGroups: model.visibilityGroups.filter(group => group.slot === slot && group.faces.some(i => face.has(i))).map(group => ({
          ...group, faces: group.faces.map(index => face.get(index)), decals: group.decals.map(index => decal.get(index)),
          vertices: group.vertices?.flatMap(index => point.has(index) ? [point.get(index)] : []),
        })),
        snakeLinks: key === 'part_legs' ? model.snakeLinks.map(link => ({
          ...link, vertices: link.vertices.flatMap(index => point.has(index) ? [point.get(index)] : []),
        })) : [],
        components: {
          [key]: { ...component, faces: indexed(0, face.size), decals: indexed(0, decal.size), vertices: indexed(0, point.size) },
        },
      },
    };
  }

  // Express detachable geometry in the wrist frame. Across and up describe
  // the plane of the cuff, so the same module fits every arm length and yaw.
  function localWrist(build) {
    const side = wrist.slice(-1), origin = 'socket_' + wrist;
    const across = 'wristAcross' + side, up = 'wristUp' + side;
    const key = 'tool_' + wrist;
    const item = compact(build, key, [across, up]);
    const model = item.model;
    const difference = (p, o) => p.map((x, i) => x - o[i]);
    const dot = (a, b) => a[0]*b[0] + a[1]*b[1] + a[2]*b[2];
    const unit = v => {
      const length = Math.hypot(...v);
      if (length < 0.001) throw new Error('Collapsed wrist axis for ' + key);
      return v.map(t => t / length);
    };
    const cross = (a, b) => a.map((_, i) => a[(i+1)%3]*b[(i+2)%3] - a[(i+2)%3]*b[(i+1)%3]);
    for (const frame of [model.idle, model.fire, ...model.walk, ...model.weaponRecoil.map(t => t.frame)]) {
      const s = frame.sockets, o = s[origin];
      const x = unit(difference(s[across], o)), y = unit(cross(difference(s[up], o), x)), z = cross(x, y);
      const local = p => roundPoint([x, y, z].map(axis => dot(difference(p, o), axis)));
      frame.vertices = frame.vertices.map(local);
      frame.sockets = Object.fromEntries(model.components[key].sockets.map(name => [name, local(s[name])]));
    }
    return item;
  }

  // The campaign can reach arbitrary combinations, independently of the six
  // curated builds. Sample one part at a time on the same anatomical anchors.
  // Keep the starter's own castings until a specialised branch replaces them.
  if (mode === 'run') {
    const models = {};
    const defaults = Object.fromEntries(PART_ORDER.map(part => [part, { rank: 0, branch: null }]));
    const bare = { base: 'iskra', parts: defaults, slots: {}, form: 0 };
    function add(part, module, base = 'iskra') {
      const { rank, branch, variant, finish } = module;
      const name = [branch || base, rank, variant, finish].filter(v => v != null).join('-');
      const fit = { ...bare, base, parts: { ...defaults, [part]: module } };
      if (part === 'arms') {
        for (const slot of ['armL', 'armR']) {
          const key = 'run-' + slot + '-' + name;
          // The cards use a bare left arm, including the starting rank.
          if (rank > 0 || slot === 'armL') models[key + '-empty'] = compact(buildModel(key, fit), 'slot_' + slot);
          wrist = slot;
          const armed = { ...fit, slots: { [slot]: { id: 'blaster', stage: 1 } } };
          models[key] = compact(buildModel(key, armed), 'slot_' + slot);
          wrist = null;
        }
      } else {
        const key = 'run-' + part + '-' + name;
        models[key] = compact(buildModel(key, fit), 'part_' + part, part === 'core' ? torsoSeats : []);
      }
    }
    if (carrier.startsWith('base-')) {
      const base = carrier.slice(5);
      const key = 'run-' + carrier;
      models[key] = buildModel(key, { ...bare, base });
      for (const part of headsOnly ? ['head'] : PART_ORDER) {
        // The bare parts also appear as separate 3D catalogue items.
        for (const rank of ['core','arms','head','legs'].includes(part) ? [0, 1, 2] : [1, 2]) add(part, { rank, branch: null }, base);
      }
    } else if (carrier === 'trim') {
      for (const family of [null, ...Object.keys(WORKSHOP_FORM_CATALOG)]) {
        for (const form of [2, 3, 4]) {
          for (const profile of family && form >= 3 ? ['A', 'B'] : ['A']) {
            const key = ['run-trim', family || 'base', form, profile].join('-');
            const fit = { ...bare, form, family, profile, parts: { ...defaults, core: { rank: 2 } } };
            models[key] = compact(buildModel(key, fit), 'part_trim');
          }
        }
      }
    } else if (carrier === 'finishes') {
      for (const stage of workshopShellStages()) add('core', stage);
      add('legs', { rank: 2, finish: 'speed' });
      add('legs', { rank: 5, branch: 'A', finish: 'tank' });
      add('back', { rank: 2, finish: 'tank' }, 'goliath');
    } else {
      const [part, branch] = carrier.split('-');
      const group = MODULE_VARIANTS[partVariantGroup(part, branch)];
      for (const rank of [3, 4, 5]) {
        add(part, { rank, branch });
        for (const variant of group?.variants || []) {
          if (rank >= group.minRank) add(part, { rank, branch, variant: variant.id });
        }
      }
    }
    return { pitch: VIEW_PITCH.front, light: LIGHT, projectionCenter: ZC, models };
  }

  if (mode === 'modules') {
    const models = {}, slot = carrier;
    if (wrist && !sawsOnly) {
      for (const [owner, fit] of Object.entries(ready)) {
        const key = `wrist-${owner}-${wrist}`;
        const sample = { ...fit, slots: { [wrist]: { id: 'blaster', stage: 1 } } };
        models[key] = compact(buildModel(key, sample), 'slot_' + wrist);
      }
    }
    function add(item, suffix = '') {
      const name = [item.id, item.evolution || item.stage, item.variant].filter(Boolean).join('-');
      const key = (wrist ? 'tool-' : 'mount-') + slot + '-' + name + suffix;
      const slots = { [slot]: item };
      if (suffix === '-left' || suffix === '-centre') slots.shR = ready.rocket.slots.shR;
      if (suffix === '-centre') slots.shL = ready.rocket.slots.shL;
      const build = buildModel(key, { ...receiverHost, slots });
      models[key] = wrist ? localWrist(build) : compact(build, 'slot_' + slot);
    }
    for (const id of WORKSHOP_ALLOWED[slot]) {
      if (sawsOnly && id !== 'saw') continue;
      const steps = [1, 2, 3].map(stage => ({ id, stage }));
      steps.push(...weaponEvolutionIds(id).map(evolution => ({ id, stage: 4, evolution })));
      const variants = MODULE_VARIANTS[weaponVariantGroup(id)]?.variants ?? [];
      for (const step of steps) {
        const items = [step, ...variants.filter(v => workshopWeaponVariant(id, step.stage, v.id))
          .map(v => ({ ...step, variant: v.id }))];
        for (const item of items) {
          // Existing standard mount datasets are produced by the chassis pass.
          if (!wrist && item.stage <= 3 && !item.variant && (slot !== 'back' || ['mines', 'nanites'].includes(id))) continue;
          add(item);
          if (slot === 'back') {
            add(item, '-left');
            if (id === 'rail') add(item, '-centre');
          }
        }
      }
    }
    return { pitch: VIEW_PITCH.front, light: LIGHT, projectionCenter: ZC, models };
  }

  if (mode === 'core-ranks') {
    // Bake on the recipient so the waist, shoulder sockets and gait use its proportions.
    const host = fits[carrier], models = {};
    if (!host) throw new Error(`Unknown chassis: ${carrier}`);
    for (const stage of workshopShellStages()) {
      const { finish, rank, branch } = stage;
      const source = ready[finish]?.parts.core;
      if (!source || stage.variant != null || !workshopShell(stage)) {
        throw new Error(`Invalid core stage for ${carrier}: ${JSON.stringify(stage)}`);
      }
      // Ready ranks already live in the host mesh or under core-<carrier>-<donor>.
      if (source.rank === rank && (source.branch ?? null) === branch) continue;

      const key = `core-${carrier}-${finish}-${branch ?? 'base'}-${rank}`;
      if (models[key]) throw new Error(`Duplicate core: ${key}`);
      const parts = { ...host.parts, core: stage };
      models[key] = compact(buildModel(key, { ...host, parts }), 'part_core', torsoSeats);
    }
    return { pitch: VIEW_PITCH.front, light: LIGHT, projectionCenter: ZC, models };
  }

  const models = Object.fromEntries(Object.entries(fits).map(([id, fit]) => [id, buildModel(id, fit)]));
  if (mode === 'all' || mode === 'mounts' || mode === 'chassis') {
    // Empty hands include the original elbow, sleeve and wrist. A removed
    // device must not take its owner's arm with it.
    for (const [id, fit] of Object.entries(ready)) {
      for (const slot of ['armL', 'armR']) {
        if (!fit.slots[slot] || (id === 'tank' && slot === 'armL')) continue;
        const key = `${id}-${slot}-empty`;
        models[key] = compact(buildModel(key, { ...fit, slots: {} }), `slot_${slot}`);
      }
    }
    // Each compact donor has its own attachment pivot and animation channels.
    // Share it across all carriers. Keep both versions of the rear boom so a
    // lone right payload leaves the left side free for the cassette.
    function receiver(slot, item, left = false) {
      const key = `mount-${slot}-${item ? item.id + '-' + item.stage : 'empty'}${left ? '-left' : ''}`;
      const slots = left ? { shR: ready.rocket.slots.shR } : {};
      if (item) slots[slot] = item;
      models[key] = compact(buildModel(key, { ...receiverHost, slots }), 'slot_' + slot);
    }
    for (const slot of ['shL','shR','chest','back']) {
      receiver(slot, null);
      if (slot === 'back') receiver(slot, null, true);
      const weapons = slot === 'back' ? ['nanites','mines'] : WORKSHOP_ALLOWED[slot];
      for (const id of weapons) for (const stage of [1,2,3]) {
        receiver(slot, { id, stage });
        if (slot === 'back') receiver(slot, { id, stage }, true);
      }
    }
    if (mode === 'mounts') return { pitch: VIEW_PITCH.front, light: LIGHT, projectionCenter: ZC, models };
  }
  if (mode !== 'heads' && mode !== 'drives') {
    // Both wrist profiles are swappable. Bake one arm at a time so the
    // opposite hand never imposes the preset's duplicate-weapon restriction.
    for (const slot of ['armL', 'armR']) {
      const options = slot === 'armL' ? [null, ...WORKSHOP_ALLOWED.armL] : ['cannon', 'beltgun'];
      for (const weapon of options) {
        for (const stage of weapon ? [1, 2, 3] : [1]) {
          if (sawsOnly && weapon !== 'saw') continue;
          const preset = ready.tank.slots[slot];
          if (slot === 'armR' && weapon === preset.id && stage === preset.stage) continue;
          const key = weapon ? `tank-${slot}-${weapon}-${stage}` : `tank-${slot}-empty`;
          const slots = { [slot]: weapon ? { id: weapon, stage } : null };
          models[key] = compact(buildModel(key, { ...ready.tank, slots }), `slot_${slot}`);
        }
      }
    }
  }
  if (mode === 'all' || mode === 'drives') {
    for (const donor of Object.values(ready)) {
      const legs = donor.parts.legs;
      const key = `rocket-part_legs-${legs.branch ?? 'base'}-${legs.rank}-${legs.finish}`;
      const fit = { ...ready.rocket, parts: { ...ready.rocket.parts, legs } };
      models[key] = compact(buildModel(key, fit), 'part_legs');
    }
  }

  if (mode === 'drives') return { pitch: VIEW_PITCH.front, light: LIGHT, projectionCenter: ZC, models };
  // Every donor of a given helmet uses the same graphite finish.
  if (mode !== 'chassis' && mode !== 'reactors') {
    const prototypes = new Map(Object.values(ready).map(fit => [fit.base, fit]));
    for (const [robot, fit] of prototypes) {
      for (const branch of [null, 'A', 'B', 'C', 'E']) {
        for (const rank of branch ? [3, 4, 5] : [0, 1, 2]) {
          const key = `head-${robot}-${branch ?? 'base'}-${rank}`;
          const parts = { ...fit.parts, head: { rank, branch, finish: fit.parts.head.finish } };
          models[key] = compact(buildModel(key, { ...fit, parts, slots: {} }), 'part_head');
        }
      }
    }
  }
  if (mode !== 'heads') {
    for (const [carrier, fit] of Object.entries(fits)) {
      for (const [donor, source] of Object.entries(ready)) {
        if (fit.parts.core.finish !== donor) {
          const key = `core-${carrier}-${donor}`;
          const parts = { ...fit.parts, core: source.parts.core };
          models[key] = compact(buildModel(key, { ...fit, parts }), 'part_core', torsoSeats);
        }
        if (mode !== 'reactors' && fit.parts.arms.finish !== donor) {
          const key = `arms-${carrier}-${donor}`;
          const parts = { ...fit.parts, arms: source.parts.arms };
          const build = buildModel(key, { ...fit, parts });
          for (const slot of ['armL', 'armR']) models[`${key}-${slot}`] = compact(build, `slot_${slot}`);
        }
      }
    }
  }

  return { pitch: VIEW_PITCH.front, light: LIGHT, projectionCenter: ZC,
    models };
}

// A compact part with no local animation follows the seat on its host.
// Ignore only the tiny round-off from projecting rounded unit vectors.
function omitRigidCycle(model) {
  const parts = Object.values(model.components);
  if (parts.length !== 1 || model.snakeLinks?.length) return;
  const anchor = parts[0].anchor;
  const rest = model.idle;
  const close = (values, reference) => values.length === reference.length &&
    values.every((value, i) => Math.abs(value - reference[i]) < .003);
  const rigid = model.walk.every(frame => {
    const shift = rest.sockets[anchor]?.map((v, i) => frame.sockets[anchor][i] - v) || [0, 0, 0];
    const fixed = (p, q) => p.every((value, i) => Math.abs(value - q[i] - shift[i]) < .003);
    return frame.vertices.every((p, i) => fixed(p, rest.vertices[i])) &&
      Object.entries(rest.sockets).every(([name, p]) => fixed(frame.sockets[name], p)) &&
      close(frame.decalAlpha, rest.decalAlpha) && close(frame.decalRadius, rest.decalRadius);
  });
  if (rigid) model.walk = [];
}

async function run() {
  await withLiveHeroExportPage(async page => {
    const mode = process.argv.includes('--run') ? 'run' : process.argv.includes('--modules') ? 'modules' : process.argv.includes('--mounts') ? 'mounts'
      : process.argv.includes('--core-ranks') ? 'core-ranks'
      : process.argv.includes('--heads') ? 'heads' : process.argv.includes('--chassis') ? 'chassis' : 'all';
    const filename = 'LiveMixedHeroMesh.json';
    const contents = JSON.stringify({
      data: [{ filename, idiom: 'universal' }], info: { author: 'xcode', version: 1 },
    }, null, 2) + '\n';
    async function writeBatch(request) {
      const { pitch, light, projectionCenter, models } = await page.evaluate(exportMixedModels, request);
      let written = 0;
      for (const [id, { canvas, lift, model }] of Object.entries(models)) {
        if (request.sawsOnly && !id.includes('-saw-')) continue;
        if (process.argv.includes('--drives') && !model.components.part_legs) continue;
        if (process.argv.includes('--coolers') && !model.components.part_back?.actuators?.packWheel) continue;
        if (process.argv.includes('--reactors') && !model.components.part_core && !id.includes('trim-base')) continue;
        written++;
        omitRigidCycle(model);
        const output = path.join(catalog, `LiveMixedHeroMesh-${id}.dataset`);
        fs.mkdirSync(output, { recursive: true });
        fs.writeFileSync(path.join(output, filename), JSON.stringify({ pitch, light, projectionCenter, canvas, lift, model }));
        fs.writeFileSync(path.join(output, 'Contents.json'), contents);
      }
      return written;
    }
    let count = 0;
    if (process.argv.includes('--saws')) {
      // The torso-aware tank donors are still used by older workbench builds.
      for (const carrier of ['armL','armR']) {
        count += await writeBatch({ mode: 'modules', carrier, sawsOnly: true });
      }
      count += await writeBatch({ mode: 'tank-saws', sawsOnly: true });
      return console.log('Exported ' + count + ' fitted rotary saws');
    }
    if (process.argv.includes('--coolers')) {
      for (const carrier of ['base-iskra','base-goliath']) {
        count += await writeBatch({ mode:'run',carrier });
      }
      return console.log('Exported ' + count + ' starter coolers');
    }
    if (process.argv.includes('--reactors')) {
      const sources = await page.evaluate(() => [
        ...ROBOTS.map(r => 'base-' + r.id), 'finishes', 'trim',
        ...Object.keys(WORKSHOP_PARTS.core).map(b => 'core-' + b),
      ]);
      for (const carrier of sources) count += await writeBatch({ mode: 'run', carrier });
      count += await writeBatch({ mode: 'reactors' });
      const hosts = await page.evaluate(() => [...WORKSHOP_READY_BUILDS.map(b => b.id), 'bastion-snake']);
      for (const carrier of hosts) count += await writeBatch({ mode:'core-ranks', carrier });
      return console.log('Exported ' + count + ' powered hulls');
    }
    if (process.argv.includes('--drives')) {
      const sources = await page.evaluate(() => [
        ...ROBOTS.map(r => 'base-' + r.id), 'finishes',
        ...Object.keys(WORKSHOP_PARTS.legs).map(b => 'legs-' + b),
      ]);
      for (const carrier of sources) count += await writeBatch({ mode: 'run', carrier });
      count += await writeBatch({ mode: 'drives' });
      return console.log('Exported ' + count + ' drive and carrier datasets');
    }
    if (mode === 'heads') {
      // The battle's neutral carriers own their rank-zero helmet. Higher ranks,
      // including variants, arrive as separate donors. Keep both sets in sync.
      const sources = await page.evaluate(() => [
        ...ROBOTS.map(r => 'base-' + r.id), ...Object.keys(WORKSHOP_PARTS.head).map(b => 'head-' + b),
      ]);
      for (const carrier of sources) {
        count += await writeBatch({ mode: 'run', carrier, headsOnly: true });
      }
    }
    if (mode === 'run' || mode === 'all') {
      const sources = await page.evaluate(() => [
        ...ROBOTS.map(r => 'base-' + r.id), 'finishes', 'trim',
        ...PART_ORDER.flatMap(p => Object.keys(WORKSHOP_PARTS[p]).map(branch => p + '-' + branch)),
      ]);
      for (const carrier of sources) {
        if (mode === 'run' && process.env.ISKRA_ONLY_PART && !carrier.startsWith(process.env.ISKRA_ONLY_PART)) continue;
        count += await writeBatch({ mode: 'run', carrier });
      }
      if (mode === 'run') return console.log('Exported ' + count + ' live campaign rigs and parts');
    }
    if (mode === 'modules' || mode === 'all') {
      const slots = await page.evaluate(() => [...SLOTS]);
      for (const carrier of slots) {
        if (mode === 'modules' && process.env.ISKRA_ONLY_SLOT && process.env.ISKRA_ONLY_SLOT !== carrier) continue;
        count += await writeBatch({ mode: 'modules', carrier });
      }
    }
    if (mode !== 'core-ranks' && mode !== 'modules') count += await writeBatch({ mode });
    if (mode !== 'heads' && mode !== 'mounts' && mode !== 'modules') {
      // Only hold one carrier's new donors across the Playwright boundary at a time.
      const carriers = await page.evaluate(() => [...WORKSHOP_READY_BUILDS.map(b => b.id), 'bastion-snake']);
      for (const carrier of carriers) count += await writeBatch({ mode: 'core-ranks', carrier });
    }
    console.log(`Exported ${count} live mixed workshop rigs to ${catalog}`);
  });
}

if (require.main === module) run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
