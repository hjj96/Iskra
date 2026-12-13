'use strict';
/* ===== Анимации трансформации: разборка/сборка модулей, смена формы, овердрайв, эволюция ===== */

class Transformer {
  constructor(reduceMotion = () => false, canStart = () => true) {
    this.cur = null;
    this.queue = [];
    this.collecting = null;
    this.reduceMotion = reduceMotion;
    this.canStart = canStart;
  }
  push(seq) {
    if (this.collecting) { this.collecting.push(seq); return; }
    this.queue.push(seq);
    this.startNext();
  }
  startNext() {
    if (!this.cur && this.queue.length && this.canStart()) this.begin(this.queue.shift());
  }
  begin(seq) {
    this.cur = seq;
    seq.t = 0;
    seq.montage?.step(seq.label, seq.montage.index + 1, seq.montage.count);
    seq.init?.();
  }
  montage(collect, step, end) {
    const sequences = [];
    this.collecting = sequences;
    try { collect(); } finally { this.collecting = null; }
    for (const [index, sequence] of sequences.entries()) {
      if (sequences.length > 1) sequence.montage = { index, count: sequences.length, step, end };
      this.push(sequence);
    }
  }
  update(dt) {
    this.startNext();
    const s = this.cur;
    if (!s) return;
    const rate = s.montage && s.dur > 1 ? 1.18 : 1;
    const reducedRate = this.reduceMotion() && s.blocking ? s.dur / 0.72 : 1;
    const animationDelta = Math.min(s.dur - s.t, dt * Math.max(rate, reducedRate));
    s.t += animationDelta;
    s.update?.(animationDelta);
    if (s.t >= s.dur) {
      s.finish?.();
      s.onPlayed?.();
      const montage = s.montage;
      if (montage && montage.index === montage.count - 1) montage.end();
      this.cur = null;
      this.startNext();
    }
  }
  clear() {
    this.cur?.montage?.end();
    this.cur = null;
    this.queue.length = 0;
  }
  settleInstalls() {
    const pending = [this.cur, ...this.queue];
    this.clear();
    // At withdrawal, accepted rewards still belong to the result. Skip the
    // preview, its UI, and completion tracking, while committing each install.
    for (const sequence of pending) if (sequence?.acceptedInstall) sequence.finish(true);
  }
  get busy() { return !!this.cur || this.queue.length > 0; }
  get blocking() { return !!(this.cur || this.queue[0])?.blocking; }
  montageFocus() {
    const { montage, t, dur } = this.cur;
    const progress = t / dur;
    const enter = montage.index === 0 ? ease.outCubic(seg(progress, 0, 0.23)) : 1;
    const leave = montage.index === montage.count - 1 ? 1 - ease.inOutCubic(seg(progress, 0.74, 1)) : 1;
    return enter * leave;
  }
  zoom() {
    if (this.reduceMotion()) return 1;
    return this.cur?.montage ? 1 + 0.58 * this.montageFocus() : this.cur?.zoom?.() ?? 1;
  }
  dim() {
    if (this.reduceMotion()) return 0;
    return this.cur?.montage ? 0.44 * this.montageFocus() : this.cur?.dim?.() ?? 0;
  }
  lift() { return this.cur?.lift && !this.reduceMotion() ? this.cur.lift() : 0; }
}

function robotSnapshot(L, t, vo) {
  const options = {...vo, static: true}, view = viewOf(options);
  const mesh = options.mesh || buildRobot(L, robotPose(L,t,options));
  if (!options.mesh && options.anim) options.anim(mesh);
  const bounds = robotFrameExtents(mesh, meshPitch(view,options));
  const ext = Math.max(54, bounds.halfWidth+3, bounds.halfHeight+3) * robotK(L, view);
  const px = Math.ceil(ext * 2 * 2);
  const cv = makeCanvas(px, px), c = cv.getContext('2d');
  c.translate(px / 2, px / 2); c.scale(2, 2);
  drawRobot(c, L, t, {...options,mesh});
  return { cv, ext, res: 2, oy: 0 };
}
// параметры отрисовки субъекта трансформации (проекция, прицел, модули)
function svo(subj, extra) {
  const o = { static: true, view: subj.view || 'front', aim: subj.aim !== undefined ? subj.aim : Math.PI / 2, hd: subj.hd !== undefined ? subj.hd : Math.PI / 2, mounts: subj.weapons || null };
  if (extra) for (const k in extra) o[k] = extra[k];
  return o;
}
function drawSnap(c, snap, img, alpha, comp) {
  c.save();
  if (comp) c.globalCompositeOperation = comp;
  c.globalAlpha *= alpha;
  c.drawImage(img || snap.cv, -snap.ext, -snap.ext - snap.oy, snap.ext * 2, snap.ext * 2);
  c.restore();
}

// разворот субъекта к ракурсу показа и обратно: q — доля поворота (0…1)
function turnTo(subj, target, q) {
  const a0 = subj.aim !== undefined ? subj.aim : Math.PI / 2, h0 = subj.hd !== undefined ? subj.hd : a0;
  return { aim: a0 + angDiff(a0, target) * q, hd: h0 + angDiff(h0, target) * q };
}
function callout(c, ax, ay, text, q, col) {
  if (q <= 0) return;
  const T = c.getTransform(), s = (VIEW.dpr || 1) / Math.max(0.05, Math.hypot(T.a, T.b)) * 1.6;
  const bx = ax + 34 * s, by = ay - 34 * s, ex = bx + 74 * s;
  c.save();
  c.globalAlpha *= clamp(q, 0, 1);
  c.strokeStyle = col || '#7fd8ff'; c.lineWidth = 0.7 * s;
  c.beginPath(); c.moveTo(ax, ay); c.lineTo(bx, by); c.lineTo(lerp(bx, ex, ease.outCubic(q)), by); c.stroke();
  c.beginPath(); c.arc(ax, ay, 1.6 * s, 0, TAU); c.fillStyle = col || '#7fd8ff'; c.fill();
  c.font = '700 ' + (6.5 * s).toFixed(2) + 'px "JetBrains Mono", monospace'; c.fillStyle = '#eaf6ff'; c.textBaseline = 'bottom';
  c.fillText(text.slice(0, Math.ceil(text.length * clamp(q * 1.4, 0, 1))), bx + 2 * s, by - 1.5 * s);
  c.restore();
}

// экранная точка модели относительно центра робота (единицы мира)
function projPt(L, view, pitch, p) {
  const k = robotK(L, view), sp = Math.sin(pitch), cp = Math.cos(pitch);
  return { x: p[0] * k, y: (-p[1] * sp - (p[2] - ZC) * cp) * k };
}

const RARITY_INSTALLS = {
  rare: { duration: 0.82, radius: 11, jaws: [[0, 0.24, 0.62]] },
  epic: { duration: 0.98, radius: 12.5, jaws: [[0, 0.20, 0.55], [Math.PI, 0.35, 0.70]] },
  legendary: { duration: 1.16, radius: 14.5, jaws: [[-2.08, 0.17, 0.56], [2.08, 0.26, 0.64], [0, 0.49, 0.78]] },
};

function moduleInstallAnchor(mesh, target) {
  if (target.startsWith('slot:')) return mesh.pa['socket_' + target.slice(5)];
  if (target === 'head') return mesh.pa.hackerShoe || mesh.pa.head;
  if (target === 'back') return mesh.pa.cryoFieldCase || mesh.pa.slowFieldCase || mesh.pa.back;
  if (target === 'legs') return mesh.pa.gimbal || mesh.pa.interruptHingeR || mesh.pa.legs;
  return mesh.pa[target];
}

// The finish is painted on the real faces that carry the fitted inlays.
function fitModuleInlays(mesh, target, progress, rarity) {
  if (progress >= 0.94) return;
  const slot = target.startsWith('slot:') ? target.slice(5) : null;
  for (const face of mesh.F) {
    if (!face.dec) continue;
    const host = mesh.prims[face.pi]?.hostSlot;
    if (slot ? face.slot !== slot && host !== slot : face.g !== target || face.slot || host) continue;
    let panel = 0;
    for (const inlay of face.dec) {
      if (inlay.k !== 'inlay') continue;
      const start = rarity === 'legendary' ? 0.72 : rarity === 'epic' ? 0.52 + panel * 0.14 : 0.49;
      const travel = ease.outCubic(seg(progress, start, start + 0.22));
      const edge = inlay.pts[panel++ ? inlay.pts.length - 1 : 0];
      inlay.pts = inlay.pts.map(point => blendPoint(edge, point, travel));
      inlay.reveal = (inlay.reveal ?? 1) * Math.min(1, travel * 2.7);
    }
  }
}

