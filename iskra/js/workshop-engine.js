'use strict';

/* The game and the drafting table use the same mesh builders and anchor coordinates. */
const WORKSHOP_NATIVE = {...ROBOT_RIG};
Object.assign(ROBOT_RIG, {
  head: workshopHead, core: workshopCore, back: workshopBack,
  arms: workshopArms, legs: workshopLegs, mounts: workshopMounts,
  weapon: workshopWeapon, trim:workshopTrim,
  resolveLook(look) {
    return look.form>=2 && look.workshopFamily===undefined
      ? {...look,workshopFamily:workshopAutoFamily(look.parts)} : look;
  }
});

const WORKSHOP_PARTS = {...WORKSHOP_UPPER_CATALOG, ...WORKSHOP_LIMB_CATALOG};
const WORKSHOP_PAIRS = {
  flywheel:['legsE','coreD'], carousel:['legsE','armsC'], fort:['legsA','coreA'],
  trapper:['legsC','backB'], forge:['armsD','coreB'], lighthouse:['coreC','headB'],
  mirror:['headD','backB'], lancet:['headC','armsA'], interceptor:['backC','headA'],
  heron:['legsD','backA'], shuttle:['legsB','armsB']
};
function workshopFamilyRequirements(id) {
  return (WORKSHOP_PAIRS[id] || []).map(key=>({part:key.slice(0,-1),branch:key.slice(-1),rank:3}));
}
function activeFormFamilies() {
  return Object.fromEntries(Object.entries(WORKSHOP_FORM_CATALOG).filter(([id]) =>
    workshopFamilyRequirements(id).every(({part,branch}) => isActivePartBranch(part,branch))));
}
function workshopEligibleFamilies(parts, { includeArchived = true } = {}) {
  const fitted = new Set(Object.entries(parts).filter(([,p])=>p.rank>=3).map(([id,p])=>id+p.branch));
  const families = includeArchived ? WORKSHOP_FORM_CATALOG : activeFormFamilies();
  return Object.keys(families).filter(id=>WORKSHOP_PAIRS[id].every(key=>fitted.has(key)));
}
function workshopAutoFamily(parts) {
  return workshopEligibleFamilies(parts)[0] || null;
}

const WORKSHOP_ALLOWED = Object.fromEntries(SLOTS.map(slot => [slot,
  WEAPON_ORDER.filter(id => canMountWeapon(id, slot))
]));
const WORKSHOP_WEAPON_LEVELS = [1,4,8,8];
const WORKSHOP_BASE_STAGES = {
  head:['Шлем стартовой основы и короткая шея.','По бокам шлема появляются оправы оптики.','Анализатор добавляет выступающий прибор на шлеме.'],
  core:['Несущий корпус определяет ширину плеч и посадку таза.','Первая бронеплита или усиленные грани закрывают раму.','Второе усиление меняет переднюю панель и наружные рёбра.'],
  arms:['Два шарнирных звена и свободная кисть с портом.','Плечевая секция и манжета получают броню.','Утолщённая внешняя накладка защищает предплечье.'],
  legs:['Две опоры с короткой стопой соединены поперечиной таза.','Утолщаются голени и опорные площадки.','Коленные накладки и широкие стопы готовят ходовую к развилке.'],
  back:['Ранец основы стоит на опоре за торсом.','На ранце появляется узел отвода тепла.','Второй ранг добавляет конденсатор и наружные детали ранца.']
};

function workshopDefault() {
  return {base:'iskra', parts:{head:{rank:2,branch:null},core:{rank:2,branch:null},
    arms:{rank:4,branch:'A'},legs:{rank:4,branch:'E'},back:{rank:1,branch:null}},
    slots:{armL:{id:'blaster',stage:2},armR:null,shL:null,shR:{id:'missiles',stage:1},back:null,chest:null},
    family:null,path:'A'};
}
function workshopInteger(value,low,high) {
  const n = Number(value);
  return Number.isFinite(n) ? clamp(Math.round(n),low,high) : low;
}
function workshopWeaponVariantStage(id) {
  const group = weaponVariantGroup(id);
  if (!group) return null;
  const index = WORKSHOP_WEAPON_LEVELS.findIndex(level => level >= MODULE_VARIANTS[group].minRank);
  return index < 0 ? null : index + 1;
}
function workshopWeaponVariant(id, stage, variant) {
  const minimum = workshopWeaponVariantStage(id);
  if (minimum === null || stage < minimum) return null;
  return moduleVariant(weaponVariantGroup(id),variant)?.id || null;
}
function workshopSlotLevel(stage, level) {
  if (stage === 4 && level === WEAPON_MAX_LEVEL) return level;
  if (stage !== 4 && Number.isInteger(level) && level >= 1 && level <= WEAPON_MAX_LEVEL &&
      workshopWeaponLevelStage(level) === stage) return level;
  return WORKSHOP_WEAPON_LEVELS[stage - 1];
}
function workshopNormalize(input) {
  if (!input || typeof input !== 'object') return workshopDefault();
  const base = ROBOTS.find(r => r.id===input.base) || ROBOTS[0];
  const state = {base:base.id,parts:{},slots:{},family:null,path:input.path==='B'?'B':'A'};
  for (const id of PART_ORDER) {
    const value = input.parts?.[id] || {};
    const rank = workshopInteger(value.rank,0,5);
    const alias = currentPartBranch(id,value.branch);
    const branch = rank<3 ? null : Object.hasOwn(WORKSHOP_PARTS[id],alias) ? alias : 'A';
    state.parts[id] = partVariantRecord(id,rank,branch,value.variant,value.finish);
  }
  const used = new Set();
  for (const slot of SLOTS) {
    const w = input.slots?.[slot];
    const storedId = w?.id;
    const storedEvolution = typeof storedId === 'string' && Object.hasOwn(EVOS, storedId) ? storedId : undefined;
    const id = storedEvolution ? EVOS[storedEvolution].from : typeof storedId === 'string' ? legacyWeaponBase(storedId) : storedId;
    state.slots[slot] = null;
    if (used.has(id) || !WEAPON_ORDER.includes(id)) continue;
    const fieldMount = !WORKSHOP_ALLOWED[slot].includes(id);
    if (fieldMount && w.fieldMount !== true) continue;
    if (id !== storedId && SLOTS.some(other => {
      const current = input.slots?.[other];
      return current?.id === id && (WORKSHOP_ALLOWED[other].includes(id) || current.fieldMount === true);
    })) continue;
    const evolved = storedEvolution || storedId === 'bladestorm' || storedId === 'bladedance';
    const stage = evolved ? 4 : workshopInteger(w.stage,1,4);
    const variant = workshopWeaponVariant(id,stage,w.variant);
    const level = workshopSlotLevel(stage,w.level);
    const fitted = {id,stage};
    const evolution = stage === 4 ? weaponEvolutionId(id, storedEvolution || w.evolution) : undefined;
    if (evolution && evolution !== WEAPONS[id].evo) fitted.evolution = evolution;
    if (level !== WORKSHOP_WEAPON_LEVELS[stage - 1]) fitted.level = level;
    if (variant) fitted.variant = variant;
    if (fieldMount) fitted.fieldMount = true;
    state.slots[slot] = fitted;
    used.add(id);
  }
  if (typeof input.family === 'string' && Object.hasOwn(WORKSHOP_FORM_CATALOG,input.family)) state.family = input.family;
  return state;
}

