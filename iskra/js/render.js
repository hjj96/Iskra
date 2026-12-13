'use strict';
/* ===== Отрисовка мира и главного меню ===== */

let canvas = null, ctx = null;
const RENDER = { z: 1, k: 1, e0: 0, f0: 0, vign: null, frameMs: 16, slowFrames: 0, autoLow: false, ghost: null, ghostKey: '' };

function initCanvas() {
  canvas = document.getElementById('game');
  ctx = canvas.getContext('2d', { alpha: false });
  resize();
  window.addEventListener('resize', resize);
  window.addEventListener('orientationchange', () => setTimeout(resize, 200));
}
function resize() {
  const w = Math.max(320, window.innerWidth), h = Math.max(320, window.innerHeight);
  const q = SAVE ? SAVE.settings.quality : 'auto';
  let dpr = Math.min(window.devicePixelRatio || 1, q === 'low' ? 1 : 2);
  if (q === 'auto' && RENDER.autoLow) dpr = Math.min(dpr, 1.25);
  canvas.width = Math.round(w * dpr); canvas.height = Math.round(h * dpr);
  VIEW.w = w; VIEW.h = h; VIEW.dpr = dpr;
  // портрет (телефон): фиксируем видимую ширину, иначе робот слишком мелкий
  VIEW.scale = h > w ? clamp(w / 400, 0.62, 2.2) : clamp(Math.sqrt(w * h / 470000), 0.62, 2.2);
  syncViewBounds();
  FX.quality = q === 'low' || (q === 'auto' && RENDER.autoLow) ? 0.55 : 1;
  buildVignette();
  if (bloomOn()) buildBloom();
  else RENDER.bloom = null;
}
function syncViewBounds() {
  VIEW.hw = VIEW.w / 2 / VIEW.scale;
  VIEW.hh = VIEW.h / 2 / VIEW.scale / floorK();
}
// блум: уменьшенные копии кадра, «порог» умножением на себя, размытие цепочкой
function buildBloom() {
  const w = canvas.width, h = canvas.height;
  RENDER.bloom = {
    a: makeCanvas(w / 2, h / 2), b: makeCanvas(w / 4, h / 4),
    c: makeCanvas(w / 8, h / 8), d: makeCanvas(w / 16, h / 16),
    mix: makeCanvas(w / 4, h / 4),
  };
}
function bloomOn() { const q = SAVE ? SAVE.settings.quality : 'auto'; return q === 'high' || (q === 'auto' && !RENDER.autoLow); }
function applyBloom(c) {
  const B = RENDER.bloom;
  if (!B) return;
  const a = B.a.getContext('2d'), b = B.b.getContext('2d'), cc = B.c.getContext('2d'), d = B.d.getContext('2d');
  a.globalCompositeOperation = 'copy'; a.drawImage(canvas, 0, 0, B.a.width, B.a.height);
  b.globalCompositeOperation = 'copy'; b.drawImage(B.a, 0, 0, B.b.width, B.b.height);
  b.globalCompositeOperation = 'multiply'; b.drawImage(B.b, 0, 0);
  cc.globalCompositeOperation = 'copy'; cc.drawImage(B.b, 0, 0, B.c.width, B.c.height);
  d.globalCompositeOperation = 'copy'; d.drawImage(B.c, 0, 0, B.d.width, B.d.height);
  const mix = B.mix.getContext('2d'), w = B.mix.width, h = B.mix.height;
  mix.clearRect(0, 0, w, h);
  mix.globalCompositeOperation = 'lighter';
  mix.globalAlpha = 0.28; mix.drawImage(B.b, 0, 0, w, h);
  mix.globalAlpha = 0.18; mix.drawImage(B.c, 0, 0, w, h);
  mix.globalAlpha = 0.10; mix.drawImage(B.d, 0, 0, w, h);
  c.save(); c.setTransform(1, 0, 0, 1, 0, 0); c.globalCompositeOperation = 'lighter';
  // Blend the small halo buffers before upscaling to avoid three full-frame passes.
  c.drawImage(B.mix, 0, 0, canvas.width, canvas.height);
  c.restore();
}
function buildVignette() {
  const w = canvas.width, h = canvas.height;
  const v = makeCanvas(w, h), c = v.getContext('2d');
  const g = c.createRadialGradient(w / 2, h / 2, Math.min(w, h) * 0.3, w / 2, h / 2, Math.hypot(w, h) * 0.6);
  g.addColorStop(0, 'rgba(0,0,0,0)'); g.addColorStop(1, 'rgba(1,3,8,0.62)');
  c.fillStyle = g; c.fillRect(0, 0, w, h);
  RENDER.vign = v;
}
function worldToScreen(x, y) { return { x: (x * RENDER.z + RENDER.e0) / VIEW.dpr, y: (y * RENDER.z * RENDER.k + RENDER.f0) / VIEW.dpr }; }
// мировое преобразование кадра (пол сжат проекцией) и вертикальный якорь без сжатия — для надписей и значков в мире
function worldT(c) { c.setTransform(RENDER.z, 0, 0, RENDER.z * RENDER.k, RENDER.e0, RENDER.f0); }
function uprightAt(c, x, y, s) { const z = RENDER.z * (s || 1); c.setTransform(z, 0, 0, z, x * RENDER.z + RENDER.e0, y * RENDER.z * RENDER.k + RENDER.f0); }
// экранная высота (вертикальное смещение «вверх» на экране) → смещение в координатах мира кадра
const upY = h => h / RENDER.k;
// отношение осей эллипса на полу в координатах мира: при проекции пол сжимает круг сам
const floorRy = () => (RENDER.k < 1 ? 1 : vfxSp());

/* ---------- Пол: план-чертёж сектора ---------- */
function drawGround(c, x0, y0, x1, y1) {
  const T = 512, tile = SPR.bgTile, Pl = G.sector.pal, z = RENDER.z;
  const gx0 = Math.floor(x0 / T), gy0 = Math.floor(y0 / T), gx1 = Math.floor(x1 / T), gy1 = Math.floor(y1 / T);
  for (let gy = gy0; gy <= gy1; gy++) for (let gx = gx0; gx <= gx1; gx++) c.drawImage(tile, gx * T, gy * T, T + 0.5, T + 0.5);
  const px = VIEW.dpr / z;
  c.lineWidth = px; c.strokeStyle = Pl.grid;
  c.beginPath();
  for (let x = Math.floor(x0 / 32) * 32; x <= x1; x += 32) { c.moveTo(x, y0); c.lineTo(x, y1); }
  for (let y = Math.floor(y0 / 32) * 32; y <= y1; y += 32) { c.moveTo(x0, y); c.lineTo(x1, y); }
  c.stroke();
  c.strokeStyle = Pl.gridMajor; c.lineWidth = px * 1.3;
  c.beginPath();
  for (let x = Math.floor(x0 / 160) * 160; x <= x1; x += 160) { c.moveTo(x, y0); c.lineTo(x, y1); }
  for (let y = Math.floor(y0 / 160) * 160; y <= y1; y += 160) { c.moveTo(x0, y); c.lineTo(x1, y); }
  c.stroke();
  c.strokeStyle = Pl.cross; c.lineWidth = px * 1.4;
  c.beginPath();
  for (let x = Math.floor(x0 / 160) * 160; x <= x1; x += 160) for (let y = Math.floor(y0 / 160) * 160; y <= y1; y += 160) { c.moveTo(x - 5, y); c.lineTo(x + 5, y); c.moveTo(x, y - 5); c.lineTo(x, y + 5); }
  c.stroke();
  if (!unmarkedRustArena()) drawGroundStencils(c, x0, y0, x1, y1);
  // глубина: дальняя (верхняя) часть пола уходит в дымку — плоскость читается наклонённой
  if (RENDER.k < 1) {
    const h = (y1 - y0) * 0.6, g = c.createLinearGradient(0, y0, 0, y0 + h);
    g.addColorStop(0, rgba(Pl.ground, 0.62)); g.addColorStop(1, rgba(Pl.ground, 0));
    c.fillStyle = g; c.fillRect(x0, y0, x1 - x0, h);
  }
}

function drawGroundStencils(c, x0, y0, x1, y1) {
  const Pl = G.sector.pal, { z, e0, f0 } = RENDER;
  // подписи координат на редких узлах
  c.font = '600 7px "JetBrains Mono", monospace'; c.fillStyle = Pl.note; c.textBaseline = 'top';
  for (let x = Math.floor(x0 / 640) * 640; x <= x1; x += 640) for (let y = Math.floor(y0 / 640) * 640; y <= y1; y += 640) {
    if (hash2(x / 640, y / 640, 31) < 0.5) c.fillText('X ' + x + ' · Y ' + (-y), x + 4, y + 3);
  }
  // векторный декор по ячейкам
  const D = 320, seed = SECTORS.findIndex(s => s.id === G.sector.id) * 97 + 11, V = SPR.decoV || [];
  if (V.length) {
    for (let cy = Math.floor((y0 - 160) / D); cy <= Math.floor((y1 + 160) / D); cy++) for (let cx = Math.floor((x0 - 160) / D); cx <= Math.floor((x1 + 160) / D); cx++) {
      if (hash2(cx, cy, seed) > 0.34) continue;
      const d = V[Math.floor(hash2(cx, cy, seed + 7) * V.length)];
      const ox = (hash2(cx, cy, seed + 3) - 0.5) * 140, oy = (hash2(cx, cy, seed + 5) - 0.5) * 140;
      const x = cx * D + D / 2 + ox, y = cy * D + D / 2 + oy;
      if (x + d.r < x0 || x - d.r > x1 || y + d.r < y0 || y - d.r > y1) continue;
      const rot = Math.floor(hash2(cx, cy, seed + 9) * 4) * Math.PI / 2, sc = 0.9 + hash2(cx, cy, seed + 13) * 0.35;
      const ca = Math.cos(rot) * sc * z, sa = Math.sin(rot) * sc * z;
      c.setTransform(ca, sa * RENDER.k, -sa, ca * RENDER.k, x * z + e0, y * z * RENDER.k + f0);
      for (const st of d.s) {
        c.globalAlpha = st.a; c.strokeStyle = st.col; c.lineWidth = st.w * VIEW.dpr / (z * sc);
        if (st.dash) c.setLineDash(st.dash);
        c.stroke(st.path);
        if (st.dash) c.setLineDash([]);
      }
      c.globalAlpha = 1;
      if (d.t) { c.setTransform(sc * z, 0, 0, sc * z * RENDER.k, x * z + e0, y * z * RENDER.k + f0); c.font = '600 8px "JetBrains Mono", monospace'; c.fillStyle = Pl.note; for (const t of d.t) c.fillText(t[2], t[0], t[1]); }
    }
    worldT(c);
  }
  c.textBaseline = 'alphabetic';
}

/* ---------- Подбираемое ---------- */
function chestMarkColor(item) {
  return item.kind === 'bigchest' ? '#ffd36b' : '#46e3ff';
}
function drawPickups(c) {
  const t = G.time;
  for (const g of G.gems) {
    if (!onScreen(g, 30)) continue;
    const s = SPR.gems[g.tier], bob = g.mag ? 0 : Math.sin(t * 4 + g.t) * 1.5;
    if (g.mag && g.sp > 200) { const d = Math.hypot(P.x - g.x, P.y - g.y) || 1, l = Math.min(26, g.sp * 0.03); c.strokeStyle = GEM_TIERS[g.tier].col; c.globalAlpha = 0.5; c.lineWidth = 1.2; c.beginPath(); c.moveTo(g.x, g.y); c.lineTo(g.x - (P.x - g.x) / d * l, g.y - (P.y - g.y) / d * l); c.stroke(); c.globalAlpha = 1; }
    c.drawImage(s.cv, g.x - s.size / 2, g.y + upY(-s.size / 2 + bob), s.size, upY(s.size));
  }
  for (const it of G.items) {
    if (!onScreen(it, 36)) continue;
    const s = SPR.items[it.kind];
    if (!s) continue;
    const bob = Math.sin(t * 3 + it.x) * 2;
    const k = it.kind === 'bigchest' ? 1.3 : 1;
    if (it.kind === 'chest' || it.kind === 'bigchest') {
      c.save(); c.globalCompositeOperation = 'lighter';
      c.strokeStyle = rgba(chestMarkColor(it), 0.4 + Math.sin(t * 5) * 0.2); c.lineWidth = 1.5;
      c.beginPath(); c.arc(it.x, it.y, 22 + Math.sin(t * 3) * 3, 0, TAU); c.stroke(); c.restore();
    }
    c.drawImage(s.cv, it.x - s.size * k / 2, it.y + upY(-s.size * k / 2 + bob), s.size * k, upY(s.size * k));
  }
}
function drawSupplyMarks(c) {
  const px = VIEW.dpr / RENDER.z, size = 25 * px;
  for (const it of G.items) {
    if (!it.supply || !onScreen(it, 36)) continue;
    const supply = campaignSupplyKind(it.supply);
    const icon = supply === 'xp' ? SPR.gems[0] : SPR.items[supply];
    const bob = Math.sin(G.time * 3 + it.x) * 2;
    const y = it.y + upY(bob - 13 * px);
    c.save(); c.translate(it.x, y); c.scale(1, 1 / RENDER.k);
    c.fillStyle = '#091524'; c.strokeStyle = '#42647c'; c.lineWidth = px;
    c.beginPath(); c.arc(0, 0, 8.5 * px, 0, TAU); c.fill(); c.stroke();
    c.drawImage(icon.cv, -size / 2, -size / 2, size, size);
    c.restore();
  }
}

