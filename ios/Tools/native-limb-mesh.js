'use strict';
// Native graphite arm castings. The shared workshop rig owns the two 9-unit
// links, their poses, and the coordinate frames used by detachable modules.
(() => {
  // The shared builder orients each face away from its centroid. On
  // concave cutouts (disk spokes, orbital cradles and open collars), an
  // inner wall can face the wrong way. Follow the winding of the end cap
  // for every slot extrusion, including those mirrored on the other arm.
  const prism = Mesh.prototype.prism;
  Mesh.prototype.prism = function(...args) {
    const solid = prism.apply(this,args);
    if (!this.slot) return solid;
    const cap = solid.b.v;
    for (const wall of solid.s) {
      const alongCap = wall.v.some((v,i,ring) => {
        const j=cap.indexOf(v);
        return j>=0 && cap[(j+1)%cap.length]===ring[(i+1)%ring.length];
      });
      if (alongCap) {
        wall.v.reverse();
        wall.n = wall.n.map(n => -n);
      }
    }
    return solid;
  };

  // A single solid with bevels along its length. Equal cuts on the two
  // ends of each corner keep each change of section on planar facets.
  function loft(m, rings, tone) {
    const ring = [0,1,2,3,4,5,6,7];
    const faces = [ring,ring.map(i => (rings.length-1)*8+i)];
    for (let k=0; k<rings.length-1; k++) for (const i of ring) {
      const a=k*8+i, b=k*8+(i+1)%8;
      faces.push([a,b,b+8,a+8]);
    }
    // An angled casting can bend past its centroid. Orient each strip
    // from the end cap, even when the mesh is mirrored on the left side.
    faces[0] = ring.slice().reverse();
    const start = m.V.length;
    const panels = m.poly(rings.flat(),faces,tone);
    const flipped = i => panels[i].v[0] !== start+faces[i][0];
    const reverse = flipped(0);
    for (let i=1; i<panels.length; i++) if (flipped(i) !== reverse) {
      panels[i].v.reverse();
      panels[i].n = panels[i].n.map(n => -n);
    }
    return panels;
  }

  const deck = {
    deck(m, half, pad, roof, depth, variant, reveal) {
      // The centre of the landing is invariant. Outside the axle the load
      // paths are different: a low skid, a swept vane, a box girder or a
      // deep shoulder guard. This identity remains visible from behind.
      const style=m.saddle || 'box', k=Math.max(0,(m.fittedRank||0)-3);
      const tank = style==='A';
      const start = Math.min(half-.30, pad-3.18);
      const top = roof+.78;
      // [length of landing, fore, aft, cantilever, tip scale, sweep, drop]
      const seats = {
        box:[2.04,5.25,-3.93,1.53,.61,-.18,.41],
        wide:[2.13,7.24,-6.56,.86,.75,.22,.71],
        oct:[2.05,4.22,m.inductors ? -11.88 : -5.82,1.25,.84,-.16,.52],
        slim:[1.17,4.51,-4.99,6.58,.20,-6.08,.69],
        grill:[3.62,8.48,-6.15,1.27,.91,1.32,.37],
        sleek:[1.47,5.12,-4.70,6.35,.49,2.4,1.46],
        A:[2.64,6.83,-5.76,4.11+.42*k,.84,.57,1.36],
        B:[1.34,5.63,-6.14,5.64+1.28*k,.22,-7.16,.65],
        C:[2.14,7.88,-4.53,1.21,.88,.62,.34],
        D:[3.39,8.05,-6.33,3.29,.89,1.52,.62],
        E:[1.14,4.66,-3.96,1.94,.39,3.45,.88],
      };
      const [reach,front,rear,span,tip,sweep,drop]=seats[style];
      // The inclined underside is tangent to the clearance circle around
      // the disk. Its centre sits 1.15 forward of the rack axis.
      const underside = y => (tank ? 34.18 : 33.98)-.08*(y-1.15);
      // Even at the swept tip the guard must clear every shoulder bearing.
      const limit = (top-34.072)*(1-tip)+.08*sweep+.045+(tank ? .20*tip : 0);
      const profile = [
        [rear+.67,top],[front-1.44,top],[front,top-1.44],
        [front,underside(front)+.24],[front-.61,underside(front-.61)],
        [rear+.46,underside(rear+.46)],[rear,underside(rear)+.25],[rear,top-.36],
      ];
      const section = (x,r,height,dy=0) => profile.map(([y,z]) => [x,y*r+dy,height+(z-top)*r]);
      const root = Math.min(start-1.65,half*.74);
      const hood = loft(m,[section(root,.69,32.91), section(start,1,top),
        section(pad+reach,1,top), section(pad+reach+span,tip,top-Math.min(drop,limit),sweep)],'m');
      // Keep the receiver outlined, with a single wide, light-catching edge.
      for (const f of [hood[12],hood[13],hood[20],hood[21]]) f.tone='d';
      if (tank) {
        const joint=pad+reach+span, tip=joint+2.6;
        // Beyond the swept shoulder, the return slopes below the disk.
        // Its inner wall begins outside the heavy arm's entire reach in X.
        m.prism([[joint-.32,top-1.42],[joint-.32,top-3.20],[tip-.6,top-6.82],
                 [tip,top-6.44],[tip-.53,top-4.05]],-2.9,4.78,'y','m');
      }
      if (m.inductors) {
        // Two rear electrodes. Their front wall stays behind the swept
        // volume of every rotating shoulder weapon, leaving the sockets free.
        const level=m.fittedRank, x=pad-.43, y=-9.52;
        const height=top+9.3+level*1.25;
        const ring=(w,d,z)=>workshopArmSection(w,d,.53).map(([a,b])=>[x+a,y+b,z]);
        loft(m,[ring(2.21,1.85,top-.62),ring(2.21,1.85,top+1.11),
                ring(1.87,1.69,top+1.72)],'d');
        // One telescoping contact on each side. The bottom .68 units stay
        // inside the fixed insulator even at full extension (1.72).
        const first=m.prims.length;
        loft(m,[ring(1.68,1.44,top-.68),ring(1.68,1.44,height-.79),
                ring(1.16,.96,height)],'m');
        for (let i=first;i<m.prims.length;i++) m.prims[i].motor='reactorPosts';
      }
      if (style==='wide') {
        // The outer end turns down beyond the swept shoulder bearing.
        // Cut the corners of a single end casting, not a row of plates.
        const x=pad+reach+.56;
        const cheek=(i,r,z)=>[[-5.34,2.89],[4.72,2.89],[6.88,.69],[6.88,-1.63],
                              [4.24,-3.96],[-5.1,-3.96],[-6.43,-2.14],[-6.43,1.62]]
                        .map(([u,v])=>[x+i,u*r,top+z+v*r]);
        loft(m,[cheek(-.89,.72,-2.64),cheek(.36,1,-2.89),cheek(4.27,1,-2.89),
                cheek(6.09,.65,-3.64)],'m');
      }
      if (style==='sleek') {
        // The underside is one folded return. Join both ends to the
        // landing, keeping the triangular cut-through clear of the bearing.
        const e=pad+reach+span;
        const section=(x,y,z,halfHeight)=>workshopArmSection(1.72,halfHeight,.49)
          .map(([u,v])=>[x,y+u,top+z+v]);
        loft(m,[section(pad+reach-.52,1.9,-1.62,1.19),
                section(pad+reach+1.85,1.91,-6.27,1.27),
                section(pad+reach+2.72,1.98,-6.27,1.27),
                section(e-.27,2.38,-1.92,.88)],'m');
      }
      if (style==='D') {
        // A short weight hangs from the outer edge, well beyond the disk.
        const end=pad+reach+span, z=top-2.91, tail=5.28+.32*k;
        const stop=(x,h)=>[[-tail+.76,2.71],[tail-.51,2.71],[tail+1.35,.61],
          [tail+1.35,-1.58],[tail+.18,-2.71],[-tail+.41,-2.71],
          [-tail,-1.88],[-tail,1.88]].map(([u,v])=>[x,u*h,z+v*h]);
        loft(m,[stop(end-.48,.84),stop(end+.18,1),stop(end+1.91,1),stop(end+2.71,.68)],'m');
      }
      // Keep the fitted inlay coplanar with the flat landing on each side.
      if (m.fittedShell) insetArmorPanel(m,hood[10],.82);
      if (variant) paintModuleRarity(m,hood[11],variant,[pad-.91,front-.72,top-.72],
        [1.32,0,0],[0,.49,-.49],reveal);
    },
    cover(m) {
      // Both bare and fitted cores accept this identical blank. Its origin
      // is the bearing centre. Removal only takes the dark key with it.
      m.push(); m.t(m.slot === 'shL' ? 1.11 : -1.11,0,0);
      m.prism(workshopArmSection(1.84,1.34,.59),-1.98,-1.69,'z','d');
      m.pop();
    }
  };

  function link(m, rings, tone='m') {
    return loft(m,rings.map(([z,w,d,cut,x0=0,y0=0]) =>
      workshopArmSection(w,d,cut).map(([x,y])=>[x+x0,y+y0,z])),tone);
  }

  function bearing(m, radius, half) {
    m.push();
    m.ry(Math.PI/2);
    m.rz(Math.PI/8);
    const pin=m.cyl(radius,radius,-half,half,8,'d');
    pin.cap0.tone=pin.cap1.tone='m';
    m.pop();
  }

  // Secondary limbs use the same two nine-unit links and tool axis as
  // a primary arm. The vertical gap lets the three rows read in silhouette.
  // Bake each hinge separately for the native opening, fan and recoil.
  workshopAuxArms = (m,ly,ps,rank,variant) => {
    const reach=9;
    const advance=(p,turn,pitch)=>[
      p[0]+reach*Math.cos(turn)*Math.cos(pitch),
      p[1]+reach*Math.sin(turn)*Math.cos(pitch),
      p[2]+reach*Math.sin(pitch),
    ];
    const knuckle=(p,r,h)=>{
      m.push();m.t(...p);m.rz(Math.PI/8);
      const disk=m.cyl(r,r,-h,h,8,'d');
      disk.cap0.tone=disk.cap1.tone='m';
      m.pop();
    };
    const cast=(p,yaw,tilt,lower)=>{
      m.push();m.t(...p);m.rz(yaw);m.ry(-tilt);
      const rings=lower
        ? [[1.14,1.87,1.65],[3.18,2.77,2.33],[6.62,2.77,2.33],[7.81,2.15,1.87]]
        : [[1.33,2.22,1.98],[3.12,2.42,2.06],[7.74,1.97,1.69]];
      const panels=loft(m,rings.map(([x,w,h])=>
        workshopArmSection(w,h,.79).map(([y,z])=>[x,y,z])),'m');
      if (lower && variant) paintModuleRarity(m,panels[14],variant,[4.9,0,2.33],[1.37,0,0],[0,1.12,0]);
      m.pop();
    };
    const receiver=(p,twin,i)=>{
      m.push();m.t(...p);
      // A twin is one rigid feed block. Both bores point down the same
      // barrel axis. No gun hangs from the side of another gun.
      const w=twin?3.60:2.67;
      m.prism(workshopArmSection(w,2.14,.66),-.59,3.38,'y','m');
      for (const sign of twin?[-1,1]:[0]) {
        const port=sign>0 ? i+4 : i;
        const radius=twin?1.56:2.07;
        const muzzle=rank===3?10.43:rank===4?10.84:11.35;
        m.push();m.t(sign*1.72,0,0);
        m.barrel(radius*.89,radius*.81,3.28,muzzle-1.11,8,'d');
        m.barrel(radius,radius,muzzle-1.25,muzzle,8,'m');
        const bore=m.barrel(radius*.61,radius*.61,muzzle-.13,muzzle+.046,8,'d');
        m.anchor('mg'+port,0,muzzle+.06,0,0,1,0,bore.cap1);
        m.pop();
      }
      m.pop();
    };
    for(let row=0; row<(rank===3?1:2); row++) for(const side of [-1,1]) {
      m.side=side;
      const index=row*2+Number(side<0);
      const cycle=ps.static?0:Math.sin(ps.wp+side*.8+row*2.3)*ps.mv;
      const root=[ly.tw*.62,-3.37,row?19.51:30.38];
      const four=rank===3;
      const shoulder=four ? [ly.tw+4.49,-10.52,29.8] :
        row ? [ly.tw+2.7,-8.96,20.21] : [ly.tw+5.34,-11.72,32.36];
      const yaw=four?.18:row?.29:.12, tilt=(four?-.35:row?-.56:.90)+cycle*.069;
      const bearing=four?1.34:row?1.07:.96,pitch=(four?-.60:row?-.10:.41)-cycle*.047;
      const elbow=advance(shoulder,yaw,tilt),wrist=advance(elbow,bearing,pitch);
      m.push();m.sc(side,1,1);
      const joint=(name,p,draw)=>{
        m.mark(name+index,...p);
        const first=m.prims.length;
        draw();
        for(let i=first;i<m.prims.length;i++) {
          const solid=m.prims[i];
          solid.auxArm=true;
          solid.auxPivot=index;
          solid.auxJoint=name+index;
        }
      };
      const brace=row ? shoulder : [ly.tw-1.6,shoulder[1],shoulder[2]];
      m.strut(root,brace,2.47,2.19,8,'d');
      m.prims[m.prims.length-1].auxArm=true;
      if(!row){
        // This straight sleeve alone may change length. Its inner cap is
        // fixed to the backplate, even beside the widest six-rocket rack.
        m.strut(brace,shoulder,2.11,2.11,8,'m');
        const sleeve=m.prims[m.prims.length-1];
        sleeve.auxArm=true;
        sleeve.auxPivot=index;
        sleeve.auxJoint='auxRail'+index;
      }
      joint('auxShoulder',shoulder,()=>{
        knuckle(shoulder,2.96,2.01);
        cast(shoulder,yaw,tilt,false);
      });
      joint('auxElbow',elbow,()=>{
        knuckle(elbow,2.49,2.06);
        cast(elbow,bearing,pitch,true);
      });
      joint('auxWrist',wrist,()=>{
        knuckle(wrist,2.22,1.91);
        receiver(wrist,rank===5&&!row,index);
      });
      m.pop();
    }
    m.side=0;
  };

  // The only long arms belong to the arms module. This profile is a
  // compact two-part brace around the turbine, even at its final stage.
  workshopCarousel = (m,ly,stage,reverse,pose) => {
    const half=ly.tw*.75;
    workshopMirrored(m,()=>{
      m.t(half-.41,-3.26,16.91);
      const edge=stage*.54;
      const foot=(reverse?-.93:1.15)*edge;
      const plate=[[-3.13,2.18],[1.69,2.18],[2.98,.92],[2.19+foot,-1.69],
                   [-2.59+foot,-1.69],[-3.13,.37]];
      m.prism(plate,-1.59,1.14+edge,'x','m');
    });
  };

  // The cut of the casting identifies the starting chassis. Ranks change
  // the primary outline, without stacking separate plates on the wrist.
  function stock(m, robot, side, tier, w, d) {
    const end = -8.04;
    const narrow = Math.min(1.98,w*.83);
    const start = [-1.72,narrow,d*.81,.70];
    const cuff = [end,w*.88,d*.89,.70];
    switch (robot) {
    case 'goliath': {
      // Grow outwards. The inward rail, elbow and wrist remain on their
      // original axes even when the new casting is fitted on another core.
      const offset=1.27+.11*tier, extra=side*offset;
      const row=[tier===1?-2.63:-2.91,w+offset,d*1.31,1.53,extra];
      const shield=[tier===2?-6.84:-7.19,w+offset*.77,d*1.32,1.32,extra*.77];
      link(m,[start,row,shield,cuff]);
      break;
    }
    case 'pepel': {
      // High knuckle guard tapering to a slim, flush coupling.
      const crest = [-3.36,w,d*1.20,.88,0,.91];
      if (!tier) link(m,[start,crest,[end,w*.68,d*.86,.74]]);
      else link(m,[start,crest,[-4.37-tier*.58,w*.96,d*1.04,.93,0,.65],[end,w*.71,d*.76,.69]]);
      break;
    }
    case 'razryad': {
      const gap = -4.85+tier*.24;
      m.cyl(1.45,1.52,gap-.94,gap+.93,8,'d');
      link(m,[start,[gap+.49,w*.96,d,.89]]);
      const rim = [gap-.49,w,d,1.03];
      link(m,tier===2 ? [rim,[-7.23,w,d,1.03],cuff] : [rim,cuff]);
      break;
    }
    case 'osa': {
      // A single swept outside facet. The centre of the coupling stays put.
      const wing = [-6.36+tier*.37,w,d*.95,1.06,side*(.95+.37*tier)];
      link(m,tier===2 ? [start,[-3.29,w*.86,d*.81,.77,side*.26],wing,cuff] : [start,wing,cuff]);
      break;
    }
    case 'omega': {
      const ridge = [-5.48,w*1.04,d*1.44,d*.96,0,1.12];
      const rim = [end,w*.61,d*.81,.82];
      if (tier) link(m,[start,ridge,[-5.58-tier*.62,w,d*1.24,d*.87,0,.79],rim]);
      else link(m,[start,ridge,rim]);
      break;
    }
    default:
      if (!tier) link(m,[start,[end,w,d,.78]]);
      else if (tier===1) link(m,[start,[-5.74,w,d,.68],cuff]);
      else link(m,[start,[-3.65,w,d,.85],[-6.84,w,d,.85],cuff]);
    }
  }

  // The radial vanes rotate as one group about the true elbow/wrist line.
  // Bake just the neutral pose. A partial rotation in the stride samples
  // would otherwise jump backwards at every wrap of the walking cycle.
  function drum(m, side, rank) {
    const count = rank===5 ? 4 : 3;
    const radius = [2.78,3.01,3.32][rank-3];
    const hub = Math.PI/count;
    m.cyl(1.92,1.95,-8.05,-1.62,8,'d');
    for (let i=0; i<count; i++) {
      m.push(); m.rz(hub*(2*i+.5));
      const arc = (r,a) => [r*Math.cos(a*hub),r*Math.sin(a*hub)];
      const lobe = [arc(1.78,-.76),arc(radius-.32,-.82),arc(radius,-.61),arc(radius,0),
        arc(radius,.61),arc(radius-.32,.82),arc(1.78,.76)];
      m.prism(lobe,-7.95,-3.04,'z','m');
      m.prims[m.prims.length-1].feedRotor=true;
      m.pop();
    }
    m.cyl(radius-.24,2.25,-2.95,-1.79,8,'m');
    if (rank<4) return;
    m.push(); m.sc(side,1,1);
    // The magazine sits behind the ring. Its inside wall is beyond the
    // rotor envelope and its upper end is anchored in the fixed collar.
    const tip = rank===5 ? -7.79 : -6.31;
    const rail = radius+.14;
    m.prism([[-1.85,-2.92],[.54,-2.92],[.54,-1.83],[-1.36,-1.83],[-1.85,-2.32]],
      1.21,rail+.75,'x','d');
    m.prism([[-2.65,tip+1.12],[-2.65,-3.11],[-1.32,-1.64],[.36,-1.64],
      [.98,-2.26],[.98,tip+.63],[.35,tip],[-1.53,tip]],rail,rail+(rank===5 ? 1.95 : 1.37),'x','m');
    m.pop();
  }

  // The guide is fixed to the forearm. Only the piston and its pad
  // translate, leaving the central tool receiver free at every extension.
  function shove(m, side, suffix, rank) {
    m.push();
    m.sc(side,1,1);
    const wide = rank===5;
    const i=rank-3;
    const width=[1.54,2.38,3.23][i], depth=[.86,1.20,1.46][i];
    const toe=[-7.03,-7.75,-8.34][i];
    m.t(1.96,2.56+depth,0);
    // Keep an open channel under the slide. The stem stays inside the
    // fixed guide even with the longest stroke on the final casting.
    const edge=depth+1.14;
    const half=1.19+i*.25;
    m.prism([[-edge,-5.09],[.64,-5.09],[depth,-4.55],[depth,-3.15],
      [.19,-2.36],[-edge,-2.36]],-half,half,'x','m');
    m.mark('shoveMount'+suffix,0,0,-4.87);
    const start = m.prims.length;
    m.cyl(.68+.10*i,.68+.10*i,-6.43,-2.77,8,'d');
    if (!wide) {
      const plate=m.prism(workshopArmSection(width,depth,.43),toe,-5.96,'z','m');
      m.anchor('shovePad'+suffix,0,0,toe-.02,0,0,-1,plate.b);
    } else {
      // The final pad is a fork with an actual gap, visible from both
      // sides. The dark yoke drives both shoes as a single rigid body.
      m.prism(workshopArmSection(width-.50,depth-.34,.38),-7.13,-6.04,'z','d');
      for (const sign of [-1,1]) {
        const half=(width-.55)/2, center=sign*(width-half);
        const shoe=workshopArmSection(half,depth,.44).map(([x,y])=>[x+center,y]);
        const plate=m.prism(shoe,toe,-6.75,'z','m');
        if (sign>0) m.anchor('shovePad'+suffix,center,0,toe-.02,0,0,-1,plate.b);
      }
    }
    for (let i=start;i<m.prims.length;i++) m.prims[i].shoveSlide=true;
    m.pop();
  }

  function casting(L) {
    const {rank,branch} = L.parts.arms;
    const family = rank >= 3 ? branch : null;
    const heavy = family === 'A', feed = family === 'B';
    const tier = Math.min(rank,2);
    const scale = family ? 1 : Math.sqrt(styleOf(L).arms);
    const width = heavy ? [3.78,4.52,5.16][rank-3] : feed ? [2.78,3.01,3.32][rank-3] :
      family ? 3.08 : [2.57,3.00,3.47][tier]*scale;
    const depth = heavy ? [2.82,3.07,3.4][rank-3] :
      family ? 2.16 : [2.09,2.24,2.41][tier]*scale;
    const upperWidth = heavy ? 2.62 : [2.11,2.29,2.48][tier]*scale;
    const shoulderHalf = upperWidth+.25;
    const offset = Math.max(shoulderHalf+.55,width+.29);
    const elbow = heavy ? 2.84 : (2.19+tier*.16)*scale;

    return {
      width,depth,upperWidth,offset,shove,
      axle(m) {
        m.cyl(heavy ? 2.53 : 2.08,heavy ? 2.53 : 2.08,0,offset+1.4,8,'d');
      },
      shoulder(m) {
        bearing(m,heavy ? 3.55 : Math.min(3.50,(3.12+.11*tier)*scale),shoulderHalf);
      },
      upper(m) {
        const w=upperWidth;
        if (!family && L.robot==='goliath') {
          link(m,[[-7.43,w*.91,w*.88,.50],[-3.32,w,w,.50],[-2.06,w*.75,w*.64,.50]]);
        } else if (!family && L.robot==='osa') {
          link(m,[[-7.43,w*.69,w*.64,.52],[-4.24,w,w*.88,.82,m.side*.71],[-2.06,w*.81,w*.8,.58]]);
        } else {
          link(m,[[-7.43,w*.82,w*.75,.65],[-2.06,w,w*.89,.84]]);
        }
      },
      elbow(m) {
        bearing(m,elbow,upperWidth+.28);
      },
      forearm(m,side,variant) {
        (m.forearmStarts ||= {})[side] = m.prims.length;
        if (!family) return stock(m,L.robot,side,tier,width,depth);
        if (feed) return drum(m,side,rank);
        const w=width, d=depth;
        if (heavy) {
          const rings=[[-2.13,2.39,1.94,.76]];
          if (rank>=4) rings.push([-4.29,w,d,1.13]);
          if (rank===5) rings.push([-6.98,w,d,1.13]);
          rings.push([-8.04,rank===3 ? w : w*.88,rank===3 ? d : d*.88,.87]);
          const faces=link(m,rings);
          if (variant) {
            const [a,,lo]=rings[0], [b,,hi]=rings[1];
            paintModuleRarity(m,faces[6],variant,[0,(lo+hi)*.5,(a+b)*.5],
              [1.50,0,0],[0,(hi-lo)*.36,(b-a)*.36]);
          }
        } else {
          const narrow=family==='C' ? .85 : 1;
          link(m,[[-1.72,2.06,1.74,.77],[-4.28,w*narrow,d,.82],
            [-6.84,w*narrow,d,.82],[-8.04,w*.78,d*.88,.78]]);
        }
      },
      hand(m,occupied,dock,ps) {
        if (occupied) {
          const joint=heavy ? workshopArmSection(2.68,2.04,.74) :
            workshopArmSection(Math.min(width*.80,2.08),1.55,.50);
          m.prism(joint,dock-.12,-7.72,'z','d');
          return;
        }
        m.cyl(1.33,1.33,-9.6,-7.77,8,'d');
        if (family==='D') {
          m.push();
          workshopClaws(m,rank,Math.min(1,(ps.kick || 0)*2.8));
          m.pop();
        } else if (heavy || family==='E'){
          // One closed gauntlet on the wrist axis. The protruding two
          // knuckles stop behind a deployed push plate.
          const w=heavy ? 3.26+Math.max(0,rank-3)*.52 : 3.06+Math.max(0,rank-3)*.43;
          const d=heavy?2.83:2.31;
          link(m,[[-8.37,w*.74,d*.77,.68],[-9.64,w,d,1.08],
                  [-12.66,w,d,1.08],[-13.55,w*.81,d*.82,.67]]);
          const cap=workshopArmSection(w*.72,d*.69,.51);
          m.prism(cap,-14.24,-13.52,'z','d');
          for(const s of [-1,1]){
            const finger=workshopArmSection(w*.30,d*.52,.31).map(([x,y])=>[x+s*w*.345,y]);
            m.prism(finger,-15.08,-14.11,'z','m');
          }
        } else {
          const w=(2.04+.13*tier)*scale;
          link(m,[[-8.84,w*.86,1.42,.51],[-11.02,w,1.78,.61],[-11.80,w*.78,1.27,.42]]);
        }
      },
    };
  }
  // The drive and the torso share one yaw bearing. Retain the mounting
  // height on every carrier so a drive swap cannot move a shoulder socket.
  function pelvis(m, walking) {
    m.mark('legs', 0, 2, 8);
    m.mark('pelvis', 0, 0, 14.8);
    if (walking) {
      // A low tapered bridge leaves room for both thigh swings. The dark
      // axle ends inside each hip bearing, never on a visible end face.
      link(m, [[12.08,3.98,2.95,1.02],[13.62,5.04,3.70,1.12],[14.54,5.04,3.70,1.12]]);
      m.push();
      m.t(0,0,13.95);
      m.ry(Math.PI/2);
      m.cyl(1.09,1.09,-5.22,5.22,8,'d');
      m.pop();
    } else {
      link(m, [[12.34,4.22,3.65,1.25],[13.58,4.72,4.22,1.44],[14.42,4.72,4.22,1.44]]);
    }
    m.cyl(3.75,3.75,14.32,15.46,10,'d');
  }

  function feet(m,L,ly,ps,rank,interrupt) {
    const wide = L.robot === 'goliath', agile = L.robot === 'osa' || L.robot === 'omega';
    const build = Math.sqrt(styleOf(L).legs);
    const upper = 6.72, lower = 6.62;
    const hipHeight = 13.95;
    const ankleHeight = 1.90;
    const width = (2.03 + rank*.18)*build;
    const bootWidth = (2.48 + rank*.23)*build;
    const rear = L.robot === 'pepel' ? -3.65 : -2.6;
    const nose = (agile ? 4.84 : wide ? 5.84 : 5.33) + rank*.72;
    const age = ps.t - L.interruptFiredAt;
    const strike = interrupt && !ps.static && age >= 0 && age < .42
      ? ease.outCubic(seg(age,0,.068))*(1-ease.inOutCubic(seg(age,.112,.42))) : 0;
    for (const side of [-1,1]) {
      const suffix = side > 0 ? 'R':'L';
      const phase = (ps.wp || 0) + (side < 0 ? Math.PI : 0);
      const weight = ps.mv || 0;
      // The trailing foot lifts forward. The planted foot stays level at
      // z=0 throughout stance, even when the carrier rises on the stride.
      const rise = Math.max(0,Math.sin(phase));
      const y = ly.repulsorFlight ? -2.42 : -.13 - 3.42*Math.cos(phase)*weight;
      const dz = hipHeight-ankleHeight + (ly.repulsorFlight ? -1.02 :
          (m.lift || 0) - 2.92*rise*rise*weight);
      const d = Math.hypot(y,dz);
      const knee = Math.acos(Math.max(-1,Math.min(1,(d*d-upper*upper-lower*lower)/(2*upper*lower))));
      const hip = Math.atan2(y,dz) + Math.atan2(lower*Math.sin(knee),upper+lower*Math.cos(knee));
      m.side = side;
      m.push();
      m.t(side*(wide ? 5.71 : agile ? 5.01 : 5.24),0,hipHeight);
      m.mark('hip'+suffix,0,0,0);
      bearing(m,1.72,width*.88);
      m.rx(hip);
      link(m,[[-.87,width*.88,1.48,.61],[-2.2,width,1.89,.75],
        [-upper+1.53,width*.79,1.35,.49],[-upper+.64,width*.66,1.02,.37]]);
      m.t(0,0,-upper);
      m.mark('knee'+suffix,0,0,0);
      bearing(m,1.55+rank*.105,width+.16);
      m.rx(-knee);
      const w = width*(wide ? 1.16 : agile ? .93 : 1.03);
      const cuff = rank === 2 && L.parts.legs.finish ? 'armor' : 'm';
      link(m,[[-.82,w*.77,1.27,.53],[-1.85,w,2.07,.72,0,.29],
              [-lower+1.72,w*.93,1.71,.69],[-lower+.55,w*.70,1.31,.45]],cuff);
      if (rank > 0) {
        const half=w*.78;
        m.prism([[-half,-1.45],[0,-.52],[half,-1.45],[half*.84,-3.22],
          [0,-3.92],[-half*.84,-3.22]],1.54,2.68,'y','l');
      }
      m.t(0,0,-lower);
      m.mark('ankle'+suffix,0,0,0);
      m.rx(knee-hip);
      bearing(m,1.08,w*.73);
      const front=agile ? .53 : .76, bw=bootWidth;
      const contour=[[-bw+.62,rear],[bw-.62,rear],[bw,rear+.76],[bw,nose-1.42],
        [bw*front,nose],[-bw*front,nose],[-bw,nose-1.42],[-bw,rear+.76]];
      const ring=(ax,ay,z)=>contour.map(([x,v])=>[x*ax,v*ay,z]);
      loft(m,[ring(1,1,-ankleHeight),ring(1,1,-.77),ring(.81,.8,.02)],'d');
      if (rank===2) {
        const cap=bw*(agile ? .61 : .77);
        m.prism([[1.26,-.33],[nose-.91,-.33],[nose-1.72,.56],[1.68,.56]],-cap,cap,'x','m');
      }
      m.mark('sole'+suffix,0,0,-ankleHeight);
      if (interrupt>=4 || (interrupt===3 && side>0)) workshopInterruptPad(m,L,suffix,bw,interrupt,strike);
      m.pop();
    }
  }

  // Three transverse grooves divide the long, flat shield into four
  // broad shoes. Side hubs still use the authored stride parameter.
  function tread(m,plate,x,from,to) {
    for(let i=1;i<=3;i++){
      const y=from+(to-from)*i/4, width=3.31;
      const pts=[[-width,-.56],[width,-.56],[width,.56],[-width,.56]]
        .map(([u,v])=>m.P(x+u,y+v,10.75));
      m.dec(plate,{k:'inlay',col:'#0d1828',pts});
    }
  }

  // A short, tapered nozzle leaves room for visible thrust at the game
  // pitch. The shared yoke and gimbal still carry the whole moving engine.
  function nozzle(m,rank,move,variant) {
    const wide=rank>=4, rim=wide ? 6.22 : 5.53;
    const seam=wide ? -2.02 : -1.65, lip=wide ? -4.64 : -4.11, bore=wide ? 3.74 : 3.13;
    m.cyl(rim,wide ? 4.77 : 4.24,seam,1.98,8,'m',true);
    const cone=m.cyl(bore,rim,lip,seam,8,'m',true);
    if(variant){
      const z=(seam+lip)*.5, height=(seam-lip)*.31, c=Math.cos(Math.PI/8);
      const radius=(bore+rim)*c*.5, slope=(rim-bore)*c/(seam-lip);
      for(const i of [0,2,4,6]){
        const a=(i+.5)*Math.PI/4,x=Math.cos(a),y=Math.sin(a);
        paintModuleRarity(m,cone.s[i],variant,[x*radius,y*radius,z],
                          [-y*1.25,x*1.25,0],[x*height*slope,y*height*slope,height]);
      }
    }
    const mouth=lip-.59;
    m.cyl(bore-.19,bore-.19,mouth,lip+.28,8,'r');
    m.mark('jet',0,0,mouth);
    // The tapered plume reaches 65% of its control vector.
    // Stop at the floor, even at the low point of the vertical bob.
    const available=Math.max(2.7,(m.lift || 4.5)+9.2+mouth-.16);
    const length=available*(.84+.16*move)/.65;
    m.flame(0,0,mouth,0,0,-1,length,bore*.91,'#b5f6ff').motorLight='turbinePlume';
    m.flame(0,0,mouth,0,0,-1,length*.88,bore*.59,'#efffff').motorLight='turbinePlume';
    if(rank<5)return;
    for(let i=0;i<4;i++){
      m.push();
      m.rz(Math.PI/4+i*Math.PI/2);
      m.t(5.58,0,-1.62);
      m.barrel(.91,.91,-1.62,1.62,8,'d');
      m.ry(-.55*(1-move));
      m.prism([[-.17,.48],[1.11,.82],[1.62,.02],[1.12,-2.36],
               [-.33,-3.9],[-1.79,-3.9]],-1.6,1.6,'y','m');
      m.pop();
    }
  }

  ROBOT_RIG.legs = (m,L,ly,ps) => {
    const {rank,branch} = L.parts.legs;
    const drive = rank>=3 ? branch : null;
    pelvis(m,!drive || drive==='F');
    switch (drive) {
      case 'A': workshopTracks(m,L,ly,ps,rank,tread); break;
      case 'B': workshopJets(m,L,ly,ps,rank); break;
      case 'C': workshopSpider(m,L,ly,ps,rank,{rise:7.78,innerRise:4.71,girth:1.28}); break;
      case 'D': workshopWalker(m,L,ly,ps,rank); break;
      case 'E': workshopTurbine(m,L,ps,rank,nozzle); break;
      case 'G': workshopSnake(m,L,ps,rank); break;
      default: feet(m,L,ly,ps,Math.min(2,rank),drive==='F'?rank:0);
    }
    m.side=0;
  };
  ROBOT_RIG.arms = (m,L,ly,ps) => workshopArms(m,L,ly,ps,casting(L));
  ROBOT_RIG.mounts = (m,L,ly,ps) => workshopMounts(m,L,ly,ps,deck);
})();
