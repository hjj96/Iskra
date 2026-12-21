#!/usr/bin/env node
'use strict';

const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');

const web = path.resolve(__dirname, '../../iskra');
const catalog = process.env.ISKRA_LIVE_ENEMY_MESH_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');

// Run after loading the game's renderer scripts. Keep each mesh in the local coordinates
// of its web authoring rig so SpriteKit can draw it from any heading.
function exportLiveEnemyMesh() {
  const pitch = VIEW_PITCH.front;
  const heading = -Math.PI / 2;
  const rounded = value => Math.round(value * 10000) / 10000;
  const point = values => values.map(rounded);

  // Ordinary boxes and prisms expose full polygons. Map actual shared
  // vertex pairs once, without welding independent hinges or touching
  // panels. Otherwise every internal seam is painted twice as a silhouette.
  function pairedEdges(faces) {
    const edges = new Map();
    const key = (i,j) => i < j ? i+','+j : j+','+i;
    for (const [index,f] of faces.entries()) {
      for (let i=0;i<f.v.length;i++) {
        const name = key(f.v[i],f.v[(i+1)%f.v.length]);
        if (!edges.has(name)) edges.set(name,[]);
        edges.get(name).push(index);
      }
    }
    return (a,b,owner) => {
      const pair = edges.get(key(a,b));
      if (pair?.length !== 2) return -1;
      return pair[0] === owner ? pair[1] : pair[0];
    };
  }

  function edgeTriples(face, faceIndices, adjacent) {
    const index = faceIndices.get(face.index);
    if (!face.edges) {
      return face.v.flatMap((vertex, offset) => {
        const b = face.v[(offset+1)%face.v.length];
        return [vertex,b,adjacent(vertex,b,index)];
      });
    }
    return [...face.edges.flatMap(([a,b]) => [a,b,adjacent(a,b,index)]),
            ...face.cond.flatMap(([a,b,other]) => {
              const next = faceIndices.get(other.index);
              return [a,b,next === undefined ? -1 : -next-3];
            })];
  }

  function listDecals(mesh, faceIndices, projectionCenter) {
    const attached = mesh.F.filter(face => !face.hid && !face.nodec).flatMap(face =>
      (face.dec || []).map(decal => ({ decal, face: faceIndices.get(face.index) })));
    const center = ((mesh.lift || 0) + projectionCenter) * Math.sin(pitch);
    const free = mesh.O.filter(decal => !decal.hid).map(decal => {
      const ref = decal.c || decal.p || decal.a;
      const depth = ref ? -ref[1] * Math.cos(pitch) + ref[2] * Math.sin(pitch) : 0;
      const under = decal.under || (decal.k === 'ring' || decal.auto) && depth < center;
      return { decal, face: under ? -2 : -1 };
    });
    return [...attached, ...free];
  }

  function decalPoints(decal) {
    switch (decal.k) {
    case 'line': return [decal.a, decal.b];
    case 'flame': return [decal.p,decal.q];
    case 'glow': return [decal.p];
    case 'inlay':
    case 'ring': return decal.pts;
    default: throw new Error(`Unsupported live enemy decal ${decal.k}`);
    }
  }

  // Three authored patrol frames. Movement and the opening are independent
  // tracks so a stagger can reveal the drive without restarting a wheel.
  function patrol(id) {
    const lamp = (m, x, y, z, width, tint) => {
      const visor = m.box(x - width / 2, y - 1.3, z - 1.03, x + width / 2, y, z + 1.03, 'r');
      m.line(visor[3], x - width * .39, y + .06, z, x + width * .39, y + .06, z, tint, 1.26, 1);
      m.glow(visor[3], x, y + .1, z, width * .96, tint, .77);
      m.glow(visor[3], x, y + .1, z, 1.85, '#fffdf5', .99);
    };
    const plate = (m, side, outline, bottom, top, tone) => {
      const rim = outline.map(([x, y]) => [x * side, y]);
      m.prism(side < 0 ? rim.reverse() : rim, bottom, top, 'z', tone);
    };
    if (id === 'ram') return { radius: 20, center: 9, accent: '#ff9041', period: .74,
      build(m, p, move, open) {
        const lift = Math.sin(p * 2) * move * .57;
        for (const s of [-1, 1]) {
          for (const h of [-1, 1]) {
            const step = p + (s === h ? 0 : Math.PI);
            const toe = [s * 15, h * 9 + Math.cos(step) * move * 4, move * 3 * Math.max(0, Math.sin(step))];
            m.strut([s * 7, h * 6, 9], [toe[0], toe[1], toe[2] + 4], 3.9, 3.2, 5, 'l', true);
            m.box(toe[0] - 3.1, toe[1] - 3, toe[2], toe[0] + 3.1, toe[1] + 4, toe[2] + 3.6, 'd');
          }
        }
        m.push(); m.t(0, 0, lift);
        m.cyl(13, 11, 5, 15, 8, 'm', true);
        m.cyl(6.7, 5, 15, 17.5, 8, 'd', true);
        m.cyl(4.2, 3.2, 17.5, 18.7, 8, 'a', true);
        m.glow(null, 0, 0, 19, 9, '#ffb452', .34 + open * .6).auto = true;
        m.box(-6.3, 5, 9, 6.3, 14, 16, 'l');
        // A nested bearing shows the power cell during the recovery.
        m.push();m.t(0,0,18.55+open*1.65);
        m.cyl(2.61,2.1,-.38,1.08,8,'d',true);
        const ring=m.cyl(1.73,1.51,1.07,1.39,8,'a',true);
        m.glow(ring.cap1,0,0,1.4,2.87,'#fff2b1',.94);
        m.mark('vent', 0, 0, 1.53);
        m.pop();
        lamp(m, 0, 14.6, 12.9, 9.2, '#fff4bd');
        for (const s of [-1, 1]) {
          m.push(); m.t(10 * s, -5, .2); m.rz(-s * .52 * open); m.t(-10 * s, 5, 0);
          plate(m, s, [[3, -11], [14, -14], [20, -7], [19, 4], [9, 13], [4, 8]], 10, 18, 'p');
          m.mark(s < 0 ? 'exhaustL' : 'exhaustR', s * 10, -13.1, 13.1);
          // Armored horns share their rear pivot with the chamfered plough.
          plate(m, s, [[6, 9], [19, 1], [21, 8], [12, 21], [6, 18]], 6, 14.5, 'l');
          plate(m, s, [[9, 12], [20, 4], [20, 8], [12, 20], [9, 18]], 14.5, 15.9, 'a');
          m.pop();
        }
        m.pop();
      }
    };
    if (id === 'fork') return { radius: 17, center: 11, accent: '#ff668b', period: .64,
      build(m, p, move, open) {
        for (const s of [-1, 1]) {
          const knee = [s * 10, 2 + s * 3 * move * Math.cos(p), 9 + move * Math.abs(Math.sin(p))];
          const toe = [s * 11, s * 6 * move * Math.cos(p), 2 + move * Math.max(0, s * Math.sin(p)) * 4.2];
          leg2(m, [s * 3, 0, 14], knee, toe, 3.8, 2.4, 'l');
          m.box(toe[0] - 3, toe[1] - 4.1, toe[2] - 2, toe[0] + 3, toe[1] + 5.2, toe[2] + 1.8, 'd');
        }
        m.push(); m.t(0, 0, Math.cos(p * 2) * .79 * move);
        m.cyl(5.2, 8.5, 9.6, 18, 6, 'm', true);
        m.cyl(8.5, 5, 18, 23, 6, 'p', true);
        m.strut([-13, 0, 16], [13, 0, 16], 3.4, 3.4, 6, 'd', true);
        lamp(m, 0, 7.7, 18.5, 8, '#ff9384');
        m.mark('vent', 0, 0, 23.12);
        m.cyl(3.1, 2.4, 22.97, 23.13, 6, 'd', true);
        for (const s of [-1, 1]) {
          // Slide the barrel into the breech to expose the vent after the pair fires.
          m.push(); m.t(s * 13, -open * 5, 0);
          m.prism([[-3.9,-8.7],[-2.25,-11],[2.25,-11],[3.9,-8.7],
                   [3.9,3.8],[2.64,5.1],[-2.64,5.1],[-3.9,3.8]],13,20,'z','p');
          m.box(-2.6, 5, 14, 2.6, 13, 18, 'l');
          m.box(-1.6, -6, 20, 1.6, 1, 21.3, 'a');
          lamp(m, 0, 13.3, 16, 4.5, '#ff5f87');
          m.mark(s < 0 ? 'muzzleL' : 'muzzleR', 0, 13.35, 16);
          m.pop();
          m.push(); m.t(s * 8, -3, 18); m.rx(.43 + open * .71);
          m.prism([[-2,0],[2,0],[1.68,9.12],[-.92,12],[-2,10.26]],-1.87,1.87,'x','l');
          m.pop();
        }
        m.pop();
      }
    };
    return { radius: 16, center: 7.6, accent: '#ff487f', period: 1.24, frames: 24,
      build(m, p, move, open) {
        m.cyl(6.8, 9.7, 1, 6.4, 8, 'd', true);
        m.cyl(9.7, 6.3, 6.4, 11.6, 8, 'l', true);
        m.cyl(5.1, 3.8, 11.6, 14.1 + open * 3, 8, 'a', true);
        lamp(m, 0, 9, 8, 6.6, '#ffe4d8');
        m.push();m.t(0,0,14.1+open*3);
        m.cyl(3.37,3.07,-.04,.8,8,'r',true);
        const lens=m.cyl(2.11,1.91,.73,1.03,8,'a',true);
        m.glow(lens.cap1,0,0,1.04,4.2,'#ffccdf',.94);
        m.mark('vent', 0, 0, 1.12);
        m.pop();
        m.glow(null, 0, 0, 14.4 + open * 3, 10, '#ff603f', .43 + open * .47).auto = true;
        for (let i = 0; i < 3; i++) {
          m.push(); m.rz(i * Math.PI * 2 / 3 + move * p);
          m.strut([0, 6, 6], [0, 15, 6], 2, 2.7, 4, 'd', true);
          // Fire is a delta from the idle mesh. A horizontal delta
          // would push rotating vanes off their constantly changing axes.
          m.t(0, 0, 1.58 * open);
          plate(m, 1, [[-7, 13], [0, 10.1], [8, 12], [11, 16], [0, 18], [-10, 16]], 4, 10.4, 'p');
          plate(m, 1, [[-9, 15], [0, 15], [9, 13], [11, 16], [0, 18], [-10, 16]], 10.4, 11.8, 'a');
          m.pop();
        }
      }
    };
  }

  // Player escorts use the same geometric primitives as the workshop
  // and browser. Mark the emitter in the local rig so shots can originate
  // from the moving crystal or the nose of a banked escort.
  function escort(role) {
    const wing = role === 'pair';
    const halo = role === 'halo';
    const fury = role === 'wasp';
    const accent = fury ? '#ffdd86' : '#78f6df';
    // Sample the miniature at near-Retina density. Its larger authoring
    // radius is divided out by the live mesh fit, leaving the hit size
    // intact and keeping the fine creases inside the dark wing panels.
    const density = wing ? 1.93 : halo ? 1.51 : 1.43;
    return {
      radius: 8*density, center: density*(wing ? 1.1:3.8), period: .74, frames: 8, accent, escort:true,
      build(m, phase, move, open) {
        const bob = Math.sin(phase)*move;
        m.push();
        m.sc(density,density,density);
        m.t(0,0,bob*.32);
        if (wing) {
          m.ry(bob*.145);
          escortDroneMesh(m,accent);
          m.glow(null,0,3.55,1.33,1.88+open*1.35,'#cffffc',.62+open*.3);
          m.glow(null,0,-2.95,.89,2.4+.22*bob,accent,.64);
          m.mark('outlet',0,4.52,1.24);
          m.mark('engine',0,-2.8,.82);
        } else {
          m.rx(bob*.055);
          m.push();
          m.rz(Math.PI/2);
          droneMesh(m,0,1,halo,accent);
          m.pop();
          // Short illuminated perimeter and an armoured flank. Keep the
          // silhouette small enough for two contra-rotating rings.
          if (!halo) m.line(null,-1.5,-.5,5.54,1.5,-.5,5.54,accent,.60,.77);
          if (fury) {
            for (const sign of [-1,1]) {
              const rim = [[3.5,1.9],[5.3,-1.2],[4.8,-5.7],[2.5,-1.8]].map(([x,y])=>[x*sign,y]);
              m.prism(sign<0?rim:rim.reverse(),2.9,3.79,'z','l');
            }
          }
          m.glow(null,0,-1.45,3.35,2.4+0.4*bob,accent,.42);
          m.mark('outlet',0,halo?0:4.5,halo?6.4:3.8);
          m.mark('engine',0,-3.9,3.6);
        }
        m.pop();
      }
    };
  }

  // A socket belongs to the load-bearing deck, not the highest point (a
  // charger's horn, for example). Its second pin carries pitch and size.
  // The axes match the authoring transforms in enemy3d.js. A dive or a
  // crouch moves the kit along with the chest rather than above the sprite.
  function officerSeat(m, id, r, phase, pose) {
    const seats = {
      bug: [-.13,.91,.84], tank: [-.06,.98,1.08], kami: [0,2.13,.74],
      gunner: [-.03,1.72,.95], charger: [-.15,1.07,.89], splitter: [0,1.31,.91],
      mini: [0,.83,.72], shielder: [-.26,1.52,.72], medic: [0,1.59,.77],
      blinker: [-.22,1.59+Math.sin(phase*TAU)*.08,.72], eater: [-.32,1.24,.90],
      spitter: [-.38,1.49,.78], egg: [0,1.59,.72], nest: [0,.94,.85],
      wingdrone: [-.12,.21,.76], saucer: [0,.44,.82]
    };
    if (!seats[id]) throw new Error('No officer rail for '+id);
    const [y,z,size] = seats[id];
    m.push();
    if (id === 'charger') {
      if (pose === 'wind') { m.t(0, .3*r, .5*r); m.rx(-.24); m.t(0, -.3*r, -.62*r); }
      if (pose === 'dash') { m.t(0, 0, .06*r); m.rx(-.08); }
    } else if (id === 'wingdrone' || id === 'saucer') {
      const wind = pose === 'windup', strike = pose === 'strike';
      const drone = id === 'wingdrone';
      const height = drone ? (strike ? 15 : wind ? 20 : 17.5) : (strike ? 27 : 30);
      m.t(0,0,height+Math.cos(phase*TAU)*(drone ? .60 : .65));
      m.rx(drone ? (strike ? .21 : wind ? -.13 : 0) : strike ? .14 : wind ? -.10 : 0);
    }
    m.anchor('officerBase',0,r*y,r*z,0,1,0);
    m.anchor('officerRail',0,r*(y+size),r*z,0,1,0);
    m.pop();
  }

  // One compatible casting of each kind. As with the player's shoulders
  // these are fused in local 3D space before projection. All maps reuse
  // the same five small sets of faces and the same mounting interface.
  function officer(kind) {
    const accents = { captain:'#ffd176', armored:'#b1e6ff', overclock:'#ff6e62',
                      brood:'#d398ff', volatile:'#ffb048' };
    const tint = accents[kind];
    const sides = [-1,1];
    const plate = (m,side,outline,low,high,tone) => {
      const p=outline.map(([x,y])=>[x*side,y]);
      return m.prism(side < 0 ? p.reverse() : p,low,high,'z',tone);
    };
    return { accessory:true, radius:16, center:2, accent:tint, period:.85, frames:12,
      build(m,p,drive,open) {
        const rise = Math.sin(p)*drive;
        m.cyl(6.7,5.5,-2.8,1.08,6,'d',true);
        m.anchor('officerStem',0,0,0,0,1,0);
        const lit = (face,x,y,z,k,a) => {
          m.glow(face,x,y,z,k,tint,a);
          m.glow(face,x,y,z,k*.29,'#fff7e2',Math.min(1,a+.15));
        };
        if (kind === 'captain') {
          const vane=m.prism([[0,-1.7],[8.95,-7.1],[8.95,-.94],[0,6.3],[-8.95,-.94],[-8.95,-7.1]],.41,4.25,'z','p');
          for (const s of sides) m.line(vane.t,0,3.15,4.31,s*7.7,-3.1,4.31,tint,1.68,.97);
          lit(vane.t,0,3.15,4.32,5.5,.48+.14*rise);
        } else if (kind === 'armored') {
          // A beam supports both glacis plates. At 55% hull the locks release.
          m.box(-9.8,-2.8,-.52,9.8,2.8,1.26,'l');
          m.cyl(3.65,3.15,.85,3.3+open*2.7,6,'d',true);
          const latch=m.cyl(3.15,2.1,3.3+open*2.7,3.96+open*2.8,6,'a',true);
          lit(latch.cap1,0,0,4.02+open*2.8,3.5+open*6,.25+.75*open);
          for (const s of sides) {
            m.push();m.t((9.6+open*1.1)*s,0,.81-open*1.55);m.ry((.17+open*.82)*s);
            const c=plate(m,s,[[-7.4,-7.8],[3.3,-8.8],[7.3,-5.6],[7.3,5.3],[2.5,8.7],[-7.4,6.6]],-1.6,3.45,'p');
            c.s[s>0 ? 2:1].tone='a';
            m.line(c.t,-4.8*s,-5.67,3.57,-4.8*s,4.94,3.57,tint,1.10,.88-.48*open);
            m.pop();
          }
        } else if (kind === 'overclock') {
          m.box(-7.3,-1.95,.3,7.3,1.95,2.15,'p');
          for (const s of sides) {
            m.push();m.t(6*s,0,1.8);m.rz(s*.22);m.rx(-.25);
            m.barrel(3.35,2.45,-7,4.3,6,'p',true);
            m.barrel(3.05,3.35,-8.5,-6.92,6,'d',true);
            m.barrel(1.91,2.45,4.2,4.89,6,'a',true);
            m.barrel(1.74,2.36,-9.6,-8.4,6,'a',true);
            const l=14.9+Math.sin(2*p+s)*drive*2.8;
            const fire=m.flame(0,-8.7,0,0,-1,0,l,2.2,'#ff5428');
            fire.under=false;fire.al=.89;
            lit(null,0,-9.6,0,6.25,.78);
            m.pop();
          }
        } else if (kind === 'brood') {
          m.box(-8.8,-2.1,.15,8.8,2.1,1.74,'l');
          for (let i=-1;i<=1;i++) {
            const swivel=.5+.5*drive*Math.sin(p+i*2.08);
            m.push();m.t(i*7.1,0,1.3);m.ry(.27*i);
            const h=(i===0?8.1:5.7)+.85*swivel+3.45*open;
            m.cyl(2.65,3.75,0,h-2.85,5,'p',true);
            m.cyl(3.8,2.35,h-2.85,h,5,'d',true);
            const lens=m.cyl(2.21,1.61,h,h+.86,5,'a',true);
            lit(lens.cap1,0,0,h+.89,5.65+3.5*open,.48+.24*swivel+.26*open);
            m.pop();
          }
        } else {
          m.cyl(4.32,5.4,.74,2.28,8,'d');
          m.cyl(3.4,4.7,2.2,5.8,6,'a');
          m.cyl(4.7,2.8,5.8,9.3,6,'a');
          for (let i=0;i<3;i++) {
            m.push();m.rz(i*TAU/3+.52);
            m.strut([0,4.45,1.16],[0,6.6,7.2+rise],1.58,1.05,4,'l',true);
            m.pop();
          }
          lit(null,0,0,8.32,8.3+1.2*rise+3.85*open,.48+.16*rise+.29*open);
        }
      }
    };
  }

  function buildAsset(id, sector, pose, patrolRig = null) {
    const definition = ENEMIES[id];
    const source = patrolRig || EM[id];
    const referenceRadius = patrolRig ? patrolRig.radius : definition.r;
    const projectionCenter = patrolRig ? patrolRig.center : eModelDim(id).zc;
    // Keep the map alloy in secondary surfaces. The active tank, paired
    // gun and rotor each have a recognisable face even on another sector.
    const sectorPal = sector.pal;
    const accent = patrolRig ? patrolRig.accent : definition.acc;
    const pigments = {
      ram:   ['#ff9551','#a94627','#ffb96d','#521e29'],
      fork:  ['#ff556c','#b72d4b','#ff9ba5','#501b3c'],
      rotor: ['#ff677d','#802956','#ff9eae','#4d2044'],
      pair: ['#cdf4ff','#365575','#70ffe2','#1b3652'],
      orbiter: ['#52ebc6','#396e73','#defffd','#154559'],
      halo: ['#8ad6cd','#375976','#d8fffb','#16304e'],
      wasp: ['#ffcf68','#846540','#fff5cd','#65512e']
    };
    const [seam,face,rim,inner] = patrolRig?.accessory
      ? [mixHex(accent,'#ffffff',.11),mixHex(accent,'#4d2335',.58),mixHex(accent,'#ffffff',.49),'#281f36']
      : patrolRig ? pigments[id] :
      [mixHex(sectorPal.enemy,'#ff424a',.54),
       mixHex(sectorPal.enemyPanel || sectorPal.enemy,'#9b2137',.68),
       mixHex(sectorPal.enemyL,'#ff95a1',.54),mixHex(sectorPal.enemyD,'#381e32',.47)];
    const base=enemyPal({...sectorPal,enemy:seam,enemyL:rim,enemyD:inner,enemyPanel:face},accent,false);
    const arm = (a,b) => [hexToRgb(a),hexToRgb(b),1];
    const colors = {
      ...base.T, m:arm('#101523','#394155'), l:arm('#1a2336','#606e84'),
      p:arm(mixHex(inner,'#101528',.58),face), d:arm('#050917','#1e2133'),
      ...(patrolRig?.accessory ? {
        a: arm(mixHex(accent,'#5b2338',.52),rim), p:arm(mixHex(face,'#1c1123',.49),face)
      } : {}),
      ...(patrolRig?.escort ? {
        m:arm('#102338',face),l:arm(inner,mixHex(face,rim,.52)),a:arm(face,rim)
      }:{})
    };
    const pal = {...base, FS:fillSteps(colors),ln:seam,ls:mixHex(inner,seam,.40),ag:rim};
    const meshFor = (phase, movement, open = 0) => {
      if (!patrolRig) {
        const base=eModelMesh(id, referenceRadius, heading, { ph: phase, mv: movement, t: 0, pal, pose }, 0);
        officerSeat(base, id, referenceRadius, phase, pose);
        return base;
      }
      const m = new Mesh();
      m.push(); m.mul(m3yaw(heading));
      patrolRig.build(m, TAU * phase, movement, open);
      m.pop();
      return m;
    };
    const idleMesh = meshFor(0, 0);
    // The charger's short, bent legs rotate their linkage faster than the other walkers.
    const stepCount = patrolRig?.frames || (id === 'charger' ? 48 : 12);
    const phaseMeshes = pose === 'walk'
      ? Array.from({ length: stepCount }, (_, index) => meshFor(index / stepCount, 1))
      : [meshFor(0, 1)];
    const visibleFaces = idleMesh.F.filter(face => !face.hid);
    // The live target-lock marker attaches to the same solid as the air-raid body.
    const hullIndex = source.floorShadow ? visibleFaces.find(face => face.tone === 'p')?.pi : undefined;
    if (source.floorShadow && hullIndex === undefined) throw new Error(`${id} is missing the aircraft armor primitive`);
    const faceIndices = new Map(visibleFaces.map((face, index) => [face.index, index]));
    const materials = [], materialIndices = new Map();
    function material(colors) {
      const identity = colors.join('|');
      if (!materialIndices.has(identity)) {
        materialIndices.set(identity, materials.length);
        materials.push(colors);
      }
      return materialIndices.get(identity);
    }
    const adjacent = pairedEdges(visibleFaces);
    const faces = visibleFaces.map(face => {
      const recessed = face.tone === 'd' || face.tone === 'r';
      const contour = face.signalColor || (face.tone === 'a' ? pal.ag : recessed ? pal.ls : pal.ln);
      const tint = face.signalColor ? Array(16).fill(face.signalColor) : pal.FS[face.tone] || pal.FS.m;
      return { indices: face.v, group: 'upper', material: material(tint), contour, crease: contour,
        edges: edgeTriples(face, faceIndices, adjacent) };
    });
    const referenceDecals = listDecals(idleMesh, faceIndices, projectionCenter);
    let nextPoint = idleMesh.V.length;
    const decals = referenceDecals.map(({ decal, face }) => {
      const entry = {
        kind: decal.k, face, group: 'upper', color: decal.col || '#ffffff',
        points: decalPoints(decal).map(() => nextPoint++),
        alpha: decal.al ?? decal.reveal ?? 1, width: decal.w || 0,
        radius: decal.r || (decal.k === 'flame' ? decal.w : 0),
      };
      if (face < 0 && decal.k === 'glow' && decal.auto && !decal.under) entry.automaticDepth = true;
      return entry;
    });

    function frame(mesh) {
      if (mesh.V.length !== idleMesh.V.length || mesh.F.length !== idleMesh.F.length || mesh.F.some((face, index) => {
        const base = idleMesh.F[index];
        return Boolean(face.hid) !== Boolean(base.hid) || face.tone !== base.tone || face.signalColor !== base.signalColor ||
          face.v.length !== base.v.length || face.v.some((vertex, offset) => vertex !== base.v[offset]);
      })) throw new Error(`${sector.id}/${id}/${pose} changes face topology or materials between sampled poses`);

      const entries = listDecals(mesh, faceIndices, projectionCenter);
      if (entries.length !== decals.length) throw new Error(`${sector.id}/${id}/${pose} changes decal count`);
      const vertices = mesh.V.map(point), decalAlpha = [], decalRadius = [];
      for (const [index, { decal, face }] of entries.entries()) {
        const base = referenceDecals[index];
        const points = decalPoints(decal);
        // An automatic decal may cross the camera plane as the rig moves. The owning face, if any,
        // and its shape still have to match the base frame for interpolation.
        if (decal.k !== base.decal.k || decal.col !== base.decal.col || points.length !== decals[index].points.length ||
            ((face >= 0 || base.face >= 0) && face !== base.face)) {
          throw new Error(`${sector.id}/${id}/${pose} changes decal topology or materials at ${index}`);
        }
        vertices.push(...points.map(point));
        decalAlpha.push(rounded(decal.al ?? decal.reveal ?? 1));
        decalRadius.push(rounded(decal.r || (decal.k === 'flame' ? decal.w : 0)));
      }
      const sockets = Object.fromEntries(Object.entries(mesh.anchors).map(([name, anchor]) => [name, point(anchor.p)]));
      if (patrolRig && !patrolRig.accessory) {
        // Mechanical joint marks live in pa. Projectile launch anchors use a
        // different table. Check every pose, including the open armour.
        const keys = patrolRig.escort ? ['outlet','engine'] : id === 'ram' ? ['vent', 'exhaustL', 'exhaustR'] :
          id === 'fork' ? ['vent', 'muzzleL', 'muzzleR'] : ['vent'];
        for (const key of keys) {
          const pin = mesh.pa[key];
          if (!pin || pin.length !== 3 || !pin.every(Number.isFinite)) {
            throw new Error(`Missing patrol joint ${id}/${key}`);
          }
          sockets[key] = point(pin);
        }
      }
      if (hullIndex !== undefined) sockets.hull = point(mesh.prims[hullIndex].c);
      return { vertices, sockets, decalAlpha, decalRadius };
    }

    const idle = frame(idleMesh);
    return { pitch, light: LIGHT, referenceRadius, framePeriod: patrolRig?.period || source.frames / source.fps,
      floorShadow: Boolean(source.floorShadow), projectionCenter,
      model: { scale: 1, materials, faces, decals, idle, walk: phaseMeshes.map(frame), fire: patrolRig ? frame(meshFor(0, 0, 1)) : idle } };
  }

  const assets = {};
  for (const entry of SECTORS) {
    const sector = campaignSector(entry);
    for (const [id, source] of Object.entries(EM)) {
      if (ENEMIES[id].prop) continue;
      for (const pose of source.poses || ['walk']) {
        // The native simulation has no nest-opening presentation state yet.
        if (id === 'nest' && pose === 'open') continue;
        const name = `${sector.id}-${id}${pose === 'walk' ? '' : `-${pose}`}`;
        assets[name] = buildAsset(id, sector, pose);
      }
    }
  }
  for (const kind of ['captain','armored','overclock','brood','volatile']) {
    assets['kit-' + kind] = buildAsset(kind, campaignSector(SECTORS[0]), 'walk', officer(kind));
  }
  for (const role of ['ram', 'fork', 'rotor']) {
    // Team signals have the same colors on every map.
    assets['vanguard-' + role] = buildAsset(role, campaignSector(SECTORS[0]), 'walk', patrol(role));
  }
  for (const role of ['pair','orbiter','halo','wasp']) {
    assets['escort-' + role] = buildAsset(role, campaignSector(SECTORS[0]), 'walk', escort(role));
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
    const assets = await page.evaluate(exportLiveEnemyMesh);
    const filename = 'LiveEnemyMesh.json';
    const contents = JSON.stringify({
      data: [{ filename, idiom: 'universal' }], info: { author: 'xcode', version: 1 },
    }, null, 2) + '\n';
    for (const [key, asset] of Object.entries(assets)) {
      const output = path.join(catalog, `LiveEnemyMesh-${key}.dataset`);
      fs.mkdirSync(output, { recursive: true });
      fs.writeFileSync(path.join(output, filename), JSON.stringify(asset));
      fs.writeFileSync(path.join(output, 'Contents.json'), contents);
    }
    console.log(`Exported ${Object.keys(assets).length} live enemy meshes to ${catalog}`);
  } finally {
    await browser.close();
  }
}

if (require.main === module) run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});

module.exports = { exportLiveEnemyMesh };