/* ---------- Враги ---------- */
function drawSupportAura(c, enemies, tid, radius, color) {
  if (FX.quality < 1) {
    const auras = RENDER.supportAuras || (RENDER.supportAuras = {});
    const extent = radius + 2, size = extent * 2;
    if (!auras[tid] && enemies.some(e => e.tid === tid)) {
      const sprite = auras[tid] = makeCanvas(size * 2, size * 2);
      const sc = sprite.getContext('2d');
      sc.scale(2, 2);
      sc.strokeStyle = color;
      sc.setLineDash([3, 5]);
      sc.lineCap = 'round';
      sc.beginPath(); sc.arc(extent, extent, radius, 0, TAU); sc.stroke();
    }
    for (const e of enemies) if (e.tid === tid) c.drawImage(auras[tid], e.x - extent, e.y - extent, size, size);
    return;
  }
  c.setLineDash([3, 5]);
  c.strokeStyle = color; c.beginPath();
  for (const e of enemies) if (e.tid === tid) { c.moveTo(e.x + radius, e.y); c.arc(e.x, e.y, radius, 0, TAU); }
  c.stroke(); c.setLineDash([]);
}

function drawEnemies(c, z, e0, f0, allyBadges) {
  const t = G.time;
  const markSlowTargets = G.slowField?.rank === 5 || P.parts.back.variant === 'afterimage';
  const cascadeMarks = G.cascade?.until > t ? G.cascade.marks : null;
  const det = RENDER.det || (RENDER.det = []), vis = RENDER.vis || (RENDER.vis = []);
  det.length = 0; vis.length = 0;
  tickEnemySprites();
  for (const e of G.enemies) if (e.alive && onScreen(e, e.boss ? 170 : 90)) vis.push(e);
  for (const e of G.hacked) if (e.alive && onScreen(e, 90)) vis.push(e);
  const decoy = G.decoy;
  const showDecoy = decoy && t < (decoy.blastAt ?? decoy.until) && onScreen(decoy, 50);
  if (showDecoy) vis.push({ y: decoy.y, dz: (c, z, e0, f0) => drawDecoy(c, decoy, z, e0, f0) });
  worldDrawables(vis);
  // дальние (выше на экране) — раньше: машины правильно заслоняют друг друга
  vis.sort((a, b) => a.y - b.y);
  worldT(c);
  if (showDecoy) drawDecoyShadow(c, decoy);
  for (const e of vis) { if (e.dz) continue; if (e.boss) drawBossShadow(c, e); else if (!e.parent && e.T.ai !== 'node') drawEnemyShadow(c, e); }
  for (const ally of G.hacked) if (ally.alive && onScreen(ally, 20)) drawHackerFootprint(c, ally);
  let live = 0;
  for (const e of vis) {
    if (e.dz) { e.dz(c, z, e0, f0); continue; }
    if (e.hackRank) { allyBadges.push(drawHackedAlly3D(c, e, z, e0, f0, t)); continue; }
    if (e.boss) drawBoss3D(c, e, z, e0, f0, t);
    else if (e.parent) drawSeg3D(c, e, z, e0, f0, t);
    else if (e.T.ai === 'node') drawNode3D(c, e, z, e0, f0, t);
    else if (e.elite && live++ < 6) drawElite3D(c, e, z, e0, f0, t);
    else drawEnemySprite(c, e, z, e0, f0, t);
    const cascadeDepth = cascadeMarks?.get(e);
    if (cascadeDepth !== undefined) drawCascadeMark(c, e, cascadeDepth);
    const bait = e.hackBait && !decoyTarget(e) ? hackerBait(e) : null;
    if (bait) drawHackerCommandMark(c, e, bait.hackColor);
    if (e.boss || e.parent) continue;
    if (e.t < 0.4 || e.tid === 'kami' || e.tid === 'charger' || e.tid === 'nest' || e.shp > 0 || e.shieldT > 0 || e.st.markT > 0 || e.elite || e.tid === 'shielder' || e.tid === 'medic' || (e.tid === 'eater' && e.ate)) det.push(e);
  }
  worldT(c);
  drawWrecks(c, z, e0, f0);
  for (const e of vis) {
    if (e.dz || e.hackRank || e.boss || e.parent) continue;
    const marked = markSlowTargets && slowFieldCrit(e) > 0;
    if (marked || e.st.freezeT > 0 || e.st.stunT > 0 || e.st.frost >= 24) drawEnemyControlStatus(c, e, marked);
  }
  worldT(c);
  if (!det.length) return;
  const Pl = G.sector.pal;
  c.lineCap = 'round';
  c.strokeStyle = rgba(Pl.enemy, 0.7); c.lineWidth = 1; c.beginPath();
  for (const e of det) if (e.t < 0.4) { const q = e.t / 0.4, r = e.r * (2.6 - q * 1.4), gy = e.y + eGround(e), ry = RENDER.k < 1 ? r : r * 0.5; c.moveTo(e.x + r, gy); c.ellipse(e.x, gy, r, ry, 0, 0, TAU * (0.3 + q * 0.7)); }
  c.stroke();
  c.strokeStyle = 'rgba(167,123,255,0.4)'; c.lineWidth = 1; c.beginPath();
  for (const e of det) if (e.shieldT > 0) { c.moveTo(e.x + e.r + 4, e.y); c.arc(e.x, e.y, e.r + 4, 0, TAU); }
  c.stroke();
  drawSupportAura(c, det, 'shielder', 95, 'rgba(167,123,255,0.14)');
  drawSupportAura(c, det, 'medic', 120, 'rgba(93,255,155,0.14)');
  for (const e of det) {
    if (e.tid === 'kami' && e.ai.fuse !== undefined) {
      if (Math.sin(t * 50) > 0) glow(c, e.x, e.y, 26, '#ff3b3b', 0.9);
      c.strokeStyle = 'rgba(255,59,59,0.55)'; c.lineWidth = 1; c.setLineDash([4, 4]); c.beginPath(); c.arc(e.x, e.y, 54, 0, TAU); c.stroke(); c.setLineDash([]);
    }
    if (e.tid === 'charger' && e.ai.s === 'wind') {
      const q = 1 - e.ai.t / 0.7, ex = e.x + Math.cos(e.ai.ang) * 230, ey = e.y + Math.sin(e.ai.ang) * 230;
      c.strokeStyle = rgba('#ff4d5e', 0.04 + q * 0.06); c.lineWidth = e.r;
      c.beginPath(); c.moveTo(e.x, e.y); c.lineTo(ex, ey); c.stroke();
      c.strokeStyle = rgba('#ff4d5e', 0.35 + q * 0.4); c.lineWidth = 1; c.setLineDash([6, 5]); c.stroke(); c.setLineDash([]);
      c.beginPath(); c.moveTo(ex - Math.cos(e.ai.ang - 0.5) * 9, ey - Math.sin(e.ai.ang - 0.5) * 9); c.lineTo(ex, ey); c.lineTo(ex - Math.cos(e.ai.ang + 0.5) * 9, ey - Math.sin(e.ai.ang + 0.5) * 9); c.stroke();
    }
    if (e.tid === 'eater' && e.ate) { const q = Math.min(1, e.ate / 40); glow(c, e.x, e.y, e.r * (0.6 + q * 0.6), '#b38bff', 0.5 + q * 0.5); }
    if (e.st.markT > 0) { c.strokeStyle = 'rgba(255,77,94,0.85)'; c.lineWidth = 1; c.beginPath(); for (let i = 0; i < 4; i++) { const a = i * Math.PI / 2 + t * 2; c.moveTo(e.x + Math.cos(a) * (e.r + 3), e.y + Math.sin(a) * (e.r + 3)); c.lineTo(e.x + Math.cos(a) * (e.r + 9), e.y + Math.sin(a) * (e.r + 9)); } c.stroke(); }
    if (e.shp > 0) { drawVariantShield(c, e); worldT(c); }
    if (e.tid === 'nest') {
      const w = 64, q = clamp(e.hp / e.maxHp, 0, 1), mat = e.ai.mature;
      uprightAt(c, e.x, e.y - eTop(e));
      c.fillStyle = 'rgba(0,0,0,0.7)'; c.fillRect(-w / 2, -12, w, 5);
      c.fillStyle = mat ? '#ffd36b' : '#ff3b5c'; c.fillRect(-w / 2, -12, w * q, 5);
      c.font = '700 7px "JetBrains Mono", monospace'; c.textAlign = 'center'; c.textBaseline = 'bottom'; c.fillStyle = mat ? 'rgba(255,211,107,0.95)' : 'rgba(255,120,140,0.95)';
      c.fillText(mat ? 'ГНЕЗДО · ЗРЕЛОЕ' : 'ГНЕЗДО РОЯ', 0, -14); c.textAlign = 'left';
      worldT(c);
    }
    if (e.elite) {
      // полоса прочности и табличка свойства — вертикальные, без сжатия пола
      const w = e.r * 2.4, q = clamp(e.hp / e.maxHp, 0, 1);
      uprightAt(c, e.x, e.y - eTop(e));
      c.fillStyle = 'rgba(0,0,0,0.7)'; c.fillRect(-w / 2, -10, w, 4);
      c.fillStyle = '#ffd36b'; c.fillRect(-w / 2, -10, w * q, 4);
      if (e.armored) { c.fillStyle = '#9fdcff'; c.fillRect(-w / 2, -5, w * clamp((e.hp - e.maxHp * ELITE_ARMOR_AT) / (e.maxHp * (1 - ELITE_ARMOR_AT)), 0, 1), 2); }
      if (e.affix) { c.font = '700 7px "JetBrains Mono", monospace'; c.textAlign = 'center'; c.textBaseline = 'bottom'; c.fillStyle = 'rgba(255,211,107,0.95)'; c.fillText(ELITE_AFFIX[e.affix].name.toUpperCase() + ' · ' + e.T.name.toUpperCase(), 0, -12); c.textAlign = 'left'; }
      worldT(c);
    }
  }
  c.lineCap = 'butt';
}

const DECOY_MESHES = [];
function decoyMesh(rank) {
  if (DECOY_MESHES[rank]) return DECOY_MESHES[rank];
  const m = new Mesh(); m.zc = 0; m.rz(Math.PI - 0.22);
  const w = 14 + (rank - 3) * 2;
  if (rank === 3) {
    m.box(-w - 1.5, -5.9, 0, w + 1.5, 5.9, 3, 'd');
  } else {
    for (const s of [-1, 1]) {
      const x = s * (w - 1.5);
      m.prism([[-7.8, 0], [5.2, 0], [8.7, 1.7], [7.2, 3.2], [-7.8, 3.2]],
        x - 4.7, x + 4.7, 'x', 'd');
    }
  }
  m.prism([[-w, 2.8], [w, 2.8], [w, 6.7], [w - 2.3, 9.2], [-w + 2.3, 9.2], [-w, 6.7]],
    -5.7, 5.7, 'y', 'm');
  m.box(-w + 3, -4.1, 8.9, w - 3, 3.4, 10.2, 'l');
  const windows = [];
  for (const x of rank === 5 ? [-6.1, 6.1] : [0]) {
    const h = rank === 4 ? 7.1 : rank === 5 ? 4.4 : 5.3;
    m.box(x - h - 0.8, 2.4, 6.3, x + h + 0.8, 6.35, 9.8, 'd');
    const face = m.box(x - h, 3.2, 7.05, x + h, 6.39, 9.83, 'a');
    windows.push(face[3], face[5]);
  }
  let signal = null;
  if (rank === 5) {
    m.box(-3.1, -4.55, 9.9, 3.1, -0.3, 11.1, 'd');
    signal = m.box(-1.9, -3.9, 11, 1.9, -0.9, 13, 'a');
  }
  return (DECOY_MESHES[rank] = { m, windows, signal });
}

function drawDecoyShadow(c, d) {
  const rx = 21 + (d.rank - 3) * 2.8, ry = rx * 0.56;
  c.drawImage(shadowBlob(), d.x - rx, d.y - ry, rx * 2, ry * 2);
}

function drawDecoy(c, d, z, e0, f0) {
  const view = enemyView(), { m, windows, signal } = decoyMesh(d.rank);
  const live = G.time >= d.activeAt, primed = d.blastAt != null, quiet = reduceGameMotion();
  let color = mixHex('#303347', DECOY_COLOR, 0.28);
  if (primed) color = mixHex(DECOY_COLOR, '#ffffff', 0.48);
  else if (live) color = quiet ? DECOY_COLOR : mixHex(DECOY_COLOR, '#fff3fa', 0.1 + Math.sin((G.time - d.activeAt) * TAU * 1.3) * 0.1);
  for (const face of windows) face.signalColor = color;
  if (signal) signal[3].signalColor = signal[5].signalColor = primed ? '#fff4fb' : color;
  const pitch = VIEW_PITCH[view], cp = Math.cos(pitch);
  const lift = quiet ? 0 : 10 * (1 - ease.outCubic(clamp((G.time - d.start) / DECOY_LAND_TIME, 0, 1)));
  const y = d.y - upY(lift * cp);
  drawMeshAt(c, m, vpal(DECOY_COLOR, true), d.x, y, z, e0, f0, view);

  if (G.time - (d.hitAt ?? -Infinity) < 0.65) {
    let top = Infinity;
    const sn = Math.sin(pitch), dpr = VIEW.dpr, width = 19;
    for (const v of m.V) top = Math.min(top, -v[1] * sn - v[2] * cp);
    c.save();
    c.setTransform(dpr, 0, 0, dpr, d.x * z + e0, (y * RENDER.k + top) * z + f0);
    c.fillStyle = '#170f1c'; c.fillRect(-width / 2 - 2, -10, width + 4, 6);
    c.fillStyle = '#5f364b'; c.fillRect(-width / 2, -8, width, 2);
    c.fillStyle = DECOY_COLOR; c.fillRect(-width / 2, -8, width * clamp(d.hp / d.maxHp, 0, 1), 2);
    c.restore();
  }
}