function workshopBlueprintFromRun(player, robot) {
  const slots = {};
  for (const weapon of player.weapons) {
    const { slot, lvl, evo, variant } = weapon;
    const id = baseOf(weapon);
    slots[slot] = { id, stage: evo ? 4 : workshopWeaponLevelStage(lvl), level: lvl,
      evolution: evo ? weapon.id : undefined, variant, fieldMount: !WORKSHOP_ALLOWED[slot]?.includes(id) };
  }
  const look = ROBOT_RIG.resolveLook({ ...player.look, parts:player.parts, form:player.form });
  return workshopNormalize({ base:robot.id, parts:player.parts, slots,
    family:look.workshopFamily, path:look.workshopPath });
}

function workshopWeaponForSlot(slot, item) {
  const evo = item.stage === 4;
  const variant = workshopWeaponVariant(item.id,item.stage,item.variant);
  return {id:evo ? weaponEvolutionId(item.id,item.evolution) : item.id, lvl:workshopSlotLevel(item.stage,item.level), evo, slot,
    ...(variant ? {variant} : {}),
    t:0.2, st:{}, anim:{fire:0,out:0}};
}
function workshopBeltPreview(w, t) {
  const { cd, rounds, interval, pause } = applyBeltVariantStats(w, weaponLevelStats(w)), a = w.anim;
  const reload = Math.max(cd, BELT_MIN_RELOAD);
  const shotAt = index => index * interval + Math.floor(index / 3) * (pause || 0);
  const last = shotAt(rounds-1), age = t % (last + reload);
  let index = rounds - 1;
  while (shotAt(index) > age + 1e-8) index--;
  const recoil = shot => shot < 0 ? 0 : clamp(1 - (age - shotAt(shot)) * BELT_RECOIL_DECAY, 0, 1);
  const twin = w.id !== 'burstBelt' && workshopWeaponStage(w) >= 3;
  a.beltShot0 = recoil(twin && index % 2 ? index - 1 : index);
  a.beltShot1 = twin ? recoil(index % 2 ? index : index - 1) : 0;
  a.beltFeed = (index + 1) / rounds;
  if (age >= last) a.beltReload = (age - last) / reload;
  a.fire = 0;
}
function workshopCannonPreview(w, t) {
  const { cd, windup, lockTime } = weaponLevelStats(w), a = w.anim;
  const twin = w.id === 'twinchamber';
  const cycle = cd + windup, repeat = twin ? Math.ceil(CANNON_EXTRA_INTERVAL / cycle) : 1;
  const phase = t % (repeat * cycle);
  const age = phase % cycle, chargeAt = windup + CANNON_FLASH_DURATION;
  const follow = twin && phase < cycle && age >= chargeAt;
  const next = windup + CANNON_FOLLOW_DELAY;
  a.cannonCell = Number(follow);
  if (age < windup) a.cannonCharge = age / windup;
  if (follow && age < next) a.cannonCharge = seg(age, chargeAt, next);
  const shot = follow && age >= next ? next : windup;
  if (age >= shot) cannonShotPose(a, age - shot, Boolean(lockTime));
  a.fire = 0;
}
function workshopShockPreview(w, t) {
  if (w.id === 'faultline') {
    const { cd, windup } = EVOS.faultline.base, age = t % (cd+windup);
    w.anim.shockLead = age < windup ? age / windup : 0;
    w.anim.fire = age < windup ? 0 : clamp(1-(age-windup)*7,0,1);
    return;
  }
  const { cd, amount } = weaponLevelStats(w), interval = shockPulseInterval(w.evo);
  const first = .26, age = t % Math.max(cd, first + amount * interval);
  const ordinal = Math.min(amount - 1, Math.floor((age - first) / interval));
  const next = ordinal + 1, before = next < amount ? first + next * interval - age : Infinity;
  const a = w.anim;
  a.fire = ordinal < 0 ? 0 : clamp(1 - (age - first - ordinal * interval) * 7, 0, 1);
  a.shockLead = clamp(1 - before / (next ? .09 : .16), 0, 1);
  a.shockIndex = Math.max(0, ordinal);
  a.shockNext = next;
}
function workshopFormIndex(parts) {
  const total = Object.values(parts).reduce((n,p)=>n+p.rank,0);
  return FORMS.reduce((current,form,i)=>total>=form.at ? i : current,0);
}

