#!/usr/bin/env node
'use strict';
// Measure exported hulls rather than a second copy of the modelling maths.
const fs=require('node:fs');
const path=require('node:path');
const assert=require('node:assert/strict');
const cat=process.env.ISKRA_LIVE_MESH_OUTPUT || path.resolve(__dirname,'../IskraIOS/Assets.xcassets');
const dirs=fs.readdirSync(cat).filter(k=>k.startsWith('LiveMixedHeroMesh-')&&k.endsWith('.dataset'));
const sub=(a,b)=>a.map((x,i)=>x-b[i]);
const dot=(a,b)=>a.reduce((s,x,i)=>s+x*b[i],0);
const norm=a=>Math.hypot(...a);
const cross=(a,b)=>a.map((_,i)=>a[(i+1)%3]*b[(i+2)%3]-a[(i+2)%3]*b[(i+1)%3]);
const unit=a=>a.map(x=>x/norm(a));
const models=dir=>JSON.parse(fs.readFileSync(path.join(cat,dir,'LiveMixedHeroMesh.json'))).model;
let maxHeight=-Infinity,receivers=0,minBelt=Infinity,minCollar=Infinity,spans=0,hulls=0;
let rings=0,folds=0,cheeks=0,flats=0,intakes=0;
const contours=new Set();
let minBevel=Infinity, minLock=Infinity, testedCheeks=0;
for(const dir of dirs.filter(k=>k.includes('-mount-chest-'))){
  const m=models(dir),s=m.idle.sockets;
  const slot=m.components.slot_chest;
  for(const index of slot.vertices){
    const p=sub(m.idle.vertices[index],s.chestSeat);
    maxHeight=Math.max(maxHeight,p[2]);
  }
  receivers++;
}
const samples=Array(6).fill(0);
for(const dir of dirs){
  const m=models(dir),part=m.components?.part_core;
  if(!part)continue;
  const {actuators:a}=part,{sockets:s,vertices:v}=m.idle;
  const name=Object.keys(a || {}).find(k=>/^reactorSeat[0-5]$/.test(k));
  assert(name,dir+' has no turbine well');
  const rank=Number(name.at(-1)), blades=5+rank;
  const vertices=i=>m.faces[part.faces[i]].indices.map(k=>v[k]);
  assert.equal(a.reactorWheel.length,blades*10,dir+' impeller');
  assert(a.reactorCell && s.reactor && s.reactorRim && s.chestSeat,dir+' incomplete spindle');
  const axis=unit(sub(s.reactorAxis,s.reactor));
  assert(Math.abs(axis[0])<.0002 && axis[2]>.07 && axis[2]<.09 && axis[1]>.95,dir+' inverted intake');
  const radius=norm(sub(s.reactorRim,s.reactor));
  const bore=a[name].flatMap(vertices);
  const ceiling=Math.max(...bore.map(p=>p[2]));
  const floor=Math.min(...bore.map(p=>p[2]));
  minBelt=Math.min(minBelt,floor-s.chestSeat[2]-maxHeight);
  minCollar=Math.min(minCollar,s.neck[2]-ceiling);
  const used=new Set();
  for(const [motor,faces] of Object.entries(a)){
    for(const i of faces){
      assert(!used.has(i),dir+' duplicate drive '+motor);
      used.add(i);
    }
  }
  const check=(test,why)=>assert(test,dir+' '+why);
  const dec=part.decals.map(i=>m.decals[i]);
  check(dec.filter(d=>d.role==='reactorEdge').length===2*blades,'missing bevels');
  const radial=p=>norm(cross(sub(p,s.reactor),axis));
  // Inspect the driven throat in its own plane, independent of the
  // robot orientation. A depth step hides the lip beneath the armour.
  const forward=p=>dot(sub(p,s.reactor),axis);
  const across=[1,0,0],up=cross(across,axis);
  const angle=p=>Math.atan2(dot(sub(p,s.reactor),up),dot(sub(p,s.reactor),across));
  const rim=[...new Set(a[name].flatMap(i=>m.faces[part.faces[i]].indices))]
    .map(i=>v[i]).filter(p=>Math.abs(forward(p)-(.20+rank*.035))<.002).sort((a,b)=>angle(a)-angle(b));
  check(rim.length===16,'broken turbine fairing');
  const hullRadius=radius/.887;
  for(let i=0;i<rim.length;i++){
    const p=rim[i], before=rim[(i+15)%16], next=rim[(i+1)%16];
    const bend=dot(unit(sub(p,before)),unit(sub(next,p)));
    check(Math.abs(bend-Math.cos(Math.PI/8))<.002,'nonuniform inlet');
    check(Math.abs(radial(p)-hullRadius)<.002,'turbine off-centre');
    const clearance=norm(cross(sub(p,s.reactor),sub(next,p)))/norm(sub(next,p))-radius*1.04;
    minBevel=Math.min(minBevel,clearance);
    check(clearance>.13,'rim cuts the intake '+clearance);
    flats++;
  }
  for(const side of ['Lower','Upper']){
    const vane=a['reactorVane'+side];
    check(vane?.length===8,'broken shutter');
    const pivot=s['reactorPivot'+side];
    const sign=side==='Upper'?1:-1;
    check(Math.abs(forward(pivot)-.86)<.002 && Math.abs(radial(pivot)-hullRadius-.04)<.002,'off-axis hinge');
    for(const p of vane.flatMap(vertices)){
      const x=Math.abs(p[0]), z=sign*dot(sub(p,s.reactor),up);
      check(z>radius*.55 && z<hullRadius+.04,'blade over hub');
      check(Math.max(x,z,(x+z)*Math.SQRT1_2)<hullRadius+.17,'shutter touches armour');
      check(forward(p)>.68 && forward(p)<.88,'shutter bites impeller');
    }
  }
  for(const index of a[name].filter((_,i)=>i>=2 && (i-3)%3===0)){
    const [p,q,h]=vertices(index);
    check(dot(cross(sub(q,p),sub(h,p)),axis)>.01,'inverted chamfer '+index);
  }
  check(dec.filter(d=>d.role==='reactorLip').length===16,'broken inner channel');
  for (const role of ['reactorPlenum','reactorCorona']){
    const sources=dec.filter(d=>d.role===role);
    check(sources.length===1 && sources[0].kind==='glow','missing '+role);
    const d=sources[0], [o,u,h]=d.points.map(i=>v[i]);
    check(d.points.length===3&&part.faces.includes(d.face),'floating light');
    check(radial(o)<.001,'off-axis rotor light');
    const x=sub(u,o),z=sub(h,o);
    check(Math.abs(norm(x)-d.radius)<.002&&Math.abs(norm(z)-d.radius)<.002,'iris scale');
    check(Math.abs(dot(x,z))<.002&&Math.abs(dot(axis,x))+Math.abs(dot(axis,z))<.003,'warped light');
    if(role==='reactorPlenum'){
      check(Math.abs(d.radius-radius)<.002 && a[name].some(i=>part.faces[i]===d.face),'intake light outside throat');
    }else{
      check(d.radius>radius && a.reactorCell.some(i=>part.faces[i]===d.face),'unmounted corona');
    }
    rings++;
  }
  for(const id of part.faces){
    const face=m.faces[id];
    for(let i=0;i<face.edges.length;i+=3){
      const [x,y,mode]=face.edges.slice(i,i+3);
      if(mode!==-2 && mode!==-1)continue;
      const n=face.indices.length;
      const d=Math.abs(face.indices.indexOf(x)-face.indices.indexOf(y));
      check(face.indices.includes(x)&&face.indices.includes(y)&&(d===1||d===n-1),'misplaced fold on face '+id);
      folds++;
    }
  }
  for(const i of a.reactorWheel){
    const pts=vertices(i);
    const n=unit(cross(sub(pts[1],pts[0]),sub(pts[2],pts[0])));
    for(const [j,p] of pts.entries()){
      const delta=sub(p,s.reactor);
      const along=dot(delta,axis);
      const radial=norm(delta.map((x,k)=>x-along*axis[k]));
      check(radial<radius-.05 && along>-.52 && along<.40,'blade outside intake '+i);
      check(Math.abs(dot(sub(p,pts[0]),n))<.003,'warped facet '+i);
      const q=pts[(j+1)%pts.length],r=pts[(j+2)%pts.length];
      check(dot(cross(sub(q,p),sub(r,q)),n)>.0005,'concave facet '+i);
    }
    spans++;
  }
  for(const side of ['L','R']){
    const plate=a['reactorPlate'+side];
    const flank=a['reactorFlank'+side], pivot=s['reactorPin'+side];
    check(plate?.length===17,'incomplete moving shell');
    check(flank?.length>5 && pivot,'detached shoulder casting');
    const profile=vertices(flank[1]);
    // The Phoenix backing follows the actual bevel, including compact
    // presets. A fixed world-space stencil can escape the plate on one side.
    const inset=dec.find(d=>d.face===part.faces[flank[1]] && d.role==='reactorMetal' && d.color==='#071321');
    if(dir.includes('-run-core-B-'))check(inset,'missing side intake');
    if(inset){
      const center=[0,1,2].map(k=>profile.reduce((sum,p)=>sum+p[k],0)/profile.length);
      check(inset.points.length===profile.length,'broken side intake');
      for(const index of inset.points){
        check(profile.some(p=>{
          const inner=p.map((x,k)=>center[k]+.72*(x-center[k]));
          return norm(sub(v[index],inner))<.002;
        }),'floating intake');
      }
      intakes++;
    }
    if(dir.includes('-run-base-') && side==='R'){
      contours.add(profile.map(p=>p.map(x=>x.toFixed(2)).join(',')).join('|'));
    }
    const back=vertices(flank[0]);
    for(const p of profile)check(p[1]>back[0][1]+.045,'self-intersecting wing '+side+' '+(p[1]-back[0][1]));
    for(let i=0;i<5;i++){
      const cap=vertices(plate[i*3]);
      const wall=vertices(plate[i*3+1]);
      let count=0;
      for(const [j,p] of cap.entries()){
        const q=cap[(j+1)%4], r=cap[(j+2)%4];
        check(dot(cross(sub(q,p),sub(r,q)),axis)>.001,'folded panel '+side+i+' at '+j);
        check(Math.abs(forward(p)-.92)<.002, 'uneven seam');
        if(wall.some(w=>norm(sub(p,w))<.001))count++;
      }
      check(count===2,'broken lip joint');
      for(const p of wall){
        const x=Math.abs(p[0]),y=Math.abs(dot(sub(p,s.reactor),up));
        const bound=Math.max(x,y,(x+y)*Math.SQRT1_2);
        check(Math.abs(bound-hullRadius-.17)<.002,'crooked guide');
      }
    }
    // Each movable panel must be planar and convex in its own local
    // coordinates, including the thin return of a tapered armour panel.
    // Use all corners. Three short bevel edges amplify rounding errors.
    const all=[...flank,...['reactorClamp','reactorBallast','reactorSupport']
      .flatMap(prefix=>a[prefix+side] || [])];
    for(const i of all){
      const ps=vertices(i);
      const n=[0,0,0];
      for(const [j,p] of ps.entries()){
        const next=ps[(j+1)%ps.length];
        const area=cross(sub(p,ps[0]),sub(next,ps[0]));
        for(let k=0;k<3;k++) n[k]+=area[k];
      }
      check(norm(n)>.01,'degenerate casting '+side+' '+i);
      const normal=unit(n);
      for(const [j,p] of ps.entries()){
        const q=ps[(j+1)%ps.length],u=ps[(j+2)%ps.length];
        check(Math.abs(dot(normal,sub(p,ps[0])))<.002,'twisted fold '+i);
        check(dot(cross(sub(q,p),sub(u,q)),normal)>.001, 'inverted cheek '+side+' '+i+'/'+j);
      }
      testedCheeks++;
    }
    // A complete aerial rig translates every chassis socket up by nine.
    const seat = s['armSeat'+side], heights=profile.map(p=>p[2]-seat[2]);
    check(Math.max(...heights)>-2 && Math.min(...heights)<-1, 'missing side return');
    check(Math.abs(pivot[0])>hullRadius && Math.abs(pivot[2]-seat[2])<.001,'pin outside shoulder');
    const overlap=Math.min(...profile.map(p=>p[1]))-back[0][1];
    minLock=Math.min(minLock,overlap);
    check(overlap>.5,'too little casting depth');
    cheeks++;
    const sign=side==='L'?-1:1;
    const guide=sub(s['reactorGuide'+side],s['reactorSlide'+side]);
    check(dot(guide,[sign,0,0])>.99,'inward track');
    // Conservative radial test over each edge of the two guard plates.
    for(const i of [...plate,...all]){
      const ps=vertices(i);
      for(const [j,p] of ps.entries()){
        const delta=sub(p,s.reactor),q=ps[(j+1)%ps.length],edge=sub(q,p);
        const radial=cross(delta,axis),step=cross(edge,axis);
        const t=Math.max(0,Math.min(1,-dot(radial,step)/(dot(step,step)||1)));
        check(norm(radial.map((x,k)=>x+t*step[k]))>radius+.03,'covered intake '+i);
      }
    }
  }
  samples[rank]++;hulls++;
}
assert.equal(contours.size,6,'six starter outlines');
console.log('Six carrier frames, minimum bevel '+minBevel.toFixed(2)+', minimum panel thickness '+minLock.toFixed(2));
assert(hulls && samples.every(Boolean),'missing reactor stages');
assert(intakes>=6 && intakes%2===0,'missing matched air ducts');
assert(receivers>0 && minBelt>.18 && minCollar>1, 'belt/collar clearance '+minBelt+'/'+minCollar);
console.log(flats+' inlet facets, '+rings+' coaxial lights, '+folds+' fitted creases, '+cheeks+' shoulder assemblies, '+intakes+' air inlets, '+testedCheeks+' checked facets.');
console.log(hulls+' turbines at six ranks, '+spans+' convex blade facets, '+receivers+
            ' belt modules. Minimum separation '+minBelt.toFixed(2)+' at belt, '+minCollar.toFixed(2)+' at neck.');