function drawDecoyBlast(c) {
  const d = G.decoy;
  if (d?.blastAt == null || G.time >= d.blastAt || !onScreen(d, d.blast + 12)) return;
  const { x, y, blast: r } = d, px = VIEW.dpr / RENDER.z;
  c.save();
  c.beginPath(); c.arc(x, y, r, 0, TAU);
  c.fillStyle = rgba(DECOY_COLOR, 0.079); c.fill();
  c.strokeStyle = 'rgba(25,10,22,0.85)'; c.lineWidth = 3.8 * px; c.stroke();
  c.strokeStyle = DECOY_COLOR; c.lineWidth = 1.55 * px; c.stroke();
  c.beginPath();
  for (const a of [0, Math.PI / 2, Math.PI, -Math.PI / 2]) {
    const dx = Math.cos(a), dy = Math.sin(a), bx = x + dx * (r - 8 * px), by = y + dy * (r - 8 * px);
    c.moveTo(bx + dy * 4 * px, by - dx * 4 * px);
    c.lineTo(bx - dx * 3.5 * px, by - dy * 3.5 * px);
    c.lineTo(bx - dy * 4 * px, by + dx * 4 * px);
  }
  c.lineJoin = 'round'; c.strokeStyle = rgba(DECOY_COLOR, 0.85); c.lineWidth = 1.6 * px; c.stroke();
  c.restore();
}

function drawSlowField(c) {
  const field = G.slowField;
  if (!field || field.until <= G.time || !onScreen(field, field.r + 12)) return;
  const { x, y, r, rank } = field, px = VIEW.dpr / RENDER.z;
  const reinforced = rank === 5 || field.carry > 0;
  const armed = slowFieldArmed(field);
  c.save();
  c.beginPath(); c.arc(x, y, r, 0, TAU);
  c.fillStyle = rgba(SLOW_FIELD_COLOR, armed ? 0.077 : 0.052); c.fill();
  c.strokeStyle = 'rgba(16,11,27,0.73)'; c.lineWidth = 3.4 * px; c.stroke();
  c.strokeStyle = rgba(SLOW_FIELD_COLOR, armed ? 0.94 : 0.72);
  c.lineWidth = (armed ? 1.75 : 1.2) * px; c.stroke();
  if (reinforced) {
    // Short chords give the reinforced rim a second layer inside the true radius.
    const inset = Math.max(0, r - 6 * px);
    c.beginPath();
    for (let i = 0; i < 8; i++) {
      const angle = i * TAU / 8;
      c.moveTo(x + inset * Math.cos(angle - 0.16), y + inset * Math.sin(angle - 0.16));
      c.lineTo(x + inset * Math.cos(angle + 0.16), y + inset * Math.sin(angle + 0.16));
    }
    c.strokeStyle = rgba(SLOW_FIELD_COLOR, armed ? 0.76 : 0.23); c.lineWidth = 1.3 * px; c.stroke();
  }
  c.restore();
}

function drawStabilizerPatch(c) {
  const patch = G.stabilizerPatch;
  if (!patch || patch.until <= G.time || !onScreen(patch, patch.r + 12)) return;
  const { x, y, r } = patch, { color } = STABILIZER_PATCH, pixel = VIEW.dpr / RENDER.z;
  c.save();
  c.beginPath(); c.arc(x, y, r, 0, TAU);
  c.fillStyle = rgba(color, 0.075); c.fill();
  c.setLineDash([6 * pixel, 4 * pixel]);
  c.strokeStyle = '#0e2225'; c.lineWidth = 3.4 * pixel; c.stroke();
  c.strokeStyle = rgba(color, 0.82); c.lineWidth = 1.45 * pixel; c.stroke();
  c.restore();
}

function drawEnemyControlStatus(c, e, marked) {
  const { freezeT, stunT, frost } = e.st, dpr = VIEW.dpr;
  const controlled = freezeT > 0 || stunT > 0 || frost >= 24;
  c.save();
  c.setTransform(dpr, 0, 0, dpr, e.x * RENDER.z + RENDER.e0, (e.y - eTop(e)) * RENDER.z * RENDER.k + RENDER.f0 - (e.elite ? 22 : 0) * dpr);
  c.lineJoin = c.lineCap = 'round';
  if (freezeT > 0) {
    c.beginPath(); c.moveTo(-7.3, -5); c.lineTo(0, -11.2); c.lineTo(7.3, -5); c.lineTo(0, 0.6); c.closePath();
    c.strokeStyle = '#0a2437'; c.lineWidth = 3.5; c.stroke();
    c.fillStyle = '#205a71'; c.fill();
    c.strokeStyle = '#a9efff'; c.lineWidth = 1.40; c.stroke();
    c.beginPath(); c.moveTo(0, -9); c.lineTo(0, -1.6);
    c.moveTo(-3.2, -6.9); c.lineTo(3.2, -3.2);
    c.moveTo(-3.2, -3.2); c.lineTo(3.2, -6.9); c.stroke();
  } else if (stunT > 0) {
    c.fillStyle = '#201917'; c.fillRect(-7, -10, 14, 11);
    c.fillStyle = INTERRUPT_COLOR;
    c.fillRect(-4.3, -8.7, 3.1, 7.7); c.fillRect(1.2, -8.7, 3.1, 7.7);
  } else if (controlled) {
    c.fillStyle = '#0c2032'; c.fillRect(-7, -7, 14, 6);
    c.fillStyle = '#2c5365'; c.fillRect(-5.5, -5.3, 11, 2.6);
    c.fillStyle = '#9de9ff'; c.fillRect(-5.5, -5.3, 11 * clamp(frost / 100, 0, 1), 2.6);
  }
  if (marked) {
    const half = clamp(e.r * RENDER.z / dpr * 0.62, controlled ? 10 : 6, 13);
    c.beginPath();
    for (const side of [-1, 1]) {
      c.moveTo(side * (half + 3), -9); c.lineTo(side * half, -5.5); c.lineTo(side * (half + 3), -2);
    }
    c.strokeStyle = '#150e25'; c.lineWidth = 4; c.stroke();
    c.strokeStyle = SLOW_FIELD_COLOR; c.lineWidth = 1.65; c.stroke();
    if (!G.slowField || !targetInSlowField(e, G.slowField)) {
      c.beginPath(); c.moveTo(half + 2.5, -6.7); c.lineTo(half + 5.2, -5.5); c.lineTo(half + 2.5, -4.3); c.closePath();
      c.fillStyle = SLOW_FIELD_COLOR; c.fill();
    }
  }
  c.restore();
}

function drawHackerFootprint(c, ally) {
  const px = VIEW.dpr / RENDER.z, r = ally.r + 4 * px;
  const { x, y } = ally;
  c.save(); c.lineJoin = c.lineCap = 'round';
  c.beginPath();
  for (const side of [-1, 1]) {
    c.moveTo(x + side * r * 0.56, y - 0.55 * r);
    c.lineTo(x + side * r, y - 0.25 * r);
    c.lineTo(x + side * r, y + 0.25 * r);
    c.lineTo(x + side * r * 0.56, y + 0.55 * r);
  }
  c.strokeStyle = '#102623'; c.lineWidth = 4 * px; c.stroke();
  c.strokeStyle = rgba(HACKER_ALLY_MARK, 0.86); c.lineWidth = 1.55 * px; c.stroke();
  c.restore();
}

function drawHackerCommandMark(c, e, color) {
  const dpr = VIEW.dpr;
  c.save();
  c.setTransform(dpr, 0, 0, dpr, e.x * RENDER.z + RENDER.e0, (e.y - eTop(e)) * RENDER.z * RENDER.k + RENDER.f0);
  c.beginPath();
  for (const side of [-1, 1]) {
    c.moveTo(side * 3, -23); c.lineTo(side * 7, -23); c.lineTo(side * 7, -19);
    c.moveTo(side * 5, -17); c.lineTo(0, -13);
  }
  c.lineJoin = c.lineCap = 'round';
  c.strokeStyle = '#10212b'; c.lineWidth = 3.7; c.stroke();
  c.strokeStyle = color; c.lineWidth = 1.55; c.stroke();
  c.restore();
}

function drawCascadeMark(c, e, depth) {
  const dpr = VIEW.dpr;
  c.save();
  c.setTransform(dpr, 0, 0, dpr, e.x * RENDER.z + RENDER.e0, (e.y - eTop(e)) * RENDER.z * RENDER.k + RENDER.f0);
  c.beginPath(); c.moveTo(0, -17); c.lineTo(4, -13); c.lineTo(0, -9); c.lineTo(-4, -13); c.closePath();
  c.fillStyle = depth === 0 ? '#131d13' : rgba(CASCADE_COLOR, depth === 1 ? 0.62 : 0.92);
  c.fill();
  if (depth === 2) {
    c.moveTo(-9, -13); c.lineTo(-6, -13); c.moveTo(6, -13); c.lineTo(9, -13);
  }
  c.lineCap = c.lineJoin = 'round';
  c.strokeStyle = '#111a0d'; c.lineWidth = 3.6; c.stroke();
  c.strokeStyle = CASCADE_COLOR; c.lineWidth = 1.35; c.stroke();
  c.restore();
}

function drawCascadeEchoes(c, kind) {
  if (!G.cascadeEcho?.length) return;
  const px = VIEW.dpr / RENDER.z, quiet = reduceGameMotion();
  c.save(); c.lineCap = 'round';
  for (const echo of G.cascadeEcho) {
    if (echo.kind !== kind || G.time < echo.start || G.time >= echo.until) continue;
    const q = (G.time - echo.start) / (echo.until - echo.start);
    const alpha = quiet ? 0.9 : 1 - 0.68 * q;
    const { x, y } = echo;
    if (kind === 'link') {
      const dx = echo.tx - x, dy = echo.ty - y;
      c.beginPath(); c.moveTo(x, y); c.lineTo(echo.tx, echo.ty);
      c.strokeStyle = 'rgba(14,21,11,0.82)'; c.lineWidth = 3.6 * px; c.stroke();
      c.strokeStyle = rgba(CASCADE_COLOR, 0.7 * alpha); c.lineWidth = 1.25 * px; c.stroke();
      const nose = quiet ? 0.66 : 0.28 + 0.72 * q;
      const tail = nose - 0.27;
      c.beginPath(); c.moveTo(x + dx * tail, y + dy * tail); c.lineTo(x + dx * nose, y + dy * nose);
      c.strokeStyle = rgba('#f3ffda', alpha); c.lineWidth = 2.7 * px; c.stroke();
    } else {
      c.beginPath();
      for (let i = 0; i < 4; i++) {
        const a = i * TAU / 4, start = a + 0.10;
        c.moveTo(x + Math.cos(start) * echo.r, y + Math.sin(start) * echo.r);
        c.arc(x, y, echo.r, start, a + TAU / 4 - 0.10);
      }
      c.strokeStyle = 'rgba(14,21,11,0.83)'; c.lineWidth = 3.6 * px; c.stroke();
      c.strokeStyle = rgba(CASCADE_COLOR, alpha); c.lineWidth = 1.5 * px; c.stroke();
    }
  }
  c.restore();
}

function drawInterruptPulse(c) {
  const pulse = G.interruptPulse;
  if (!pulse || pulse.until <= G.time || !onScreen(pulse, pulse.r + 12)) return;
  const { x, y, r, angle, half, dash } = pulse;
  const px = VIEW.dpr / RENDER.z, from = angle - half, to = angle + half;
  const fade = reduceGameMotion() ? 1 : 0.52 + 0.48 * clamp((pulse.until - G.time) / 0.16, 0, 1);

  c.save();
  c.beginPath(); c.moveTo(x, y); c.arc(x, y, r, from, to); c.closePath();
  c.fillStyle = rgba(INTERRUPT_COLOR, 0.08 * fade); c.fill();

  c.beginPath(); c.arc(x, y, r, from, to);
  const tick = Math.min(r * 0.28, 12 * px);
  for (const edge of [from, to]) {
    const dx = Math.cos(edge), dy = Math.sin(edge);
    c.moveTo(x + dx * (r - tick), y + dy * (r - tick));
    c.lineTo(x + dx * r, y + dy * r);
  }
  c.lineCap = c.lineJoin = 'round';
  c.strokeStyle = 'rgba(21,17,13,0.84)'; c.lineWidth = 4 * px; c.stroke();
  c.strokeStyle = rgba(INTERRUPT_COLOR, 0.94 * fade); c.lineWidth = 1.8 * px; c.stroke();

  if (dash) {
    c.beginPath(); c.arc(x, y, Math.max(0, r - 6 * px), angle - half * 0.76, angle + half * 0.76);
    c.strokeStyle = rgba(INTERRUPT_COLOR, 0.73 * fade); c.lineWidth = 1.5 * px; c.stroke();
  }
  c.restore();
}

