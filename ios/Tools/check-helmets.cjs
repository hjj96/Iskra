#!/usr/bin/env node
'use strict';
// Check the solids the app will read, including the compact, interchangeable
// donors. Tolerance covers positions quantized to 0.0001 rig units on export.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');

const catalog = process.env.ISKRA_LIVE_MESH_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');
const robots = ['iskra','goliath','pepel','razryad','osa','omega'];
const ready = {
  tank: 'goliath-A-3', rocket: 'iskra-C-3', snake: 'iskra-B-3', fire: 'pepel-A-3',
  pulse: 'razryad-C-3', speed: 'osa-A-3', 'bastion-snake': 'goliath-A-3',
};
const branches = ['A','B','C','D','E','F'];
const variants = ['reach','armored','false-command'];
const all = new Set(Object.keys(ready));
const sub = (a,b) => a.map((x,i) => x-b[i]);
const add = (a,b,t) => a.map((x,i) => x+t*b[i]);
const dot = (a,b) => a.reduce((r,x,i) => r+x*b[i],0);
const norm = a => Math.hypot(...a);
const cross = (a,b) => a.map((_,i) => a[(i+1)%3]*b[(i+2)%3] - a[(i+2)%3]*b[(i+1)%3]);
const unit = a => a.map(x => x/norm(a));
const near = (a,b) => norm(sub(a,b)) < .001;
let samples = 0;
const signatures = new Map();

// The neck can turn independently of a payload. A radial envelope bounds
// the whole cap (including each moving receiver) over every possible yaw.
let helmetRadius = 0;
function measureHelmet(g,part) {
  const {vertices,sockets} = g.idle;
  const radius = p => Math.hypot(p[0]-sockets.neck[0],p[1]-sockets.neck[1]);
  for (const i of part.faces) for (const j of g.faces[i].indices) {
    helmetRadius = Math.max(helmetRadius,radius(vertices[j]));
  }
  for (const i of part.decals) {
    const d = g.decals[i];
    if (d.role !== 'hackerBlade') continue;
    const cap = g.faces[d.face].indices;
    const pin = sockets[d.phase < 0 ? 'hackerHingeL' : 'hackerHingeR'];
    const cos = Math.cos(d.phase), sin = Math.sin(d.phase);
    for (const face of part.faces.map(i => g.faces[i])) {
      if (!face.indices.some(j => cap.includes(j))) continue;
      for (const j of face.indices) {
        const [x,y,z] = sub(vertices[j],pin);
        const open = [pin[0]+x*cos+z*sin,pin[1]+y];
        helmetRadius = Math.max(helmetRadius,radius(open));
      }
    }
  }
}