// One shoe, opposed jaws, or a three-point lock. Leave the housing visible
// through the centre in every phase and keep the stroke size legible in play.
function drawModuleInstall(c, point, reference, rarity, progress, quiet, dpr) {
  const profile = RARITY_INSTALLS[rarity];
  if (!profile || !point) return;
  const visible = quiet ? 0.88 : seg(progress, 0.07, 0.23) * (1 - seg(progress, 0.85, 1));
  if (visible <= 0) return;
  const T = c.getTransform(), px = dpr / Math.max(0.05, Math.hypot(T.a, T.b));
  const dx = point.x - reference.x, dy = point.y - reference.y;
  const heading = Math.hypot(dx, dy) > 2 ? Math.atan2(dy, dx) : -Math.PI / 2;
  const color = MODULE_RARITIES[rarity].color;
  c.save();
  c.translate(point.x, point.y); c.scale(px, px); c.rotate(heading);
  c.lineJoin = 'round'; c.lineCap = 'round';
  for (const [angle, start, lock] of profile.jaws) {
    const entrance = quiet ? 1 : seg(progress, Math.max(0, start - 0.12), start + 0.09);
    if (entrance <= 0) continue;
    const slide = quiet ? 1 : ease.inOutCubic(seg(progress, start, lock));
    const contact = quiet ? 0 : seg(progress, lock - 0.06, lock) * (1 - seg(progress, lock, lock + 0.095));
    c.save();
    c.rotate(angle); c.translate(profile.radius + (1 - slide) * 11, 0);
    c.globalAlpha *= visible * entrance;
    const half = rarity === 'legendary' && angle === 0 ? 8.0 : 6.1;
    const guide = 4.1 + (1 - slide) * 3;
    c.beginPath(); c.moveTo(-2.2, -2.3); c.lineTo(-guide, -2.3);
    c.moveTo(-2.2, 2.3); c.lineTo(-guide, 2.3);
    c.lineWidth = 0.95; c.strokeStyle = rgba(color, 0.64); c.stroke();
    c.beginPath(); c.moveTo(-2.2, -half + 2.5); c.lineTo(1, -half);
    c.lineTo(4.5, -half + 2.4); c.lineTo(4.5, half - 2.4);
    c.lineTo(1, half); c.lineTo(-2.2, half - 2.5); c.closePath();
    c.fillStyle = '#132235'; c.fill();
    c.lineWidth = 1.25; c.strokeStyle = color; c.stroke();
    c.beginPath(); c.moveTo(0.9, -half + 2.4); c.lineTo(0.9, half - 2.4);
    c.lineWidth = 0.95 + 0.45 * contact;
    c.strokeStyle = mixHex(color, '#ffffff', 0.37 + 0.50 * contact); c.stroke();
    if (contact > 0) {
      c.beginPath(); c.moveTo(-4.3, 0); c.lineTo(-6.7, 0);
      c.lineWidth = 1.15; c.strokeStyle = rgba(color, contact); c.stroke();
    }
    c.restore();
  }
  c.restore();
}

function seqModuleVariant(subj, target, opts) {
  const part = typeof target === 'string' ? target : null;
  const slot = part ? null : target.slot;
  const key = part || 'slot:' + slot;
  const rarity = opts.rarity, profile = RARITY_INSTALLS[rarity];
  const next = part ? subj.parts[part] : target;
  const branch = part ? next.branch : null;
  const variant = next.variant;
  const previousVariant = opts.previousVariant;
  const showTurn = slot ? SLOT_YAW[slot] : SHOW_YAW[part];
  return {
    t: 0, dur: profile.duration, blocking: true, subj, kind: 'moduleVariant', rarity,
    init() { AUDIO.sfx('tfStart'); opts.onStart?.(this); },
    update(dt) {
      for (const [, , lock] of profile.jaws) {
        const time = this.dur * lock;
        if (this.t - dt < time && this.t >= time) AUDIO.sfx('clank');
      }
    },
    finish(settled) {
      if (this.committed) return;
      this.committed = true;
      if (part && subj.look.parts[part].branch === branch) {
        const shown = subj.look.parts[part];
        subj.look.parts[part] = partVariantRecord(part, shown.rank, shown.branch, variant, shown.finish);
      }
      invalidateRobotGeometry(subj);
      opts.onCommit?.(this, settled);
    },
    focus() {
      const q = this.t / this.dur;
      return ease.inOutCubic(seg(q, 0, 0.26)) * (1 - ease.inOutCubic(seg(q, 0.84, 1)));
    },
    zoom() { return 1 + 0.41 * this.focus(); },
    dim() { return 0.20 * this.focus(); },
    drawSubject(c, T) {
      const options = svo(subj, turnTo(subj, showTurn, this.focus()));
      this.drawInstall(c, T, options, false);
    },
    drawReduced(c, T, options) { this.drawInstall(c, T, options, true); },
    drawInstall(c, T, options, quiet) {
      const progress = this.t / this.dur;
      const fitted = quiet || progress >= 0.42;
      const inlay = fitted ? variant : previousVariant;
      let look = subj.look;
      let vo = options;
      if (part && look.parts[part].branch === branch && look.parts[part].variant !== inlay) {
        look = cloneLook(look);
        const shown = look.parts[part];
        look.parts[part] = partVariantRecord(part, shown.rank, shown.branch, inlay, shown.finish);
      } else if (slot) {
        vo = { ...options, mounts: options.mounts.map(w => w === target ? { ...w, variant: inlay } : w) };
      }
      const mesh = buildRobot(look, robotPose(look, T, vo));
      if (fitted && !quiet) fitModuleInlays(mesh, key, progress, rarity);
      drawRobot(c, look, T, { ...vo, mesh });
      const view = viewOf(vo), pitch = meshPitch(view, vo);
      const seat = moduleInstallAnchor(mesh, key);
      const center = mesh.pa.core || [0, 0, ZC];
      if (seat) drawModuleInstall(c, projPt(look, view, pitch, seat), projPt(look, view, pitch, center), rarity, progress, quiet, VIEW.dpr);
    },
  };
}

/* ===== Механика деталей: сборка, разборка, взрыв-схема ===== */
function primCounts(m, sel) { const n = {}; for (const pr of m.prims) if (sel(pr)) n[pr.key] = (n[pr.key] || 0) + 1; return n; }
// вертикальная ось корпуса (между грудью и спиной) — от неё разлетаются детали
function bodyAxis(m) { const a = m.pa.core, b = m.pa.back; return a && b ? [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2] : [0, 0]; }
// откуда деталь прилетает и куда улетает: руки — от плечевого шарнира, голова — вверх, шасси — вниз, генератор — назад
function primOrigin(m, pr) {
  const A = bodyAxis(m);
  if (pr.g === 'arms') return m.pa[pr.side > 0 ? 'jR' : 'jL'] || [A[0], A[1], 28];
  if (pr.slot) return [A[0], A[1], pr.c[2] - 2];
  if (pr.g === 'head') return [A[0], A[1], 29];
  if (pr.g === 'legs') return [A[0], A[1], 19];
  if (pr.g === 'back') return m.pa.core || [A[0], A[1], pr.c[2]];
  return [A[0], A[1], pr.c[2]];
}
function primDir(m, pr, h1, h2) {
  const og = primOrigin(m, pr);
  let dx = pr.c[0] - og[0], dy = pr.c[1] - og[1], dz = pr.c[2] - og[2];
  if (Math.hypot(dx, dy, dz) < 1.2) { dx = h1 - 0.5; dy = h2 - 0.5; dz = 0.5; }
  const l = Math.hypot(dx, dy, dz);
  return [dx / l, dy / l, dz / l];
}
// сборка: детали по очереди прилетают, кувыркаясь, проскакивают место и защёлкиваются (outBack)
function primDelay(i,count,span) { return count>1 ? i*span/(count-1) : 0; }
function asmPrim(m, pr, N, t, o, index=pr.k) {
  const p = (t - primDelay(index,N,o.span)) / o.fly;
  if (p <= 0) return PRIM_HIDE;
  if (p >= 1) return null;
  const sd = o.seed || 1, h1 = hsh(index + 1, sd), h2 = hsh(index + 7, sd + 3), h3 = hsh(index + 13, sd + 5);
  const u = primDir(m, pr, h1, h2), D = o.dist * (0.7 + h3 * 0.6), r = 1 - ease.outBack(p);
  const spin = o.compact ? 0 : (1 - ease.outCubic(p)) * (2.2 + h1 * 2.6) * (h2 < 0.5 ? -1 : 1);
  const scale = o.compact ? 1 : 0.7 + 0.3 * ease.outCubic(p);
  return { m: animMat(pr.c, u[0] * D * r, u[1] * D * r, (u[2] * D + (o.compact ? 0 : 6)) * r, h2 - 0.5, h3 - 0.5, h1 + 0.2, spin, scale), al: Math.min(1, p * 2.5), nodec: true };
}
// разборка: внешние детали отлетают первыми, кувыркаются, падают и гаснут
function disPrim(m, pr, N, t, o, index=pr.k) {
  const p = (t - primDelay(N-1-index,N,o.span)) / o.fly;
  if (p <= 0) return null;
  if (p >= 1) return PRIM_HIDE;
  const sd = (o.seed || 1) + 11, h1 = hsh(index + 1, sd), h2 = hsh(index + 7, sd + 3), h3 = hsh(index + 13, sd + 5);
  const u = primDir(m, pr, h1, h2), D = o.dist * (0.8 + h3 * 0.8), e = ease.outCubic(p);
  const spin = o.compact ? 0 : p * (3 + h1 * 4) * (h2 < 0.5 ? -1 : 1);
  const fall = o.compact ? 0 : 9 * e - 30 * p * p;
  return { m: animMat(pr.c, u[0] * D * e, u[1] * D * e, u[2] * D * e + fall, h2 - 0.5, h1 - 0.5, h3 + 0.1, spin, o.compact ? 1 : 1 - 0.3 * p), al: 1 - ease.inQuad(p), nodec: true };
}
function asmAnim(sel, t, o) {
  return m => { const cnt = primCounts(m, sel); m.animate(pr => (sel(pr) ? asmPrim(m, pr, cnt[pr.key], t, o) : null), d => (sel(d) && t < o.span + o.fly ? PRIM_HIDE : null)); };
}
function disAnim(sel, t, o) {
  return m => { const cnt = primCounts(m, sel); m.animate(pr => (sel(pr) ? disPrim(m, pr, cnt[pr.key], t, o) : null), d => (sel(d) && t > 0 ? PRIM_HIDE : null)); };
}
// расписание защёлкиваний (для искр и щелчков): момент первого касания места — p≈0,4 у outBack
function lockPlan(m, sel, t0, o) {
  const cnt = primCounts(m, sel), out = [];
  for (const pr of m.prims) if (sel(pr)) { const N = cnt[pr.key]; out.push({ t: t0 + primDelay(pr.k,N,o.span) + o.fly * 0.4, p: pr.c }); }
  return out.sort((a, b) => a.t - b.t);
}
function fireLocks(S, subj, L, view, pitch, t0, t1, col) {
  if (!S.locks) return;
  let n = 0;
  for (const lk of S.locks) {
    if (lk.t <= t0 || lk.t > t1) continue;
    const q = projPt(L, view, pitch, lk.p);
    FX.sparks(subj.x + q.x, subj.y + q.y, 3, col || '#bff6ff', 140, undefined, 0, 0.25);
    if (n++ < 1 && !S.silent) AUDIO.sfx('clank');
  }
}