function drawShovePulse(c) {
  const pulse = G.shovePulse;
  if (!pulse || pulse.until <= G.time) return;
  const { x, y, r, angle, half, rank, impact } = pulse;
  const px = VIEW.dpr / RENDER.z;
  const fade = reduceGameMotion() ? 1 : 0.5 + 0.5 * clamp((pulse.until - G.time) / 0.15, 0, 1);
  c.save();
  c.lineCap = c.lineJoin = 'round';
  if (onScreen(pulse, r + 12 * px)) {
    const from = angle - half, to = angle + half;
    c.beginPath();
    c.arc(x, y, r, from, to);
    c.arc(x, y, Math.max(0, r - 7 * px), to, from, true);
    c.closePath();
    c.fillStyle = rgba(SHOVE_COLOR, 0.16 * fade); c.fill();

    c.beginPath(); c.arc(x, y, r, from, to);
    // Separated chevrons face away from the robot. The solid arc is the range boundary.
    for (const offset of [-0.58, 0, 0.58]) {
      const a = angle + half * offset, dx = Math.cos(a), dy = Math.sin(a);
      const bx = x + dx * (r + 4 * px), by = y + dy * (r + 4 * px);
      c.moveTo(bx + dy * 3.5 * px, by - dx * 3.5 * px);
      c.lineTo(bx + dx * 4.5 * px, by + dy * 4.5 * px);
      c.lineTo(bx - dy * 3.5 * px, by + dx * 3.5 * px);
    }
    c.strokeStyle = 'rgba(7,23,31,0.86)'; c.lineWidth = 4 * px; c.stroke();
    c.strokeStyle = rgba(SHOVE_COLOR, 0.95 * fade); c.lineWidth = 1.65 * px; c.stroke();
  }
  if (rank === 5 && impact && onScreen(impact, 30 * px)) {
    c.translate(impact.x, impact.y); c.rotate(impact.angle); c.scale(px, px);
    // The outer strokes stay visible beside the colliding machines.
    c.beginPath(); c.moveTo(-4, 0); c.lineTo(0, -5); c.lineTo(4, 0); c.lineTo(0, 5); c.closePath();
    for (const side of [-1, 1]) {
      c.moveTo(-8, side * 10); c.lineTo(-14, side * 16);
      c.moveTo(10, side * 12); c.lineTo(17, side * 19);
    }
    c.strokeStyle = 'rgba(7,23,31,0.9)'; c.lineWidth = 4; c.stroke();
    c.strokeStyle = rgba(SHOVE_COLOR, 0.72 + 0.27 * fade); c.lineWidth = 1.65; c.stroke();
  }
  c.restore();
}

const THREAT_WARNING = '#ffd08a', THREAT_IMPACT = '#ffae98', THREAT_WATER = '#a4f5ef';
const THREAT_OPENING = '#a6ffbf', LEADER_MARK = '#ffe4a7';

function strokeCombatCue(c, color, pixel, width) {
  c.strokeStyle = '#141321'; c.lineWidth = (width + 2.2) * pixel; c.stroke();
  c.strokeStyle = color; c.lineWidth = width * pixel; c.stroke();
}

function drawThreatLane(c, lane, foreground, { active = false, directed = false, swept = false, water = false, color, solid = false, offset = 0, progress = 0 } = {}) {
  const { x, y, ang, len, w } = lane;
  if (!onScreen(lane, len + w + Math.abs(offset))) return;
  const pixel = VIEW.dpr / RENDER.z, half = w / 2;
  const edge = color ?? (active ? (water ? THREAT_WATER : THREAT_IMPACT) : THREAT_WARNING);
  c.save(); c.translate(x, y); c.rotate(ang); c.translate(0, offset);
  c.beginPath();
  if (swept) {
    c.moveTo(0, -half); c.lineTo(len, -half);
    c.arc(len, 0, half, -Math.PI / 2, Math.PI / 2);
    c.lineTo(0, half); c.arc(0, 0, half, Math.PI / 2, Math.PI * 1.5);
    c.closePath();
  } else c.rect(0, -half, len, w);
  if (foreground) {
    c.lineJoin = 'round';
    if (!active) c.setLineDash([6 * pixel, 4 * pixel]);
    strokeCombatCue(c, edge, pixel, active ? 2 : 1.65);
    c.setLineDash([]);
    if (solid && active) {
      c.beginPath();
      for (let x = 10 * pixel; x < len - 10 * pixel; x += 18 * pixel) {
        c.moveTo(x - 5 * pixel, half - 2 * pixel); c.lineTo(x + 5 * pixel, -half + 2 * pixel);
      }
      c.strokeStyle = rgba(edge, 0.62); c.lineWidth = 1.35 * pixel; c.stroke();
    }
    if (directed && len > 28 * pixel) {
      const arrow = Math.min(7 * pixel, half * 0.35);
      c.beginPath();
      for (let lead = 22 * pixel; lead < len - 10 * pixel; lead += 48 * pixel) {
        if (active) { c.moveTo(lead - arrow, 0); c.lineTo(lead + arrow, 0); }
        else { c.moveTo(lead - arrow, -arrow); c.lineTo(lead, 0); c.lineTo(lead - arrow, arrow); }
      }
      strokeCombatCue(c, edge, pixel, 1.4);
    }
  } else {
    c.fillStyle = rgba(color ?? (active ? (water ? '#6fd9e8' : '#ef6456') : '#ff9c52'), (active ? 0.22 : 0.10) + 0.09 * progress);
    c.fill();
  }
  c.restore();
}

function traceHammerFractures(c, x, y, radius) {
  for (let i = 0; i < 5; i++) {
    const angle = 0.17 + i * TAU / 5;
    const point = (reach, offset = 0) => [x + Math.cos(angle + offset) * radius * reach,
      y + Math.sin(angle + offset) * radius * reach];
    c.moveTo(...point(0.13));
    c.lineTo(...point(0.36, 0.24));
    c.lineTo(...point(0.55, -0.07));
    c.lineTo(...point(i % 2 ? 0.68 : 0.82));
    c.moveTo(...point(0.55, -0.07));
    c.lineTo(...point(0.68, -0.31));
    c.lineTo(...point(0.76, -0.22));
  }
}

function drawWarningCircle(c, w, foreground, quiet, active = false) {
  if (!onScreen(w, w.r)) return;
  const duration = w.warning ?? w.dur;
  const progress = quiet ? 0.5 : clamp(w.t / duration, 0, 1);
  const color = w.color ?? (w.kind === 'hammerSlam' ? hammerAccent(w.owner) : active ? THREAT_IMPACT : w.ally ? '#8fedff' : THREAT_WARNING);
  const pixel = VIEW.dpr / RENDER.z;
  c.save();
  c.beginPath(); c.arc(w.x, w.y, w.r, 0, TAU);
  if (foreground) {
    if (!active) c.setLineDash([5 * pixel, 4 * pixel]);
    strokeCombatCue(c, color, pixel, active ? 2 : 1.6);
  } else {
    const fracture = w.kind === 'hammerSlam' && active;
    c.fillStyle = rgba(color, fracture ? 0.14 : active ? 0.23 : 0.08 + 0.10 * progress); c.fill();
    if (fracture) {
      c.beginPath(); traceHammerFractures(c, w.x, w.y, w.r);
      strokeCombatCue(c, color, pixel, quiet ? 1.35 : 1.85);
    } else if (!quiet && !active) {
      c.fillStyle = rgba(color, 0.12);
      c.beginPath(); c.arc(w.x, w.y, w.r * progress, 0, TAU); c.fill();
    }
  }
  c.restore();
}

function drawHammerBay(c, w, foreground, quiet) {
  if (!onScreen(w, w.r + 10)) return;
  const color = hammerAccent(w.owner), px = VIEW.dpr / RENDER.z;
  c.save(); c.translate(w.x, w.y);
  c.beginPath();
  for (let i = 0; i < 6; i++) {
    const angle = TAU * i / 6;
    c.lineTo(Math.cos(angle) * w.r, Math.sin(angle) * w.r);
  }
  c.closePath();
  if (foreground) {
    strokeCombatCue(c, color, px, 1.65);
    c.beginPath(); c.moveTo(-6 * px, -4 * px); c.lineTo(0, 3 * px); c.lineTo(6 * px, -4 * px);
    strokeCombatCue(c, color, px, 1.55);
  } else {
    c.fillStyle = rgba(color, quiet ? 0.13 : 0.08 + 0.14 * clamp(w.t / w.dur, 0, 1));
    c.fill();
  }
  c.restore();
}

function drawHammerBrake(c, e, lane) {
  const end = lane.len + e.r, px = VIEW.dpr / RENDER.z;
  c.save(); c.translate(lane.x, lane.y); c.rotate(lane.ang);
  c.beginPath(); c.moveTo(end, -12 * px); c.lineTo(end, 12 * px);
  c.moveTo(end - 4 * px, -8 * px); c.lineTo(end - 4 * px, 8 * px);
  strokeCombatCue(c, THREAT_WARNING, px, 1.55);
  c.restore();
}

function drawSluiceThreat(c, flow, foreground, quiet) {
  const active = flow.t >= flow.warning;
  const sincePulse = flow.t - flow.warning - Math.max(0, flow.nextPulse - 1) * SLUICE_FLOW.pulseInterval;
  const progress = quiet ? 0.5 : active ? 1 - clamp(sincePulse / 0.17, 0, 1) : flow.t / flow.warning;
  const lane = { x: flow.x, y: flow.y, ang: flow.ang, len: flow.length, w: flow.width };
  for (const side of [-1, 1]) drawThreatLane(c, lane, foreground, { active, directed: true, water: true, offset: side * flow.portOffset, progress });
  if (!foreground || !onScreen(flow, flow.length)) return;
  const pixel = VIEW.dpr / RENDER.z;
  c.save(); c.translate(flow.x, flow.y); c.rotate(flow.ang);
  c.setLineDash([3 * pixel, 9 * pixel]);
  c.beginPath(); c.moveTo(6 * pixel, 0); c.lineTo(flow.length - 6 * pixel, 0);
  strokeCombatCue(c, '#e2eee8', pixel, 1);
  c.restore();
}

function drawHiveHatchCue(c, e, pixel) {
  if (!onScreen(e, e.r * 2)) return;
  const r = HIVE_HATCH.radius * bossSc(e);
  c.save(); c.translate(e.x, e.y);
  c.beginPath();
  for (let i = 0; i < 6; i++) {
    const ang = Math.PI - (e.rot || 0) - i * TAU / 6;
    const x = Math.cos(ang), y = Math.sin(ang);
    const tip = r + 10 * pixel, back = tip - 6 * pixel;
    c.moveTo(x * back - y * 4 * pixel, y * back + x * 4 * pixel);
    c.lineTo(x * tip, y * tip);
    c.lineTo(x * back + y * 4 * pixel, y * back - x * 4 * pixel);
  }
  strokeCombatCue(c, THREAT_WARNING, pixel, 1.65);
  c.restore();
}

function drawHiveFireCue(c, e, pixel) {
  if (!onScreen(e, e.r * 3)) return;
  const spiral = e.ai.s === 'spiralWind', phase = e.phase || 1;
  const count = spiral ? (phase >= 2 ? 3 : 2) : HIVE_VOLLEY.count[phase - 1];
  const angle = spiral ? (e.ai.ang || 0) + 0.45 : e.ai.volleyAngle;
  const inner = e.r * 1.15, outer = inner + (spiral ? 24 : 9) * pixel;
  c.save(); c.translate(e.x, e.y);
  c.beginPath();
  for (let i = 0; i < count; i++) {
    const a = angle + i * TAU / count, x = Math.cos(a), y = Math.sin(a);
    c.moveTo(x * inner, y * inner); c.lineTo(x * outer, y * outer);
  }
  strokeCombatCue(c, THREAT_WARNING, pixel, spiral ? 2 : 1.45);
  c.restore();
}

function drawCampaignThreat(c, attack, foreground, quiet) {
  if (attack.recovering) return;
  const active = attack.fired;
  const progress = quiet ? 0.5 : clamp(attack.t / attack.dur, 0, 1);
  const pixel = VIEW.dpr / RENDER.z;
  for (const shape of attack.shapes) {
    if (shape.node && !shape.node.alive) continue;
    const color = shape.hits === false ? (shape.field?.color ?? '#a5baca') : undefined;
    if (shape.len) {
      drawThreatLane(c, shape, foreground, { active, directed: attack.kind === 'rail' || shape.kind === 'lane', progress, color });
      continue;
    }
    if (attack.kind === 'crater' || shape.kind === 'circle') {
      drawWarningCircle(c, { ...shape, t: attack.t, dur: attack.dur, color }, foreground, quiet, active);
      continue;
    }
    if (!onScreen(shape, shape.r + 16 * pixel)) continue;
    if (shape.kind === 'safe') continue;
    const beacon = attack.kind === 'reinforcements' || shape.kind === 'beacon';
    const edge = beacon ? '#8fedff' : color ?? (active ? THREAT_IMPACT : THREAT_WARNING);
    c.save(); c.beginPath();
    if (beacon) {
      const { x, y, r } = shape;
      c.moveTo(x, y - r); c.lineTo(x + r, y); c.lineTo(x, y + r); c.lineTo(x - r, y); c.closePath();
    } else {
      c.arc(shape.x, shape.y, shape.r, 0, TAU);
      c.moveTo(shape.x + shape.inner, shape.y);
      c.arc(shape.x, shape.y, shape.inner, 0, TAU);
    }
    if (foreground) {
      if (!active) c.setLineDash([6 * pixel, 4 * pixel]);
      strokeCombatCue(c, edge, pixel, active ? 2 : 1.65);
      if (beacon) {
        const { x, y } = shape, tip = 5 * pixel;
        c.setLineDash([]); c.beginPath();
        c.moveTo(x - tip, y - tip); c.lineTo(x, y + tip); c.lineTo(x + tip, y - tip);
        strokeCombatCue(c, edge, pixel, 1.65);
      }
    } else {
      c.fillStyle = rgba(edge, active ? 0.23 : 0.08 + 0.1 * progress);
      c.fill('evenodd');
    }
    c.restore();
  }
  for (const shape of attack.shapes) {
    if (shape.kind === 'safe' && onScreen(shape, shape.r + 8 * pixel)) drawCampaignShelter(c, shape, pixel, foreground);
  }
}