// Test the narrowest chassis. Project every edge onto the deck and find the
// nearest point, including points between vertices. The sampling error is
// bounded by the largest radius about the mount times half the angular step.
function checkShoulders() {
  const read = name => JSON.parse(fs.readFileSync(path.join(catalog,name,'LiveMixedHeroMesh.json'))).model;
  const seats = read('LiveMixedHeroMesh-run-base-iskra.dataset').idle.sockets;
  const mounts = fs.readdirSync(catalog).filter(name => /^LiveMixedHeroMesh-mount-sh[LR]-.*\.dataset$/.test(name));
  const required = helmetRadius + .20;
  const step = .01;
  let nearest = Infinity;
  for (const name of mounts) {
    const slot = name.includes('mount-shL-') ? 'shL' : 'shR';
    const direction = slot === 'shL' ? 1 : -1;
    const seat = 'bearing_'+slot, pivot = 'socket_'+slot;
    const g = read(name);
    for (const frame of [g.idle,g.fire,...g.weaponRecoil.map(track=>track.frame)]) {
      const pin = frame.sockets[pivot];
      const [px,py] = add(sub(seats[seat],seats.neck),sub(pin,frame.sockets[seat]),1);
      const points = frame.vertices.map(v => sub(v,pin));
      for (const f of g.faces) for (let k=0;k<f.indices.length;k++) {
        const [x,y] = points[f.indices[k]];
        const [u,v] = points[f.indices[(k+1)%f.indices.length]];
        const r = Math.max(Math.hypot(x,y),Math.hypot(u,v));
        // MountSwivel.advance uses -0.19 inward, +0.31 outward, mirrored.
        if (Math.min(-direction*(x+px),-direction*(u+px)) - r*.31 > Math.max(10,required)) continue;
        for (let j=-19;j<=31;j++) {
          const a = j * step * direction, cs = Math.cos(a), sn = Math.sin(a);
          const ax = px+x*cs-y*sn, ay = py+x*sn+y*cs;
          const dx = (u-x)*cs-(v-y)*sn, dy = (u-x)*sn+(v-y)*cs;
          const t = Math.max(0,Math.min(1,-(ax*dx+ay*dy)/(dx*dx+dy*dy || 1)));
          const distance = Math.hypot(ax+t*dx,ay+t*dy) - r*step/2;
          assert.ok(-direction*ax > 0 && distance >= required,name+' intrudes on the head at '+a);
          nearest = Math.min(nearest,distance);
        }
      }
    }
  }
  assert.ok(mounts.length && isFinite(nearest),'missing shoulder donors');
  console.log(mounts.length+' shoulder donors checked, minimum radial clearance '+(nearest-helmetRadius).toFixed(2));
}

// All helmets have a single U-shaped crown. In every section of
// the casting the corners are at 45 degrees. The eight half-planes
// therefore bound the full opening, including oblique views.
function checkMask(g, part, check) {
  const {sockets: s, vertices: v} = g.idle;
  const local = i => g.faces[part.faces[i]].indices.map(k => v[k]);
  const {jaw, crown} = part.actuators;
  const low = s.helmetChin[2], high = s.helmetBrow[2];
  check(high > low + 1 && s.helmetBrow[1] - s.helmetChin[1] <= .81, 'overhanging brow');
  const top = crown.flatMap(local), bottom = jaw.flatMap(local);
  check(Math.abs(Math.min(...top.map(p=>p[2])) - low) < .001 &&
        Math.abs(Math.max(...bottom.map(p=>p[2])) - low) < .001,
        'crown must continue down to the chin');
  const side = i => local(i).some(p => Math.abs(p[2] - high) < .001)
                 && local(i).some(p => Math.abs(p[2] - low) < .001);
  for (const sign of [-1,1]) {
    check(crown.some(i => side(i) && local(i).every(p => p[0]*sign > 0) &&
      local(i).some(p => Math.abs(p[1]-s.helmetBrow[1]) < .001)), 'disconnected visor cheek');
  }
  // Recover the static optical bench via the one illuminated quad.
  // Its end caps sit inside the moving chin and crown. Sample the actual
  // edge/height intersections, rather than a second copy of the profile.
  const light = part.decals.map(i=>g.decals[i]).find(d=>d.role==='shellLight');
  const bench = new Set(g.faces[light.face].indices);
  // Follow shared vertices, independent of any export order or other
  // helmet accessories, until both ends of this solid are included.
  let previous;
  do {
    previous = bench.size;
    for (const id of part.faces) {
      const corners = g.faces[id].indices;
      if (corners.some(i=>bench.has(i))) corners.forEach(i=>bench.add(i));
    }
  } while (bench.size !== previous);
  const caps = part.faces.map(i=>g.faces[i].indices)
    .filter(corners=>corners.length===8 && corners.every(i=>bench.has(i)))
    .map(corners=>corners.map(i=>v[i])).sort((a,b)=>a[0][2]-b[0][2]);
  check(caps.length === 2, 'missing optical bench');
  for (const [j,cap] of caps.entries()) {
    const z = cap[0][2], cut = [];
    check(j ? z > high : z < low, 'optical bench detached');
    for (const k of (j ? crown : jaw)) {
      const corners = local(k);
      corners.forEach((p,k) => {
        const q = corners[(k+1)%corners.length];
        if ((q[2]-z)*(p[2]-z) <= 0 && Math.abs(p[2]-q[2]) > .001) {
          cut.push(add(p,sub(q,p),(z-p[2])/(q[2]-p[2])));
        }
      });
    }
    check(cut.length>=8,'open shell around the optic');
    for (let k=0;k<8;k++) {
      const n = [Math.cos(k*Math.PI/4),Math.sin(k*Math.PI/4),0];
      const support = points => Math.max(...points.map(p=>dot(p,n)));
      check(support(cap) < support(cut) - .08,'optical bench pierces shell');
    }
  }
}