// Rear views expose both sides of each assembly. The independent weapon carrier
// shares the 'back' group and stays on the chassis as the starter pack retracts.
const BACK_STAGE_VIEWS={A:[3.10,.44],B:[2.97,.32],C:[3.05,.74],F:[3.07,.50],G:[3.04,.49],H:[3.01,.49],I:[3.05,.53],J:[3.02,.58]};
const freeBackStage = part => part.rank >= 3 && Object.hasOwn(BACK_STAGE_VIEWS,part.branch);
const utilityPackPrim = pr => pr.g === 'back' && !pr.slot && !pr.hostSlot && !pr.backPiece;
const blendPoint = (a,b,q) => [lerp(a[0],b[0],q),lerp(a[1],b[1],q),lerp(a[2],b[2],q)];
function blendDirection(a,b,q) {
  const v=blendPoint(a,b,q), len=Math.hypot(...v)||1;
  return v.map(x=>x/len);
}
// Equal named parts are built by the same recipe on adjacent ranks. Keep their
// vertex order, working edges and attached markings while their dimensions change.
function blendStageSolid(mesh,pr,old,prev,q) {
  if (pr.v1-pr.v0!==prev.v1-prev.v0 || pr.f1-pr.f0!==prev.f1-prev.f0) return;
  for(let i=0;i<pr.v1-pr.v0;i++)
    mesh.V[pr.v0+i]=blendPoint(old.V[prev.v0+i],mesh.V[pr.v0+i],q);
  pr.c=blendPoint(prev.c,pr.c,q);
  for(let i=0;i<pr.f1-pr.f0;i++) {
    const f=mesh.F[pr.f0+i], from=old.F[prev.f0+i];
    f.n=blendDirection(from.n,f.n,q);
    f.area=lerp(from.area,f.area,q);
    if(f.dec && from.dec) for(let j=0;j<Math.min(f.dec.length,from.dec.length);j++) {
      const dec=f.dec[j], src=from.dec[j];
      if(dec.k===src.k) for(const key of ['a','b','p']) {
        if(dec[key] && src[key]) dec[key]=blendPoint(src[key],dec[key],q);
      }
    }
  }
}
function backPieceCenter(mesh,id,fallback) {
  const mark=id==='haloOuter' ? 'haloCenter' :
    id.replace(/^cell(Bank|Port)/,'cell$1Center').replace(/^repulsor(?:Mount)?/,'repulsorCenter');
  return mesh.pa[mark] || mesh.anchors[id]?.p || fallback;
}
function newBackPieceMotion(mesh,pr,axes,q,entering,lift) {
  const id=pr.backPiece, side=id.includes('L')?-1:1;
  const port=id.startsWith('cellPort'), bank=id.startsWith('cellBank');
  const rim=id==='haloOuter', mount=id.startsWith('repulsorMount');
  const seat=seg(q,entering?.24:.08,bank?.69:.94);
  const gap=1-seat*seat*(3-2*seat);
  const center=backPieceCenter(mesh,id,pr.c);
  if (id.startsWith('radiator')) {
    const mount = id === 'radiatorMount';
    const progress = ease.inOutCubic(seg(q, mount ? 0.24 : 0.42, mount ? 0.65 : 0.94));
    return { m: m3t(...m3ap(axes, [0, -6 * (1 - progress), 0])), al: Math.min(1, progress * 4) };
  }
  if (id.startsWith('slowField')) {
    const mount = id === 'slowFieldMount', leaf = id.startsWith('slowFieldLeaf');
    const progress = ease.inOutCubic(seg(q, mount ? 0.24 : leaf ? 0.53 : 0.40, mount ? 0.60 : 0.94));
    const remaining = 1 - progress;
    const slide = leaf ? (id.endsWith('L') ? -2.8 : 2.8) * remaining : 0;
    return { m: m3t(...m3ap(axes, [slide, -6 * remaining, 0])), al: Math.min(1, progress * 4) };
  }
  if (id.startsWith('decoy')) {
    const mount = id === 'decoyMount', moving = id === 'decoyDrum' || id.startsWith('decoyLeaf');
    const progress = ease.inOutCubic(seg(q, mount ? 0.24 : moving ? 0.53 : 0.40, mount ? 0.60 : 0.94));
    return { m: m3t(...m3ap(axes, [0, -(id === 'decoyDrum' ? 8 : 5) * (1 - progress), 0])), al: Math.min(1, progress * 4) };
  }
  if (id.startsWith('mineLayer')) {
    const mount = id === 'mineLayerMount', hatch = id.startsWith('mineLayerHatch');
    const progress = ease.inOutCubic(seg(q, mount ? .24 : hatch ? .54 : .39, mount ? .61 : .94));
    return { m: m3t(...m3ap(axes, [0, -5.5 * (1 - progress), -1.3 * (1 - progress)])),
      al: Math.min(1, progress * 4) };
  }
  if (id.startsWith('cryoField')) {
    const mount = id === 'cryoFieldMount', leaf = id.startsWith('cryoFieldSkirt');
    const progress = ease.inOutCubic(seg(q, mount ? .23 : leaf ? .54 : .39, mount ? .60 : .94));
    const offset = (1 - progress) * (leaf ? (id.endsWith('L') ? -2.9 : 2.9) : 0);
    return { m: m3t(...m3ap(axes, [offset, -5.2 * (1 - progress), -1.5 * (1 - progress)])),
      al: Math.min(1, progress * 4) };
  }
  if(bank || port) {
    const bankGap=entering ? 1-ease.inOutCubic(seg(q,.24,.69)) : 0;
    const d=m3ap(axes,[side*2.7*bankGap,-3.3*bankGap,1.1*bankGap]);
    if(port) {
      const key=id.slice('cellPort'.length), direction=mesh.anchors['cell'+key]?.d;
      const load=1-ease.inOutCubic(seg(q,entering?.42:.12,.89));
      if(direction) for(let i=0;i<3;i++) d[i]+=direction[i]*3.8*load;
    }
    return {m:m3t(...d),al:Math.min(1,seg(q,entering && port?.40:entering?.24:.08,.92)*5)};
  }
  const d=m3ap(axes,[rim?0:side*(mount?2:3.6)*gap,-(mount?2.3:3.1)*gap,((rim?2.7:-1.9)-lift)*gap]);
  const axis=m3ap(axes,[0,1,0]);
  return {m:animMat(center,...d,...axis,rim?0:side*.24*gap,1-(rim?.57:.10)*gap),al:Math.min(1,seat*4.5)};
}
// The same assembly and firing geometry drives the level-up and the workbench.
function backStageMesh(oldLook,look,pose,q) {
  if(q>=1) return buildRobot(look,pose);
  const old=buildRobot(oldLook,pose);
  if(q<=0) return old;
  const entering=oldLook.parts.back.rank<3;
  const axes=m3yaw(pose.yawU);
  if(entering && q<.24) {
    const k=ease.inOutCubic(q/.24), d=m3ap(axes,[0,-2.7*k,k]);
    const mat=animMat(old.pa.back,...d,0,0,1,0,1-.32*k);
    old.animate(pr=>utilityPackPrim(pr)?{m:mat,al:1-k}:null);
    return old;
  }
  const mesh=buildRobot(look,pose);
  const travel=seg(q,entering?.24:.08,.94), progress=travel*travel*(3-2*travel);
  const rising=entering && look.parts.back.branch==='C';
  const byPart=new Map(), cursor=new Map(), arriving=new Map(), extra=new Set();
  const rearLoad=mesh.pa.haloCenter && pose.mounts?.some(w=>w.slot==='back');
  if(entering && rearLoad) {
    // The utility-pack saddle is farther aft than the upgraded one. Keep the
    // full rim at its final clearance from the payload as both stations move.
    const from=old.pa.socket_back, to=mesh.pa.socket_back;
    const offset=from.map((v,i)=>(v-to[i])*(1-progress));
    arriving.set('haloOuter',{m:m3t(...offset),al:ease.inOutCubic(seg(q,.24,.77))});
  }
  const keyOf=pr=>pr.backPiece || [pr.g,pr.side,pr.hostSlot||'',pr.slot||''].join(':');
  // On first flight the chassis lifts and the knees tuck into their flight pose.
  // A rear-mounted weapon can also move to its upper-stage saddle on rank III.
  const changes=pr=>pr.backPiece || rising || (entering && (pr.slot==='back'||pr.hostSlot==='back'));
  for(const pr of old.prims) if(changes(pr) && !utilityPackPrim(pr)) {
    const key=keyOf(pr);
    if(!byPart.has(key)) byPart.set(key,[]);
    byPart.get(key).push(pr);
  }
  for(const pr of mesh.prims) {
    if(!changes(pr)) continue;
    const key=keyOf(pr), index=cursor.get(key)||0, prev=byPart.get(key)?.[index];
    cursor.set(key,index+1);
    if(prev) { blendStageSolid(mesh,pr,old,prev,progress); continue; }
    const id=pr.backPiece;
    if(!id) continue;
    if(byPart.has(id)) extra.add(pr);
    else if(!arriving.has(id)) arriving.set(id,newBackPieceMotion(mesh,pr,axes,q,entering,mesh.lift-old.lift));
  }
  // The established ring draws in briefly before opening to its wider radius.
  // Every sector shares this matrix, including the one across the closing seam.
  if(!entering && mesh.pa.haloCenter && !rearLoad) {
    const squeeze=.09*Math.sin(Math.PI*seg(q,0,.57))**2;
    arriving.set('haloOuter',{m:animMat(mesh.pa.haloCenter,0,0,0,0,0,1,0,1-squeeze)});
  }
  // Interpolate the working points along with the geometry that supports them.
  for(const [key,a] of Object.entries(mesh.anchors)) if(old.anchors[key]) {
    a.p=blendPoint(old.anchors[key].p,a.p,progress);
    a.d=blendDirection(old.anchors[key].d,a.d,progress);
  }
  mesh.animate(pr=>{
    const move=arriving.get(pr.backPiece);
    if(extra.has(pr) && Number.isInteger(pr.haloShoe)) {
      const delay=pr.haloShoe%2*.10;
      const dock=ease.inOutCubic(seg(q,.32+delay,.82+delay));
      const mat=animMat(pr.c,0,0,0,0,0,1,0,.60+.40*dock);
      return {m:move ? m3mul(move.m,mat) : mat,al:dock};
    }
    if(move) pr.c=m3ap(move.m,pr.c);
    if(extra.has(pr)) return {...move,al:progress};
    return move;
  });
  for(const [key,to] of Object.entries(mesh.pa)) {
    const point=old.pa[key]?blendPoint(old.pa[key],to,progress):to;
    const id=key==='haloCenter'?'haloOuter':key.replace('Center','');
    mesh.pa[key]=arriving.has(id)?m3ap(arriving.get(id).m,point):point;
  }
  if(rising) {
    const dz=(old.lift-mesh.lift)*(1-progress);
    for(const d of mesh.O) decApply(d,m3t(0,0,dz));
    mesh.lift=lerp(old.lift,mesh.lift,progress);
  }
  return mesh;
}