function drawCampaignShelter(c, { x, y, r }, pixel, foreground) {
  c.save(); c.beginPath();
  if (!foreground) {
    c.arc(x, y, r, 0, TAU);
    c.fillStyle = 'rgba(24,60,67,0.87)'; c.fill();
    c.restore(); return;
  }
  for (let i = 0; i < 4; i++) {
    const a = i * Math.PI / 2 + Math.PI / 8;
    c.moveTo(x + Math.cos(a) * r, y + Math.sin(a) * r);
    c.arc(x, y, r, a, a + Math.PI / 4);
  }
  c.moveTo(x - 5 * pixel, y);
  c.lineTo(x - pixel, y + 4 * pixel);
  c.lineTo(x + 6 * pixel, y - 4 * pixel);
  strokeCombatCue(c, '#95f6e5', pixel, 1.7);
  c.restore();
}

function drawCampaignField(c, field, foreground, quiet) {
  const { shape, color, solid, force, left } = field;
  if (shape.node && !shape.node.alive) return;
  const accent = color || '#a7d6ef';
  c.save();
  if (left < 0.24 && !solid) c.globalAlpha *= 0.45 + 0.55 * left / 0.24;
  if (shape.len) {
    drawThreatLane(c, shape, foreground, { active: true, color: accent, solid });
  } else if (onScreen(shape, shape.r)) {
    drawWarningCircle(c, { ...shape, color: accent }, foreground, true, true);
    if (force && foreground) {
      const { x, y, r } = shape, pixel = VIEW.dpr / RENDER.z;
      const mark = r * (quiet ? 0.67 : 0.62 + 0.06 * Math.sin(left * 5));
      const tip = (force > 0 ? -1 : 1) * 7 * pixel;
      c.beginPath();
      for (let i = 0; i < 4; i++) {
        const a = i * Math.PI / 2 + Math.PI / 4, dx = Math.cos(a), dy = Math.sin(a);
        const cx = x + dx * mark, cy = y + dy * mark;
        c.moveTo(cx - dy * 6 * pixel, cy + dx * 6 * pixel);
        c.lineTo(cx + dx * tip, cy + dy * tip);
        c.lineTo(cx + dy * 6 * pixel, cy - dx * 6 * pixel);
      }
      strokeCombatCue(c, accent, pixel, 1.6);
    }
  }
  c.restore();
}

function drawWorldHazardCues(c, quiet) {
  const H = hazDef();
  if (H?.id !== 'press' && H?.id !== 'fence') return;
  const reach = hazardPlayerReach(H);
  for (const h of HZ_LIST) {
    if (h.ph === 0) continue;
    const active = h.ph === 2;
    if (H.id === 'press') {
      if (active && h.u - H.t1 >= PRESS_IMPACT_CUE) continue;
      drawWarningCircle(c, { x: h.x, y: h.y, r: reach, t: h.u - H.t0, dur: H.t1 - H.t0 }, true, quiet, active);
    } else {
      const dx = h.bx - h.ax, dy = h.by - h.ay;
      drawThreatLane(c, { x: h.ax, y: h.ay, ang: Math.atan2(dy, dx), len: Math.hypot(dx, dy), w: 2 * reach },
        true, { active, swept: true });
    }
  }
}

function drawCombatThreats(c, bosses, foreground, quiet) {
  const pixel = VIEW.dpr / RENDER.z;
  for (const w of G.warns) {
    if (w.kind === 'sluice') drawSluiceThreat(c, w, foreground, quiet);
    else if (w.kind === 'c') drawWarningCircle(c, w, foreground, quiet);
    else if (w.kind === 'hammerSlam') drawWarningCircle(c, w, foreground, quiet, w.fired);
    else if (w.kind === 'hammerBay') drawHammerBay(c, w, foreground, quiet);
    else if (w.follow?.bid !== 'hammer' && w.follow?.bid !== 'hive') drawThreatLane(c, w, foreground, { progress: quiet ? 0.5 : clamp(w.t / w.dur, 0, 1) });
  }
  for (const e of bosses) {
    if (e.inv || e.phaseT > 0) continue;
    for (const field of e.campaignFields || []) drawCampaignField(c, field, foreground, quiet);
    if (e.campaignAttack) {
      drawCampaignThreat(c, e.campaignAttack, foreground, quiet);
      const guard = campaignBossGuard(e);
      if (guard && foreground && onScreen(e, e.r * 2)) {
        const heading = e.campaignAttack.heading, r = e.r + 9 * pixel;
        c.save(); c.beginPath(); c.arc(e.x, e.y, r, heading - guard.arc, heading + guard.arc);
        strokeCombatCue(c, '#a7d6ef', pixel, 3.2); c.restore();
      }
      continue;
    }
    const state = e.ai.s;
    if (e.bid === 'hammer' && (state === 'wind' || state === 'charge')) {
      const lane = hammerChargeZone(e);
      const progress = quiet ? 0.5 : state === 'wind' ? clamp(1 - e.ai.t / e.ai.windDuration, 0, 1) : 1;
      drawThreatLane(c, lane, foreground, { active: state === 'charge', directed: true, swept: true, progress });
      if (foreground && e.ai.charge.braked) drawHammerBrake(c, e, lane);
    } else if (e.bid === 'hive' && (state === 'windd' || state === 'dash')) {
      drawThreatLane(c, hiveChargeZone(e), foreground, { active: state === 'dash', directed: true, swept: true });
    } else if (e.bid === 'hive' && foreground) {
      if (state === 'unseal') drawHiveHatchCue(c, e, pixel);
      else if (state === 'spiralWind' || state === 'volleyWind' || state === 'volley') drawHiveFireCue(c, e, pixel);
    } else if (e.bid === 'dockkeeper') {
      const zones = dockkeeperShutters(e);
      if (zones) drawDockShutters(c, zones, { radius: P.r * 0.7, foreground });
    }
  }
  const raid = G.airRaid;
  if (!raid?.leader?.alive || (raid.state !== 'windup' && raid.state !== 'strike')) return;
  const progress = quiet ? 0.5 : clamp(1 - raid.remaining / raid.duration, 0, 1);
  for (const lane of raid.lanes) drawThreatLane(c, lane, foreground, { active: raid.state === 'strike', directed: true, progress });
}

function drawHackerExpiry(c) {
  if (!G.hacked.length) return;
  const { blastLead: lead, blastRadius: r } = HACKER_STAGES[2];
  const px = VIEW.dpr / RENDER.z, quiet = reduceGameMotion();
  c.save();
  for (const e of G.hacked) {
    const left = e.hackUntil - G.time;
    if (!e.alive || e.hackRank !== 5 || left > lead || left <= 0 || !onScreen(e, r + 8)) continue;
    const progress = 1 - left / lead;
    c.beginPath();
    for (const start of [.24, Math.PI + .24]) {
      c.moveTo(e.x + Math.cos(start) * r, e.y + Math.sin(start) * r);
      c.arc(e.x, e.y, r, start, start + Math.PI - .48);
    }
    c.lineWidth = 3.1 * px; c.strokeStyle = rgba('#201c19', 0.9); c.stroke();
    c.lineWidth = 1.45 * px; c.strokeStyle = rgba(HACKER_ALLY_MARK, quiet ? .85 : .59 + .33 * progress); c.stroke();
    c.beginPath();
    for (let i = 0; i < 4; i++) {
      const a = i * TAU / 4, dx = Math.cos(a), dy = Math.sin(a);
      c.moveTo(e.x + dx * (r - 6 * px), e.y + dy * (r - 6 * px));
      c.lineTo(e.x + dx * r, e.y + dy * r);
    }
    c.stroke();
  }
  c.restore();
}

function drawBossOpeningCues(c, bosses) {
  const pixel = VIEW.dpr / RENDER.z;
  for (const e of bosses) {
    const opening = bossOpening(e);
    if (!opening || !onScreen(e, e.r * 2)) continue;
    const x = e.r * BOSS_VIS[e.bid] * 0.9 + 12 * pixel;
    c.save(); uprightAt(c, e.x, e.y);
    c.beginPath();
    for (const side of [-1, 1]) {
      c.moveTo(x * side, -12 * pixel); c.lineTo((x - 6 * pixel) * side, -12 * pixel);
      c.lineTo((x - 6 * pixel) * side, 12 * pixel); c.lineTo(x * side, 12 * pixel);
    }
    strokeCombatCue(c, THREAT_OPENING, pixel, 2);
    const signature = e.campaignAttack?.recovering ? e.campaignAttack : null;
    if (signature || e.bid === 'hammer' || e.bid === 'hive' || e.bid === 'sluice' || e.bid === 'dockkeeper') {
      const progress = signature ? 1 - clamp(signature.t / (signature.opening?.time ?? signature.profile.recovery), 0, 1)
        : clamp(e.ai.t / (e.ai.openingDuration ?? opening.time), 0, 1);
      c.beginPath(); c.moveTo(-15 * pixel, 17 * pixel); c.lineTo((30 * progress - 15) * pixel, 17 * pixel);
      strokeCombatCue(c, THREAT_OPENING, pixel, 2);
    }
    c.restore();
  }
}

function drawAirRaidLeaderCue(c) {
  const raid = G.airRaid, e = raid?.leader;
  if (!e?.alive || e.t < 0.25 || raid.state === 'retreat' || !onScreen(e, 60)) return;
  const pixel = VIEW.dpr / RENDER.z;
  c.save();
  // The floor rim locates the shadow. The chevron singles out the leader among the wing robots.
  c.beginPath();
  for (const offset of [-0.5, Math.PI - 0.5]) {
    const a = raid.ang + offset;
    c.moveTo(e.x + Math.cos(a) * e.r, e.y + Math.sin(a) * e.r);
    c.arc(e.x, e.y, e.r, a, a + 1);
  }
  strokeCombatCue(c, LEADER_MARK, pixel, 1.4);
  uprightAt(c, e.x, e.y - eTop(e) - upY(5 * pixel));
  c.beginPath();
  c.moveTo(-6 * pixel, -5 * pixel); c.lineTo(0, 0); c.lineTo(6 * pixel, -5 * pixel);
  strokeCombatCue(c, LEADER_MARK, pixel, 2);
  c.restore();
}

// паутина Паучихи на полу: лучи и спираль, тают к концу жизни
function drawWebs(c) {
  if (!G.webs || !G.webs.length) return;
  c.save(); c.lineWidth = 1;
  for (const w of G.webs) {
    const a = clamp(w.life / 1.5, 0, 1) * 0.55;
    c.strokeStyle = rgba('#e8ffe0', a); c.beginPath();
    for (let i = 0; i < 8; i++) { const an = w.rot + i * TAU / 8; c.moveTo(w.x, w.y); c.lineTo(w.x + Math.cos(an) * w.r, w.y + Math.sin(an) * w.r); }
    for (let k = 1; k <= 3; k++) { const rr = w.r * k / 3.3; for (let i = 0; i <= 8; i++) { const an = w.rot + i * TAU / 8, x = w.x + Math.cos(an) * rr, y = w.y + Math.sin(an) * rr; i ? c.lineTo(x, y) : c.moveTo(x, y); } }
    c.stroke();
    c.fillStyle = rgba('#c6ff3d', a * 0.12); c.beginPath(); c.arc(w.x, w.y, w.r, 0, TAU); c.fill();
  }
  c.restore();
}
function drawHostileLanding(c, x, y, pixel, web = false) {
  const radius = web ? ARACHNA_WEB_RADIUS : acidHitRadius(SPITTER_SHOT.radius);
  const color = web ? '#eee5fa' : '#e1ffa1';
  if (!onScreen({ x, y }, radius)) return;
  c.setLineDash([6 * pixel, 4 * pixel]);
  c.beginPath(); c.arc(x, y, radius, 0, TAU);
  strokeCombatCue(c, color, pixel, 1.5);
  c.setLineDash([]);
  const arm = (web ? 6 : 4) * pixel;
  c.beginPath();
  if (web) {
    c.moveTo(x - arm, y); c.lineTo(x, y - arm); c.lineTo(x + arm, y); c.lineTo(x, y + arm); c.closePath();
  } else {
    c.moveTo(x - arm, y); c.lineTo(x + arm, y);
    c.moveTo(x, y - arm); c.lineTo(x, y + arm);
  }
  strokeCombatCue(c, color, pixel, 1.2);
}

function drawGroundRangedCues(c) {
  const pixel = VIEW.dpr / RENDER.z;
  c.save();
  for (const e of G.enemies) {
    const target = e.ai.shotTarget;
    if (!e.alive || !target) continue;
    if (e.tid === 'spitter') drawHostileLanding(c, target.x, target.y, pixel);
    if (e.tid !== 'gunner' || !onScreen(e, 95)) continue;
    const { x, y, ang } = groundShotLine(e, target);
    const length = Math.min(75, Math.hypot(target.x - x, target.y - y));
    if (length <= 14 * pixel) continue;
    c.save(); c.translate(x, y); c.rotate(ang);
    c.beginPath(); c.moveTo(5 * pixel, 0); c.lineTo(length, 0);
    c.moveTo(length - 6 * pixel, -4 * pixel); c.lineTo(length, 0); c.lineTo(length - 6 * pixel, 4 * pixel);
    strokeCombatCue(c, '#ffd0ec', pixel, 1.8);
    c.restore();
  }
  for (const b of G.ebullets) if (b.kind === 'glob') drawHostileLanding(c, b.tx, b.ty, pixel, b.web);
  c.restore();
}