function workshopPreviewPulseBolts(mesh,look,age,pitch) {
  const flight=age/.58;
  if (!(flight>=0 && flight<1)) return;
  const sp=Math.sin(pitch),cp=Math.cos(pitch);
  const travel=flight*(21+12*flight);
  const opacity=Math.min(1,age/.045)*(1-ease.inOutCubic(seg(flight,.44,1)));
  mesh.framePoints ||= [];
  mesh.g='back';
  for (let row=0;row<look.parts.back.rank-2;row++) for (const side of ['L','R']) {
    const port=mesh.anchors['cell'+side+row];
    if (!port) continue;
    const {p,d}=port;
    mesh.push();
    mesh.t(p[0]+d[0]*travel,p[1]+d[1]*travel,p[2]+d[2]*travel);
    // Billboard the same short charge profile as the field renderer.
    mesh.rx(Math.PI/2-pitch);
    mesh.rz(Math.atan2(d[1]*sp+d[2]*cp,d[0]));
    mesh.sc(.6+.4*Math.min(1,age/.075));
    const faces=mesh.plate(PULSE_BOLT_OUTLINE,'z',0,'a');
    for (const face of faces) {
      face.signalColor=look.pal.a;face.al=opacity;
      mesh.line(face,-2.5,0,0,3,0,0,'#ffffff',.76,.9).signal=true;
    }
    mesh.prims[faces[0].pi].airborne=true;
    mesh.pop();
  }
}

function workshopPreviewGrenades(mesh, w, time) {
  const { flight, focus } = weaponLevelStats(w);
  for (const [index, shot] of w.anim.grenadeShots.entries()) {
    const age = time - shot;
    if (age < 0 || age >= flight) continue;
    const port = mesh.anchors[w.slot + 'Grenade' + index];
    if (!port) continue;
    const [x,y,z] = port.p, [dx,dy] = port.d;
    const u = age / flight, travel = u * (focus ? 29 : index ? 21 : 26) / (Math.hypot(dx,dy) || 1);
    const start = mesh.prims.length;
    const radius = focus ? 1.04 : index ? .66 : .88;
    mesh.framePoints ||= [];
    const previousSlot = mesh.slot;
    mesh.slot = w.slot;
    mesh.push();
    mesh.t(x + dx * travel,y + dy * travel,z * (1 - .78 * u) + Math.sin(Math.PI * u) * (focus ? 17 : 13));
    mesh.rz(Math.atan2(dy,dx) - Math.PI / 2);
    mesh.rx(.73 - u * 1.24);
    const body = mesh.barrel(radius * .72,radius,-1.48,-.33,8,'d');
    mesh.barrel(radius,radius * .62,.31,1.43,8,'d');
    const stripe = mesh.barrel(radius * 1.02,radius * 1.02,-.35,.33,8,'l');
    for (const face of stripe.s) face.signalColor = weaponDef(w).color;
    if (focus) {
      const noseStripe = mesh.barrel(radius * .9,radius * .82,.64,.91,8,'l');
      for (const face of noseStripe.s) face.signalColor = '#fff0d4';
    }
    body.cap0.signalColor = '#745538';
    for (const piece of mesh.prims.slice(start)) piece.airborne = true;
    mesh.pop();
    mesh.slot = previousSlot;
  }
}

