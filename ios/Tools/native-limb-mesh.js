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
      // The entire lower ledge clears the largest rotating shoulder. The
      // deck belongs to the torso, even if the arm and rack are both traded.
      const tank = roof > 36;
      const start = Math.min(half-.30, pad-3.18);
      const top = roof+.78;
      const reach = tank ? 3.65 : Math.min(2.94,Math.max(1.94,half-pad+8.08));
      const front = tank ? 5.34 : Math.min(5.18,depth+1.12);
      const rear = tank ? -4.36 : -3.87;
      // The inclined underside is tangent to the clearance circle around
      // the disk. Its centre sits 1.15 forward of the rack axis.
      const underside = y => (tank ? 34.18 : 33.94)-.18*(y-1.15);
      const profile = [
        [rear+.67,top],[front-1.44,top],[front,top-1.44],
        [front,underside(front)+.48],[front-.61,underside(front-.61)],
        [rear+.46,underside(rear+.46)],[rear,underside(rear)+.25],[rear,top-.36],
      ];
      const section = (x,k,height) => profile.map(([y,z]) => [x,y*k,height+(z-top)*k]);
      const root = Math.min(start-1.65,half*.74);
      const hood = loft(m,[section(root,.73,32.96), section(start,1,top),
        section(pad+reach-1,1,top), section(pad+reach,.63,top-.43)],'m');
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

  // The secondary arms share the same kind of polygonal knuckle and
  // tapered forearm. Keep the two elbow angles independent of wrist aim.
  function extra(m, {shoulder, elbow, wrist, yaw, tilt, bearing, pitch, upper, lower, variant}) {
    function knuckle(p,r,h) {
      m.push(); m.t(...p);
      const disk=m.cyl(r,r,-h,h,8,'d');
      disk.cap0.tone=disk.cap1.tone='m';
      m.pop();
    }
    function segment(p,turn,slope,rings) {
      m.push(); m.t(...p); m.rz(turn); m.ry(-slope);
      const faces=loft(m,rings.map(([x,w,h]) =>
        workshopArmSection(w,h,.57).map(([y,z])=>[x,y,z])),'m');
      if (p===elbow && variant) {
        const [x0,,z0]=rings[0], [x1,,z1]=rings[1];
        paintModuleRarity(m,faces[6],variant,[(x1+x0)/2,0,(z1+z0)/2],
          [(x1-x0)*.39,0,(z1-z0)*.39],[0,.86,0]);
      }
      m.pop();
    }
    segment(shoulder,yaw,tilt,[[1.40,1.78,1.38],[upper[0]-1.12,1.38,1.17]]);
    segment(elbow,bearing,pitch,[[1.10,1.42,1.22],[lower[0]-1,1.94,1.55]]);
    knuckle(shoulder,2.24,1.61);
    knuckle(elbow,1.94,1.62);
    knuckle(wrist,1.67,1.52);
  }

  // The cut of the casting identifies the starting chassis. Ranks change
  // the primary outline, without stacking separate plates on the wrist.
  function stock(m, robot, side, tier, w, d) {
    const end = -8.04;
    const narrow = Math.min(1.98,w*.83);
    const start = [-1.72,narrow,d*.81,.70];
    const cuff = [end,w*.88,d*.89,.70];
    switch (robot) {
    case 'goliath': {
      const row = [-2.98,w,d,.49];
      const rings = [start,row,[-7.07,w,d,.49]];
      if (tier===1) row[0] = -2.65;
      if (tier===2) rings[2] = [-6.68,w,d*1.26,.53];
      link(m,[...rings,cuff]);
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
      width,depth,upperWidth,offset,extra,shove,
      levels(half) {
        return [
          {root:[half*.68,-3.3,30.6],shoulder:[half+2.56,-8.40,32.28],
           upper:[7.35,-.32,.69],lower:[7.08,.42,.18]},
          {root:[half*.64,-2.8,18.86],shoulder:[half+2.28,-7.80,21.10],
           upper:[7.46,.01,-.33],lower:[6.75,.59,-.02]},
        ];
      },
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
        } else {
          const w=heavy ? 2.64 : (2.04+.13*tier)*scale;
          link(m,[[-8.84,w*.86,1.42,.51],[-11.02,w,1.78,.61],[-11.80,w*.78,1.27,.42]]);
        }
      },
    };
  }
  ROBOT_RIG.arms = (m,L,ly,ps) => workshopArms(m,L,ly,ps,casting(L));
  ROBOT_RIG.mounts = (m,L,ly,ps) => workshopMounts(m,L,ly,ps,deck);
})();