// Every stroke is an exposed arc from an actual contact circle. Overlapping
// footprints read as one trail, with no internal seams or filled safe gaps.
function traceTrailBoundary(c, parts, radius) {
  const diameter = radius * 2, overlap = diameter * diameter;
  const cos = Math.cos, sin = Math.sin;
  for (const [i, part] of parts.entries()) {
    const covered = [];
    for (const [j, other] of parts.entries()) {
      if (i === j) continue;
      const dx = other.x - part.x, dy = other.y - part.y, span = dx * dx + dy * dy;
      if (span < 1e-12) {
        if (j < i) { covered.push([0, TAU]); break; }
        continue;
      }
      if (span >= overlap) continue;
      const half = Math.acos(Math.sqrt(span) / diameter);
      const from = (Math.atan2(dy, dx) - half + TAU) % TAU, to = from + half * 2;
      covered.push([from, Math.min(to, TAU)]);
      if (to > TAU) covered.push([0, to - TAU]);
    }
    let cursor = 0;
    function arc(to) {
      if (to - cursor < 1e-6) return;
      c.moveTo(part.x + radius * cos(cursor), part.y + radius * sin(cursor));
      c.arc(part.x, part.y, radius, cursor, to);
    }
    for (const [from, to] of covered.sort((a, b) => a[0] - b[0])) {
      arc(from);
      cursor = Math.max(cursor, to);
    }
    arc(TAU);
  }
}

function drawEnemyGroundFields(c, bosses, foreground) {
  const pixel = VIEW.dpr / RENDER.z, trails = new Map();
  c.save(); c.globalCompositeOperation = 'source-over';
  for (const b of G.ebullets) {
    if (b.kind !== 'fire') continue;
    const radius = b.r + P.r - 4;
    if (!onScreen(b, radius * 3)) continue;
    const key = b.col + '/' + radius;
    if (!trails.has(key)) trails.set(key, { color: b.col, radius, parts: [] });
    trails.get(key).parts.push(b);
  }
  for (const { color, radius, parts } of trails.values()) {
    c.beginPath();
    if (foreground) {
      traceTrailBoundary(c, parts, radius);
      strokeCombatCue(c, color, pixel, 1.5);
    } else {
      for (const b of parts) {
        c.moveTo(b.x + radius, b.y); c.arc(b.x, b.y, radius, 0, TAU);
      }
      c.fillStyle = rgba(color, .12); c.fill();
      c.beginPath();
      for (const b of parts) if (b.hammerTrail) traceHammerFractures(c, b.x, b.y, radius * 0.72);
      strokeCombatCue(c, rgba(color, 0.76), pixel, 1.15);
    }
  }
  if (foreground) {
    for (const a of G.areas) {
      if (a.kind !== 'acid') continue;
      const r = acidHitRadius(a.r);
      if (!onScreen(a, r)) continue;
      c.beginPath(); c.arc(a.x, a.y, r, 0, TAU);
      strokeCombatCue(c, '#e1ffa1', pixel, 1.5);
    }
    for (const w of G.webs || []) {
      if (!onScreen(w, w.r)) continue;
      c.beginPath(); c.arc(w.x, w.y, w.r, 0, TAU);
      strokeCombatCue(c, '#e1d5ee', pixel, 1.35);
    }
  }
  for (const e of bosses) {
    if (e.bid !== 'reaper' || e.ai.s !== 'dash' || !e.ai.ghosts) continue;
    const r = e.r + P.r;
    for (const g of e.ai.ghosts) {
      if (g.x === undefined || !onScreen(g, r)) continue;
      c.beginPath(); c.arc(g.x, g.y, r, 0, TAU);
      if (!foreground) {
        c.fillStyle = rgba('#ed8ccd', .14); c.fill();
        continue;
      }
      strokeCombatCue(c, '#ed8ccd', pixel, 1.7);
      c.save(); c.translate(g.x, g.y); c.rotate(e.ai.ang);
      c.beginPath(); c.moveTo(-r * .34, -r * .30); c.lineTo(r * .36, 0); c.lineTo(-r * .34, r * .30);
      strokeCombatCue(c, '#f3a5db', pixel, 1.8);
      c.restore();
    }
  }
  c.restore();
}

function sealHostileProjectile(c, color, pixel) {
  c.strokeStyle = '#131221'; c.lineWidth = 2.45 * pixel; c.stroke();
  c.fillStyle = color; c.fill();
}

function drawEnemyBullets(c) {
  const pixel = VIEW.dpr / RENDER.z, quiet = reduceGameMotion();
  c.save(); c.globalCompositeOperation = 'source-over'; c.lineJoin = 'round'; c.lineCap = 'round';
  for (const b of G.ebullets) {
    if (b.kind === 'fire') continue;
    const height = b.kind === 'glob' ? b.h || 0 : 0, y = b.y - height;
    if (!onScreen({ x: b.x, y }, b.r * 2 + 5 * pixel)) continue;
    // HUD-independent casing with an upright silhouette. The center still uses the simulated position.
    uprightAt(c, b.x, y);
    const r = Math.max(b.r, 3.2 * pixel), direction = Math.atan2(b.vy * RENDER.k, b.vx);
    c.beginPath();
    if (b.kind === 'needle') {
      c.rotate(direction);
      c.moveTo(r, 0); c.lineTo(-r * 1.45, -r * .62); c.lineTo(-r * .75, 0); c.lineTo(-r * 1.45, r * .62); c.closePath();
      sealHostileProjectile(c, '#ffb8e4', pixel);
      continue;
    }
    if (b.kind === 'glob') {
      if (b.web) {
        c.moveTo(0, -r); c.lineTo(r, 0); c.lineTo(0, r); c.lineTo(-r, 0); c.closePath();
        sealHostileProjectile(c, '#625976', pixel);
        c.strokeStyle = '#f0e5fc'; c.lineWidth = 1.18 * pixel; c.stroke();
        c.beginPath(); c.moveTo(-r * .62, 0); c.lineTo(r * .62, 0); c.moveTo(0, -r * .62); c.lineTo(0, r * .62); c.stroke();
      } else {
        c.rotate(Math.atan2((b.ty - b.sy) * RENDER.k, b.tx - b.sx));
        c.moveTo(r * 1.13, 0); c.lineTo(r * .2, r * .79); c.lineTo(-r * .9, r * .46);
        c.lineTo(-r * .9, -r * .46); c.lineTo(r * .2, -r * .79); c.closePath();
        sealHostileProjectile(c, '#aede54', pixel);
        c.beginPath(); c.moveTo(-r * .4, -r * .35); c.lineTo(r * .45, -r * .32);
        c.strokeStyle = '#f4ffd8'; c.lineWidth = 1.1 * pixel; c.stroke();
      }
      continue;
    }
    if (b.kind === 'scythe') {
      c.rotate(quiet ? 0 : b.rot);
      c.arc(0, 0, r, -.57, 2.18);
      c.quadraticCurveTo(-r * .57, r * .2, 0, r * .34);
      c.quadraticCurveTo(r * 1.02, r * .19, Math.cos(-.57) * r, Math.sin(-.57) * r);
      c.closePath(); sealHostileProjectile(c, '#e475cc', pixel);
      c.beginPath(); c.arc(0, 0, r - pixel, -.37, 1.92);
      c.strokeStyle = '#fff0f8'; c.lineWidth = 1.36 * pixel; c.stroke();
      c.beginPath(); c.moveTo(-r * .56, r * .67); c.lineTo(r * .32, -r * .56);
      strokeCombatCue(c, '#ac739e', pixel, 1.35);
      continue;
    }
    if (b.kind === 'frost') {
      c.rotate(quiet ? direction : b.rot || 0);
      c.moveTo(r, 0); c.lineTo(r * .32, r * .73); c.lineTo(-r * .53, r * .62); c.lineTo(-r, 0);
      c.lineTo(-r * .53, -r * .62); c.lineTo(r * .32, -r * .73); c.closePath();
      sealHostileProjectile(c, '#4288a5', pixel);
      c.strokeStyle = '#bff0ff'; c.lineWidth = 1.02 * pixel; c.stroke();
      c.beginPath(); c.moveTo(-r * .56, 0); c.lineTo(r * .63, 0);
      c.strokeStyle = '#e5faff'; c.stroke();
      continue;
    }
    c.rotate(direction);
    c.moveTo(r, 0); c.lineTo(r * .2, r * .63); c.lineTo(-r * .65, r * .57);
    c.lineTo(-r * .88, 0); c.lineTo(-r * .65, -r * .57); c.lineTo(r * .2, -r * .63); c.closePath();
    sealHostileProjectile(c, b.col, pixel);
    c.beginPath(); c.moveTo(-r * .52, -r * .13); c.lineTo(r * .41, -r * .13);
    c.strokeStyle = '#fff3de'; c.lineWidth = 1.12 * pixel; c.stroke();
  }
  c.restore();
}

