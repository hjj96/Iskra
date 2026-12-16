#!/usr/bin/env node
'use strict';
// Read the shipped meshes. A core must clear *any* arm, including the
// largest disk on a small chassis. All distances are in model units.
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');

const catalog = process.env.ISKRA_LIVE_MESH_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');
const sub = (a,b) => a.map((v,i)=>v-b[i]);
const dot = (a,b) => a.reduce((s,v,i)=>s+v*b[i],0);
const norm = v => Math.hypot(...v);
const cross = (a,b) => a.map((_,i)=>a[(i+1)%3]*b[(i+2)%3]-a[(i+2)%3]*b[(i+1)%3]);
const mix = (a,b,t) => a.map((v,i)=>v+(b[i]-v)*t);
const near = (a,b) => Math.abs(a-b)<.001;
const stats = {decks:0, covers:0, carriers:0, arms:0, poses:0, auxiliaries:0, slotMeshes:0};
let clearance = Infinity, sweptRadius = 0;

function closed(faces, vertices, id) {
  const edges = new Set();
  for (const poly of faces) {
    const points = poly.map(i=>vertices[i]);
    // Use all corners, exactly as Swift does for the normal. A taper
    // ending in a point can have its first two coordinates coincide.
    const a=points[0], n=[0,0,0];
    points.forEach((v,i)=>{
      const area=cross(sub(v,a),sub(points[(i+1)%points.length],a));
      for(let j=0;j<3;j++) n[j]+=area[j];
    });
    assert(norm(n)>.001 && points.every(q=>Math.abs(dot(n,sub(q,a)))<norm(n)*.003),id+' warped face');
    for (let i=0;i<poly.length;i++) {
      const first=poly[i], second=poly[(i+1)%poly.length];
      if (norm(sub(vertices[first],vertices[second]))===0) continue;
      const edge=first+'/'+second;
      assert(!edges.has(edge),id+' inverted face');
      edges.add(edge);
    }
  }
  for (const edge of edges) assert(edges.has(edge.split('/').reverse().join('/')),id+' open surface');
}

// Clip the panel to the outboard half-space. After this cut, measuring in
// YZ covers every legal lateral position of a replacement shoulder disk.
function edgeClearance(points) {
  const out=[];
  for (let i=0; i<points.length; i++) {
    const a=points[i], b=points[(i+1)%points.length];
    if (a[0]>=0) out.push(a);
    if ((a[0]>=0)!==(b[0]>=0)) out.push(mix(a,b,a[0]/(a[0]-b[0])));
  }
  let gap=Infinity;
  for (let i=0; i<out.length; i++) {
    const a=out[i].slice(1), b=out[(i+1)%out.length].slice(1);
    const delta=sub(b,a);
    const t=Math.max(0,Math.min(1,-dot(a,delta)/(dot(delta,delta)||1)));
    gap=Math.min(gap,norm(mix(a,b,t)));
  }
  return gap;
}

function checkDeck(id, model, side) {
  const {sockets:s,vertices:v}=model.idle;
  const bearing=s['bearing_sh'+side];
  const seat=s['armSeat'+side];
  const sign=side==='L'?-1:1;
  const deckTop=bearing[2]-1.84;
  const core=model.components.part_core;
  // The permanent deck meets the removable axle at a horizontal landing.
  const part=core.faces.map(i=>model.faces[i].indices);
  const top=part.find(p=>p.every(i=>near(v[i][2],deckTop) && sign*v[i][0]>sign*seat[0]));
  assert(top,id+' no horizontal landing');
  // The blank is recessed towards the torso. All four corners fit on
  // the flat portion of the deck, even on the smallest carrier.
  const pad=sign*bearing[0]-3.05;
  const xs=top.map(i=>sign*v[i][0]-pad), ys=top.map(i=>v[i][1]-bearing[1]);
  assert(Math.min(...xs)<=-2.95 && Math.max(...xs)>=.73 &&
         Math.min(...ys)<=-1.34 && Math.max(...ys)>=1.34,id+' blank overhang');
  const ids=new Set(top);
  let count;
  do {
    count=ids.size;
    for (const p of part) if (p.some(i=>ids.has(i))) for (const i of p) ids.add(i);
  } while (ids.size>count);
  const shell=part.filter(p=>ids.has(p[0]));
  closed(shell,v,id);
  const x=sign*seat[0]+1.25;
  assert([...ids].every(i=>v[i][2]<=deckTop+.001),id+' raised fork');
  assert([...ids].some(i=>sign*v[i][0]<x && v[i][2]<seat[2]+3),id+' unsupported shoulder');
  const local=i=>[sign*v[i][0]-x,v[i][1]-seat[1],v[i][2]-seat[2]];
  const gap=Math.min(...shell.map(p=>edgeClearance(p.map(local))));
  assert(Number.isFinite(gap) && gap>3.55,id+' deck too low '+gap);
  clearance=Math.min(clearance,gap);
  stats.decks++;
}