function workshopScene(input, options={}) {
  const s = workshopNormalize(input);
  const t = Number.isFinite(options.t) ? options.t : 0;
  const aim = Math.PI/2 + (options.yaw ?? -0.52);
  const action = options.action || 'idle';
  const firing = action==='fire', walking = action==='walk';
  const quietAssembly = action==='transform' && options.reducedMotion;
  const robot = ROBOTS.find(r=>r.id===s.base);
  const look = makeLook(robot,s.parts,workshopFormIndex(s.parts),0);
  look.workshopFamily = s.family;
  look.workshopPath = s.path;
  const pulse = firing ? Math.max(0,1-(t%0.85)*3.1) : 0;
  if (firing && s.parts.head.branch==='A') look.tacticalFiredAt=t-(t%0.85);
  if (firing && s.parts.head.branch==='B' && s.parts.head.rank>=4) look.radarFiredAt=t-(t%1.6);
  if (firing && s.parts.head.branch==='C') look.visorFiredAt=t-(t%0.85);
  if (firing && s.parts.head.branch==='E') look.hackFiredAt=t-(t%1.5);
  if (firing && s.parts.head.branch==='F') look.cascadeFiredAt=t-(t%1.45);
  if (firing && s.parts.legs.branch==='F') look.interruptFiredAt=t-(t%1.35);
  if (firing && s.parts.arms.branch==='E') look.shoveFiredAt=t-(t%1.4);
  if (firing && s.parts.back.branch==='A') look.pulseBankFiredAt=t-(t%2.4);
  if (firing && s.parts.back.branch==='C') look.repulsorFiredAt=t-(t%2.5);
  if (firing && s.parts.back.branch==='B') look.haloFiredAt=t-(t%.4);
  if (firing && s.parts.back.branch==='G') look.slowFieldFiredAt=t-(t%1.65);
  if (firing && s.parts.back.branch==='H') look.decoyFiredAt=t-(t%1.7);
  if (firing && s.parts.back.branch==='J') look.cryoFieldFiredAt=t-(t%1.9);
  if ((firing || walking) && s.parts.back.branch==='I') {
    const period = 1.28, cycle = Math.floor(t / period);
    look.mineLayerFiredAt = cycle * period;
    look.mineLayerSide = s.parts.back.rank === 3 ? 0 : cycle % 2 ? 1 : -1;
  }
  if (firing && s.parts.arms.branch==='F') {
    const period = 1.75, age = t % period;
    const secondary = s.parts.arms.rank === 5 && age >= GRENADE_SECOND_DELAY;
    look.grenadeSide = secondary ? 1 : -1;
    look.grenadeFiredAt = t - age + (secondary ? GRENADE_SECOND_DELAY : 0);
  }
  if (firing && s.parts.back.branch==='F') {
    const cycle = t % 1.45;
    look.radiatorFiredAt = t - cycle;
    look.radiatorCharge = clamp((cycle - 0.5) / 0.95, 0, 1);
  }
  if (s.parts.core.branch === 'E') {
    const { settle } = stabilizerStage(s.parts.core);
    look.stabilizerSet = walking ? 0 : options.static || action === 'transform' ? 1 : clamp(t / settle, 0, 1);
    if (firing && s.parts.core.rank === 5 && t >= settle) look.stabilizerFiredAt = t - (t - settle) % 2.2;
  }
  const mounts = SLOTS.filter(id=>s.slots[id]).map(slot=>{
    const w = workshopWeaponForSlot(slot,s.slots[slot]);
    if (firing) {
      w.anim.fire=pulse;
      const base=baseOf(w);
      if (base==='drones' || base==='mines' || w.id==='anchorwell') w.anim.payloadTime=t;
      if (w.id === 'forgejet') {
        const phase = t % 2.03;
        w.anim.previewFlame = true;
        w.anim.plume = clamp(Math.min(phase/.14,(1.31-phase)/.15),0,1);
        w.anim.fire = w.anim.plume;
      } else if (base==='flamer') {
        const phase=t%1.65;
        w.anim.plume=w.evo ? 1 : clamp(Math.min(phase/.13,(1.12-phase)/.2),0,1);
        if (w.evo) w.st.a=t*EVOS.supernova.base.spin;
      }
      if (base==='flamer' && w.variant==='rear-dump') {
        const phase = t % 1.75;
        w.anim.thermalCharge = phase < 1.16 ? phase / 1.16 : 0;
        if (phase >= 1.16) w.anim.thermalFlashAt = t-phase+1.16;
      }
      if (w.id === 'longrail') {
        const { windup, cd } = EVOS.longrail.base;
        const phase = t % (cd+windup);
        w.st.charge = Math.max(0,windup-phase);
        w.anim.fire = phase >= windup ? 1-seg(phase,windup,windup+.23) : 0;
      }
      if (base==='missiles') {
        const cycle=1.5, phase=t%cycle;
        const rack=workshopMissileRack(w);
        w.anim.previewMissiles=true;
        w.anim.rackShots=rack.stations.map((_,i)=>{
          const launch=.20+i*(w.id==='skyguard' ? .19 : .14);
          return {time:t-phase+launch-(phase<launch ? cycle : 0),reload:.56};
        });
      }
      if (base==='saw') {
        // Rest on the bearing before release and after the returning edge seats.
        w.anim.previewThrow=clamp(((t%2.1)-.32)/1.20,0,1);
        w.anim.fire=0;
      }
      if (base==='trigon') {
        const twin = w.id === 'triad', longReach = w.id === 'longcurve';
        const phase=t%(twin ? 3.45 : longReach ? 2.8 : 2.1);
        const scales = moduleVariant('trigon', w.variant)?.scales;
        const flight = (longReach ? 1.68 : 1.2) * (scales?.range ?? 1) / (scales?.speed ?? 1);
        w.anim.triangleIndex=Number(twin && phase>=1.7);
        w.anim.previewThrow=clamp((phase-(w.anim.triangleIndex ? 1.7 : 0)-.32)/flight,0,1);
        w.anim.fire=0;
      }
      if (base==='beltgun') workshopBeltPreview(w,t);
      if (base==='cannon') workshopCannonPreview(w,t);
      if (base==='grenadeLauncher') {
        const cycle = w.id === 'pinpoint' ? 2.15 : w.evo ? 1.95 : 1.65;
        const first = t - t % cycle;
        w.anim.grenadeShots = w.id === 'barrage' ? [first, first + GRENADE_SECOND_DELAY] : [first];
        w.anim.fire = 0;
      }
      if (base==='shock') workshopShockPreview(w,t);
      if (base==='deflector') {
        w.anim.deflectorPreview=true;
        w.anim.deflectorAt=t-(t%2.1)+.46;
        w.anim.fire=0;
      }
      if (base==='cryo') {
        const age = t % 2.6;
        const end = 1.60 * (moduleVariant('cryo', w.variant)?.scales?.dur ?? 1);
        w.anim.cryoActive = (0.3 + 0.7 * seg(age, 0, 0.1)) * (1 - seg(age, end, end + 0.15));
        if (w.id === 'cryofork') {
          const spread = ease.outCubic(seg(age, 0, 0.24)) * (1 - ease.inOutCubic(seg(age, end, end + 0.36)));
          w.anim.cryoForkYaw = [-0.28 - 0.23 * spread, 0.28 + 0.39 * spread];
          w.anim.cryoForkPreview = true;
        }
        w.anim.cryoAux = w.id === 'zero' ? cryoAuxPose(age) : 0;
        w.anim.fire = 0;
      }
    }
    return w;
  });
  const isolatedGesture=mounts.length>0 && mounts.every(w=>w.anim.previewThrow!==undefined || w.anim.beltFeed!==undefined ||
    w.anim.cannonCell!==undefined || w.anim.grenadeShots || w.anim.cryoActive!==undefined || w.anim.shockLead!==undefined);
  const options3D = {aim,hd:aim+(walking?Math.sin(t*2)*0.13:0),moving:walking?1:0,
    wp:t*7,dist:t*90,armed:true,mounts,static:options.static || quietAssembly,kick:isolatedGesture ? 0 : pulse*.36,headYaw:walking?Math.sin(t)*.12:0,
    siege:s.parts.arms.branch==='A' && s.parts.arms.rank===5 && !walking,reducedMotion:options.reducedMotion};
  if (walking && s.parts.legs.rank >= 3 && s.parts.legs.branch === 'C') {
    options3D.hd = aim;
    options3D.spiderMotion = { travel: t * 57, weight: 1, x: 0, y: 1 };
  }
  if(firing && s.parts.arms.branch==='C' && s.parts.arms.rank>=3) {
    const pairs=s.parts.arms.rank-2, count=pairs*2, cycle=[.60,.52,.42][pairs-1];
    options3D.mg=[]; options3D.mgF=[];
    for(let i=0;i<count;i++) {
      const side=i%2===0?1:-1, row=Math.floor(i/2);
      options3D.mg.push(side*(.61+row*.29)+.27*Math.sin(t*2.4+i*.83));
      const elapsed=t-cycle*i/count;
      options3D.mgF.push(elapsed<0 ? 0 : Math.max(0,1-(elapsed%cycle)*6));
    }
  }
  const pose=robotPose(look,t,options3D);
  const selection=options.transformPart || options.focus;
  const slot=action==='transform' && selection?.startsWith('slot:') ? selection.slice(5) : null;
  if(slot && Object.hasOwn(s.slots,slot)) {
    const item=s.slots[slot];
    // An empty socket has nothing to replay. Keep the rest of the robot seated.
    if(!item) return {look,mesh:buildRobot(look,pose),t,pulse};
    const rarity=moduleVariant(weaponVariantGroup(item.id),item.variant)?.rarity;
    const previousMounts=item.stage===1 ? mounts.filter(w=>w.slot!==slot)
      : mounts.map(w=>w.slot===slot ? workshopWeaponForSlot(slot,{...item,stage:item.stage-1,variant:undefined}) : w);
    const previousPose={...pose,mounts:previousMounts};
    const q=quietAssembly && rarity ? 1 : seg(t%3,.36,1.9);
    let mesh;
    if(q<=0) mesh=buildRobot(look,previousPose);
    else if(q>=1) mesh=buildRobot(look,pose);
    else mesh=weaponStageMesh(buildRobot(look,previousPose),buildRobot(look,pose),slot,q);
    const grade=workshopRarityAssembly(mesh,'slot:'+slot,rarity,t,quietAssembly);
    return {look,mesh,t,pulse,stagePreview:{previous:look,previousPose,pose,slot,grade}};
  }
  const stagePreview=action==='transform' && look.parts[selection]?.rank>0;
  if(stagePreview) {
    const previous=cloneLook(look), rank=look.parts[selection].rank-1;
    const {branch,variant,finish}=look.parts[selection];
    const rarity=moduleVariant(partVariantGroup(selection,branch),variant)?.rarity;
    previous.parts[selection]=partVariantRecord(selection,rank,rank>=3?branch:null,undefined,finish);
    const previousPose=robotPose(previous,t,options3D);
    const seatedStage=usesPartStageMesh(previous,look,selection);
    const q=quietAssembly && rarity ? 1 : seatedStage && quietAssembly ? seg(t,.1,.82) : seg(t%3,.36,1.9);
    let mesh;
    if(selection==='back' && freeBackStage(look.parts.back)) mesh=backStageMesh(previous,look,pose,q);
    else if(seatedStage) mesh=partStageMesh(previous,look,pose,selection,q,quietAssembly);
    else if(q<=0) mesh=buildRobot(previous,previousPose);
    else if(q>=1) mesh=buildRobot(look,pose);
    else mesh=assemblyStageMesh(buildRobot(previous,previousPose),buildRobot(look,pose),q,pr=>pr.g===selection);
    const grade=workshopRarityAssembly(mesh,selection,rarity,t,quietAssembly);
    return {look,mesh,t,pulse,stagePreview:{previous,previousPose,pose,part:selection,grade}};
  }
  const mesh=buildRobot(look,pose);
  if (look.pulseBankFiredAt!==undefined) {
    workshopPreviewPulseBolts(mesh,look,t-look.pulseBankFiredAt,meshPitch(options.view,options));
  }
  for (const w of mounts) if (w.anim.grenadeShots) workshopPreviewGrenades(mesh,w,t);
  if (action==='transform') {
    // Separate complete assemblies along their mounting axes and seat them again.
    const spread=(1-Math.cos(t*2.2))*.5;
    const sideAxis=m3yaw(aim);
    const displacement={head:[0,0,9],back:[0,-9,4],legs:[0,0,-7],core:[0,0,0]};
    function assemblyMotion(pr) {
      let d;
      // The rear gun already passes through the halo's opening. They travel
      // together on the exploded view's rear axis to preserve that clearance.
      if(s.parts.back.branch==='B' && s.slots.back && pr.g==='back') {
        d=[0,-13,8];
      } else if(pr.slot && !pr.slot.startsWith('arm')) {
        d=pr.slot==='back'?[0,-13,8]:pr.slot==='chest'?[0,12,0]:[pr.slot==='shR'?2:-2,0,12];
      } else d=pr.g==='arms'?[pr.side*10,0,0]:displacement[pr.g];
      if(!d) return null;
      const world=m3ap(sideAxis,d);
      return m3t(world[0]*spread,world[1]*spread,world[2]*spread);
    }
    mesh.animate(pr=>({m:assemblyMotion(pr)}),assemblyMotion);
  }
  return {look,mesh,t,pulse};
}