/* ---------- Игрок ---------- */
function playerOpts(extra) {
  const landed = G.time - (P.spiderTouchdownAt ?? -1);
  const reducedMotion = reduceGameMotion();
  const spiderCompression = landed < 0.18 && !reducedMotion
    ? ease.outCubic(seg(landed, 0, 0.036)) * (1 - ease.inOutCubic(seg(landed, 0.04, 0.18))) : 0;
  const o = {
    moving: P.moving, wp: P.wp, back: P.back, fire: P.fire, siege: P.siege, dist: P.dist, view: P.view, aim: P.aim, hd: P.hd, mounts: P.weapons, squash: P.squash,
    mvDir: P.back ? P.hd + Math.PI : P.hd, kick: P.kick || 0, hurt: P.hurtFlash * P.hurtFlash, hitA: P.hitA, headYaw: P.hy || 0,
    mg: P.mg && P.mg.length ? P.mg : null, mgF: P.mgF && P.mgF.length ? P.mgF : null,
    reducedMotion, spiderMotion: P.spiderMotion, spiderCompression, snakeTrail: P.snakeTrail,
    spiderFold: P.dash.leap && P.dash.t > 0 ? Math.sin(Math.PI * (1 - P.dash.t / P.dash.T)) : 0,
  };
  if (extra) for (const k in extra) o[k] = extra[k];
  return o;
}
// модель игрока на этот кадр: одна сборка на тень, корпус и дульные срезы; в овердрайве бронеплиты раскрыты
function playerMesh() {
  if (P._mesh && P._meshT === G.time && P._meshV === P.view && P._meshL === P.look && P._meshOd === P.od.active) return P._mesh;
  const m = buildRobot(P.look, robotPose(P.look, G.time, playerOpts()));
  if (prototypeOverdriveActive()) explodeAnim(reduceGameMotion() ? 0.11 : odOpen(G.time))(m);
  P._mesh = m; P._meshT = G.time; P._meshV = P.view; P._meshL = P.look; P._meshOd = P.od.active;
  return m;
}
// тень настоящей формы робота на полу (рисуется вместе с полом, под врагами)
function drawPlayerShadow(c, z, e0, f0) {
  if (G.tf.cur || P.split || !P.look) return;
  const view = P.view === 'top' ? 'top' : 'front', k = robotK(P.look, view);
  c.setTransform(z * k, 0, 0, z * k, P.x * z + e0, P.y * z * RENDER.k + f0);
  // светлое пятно реактора на полу — на нём читается тень
  const fy = ZC * Math.cos(VIEW_PITCH[view]), fl = Math.sin(VIEW_PITCH[view]), lc = prototypeOverdriveActive() ? '255,79,154' : '70,227,255';
  const g = c.createRadialGradient(0, fy, 0, 0, fy, 46);
  g.addColorStop(0, 'rgba(' + lc + ',0.13)'); g.addColorStop(1, 'rgba(' + lc + ',0)');
  c.fillStyle = g; c.beginPath(); c.ellipse(0, fy, 46, 46 * fl, 0, 0, TAU); c.fill();
  renderShadow(c, playerMesh(), view, {}, 0.42);
  worldT(c);
}
function ghostSprite() {
  const L = P.look;
  const key = PART_ORDER.map(k => L.parts[k].rank + (L.parts[k].branch || '')).join('') + L.form + (L.od > 0.5 ? 'o' : '') + P.view + Math.round(P.aim * 3) + ':' + Math.round(P.hd * 3);
  if (RENDER.ghostKey !== key) {
    RENDER.ghostKey = key;
    const s = robotSnapshot(L, 0, { view: P.view, aim: P.aim, hd: P.hd, mounts: P.weapons });
    RENDER.ghost = { snap: s, cyan: silhouette(s.cv, '#46e3ff'), mag: silhouette(s.cv, OD_COLOR) };
  }
  return RENDER.ghost;
}
function drawSplit(c, z, e0, f0) {
  const sp = P.split, q = clamp(sp.t / sp.dur, 0, 1), L = P.look;
  c.save();
  worldT(c);
  c.globalCompositeOperation = 'lighter'; c.lineCap = 'round';
  const paths = [];
  for (const pt of sp.parts) {
    const qq = ease.inOutCubic(clamp((q - pt.d) / (1 - 0.1), 0, 1));
    const mx = (sp.fx + sp.tx) / 2 + pt.nx * pt.bend, my = (sp.fy + sp.ty) / 2 + pt.ny * pt.bend;
    const B = u => ({ x: (1 - u) * (1 - u) * sp.fx + 2 * (1 - u) * u * mx + u * u * sp.tx, y: (1 - u) * (1 - u) * sp.fy + 2 * (1 - u) * u * my + u * u * sp.ty });
    const cur = B(qq);
    paths.push({ pt, cur, qq });
    if (qq > 0.02 && qq < 0.99) {
      c.beginPath();
      for (let k = 0; k <= 8; k++) { const u = Math.max(0, qq - k * 0.04), p = B(u); k ? c.lineTo(p.x, p.y) : c.moveTo(p.x, p.y); }
      c.strokeStyle = 'rgba(70,227,255,0.28)'; c.lineWidth = 2.4; c.stroke();
      c.strokeStyle = 'rgba(234,246,255,0.55)'; c.lineWidth = 0.8; c.stroke();
    }
  }
  c.restore();
  // одна модель: каждый узел летит своей дугой и кувыркается в 3D вокруг своего шарнира, глубина — общая
  const vo = playerOpts({ static: true, moving: 0 }), view = P.view === 'top' ? 'top' : 'front';
  const k = robotK(L, view), spn = Math.sin(VIEW_PITCH[view]);
  const m = buildRobot(L, robotPose(L, G.time, vo)), GM = {};
  for (const { pt, cur, qq } of paths) {
    const key = pt.only === 'arms' ? 'arms' + pt.armSide : pt.only;
    const an = (pt.only === 'arms' ? m.pa[pt.armSide > 0 ? 'jR' : 'jL'] : m.pa[pt.only]) || [0, 0, ZC];
    const hop = Math.sin(qq * Math.PI);
    GM[key] = animMat(an, (cur.x - P.x) / k, -(cur.y - P.y) * RENDER.k / (k * spn), hop * 7, pt.ax[0], pt.ax[1], pt.ax[2], hop * pt.spin * 1.4, 1);
  }
  const gk = x => (x.g === 'arms' ? 'arms' + x.side : x.g);
  m.animate(pr => (GM[gk(pr)] ? { m: GM[gk(pr)] } : null), d => GM[gk(d)] || null);
  c.setTransform(z, 0, 0, z, P.x * z + e0, P.y * z * RENDER.k + f0);
  drawRobot(c, L, G.time, Object.assign({}, vo, { mesh: m }));
}
function drawPlayer(c, z, e0, f0) {
  const L = P.look, sc = L.scale;
  const quiet = reduceGameMotion();
  const gs = !quiet && FX.ghosts.length ? ghostSprite() : null;
  if (gs) for (const g of FX.ghosts) {
    c.setTransform(z, 0, 0, z, g.x * z + e0, g.y * z * RENDER.k + f0);
    c.globalAlpha = (g.life / g.max) * (g.alpha ?? 0.45); c.globalCompositeOperation = 'lighter';
    drawSnap(c, gs.snap, g.od ? gs.mag : gs.cyan, 1);
    c.globalAlpha = 1; c.globalCompositeOperation = 'source-over';
  }
  c.setTransform(z, 0, 0, z, P.x * z + e0, P.y * z * RENDER.k + f0 - (P.hop || 0) * z);
  const ly = robotLayout(L), view = P.view === 'top' ? 'top' : 'front', K = robotK(L, view), fy = feetY(L, view), flat = Math.sin(VIEW_PITCH[view]);
  // тень на полу: эллипс в проекции камеры, у парящего робота — меньше и бледнее
  const sr = (ly.tread ? 19 : ly.hover ? 11 : 14) * K, g = c.createRadialGradient(0, fy, 0, 0, fy, sr);
  g.addColorStop(0, ly.hover ? 'rgba(0,0,0,0.38)' : 'rgba(0,0,0,0.55)'); g.addColorStop(1, 'rgba(0,0,0,0)');
  c.fillStyle = g; c.beginPath(); c.ellipse(0, fy, sr, sr * flat, 0, 0, TAU); c.fill();
  glow(c, 0, 0, 46 * sc, '#46e3ff', 0.12);
  if (P.siege) { c.strokeStyle = rgba('#ff8a3d', 0.5 + Math.sin(G.time * 10) * 0.2); c.lineWidth = 1.5; c.setLineDash([4, 4]); c.beginPath(); c.ellipse(0, fy, 26 * K, 26 * K * flat, 0, 0, TAU); c.stroke(); c.setLineDash([]); }
  const tf = G.tf.cur;
  if (P.split && !tf && !quiet) { drawSplit(c, z, e0, f0); c.setTransform(z, 0, 0, z, P.x * z + e0, P.y * z * RENDER.k + f0); }
  else {
    const blink = !quiet && P.iframes > 0 && P.hurtFlash > 0 && !P.od.active && (Math.floor(G.rt * 22) % 2 === 0);
    if (blink) c.globalAlpha = 0.45;
    if (quiet && tf?.drawReduced) tf.drawReduced(c, G.time, playerOpts());
    else if (tf && tf.drawSubject && !quiet) tf.drawSubject(c, G.time);
    else drawRobot(c, L, G.time, Object.assign(playerOpts(), { mesh: playerMesh() }));
    c.globalAlpha = 1;
  }
  if (P.hurtFlash > 0.5) glow(c, 0, -4, 40 * sc, '#ff2a3a', (P.hurtFlash - 0.5) * 0.8);
  if (P.shield.has && P.shield.ready && !tf) {
    c.save(); c.globalCompositeOperation = 'lighter';
    c.strokeStyle = rgba('#ff9a4a', 0.35 + Math.sin(G.time * 4) * 0.12); c.lineWidth = 1.6;
    c.beginPath(); c.arc(0, -2 * K, 30 * sc, 0, TAU); c.stroke(); c.restore();
  }
  if (!tf && !P.split) {
    const w = 34, q = clamp(P.hp / P.stats.maxHp, 0, 1), y = fy + 8 * K;
    c.fillStyle = 'rgba(0,0,0,0.7)'; c.fillRect(-w / 2 - 1, y - 1, w + 2, 5);
    c.fillStyle = q > 0.5 ? '#5dff9b' : q > 0.25 ? '#ffd36b' : '#ff4d5e'; c.fillRect(-w / 2, y, w * q, 3);
  }
}
// линии скорости: радиальные (трансформация) или вдоль рывка
function drawSpeedLines(c, k) {
  const W = VIEW.w, H = VIEW.h, cx = W / 2, cy = H / 2, R = Math.hypot(W, H) / 2;
  c.save(); c.fillStyle = 'rgba(234,246,255,' + (0.22 * k) + ')';
  const t = Math.floor(G.rt * 30);
  for (let i = 0; i < 44; i++) {
    const a = (i / 44) * TAU + hash2(i, t, 3) * 0.12, r1 = R * (0.6 + hash2(i, t, 5) * 0.3), w = 0.002 + hash2(i, t, 7) * 0.004;
    c.beginPath(); c.moveTo(cx + Math.cos(a - w) * r1, cy + Math.sin(a - w) * r1); c.lineTo(cx + Math.cos(a) * R * 1.2, cy + Math.sin(a) * R * 1.2); c.lineTo(cx + Math.cos(a + w) * r1, cy + Math.sin(a + w) * r1); c.fill();
  }
  c.restore();
}
function drawDashLines(c, k) {
  const W = VIEW.w, H = VIEW.h, a = FX.speedDir, ca = Math.cos(a), sa = Math.sin(a), t = Math.floor(G.rt * 40);
  c.save(); c.strokeStyle = 'rgba(191,246,255,' + (0.35 * k) + ')'; c.lineWidth = 1.2; c.beginPath();
  for (let i = 0; i < 26; i++) {
    const off = (hash2(i, t, 11) - 0.5) * Math.hypot(W, H), along = (hash2(i, t, 13) - 0.5) * W, len = 40 + hash2(i, t, 17) * 120;
    const x = W / 2 - sa * off + ca * along, y = H / 2 + ca * off + sa * along;
    c.moveTo(x, y); c.lineTo(x - ca * len, y - sa * len);
  }
  c.stroke(); c.restore();
}

/* ---------- Полный кадр игры ---------- */
function renderGame() {
  const c = ctx, dpr = VIEW.dpr, W = canvas.width, H = canvas.height;
  const quiet = reduceGameMotion();
  const bosses = G.bossesAlive ? G.enemies.filter(e => e.boss && e.alive) : [];
  const allyBadges = [];
  const z = VIEW.scale * G.cam.zoom * dpr;
  let sx = 0, sy = 0;
  if (!quiet && FX.shake > 0 && SAVE.settings.shake && G.state === 'play') { sx = rand(-1, 1) * FX.shake; sy = rand(-1, 1) * FX.shake; }
  const cx = G.cam.x + sx / VIEW.scale, cy = G.cam.y + sy / VIEW.scale, K = floorK();
  const e0 = W / 2 - cx * z, f0 = H / 2 - cy * z * K;
  RENDER.z = z; RENDER.k = K; RENDER.e0 = e0; RENDER.f0 = f0;
  c.setTransform(1, 0, 0, 1, 0, 0);
  c.fillStyle = G.sector.pal.ground; c.fillRect(0, 0, W, H);
  worldT(c);
  const vx0 = cx - W / 2 / z, vy0 = cy - H / 2 / (z * K), vx1 = cx + W / 2 / z, vy1 = cy + H / 2 / (z * K);
  drawGround(c, vx0, vy0, vx1, vy1);
  drawWorldGround(c);
  if (G.benchmark) drawWorkshopBenchmarkArena(c);
  drawCombatThreats(c, bosses, false, quiet);
  drawEnemyGroundFields(c, bosses, false);
  drawSlowField(c);
  drawStabilizerPatch(c);
  drawInterruptPulse(c);
  drawShovePulse(c);
  drawDecoyBlast(c);
  drawCascadeEchoes(c, 'burst');
  FX.drawLights(c);
  for (const a of G.areas) if (a.kind !== 'strike' && (a.kind !== 'ring' || a.impactOrdinal !== undefined)) AK[a.kind].draw(c, a);
  for (const p of G.projs) if (p.kind === 'arcCharge') drawArcChargeTarget(c, p);
  if (!G.tf.cur) for (const w of P.weapons) { const d = WG[w.id]; if (d) d(c, w); }
  drawHackerExpiry(c);
  drawPickups(c);
  drawWebs(c);
  drawPlayerShadow(c, z, e0, f0);
  FX.drawUnder(c);
  drawCascadeEchoes(c, 'link');
  drawEnemies(c, z, e0, f0, allyBadges);
  drawSectorRouteLabels(c);
  worldT(c);
  drawSupplyMarks(c);
  const dim = G.tf.dim();
  if (dim > 0) { c.setTransform(1, 0, 0, 1, 0, 0); c.fillStyle = 'rgba(2,4,10,' + dim + ')'; c.fillRect(0, 0, W, H); }
  worldT(c);
  if (!G.tf.cur) for (const w of P.weapons) { const d = WD[w.id]; if (d) d(c, w); }
  drawOdSwarm(c, false);
  drawPlayer(c, z, e0, f0);
  worldT(c);
  if (!G.tf.cur) for (const w of P.weapons) { const d = WF[w.id]; if (d) d(c, w); }
  drawOdSwarm(c, true);
  worldT(c);
  c.globalCompositeOperation = 'lighter';
  for (const p of G.projs) if (p.kind === 'flame') PK[p.kind].draw(c, p);
  c.globalCompositeOperation = 'source-over';
  for (const p of G.projs) if (p.kind === 'bolt' || p.kind === 'missile' || p.kind === 'saw' || p.kind === 'bigsaw' || p.kind === 'shard' || p.kind === 'pulseBolt' || p.kind === 'trigon' || p.kind === 'beltRound' || p.kind === 'siegeShell' || p.kind === 'arcCharge' || p.kind === 'orb' || p.kind === 'bomblet' || p.kind === 'grav') PK[p.kind].draw(c, p);
  for (const a of G.areas) if (a.kind === 'strike' || a.kind === 'ring' && a.impactOrdinal === undefined) AK[a.kind].draw(c, a);
  drawWorldGlow(c);
  FX.drawGlow(c);
  if (bloomOn()) applyBloom(c);
  // экранные слои
  c.setTransform(dpr, 0, 0, dpr, 0, 0);
  const spd = Math.max(G.tf.cur && G.tf.cur.speed ? G.tf.cur.speed() : 0, 0);
  if (!quiet && spd > 0.01) drawSpeedLines(c, spd);
  if (!quiet && FX.speedT > 0 && P.split) drawDashLines(c, Math.min(1, FX.speedT * 6));
  FX.drawTexts(c, worldToScreen, 1);
  drawOffscreen(c);
  c.setTransform(1, 0, 0, 1, 0, 0);
  if (RENDER.vign) c.drawImage(RENDER.vign, 0, 0);
  const hp = P.hp / P.stats.maxHp;
  if (hp < 0.3 && G.state === 'play') {
    const a = (0.3 - hp) / 0.3 * (quiet ? 0.35 : 0.35 + Math.sin(G.rt * 6) * 0.12);
    const g = c.createRadialGradient(W / 2, H / 2, Math.min(W, H) * 0.35, W / 2, H / 2, Math.hypot(W, H) * 0.55);
    g.addColorStop(0, 'rgba(255,0,30,0)'); g.addColorStop(1, 'rgba(255,0,30,' + a + ')');
    c.fillStyle = g; c.fillRect(0, 0, W, H);
  }
  if (!quiet && FX.flashA > 0) { c.globalAlpha = Math.min(1, FX.flashA); c.fillStyle = FX.flashCol; c.fillRect(0, 0, W, H); c.globalAlpha = 1; }
  if (G.freezeT > 0) { c.fillStyle = 'rgba(143,232,255,' + (quiet ? 0.08 : 0.08 + Math.sin(G.rt * 4) * 0.03) + ')'; c.fillRect(0, 0, W, H); }
  if (FX.impact > 0 && G.state === 'play') {
    FX.impact--;
    if (!quiet) {
      c.globalCompositeOperation = 'difference'; c.fillStyle = '#ffffff'; c.fillRect(0, 0, W, H);
      c.globalCompositeOperation = 'source-over';
    }
  }
  for (const badge of allyBadges) drawHackedAllyBadge(c, badge);
  // Keep dangerous edges and moving silhouettes outside all scene effects.
  worldT(c);
  drawWorldHazardCues(c, quiet);
  drawEnemyGroundFields(c, bosses, true);
  drawCombatThreats(c, bosses, true, quiet);
  drawGroundRangedCues(c);
  drawEnemyBullets(c);
  drawBossOpeningCues(c, bosses);
  drawAirRaidLeaderCue(c);
  INPUT.drawJoystick(c, dpr);
}
function drawOffscreen(c) {
  const W = VIEW.w, H = VIEW.h, m = 46;
  const mark = (x, y, col, label) => {
    const p = worldToScreen(x, y);
    if (p.x > 0 && p.x < W && p.y > 0 && p.y < H) return;
    const cx = W / 2, cy = H / 2, dx = p.x - cx, dy = p.y - cy;
    const k = Math.min((W / 2 - m) / Math.abs(dx || 1e-6), (H / 2 - m) / Math.abs(dy || 1e-6));
    const ax = cx + dx * k, ay = cy + dy * k, a = Math.atan2(dy, dx);
    c.save(); c.translate(ax, ay); c.rotate(a);
    c.fillStyle = col; c.beginPath(); c.moveTo(14, 0); c.lineTo(-6, -9); c.lineTo(-2, 0); c.lineTo(-6, 9); c.closePath(); c.fill();
    c.restore();
    if (label) { c.font = '600 10px "JetBrains Mono", monospace'; c.textAlign = 'center'; c.fillStyle = col; c.fillText(label, ax - Math.cos(a) * 22, ay - Math.sin(a) * 22 + 3); }
  };
  for (const e of G.enemies) if (e.boss && e.alive) mark(e.x, e.y, '#ff4d5e', e.name); else if (e.alive && e.tid === 'nest') mark(e.x, e.y, e.ai.mature ? '#ffd36b' : '#ff3b5c', 'ГНЕЗДО');
  for (const it of G.items) if (it.kind === 'chest' || it.kind === 'bigchest') mark(it.x, it.y, chestMarkColor(it), null);
  if (G.relay && (G.relay.st === 'idle' || G.relay.st === 'cap')) mark(G.relay.x, G.relay.y, '#ffd36b', 'РЕТРАНСЛЯТОР');
}

