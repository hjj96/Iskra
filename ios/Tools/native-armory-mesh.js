'use strict';
// Native mesh, icon and card bakes all pass through this script. Keep the
// shipped browser renderer usable as a v34 reference, including its old saves.
// One indexed ring rather than intersecting tooth meshes. The short
// leading cut and long relieved back stay visible while the rotor spins.
// This is the only rotor baked for iOS. The flight renderer extracts it.
workshopSawRotor = (m,stage,radius,phase,relay=false)=>{
  const heavy=stage===4&&!relay;
  const teeth=relay?6:stage+5;
  const step=TAU/teeth, half=radius*.072;
  const inner=radius*(heavy?.50:relay?.59:.53);
  const polar=(r,a)=>[r*Math.cos(a),r*Math.sin(a)];
  m.push();m.rz(phase);
  const part=m.beginPrim(0,0,0);
  const outer=[],hole=[];
  const pair=(r,a)=>[half,-half].map(z=>m.vx(...polar(r,a),z));
  for(let i=0;i<teeth;i++) {
    hole.push(pair(inner,i*step));
    outer.push(pair(radius*(relay?.72:.76),i*step),
      pair(radius,(i+.57)*step),pair(radius*(heavy?.99:.96),(i+(heavy?.82:.70))*step));
  }
  for(let i=0;i<teeth;i++) {
    const next=(i+1)%teeth;
    const center=m.P(...polar(radius*.645,(i+.49)*step),0);
    for(const z of [0,1]) {
      const corners=[hole[i][z],outer[3*i][z],outer[3*i+1][z],
        outer[3*i+2][z],outer[3*next][z],hole[next][z]];
      const face=m.face(corners,'l',center);
      face.edges=[[corners[1],corners[2]],[corners[2],corners[3]],
                  [corners[3],corners[4]],[corners[0],corners[5]]];
      face.cond=[];
    }
    const wall=(a,b,tone)=>m.face([a[0],b[0],b[1],a[1]],tone,center);
    wall(hole[i],hole[next],'d');
    for(let n=i*3;n<i*3+3;n++) wall(outer[n],outer[(n+1)%outer.length],n===3*i+1?'l':'m');
  }
  m.endPrim(part);
  const count=heavy?4:3;
  for(let i=0;i<count;i++){
    m.push();m.rz(i*TAU/count);
    const lean=relay?.27:.11;
    m.prism([[.11,-.11],[.53,lean-.15],[.64,lean+.01],[.55,lean+.09],[.10,.11]]
      .map(row=>row.map(x=>x*radius)),-half*.73,half*.73,'z','m');
    m.pop();
  }
  m.cyl(.24*radius,.24*radius,-half*1.63,half*1.63,8,'d');
  m.cyl(.14*radius,.13*radius,half*1.52,half*2.06,8,'m');
  m.pop();
};

// End-on a blade must read as a cutting edge. Its plane contains the
// attack vector (+Y). Mirroring the 13-degree bank keeps the pair apart.
// The cheeks straddle the moving hub and stay in the hand during a throw.
function nativeSaw(m, s, a) {
  const relay=a.weaponId==='relaySaw';
  const radius=relay?RELAY_SAW_RADIUS:WORKSHOP_SAW_RADII[s];
  const center=radius+3.46;
  const bank=Math.PI*.5-.22;
  const clearance=radius*.072*2.06+.18;
  const bar= s===4 ? (relay?1.29:1.53) : .93+s*.08;
  m.push();
  m.sc(a.side,1,1);
  m.anchor(a.slot,0,center,0,0,1,0);
  m.ry(bank);
  m.prism(workshopArmSection(2.28,clearance+bar,.63),-.30,2.77,'y','m');
  // The axis and blade are centred between both cheeks. The outer line
  // is uninterrupted for the whole forward half of the spinning rotor.
  for(const sign of [-1,1]) {
    m.push();m.sc(1,1,sign);
    const root=1.84;
    const profile=[[-1.95,root],[1.95,root],[1.95,3.54],
      [1.29,center-1.42],[1.29,center],[-1.29,center],[-1.29,center-1.42],[-1.95,3.54]];
    m.prism(profile,clearance,clearance+bar,'z','m');
    m.t(0,center,0);m.rz(Math.PI/8);
    m.cyl(1.87,1.57,clearance-.05,clearance+bar+.29,8,'d');
    m.cyl(1.09,1.09,clearance+bar+.14,clearance+bar+.51,8,'m');
    m.pop();
  }
  m.pop();
  if (!a.out) {
    m.push();m.sc(a.side,1,1);m.t(0,center,0);
    workshopPreviewThrow(m,a,radius+1,26,1,u=>{
      m.ry(bank);
      workshopSawRotor(m,s,radius,a.t*2.8+u*TAU*2,relay);
    });
    m.pop();
  }
}

