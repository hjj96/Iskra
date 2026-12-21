'use strict';
// A single mechanical interface for the field, workshop, cards and movie.
// Coordinates are relative to the waist. Front is +Y, not the camera plane.
(() => {
  const circle=(r,n=8,offset=.5)=>Array.from({length:n},(_,i)=>{
    const a=TAU*(i+offset)/n; return [Math.sin(a)*r,Math.cos(a)*r];
  });
  const actuate=(m,key,draw)=>{
    const first=m.prims.length;
    const result=draw();
    for(let i=first;i<m.prims.length;i++) m.prims[i].motor=key;
    return result;
  };
  function glass(m, face, y, section, color, role) {
    m.dec(face,{k:'inlay', col:color, pts:section.map(([x,z])=>m.P(x,y,z)), motorLight:role});
  }

  // Two pitched, watertight spans per blade. The narrow end is keyed
  // into the spinner. A long leading bevel catches the light as it turns.
  function foil(m, outline, bevel) {
    const solid=m.beginPrim((outline[1][0]+outline[4][0])/2,.4,(outline[1][1]+outline[4][1])/2);
    const ring=y=>outline.map(([u,v])=>m.vx(u,y,v));
    const back=ring(.292), front=ring(.477);
    for(const j of [0,1]){
      const ids=[j,j+1,4-j,5-j], zone=ids.map(i=>outline[i]);
      const mean=k=>zone.reduce((s,p)=>s+p[k],0)/zone.length;
      const center=m.P(mean(0),.38,mean(1));
      const surface=m.face(ids.map(i=>front[i]),'m',center);
      m.face(ids.map(i=>back[i]),'d',center);
      glass(m,surface,.477,zone,j?'#3a526e':'#162436','reactorMetal');
      glass(m,surface,.477,[zone[0],zone[1],bevel[j+1],bevel[j]],'#f6fbff','reactorEdge');
    }
    for(let i=0;i<6;i++){
      const n=(i+1)%6;
      m.face([back[i],back[n],front[n],front[i]],'r',solid.c);
    }
    m.endPrim(solid,'iskraFanBlade');
  }

  // A glow sampled in the plane of the intake. The three points are
  // carried by the same joint as its steel well, including on recoil.
  function light(m,surface,y,radius,role,color){
    const glow=m.glow(surface,0,y,0,radius,color,1);
    glow.motorLight=role;
    glow.pts=[m.P(radius,y,0),m.P(0,y,radius)];
  }

  // Common inclined front plane for the two halves of the breastplate
  // and the rotary hardware. All sizes below are in model coordinates.
  const cant = .079, centerZ = 27.1;
  const front=(depth,z)=>depth-.50-(z-centerZ)*Math.tan(cant);
  const cowl = [4.08,4.33,4.58,4.82,5.07,5.29];

  // Split a bored casting down its centre line. Each side is part of
  // the armour, including the return inside the aperture. There is no
  // separate frame in front of the chest.
  function halfDoor(m,depth,recess,side,rank,low,high,border) {
    const radius = cowl[rank]+.17;
    const corner=radius*Math.tan(Math.PI/8);
    const inner=[[0,radius],[corner,radius],[radius,corner],[radius,-corner],[corner,-radius],[0,-radius]];
    const upper=centerZ+corner*Math.cos(cant), lower=centerZ-corner*Math.cos(cant);
    const edge=[
      [0,high],[border[0],high],
      [border[1],upper+.23],[border[2],lower-.23],
      [border[3],low],[0,low]];
    const start=m.beginPrim(radius*.7,recess+.41,centerZ);
    const line=edge.map(([x,z])=>m.vx(x,front(depth,z),z));
    const rear=edge.map(([x,z])=>m.vx(x,recess,z));
    const arc=shift=>inner.map(([x,h])=>{
      const z=centerZ + h*Math.cos(cant)+shift*Math.sin(cant);
      return m.vx(x,front(depth,z)+shift/Math.cos(cant),z);
    });
    const rim=arc(0), well=arc(-1.62);
    let first;
    for(let i=0;i<5;i++){
      const j=i+1,mid=Math.PI*i/4;
      const local=m.P(Math.sin(mid)*(radius+.4),recess+.65,centerZ+Math.cos(mid)*(radius+.4));
      const cap=m.face([line[i],line[j],rim[j],rim[i]],'d',local);
      if (!first) first=cap;
      cap.folds=[[rim[i],rim[j],-2]];
      const wall=m.face([rim[i],well[i],well[j],rim[j]],'d',local);
      wall.folds=[[rim[i],rim[j],-2]];
      const edgeFace=m.face([line[i],line[j],rear[j],rear[i]],i===0?'m':'d',local);
      edgeFace.folds=[];
    }
    for (const i of [0,5]){
      const cheek=m.face([line[i],rim[i],well[i],rear[i]],'d',start.c);
      cheek.folds=[[line[i],rim[i],-2]];
    }
    m.endPrim(start,'iskraReactorShell');
    return first;
  }

  // The turbine is seated inside the opening. The thin front chamfer
  // wraps the real bore. Its outer surface is below the armour at rest.
  function inlet(m,radius,bore,n,rank) {
    const start=m.beginPrim(0,-.55,0);
    const ring=(r,y)=>circle(r,n,0).map(([x,z])=>m.vx(x,y,z));
    const lip=.82+rank*.035;
    const back=ring(radius,-1.15), outside=ring(radius,lip-.10);
    const mouth=ring(bore*1.04,lip), throat=ring(bore,0);
    const shade=m.face(throat.slice(),'r',start.c);
    const backFace=m.face(back.slice(),'d',start.c);
    glass(m,shade,0,circle(bore,n,0),'#091323','reactorMetal');
    light(m,shade,0,bore,'reactorPlenum','#c9e8ff');
    for(let i=0;i<n;i++){
      const j=(i+1)%n, a=TAU*(i+.5)/n;
      const center=m.P(Math.sin(a)*radius*.95,.30,Math.cos(a)*radius*.95);
      const skirt=m.face([back[i],back[j],outside[j],outside[i]],'d',center);
      const ridge=m.face([outside[i],outside[j],mouth[j],mouth[i]],'d',center);
      ridge.folds=[[outside[i],outside[j],-1]];
      skirt.folds=[[outside[i],outside[j],-1]];
      const well=m.face([mouth[i],mouth[j],throat[j],throat[i]],'r',center);
      well.folds=[[mouth[j],mouth[i],-2]];
      const channel=(k,t)=>{
        const angle=TAU*k/n, r=bore*(1+.04*t);
        return m.P(Math.sin(angle)*r,t*lip,Math.cos(angle)*r);
      };
      m.dec(well,{k:'inlay',col:'#f1f8ff',
        pts:[channel(i,.28),channel(j,.28),channel(j,.83),channel(i,.83)],motorLight:'reactorLip'});
    }
    m.endPrim(start,'iskraFlushInlet'+n);
  }
  function reactor(m, depth, rank, kind) {
    const radius=cowl[rank];
    const count=5+rank;
    const intake=radius*.887;
    const ring=16;
    m.push();m.t(0,depth-.50,centerZ);m.rx(cant);m.t(0,-1.44,0);
    m.mark('reactor',0,.52,0);
    m.mark('reactorAxis',0,1.52,0);
    m.mark('reactorRim',intake,.52,0);
    m.mark('reactorBearing',0,.52,0);
    m.mark('reactorDuct',0,.52,0);
    m.mark('core',0,.52,0);
    m.barrel(radius*.84,radius*.84,-2.43,-.35,10,'r');
    actuate(m,'reactorSeat'+rank,()=>inlet(m,radius,intake,ring,rank));
    // A matched pair of short guide vanes inside the aperture.
    for(const sign of [-1,1]){
      const suffix=sign>0?'Upper':'Lower';
      const span=radius*.47, lip=(radius+.04)*sign;
      const front=1.38;
      m.mark('reactorPivot'+suffix,0,front,lip);
      actuate(m,'reactorVane'+suffix,()=>{
        const path=[[-span,.866],[-radius*.29,.97],[radius*.29,.97],
           [span,.866],[radius*.33,.78],[-radius*.33,.78]];
        const p=m.prism(path.map(([x,z])=>[x,z*lip]),front-.17,front,'y','d');
        // prism interleaves back and front vertices.
        const i=m.prims[p.t.pi].v0+1;
        p.t.folds=[[i+8,i+10,-2],[i+6,i+8,-2],[i+10,i,-2]];
      });
    }
    const pitch=TAU/count;
    const twist=.53-.026*rank+(kind==='C'?-.055:kind==='A'?-.035:0);
    const hub=intake*.34;
    actuate(m,'reactorWheel',()=>{
      for(let i=0;i<count;i++){
        const a=pitch*i;
        const point=(angle,r)=>[Math.sin(a+angle)*r,Math.cos(a+angle)*r];
        const positions=u=>[
          point(pitch*u*.70,hub*.87),
          point(twist*.32+pitch*u*.63,intake*.632),
          point(twist+pitch*u*.613,intake*.961)];
        const axis=a+twist*.52+pitch*.365;
        // A shared tilted plane at the root and tip keeps the fan clear
        // of both the backlight and the bellmouth.
        m.push();m.mul([1,0,0,0, -.081*Math.cos(axis),1,.081*Math.sin(axis),0, 0,0,1,0]);
        foil(m,[...positions(0),...positions(1).reverse()],positions(.385));
        m.pop();
      }
    });
    // The conical spinner covers the blade roots. Its tip and the wash
    // around the duct are separate emitters with separate falloffs.
    const tip=1.02+.039*rank;
    const cap=actuate(m,'reactorCell',()=>{
      m.barrel(hub*.40,hub*.40,-4.18,.48,8,'r');
      m.barrel(hub,hub,.04,.57,12,'d');
      return m.barrel(hub,hub*.91,.57,tip,12,'m').cap1;
    });
    glass(m,cap,tip,circle(hub*.89,12,0),'#f4fcff','reactorGlass');
    const signal=m.glow(cap,0,tip,0,hub*2.08,'#e1f4ff',.6);
    signal.motorLight='reactorGlow';
    light(m,cap,.66,radius*1.17,'reactorCorona','#b6d4f7');
    m.pop();
  }

  // A pair of planar castings connect the independent shoulder beam to
  // the engine. A slanted front surface always has a single normal.
  function casting(m,loop,rear,frontY,tone='m',chamfer=.22){
    const n=loop.length, ids=loop.map((_,i)=>i);
    const mid=loop.reduce((a,p)=>[a[0]+p[0]/n,a[1]+p[1]/n],[0,0]);
    const q=chamfer;
    const ring=loop.map(([x,z])=>[x,frontY(x,z)-(q?1.12:0),z]);
    const top=loop.map(([x,z])=>{
      const u=x+(mid[0]-x)*q,v=z+(mid[1]-z)*q;
      return [u,frontY(u,v),v];
    });
    const layers=q?2:1, cap=n*layers;
    const points=loop.map(([x,z])=>[x,rear,z]).concat(q?ring:[],top);
    const faces=[ids,ids.map(i=>i+cap)];
    for(let k=0;k<layers;k++) for(const i of ids){
      const a=i+k*n,b=(i+1)%n+k*n;
      faces.push([a,b,b+n,a+n]);
    }
    const parts=m.poly(points,faces,tone), front=parts[1];
    const start=m.prims[front.pi].v0, rim=start+n;
    front.folds=[];
    for(const i of ids){
      const j=(i+1)%n;
      const exposed=loop[i][0]+loop[j][0]>mid[0]*2;
      if(q){
        const bevel=parts[n+2+i];
        bevel.folds=[[rim+i,rim+j,-1]];
        if(exposed && loop[j][1]<loop[i][1]-1.4)front.folds.push([rim+n+i,rim+n+j,-2]);
      }else front.folds.push([rim+i,rim+j,-1]);
      parts[i+2].folds=[[start+i,start+j,-2],[rim+i,rim+j,-1]];
      parts[i+2].tone='d';
    }
    front.plane=frontY;
    return front;
  }

  function hull(m,part,shape,w,depth) {
    const {rank:r,branch:b,variant}=part,k=Math.max(0,r-3);
    const radius=cowl[r]+.72;
    const style=b||shape;
    m.saddle=style;
    const wide=style==='wide'||b==='A';
    const slim=style==='slim'||b==='B';
    const tall=style==='oct'||b==='C';
    const low=20.09, high=33, recess=depth-3.48;
    const tip=slim ? .52 : wide ? .82 : style==='sleek'?.59:.71;
    const shoulder=wide ? .85 : tall?.54:.64;
    const border=[radius*shoulder,radius,radius,radius*tip];
    // Load is carried above and below the engine. The cutaways between
    // them remain empty at every rank. Tools keep their original axes.
    const waist=b==='C'?4.3:3.34;
    const bridge=b==='C'?29.6:slim||b==='E'?29.1:wide?26.8:28.2;
    const cradle=Math.max(7.7,w*.56);
    m.prism([[-cradle*.58,21.5],[cradle*.58,21.5],[cradle,24.64],[cradle,29.4],
             [-cradle,29.4],[-cradle,24.64]],slim?-5.1:-5.17,-2.61,'y','d');
    m.prism([[-w+1.3,bridge],[w-1.3,bridge],[w-.1,30.2],[w-1.12,32.75],
             [-w+1.12,32.75],[-w+.1,30.2]],-4.81,recess+.28,'y','d');
    const shoulderWidth=b==='E'?radius-.61:tall?radius+.58:radius+.07;
    m.prism([[-waist,16.56],[waist,16.56],[shoulderWidth,26.75],[shoulderWidth,29.62],
             [-shoulderWidth,29.62],[-shoulderWidth,26.75]],-4.12,recess+.03,'y','d');
    m.prism([[-3.14,16.38],[3.14,16.38],[3.55,18.42],[3.37,20.18],
             [-3.37,20.18],[-3.55,18.42]],recess-.26,depth-.47,'y','m');
    const outline=()=>{
      const u=radius+.08;
      switch(style){
      case 'box': return [[u,30.77],[w-.22,33.15],[w+.08,30.04],[u+1.6,23.44],[u-.75,21.32],[u-.97,22.69]];
      case 'oct': return [[u+.11,33.62],[u+.85,35.14],[w-.31,34.02],[w,23.08],[u+.46,19.93],[u+.11,20.39]];
      case 'wide':return [[u,30.24],[u+1.27,32.8],[w-.73,32.8],[w,29.32],[w,24.74],[w-1.71,20.15],[u,21.7]];
      case 'slim': return [[u-1,31.9],[w-.21,32.91],[w,30.25],[u+.35,23.42],[u,24.7]];
      case 'grill': return [[u+.07,30.18],[w-.36,31.14],[w+.08,29.13],
                            [w-.44,18.93],[u+.15,16.63],[u-.81,17.33]];
      case 'sleek': return [[u-1.18,31.17],[w-1.16,34.51],[w-.04,32.84],[u+.51,27.77]];
      case 'A':return [[u,30.53],[u+1.25,32.86],[w-1.42,32.45],[w-.4,30.34],
                      [w-1.04,25.16],[u+.28,21.69]];
      case 'B':return [[u-.68,31.43],[w+.21,33.1],[w-.45,30.52],[u+.78,23.35],[u,24.6]];
      case 'C':return [[u+1.01,33.13],[w-1.28,33.13],[w-.24,31.41],[w-.24,12.42],[u+1.01,12.42]];
      case 'D':return [[u+.21,31.2],[w-1.57,31.94],[w-.76,22.04],[u,20.44]];
      default: return [[u-2.41,31.97],[u-.86,33.18],[w-.73,29.33],[w-.73,26.4],[w-2.52,26.4],[u-2.41,31.42]];
      }
    };
    for(const sign of [-1,1]){
      const suffix=sign<0?'L':'R';
      m.push();m.sc(sign,1,1);
      const pin=radius+.5;
      m.mark('reactorSlide'+suffix,pin,depth,26);
      m.mark('reactorGuide'+suffix,pin+1,depth,26);
      const slope=wide?.22:slim?.28:b==='C'?.06:.22;
      const surface=(x,z)=>depth+(wide?.62:slim?1.13:tall?.91:.58)-slope*(x-radius)+(z-27)*(style==='grill'?-.13:slim?.095:.055);
      actuate(m,'reactorPlate'+suffix,()=>{
        m.coreFront=halfDoor(m,depth,recess,suffix,r,low,high,border);
      });
      const wing=actuate(m,'reactorFlank'+suffix,()=>{
        m.mark('reactorPin'+suffix,radius+.72,depth-.74,30);
        return casting(m,outline(),wide?-3.71:-2.4,surface,'m',b==='C'?0:slim?.27:.20);
      });

      if(b==='B' || style==='slim' || style==='grill'){
        // A broad recessed inlet in the leading face of each air duct.
        const corners=wing.v.map(i=>m.V[i]);
        const center=[0,1,2].map(k=>corners.reduce((sum,p)=>sum+p[k],0)/corners.length);
        m.dec(wing,{k:'inlay',col:'#071321',motorLight:'reactorMetal',
          pts:corners.map(p=>p.map((x,k)=>center[k]+.72*(x-center[k]))) });
      }
      if(style==='sleek'){
        // Chevron below the shoulder, two independent beveled links with a
        // real opening between them. The dark spine is visible in the gap.
        actuate(m,'reactorFlank'+suffix,()=>{
          casting(m,[[radius-.83,21.42],[w-.12,26.62],[w-.12,23.71],[radius-.94,18.02]],
                  -.49,(x,z)=>depth+.71-.16*(x-radius)+.05*(z-24),'m',.18);
        });
      }
      if(b==='B'||style==='box'||b==='A'||style==='wide'){
        // A single continuous keel. The two leaves meet below the intake,
        // outside its rotating and sliding hardware even at maximum rank.
        actuate(m,'reactorFlank'+suffix,()=>{
          const toe=variant==='counterplate'?.48:variant==='brace-plate'?-.33:0;
          const lift=variant==='shock-mount'?.46:0;
          const end=w-(slim?.50:.22);
          const z=wide?28.04:slim?29.87:27.14;
          const chin=(slim?16.56:wide?16.44:18.13)-toe;
          const outline=[[.13,chin],[.13,20.48],[end,z],[end-.97,z-(wide?3.23:2.74)],[wide?1.82:1.04,chin-.29]];
          casting(m,outline,-.94,(x,h)=>depth+(wide?3.47:slim?2.61:2.03)+lift-.17*(h-22)-.081*x,'m',.13);
        });
      }
      if(b==='C'){
        const l=radius+1.09, u=w-.24, mid=(l+u)/2, half=(u-l)*.31;
        const trace=(z0,z1,a,b,col)=>m.dec(wing,{k:'inlay',col,motorLight:'reactorMetal',
          pts:[[a,z0],[b,z0],[b,z1],[a,z1]].map(([x,z])=>m.P(x,surface(x,z),z))});
        trace(13.16,31.22,mid-half,mid+half,'#07101b');
        trace(13.66,31.14,mid-.35,mid+.35,'#69839c');
        const lowY=surface(mid,14.01);
        casting(m,[[l,12.99],[l,15.10],[u,15.10],[u,13.4],[u-.44,12.99]],
                lowY-.68,()=>lowY+1.11,'l',.17);
        if(sign<0||r>=4){
          actuate(m,'reactorClamp'+suffix,()=>{
            const z=21.93+Math.max(0,4-r),y=surface(mid,z);
            casting(m,[[l,z-1.68],[l,z+1.68],[u-.91,z+1.68],[u,z+.62],[u,z-1.68]],
                    y-.62,()=>y+1.17,'l',.28);
            m.mark('mountRail'+suffix,mid,y+1.17,z);
          });
        }
      }else if(b==='D'){
        // The two counterweights move on opposite sides of the bearing.
        actuate(m,'reactorBallast'+suffix,()=>{
          const width=3.97+.39*(r-3),center=radius+width-.08;
          const z=25.87,y=depth+3.03;
          m.push();m.t(center,0,z);
          m.barrel(width*.94,width,-3.68,y-.68,10,'m');
          m.barrel(width,width*.82,y-.68,y,10,'l');
          const cap=m.barrel(width*.75,width*.71,y,y+.92,10,'d').cap1;
          glass(m,cap,y+.92,circle(width*.56,10),'#30425a','reactorMetal');
          m.mark('counterweight'+suffix,0,y+.67,0);
          m.pop();
        });
      }else if(b==='E'){
        // A four-way split flywheel. Each leg runs down its own guide.
        const outer=w-.73, shaft=outer-1.36;
        m.prism([[shaft-.76,23],[shaft-.76,29.23],[shaft+.76,29.23],[shaft+.76,23]],0,depth-2.81,'y','l');
        actuate(m,'reactorSupport'+suffix,()=>{
          const toe=variant==='deep-brace'?-.42:variant==='fast-brace'?.42:0;
          const z=18.65+toe,l=radius-3.74;
          const y=depth+(variant==='brace-release'?.91:.57);
          casting(m,[[l,z+1.29],[outer-3.64,24.57],[outer,24.57],[outer,22.47],
                       [l+2.1,z],[l,z]],-.77,(x,h)=>y-.10*(x-l),'m',.16);
          m.mark('stabilizerPad'+suffix,outer-1.39,y-.71,23.49);
        });
      }
      m.pop();
    }
  }

  // The unupgraded equipment case hangs from one rail, opposite the
  // weapon mount. Its lower cut keeps the new open waist visible.
  // This is the cooling unit, on the *opposite* rail to the rear gun.
  // WorkshopBack has already applied a .71/.72/.80 scale. Undo the
  // difference on the rotor so a spinning tip cannot scrape its lip.
  function packCooler(m,rank,heavy){
    const dual=rank===2, width=heavy?5.39:4.84;
    const lip=heavy?-10.62:-9.46, rear=lip+.55, z=26.87;
    const radius=heavy?4.56:4.20, bore=radius*.853;
    m.mark('back',0,lip-.82,z);
    m.mark('packHeel',0,-2.9,z);
    // Stagger the machined seat, recessed fan, spindle and cap. Each is
    // keyed to one depth in a fitting, even when the rails change sides.
    actuate(m,'packSeat',()=>{
      const x=width-.62;
      m.prism([[-x,29.3],[-x+.78,31.54],[x-.78,31.54],[x,29.3],[x,24.3],
               [x-1.42,22.58],[-x+1.42,22.58],[-x,24.3]],rear+.76,-2.9,'y','d');
    });
    actuate(m,'packCase',()=>{
      const x=width;
      m.prism([[-x,29.42],[-x+1.63,31.42],[x-1.63,31.42],[x,29.42],
               [x,24.4],[x-1.7,22.34],[-x+1.7,22.34],[-x,24.4]],rear,rear+2.55,'y','m');
    });
    m.push();m.t(0,lip,z);m.rz(Math.PI);m.sc(1,1,.71/.80);
    m.mark('coolerPivot',0,.43,0);
    m.mark('coolerAxis',0,1.43,0);
    m.mark('coolerTip',0,.43,bore*.90);
    actuate(m,'packWell',()=>inlet(m,radius,bore,8,rank));
    const hub=bore*.32;
    actuate(m,'packWheel',()=>{
      const total=dual?6:5, pitch=TAU/total;
      for(let j=0;j<total;j++){
        const point=(a,r)=>[Math.sin(a+pitch*j)*r,Math.cos(a+pitch*j)*r];
        const blade=[point(.0,hub*.85),point(.44,bore*.891),
                     point(.44+.58*pitch,bore*.891),point(pitch*.68,hub*.85)];
        // A broad white edge and a graphite return are legible at battle scale.
        const side=m.prism(blade,.24,.46,'y','d').t;
        glass(m,side,.46,blade,'#4e657d','reactorMetal');
        glass(m,side,.46,[blade[0],blade[1],point(.44+.19*pitch,bore*.891),
                          point(.23*pitch,hub*.85)],'#e5f3ff','reactorEdge');
      }
    });
    actuate(m,'packCap',()=>{
      const cap=m.barrel(hub,hub*.84,-.07,.72,8,'d').cap1;
      glass(m,cap,.72,circle(hub*.73,8,0),'#e7f7ff','reactorGlass');
      const dot=m.glow(cap,0,.72,0,hub*1.72,'#b4e8ff',.60);
      dot.motorLight='reactorGlow';
    });
    m.pop();
    if(!dual)return;
    for(const sign of [-1,1]){
      const key=sign<0?'L':'R';
      const inset=width-.24, x=inset+1.37;
      m.push();m.sc(sign,1,1);
      m.mark('packCell'+key,x,lip+.45,27);
      actuate(m,'packCell'+key,()=>{
        const cap=heavy?3.05:2.56;
        m.prism([[inset,30.62],[inset+cap*.36,32],[inset+cap,32],
                 [inset+cap,23],[inset+cap*.47,21.82],[inset,21.82]],lip-.19,rear+3.46,'y','d');
        for (const [a,b] of [[22.48,24.09],[29.76,31.52]]) {
          m.prism([[inset,a],[inset,b],[inset+cap+.18,b],[inset+cap+.18,a]],
                  lip-.66,rear+3.6,'y','m');
        }
        const glassFace=m.box(inset+.41,lip-.43,24.09,inset+cap-.41,lip-.15,29.76,'r')[2];
        glass(m,glassFace,lip-.43,[[inset+.78,24.38],[inset+cap-.78,24.38],
            [inset+cap-.78,29.47],[inset+.78,29.47]],'#e5f4ff','reactorGlass');
      });
      m.pop();
    }
  }
  const stockPack=workshopBaseBack;
  workshopBaseBack=(m,L,rank,ps)=>{
    const kind=styleOf(L).pack;
    if(!['box','block'].includes(kind) || (kind==='block' && rank===2 && L.parts.back.finish==='tank'))
      return stockPack(m,L,rank,ps);
    if(rank) return packCooler(m,rank,kind==='block');
    m.mark('back',0,-9.8,27);
    const x=kind==='box'?4.68:5.74;
    const rear=kind==='box'?-9.9:-11.6;
    m.prism([[-x,29.7],[-x+.9,32],[x-.9,32],[x,29.7],[x,25.06],[x-1.6,22.94],
             [-x+1.6,22.94],[-x,25.06]],rear,-2.9,'y','d');
    m.prism([[-x+.57,29.8],[x-.57,29.8],[x-1.38,26.8],[-x+1.38,26.8]],
            rear-.72,rear+.19,'y','m');
  };

  // The unassigned form grows on the vertical waist bearing. No free
  // armour appears outboard when a wide donor meets a narrow body.
  const signatureTrim=ROBOT_RIG.trim;
  ROBOT_RIG.trim=(m,L,ly,ps)=>{
    if(L.workshopFamily || L.form<2)return signatureTrim(m,L,ly,ps);
    m.mark('form',0,-7,23);
    const step=L.form-2, radius=4.64+step*.26;
    m.cyl(radius-.44,radius,15.28,16.71,10,'d');
    if(step>0) m.cyl(radius,radius-.32,16.71,17.35,10,'m');
    if(step>1){
      for(const sign of [-1,1]) {
        m.push();m.sc(sign,1,1);
        m.prism([[3.68,15.58],[5.41,15.58],[6.02,16.87],[4.63,18.43],[3.68,18.43]],
                -2.57,2.4,'y','d');
        m.pop();
      }
    }
  };

  ROBOT_RIG.core = (m,L,ly,ps)=>{
    const part=L.parts.core, r=part.rank, b=part.branch;
    let style=styleOf(L).core;
    if(part.finish && r<3)style=({snake:'grill',speed:'slim',fire:'grill',pulse:'oct',tank:'wide',rocket:'sleek'})[part.finish]||style;
    const w=ly.tw;
    const width=b==='A'?w:style==='wide'?w-.08:w-.28;
    const depth= r<3 ? ({oct:5.45,wide:6.4,slim:4.6,grill:5.6,sleek:5.5})[style]||5.5
      :({A:6.2,B:5.2,C:5.55,D:5.75,E:5.55})[b];
    m.mark('waist',0,0,15.15);
    m.cyl(4.05,4.45,14.6,17.25,10,'d');
    m.cyl(3.35,3.04,32.52,33.66,10,'d');
    m.fittedShell=true;
    m.fittedRank=r;
    m.fittedFinish=workshopShell(part);
    m.coreFy=m.workshopChestY=depth;
    m.beltHeight=16.48;
    m.inductors=style==='oct' && !b && !part.finish && L.robot==='razryad';
    hull(m,part,style,width,depth);
    reactor(m,depth,r,b);
  };
})();