// взрыв-схема: все детали расходятся от оси корпуса (дальние — дальше), out собирает линии сборки
function explodeAnim(E, out) {
  return m => {
    if (E <= 0.002) return;
    const A = bodyAxis(m), cz = ZC + (m.lift || 0);
    const off = c => { const dx = c[0] - A[0], dy = c[1] - A[1], dz = (c[2] - cz) * 0.9, l = Math.hypot(dx, dy, dz) || 1, D = E * (4 + l * 0.6); return [dx / l * D, dy / l * D, dz / l * D]; };
    const groups=new Map();
    const halo=m.pa.haloCenter;
    const rearMove=halo && m.prims.some(pr=>pr.slot==='back') && {m:m3t(...off(halo))};
    m.animate(pr => {
      if(rearMove && (pr.slot==='back' || pr.hostSlot==='back')) return rearMove;
      if(pr.backPiece) {
        if(!groups.has(pr.backPiece)) {
          const c=backPieceCenter(m,pr.backPiece,pr.c), mat=m3t(...off(c));
          groups.set(pr.backPiece,{m:mat});
          if(out) out.push([c,m3ap(mat,c),pr.g]);
        }
        return groups.get(pr.backPiece);
      }
      const v = off(pr.c), h = hsh(pr.k + 3, pr.v0 % 89);
      if (out) out.push([pr.c, [pr.c[0] + v[0], pr.c[1] + v[1], pr.c[2] + v[2]], pr.g]);
      return { m: animMat(pr.c, v[0], v[1], v[2], h - 0.5, 0.5 - h, 1, E * 0.3 * (h - 0.5), 1) };
    }, d => {
      if(rearMove && d.slot==='back') return rearMove.m;
      const ref=d.c || d.p || d.a;
      return ref ? m3t(...off(ref)) : null;
    });
  };
}
// линии сборки и номера позиций спецификации поверх взрыв-схемы
function drawExplode(c, L, view, pitch, lines, a) {
  if (!lines || !lines.length || a <= 0.01) return;
  const T = c.getTransform(), px = (VIEW.dpr || 1) / Math.max(0.02, Math.hypot(T.a, T.b));
  c.save(); c.globalCompositeOperation = 'lighter';
  c.strokeStyle = rgba('#46e3ff', 0.42 * a); c.lineWidth = px; c.setLineDash([3 * px, 3 * px]);
  c.beginPath();
  const grp = {};
  for (const [p0, p1, g] of lines) {
    const q0 = projPt(L, view, pitch, p0), q1 = projPt(L, view, pitch, p1);
    if (Math.hypot(q1.x - q0.x, q1.y - q0.y) > 3) { c.moveTo(q0.x, q0.y); c.lineTo(q1.x, q1.y); }
    const G = grp[g] || (grp[g] = { x: 0, y: 0, n: 0 }); G.x += q1.x; G.y += q1.y; G.n++;
  }
  c.stroke(); c.setLineDash([]);
  c.font = '700 ' + (8 * px).toFixed(2) + 'px "JetBrains Mono", monospace'; c.textBaseline = 'middle';
  PART_ORDER.forEach((k, i) => {
    const G = grp[k]; if (!G) return;
    const x = G.x / G.n, y = G.y / G.n, r = 6.5 * px, lx = x + (x >= 0 ? 16 : -16) * px, ly = y - 12 * px;
    c.strokeStyle = rgba('#7fd8ff', 0.8 * a); c.lineWidth = 0.9 * px;
    c.beginPath(); c.moveTo(x, y); c.lineTo(lx, ly); c.stroke();
    c.beginPath(); c.arc(lx, ly, r, 0, TAU); c.stroke();
    c.fillStyle = rgba('#eaf6ff', a); c.textAlign = 'center'; c.fillText(String(i + 1), lx, ly + 0.5 * px);
    c.textAlign = x >= 0 ? 'left' : 'right'; c.fillStyle = rgba('#9fdcff', 0.85 * a);
    c.fillText(PARTS[k].code, lx + (x >= 0 ? 1 : -1) * (r + 3 * px), ly + 0.5 * px);
  });
  c.restore();
}