function workshopVolt(m, stage, a) {
  const orb = a.weaponId === 'longcurve';
  const storm = a.weaponId === 'triad';
  const fast = a.edition?.id === 'light-guide';
  const wide = a.edition?.id === 'wide-optics';
  const bridge = a.edition?.id === 'return-bus';
  const hue = orb ? '#bcb1ff' : storm ? '#92eaff' : '#81dcff';
  const length = [0, 8.1, 10.1, 12.6, orb ? 14.6 : 13.3][stage] + (fast ? 1.15 : 0);
  const half = [0, 1.85, 2.15, 2.44, 2.8][stage] + (wide ? .34 : 0);
  const body = m.prism(workshopArmSection(half, 1.98, .62), -.26, 3.92, 'y', 'm');
  if (a.edition) paintModuleRarity(m, body.s[4], a.edition, [0,1.8,1.98], [1.32,0,0], [0,1.3,0]);
  m.push();
  m.t(0, -.48 * a.fire, 0);
  // A short, dark neck separates the coils and the white-hot lens.
  m.barrel(1.54, 1.31, 3.86, orb ? length-4.94 : length - 2.35, 8, 'd');
  m.barrel(half + .04, half - .12, 3.69, 4.65, 8, 'l');
  if (stage >= 3) m.barrel(half - .16, half - .29, 5.22, 6.13, 8, 'm');
  if (bridge) m.barrel(1.86, 1.76, 6.68, 7.24, 8, 'l');
  if (stage >= 2 && !storm) {
    // The pair of poles fans outward around the suspended orb.
    for (const sign of [-1, 1]) {
      const rail = half + (orb ? 1.19 : stage === 3 ? 1.02 : .52);
      const points = [[half*.58,4.35], [half,4.12], [rail, length*.58],
        [rail,length - 1.16], [rail - .82,length - .32], [rail - .99,length*.63]];
      const cheek = m.prism(points.map(([x,y]) => [sign*x,y]), -1.16, 1.16, 'z', 'l');
      m.line(cheek.t, sign*(rail-.49), length*.64, 1.17,
        sign*(rail-.43), length-1.11, 1.17, hue, .86, .86).signal = true;
    }
  }
  if (orb) {
    // Two open octagonal collars, not a solid disk in front of the sphere.
    // The four visible arcs leave a gap to read the orb through at phone size.
    for (const [y, radius] of [[length-5.22, 3.28], [length-.77, 3.68]]) {
      for (let quarter=0;quarter<4;quarter++) {
        const wedge = [[.38,radius],[radius*.47,radius],[radius,radius*.47],[radius,.38],
          [radius-.63,.38],[radius-.63,radius*.38],[radius*.38,radius-.63],[.38,radius-.63]];
        m.push(); m.ry(quarter*Math.PI/2);
        m.prism(wedge, y-.34,y+.34,'y','l');
        m.pop();
      }
    }
    const y = length-2.84;
    m.barrel(1.16, 2.14, y-1.76,y,8,'l');
    const ball = m.barrel(2.14,1.15,y,y+1.79,8,'l');
    m.glow(ball.cap1,0,y+1.81,0,3.54,hue,.9);
    m.glow(ball.s[0],.2,y+.65,1.63,3.8,hue,.94);
    m.anchor(a.slot,0,length+.12,0,0,1,0,ball.cap1);
    m.pop();
    return;
  }
  for (const side of storm ? [0, -1, 1] : [0]) {
    const radius = storm ? 1.15 : half*.62;
    const end = length - Math.abs(side)*1.76;
    m.push();
    m.t(side * 2.52, 0, side ? 0 : storm ? .6 : 0);
    if (side) m.prism(workshopArmSection(1.15, 1.28, .45), 2.45, end-1.2, 'y', 'm');
    const endStart = side ? end-2.18 : end-2.56;
    m.barrel(radius, radius*.86, endStart, end, 8, 'l');
    const cap = m.barrel(radius*.7, radius*.7, end-.08, end+.06, 8, 'd').cap1;
    workshopPort(m, cap, 0, end+.1, 0, hue, .64+.36*a.fire, radius*(storm ? 1.56 : 1.92));
    m.anchor(side ? a.slot+'Volt'+(side<0?'L':'R') : a.slot, 0, end+.12, 0, 0,1,0,cap);
    m.pop();
  }
  m.pop();
}