function workshopRarityAssembly(mesh,target,rarity,time,quiet) {
  if (!RARITY_INSTALLS[rarity]) return null;
  const progress=quiet ? 1 : seg(time%3,.92,2.69);
  if (!quiet) fitModuleInlays(mesh,target,progress,rarity);
  return { target,rarity,progress,quiet };
}

let workshopStageFrame, workshopBackFrame;
function workshopDraw(canvas,input,options={}) {
  if (!canvas) return;
  const box=canvas.getBoundingClientRect();
  if(box.width<1 || box.height<1) return;
  const dpr=Math.min(window.devicePixelRatio||1,2);
  const w=box.width,h=box.height,pw=Math.round(w*dpr),ph=Math.round(h*dpr);
  if(canvas.width!==pw) canvas.width=pw;
  if(canvas.height!==ph) canvas.height=ph;
  const c=canvas.getContext('2d');
  c.setTransform(dpr,0,0,dpr,0,0);c.clearRect(0,0,w,h);
  const {look,mesh,t,pulse,stagePreview}=workshopScene(input,options);
  const view=options.view==='top'?'top':'front';
  const pitch=options.pitch ?? VIEW_PITCH[view], sp=Math.sin(pitch),cp=Math.cos(pitch);
  const project=p=>[p[0],-p[1]*sp-(p[2]-mesh.zc)*cp];
  let xmin=Infinity,xmax=-Infinity,ymin=Infinity,ymax=-Infinity;
  function include(v) {
    const [x,y]=project(v);
    xmin=Math.min(xmin,x);xmax=Math.max(xmax,x);ymin=Math.min(ymin,y);ymax=Math.max(ymax,y);
  }
  const backClose=options.focus==='back' && options.mode!=='combat' && freeBackStage(look.parts.back);
  if(backClose) {
    const framingState={...input,parts:{...input.parts,back:{...look.parts.back,rank:5}}};
    const key=JSON.stringify([framingState,options.yaw,pitch]);
    if(workshopBackFrame?.key!==key) {
      const frame=workshopScene(framingState,{action:'idle',yaw:options.yaw,static:true});
      for(const pr of frame.mesh.prims) if(pr.backPiece)
        for(let i=pr.v0;i<pr.v1;i++) include(frame.mesh.V[i]);
      workshopBackFrame={key,bounds:[xmin-5,xmax+5,ymin-5,ymax+5]};
    }
    [xmin,xmax,ymin,ymax]=workshopBackFrame.bounds;
  } else if(stagePreview) {
    // Fit both native endpoint poses once: zoom stays still while the silhouette grows.
    const closeSlot=stagePreview.slot && options.focus==='slot:'+stagePreview.slot && options.mode!=='combat';
    const closePart=stagePreview.part && options.focus===stagePreview.part && options.mode!=='combat';
    const key=JSON.stringify([input,options.yaw,pitch,stagePreview.slot,stagePreview.part,closeSlot,closePart]);
    if(workshopStageFrame?.key!==key) {
      const endpoints=[[stagePreview.previous,stagePreview.previousPose||stagePreview.pose],[look,stagePreview.pose]];
      for(const [state,pose] of endpoints) {
        const endpoint=buildRobot(state,{...pose,static:true,breath:0});
        if(closeSlot) {
          include(endpoint.pa['socket_'+stagePreview.slot]);
          for(const pr of endpoint.prims) if(pr.slot===stagePreview.slot || pr.hostSlot===stagePreview.slot)
            for(let i=pr.v0;i<pr.v1;i++) include(endpoint.V[i]);
        } else if(closePart) {
          for(const pr of endpoint.prims) if(pr.g===stagePreview.part)
            for(let i=pr.v0;i<pr.v1;i++) include(endpoint.V[i]);
        } else for(const v of endpoint.V) include(v);
      }
      const margin=closeSlot || closePart ? 6 : 3;
      workshopStageFrame={key,bounds:[xmin-margin,xmax+margin,ymin-margin,ymax+margin]};
    }
    [xmin,xmax,ymin,ymax]=workshopStageFrame.bounds;
  } else if (mesh.framePoints) {
    // Keep the workbench camera on the carrier as a preview round leaves the screen.
    for (const v of mesh.framePoints) include(v);
    for (const p of mesh.prims) if (!p.airborne) {
      for (let i=p.v0;i<p.v1;i++) include(mesh.V[i]);
    }
  } else for (const v of mesh.V) include(v);
  const projectedScale=robotK(look,view);
  const combat=options.mode==='combat';
  const screenW=window.innerWidth,screenH=window.innerHeight;
  const fieldScale=screenH>screenW ? clamp(screenW/400,.62,2.2) : clamp(Math.sqrt(screenW*screenH/470000),.62,2.2);
  const zoom=clamp(options.zoom||1,.55,3);
  const margin=options.action==='transform'?.76:.84;
  const stageClose=stagePreview && (stagePreview.slot && options.focus==='slot:'+stagePreview.slot || stagePreview.part && options.focus===stagePreview.part);
  let scale=combat ? projectedScale*fieldScale : stageClose || backClose
    ? Math.min(w*.92/Math.max(35,xmax-xmin),h*.92/Math.max(33,ymax-ymin))
    : zoom*Math.min(w*margin/Math.max(43,xmax-xmin),h*margin/Math.max(53,ymax-ymin));
  let target=[(xmin+xmax)/2,(ymin+ymax)/2];
  const focus=options.focus || '';
  if(focus && !combat && !backClose && options.action!=='transform') {
    const slot=focus.replace(/^slot:/,'');
    const key=slot==='armL'?'dockL':slot==='armR'?'dockR':'socket_'+slot;
    const mounting=focus.startsWith('slot:') || SLOTS.includes(focus) && focus!=='back';
    const point=mounting ? mesh.pa[key] : mesh.pa[focus];
    if (point) target=project(point);
    if (point && (mounting || focus==='head')) {
      if (slot.startsWith('sh')) target[1]-=3;
      // Compare the selected part at a stable scale, independent of the fitted module.
      // Allow space for unusually tall antennae and long mounted weapons.
      let halfW=mounting ? 25 : 17, halfH=mounting ? 23 : 16;
      const flight=mesh.throwBounds?.[slot];
      if (flight) {
        const screen=[target,...flight.map(project)];
        const xs=screen.map(p=>p[0]),ys=screen.map(p=>p[1]);
        target=[(Math.min(...xs)+Math.max(...xs))/2,(Math.min(...ys)+Math.max(...ys))/2];
        halfW=Math.max(halfW,(Math.max(...xs)-Math.min(...xs))/2);
        halfH=Math.max(halfH,(Math.max(...ys)-Math.min(...ys))/2);
      }
      for (const pr of mesh.prims) {
        const belongs=mounting ? pr.hostSlot===slot || pr.slot===slot : pr.g==='head';
        if (!belongs || pr.airborne) continue;
        for (let i=pr.v0;i<pr.v1;i++) {
          const [x,y]=project(mesh.V[i]);
          halfW=Math.max(halfW,Math.abs(x-target[0]));
          halfH=Math.max(halfH,Math.abs(y-target[1]));
        }
      }
      scale=.92*Math.min(w/(2*halfW),h/(2*halfH));
    }
  }
  const offsetX=w/2-target[0]*scale,offsetY=h/2-target[1]*scale;
  c.translate(offsetX,offsetY);c.scale(scale,scale);
  const floorY=mesh.zc*cp;
  c.fillStyle='rgba(2,8,15,.40)';c.beginPath();c.ellipse(0,floorY,Math.max(10,(xmax-xmin)*.38),Math.max(2,sp*7),0,0,TAU);c.fill();
  const highlight=options.highlight || null;
  renderMesh(c,mesh,look.pal,view,{pitch,dpr,highlight});
  const grade=stagePreview?.grade;
  if (grade) {
    const seat=moduleInstallAnchor(mesh,grade.target);
    if (seat) {
      const [x,y]=project(seat), [cx,cy]=project(mesh.pa.core || [0,0,mesh.zc]);
      drawModuleInstall(c,{x,y},{x:cx,y:cy},grade.rarity,grade.progress,grade.quiet,dpr);
    }
  }
  if (pulse>.45 && look.parts.head.branch==='C') {
    for(const id of ['eyeL','eyeR']) {
      const a=mesh.anchors[id]; if(!a) continue;
      const end=a.p.map((v,i)=>v+18*a.d[i]);
      const p=project(a.p),q=project(end);
      c.strokeStyle=rgba('#ff465b',pulse); c.lineWidth=1.4/scale;
      c.beginPath();c.moveTo(...p);c.lineTo(...q);c.stroke();
    }
  }
  c.setTransform(1,0,0,1,0,0);
}
function workshopBlueprintCode(state) {
  const bytes = new TextEncoder().encode(JSON.stringify(state));
  return btoa(Array.from(bytes, byte => String.fromCharCode(byte)).join(''))
    .replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}