/* --- Трансформация модуля: робот разворачивается к камере, старый модуль разлетается на детали, новый собирается по одной --- */
function seqPart(subj, part, rank, branch, opts) {
  opts = opts || {};
  const turn = !opts.fast && !opts.ambient;
  const sel = pr => pr.g === part;
  const compact = !!opts.compact;
  const nextPart = () => {
    const current = subj.look.parts[part];
    const targetBranch = branch || current.branch;
    const queued = subj.parts?.[part];
    const variant = queued?.branch === targetBranch ? queued.variant : current.variant;
    return partVariantRecord(part, rank, targetBranch, variant, queued?.finish ?? current.finish);
  };
  const S = {
    dur: compact ? 0.67 : opts.fast ? 1.35 : 2.1, blocking: !opts.ambient, subj, kind: 'part', silent: !!opts.silent,
    voAt(t) {
      if (!turn) return svo(subj);
      const q = ease.inOutCubic(seg(t, 0, this.t0)) * (1 - ease.inOutCubic(seg(t, this.dur - (compact ? 0.16 : 0.55), this.dur)));
      const rear=this.freeBack && BACK_STAGE_VIEWS[this.nl.parts.back.branch];
      const o = svo(subj, turnTo(subj, rear ? Math.PI/2+rear[0] : SHOW_YAW[part], q));
      if(rear) o.pitch=lerp(VIEW_PITCH[viewOf(o)],rear[1],q);
      else if (o.view !== 'top') o.pitch = VIEW_PITCH.front - 0.1 * q;
      return o;
    },
    init() {
      this.old = cloneLook(subj.look);
      this.nl = cloneLook(subj.look);
      this.nl.parts[part] = nextPart();
      this.freeBack = part==='back' && freeBackStage(this.nl.parts.back);
      this.seatedStage = usesPartStageMesh(this.old, this.nl, part);
      const T = subj.time ? subj.time() : 0, fast = !!opts.fast;
      this.t0 = fast ? 0.1 : 0.42;
      this.dis = { t0: this.t0, span: fast ? 0.12 : 0.22, fly: fast ? 0.4 : 0.55, dist: 22, seed: rank * 7 + 1 };
      this.asm = { t0: this.t0 + (fast ? 0.12 : 0.18), span: fast ? 0.45 : 0.55, fly: fast ? 0.3 : 0.34, dist: 20, seed: rank * 5 + 3 };
      if (compact) {
        this.t0 = 0.12;
        this.dis = { ...this.dis, t0: this.t0, span: 0.035, fly: 0.15, dist: 5, compact };
        this.asm = { ...this.asm, t0: 0.20, span: 0.065, fly: 0.18, dist: 8, compact };
      }
      this.tc = this.asm.t0 + this.asm.span + this.asm.fly + 0.03;
      this.vo = this.voAt(this.t0);
      const view = viewOf(this.vo), pitch = meshPitch(view, this.vo);
      const mn = buildRobot(this.nl, robotPose(this.nl, T, this.vo));
      if(this.freeBack) {
        const br=this.nl.parts.back.branch;
        if(br==='B' && rank>=4) {
          const first=rank===4?0:2;
          this.locks=mn.prims.filter(pr=>pr.haloShoe>=first).map(pr=>({
            t:lerp(this.t0,this.tc,.82+pr.haloShoe%2*.10),p:pr.c,
          }));
        } else {
          const rim=br==='B' && mn.prims.find(pr=>pr.backPiece==='haloOuter');
          const points=br==='B' ? [rim?.c] : br==='F' ? [mn.anchors.radiatorVent?.p] : ['L','R'].map(side=>{
            if(br==='A') return mn.anchors['cell'+side+(rank-3)]?.p;
            return mn.pa['repulsorCenter'+side];
          });
          this.locks=points.filter(Boolean).map(p=>({t:lerp(this.t0,this.tc,.91),p}));
        }
      } else if (this.seatedStage) {
        const auxiliary = part === 'arms' && this.nl.parts.arms.branch === 'C';
        const seat = mn.pa.gimbal && part === 'legs' ? mn.pa.gimbal : mn.pa[part];
        const index = (rank - 3) * 2;
        let seats = [seat];
        if (auxiliary) seats = rank === 5 ? [mn.anchors.mg4?.p, mn.anchors.mg5?.p]
          : [mn.pa['auxShoulder' + index], mn.pa['auxShoulder' + (index + 1)]];
        this.locks = seats.filter(Boolean).map(p => ({ t: lerp(this.t0, this.tc, .87), p }));
      } else this.locks=lockPlan(mn, sel, this.asm.t0, this.asm);
      const R = robotPoints(this.nl, T, this.vo, mn);
      this.anchor = R.pa[part] || { x: 0, y: 0, d: 0 };
      this.behind = this.anchor.d < (R.pa.core ? R.pa.core.d : 0);
      this.view = view; this.pitch = pitch;
      const br = this.nl.parts[part].branch;
      this.code = PARTS[part].code + ' · МК-' + ROMAN[rank] + (rank >= 3 && br ? ' · ' + PARTS[part].branches[br].name.toUpperCase() : '');
      this.committed = false; this.prevT = 0;
      if (!opts.silent) AUDIO.sfx('tfStart');
      opts.onStart?.(this);
    },
    update(dt) {
      const t = this.t, t0 = this.t0;
      if (t > t0 && !this.sparked) {
        this.sparked = true;
        if(!this.freeBack && !this.seatedStage && !compact) {
          FX.sparks(subj.x + this.anchor.x, subj.y + upY(this.anchor.y), 14, '#ffd36b', 260, undefined, 0, 0.5);
          FX.shards(subj.x + this.anchor.x, subj.y + upY(this.anchor.y), 8, '#eaf6ff', 160);
        }
        if (!opts.silent && !compact) AUDIO.sfx('swing');
      }
      fireLocks(this, subj, this.nl, this.view, this.pitch, this.prevT, t);
      this.prevT = t;
      if (!this.committed && t >= this.tc) {
        this.committed = true;
        subj.look.parts[part] = { ...this.nl.parts[part] };
        refreshSubjectLook(subj);
        const ax = subj.x + this.anchor.x, ay = subj.y + upY(this.anchor.y);
        FX.ring(ax, ay, 6, compact ? 45 : 90, compact ? 0.26 : 0.45, '#46e3ff', 3);
        if (!compact) {
          FX.ring(subj.x, subj.y, 10, 130, 0.55, '#eaf6ff', 2);
          if(!this.freeBack) FX.burst(ax, ay, 16, PARTS[part].color, 200, 0.6, 7);
          FX.light(subj.x, subj.y, 160, '#46e3ff', 0.5);
          if (!opts.ambient) FX.impact = 2;
        }
        if (!opts.silent) AUDIO.sfx(compact ? 'clank' : 'tfBoom');
        opts.onCommit?.(this);
      }
    },
    finish(settled) {
      if (!this.committed) {
        this.committed = true;
        subj.look.parts[part] = this.nl?.parts[part] || nextPart();
        refreshSubjectLook(subj);
        opts.onCommit?.(this, settled);
      }
      if (!settled) opts.onEnd?.();
    },
    zoom() {
      if (opts.ambient) return 1;
      const t = this.t;
      if (compact) return 1 + 0.32 * seg(t, 0, this.t0) * (1 - seg(t, this.tc, this.dur));
      return 1 + 1.05 * ease.outCubic(seg(t, 0, this.t0 + 0.05)) * (1 - ease.inOutCubic(seg(t, this.dur - 0.45, this.dur)));
    },
    dim() { return opts.ambient || compact ? 0 : 0.55 * seg(this.t, 0, 0.2) * (1 - seg(this.t, this.dur - 0.4, this.dur)); },
    speed() { return opts.ambient || compact ? 0 : seg(this.t, 0.05, 0.3) * (1 - seg(this.t, this.t0 + 0.6, this.t0 + 1.1)); },
    drawSubject(c, T) {
      const t = this.t, t0 = this.t0, vo = this.voAt(t);
      if (t < t0) {
        drawRobot(c, this.old, T, vo);
        if (!compact) scanLine(c, this.old, t / t0, vo);
        return;
      }
      const lab = compact ? seg(t, t0, 0.28) * (1 - seg(t, this.tc, this.dur))
        : seg(t, t0 + 0.1, t0 + 0.5) * (1 - seg(t, this.dur - 0.35, this.dur));
      const an = opts.fast ? partAnchor(this.committed ? subj.look : this.nl, part, vo) : this.anchor;
      if (this.committed) {
        drawRobot(c, subj.look, T, vo);
        const q = seg(t, this.tc, this.tc + 0.35);
        if (q < 1 && !this.freeBack) { c.save(); c.globalCompositeOperation = 'lighter'; c.globalAlpha = (1 - q) * 0.9; drawRobot(c, subj.look, T, Object.assign({}, vo, { only: part })); c.restore(); }
        callout(c, an.x, an.y, this.code, lab);
        return;
      }
      if(this.freeBack) {
        const mesh=backStageMesh(this.old,this.nl,robotPose(this.nl,T,vo),seg(t,t0,this.tc));
        drawRobot(c,this.nl,T,{...vo,mesh});
        callout(c,an.x,an.y,this.code,lab);
        return;
      }
      if (this.seatedStage) {
        const mesh = partStageMesh(this.old, this.nl, robotPose(this.nl, T, vo), part, seg(t, t0, this.tc), compact);
        drawRobot(c, this.nl, T, { ...vo, mesh });
        const seat = mesh.pa[part];
        const view = viewOf(vo);
        const point = seat ? projPt(this.nl, view, meshPitch(view, vo), seat) : an;
        callout(c, point.x, point.y, this.code, lab);
        return;
      }
      // старый модуль разлетается (позади корпуса — до него), новый собирается прямо на роботе
      const td = t - this.dis.t0, dis = () => { if (td < this.dis.span + this.dis.fly) drawRobot(c, this.old, T, Object.assign({}, vo, { only: part, anim: disAnim(sel, td, this.dis) })); };
      if (this.behind) dis();
      drawRobot(c, this.nl, T, Object.assign({}, vo, { anim: asmAnim(sel, t - this.asm.t0, this.asm) }));
      if (!this.behind) dis();
      callout(c, an.x, an.y, this.code, lab);
    },
  };
  return S;
}

// A module keeps the physical solids it shares with its previous stage. Compare
// actual vertices as additions can be inserted before an existing barrel or hub.
function sameStageSolid(a,pr,b,other) {
  if (pr.v1-pr.v0!==other.v1-other.v0 || pr.f1-pr.f0!==other.f1-other.f0) return false;
  for (let i=0;i<pr.v1-pr.v0;i++) {
    const p=a.V[pr.v0+i], q=b.V[other.v0+i];
    if (Math.abs(p[0]-q[0])>.001 || Math.abs(p[1]-q[1])>.001 || Math.abs(p[2]-q[2])>.001) return false;
  }
  for (let i=0;i<pr.f1-pr.f0;i++) if (a.F[pr.f0+i].tone!==b.F[other.f0+i].tone) return false;
  return true;
}