function validate(key) {
  const file = path.join(catalog,'LiveMixedHeroMesh-'+key+'.dataset','LiveMixedHeroMesh.json');
  const g = JSON.parse(fs.readFileSync(file,'utf8')).model;
  const part = g.components.part_head;
  const check = (v,msg) => assert.ok(v,key+' / '+msg);
  check(part.anchor === 'neck' && part.faces.length, 'missing neck socket');
  const decals = part.decals.map(i => g.decals[i]);
  check(decals.every(d => d.group === 'head' && part.faces.includes(d.face)), 'detached artwork');
  check(decals.some(d => d.role === 'shellLight'), 'missing glass light');
  const faces = part.faces.map(i => g.faces[i]);
  const solid = [...new Set(faces.flatMap(f => f.indices))].map(i => g.idle.vertices[i]);
  const [x0,y0,z0] = g.idle.sockets.neck;
  const extents = solid.map(([x,y,z]) => [x-x0,y-y0,z-z0]);
  const axes = [0,1,2].map(i => extents.map(v => v[i]));
  const width = Math.max(...axes[0])-Math.min(...axes[0]);
  check(Math.abs(Math.max(...axes[0])+Math.min(...axes[0])) < .001, 'off-axis shell');
  check(width >= 9 && width < 18.6 && Math.max(...axes[2]) < 16, 'outside the shoulder envelope');
  check(Math.min(...axes[2]) < 0 && Math.max(...axes[2]) > 7, 'missing collar or dome');
  measureHelmet(g,part);
  checkMask(g,part,check);
  signatures.set(key,JSON.stringify(extents.map(v => v.map(x => +x.toFixed(3)))));
  const has = role => decals.filter(d => d.role === role);
  const c = g.idle.sockets;
  if (c.eyeL || c.eyeR) {
    check(c.eyeL && c.eyeR && near(add(c.eyeL,sub(c.eyeR,c.eyeL),.5),c.headOptic), 'misaligned beam origins');
    check(has('visorFlash').length === 1 && has('visorFlash')[0].alpha === 0, 'lens must be cold at rest');
    check(has('visorLight').length === 2 && has('visorLight').every(d => d.alpha === 0), 'hot optic at rest');
    check(has('visorShutter').length === (c.visorShutterTop ? 2 : 0), 'unpaired shutters');
  }
  if (c.hackEmitter) {
    check(near(c.hackEmitter,c.headOptic) && has('hackerBlade').length === 2, 'receiver pair');
    for (const side of ['L','R']) check(c['hackerHinge'+side+'Axis'] && c['hackerWing'+side], 'missing hinge '+side);
  }
  if (c.radarLimitL) check(c.radarLimitR && has('radarCursor').length === 1, 'scanner travel');
  for (const frame of [g.idle,...g.walk,g.fire]) {
    const {vertices:v,sockets:p} = frame;
    check(near(p.head,p.headOptic) && near(p.head,p.part_head),'head origin drift');
    for (const i of part.faces) {
      const corners = g.faces[i].indices.map(index => v[index]);
      const edges = corners.map((a,j) => sub(corners[(j+1)%corners.length],a));
      const n = unit(cross(edges[0],edges[1]));
      check(corners.every(a => Math.abs(dot(n,sub(a,corners[0]))) < .002),'warped panel '+i);
      // A concave cap breaks face masking, even if it looks fine from the front.
      const planes = edges.map(d => unit(cross(n,d)));
      const inside = a => planes.every((q,j) => dot(q,sub(a,corners[j])) > -.002);
      check(corners.every(inside),'non-convex panel '+i);
      for (const d of decals.filter(d => d.face === i)) {
        const points = d.points.map(j => v[j]);
        const test = a => {
          check(Math.abs(dot(n,sub(a,corners[0]))) < .002,'floating '+(d.role || d.color));
          check(inside(a),'out-of-bounds '+(d.role || d.color)+' on '+i);
        };
        points.forEach(test);
        if (d.role === 'radarCursor' || (p.radarLimitL && d.role === 'shellLight')) {
          const rail = sub(p.radarLimitR,p.radarLimitL);
          for (const a of points) for (const t of [-.5,.5]) test(add(a,rail,t));
        }
        if (d.role === 'visorShutter') {
          const rail = sub(d.phase > 0 ? p.visorShutterTop : p.visorShutterBottom,p.headOptic);
          for (const a of points) test(add(a,rail,.29));
        }
        if (d.role === 'shellLight') {
          for (const label of ['headOptic','eyeL','eyeR','hackEmitter','cascadeEmitter']) if(p[label]) test(p[label]);
        }
      }
    }
    samples++;
  }
}