function workshopRunBlueprintHash(state, sector, variant = null) {
  const params = new URLSearchParams({ build: workshopBlueprintCode(state), source: variant ? 'variant' : 'run' });
  if (SECTORS.some(item => item.id === sector)) params.set('sector', sector);
  if (variant) { params.set('group', variant.group); params.set('variant', variant.id); }
  return '#' + params.toString();
}
function workshopBlueprintHref(state, sector) {
  return 'workshop.html' + workshopRunBlueprintHash(state, sector);
}

function workshopEvolutionTrial(evolution) {
  if (!Object.hasOwn(EVOS, evolution)) return null;
  const definition = EVOS[evolution], id = definition.from;
  const slot = SLOT_PREF[id][0], part = WEAPONS[id].part;
  const sceneId = { missiles:'air', rail:'target', cannon:'target', beltgun:'target', deflector:'crossfire' }[id] || 'swarm';
  const scene = WORKSHOP_BENCHMARKS.find(item => item.id === sceneId);
  const state = {
    base: 'iskra', parts: { [part]: { rank: EVO_RANK, branch: 'A' } },
    slots: { [slot]: { id, stage: 4, level: WEAPON_MAX_LEVEL, evolution } },
  };
  return { title: definition.name, tip: definition.desc, focus: 'slot:' + slot, preset: { state }, scene };
}