// Slide the bearings and everything seated on them on the same path.
function blendCarrierGeometry(old,next,affected,progress) {
  const group=pr=>[pr.g,pr.side,pr.slot||'',pr.hostSlot||''].join(':');
  const peers=new Map();
  for (const pr of next.prims) if (affected(pr)) {
    const key=group(pr);
    if (!peers.has(key)) peers.set(key,[]);
    peers.get(key).push(pr);
  }
  for (const pr of old.prims) if (affected(pr)) {
    const other=peers.get(group(pr))?.shift();
    if (other && !sameStageSolid(old,pr,next,other)) blendStageSolid(old,pr,next,other,1-progress);
  }
  for (const d of old.O) if (d.slot && affected(d)) {
    const key = 'socket_' + d.slot, from = old.pa[key], to = next.pa[key];
    if (from && to) decApply(d, m3t(...to.map((v, i) => (v - from[i]) * progress)));
  }
  for (const [key,p] of Object.entries(old.pa)) if (next.pa[key]) old.pa[key]=blendPoint(p,next.pa[key],progress);
  for (const [key,p] of Object.entries(old.anchors)) if (next.anchors[key]) {
    p.p=blendPoint(p.p,next.anchors[key].p,progress);
    p.d=blendDirection(p.d,next.anchors[key].d,progress);
  }
}
function moveWeaponCarriers(old,next,slot,progress) {
  const side=slot==='armR'?1:slot==='armL'?-1:0;
  blendCarrierGeometry(old,next,pr=>pr.slot!==slot && (side && pr.g==='arms' && pr.side===side || pr.g==='back' || pr.hostSlot===slot),progress);
}

// Match the actual solids on each side of the installation. Shared pieces
// stay seated, while changed pieces keep their original mounting transform.
const ASSEMBLY_HANDOFF = .42;
function assemblyStageMesh(old,next,progress,select,compact=false,slot=null) {
  if (progress<=0) return old;
  if (progress>=1) return next;
  const removing=progress<ASSEMBLY_HANDOFF;
  const drawn=removing?old:next, other=removing?next:old;
  const peers=other.prims.filter(select);
  const changing=new Set(drawn.prims.filter(pr=>select(pr) && !peers.some(p=>sameStageSolid(drawn,pr,other,p))));
  if (removing && slot) moveWeaponCarriers(old,next,slot,ease.inOutCubic(seg(progress,0,ASSEMBLY_HANDOFF)));
  const motion=removing?{span:.10,fly:.20,dist:compact?3:5,seed:4,compact}:{span:.18,fly:.25,dist:compact?5:8,seed:9,compact};
  const elapsed=progress-(removing?.12:ASSEMBLY_HANDOFF);
  let index=0;
  drawn.animate(pr=>{
    if (!changing.has(pr)) return null;
    return removing?disPrim(drawn,pr,changing.size,elapsed,motion,index++):asmPrim(drawn,pr,changing.size,elapsed,motion,index++);
  },d=>select(d) && changing.size && elapsed>0 && elapsed<motion.span+motion.fly ? PRIM_HIDE : null);
  return drawn;
}
function weaponStageMesh(old,next,slot,progress,compact=false) {
  return assemblyStageMesh(old,next,progress,pr=>pr.slot===slot,compact,slot);
}

function usesPartStageMesh(old, next, part) {
  const seatedLegs = ['C', 'E', 'G'];
  return part === 'core' ||
    (part === 'arms' && (old.parts.arms.branch === 'C' || next.parts.arms.branch === 'C')) ||
    (part === 'legs' && (seatedLegs.includes(old.parts.legs.branch) || seatedLegs.includes(next.parts.legs.branch)));
}

// These chassis use the same moving waist axis. Unchanged castings, arm
// joints and weapon carriers stay seated while the selected pieces assemble.
function partStageMesh(old, next, pose, part, progress, compact = false) {
  if (progress <= 0) return buildRobot(old, pose);
  if (progress >= 1) return buildRobot(next, pose);
  const from = robotLayout(old), to = robotLayout(next), q = ease.inOutCubic(progress);
  const lift = lerp(robotPoseLift(from, pose), robotPoseLift(to, pose), q);
  const dimensions = {
    tw: lerp(from.tw, to.tw, q),
    nominalHalfWidth: lerp(from.nominalHalfWidth, to.nominalHalfWidth, q),
    compactness: lerp(Number(from.compactBastion), Number(to.compactBastion), q),
  };
  const outgoingPose = { ...pose, lift, layout: { ...from, ...dimensions } };
  const incomingPose = { ...pose, lift, layout: { ...to, ...dimensions } };
  if (part === 'legs') {
    const unfold = ease.inOutCubic(seg(progress, ASSEMBLY_HANDOFF, 0.96));
    if (from.spider && !to.spider) outgoingPose.spiderFold = ease.inOutCubic(seg(progress, 0.06, ASSEMBLY_HANDOFF));
    if (to.spider) {
      if (from.spider) incomingPose.spiderStage = { fromRank: old.parts.legs.rank, progress: unfold };
      else incomingPose.spiderFold = 1 - unfold;
    }
  }
  if (part === 'arms') {
    const unfold = ease.inOutCubic(seg(progress, ASSEMBLY_HANDOFF, .91));
    const previous = old.parts.arms;
    if (next.parts.arms.branch === 'C') incomingPose.auxDeploy = {
      fromRank: previous.branch === 'C' ? previous.rank : 2, progress: unfold,
    };
    else if (previous.branch === 'C') outgoingPose.auxDeploy = {
      fromRank: 2, progress: 1 - ease.inOutCubic(seg(progress, .06, ASSEMBLY_HANDOFF)),
    };
  }
  const outgoing = buildRobot(old, outgoingPose);
  const incoming = buildRobot(next, incomingPose);
  if (part === 'core') {
    const removing = progress < ASSEMBLY_HANDOFF;
    const moving = removing ? outgoing : incoming;
    const target = removing ? incoming : outgoing;
    const isCarrier = pr => pr.slot || pr.hostSlot;
    blendCarrierGeometry(moving, target, isCarrier, removing ? q : 1 - q);
  }
  return assemblyStageMesh(outgoing, incoming, progress,
    pr => (pr.g === part || pr.formTrim) && !pr.slot && !pr.hostSlot &&
      !(part === 'legs' && pr.spiderChassis) && !(part === 'arms' && pr.auxArm), compact);
}

function seqWeaponTier(subj,w,oldLevel,newLevel,compact=false) {
  const previous=workshopWeaponLevelStage(oldLevel), stage=workshopWeaponLevelStage(newLevel);
  const from={...w,lvl:oldLevel,workshopStage:previous,hidden:false,anim:{},st:{}};
  const to={...from,lvl:newLevel,workshopStage:stage};
  const label=weaponDef(w).name.toUpperCase()+' · '+(stage===2?'II':'III');
  const slot=w.slot;
  return {
    dur:compact?0.57:1.18,blocking:true,subj,kind:'weaponTier',
    init() { from.variant=w.variant;to.variant=w.variant;AUDIO.sfx('tfStart'); },
    update(dt) {
      if (this.t>=this.dur*.85 && this.t-dt<this.dur*.85) AUDIO.sfx('clank');
    },
    finish() {
      if (stage===workshopWeaponLevelStage(w.lvl)) delete w.workshopStage;
      else w.workshopStage=stage;
      invalidateRobotGeometry(subj);
    },
    zoom() { const q=this.t/this.dur;return 1+(compact ? .28 : .58)*ease.inOutCubic(seg(q,0,.25))*(1-ease.inOutCubic(seg(q,.77,1))); },
    drawSubject(c,T) {
      const q=clamp(this.t/this.dur,0,1);
      const turn=ease.inOutCubic(seg(q,0,.25))*(1-ease.inOutCubic(seg(q,.77,1)));
      const vo=svo(subj,turnTo(subj,SLOT_YAW[slot],turn));
      const at=proxy=>buildRobot(subj.look,robotPose(subj.look,T,{...vo,mounts:subj.weapons.map(item=>item===w?proxy:item)}));
      const mesh=weaponStageMesh(at(from),at(to),slot,q,compact);
      drawRobot(c,subj.look,T,{...vo,mesh});
      const port=mesh.pa['socket_'+slot];
      if (port) {
        const point=projPt(subj.look,vo.view,meshPitch(vo.view,vo),port);
        callout(c,point.x,point.y,label,turn);
      }
    },
  };
}