/* ===== Главное меню: чертёж и витрина трансформаций ===== */
const MENU = { t: 0, tf: new Transformer(), subj: null, idle: 0, robotIdx: 0, resetT: 0, layout: null };
function menuInit() {
  const r = ROBOTS[MENU.robotIdx % ROBOTS.length];
  const parts = {}; for (const k of PART_ORDER) parts[k] = { rank: 0, branch: null };
  const yaw = MENU.subj ? MENU.subj.aim : Math.PI / 2 - 0.5;
  MENU.subj = { x: 0, y: 0, look: makeLook(r, parts, 0, 0), time: () => MENU.t, aim: yaw, hd: yaw, view: 'front' };
  MENU.tf.clear(); MENU.idle = 1.4; MENU.resetT = 0;
}
function menuUpdate(dt) {
  if (reduceGameMotion()) return;
  MENU.t += dt;
  MENU.tf.update(dt);
  FX.update(dt);
  const S = MENU.subj;
  if (!S) return;
  // поворотный стол: медленный оборот, на время смены формы — пауза (форма крутит робота сама)
  const tf = reduceGameMotion() ? null : MENU.tf.cur;
  if (!(tf && tf.kind === 'form')) { S.aim += dt * 0.42; S.hd = S.aim; }
  if (MENU.tf.busy) return;
  if (MENU.resetT > 0) {
    MENU.resetT -= dt;
    if (MENU.resetT <= 0) {
      FX.burst(0, -6, 30, '#46e3ff', 260, 0.7, 7); FX.sparks(0, -6, 30, '#ffd36b', 340);
      MENU.robotIdx = (MENU.robotIdx + 1) % ROBOTS.length;
      menuInit();
    }
    return;
  }
  MENU.idle -= dt;
  if (MENU.idle > 0) return;
  MENU.idle = 1.3;
  const parts = S.look.parts;
  const open = PART_ORDER.filter(k => parts[k].rank < 5);
  if (!open.length) { MENU.resetT = 2.2; return; }
  const k = pick(open), nr = parts[k].rank + 1, br = nr === 3 ? (Math.random() < 0.5 ? 'A' : 'B') : parts[k].branch;
  MENU.tf.push(seqPart(S, k, nr, br, { silent: true, fast: true }));
  let tot = 1; for (const q of PART_ORDER) tot += parts[q].rank;
  const nf = formFor(tot);
  if (nf > S.look.form) MENU.tf.push(seqForm(S, nf, { silent: true }));
}
function menuLayout() {
  const W = VIEW.w, H = VIEW.h, wide = W > 860;
  const size = wide ? Math.min(H * 0.72, W * 0.44) : Math.min(W * 0.8, H * 0.36);
  return { cx: wide ? W * 0.68 : W / 2, cy: wide ? H * 0.52 : H * 0.19, size, wide };
}
function renderMenu() {
  const c = ctx, dpr = VIEW.dpr, W = canvas.width, H = canvas.height;
  c.setTransform(1, 0, 0, 1, 0, 0);
  c.fillStyle = '#070b16'; c.fillRect(0, 0, W, H);
  c.setTransform(dpr, 0, 0, dpr, 0, 0);
  const w = VIEW.w, h = VIEW.h, t = MENU.t;
  const off = (t * 6) % 32;
  c.strokeStyle = 'rgba(70,227,255,0.06)'; c.lineWidth = 1;
  c.beginPath();
  for (let x = -off; x < w; x += 32) { c.moveTo(x, 0); c.lineTo(x, h); }
  for (let y = -off; y < h; y += 32) { c.moveTo(0, y); c.lineTo(w, y); }
  c.stroke();
  c.strokeStyle = 'rgba(70,227,255,0.12)';
  c.beginPath();
  for (let x = -off; x < w; x += 160) { c.moveTo(x, 0); c.lineTo(x, h); }
  for (let y = -off; y < h; y += 160) { c.moveTo(0, y); c.lineTo(w, y); }
  c.stroke();
  const Lc = menuLayout();
  MENU.layout = Lc;
  const S = MENU.subj;
  if (!S) return;
  const sc = Lc.size / 90;
  // круги разметки
  c.save(); c.translate(Lc.cx, Lc.cy);
  c.strokeStyle = 'rgba(70,227,255,0.16)'; c.setLineDash([4, 6]);
  c.beginPath(); c.arc(0, 0, Lc.size * 0.48, 0, TAU); c.stroke();
  c.setLineDash([]);
  c.strokeStyle = 'rgba(70,227,255,0.3)';
  c.beginPath(); c.arc(0, 0, Lc.size * 0.5, t * 0.3, t * 0.3 + 1.2); c.stroke();
  c.beginPath(); c.arc(0, 0, Lc.size * 0.5, t * 0.3 + Math.PI, t * 0.3 + Math.PI + 1.2); c.stroke();
  c.restore();
  // робот
  c.save(); c.translate(Lc.cx, Lc.cy); c.scale(sc, sc);
  const g = c.createRadialGradient(0, 0, 4, 0, 0, 60);
  g.addColorStop(0, 'rgba(70,227,255,0.18)'); g.addColorStop(1, 'rgba(70,227,255,0)');
  c.fillStyle = g; c.beginPath(); c.arc(0, 0, 60, 0, TAU); c.fill();
  const fy = feetY(S.look, 'front'), K = robotK(S.look, 'front'), fl = Math.sin(VIEW_PITCH.front);
  // поворотная платформа: эллипс на полу и бегущие засечки
  c.fillStyle = 'rgba(0,0,0,0.5)'; c.beginPath(); c.ellipse(0, fy, 17 * K, 17 * K * fl, 0, 0, TAU); c.fill();
  c.strokeStyle = 'rgba(70,227,255,0.35)'; c.lineWidth = 1 / sc;
  c.beginPath(); c.ellipse(0, fy, 24 * K, 24 * K * fl, 0, 0, TAU); c.stroke();
  c.beginPath();
  for (let i = 0; i < 24; i++) { const a = i * TAU / 24 - S.aim, r0 = 24 * K, r1 = (i % 6 ? 26 : 28.5) * K; c.moveTo(Math.cos(a) * r0, fy + Math.sin(a) * r0 * fl); c.lineTo(Math.cos(a) * r1, fy + Math.sin(a) * r1 * fl); }
  c.stroke();
  FX.drawUnder(c);
  const tf = MENU.tf.cur;
  if (tf && tf.drawSubject) tf.drawSubject(c, t);
  else drawRobot(c, S.look, t, svo(S, { static: false }));
  FX.drawGlow(c);
  c.restore();
  // выноски следуют за модулями при повороте
  const vo = tf && tf.voAt ? tf.voAt(tf.t) : svo(S);
  const R = robotPoints(S.look, t, vo), ls = sc;
  const side = { head: 1, back: -1, arms: 1, core: -1, legs: 1 };
  const rowY = { head: -0.36, back: -0.18, arms: 0.0, core: 0.14, legs: 0.32 };
  const pts = {}, cd = R.pa.core ? R.pa.core.d : 0;
  for (const k of PART_ORDER) {
    let p = R.pa[k] || { x: 0, y: 0, d: 0 };
    if (k === 'arms' && R.pa.jR && R.pa.jL) p = R.pa.jR.x * side.arms > R.pa.jL.x * side.arms ? R.pa.jR : R.pa.jL;
    pts[k] = [p.x, p.y, p.d];
  }
  c.font = '600 11px "JetBrains Mono", monospace'; c.textBaseline = 'middle';
  // левые подписи не должны залезать на колонку меню: при нехватке места уходят направо
  const tb = Lc.wide ? document.querySelector('#scr-title .title-block') : null, leftLim = tb ? tb.getBoundingClientRect().right + 14 : 0;
  for (const k of PART_ORDER) {
    const p = pts[k], x = Lc.cx + p[0] * ls, y = Lc.cy + p[1] * ls, hid = p[2] < cd - 3;
    const pr = S.look.parts[k];
    let s = side[k];
    if (s < 0) {
      const d0 = pr.rank ? partRankDef(k, pr.rank, pr.branch) : null;
      const tw = Math.max(c.measureText(PARTS[k].code + ' · МК-' + ROMAN[pr.rank]).width, c.measureText(d0 ? d0.name : 'базовая сборка').width);
      if (Lc.cx - Lc.size * (Lc.wide ? 0.56 : 0.5) - 6 - tw < leftLim) s = 1;
    }
    const d1 = pr.rank ? partRankDef(k, pr.rank, pr.branch) : null;
    const tw1 = Math.max(c.measureText(PARTS[k].code + ' · МК-' + ROMAN[pr.rank]).width, c.measureText(d1 ? d1.name : 'базовая сборка').width);
    let lx = Lc.cx + s * Lc.size * (Lc.wide ? 0.56 : 0.5);
    if (Lc.wide || w >= 520) { if (s > 0) lx = Math.min(lx, w - 14 - tw1); else lx = Math.max(lx, 14 + tw1); }
    const lyy = Lc.cy + rowY[k] * Lc.size;
    c.strokeStyle = hid ? 'rgba(70,227,255,0.22)' : 'rgba(70,227,255,0.45)'; c.lineWidth = 1;
    if (hid) c.setLineDash([3, 3]);
    c.beginPath(); c.moveTo(x, y); c.lineTo(lx - s * 30, lyy); c.lineTo(lx, lyy); c.stroke();
    c.setLineDash([]);
    c.beginPath(); c.arc(x, y, 2.2, 0, TAU);
    if (hid) { c.strokeStyle = '#46e3ff'; c.stroke(); } else { c.fillStyle = '#46e3ff'; c.fill(); }
    const def = pr.rank ? partRankDef(k, pr.rank, pr.branch) : null;
    const label = PARTS[k].code + ' · МК-' + ROMAN[pr.rank];
    const sub = def ? def.name : 'базовая сборка';
    c.textAlign = s > 0 ? 'left' : 'right';
    if (!Lc.wide && w < 520) continue;
    c.fillStyle = '#e8f2ff'; c.fillText(label, lx + s * 6, lyy - 7);
    c.fillStyle = '#8ea6c4'; c.fillText(sub, lx + s * 6, lyy + 8);
  }
  c.textAlign = 'center'; c.fillStyle = 'rgba(255,211,107,0.85)'; c.font = '600 12px "JetBrains Mono", monospace';
  if (Lc.wide) c.fillText('ФОРМА ' + FORMS[S.look.form].code + ' · ' + FORMS[S.look.form].name.toUpperCase(), Lc.cx, Lc.cy + Lc.size * 0.56);
  if (RENDER.vign) { c.setTransform(1, 0, 0, 1, 0, 0); c.globalAlpha = 0.8; c.drawImage(RENDER.vign, 0, 0); c.globalAlpha = 1; }
  if (!reduceGameMotion() && FX.flashA > 0) { c.setTransform(1, 0, 0, 1, 0, 0); c.globalAlpha = Math.min(0.5, FX.flashA); c.fillStyle = FX.flashCol; c.fillRect(0, 0, W, H); c.globalAlpha = 1; }
}