const WORKSHOP_PART_EXERCISES = {
  head: { A: 'target', B: null, C: 'target', E: 'swarm', F: null },
  core: { A: 'crossfire', B: 'crossfire', C: 'target', E: 'crossfire' },
  arms: { A: 'target', B: 'target', C: 'swarm', E: null, F: null },
  legs: { F: null },
  back: { G: null, H: null, I: null, J: null },
};
const WORKSHOP_EXERCISES_WITHOUT_WEAPON = {
  head: ['C', 'E', 'F'], core: ['A', 'B', 'E'], arms: ['C', 'E', 'F'], legs: ['F'],
  back: ['A', 'B', 'F', 'G', 'H', 'I', 'J'],
};
const WORKSHOP_WEAPON_EXERCISES = {
  missiles: 'air', rail: 'target', cannon: 'target', beltgun: 'target',
  deflector: 'crossfire', grenadeLauncher: null,
};

function workshopModuleExercise(state, target) {
  const build = {base: state.base, parts: {}, slots: {}};
  let name, sceneId = 'swarm';
  if (target.startsWith('slot:')) {
    const slot = target.slice(5), weapon = state.slots[slot];
    if (!weapon) return null;
    build.slots[slot] = weapon;
    name = weapon.stage === 4 ? EVOS[weaponEvolutionId(weapon.id, weapon.evolution)].name : WEAPONS[weapon.id].name;
    if (Object.hasOwn(WORKSHOP_WEAPON_EXERCISES, weapon.id)) sceneId = WORKSHOP_WEAPON_EXERCISES[weapon.id];
  } else {
    const part = state.parts[target];
    if (!part?.rank) return null;
    build.parts[target] = part;
    const partName = WORKSHOP_PARTS[target][part.branch]?.name || partRankDef(target, part.rank, part.branch).name;
    name = `${partName} · МК-${ROMAN[part.rank]}`;
    const scenes = WORKSHOP_PART_EXERCISES[target];
    if (Object.hasOwn(scenes, part.branch)) sceneId = scenes[part.branch];
    if (!WORKSHOP_EXERCISES_WITHOUT_WEAPON[target].includes(part.branch)) build.slots.armR = {id:'blaster',stage:1};
  }
  const scene = WORKSHOP_BENCHMARKS.find(item => item.id === sceneId);
  return { build: workshopNormalize(build), name, scene, target };
}

function workshopVariantBlueprintHref(groupId, variantId, source) {
  const group = MODULE_VARIANTS[groupId], variant = moduleVariant(groupId, variantId);
  if (!variant) return '';
  const build = workshopNormalize(source || workshopDefault());
  if (group.kind === 'part') {
    const rank = Math.max(build.parts[group.part].rank, group.minRank);
    build.parts[group.part] = partVariantRecord(group.part, rank, group.branch, variant.id, build.parts[group.part].finish);
  } else {
    const preferences = SLOT_PREF[group.weapon];
    const equipped = SLOTS.find(key => build.slots[key]?.id === group.weapon);
    const slot = equipped || preferences.find(key => !build.slots[key]) || preferences[0];
    const fitted = equipped ? build.slots[equipped] : null;
    const stage = Math.max(fitted?.stage || 1, workshopWeaponVariantStage(group.weapon));
    build.slots[slot] = { ...fitted, id: group.weapon, stage, variant: variant.id };
  }
  return 'workshop.html' + workshopRunBlueprintHash(workshopNormalize(build), variant.unlock?.sector, { group: groupId, id: variant.id });
}