/* --- Монтаж орудия: робот поворачивается слотом к камере, рука отлетает, кувыркаясь, модуль собирается по деталям, рука встаёт на место --- */
function seqMount(subj, w, opts) {
  opts = opts || {};
  const evoTo = opts.evo || null, slot = w.slot;
  const selM = pr => pr.slot === slot;
  const compact = !!opts.compact, turnIn = compact ? 0.12 : 0.3, turnOut = compact ? 0.17 : 0.4;
  const seatTail = compact ? 0.15 : 0.32;
  return {
    dur: compact ? (evoTo ? 0.78 : 0.65) : (evoTo ? 1.8 : 1.55), blocking: true, subj, kind: 'mount',
    voAt(t) {
      const q = ease.inOutCubic(seg(t, 0, turnIn)) * (1 - ease.inOutCubic(seg(t, this.dur - turnOut, this.dur)));
      const o = svo(subj, turnTo(subj, SLOT_YAW[slot] || Math.PI / 2, q));
      if (o.view !== 'top') o.pitch = VIEW_PITCH.front - 0.08 * q;
      return o;
    },
    init() {
      this.host = slotHost(slot);
      this.arm = !!this.host.armSide && !compact;
      this.vo = this.voAt(turnIn);
      const T = subj.time ? subj.time() : 0;
      this.proxyOld = {...w,hidden:false};
      this.proxyNew = evoTo ? {...w,id:evoTo,evo:true,hidden:false,st:{},anim:{fire:0,out:0}} : this.proxyOld;
      const mounts=(subj.weapons||[]).map(item=>item===w?this.proxyNew:item);
      const m = buildRobot(subj.look, robotPose(subj.look, T, {...this.vo,mounts}));
      const R = robotPoints(subj.look, T, this.vo, m);
      const socket = 'socket_' + slot;
      const an = R.pa[socket] || R.an[slot] || R.pa.core || { x: 0, y: 0 };
      this.slotW = { x: an.x, y: an.y };
      this.slot3 = m.pa[socket] || m.anchors[slot]?.p || [0, 0, ZC];
      this.view = R.view; this.pitch = meshPitch(R.view, this.vo);
      if (this.arm) {
        // рука отлетает наружу и вверх, кувыркаясь вокруг горизонтальной оси
        const j = m.pa[this.host.armSide > 0 ? 'jR' : 'jL'] || [0, 0, 30], A = bodyAxis(m);
        let ox = j[0] - A[0], oy = j[1] - A[1]; const l = Math.hypot(ox, oy) || 1; ox /= l; oy /= l;
        this.joint = j; this.out = [ox * 15, oy * 15, 9]; this.tumble = [oy, -ox, 0.25];
      }
      this.asm = compact ? { t0: evoTo ? 0.27 : 0.12, span: 0.06, fly: 0.19, dist: 9, seed: 9, compact }
        : { t0: evoTo ? 0.66 : 0.3, span: 0.45, fly: 0.3, dist: 16, seed: 9 };
      this.dis = compact ? { t0: 0.10, span: 0.04, fly: 0.13, dist: 7, seed: 4, compact }
        : { t0: 0.28, span: 0.13, fly: 0.25, dist: 18, seed: 4 };
      const solids=m.prims.filter(selM);
      this.locks=solids.map((pr,i)=>{
        const t=this.asm.t0+primDelay(i,solids.length,this.asm.span)+this.asm.fly*.4;
        const k=this.arm ? this.armK(t) : 0;
        return {t,p:k>.001?m3ap(this.armMat(k),pr.c):pr.c};
      });
      this.code = (w.evo || evoTo ? 'ЭВО · ' : wcode(baseOf(w)) + ' · ') + ((evoTo ? EVOS[evoTo] : weaponDef(w)).name).toUpperCase();
      w.hidden = true; invalidateRobotGeometry(subj); this.done = false; this.prevT = 0;
      AUDIO.sfx(evoTo ? 'evolve' : 'tfStart');
      opts.onStart?.(this);
    },
    // доля «рука отделена»: 0 — на месте, 1 — в полёте
    armK(t=this.t) { return ease.outCubic(seg(t, 0.14, 0.42)) * (1 - ease.outBack(seg(t, this.dur - 0.55, this.dur - 0.32))); },
    armMat(k) { const o = this.out; return animMat(this.joint, o[0] * k, o[1] * k, o[2] * k, this.tumble[0], this.tumble[1], this.tumble[2], k * TAU * 0.8 * (this.host.armSide || 1), 1); },
    update(dt) {
      const t = this.t;
      fireLocks(this,subj,subj.look,this.view,this.pitch,this.prevT,t,this.arm?'#eaf6ff':undefined);
      this.prevT = t;
      if (!this.done && t >= this.dur - seatTail) {
        this.done = true;
        w.hidden = false;
        invalidateRobotGeometry(subj);
        const x = subj.x + this.slotW.x, y = subj.y + upY(this.slotW.y);
        FX.ring(x, y, 4, compact ? 42 : 60, compact ? 0.25 : 0.35, evoTo ? '#ffd36b' : '#46e3ff', 3);
        if (!compact) {
          FX.sparks(x, y, 14, '#eaf6ff', 260, undefined, 0, 0.4);
          FX.light(x, y, 120, evoTo ? '#ffd36b' : '#46e3ff', 0.6);
          FX.addShake(evoTo ? 8 : 4);
          if (evoTo) { FX.flash('#ffd36b', 0.45); FX.impact = 2; FX.ring(subj.x, subj.y, 10, 260, 0.7, '#ffd36b', 5); }
          AUDIO.sfx(evoTo ? 'tfBoom' : 'pick');
        }
        AUDIO.sfx('clank');
        opts.onCommit?.(this);
      }
    },
    finish(settled) {
      w.hidden = false;
      invalidateRobotGeometry(subj);
      if (!this.done) { this.done = true; opts.onCommit?.(this, settled); }
      if (!settled) opts.onEnd?.();
    },
    zoom() { const t = this.t; return 1 + (compact ? 0.32 : 0.85) * ease.outCubic(seg(t, 0, 0.2)) * (1 - ease.inOutCubic(seg(t, this.dur - (compact ? 0.17 : 0.25), this.dur))); },
    dim() { return compact ? 0 : 0.5 * seg(this.t, 0, 0.15) * (1 - seg(this.t, this.dur - 0.25, this.dur)); },
    speed() { return evoTo && !compact ? seg(this.t, 0.05, 0.3) * (1 - seg(this.t, 0.9, 1.3)) : 0; },
    drawSubject(c, T) {
      const t = this.t, vo = this.voAt(t), L = subj.look;
      if (evoTo && !compact) {
        c.save(); c.globalCompositeOperation = 'lighter';
        for (let i = 0; i < 12; i++) { const a = i * TAU / 12 + t * 0.8, len = 60 + 40 * Math.sin(t * 6 + i); c.strokeStyle = rgba(i % 2 ? EVOS[evoTo].color : '#ffd36b', 0.22 * seg(t, 0, 0.3) * (1 - seg(t, this.dur - 0.4, this.dur))); c.lineWidth = 4; c.beginPath(); c.moveTo(Math.cos(a) * 16, Math.sin(a) * 16); c.lineTo(Math.cos(a) * len, Math.sin(a) * len); c.stroke(); }
        c.restore();
      }
      if (this.done) { drawRobot(c, L, T, vo); callout(c, this.slotW.x, this.slotW.y, this.code, 1 - seg(t, this.dur - 0.2, this.dur)); return; }
      const oldPhase = evoTo && t < this.asm.t0;
      let proxy = oldPhase ? this.proxyOld : this.proxyNew;
      if (slot==='back' && !evoTo && L.parts.back.branch==='B') {
        proxy={...proxy,haloFit:ease.inOutCubic(seg(t,0,this.asm.t0))};
      }
      const mounts = (subj.weapons || []).map(x => (x === w ? proxy : x));
      const k = this.arm ? this.armK() : 0, AM = this.arm && k > 0.001 ? this.armMat(k) : null, side = this.host.armSide;
      const ta = t - this.asm.t0, td = t - this.dis.t0;
      const anim = m => {
        // Indices on the mesh include the host arm, torso or pack. Queue only
        // the solids belonging to this socket, in their model's build order.
        const count=m.prims.filter(selM).length;
        let index=0;
        m.animate(pr => {
          let A = null;
          if (pr.slot === slot) {
            A = oldPhase ? disPrim(m,pr,count,td,this.dis,index) : asmPrim(m,pr,count,ta,this.asm,index);
            index++;
            if (A === PRIM_HIDE) return A;
          }
          if (AM && pr.g === 'arms' && pr.side === side) return A ? Object.assign({}, A, { m: A.m ? m3mul(AM, A.m) : AM }) : { m: AM };
          return A;
        }, d => {
          if (d.slot === slot && (oldPhase ? td > 0 : ta < this.asm.span + this.asm.fly)) return PRIM_HIDE;
          if (AM && d.g === 'arms' && d.side === side) return AM;
          return null;
        });
      };
      drawRobot(c, L, T, Object.assign({}, vo, { mounts, anim }));
      // выноска следует за модулем
      const p3 = AM ? m3ap(AM, this.slot3) : this.slot3, q = projPt(L, this.view, meshPitch(this.view, vo), p3);
      callout(c, q.x, q.y, this.code, compact ? seg(t, 0.12, 0.29) : seg(t, 0.25, 0.55));
    },
  };
}

function scanLine(c, L, q, vo) {
  const k = robotK(L, viewOf(vo)), top = -30 * k, bot = feetY(L, viewOf(vo)) + 2 * k, y = lerp(top, bot, q);
  c.save(); c.globalCompositeOperation = 'lighter';
  const g = c.createLinearGradient(0, y - 6, 0, y + 6);
  g.addColorStop(0, 'rgba(70,227,255,0)'); g.addColorStop(0.5, 'rgba(160,245,255,0.8)'); g.addColorStop(1, 'rgba(70,227,255,0)');
  c.fillStyle = g; c.fillRect(-32 * k, y - 6, 64 * k, 12);
  c.restore();
}