function checkArm(id,model,side,arm) {
  const hinge=arm.armJoints;
  assert(hinge?.['j'+side]?.length && hinge?.['e'+side]?.length,id+' missing link');
  const start=[...Object.values(hinge).flat()].sort((a,b)=>a-b);
  assert(new Set(start).size===start.length && start[0]>0 && start.at(-1)<arm.faces.length,id+' bad joint map');
  const {vertices:v,sockets:s}=model.idle;
  const pin=s['j'+side], seat=s['armSeat'+side];
  const axis=sub(pin,seat).map(x=>x/norm(sub(pin,seat)));
  const axle=arm.faces.slice(0,start[0]).flatMap(i=>model.faces[i].indices);
  const reach=axle.map(i=>dot(axis,sub(v[i],seat)));
  assert(near(Math.min(...reach),0) && Math.max(...reach)>norm(sub(pin,seat)),id+' floating shoulder');
  const disk=arm.faces.slice(start[0],start[1]).map(i=>model.faces[i].indices);
  const rim = new Set(disk.flat());
  const extras=Object.keys(hinge).filter(name=>name.startsWith('auxShoulder'));
  for (const frame of [model.idle,...model.walk,model.fire,...model.weaponRecoil.map(t=>t.frame)]) {
    const q=frame.sockets;
    const [shoulder,elbow,wrist,dock]=['j','e','wr','dock'].map(k=>q[k+side]);
    assert(near(norm(sub(elbow,shoulder)),9) && near(norm(sub(wrist,elbow)),9),id+' broken link');
    // Radius is measured perpendicular to the actual (yawed) axle.
    // Include the end-cap overhang when testing the universal deck.
    const across=sub(q['wristAcross'+side],dock);
    for (const i of rim) {
      const p=sub(frame.vertices[i],shoulder);
      const radial=sub(p,across.map(x=>dot(across,p)*x));
      assert(norm(radial)<=3.551,id+' oversized shoulder');
      sweptRadius=Math.max(sweptRadius,Math.hypot(p[1],p[2]));
    }
    const tip=sub(dock,wrist), forward=sub(wrist,elbow);
    assert(near(norm(tip),0) || (near(norm(tip),1.85) && near(dot(tip,forward),1.85*9)),id+' wrist offset');
    for (const name of extras) {
      const n=name.slice('auxShoulder'.length);
      const a=q[name], b=q['auxElbow'+n], c=q['auxWrist'+n];
      assert(q['mg'+n] && norm(sub(a,b))>6.8 && norm(sub(b,c))>6.2,id+' missing additional arm');
      assert(norm(sub(a,shoulder))>7 && norm(sub(a,elbow))>5.6,id+' conflicting joints');
    }
    stats.poses++;
  }
  stats.auxiliaries+=extras.length;
  stats.arms++;
}

for (const name of fs.readdirSync(catalog)) {
  const match=/^LiveMixedHeroMesh-(.+)\.dataset$/.exec(name);
  if (!match || /^(?:head-|run-(?:head|back|legs|trim)-)/.test(match[1])) continue;
  const {model}=JSON.parse(fs.readFileSync(path.join(catalog,name,'LiveMixedHeroMesh.json')));
  for (const [part, component] of Object.entries(model.components)) {
    if (!/^(?:slot_|tool_)/.test(part) || !component.faces.length) continue;
    const owner=match[1]+'/'+part;
    closed(component.faces.map(i=>model.faces[i].indices),model.idle.vertices,owner);
    if (component.armJoints) {
      // A detached light would not inherit the motion of the tagged solid.
      for (const i of component.decals) {
        const d=model.decals[i];
        assert(d.face>=0 && component.faces.includes(d.face),owner+' unbound detail');
      }
    }
    stats.slotMeshes++;
  }
  for (const side of ['L','R']) {
    const id=match[1]+'/'+side;
    const arm=model.components['slot_arm'+side];
    if (arm) checkArm(id,model,side,arm);
    if (model.components.part_core) checkDeck(id,model,side);
    if (match[1]==='mount-sh'+side+'-empty') {
      const {vertices:v,sockets:s}=model.idle;
      const roof=s['bearing_sh'+side][2]-1.84;
      const profile=v.map(q=>q[2]-roof);
      assert(Math.min(...profile)<0 && Math.max(...profile)<.2,id+' floating blank');
      stats.covers++;
    } else if (match[1].startsWith('mount-sh'+side+'-')) {
      // An installed unit must touch the landing through its removable
      // axle. The slot origin sits higher than the bearing on every core.
      for (const frame of [model.idle,model.fire,...model.weaponRecoil.map(t=>t.frame)]) {
        const p=frame.sockets['bearing_sh'+side];
        const pin=frame.sockets['socket_sh'+side];
        assert(near(norm(sub(p,pin)),Math.hypot(3.05,3.82)),id+' detached carrier');
        const sole=frame.vertices.filter(q=>q[2] < p[2]-1.84 && Math.abs(q[1]-p[1]) < 1);
        assert(sole.some(q=>q[0]<pin[0]-2) && sole.some(q=>q[0]>pin[0]+2),id+' raised axle');
      }
      stats.carriers++;
    }
  }
}
assert(stats.decks>=12 && stats.covers===2 && stats.carriers>=300 && stats.arms>=120 && stats.auxiliaries>0,'incomplete arm catalogue');
const gap=clearance-sweptRadius;
assert(gap>=.14,'arm/shoulder clearance '+gap);
console.log({...stats,minimumDiskGap:gap.toFixed(3)});