function workshopTrialContext() {
  return document.querySelector('meta[name="iskra-trial"]')!==null || new URLSearchParams(location.search).get('workshop-trial')==='1';
}
function workshopTestInGame(state, sector, benchmark, moduleTrial) {
  if(document.getElementById('workshop-battle')) return;
  const blueprint=state ? workshopNormalize(state) : null;
  const scene=benchmark && WORKSHOP_BENCHMARKS.find(item=>item.id===benchmark.id);
  if (benchmark && (!scene || !blueprint)) return;
  const dialog=document.createElement('dialog');
  dialog.id='workshop-battle';
  const title = moduleTrial?.name || scene?.name;
  dialog.setAttribute('aria-label',title || (blueprint?'Испытание сборки':'Ангар'));
  dialog.style.cssText='inset:0;margin:0;padding:0;border:0;width:100%;height:100%;max-width:none;max-height:none;background:#091322;color:white';
  const exit=document.createElement('button');
  exit.type='button';exit.textContent=moduleTrial ? '← К модулю'
    : scene && !benchmark.fromBlueprint ? '← Вернуться к сравнению' : '← Вернуться к сборке';
  exit.style.cssText='display:block;width:100%;height:42px;text-align:left;padding:0 18px;background:#102131;color:#c6ecf5;border:0;border-bottom:1px solid #3c6170;font:600 14px system-ui;cursor:pointer';
  let controls=exit;
  if (title) {
    controls=document.createElement('header');
    controls.style.cssText='display:flex;align-items:center;justify-content:space-between;height:42px;background:#102131;border-bottom:1px solid #3c6170;box-sizing:border-box';
    exit.style.cssText+=';width:auto;flex:none;border:0;padding:0 10px';
    const name=document.createElement('strong');
    name.textContent=title;
    name.style.cssText='min-width:0;padding-right:10px;font:600 13px system-ui;text-align:right;white-space:nowrap;overflow:hidden;text-overflow:ellipsis';
    controls.append(exit,name);
  }
  const frame=document.createElement('iframe');
  frame.title=title || 'Испытательный бой';frame.style.cssText='display:block;width:100%;height:calc(100% - 42px);border:0';
  let result;
  const ready=e=>{
    if(e.source!==frame.contentWindow || !dialog.open) return;
    if(scene && e.data?.type==='iskra:benchmark-finished') {
      if (e.data.result?.scenario !== scene.id) return;
      result=e.data.result;
      dialog.close();
      return;
    }
    if(e.data==='iskra:return-workshop') { dialog.close(); return; }
    if(e.data==='iskra:return-map') {
      dialog.close();
      window.dispatchEvent(new Event('iskra:open-map'));
      return;
    }
    if (!blueprint && e.data?.type === 'iskra:open-run-blueprint' && typeof e.data.hash === 'string') {
      dialog.close();
      window.dispatchEvent(new CustomEvent('iskra:open-run-blueprint',{detail:e.data.hash}));
      return;
    }
    if(e.data!=='iskra:trial-ready' || !blueprint) return;
    frame.contentWindow.postMessage({type:'iskra:trial-start',blueprint,sector,benchmark:scene?.id,module:moduleTrial?.target},'*');
    frame.focus();
  };
  const close=()=>{
    window.removeEventListener('message',ready);
    dialog.remove();
    if (result) benchmark.onResult?.(result);
  };
  exit.addEventListener('click',()=>dialog.close());dialog.addEventListener('close',close,{once:true});
  window.addEventListener('message',ready);
  dialog.append(controls,frame);document.body.append(dialog);dialog.showModal();
  const packed=document.getElementById('workshop-game-source');
  if(packed) {
    const markup=JSON.parse(packed.textContent);
    const mode=blueprint ? 'iskra-trial' : 'iskra-embedded-hangar';
    frame.srcdoc=markup.replace('<head>', '<head><meta name="'+mode+'">');
  } else frame.src=blueprint ? 'index.html?workshop-trial=1' : 'index.html';
  return dialog;
}

window.WorkshopCatalog = {bases:ROBOTS.map(({id,name,role})=>({id,name,role})),sectors:SECTORS.map(({id,name})=>({id,name})),parts:WORKSHOP_PARTS,
  weapons:Object.fromEntries(WEAPON_ORDER.map(id=>[id,WORKSHOP_WEAPON_CATALOG[id]])),forms:WORKSHOP_FORM_CATALOG,allowed:WORKSHOP_ALLOWED,
  activeBranches(part) {
    const active = Object.keys(activePartBranches(part));
    if (part === 'legs') active.push('G');
    return Object.fromEntries(active.map(branch=>[branch,WORKSHOP_PARTS[part][branch]]));
  },
  activeForms:activeFormFamilies,
  eligibleFamilies:workshopEligibleFamilies,
  familyParts(id) {
    return this.familyRequirements(id).map(({part,branch})=>WORKSHOP_PARTS[part][branch].name);
  },
  familyRequirements:workshopFamilyRequirements,
  partEffect(id,rank,branch) {
    return partRankDef(id,rank,branch)?.d || '';
  },
  weaponEvolution(id, selection) {
    const evolution=weaponEvolutionId(id,selection);
    return {id:evolution, ...EVOS[evolution], parts:weaponEvolutionParts(id,true),level:WEAPON_MAX_LEVEL,rank:EVO_RANK};
  },
  weaponVariantStage:workshopWeaponVariantStage,
  baseStages:WORKSHOP_BASE_STAGES,
  baseStagesFor(base,id) {
    const table=id==='arms'||id==='legs' ? (typeof WORKSHOP_LIMB_BASE==='undefined'?null:WORKSHOP_LIMB_BASE) : (typeof WORKSHOP_UPPER_BASE==='undefined'?null:WORKSHOP_UPPER_BASE);
    return table?.[base]?.[id] || WORKSHOP_BASE_STAGES[id];
  },
  newState:workshopDefault,normalize:workshopNormalize};
window.WorkshopRender = {mesh:(state,options)=>workshopScene(state,options).mesh,draw:workshopDraw,testInGame:workshopTestInGame};
