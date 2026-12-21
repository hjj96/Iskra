'use strict';
// Native 3D helmet castings. Coordinates below are local to the common neck:
// +Y points through the visor, +Z goes up. All versions use the same head
// joint, face occlusion, module fitting and damage/assembly paths.
(() => {
  const recess = '#0a1421', lens = '#e0f9ff', white = '#edffff';

  // Horizontal slices: height, half width, front, rear and the two corner
  // cuts. Parallel ring edges keep every cheek planar even when it tapers.
  function motor(m,key,paint) {
    const first=m.prims.length;
    const result=paint();
    for(let i=first;i<m.prims.length;i++)m.prims[i].motor=key;
    return result;
  }
  function casing(m,rows,tone='m',visorOpening=false,swept=0){
    const points = rows.flatMap(([z,w,f,b,u,v = u]) => [
      [-w+v,b,z], [w-v,b,z], [w,b+v,z], [w,f-u,z],
      [w-u,f,z], [-w+u,f,z], [-w,f-u,z], [-w,b+v,z],
    ]);
    const ring = Array.from({length:8},(_,i)=>i);
    const sides = [ring,ring.map(i=>i+(rows.length-1)*8)];
    for (let row=0; row<rows.length-1; row++) for (const i of ring) {
      // A single U-shaped casting runs all the way down the temples.
      // Its opening is backed by the recessed optical bench.
      if(visorOpening && row===0 && i===4)continue;
      const a = row*8+i, b = row*8+(i+1)%8;
      if (swept && row===1 && (i===2 || i===6)) {
        // Form each fin from the side wall itself. The four edges of the
        // former panel remain welded into the crown, with no second shell.
        const side=i===2?1:-1, crest=points.length;
        points.push([side*(5.68+.21*swept),-7.22,10.43+.4*swept]);
        const wall=[a,b,b+8,a+8];
        for(let j=0;j<4;j++)sides.push([wall[j],wall[(j+1)%4],crest]);
      }else sides.push([a,b,b+8,a+8]);
    }
    if(visorOpening){
      // Return the three edges of the cutout into the visor well, sharing
      // the cheek vertices. There is no separate lid above the face.
      const k=points.length;
      for(const i of [4,5,12,13]){
        const [x,y,z]=points[i];
        points.push([x,y-.62,z]);
      }
      sides.push([4,k,k+2,12],[13,k+3,k+1,5],[12,k+2,k+3,13]);
    }
    // Preserve winding on the inside faces of the visor recess.
    sides[0]=ring.slice().reverse();
    const start=m.V.length;
    const panels=m.poly(points,sides,tone);
    for(let i=0;i<panels.length;i++) if(panels[i].v[0]!==start+sides[i][0]){
      panels[i].v.reverse();
      panels[i].n=panels[i].n.map(n=>-n);
    }
    return panels;
  }

  // Three independently cast pieces on one optical bench. The centre
  // block continues inside both sliding covers, so the neck is never
  // visible through the mask on an oblique view.
  function shell(m,rows,band=1,swept=0) {
    const rim=rows[band], brow=rows[band+1];
    const inside=([z,w,f,b,u,v=u])=>[z,w-.46,f-.52,b+.47,Math.max(.32,u-.46),Math.max(.38,v-.46)];
    const lower=inside(rim), upper=inside(brow);
    // Match the opening behind a steeply raked brow as well as a square
    // cabin. The common optical bench must never pierce a shallow roof.
    const insetEnd=(from,to,travel)=>{
      const t=Math.min(.76,travel/Math.abs(to[0]-from[0]));
      const a=inside(from), b=inside(to);
      const section=a.map((v,i)=>lerp(v,b[i],t));
      section[1]-=.48; section[2]-=.56; section[3]+=.36;
      return section;
    };
    const bench=casing(m,[insetEnd(rim,rows[band-1],.54),lower,upper,
      insetEnd(brow,rows[band+2],.93)],'d');
    const front=bench[2+8+4];
    m.mark('helmetBase',0,rim[3]+1.11,rim[0]);
    m.mark('helmetBrow',0,brow[2],brow[0]);
    m.mark('helmetChin',0,rim[2],rim[0]);
    motor(m,'jaw',()=>casing(m,rows.slice(0,band+1)));
    motor(m,'crown',()=>casing(m,rows.slice(band),'m',true,swept));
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
    a.glow(0,0,w*1.04,.42);
  }
  // The sight is a single instrument. Hard stops and a focus bar
  // replace the opposed wedges that suggested a pair of organic eyes.
  function scope(a,w,h) {
    a.fill(oct(w+.47,h+.48,.53),recess);
    a.fill(oct(w,h,.36),lens);
    a.fill(oct(w*.52,h*.56,.21),'#102233');
    a.glow(0,0,w*1.03,.31);
  }
  // The optic sits below a solid brow. All shoulders retain their travel
  // because the brow, mask and jaw are sections of one casting. At combat
  // scale the player can recognise the mass and the light pattern alone.
  function starter(m,style,r) {
    if(style==='box') {
      // Iskra: one broad cabin with two parallel light bars in a shared recess.
      const w=5.61+r*.46, c=1.04+.22*r;
      const a=shell(m,[
        [0,w-1.26,4.16,-3.69,1.12,1.07],
        [1.93,w,5.16,-4.84,c,1.24],
        [6.49+.12*r,w,5.16,-4.84,c,1.24],
        [8.11+.43*r,w-.89,4.19-r*.54,-4.46,.86,1.04],
      ]);
      const width=3.78+r*.24;
      a.fill(oct(width+.41,1.98,.37),recess);
      for(const row of [-1,1])a.fill(oct(width,.55,.13,0,row*.96),lens);
      a.glow(0,0,width*1.14,.42);
    } else if(style==='low') {
      // Goliath: low mantlet around a single reinforced range finder.
      const w=7.54+r*.29;
      const a=shell(m,[
        [0,w-1.39,4.36,-4.06,1.19],
        [1.36,w,5.84,-5.07,1.47,1.71],
        [5.32,w-.18,6.19,-5.07,1.64,1.71],
        [7.89+r*.46,w-1.77-.18*r,3.56,-4.66,1.32,1.71],
      ]);
      slit(a,5.03+r*.12,.88,.23);
    } else if(style==='mask') {
      // Pepel: broad iron jaw and a single squared thermal aperture.
      const w=5.74+.49*r;
      const a=shell(m,[
        [0,3.55,5.52,-2.94,1.09],
        [3.06,w-.37,6.36,-4.74,1.11,1.64],
        [7.72,w,5.68,-5.12,1.17,1.79],
        [9.18+r*.51,w-1.93+.11*r,2.09,-4.56,.85,1.41],
      ]);
      // A square-cornered bore is deliberately distinct from Razryad.
      a.fill(oct(2.57+r*.16,2.14,.24),recess);
      a.fill(oct(2.04+r*.16,1.88,.18),lens);
      a.fill(oct(1.12+r*.16,.98,.12),'#112135');
      a.glow(0,0,2.91,.37);
    } else if(style==='dome') {
      // Razryad: a tall induction head with a single ring aperture.
      const w=5.26+.38*r;
      const a=shell(m,[
        [0,w-1.10,3.34,-3.81,1.02,1.07],
        [1.01,w,5.65,-4.75,1.15,1.28],
        [7.03,w,5.23,-4.75,1.15,1.28],
        [8.52+r*.41,w-.99,3.51,-3.56,.84,.91],
      ]);
      const optic=radius=>Array.from({length:16},(_,i)=>[Math.cos(i*Math.PI/8)*radius,Math.sin(i*Math.PI/8)*radius]);
      a.fill(oct(3.47,2.80,.71),recess);
      a.fill(optic(2.17+.12*r),lens);
      a.fill(optic(1.21+.08*r),'#102233');
      a.glow(0,0,3.06,.40);
    } else if(style==='wedge') {
      // Osa: the whole helmet is a swept wedge. The narrow front protects
      // the tip of a needle-shaped sensor and opens into a broad rear.
      const w=5.49+.41*r;
      const a=shell(m,[
        [0,w-2.46,4.55,-3.32,1.07,1.22],
        [1.19,w-.91,6.35,-4.55,1.14,1.21],
        [5.31,w,7.04,-5.23,1.58,1.27],
        [9.19+r*.19,w-2.73,-2.46,-6.57,.82,1.06],
      ],1,r+1);
      a.fill(oct(3.24,1.57,.52),recess);
      a.fill(oct(2.92,.82,.29),lens);
      a.glow(0,0,3.45,.49);
    } else {
      // Omega: crown flares up to a wide T, the chin stops close to the
      // neck to leave both upper arms legible when the fan opens.
      const w=6.28+.49*r;
      const a=shell(m,[
        [0,w-2.86,3.94,-3.57,1.12],
        [1.28,w-1.19,5.71,-4.49,1.01,1.76],
        [6.87,w,5.98,-5.11,1.37,2.03],
        [8.79+r*.48,w-1.61+.49*r,3.99,-4.61,1.42,1.47],
      ]);
      const gate=(u,t,y,b,j)=>[[-u,t],[u,t],[u,y],[j,y],[j,b],[-j,b],[-j,y],[-u,y]];
      a.fill(gate(4.21,1.99,-.48,-2.32,1.52),recess);
      a.fill(gate(3.76,1.49,.18,-1.94,.72),lens);
      a.glow(0,.66,3.82,.43);
    }
  }

  function tactical(m,style,r) {
    const heavy=style==='low', flame=style==='mask', fast=style==='wedge';
    const w=(heavy?6.86:fast?5.56:6.14)+r*.48;
    const f=(fast?7.11:flame?6.84:6.46)+r*.17;
    const jaw=flame?2.54:heavy?1.39:1.88,brow=jaw+3.74;
    const a=shell(m,[
      [0,w-(flame?3.18:2.33),f-1.46,-3.38,.88,1.31],
      [jaw,w-.69,f-.76,-4.65,.91,1.94],
      [brow,w,f,-5.45,1.49,1.97],
      [brow+(heavy?2.32:3.26)+r*.48,w-(heavy?1.19:2.33),f-(fast?6.23:4.26)-r*.39,-4.87,1.14,1.51],
    ]);
    const v=w-2.29;
    // A single armoured horizontal targeting window and a lower finder.
    a.fill(oct(v+.52,1.51,.55),recess);
    a.fill([[-v,.68],[v,.68],[v,-.08],[v-.53,-.51],[.89,-.51],
      [.62,-1.03],[-.62,-1.03],[-.89,-.51],[-v+.53,-.51],[-v,-.08]],lens);
    a.glow(0,0,v*.89,.48);
  }

  function radar(m,style,r) {
    const w=(style==='dome'?6.48:5.81)+r*.49, roof=6.92+r*.21;
    const a=shell(m,[
      [0,w-1.29,3.98,-3.32,1.24,1.3],
      [1.32,w,5.67,-4.88,1.64,2.77],
      [5.23,w,5.19,-4.88,1.64,2.77],
      [roof,w-1.59,3.27,-3.54,.99,1.64],
    ]);
    const extent=w-2.08;
    a.fill(oct(extent,1.28,.53),recess);
    a.fill(oct(extent-.44,.38,.20),'#558797');
    a.fill(oct(.74,1.01,.31),white,'radarCursor');
    a.glow(0,0,2.63,.57);
    a.mark('radarLimitL',1.55-extent);a.mark('radarLimitR',extent-1.55);
    // One keyed centre socket accepts a mast, a crossbar or an open frame.
    m.push();m.t(0,-.90,roof);m.sc(r===0?.85:1,1.21,.96);
    m.mark('helmetSweep',0,0,.24);
    motor(m,'aerial',()=>workshopRadarAntenna(m,.24,0,w+.12,r));
    m.pop();
  }

  function visor(m,style,r) {
    const induction=style==='dome';
    const w=(induction?6.84:6.41)+r*.51;
    const shoulder=induction?2.13:1.13;
    const a=shell(m,[
      [0,w-2.8,3.08,-3.52,1.34],
      [1.69,w,6.51,-4.85,shoulder,2.66],
      [5.64,w,6.25,-4.87,shoulder,2.66],
      [7.03+r*.37,w-(induction?1.86:1.26),3.12,-4.56,.94,1.36],
    ]);
    const v=w-shoulder-.64;
    a.fill(oct(v+.56,1.69,.55),recess);
    a.fill(oct(v,.58,.29),lens);
    // Cold idle glass. Only the powered beam gets the short red flare.
    a.fill(oct(v,.58,.29),'#ff3f58','visorFlash');
    a.fill(oct(v-.46,.21,.17),white);
    for(const s of [-1,1]) {
      const x=s*v*.62;
      a.port(s===1?'eyeR':'eyeL',x);
      a.glow(x,0,3.21,.42);
      const charge=m.glow(a.front,...a.at(x,0),3.38,'#ff334d',0);
      charge.helmetMotion='visorLight';
    }
    if(r===2) {
      // A matched pair of guides, both travelling in the plane of the lens.
      for (const sign of [-1,1]) {
        a.fill(oct(v-.10,.29,.12,0,sign*1.03),'#51667e','visorShutter',sign);
        a.mark(sign>0?'visorShutterTop':'visorShutterBottom',0,sign*1.03);
      }
    }
  }

  function guard(m,r) {
    // Tall tapered cheek planes turn the entire mask into a shield.
    // These facets replace the two intersecting cheek meshes.
    const w=6.49+.51*r,tip=7.06+.28*r;
    const a=shell(m,[
      [0,3.54,4.76,-3.56,1.34,1.26],
      [1.32,w-1.41,6.17,-4.32,w-3.68,1.62],
      [tip,w,5.63,-5.24,w-2.27,1.89],
      [tip+1.90,w-.74,4.29,-4.73,w-2.86,1.87],
    ]);
    a.fill(oct(1.74,2.52,.83),recess);
    a.fill(oct(.70+.04*r,1.93+.13*r,.42),lens);
    a.glow(0,0,2.81,.50);
  }

  function hacker(m,r,variant) {
    const w=4.98+r*.28;
    const a=shell(m,[
      [0,w-1.11,3.98,-3.44,1.06],
      [1.67,w,5.81,-4.37,1.16,1.31],
      [5.42,w,5.77,-4.37,1.16,1.31],
      [7.6+r*.33,w-1.21,2.46,-3.92,.94,1.03],
    ]);
    const span=2.79+r*.21;
    a.fill(oct(span+.82,1.62,.45),recess);
    a.fill(oct(span,1.12,.24),lens);
    a.fill(oct(span-.66,.49,.15),'#0a1a2c');
    a.glow(0,0,span*1.07,.26);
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
    const w=5.98+r*.62;
    const a=shell(m,[
      [0,w-2.41,3.73,-3.67,1.19],
      [1.42,w-1.31,5.04,-4.56,1.23,1.81],
      [4.16,w,6.37,-5.26,1.52,2.41],
      [7.94+r*.37,w-.48,4.11,-4.77,1.39,1.84],
      [8.52+r*.37,w-1.23,3.46,-4.00,1.23,1.60],
    ],2);
    const v=w-2.46, count=1+r;
    a.fill(oct(v+.31,1.34,.52),recess);
    const spacing=2*v/count;
    for(let i=0;i<count;i++) {
      const x=(i-r*.5)*spacing;
      a.fill(oct(spacing*.5-.38,.79,.29,x),lens);
      a.glow(x,0,2.42,.41);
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
    const z=35.54;
    m.mark('neck',0,0,33.8);
    m.cyl(3.41,3.06,32.6,z+.24,8,'d');
    m.push();m.t(0,0,z);
    if (branch) evolved(m,style,branch,rank-3,look.parts.head.variant);
    else starter(m,style,rank);
    m.pop();
  };
})();