// The exporter records this submesh as a rotor, leaving the cassette,
// receiver and stationary guard rigid. Each instance has its own axle.
function workshopRotaryDrum(m, stage, a, count, length, reach, r) {
  const alternate = stage >= 3 && a.weaponId !== 'burstBelt';
  const shot = Math.max(a.beltShot0, a.beltShot1);
  m.barrel(.61, .52, 4.14, length - 1.71, 6, 'd');
  for (let i=0; i<count; i++) {
    const theta = i * Math.PI*2/count + Math.PI/2;
    const flash = i===0 ? a.beltShot0 : i===Math.floor(count/2) ? a.beltShot1 : 0;
    m.push();
    m.t(reach*Math.cos(theta), -flash*.58, reach*Math.sin(theta));
    m.barrel(r, r, 4.14, length, 6, (i===0 || i===3) ? 'l' : 'm');
    const cap = m.barrel(r*.68, r*.68, length-.09, length+.07, 6, 'd').cap1;
    m.glow(cap,0,length+.1,0,r*2.7,a.color, flash*.92);
    if (!i) {
      m.anchor(a.slot, 0,length+.11,0,0,1,0,cap);
      m.anchor(a.slot+'Belt0', 0,length+.11,0,0,1,0,cap);
    }
    if (alternate && i===Math.floor(count/2)) m.anchor(a.slot+'Belt1',0,length+.11,0,0,1,0,cap);
    m.pop();
  }
  if (stage>1) {
    const d = reach + r + .21;
    const sleeve = m.barrel(d,d,length-3.32,length-2.21,8,'d');
    m.line(sleeve.s[0], d-.07,length-3.22,.19,d-.07,length-2.32,.19,a.color,1,.62+.35*shot).signal = true;
    if (count === 6) m.barrel(d,d,length-5.01,length-4.38,8,'l');
  }
}
function workshopRotary(m, stage, a) {
  const burst = a.weaponId === 'burstBelt';
  const count = burst ? 3 : stage+2;
  const length = burst ? 12.65 : [0, 9.84, 12.26, 14.43, 16.75][stage];
  const r = burst ? 1.04 : .65;
  const reach = burst ? 1.65 : [0, 1.09, 1.26, 1.53, 1.76][stage];
  const half = reach + r + .47;
  const body = m.prism(workshopArmSection(half,half-.16,.86),-.26,3.8,'y','m');
  m.barrel(half+.13,half,3.39,4.96,8,'d');
  if (a.beltVariant) paintModuleRarity(m, body.s[4], a.beltVariant, [0,1.67,half-.16], [1.3,0,0], [0,1.12,0]);
  const large = a.beltVariant?.id === 'long-box';
  const marked = a.beltVariant?.id === 'designation';
  const deep = a.beltVariant?.id === 'dense-belt';
  const width = deep ? 2.5 : 1.95;
  const x = a.side*(half+width*.43);
  const roof = marked ? 3.4 : stage===1 ? 1.22 : 2;
  const cassette = workshopHousing(m,x,1.85,width,(large ? 5.85 : 3.86),-half,roof,'l');
  m.line(cassette.t, x,.94,roof+.01,x,2.77,roof+.01,a.color,.87,.82).signal = true;
  m.mark('beltCassette'+a.slot,x,1.85,0);
  if (burst) {
    m.prism([[1.1,2.42],[1.1,4.77],[5.91,4.77],[10.35,3.36],[10.35,3.08],[4.3,3.08]],
      -1.33,1.33,'x','l');
  }
  workshopRotaryDrum(m,stage,a,count,length,reach,r);
}
(function() {
  // The reference workshop keeps only one instance of each weapon. In the
  // iOS baker the mount is the identity. Validate any omitted copy on its
  // own so that old aliases, variant limits and slot rules still apply.
  const normalize = workshopNormalize;
  workshopNormalize = input => {
    const build = normalize(input);
    if (!input?.slots) return build;
    for (const slot of SLOTS) {
      if (build.slots[slot] || !input.slots[slot]) continue;
      const isolated = normalize({ ...input, slots: { [slot]: input.slots[slot] } });
      if (isolated.slots[slot]) build.slots[slot] = isolated.slots[slot];
    }
    return build;
  };
  const wristProfile = workshopWristProfile;
  workshopWristProfile = id => id==='trigon' ? 'inline' : wristProfile(id);
  workshopBastionBeltgun = workshopRotary;
  WORKSHOP_WEAPON_BUILDERS.saw = nativeSaw;
  WORKSHOP_WEAPON_BUILDERS.beltgun = workshopRotary;
  WORKSHOP_WEAPON_BUILDERS.trigon = workshopVolt;
  for (const id of ['blaster','beltgun','flamer','trigon','cryo','magnet','cannon']) {
    const make = id === 'cannon' ? workshopBastionCannon : WORKSHOP_WEAPON_BUILDERS[id];
    for (const slot of ['shL','shR']) {
      if (!SLOT_PREF[id].includes(slot)) SLOT_PREF[id].push(slot);
      if (!WORKSHOP_ALLOWED[slot].includes(id)) WORKSHOP_ALLOWED[slot].push(id);
    }
    WORKSHOP_WEAPON_BUILDERS[id] = (m,stage,a) => {
      if (a.slot!=='shL' && a.slot!=='shR') return make(m,stage,a);
      // Fit the heel to the actual receiver height. The slim first
      // flamers and quick blasters otherwise hover over the low shoe.
      // Keep wide optics clear of the visor even at maximum inward yaw.
      const wide = id === 'magnet' || id === 'cryo' || id === 'cannon';
      const scale = wide ? .74 : .83;
      const under = {
        blaster: a.blasterVariant?.id === 'heavy-kernel' ? 3.06
          : a.blasterVariant?.id === 'quick-rectifier' ? 1.44 : stage < 4 ? 2.26 : 1.82,
        flamer: a.projectionEdition?.id === 'hot-reserve' ? 2.7 : stage <= 2 ? 1.21 : 1.74,
        trigon: 1.98, beltgun: stage === 1 ? 2.05 : 2.24,
        magnet: a.weaponId === 'magRail' ? 1.71 : 1.58,
        cryo: 1.64, cannon: [0, 3.09, 3.3, 3.48, 3.68][stage]*.87
      }[id];
      const lift = Math.max(3.35, 1.66 + under*scale, wide ? 3.56 : 3.73);
      const top = lift - under*scale + .17;
      const dx = a.side * (wide ? 1.24 : .76);
      m.push();
      workshopHousing(m,dx*.54,-.45,3.56,3.48,.62,top,'m');
      m.t(dx,-2.14,lift);
      m.sc(scale,wide ? .82 : .88,scale);
      make(m,stage,a);
      m.pop();
    };
  }
})();

// Both fins fan out from the outer end of the shoulder seat. A fin on the
// inner edge used to sweep through high receivers during a turn. Keep the
// existing axle, cups and round positions, even on a pair of mirrored racks.
(() => {
  const profile = workshopRackProfile;
  workshopRackProfile = (m, variant, first, end, radius, length, shots, time) => {
    if (variant !== 'fan') return profile(m,variant,first,end,radius,length,shots,time);
    const right = end + radius * 1.18;
    const spread = Math.max(0, ...Array.from(shots, shot => {
      const t = shot ? (time - shot.time) / .30 : 0;
      return t > 0 && t < 1 ? Math.sin(Math.PI * t) : 0;
    }));
    for (const outer of [true,false]) {
      const top = length * (outer ? .53 : .42);
      const reach = outer ? 4.12 : 1.93;
      m.push();
      m.t(right, outer ? -.91 : .91, .24);
      m.ry(spread * (outer ? .31 : .085));
      m.prism([[-.17,0],[1.14,0],[reach+1.16,top-.24],[reach,top+1.11],[.14,2.49]],
        -.77,.77,'y','l');
      m.pop();
    }
  };
})();
