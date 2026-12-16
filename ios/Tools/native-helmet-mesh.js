'use strict';
// Native 3D helmet castings. Coordinates below are local to the common neck:
// +Y points through the visor, +Z goes up. All versions use the same head
// joint, face occlusion, module fitting and damage/assembly paths.
(() => {
  const recess = '#0a1421', lens = '#aff4ff', white = '#edffff';

  // Horizontal slices: height, half width, front, rear and the two corner
  // cuts. Parallel ring edges keep every cheek planar even when it tapers.
  function shell(m, rows, band = 1) {
    const points = rows.flatMap(([z,w,f,b,u,v = u]) => [
      [-w+v,b,z], [w-v,b,z], [w,b+v,z], [w,f-u,z],
      [w-u,f,z], [-w+u,f,z], [-w,f-u,z], [-w,b+v,z],
    ]);
    const ring = Array.from({length:8},(_,i)=>i);
    const sides = [ring,ring.map(i=>i+(rows.length-1)*8)];
    for (let row=0; row<rows.length-1; row++) for (const i of ring) {
      const a = row*8+i, b = row*8+(i+1)%8;
      sides.push([a,b,b+8,a+8]);
    }
    const panels=m.poly(points,sides,'m');
    const lower=rows[band], upper=rows[band+1];
    const front=panels[2+band*8+4];
    const mid=(lower[0]+upper[0])/2;
    const surface=z=>lerp(lower[2],upper[2],(z-lower[0])/(upper[0]-lower[0]));
    const at=(x,dz)=>[x,surface(mid+dz),mid+dz];
    const point=(x,dz)=>m.P(...at(x,dz));
    const mark=(key,x=0,dz=0)=>m.mark(key,...at(x,dz));
    const port=(key,x=0,dz=0)=>m.anchor(key,...at(x,dz),0,1,0,front);
    const fill=(profile,color,motion,phase=0)=>m.dec(front,{
      k:'inlay',pts:profile.map(v=>point(...v)),col:color,helmetMotion:motion,phase,
      reveal:motion==='visorFlash'?0:1,
    });
    const glow=(x,dz,r,power)=>m.glow(front,...at(x,dz),r,'#93e7ff',power);
    mark('head');
    mark('headOptic');
    return {front,mid,fill,glow,mark,port,at};
  }

  function oct(w,h,cut,x=0,z=0) {
    return [[-w+cut,-h],[w-cut,-h],[w,-h+cut],[w,h-cut],[w-cut,h],
            [-w+cut,h],[-w,h-cut],[-w,-h+cut]].map(([u,v])=>[x+u,z+v]);
  }
  function slit(a,w,h=.64,cut=.28) {
    a.fill(oct(w+.47,h+.55,cut+.24),recess);
    a.fill(oct(w,h,cut),lens);
    a.glow(0,0,w*1.17,.54);
  }
  function split(a,w,h=.67,gap=.58,slant=0) {
    a.fill(oct(w+.48,h+slant+.58,.46),recess);
    for(const side of [-1,1]) {
      a.fill([[gap,-h],[w-.38,-h+slant],[w,-h+slant+.38],
        [w,h+slant],[gap+.24,h-.08]].map(([x,z])=>[side*x,z]),lens);
      a.glow(side*(w+gap)/2,slant*.5,w*.77,.50);
    }
  }
  function cheeks(m,x0,x1,profile,tone='m') {
    for(const side of [-1,1]) {
      m.push();m.sc(side,1,1);
      m.prism(profile,x0,x1,'x',tone);
      m.pop();
    }
  }
  // Slim temple fairings are anchored inside the shell, never in the visor.
  function temples(m,w,z,level,back) {
    if (!level) return;
    cheeks(m,w-.18,w+.71+.24*level,
      level===1 ? [[back+.5,z-1.3],[.85,z-1.3],[1.69,z-.45],[1.69,z+1.09],[back+.5,z+1.09]]
        : [[back,z-1.57],[1.14,z-1.57],[2.12,z-.63],[2.12,z+1.28],[back+.89,z+1.84],[back,z+.93]],'d');
  }

  function starter(m,style,r) {
    if(style==='box') {
      // Iskra keeps the familiar single uninterrupted light. The short
      // lower chamfer seats it below the leading edge of the crown.
      const w=5.75+r*.35, depth=5.2+r*.24;
      const a=shell(m,[
        [0,w-1.05,depth-1.32,-3.69,1.04],
        [1.71,w,depth,-4.73,1.22+r*.22,1.53],
        [5.50,w,depth+.19,-4.73,1.22+r*.22,1.53],
        [7.23+r*.31,w-.78,depth-1.38-r*.22,-4.14,.90,1.24],
      ]);
      slit(a,3.8+r*.16,.71,.29);
      temples(m,w,3.65,r,-3.11);
    } else if(style==='low') {
      // Goliath. A broad top plate and a short jaw leave a gap between
      // the fenders and the head, also on the narrow shoulder carriage.
      const w=7.10+r*.25;
      const a=shell(m,[
        [0,w-1.36,3.98,-3.85,1.23],
        [1.23,w-.63,5.27,-4.72,1.09,1.33],
        [4.18,w-.43,5.53,-4.95,1.32,1.64],
        [4.67,w,6.53+r*.27,-5.17,1.57,1.65],
        [6.20+r*.35,w-.19,6.02-r*.22,-4.82,1.28,1.41],
      ]);
      split(a,4.68+r*.16,.60,.48);
      if(r) cheeks(m,w-1.48,w+.49*r,[[-2.64,1.04],[1.04+r,1.04],
        [1.73+r,3.44],[1.73+r,4.63],[-2.64,4.63]],'d');
    } else if(style==='mask') {
      // Pepel. Diagonal eyes share a single recessed face above the jaw.
      const w=5.53+.22*r;
      const a=shell(m,[
        [0,2.50,5.21,-2.39,.62],
        [3.18,w-.38,6.35,-4.21,.86,1.66],
        [6.77,w,6.03,-4.94,1.13,1.77],
        [8.71+r*.26,w-1.55,2.24,-4.28,1.15,1.58],
      ]);
      split(a,3.46+.19*r,.57,.45,.61);
      if (r) cheeks(m,w-1.47,w+.53*r,[[-2.94,1.31],[2.17,1.31],[4.06,3.35],
        [2.41,4.21],[-3.03,5.3+.86*r]],'d');
    } else if(style==='dome') {
      // Razryad. Octagonal induction hood, two lit cells in a common port.
      const w=6.01+.22*r;
      const a=shell(m,[
        [0,w-1.43,4.26,-3.79,1.66,1.85],
        [1.38,w,5.35,-4.93,2.50,2.86],
        [5.23,w,5.35,-4.93,2.50,2.86],
        [7.76+r*.23,w-2.07,3.08,-3.05,1.58,1.8],
      ]);
      a.fill(oct(2.98,1.55,.61),recess);
      for(const z of [-.61,.61]) a.fill(oct(2.22+.13*r,.39,.2,0,z),lens);
      a.glow(0,0,3.85,.54);
      temples(m,w,3.39,r,-2.03);
    } else if(style==='wedge') {
      // Osa. Cut the point off the nose so the single lens stays visible
      // during a turn. Low, swept vanes stay clear of both shoulder seats.
      const w=4.97+.19*r;
      const a=shell(m,[
        [0,w-1.88,4.44,-3.1,1.15],
        [1.22,w-.04,6.70,-4.89,2.44,1.13],
        [5.45,w,6.34,-5.24,2.44,1.27],
        [6.98+r*.28,w-1.53,1.88,-4.46,1.47,1.25],
      ]);
      a.fill(oct(1.97,1.94,.97),recess);
      a.fill(oct(1.30,1.27,.64),lens);
      a.fill(oct(.65,.65,.36),white);
      a.glow(0,0,3.5,.71);
      if(r) cheeks(m,w-.94,w+.53,[[-4.32-r,4.28],[-1.42,2.9],[1.96,3.42],
        [1.46,4.76],[-4.08-r,5.53+r*.54]],'d');
    } else {
      // Omega. The vertical return of the optic replaces the loose halo.
      const w=5.77+.31*r;
      const a=shell(m,[
        [0,w-2.36,3.99,-3.97,1.1],
        [1.29,w-.49,5.67,-4.79,1.04,1.78],
        [6.20,w,5.89,-4.82,1.5,1.89],
        [8.02+r*.55,w-2.67,2.77,-4.04,1.34,1.33],
      ]);
      const gate=(u,t,y,b,j)=>[[-u,t],[u,t],[u,y],[j,y],[j,b],[-j,b],[-j,y],[-u,y]];
      a.fill(gate(3.77,1.68,-.46,-1.98,1.32),recess);
      a.fill(gate(3.21,1.21,.06,-1.53,.61),lens);
      a.glow(0,.35,4.22,.55);
      if(r) cheeks(m,w-1.18,w+.30+.43*r,[[-4.27,1.82],[2.21,2.32],[2.32,4.33],
        [-2.49,6.53+r*1.03],[-4.27,6.44+r*1.03]],'d');
    }
  }

  // Tactical. The optic follows the V in the prow. The heavy, flame and
  // interceptor bases keep different profiles when fitted with the same AI.
  function tactical(m,style,r) {
    const heavy=style==='low', flame=style==='mask', fast=style==='wedge';
    const w=(heavy?6.83:fast?5.44:6.11)+r*.45;
    const f=(fast?7.23:flame?6.74:6.30)+r*.28;
    const jaw=flame?2.45:heavy?1.09:1.55, brow=jaw+3.49;
    const a=shell(m,[
      [0,w-(flame?3.5:1.98),f-.95,-3.12,.84,1.44],
      [jaw,w-.64,f-.91,-4.55,1.03,1.61],
      [brow,w,f,-5.62,heavy?1.57:1.28,1.73],
      [brow+(heavy?1.60:2.6)+r*.52,w-(heavy?.83:1.83),f-(fast?6.14:3.36)-r*.48,-4.73,1.12,1.5],
    ]);
    const v=w-2.27;
    if(flame) {
      split(a,v,.53,.45,.56);
    } else {
      const chevron=(x,h,d)=>[[-x,h+d],[0,h-.23],[x,h+d],[x,-h+d],
        [.75,-h-.39],[-.75,-h-.39],[-x,-h+d]];
      a.fill(chevron(v+.46,1.06,.53),recess);
      a.fill(chevron(v,.55,.49),lens);
      a.glow(0,-.18,v*1.03,.59);
    }
    const rear=heavy ? -3.49 : -4.31-.23*r;
    if(fast || r>0) cheeks(m,w-1.42,w+.33+.29*r,[
      [rear,brow-.45],[.8,1.4],[2.78,1.78],[3.77,brow-.43],[rear,brow+1.6+r*.57]
    ],'d');
  }

  function radar(m,style,r) {
    const w=(style==='dome'?6.62:5.82)+r*.36, roof=6.31+r*.24;
    const a=shell(m,[
      [0,w-1.29,3.98,-3.32,1.24,1.3],
      [1.32,w,5.13,-4.64,1.42,2.38],
      [4.93,w,5.32,-4.64,1.42,2.38],
      [roof,w-1.59,3.27,-3.54,.99,1.64],
    ]);
    const extent=w-2.08;
    a.fill(oct(extent,1.28,.53),recess);
    a.fill(oct(extent-.44,.38,.20),'#558797');
    a.fill(oct(.74,1.01,.31),white,'radarCursor');
    a.glow(0,0,2.82,.76);
    a.mark('radarLimitL',1.55-extent);a.mark('radarLimitR',extent-1.55);
    // One keyed centre socket accepts a mast, a crossbar or an open frame.
    m.push();m.t(0,-.85,roof);m.sc(1,1.33,.81);
    workshopRadarAntenna(m,.24,0,w+.12,r);
    m.pop();
  }

  function visor(m,style,r) {
    const induction=style==='dome';
    const w=(induction?6.89:6.42)+r*.51;
    const shoulder=induction?2.13:1.13;
    const a=shell(m,[
      [0,w-2.8,3.08,-3.52,1.34],
      [1.93,w,6.54,-4.85,shoulder,2.26],
      [5.46,w,6.30,-4.87,shoulder,2.26],
      [6.20+r*.22,w-(induction?1.67:.76),4.88,-4.56,.94,1.36],
    ]);
    const v=w-shoulder-.64;
    a.fill(oct(v+.56,1.69,.55),recess);
    a.fill(oct(v,.74,.36),lens);
    // Cold idle glass. Only the powered beam gets the short red flare.
    a.fill(oct(v,.74,.36),'#ff3f58','visorFlash');
    a.fill(oct(v-.46,.26,.18),white);
    for(const s of [-1,1]) {
      const x=s*v*.62;
      a.port(s===1?'eyeR':'eyeL',x);
      a.glow(x,0,3.77,.52);
      const charge=m.glow(a.front,...a.at(x,0),3.38,'#ff334d',0);
      charge.helmetMotion='visorLight';
    }
    if(r>0) cheeks(m,w-1.15,w+.29*r,[[-3.71,3.17],[-1.28,.92],[3.27,2.05],
      [3.27,5.46],[-3.71,5.94]],'d');
    if(r===2) {
      // A matched pair of guides, both travelling in the plane of the lens.
      for (const sign of [-1,1]) {
        a.fill(oct(v-.10,.29,.12,0,sign*1.03),'#51667e','visorShutter',sign);
        a.mark(sign>0?'visorShutterTop':'visorShutterBottom',0,sign*1.03);
      }
    }
  }

  function guard(m,r) {
    const w=5.39+r*.27, roof=7.39+.29*r;
    const a=shell(m,[
      [0,w-1.67,4.05,-3.58,1.11],
      [1.54,w-.18,5.55,-4.91,1.64,1.52],
      [5.89,w,5.26,-5.10,1.79,1.64],
      [roof,w-1.37,2.85,-3.67,1.4,1.45],
    ]);
    a.fill(oct(1.71,1.93,.74),recess);
    a.fill(oct(.74,1.50,.35),lens);
    a.glow(0,0,3.06,.62);
    // Two full-height tapered guards leave the central observation slit open.
    const tip=6.49+r*1.01;
    for(const side of [-1,1]) {
      m.push();m.sc(side,1,1);
      const inner=2.58+.22*r;
      // The guard slopes under the jaw. Its projecting lower edge is visible
      // head-on, unlike the hacker blades which extend upward at the rear.
      m.prism([[inner,.94],[w+.28,1.02],[w+1.22+r*.18,4.78],
        [w+.41,tip],[w-1.39,tip],[inner,4.11]],-1.89,5.4+.11*r,'y','m');
      m.pop();
    }
  }

  function hacker(m,r,variant) {
    const w=4.98+r*.28;
    const a=shell(m,[
      [0,w-1.11,3.98,-3.44,1.06],
      [1.67,w,5.81,-4.37,1.16,1.31],
      [5.42,w,5.77,-4.37,1.16,1.31],
      [7.6+r*.33,w-1.21,2.46,-3.92,.94,1.03],
    ]);
    const span=2.86+r*.21;
    a.fill(oct(span+.57,1.48,.5),recess);
    for (const side of [-1,1]) {
      a.fill([[span,.93],[span,-.93],[span-1.17,-.93],[.71,-.25],[.71,.25],[span-1.17,.93]]
        .map(([x,z])=>[x*side,z]),lens);
      a.glow(side*(span-.92),0,2.56,.52);
    }
    a.port('hackEmitter');a.mark('hackerShoe');
    // Single receiver blades with a stepped outline. Variants change the
    // casting, so they also stay identifiable without coloured armour.
    const reach=variant==='reach', plated=variant==='armored', command=variant==='false-command';
    const h=7.48+2.10*r+(reach?1.91:plated?-.81:command?.66:0);
    // Limit the moving tips to the common shoulder clearance. The swept
    // and armoured receivers have a shorter opening arc than the thin one.
    const x=w+1.54+.26*r+(plated ? .37 : reach ? -.37 : command ? -.68 : 0);
    const angle=[.083,.123,.155][r]*(command ? .55 : plated ? .72 : 1);
    const foot=1.47-.27*r;
    let blade, slot, rear;
    if(command) {
      // Raked aerials, cut level at the top, with a matching swept aperture.
      rear=-5.33;
      blade=[[rear,h-2.86],[-1.21,foot],[1.83,foot],[1.83,4.23],[-1.86,h],[rear,h]];
      slot=[[-4.34,h-2.98],[-2.73,h-2.98],[-3.45,h-.87],[-4.56,h-.87]];
    } else if(reach) {
      rear=-2.77;
      blade=[[rear,3.89],[-1.79,foot],[1.09,foot],[1.09,4.15],[-.41,h],[rear,h-.46]];
      slot=[[-2.08,4.38],[-1.17,4.38],[-1.17,h-1.11],[-2.08,h-1.11]];
    } else if(plated) {
      rear=-3.48;
      blade=[[rear,3],[-1.72,foot],[1.78,foot],[3.1,3.06],[3.1,h-1.72],
        [1.32,h],[rear+1.01,h],[rear,h-.89]];
      slot=[[-2.51,h-2.79],[1.96,h-2.79],[1.16,h-1.57],[-2.51,h-1.57]];
    } else {
      rear=-3.37;
      blade=[[rear,foot+1.74],[-1.54,foot],[1.26,foot],[1.26,4.34],
        [.48,h-.71],[rear+.92,h],[rear,h-.81]];
      slot=[[-2.58,h-2.48],[-.30,h-2.89],[-.30,h-1.59],[-2.58,h-1.18]];
    }
    for (const s of [-1,1]) {
      m.push();m.sc(s,1,1);
      const face=m.prism(blade,w-.51,x,'x',plated?'m':'d').t;
      m.dec(face,{k:'inlay',pts:slot.map(([y,z])=>m.P(x,y,z)),col:recess,
        helmetMotion:'hackerBlade',phase:s*angle});
      const suffix=s<0?'L':'R';
      m.mark('hackerHinge'+suffix,w-.2,-.55,3.14);
      m.mark('hackerHinge'+suffix+'Axis',w-.2,.45,3.14);
      m.mark('hackerWing'+suffix,x-.3,rear+1.07,h-.74);
      m.pop();
    }
  }

  function cascade(m,r) {
    // A broad two-storey brow. The bank of sensors sits in the upper face
    // of the casting, so the apertures are visible even from high angles.
    const w=5.99+r*.54;
    const a=shell(m,[
      [0,w-2.41,3.73,-3.67,1.19],
      [1.65,w-.88,5.44,-4.56,1.41,1.98],
      [4.36,w,5.93,-5.12,1.51,2.32],
      [7.94+r*.37,w-.48,4.11,-4.77,1.39,1.84],
      [8.52+r*.37,w-1.23,3.46,-4.00,1.23,1.60],
    ],2);
    const v=w-2.46, count=1+r;
    a.fill(oct(v+.31,1.34,.52),recess);
    const spacing=2*v/count;
    for(let i=0;i<count;i++) {
      const x=(i-r*.5)*spacing;
      a.fill(oct(spacing*.5-.38,.79,.29,x),lens);
      a.glow(x,0,2.92,.51);
    }
    a.port('cascadeEmitter',r===1?spacing*.5:0);
  }

  function evolved(m,style,branch,r,variant) {
    switch(branch) {
      case 'A': return tactical(m,style,r);
      case 'B': return radar(m,style,r);
      case 'C': return visor(m,style,r);
      case 'D': return guard(m,r);
      case 'E': return hacker(m,r,variant);
      case 'F': return cascade(m,r);
      default: throw new Error('Unsupported helmet branch '+branch);
    }
  }

  ROBOT_RIG.head = (m,look,layout,pose) => {
    const {rank,branch}=look.parts.head;
    const style=styleOf(look).head;
    const z=35.12;
    m.mark('neck',0,0,33.8);
    m.cyl(3.08,3.08,32.6,z+.18,8,'d');
    m.push();m.t(0,0,z);
    if (branch) evolved(m,style,branch,rank-3,look.parts.head.variant);
    else starter(m,style,rank);
    m.pop();
  };
})();