for (const robot of robots) {
  all.add('run-base-'+robot);
  for (const rank of [0,1,2]) all.add('run-head-'+robot+'-'+rank);
  if (robot === 'omega') continue;
  for (const family of ['base','A','B','C','E']) {
    for (const rank of family === 'base' ? [0,1,2] : [3,4,5]) all.add('head-'+robot+'-'+family+'-'+rank);
  }
}
for (const rank of [3,4,5]) {
  for (const branch of branches) all.add('run-head-'+branch+'-'+rank);
  for (const variant of variants) all.add('run-head-E-'+rank+'-'+variant);
}
const problems = [];
for (const key of all) {
  try { validate(key); } catch (e) { problems.push(e.message); }
}
if (problems.length) throw new Error(problems.join('\n'));
function distinct(keys) {
  assert.equal(new Set(keys.map(k => signatures.get(k))).size,keys.length,'identical shell geometry in '+keys.join(', '));
}
for (const [name,donor] of Object.entries(ready)) {
  assert.equal(signatures.get(name),signatures.get('head-'+donor),name+' preset/portrait mismatch');
}
for (const robot of robots.filter(r => r !== 'omega')) for (const rank of [0,1,2]) {
  const host = signatures.get('head-'+robot+'-base-'+rank);
  assert.equal(host,signatures.get('run-head-'+robot+'-'+rank),robot+' workshop/campaign mismatch');
}
for (const rank of [0,1,2]) distinct(robots.map(robot => 'run-head-'+robot+'-'+rank));
for (const robot of robots) {
  assert.equal(signatures.get('run-base-'+robot),signatures.get('run-head-'+robot+'-0'),robot+' stock/portrait mismatch');
  distinct([0,1,2].map(rank => 'run-head-'+robot+'-'+rank));
}
for (const rank of [3,4,5]) {
  distinct(branches.map(branch => 'run-head-'+branch+'-'+rank));
  distinct(['',...variants.map(v => '-'+v)].map(s => 'run-head-E-'+rank+s));
}
for (const branch of branches) distinct([3,4,5].map(rank => 'run-head-'+branch+'-'+rank));
console.log('Helmet geometry passed for '+all.size+' assemblies, '+samples+' sampled poses.');
if (process.argv.includes('--shoulders')) checkShoulders();