/* --- Смена формы --- */
function seqForm(subj, newForm, opts) {
  opts = opts || {};
  const compact = !!opts.compact, lockTime = compact ? 0.47 : 1.6;
  return {
    dur: compact ? 0.86 : 3.1, blocking: true, subj, kind: 'form',
    // полный оборот вокруг оси (разгон к вспышке, торможение после) и камера снизу — «геройский» ракурс
    voAt(t) {
      if (compact) return svo(subj);
      const q = ease.inOutCubic(seg(t, 0.2, 2.7)) * TAU;
      const a0 = subj.aim !== undefined ? subj.aim : Math.PI / 2, h0 = subj.hd !== undefined ? subj.hd : a0;
      const o = svo(subj, { aim: a0 + q, hd: h0 + q });
      const hero = ease.outCubic(seg(t, 0.1, 0.8)) * (1 - ease.inOutCubic(seg(t, 2.3, 3.0)));
      o.pitch = lerp(VIEW_PITCH[o.view === 'top' ? 'top' : 'front'], o.view === 'top' ? 0.8 : 0.24, hero);
      return o;
    },
    // раскрытие взрыв-схемы: старая форма расходится и схлопывается во вспышку, новая — защёлкивается с отскоком
    explodeAt(t) {
      if (compact) return t < lockTime ? 0.2 * seg(t, 0.09, 0.32) : 0.2 * (1 - ease.outCubic(seg(t, lockTime, 0.7)));
      if (t < 1.6) return 1.05 * ease.outCubic(seg(t, 0.25, 1.15)) * (1 - ease.inCubic(seg(t, 1.3, 1.6)));
      return 0.55 * (1 - ease.outBack(seg(t, 1.62, 2.45)));
    },
    init() {
      this.old = cloneLook(subj.look);
      this.done = false;
      if (!opts.silent) AUDIO.sfx('formUp');
      opts.onStart?.(this);
    },
    update(dt) {
      const t = this.t;
      if (!compact && t > 0.3 && t < 1.6) {
        const n = Math.random() < 0.8 ? 2 : 1;
        for (let i = 0; i < n; i++) {
          const a = rand(0, TAU), d = rand(110, 190);
          const x = subj.x + Math.cos(a) * d, y = subj.y - 8 + Math.sin(a) * d;
          FX.dot(x, y, -Math.cos(a) * d * 1.6, -Math.sin(a) * d * 1.6, 0.55, rand(3, 6), pick(['#46e3ff', '#ffd36b', '#ff4f9a', '#ffffff']), 0.2);
        }
        if (Math.random() < 0.25) FX.lightning(subj.x + rand(-60, 60), subj.y - 90, subj.x + rand(-10, 10), subj.y - 10 - this.lift(), '#bff6ff', 1.6, 0.12, 12);
        FX.addShake(0.35);
      }
      if (!this.done && t >= lockTime) {
        this.done = true;
        subj.look.form = newForm; refreshSubjectLook(subj);
        FX.ring(subj.x, subj.y, 5, compact ? 95 : 200, compact ? 0.27 : 0.5, '#46e3ff', 3);
        if (!compact) {
          FX.flash('#ffffff', 1);
          FX.impact = 3;
          FX.light(subj.x, subj.y, 420, '#ffd36b', 0.9);
          FX.addShake(14);
          FX.ring(subj.x, subj.y, 20, 420, 0.9, '#ffffff', 8);
          FX.ring(subj.x, subj.y, 10, 300, 0.7, '#ffd36b', 5);
          FX.burst(subj.x, subj.y - 8, 40, '#ffd36b', 380, 0.9, 8);
          FX.sparks(subj.x, subj.y - 8, 40, '#ffffff', 520, undefined, 0, 0.7);
        }
        if (!opts.silent) AUDIO.sfx(compact ? 'clank' : 'formBoom');
        opts.onCommit?.(this);
      }
    },
    finish(settled) {
      if (!this.done) {
        this.done = true;
        subj.look.form = newForm;
        refreshSubjectLook(subj);
        opts.onCommit?.(this, settled);
      }
      if (!settled) opts.onEnd?.();
    },
    zoom() { const t = this.t; return compact ? 1.2 : 1 + 0.75 * ease.outCubic(seg(t, 0, 0.5)) * (1 - ease.inOutCubic(seg(t, 2.45, 3.1))); },
    dim() { return compact ? 0 : 0.8 * seg(this.t, 0, 0.4) * (1 - seg(this.t, 2.4, 3.0)); },
    lift() { const t = this.t; return compact ? 0 : 12 * ease.outCubic(seg(t, 0.1, 0.9)) * (1 - ease.inOutCubic(seg(t, 1.9, 2.8))); },
    speed() { const t = this.t; return compact ? 0 : seg(t, 0.2, 0.6) * (1 - seg(t, 1.7, 2.4)) + (t > 1.55 && t < 1.75 ? 1 : 0); },
    drawSubject(c, T) {
      const t = this.t;
      if (compact) {
        const L = this.done ? subj.look : this.old;
        drawRobot(c, L, T, { ...svo(subj), anim:explodeAnim(this.explodeAt(t)) });
        return;
      }
      c.save(); c.translate(0, -this.lift());
      if (t >= 0.3 && t < 1.6) {
        c.save();
        c.globalCompositeOperation = 'lighter';
        for (let i = 0; i < 3; i++) {
          c.save(); c.rotate(t * (1.5 + i) * (i % 2 ? -1 : 1));
          c.strokeStyle = rgba(['#46e3ff', '#ffd36b', '#ff4f9a'][i], 0.55 * seg(t, 0.3, 0.6));
          c.lineWidth = 2;
          c.beginPath(); c.ellipse(0, -6, 34 + i * 8, 12 + i * 3, 0, 0, TAU); c.stroke();
          c.restore();
        }
        c.restore();
      }
      const vo = this.voAt(t), L = this.done ? subj.look : this.old, view = viewOf(vo);
      const wa = this.done ? 1 - ease.outCubic(seg(t, 1.6, 2.3)) : ease.inCubic(seg(t, 0.7, 1.6));
      if (!this.done) c.translate(t > 1.1 ? rand(-1, 1) * seg(t, 1.1, 1.6) * 1.6 : 0, 0);
      const E = this.explodeAt(t), lines = E > 0.05 ? [] : null;
      const m = drawRobot(c, L, T, Object.assign({}, vo, { anim: explodeAnim(E, lines) }));
      if (lines) drawExplode(c, L, view, vo.pitch, lines, clamp(E * 1.4, 0, 1) * (1 - wa * 0.7));
      if (wa > 0.01) { c.save(); c.globalCompositeOperation = 'lighter'; c.globalAlpha *= wa; drawRobot(c, L, T, Object.assign({}, vo, { flat: '#ffffff', mesh: m })); c.restore(); }
      c.restore();
    },
  };
}

/* --- Овердрайв --- */
// насколько разошлись бронеплиты в овердрайве (пульсирует)
function odOpen(t) { return 0.11 + 0.025 * Math.sin(t * 9); }
function seqOverdrive(subj, opts) {
  opts = opts || {};
  return {
    dur: 0.85, blocking: true, subj,
    init() { AUDIO.sfx('od'); this.done = false; },
    update(dt) {
      const t = this.t;
      subj.look.od = ease.inOutCubic(seg(t, 0.1, 0.55)); refreshSubjectLook(subj);
      if (t < 0.5 && Math.random() < 0.7) {
        const a = rand(0, TAU), d = rand(60, 110);
        FX.dot(subj.x + Math.cos(a) * d, subj.y + Math.sin(a) * d, -Math.cos(a) * d * 2.4, -Math.sin(a) * d * 2.4, 0.4, 5, OD_COLOR, 0.2);
      }
      if (!this.done && t >= 0.55) {
        this.done = true;
        FX.flash(OD_COLOR, 0.45);
        FX.addShake(9);
        FX.ring(subj.x, subj.y, 10, 260, 0.6, OD_COLOR, 6);
        FX.ring(subj.x, subj.y, 10, 180, 0.45, '#ffd36b', 3);
        FX.sparks(subj.x, subj.y, 30, '#ffd36b', 420, undefined, 0, 0.5);
        if (opts.onCommit) opts.onCommit();
      }
    },
    finish() { subj.look.od = 1; refreshSubjectLook(subj); if (!this.done && opts.onCommit) opts.onCommit(); if (opts.onEnd) opts.onEnd(); },
    zoom() { const t = this.t; return 1 + 0.4 * ease.outCubic(seg(t, 0, 0.3)) * (1 - seg(t, 0.6, 0.85)); },
    dim() { return 0.35 * (1 - seg(this.t, 0.55, 0.85)); },
    // бронеплиты расходятся, открывая раскалённое нутро; в овердрайве робот так и остаётся «раскрытым»
    drawSubject(c, T) {
      const t = this.t, sh = t < 0.55 ? rand(-1, 1) * 1.2 : 0;
      const E = t < 0.55 ? 0.05 * seg(t, 0.1, 0.55) : odOpen(T) + 0.22 * (1 - ease.outBack(seg(t, 0.55, 0.85)));
      c.save(); c.translate(sh, 0);
      drawRobot(c, subj.look, T, Object.assign(svo(subj), { anim: explodeAnim(E) }));
      c.restore();
    },
  };
}
