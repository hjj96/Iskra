#!/usr/bin/env node
'use strict';
// Inspect the actual 3D donors. The same small and heavy carriers are
// composed at runtime, so we check each exported frame rather than thumbnails.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const root = process.env.ISKRA_LIVE_MESH_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');
const length = (a,b) => Math.hypot(...a.map((v,i)=>v-b[i]));
const near = (a,b,where) => assert.ok(Math.abs(a-b)<.0006, where+': '+a+' != '+b);
const stats = { drives:0, steps:0, soles:0, mounts:0 };
const bases = ['iskra','osa','razryad','goliath','omega','pepel'];
for (const robot of bases) for (const rank of [0,1,2]) {
  const name = 'LiveMixedHeroMesh-run-legs-'+robot+'-'+rank+'.dataset';
  assert.ok(fs.existsSync(path.join(root,name)),name);
}
for (const folder of fs.readdirSync(root).sort()) {
  if (!/^LiveMixedHeroMesh-(?:run-(?:base-|legs-)|rocket-part_legs-|(?:fire|pulse|rocket|speed|tank|snake|bastion-snake)\.)/.test(folder)) continue;
  const { model, lift } = JSON.parse(fs.readFileSync(path.join(root,folder,'LiveMixedHeroMesh.json')));
  const id = folder.slice('LiveMixedHeroMesh-'.length,-'.dataset'.length);
  assert.ok(model.components.part_legs, id);
  const base = model.idle.sockets;
  near(base.pelvis[0],0,id+' pivot x');
  near(base.pelvis[1],0,id+' pivot y');
  near(base.pelvis[2],14.8+lift,id+' drive seat');
  stats.drives++;
  const isFoot = base.soleL != null;
  const grounded=isFoot && lift!==9;
  if(grounded)near(lift,4.2,id+' walking ride height');
  let left = 0, right = 0;
  if (grounded) assert.equal(model.walk.length,12,id);
  for (const [i,frame] of [model.idle,...model.walk,model.fire].filter(Boolean).entries()) {
    const s = frame.sockets;
    assert.equal(frame.vertices.length,model.idle.vertices.length,id);
    if (s.waist) {
      // The torso is free to lean, never to detach from the bearing.
      assert.ok(length(s.waist,s.pelvis)<3.5,id+' detached waist');
      stats.mounts++;
    }
    if (!isFoot) continue;
    for (const side of ['L','R']) {
      const [hip,knee,ankle,sole] = ['hip','knee','ankle','sole'].map(name=>s[name+side]);
      const mark = id+' '+side+' frame '+i;
      near(length(hip,knee),8.82,mark+' upper link');
      near(length(knee,ankle),8.72,mark+' lower link');
      near(ankle[2]-sole[2],1.90,mark+' boot');
      near(ankle[1],sole[1],mark+' pitch');
      if (grounded) assert.ok(sole[2]>=-.001,mark+' below floor');
      stats.soles++;
    }
    if (grounded) {
      near(Math.min(s.soleL[2],s.soleR[2]),0,id+' lost floor contact');
      left = Math.max(left,s.soleL[2]);
      right = Math.max(right,s.soleR[2]);
    }
    stats.steps++;
  }
  if (grounded) {
    near(left,2.92,id+' left lift');
    near(right,2.92,id+' right lift');
  }
}
assert.ok(stats.drives>=80 && stats.mounts>0 && stats.steps>300);
console.log('Drive seating and gait checked',stats);
