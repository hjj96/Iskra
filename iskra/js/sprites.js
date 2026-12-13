'use strict';
/* ===== Генерация спрайтов: враги, предметы, декор, иконки ===== */

const SPR_RES = 3; // пикселей на единицу мира
const SPR = { enemies: {}, gems: [], items: {}, deco: [], icons: {}, glowDots: {} };

function grad(c, x0, y0, x1, y1, stops) {
  const g = c.createLinearGradient(x0, y0, x1, y1);
  for (let i = 0; i < stops.length; i++) g.addColorStop(i / (stops.length - 1), stops[i]);
  return g;
}
function rgrad(c, x, y, r, stops) {
  const g = c.createRadialGradient(x - r * 0.3, y - r * 0.35, r * 0.05, x, y, r);
  for (let i = 0; i < stops.length; i++) g.addColorStop(i / (stops.length - 1), stops[i]);
  return g;
}

/* ---------- Неоновые кисти для предрасчёта спрайтов ---------- */
function nstroke(c, col, w, gl) {
  const k = c.getTransform().a;
  c.lineJoin = 'round'; c.lineCap = 'round';
  c.save(); c.shadowColor = col; c.shadowBlur = (gl === undefined ? 5 : gl) * k; c.strokeStyle = col; c.lineWidth = w; c.stroke(); c.restore();
  c.strokeStyle = col; c.lineWidth = w * 0.7; c.stroke();
}
function nfill(c, col, a) { c.fillStyle = rgba(col, a === undefined ? 0.9 : a); c.fill(); }
function ndot(c, x, y, r, col) { c.save(); c.shadowColor = col; c.shadowBlur = r * 6 * c.getTransform().a; c.beginPath(); c.arc(x, y, r, 0, TAU); c.fillStyle = '#ffffff'; c.fill(); c.restore(); }

/* ---------- Предметы ---------- */
const GEM_TIERS = [
  { v: 1, col: '#46e3ff', r: 4 },
  { v: 4, col: '#5dff9b', r: 5 },
  { v: 12, col: '#ffb43d', r: 6 },
  { v: 40, col: '#ff4f9a', r: 7.5 },
  { v: 150, col: '#ffffff', r: 9 },
];
function gemTier(v) { let t = 0; for (let i = 0; i < GEM_TIERS.length; i++) if (v >= GEM_TIERS[i].v) t = i; return t; }

function buildItemSprites() {
  SPR.gems = GEM_TIERS.map(g => {
    const px = Math.ceil(g.r * 5 * SPR_RES), cv = makeCanvas(px, px), c = cv.getContext('2d');
    c.translate(px / 2, px / 2); c.scale(SPR_RES, SPR_RES);
    const r = g.r;
    pathPoly(c, [0, -r * 1.25, r * 0.78, 0, 0, r * 1.25, -r * 0.78, 0]); nfill(c, g.col, 0.16); nstroke(c, g.col, 0.9, 6);
    c.beginPath(); c.moveTo(0, -r * 1.25); c.lineTo(0, r * 1.25); c.moveTo(-r * 0.78, 0); c.lineTo(r * 0.78, 0); nstroke(c, g.col, 0.4, 2);
    ndot(c, 0, -r * 0.2, r * 0.18, g.col);
    return { cv, size: px / SPR_RES };
  });
  const mk = (sz, fn) => { const px = Math.ceil(sz * SPR_RES), cv = makeCanvas(px, px), c = cv.getContext('2d'); c.translate(px / 2, px / 2); c.scale(SPR_RES, SPR_RES); fn(c); return { cv, size: sz }; };
  SPR.items.scrap = mk(22, c => {
    c.beginPath(); for (let i = 0; i < 16; i++) { const a = i * TAU / 16, rr = i % 2 ? 4 : 5.6; c.lineTo(Math.cos(a) * rr, Math.sin(a) * rr); } c.closePath();
    nfill(c, '#ffb43d', 0.18); nstroke(c, '#ffb43d', 0.9, 6);
    c.beginPath(); c.arc(0, 0, 1.8, 0, TAU); nstroke(c, '#ffe4a8', 0.6, 3);
  });
  SPR.items.heal = mk(26, c => {
    pathRR(c, -7, -7, 14, 14, 3); nfill(c, '#5dff9b', 0.12); nstroke(c, '#5dff9b', 1, 7);
    const a = 1.4, b = 4.4; pathPoly(c, [-a, -b, a, -b, a, -a, b, -a, b, a, a, a, a, b, -a, b, -a, a, -b, a, -b, -a, -a, -a]); nfill(c, '#5dff9b', 0.7); nstroke(c, '#d8ffe6', 0.5, 4);
  });
  SPR.items.magnet = mk(26, c => {
    c.beginPath(); c.arc(0, -1, 5, Math.PI, 0); c.lineTo(5, 5); c.moveTo(-5, -1); c.lineTo(-5, 5); nstroke(c, '#ff4d5e', 1.8, 6);
    c.beginPath(); c.moveTo(-5, 3.5); c.lineTo(-5, 6.5); c.moveTo(5, 3.5); c.lineTo(5, 6.5); nstroke(c, '#46e3ff', 1.8, 6);
  });
  SPR.items.bomb = mk(26, c => {
    c.beginPath(); c.arc(0, 0, 6.5, 0, TAU); nfill(c, '#ff4f9a', 0.12); nstroke(c, '#ff4f9a', 1, 7);
    c.beginPath(); c.arc(0, 0, 3.6, 0, TAU); nstroke(c, '#ff4f9a', 0.6, 3);
    c.beginPath(); for (let i = 0; i < 8; i++) { const a = i * TAU / 8; c.moveTo(Math.cos(a) * 7.5, Math.sin(a) * 7.5); c.lineTo(Math.cos(a) * 9.5, Math.sin(a) * 9.5); } nstroke(c, '#ff9ac6', 0.6, 3);
    ndot(c, 0, 0, 1.3, '#ff4f9a');
  });
  SPR.items.freeze = mk(26, c => {
    c.beginPath();
    for (let i = 0; i < 3; i++) { const a = i * Math.PI / 3; c.moveTo(Math.cos(a) * 7, Math.sin(a) * 7); c.lineTo(-Math.cos(a) * 7, -Math.sin(a) * 7); }
    for (let i = 0; i < 6; i++) { const a = i * Math.PI / 3, x = Math.cos(a) * 4.2, y = Math.sin(a) * 4.2; c.moveTo(x, y); c.lineTo(x + Math.cos(a + 0.7) * 2.2, y + Math.sin(a + 0.7) * 2.2); c.moveTo(x, y); c.lineTo(x + Math.cos(a - 0.7) * 2.2, y + Math.sin(a - 0.7) * 2.2); }
    nstroke(c, '#8fe8ff', 1, 6);
  });
  const chest = (gold) => mk(34, c => {
    const col = gold ? '#ffd36b' : '#46e3ff';
    const hex = [], hex2 = []; for (let i = 0; i < 6; i++) { const a = i * TAU / 6 + Math.PI / 6; hex.push(Math.cos(a) * 10, Math.sin(a) * 10); hex2.push(Math.cos(a) * 5.5, Math.sin(a) * 5.5); }
    pathPoly(c, hex); nfill(c, '#060c18', 0.9); nstroke(c, col, 1.3, 9);
    pathPoly(c, hex2); nfill(c, col, 0.2); nstroke(c, col, 0.8, 5);
    c.beginPath(); c.moveTo(-10, 0); c.lineTo(-5.5, 0); c.moveTo(10, 0); c.lineTo(5.5, 0); nstroke(c, col, 0.7, 3);
    ndot(c, 0, 0, 1.6, col);
  });
  SPR.items.chest = chest(false);
  SPR.items.bigchest = chest(true);
}

/* ---------- Пол сектора: план-чертёж ---------- */
function hatchPath(poly, angle, step) {
  const ca = Math.cos(angle), sa = Math.sin(angle), path = new Path2D();
  let mn = 1e9, mx = -1e9;
  for (let i = 0; i < poly.length; i += 2) { const d = -poly[i] * sa + poly[i + 1] * ca; mn = Math.min(mn, d); mx = Math.max(mx, d); }
  for (let d = mn + step / 2; d < mx; d += step) {
    const hits = [];
    for (let i = 0; i < poly.length; i += 2) {
      const x1 = poly[i], y1 = poly[i + 1], x2 = poly[(i + 2) % poly.length], y2 = poly[(i + 3) % poly.length];
      const d1 = -x1 * sa + y1 * ca - d, d2v = -x2 * sa + y2 * ca - d;
      if ((d1 < 0) !== (d2v < 0)) { const q = d1 / (d1 - d2v); hits.push(x1 + (x2 - x1) * q, y1 + (y2 - y1) * q); }
    }
    const pts = [];
    for (let k = 0; k < hits.length; k += 2) pts.push({ x: hits[k], y: hits[k + 1], t: hits[k] * ca + hits[k + 1] * sa });
    pts.sort((a, b) => a.t - b.t);
    for (let k = 0; k + 1 < pts.length; k += 2) { path.moveTo(pts[k].x, pts[k].y); path.lineTo(pts[k + 1].x, pts[k + 1].y); }
  }
  return path;
}
function polyPath(p) { const path = new Path2D(); path.moveTo(p[0], p[1]); for (let i = 2; i < p.length; i += 2) path.lineTo(p[i], p[i + 1]); path.closePath(); return path; }
function blobPoly(cx, cy, r, n, j, seed) { const p = []; for (let i = 0; i < n; i++) { const a = i * TAU / n, rr = r * (1 - j / 2 + j * hash2(i, seed, 7)); p.push(cx + Math.cos(a) * rr, cy + Math.sin(a) * rr); } return p; }
function paintArenaSurface(c, { id, pal }) {
  c.save();
  c.lineWidth = 1.5;
  c.lineJoin = 'round';
  const plate = (points, opacity = 0.23) => {
    const surface = polyPath(points);
    c.fillStyle = rgba(pal.deco, opacity); c.fill(surface);
    c.strokeStyle = rgba(pal.deco2, 0.30); c.stroke(surface);
  };
  const seam = points => {
    c.beginPath(); c.moveTo(points[0], points[1]);
    for (let i = 2; i < points.length; i += 2) c.lineTo(points[i], points[i + 1]);
    c.strokeStyle = rgba(pal.deco2, 0.30); c.stroke();
  };
  if (id === 'rust') {
    for (const [x, y, w, h] of [[48, 69, 149, 53], [295, 226, 138, 72], [101, 374, 116, 64]]) {
      plate([x + 8, y, x + w, y, x + w, y + h - 9, x + w - 9, y + h, x, y + h, x, y + 8]);
      seam([x + 20, y + 10, x + 20, y + h - 10]);
      c.fillStyle = rgba(pal.deco2, 0.40);
      for (let j = 14; j < h - 5; j += 14) c.fillRect(x + 7, y + j, 2.6, 2.6);
    }
  } else if (id === 'cryo') {
    for (const [x, y] of [[75, 96], [293, 223], [72, 361]]) {
      plate([x, y + 24, x + 39, y, x + 107, y + 12, x + 158, y + 40,
        x + 104, y + 54, x + 48, y + 47], 0.34);
      seam([x + 40, y + 6, x + 60, y + 26, x + 104, y + 15]);
      seam([x + 60, y + 26, x + 43, y + 42]);
    }
  } else if (id === 'neon') {
    for (const [x, y] of [[155, 70], [310, 237], [58, 350]]) {
      plate([x, y, x + 91, y, x + 91, y + 22, x + 61, y + 22,
        x + 61, y + 74, x, y + 74], 0.32);
      seam([x + 8, y + 59, x + 8, y + 11, x + 73, y + 11]);
    }
  } else if (id === 'orbit') {
    for (const [x, y] of [[76, 80], [283, 228], [96, 361]]) {
      plate([x, y + 13, x + 13, y, x + 138, y, x + 155, y + 13, x + 155, y + 52,
        x + 140, y + 63, x + 15, y + 63, x, y + 50], 0.30);
      for (const rail of [18, 30, 42]) seam([x + 38, y + rail, x + 112, y + rail]);
    }
  } else if (id === 'hive') {
    for (const [x, y] of [[59, 104], [293, 207], [115, 356]]) {
      for (const [dx, dy] of [[0, 0], [46, 26], [90, 0]]) {
        const points = [];
        for (let i = 0; i < 6; i++) {
          const angle = TAU * i / 6;
          points.push(x + dx + 26 * Math.cos(angle), y + dy + 26 * Math.sin(angle));
        }
        plate(points, 0.33);
      }
    }
  }
  c.restore();
}

function buildBackground(S) {
  const P = S.pal;
  // мягкая тональная текстура
  const tile = makeCanvas(512, 512), c = tile.getContext('2d');
  c.fillStyle = P.ground; c.fillRect(0, 0, 512, 512);
  for (let i = 0; i < 22; i++) {
    const x = Math.random() * 512, y = Math.random() * 512, r = rand(40, 130);
    const g = c.createRadialGradient(x, y, 0, x, y, r);
    g.addColorStop(0, rgba(P.ground2, 0.9)); g.addColorStop(1, rgba(P.ground2, 0));
    c.fillStyle = g; c.fillRect(x - r, y - r, r * 2, r * 2);
  }
  paintArenaSurface(c, S);
  for (let i = 0; i < 600; i++) { c.fillStyle = rgba('#ffffff', rand(0.008, 0.03)); c.fillRect(Math.random() * 512, Math.random() * 512, 1.5, 1.5); }
  SPR.bgTile = tile;
  // векторный декор: каждый — набор штрихов и подписей
  const D = [], L = (path, col, w, dash, a) => ({ path, col, w: w || 1, dash: dash || null, a: a === undefined ? 1 : a });
  const lines = segs => { const p = new Path2D(); for (const s of segs) { p.moveTo(s[0], s[1]); p.lineTo(s[2], s[3]); } return p; };
  const circ = (cx, cy, r) => { const p = new Path2D(); p.arc(cx, cy, r, 0, TAU); return p; };
  if (S.id === 'rust') {
    D.push({ r: 60, s: [L(circ(0, 0, 24), P.deco, 1, [6, 6]), L(circ(0, 0, 38), P.deco, 1, [6, 6]), L(circ(0, 0, 54), P.deco2, 1, [10, 6]), L(lines([[-8, 0, 8, 0], [0, -8, 0, 8]]), P.cross, 1.2)], t: [[30, -48, 'R 54']] });
    const heap = blobPoly(0, 0, 52, 9, 0.5, 3);
    D.push({ r: 60, s: [L(hatchPath(heap, 0.8, 7), P.deco, 0.8, null, 0.7), L(polyPath(heap), P.deco2, 1.3)], t: [[-40, 66, 'УЧ. 12-Б']] });
    const fl = []; for (let x = -110; x <= 110; x += 44) fl.push([x, -12, x, 12]);
    D.push({ r: 120, s: [L(lines([[-110, -7, 110, -7], [-110, 7, 110, 7]]), P.deco2, 1.2), L(lines(fl), P.deco, 1), L(circ(-116, 0, 9), P.deco, 1), L(circ(116, 0, 9), P.deco, 1),
      L(lines([[-110, -30, 110, -30], [-110, -35, -110, -25], [110, -35, 110, -25]]), P.note, 0.8)], t: [[-14, -36, '2 200']] });
    D.push({ r: 45, s: [L(circ(-26, 0, 13), P.deco2, 1.1), L(circ(-26, 0, 6), P.deco, 0.8), L(circ(0, -8, 13), P.deco2, 1.1), L(circ(0, -8, 6), P.deco, 0.8), L(circ(26, 2, 13), P.deco2, 1.1), L(circ(26, 2, 6), P.deco, 0.8)] });
    const sq = [-36, -36, 36, -36, 36, 36, -36, 36];
    D.push({ r: 52, s: [L(polyPath(sq), P.deco2, 1.1), L(hatchPath([-36, -36, 36, -36, 36, -4, -36, -4], -0.8, 9), '#7a5a2a', 2, null, 0.8), L(lines([[-36, 46, 36, 46], [-36, 41, -36, 51], [36, 41, 36, 51]]), P.note, 0.8)], t: [[-10, 58, '720']] });
  } else if (S.id === 'neon') {
    const bw = 66, bh = 46, win = [];
    for (let x = -48; x <= 48; x += 16) for (let y = -28; y <= 28; y += 14) win.push([x - 4, y, x + 4, y]);
    D.push({ r: 80, s: [L(polyPath([-bw, -bh, bw, -bh, bw, bh, -bw, bh]), P.deco2, 1.3), L(polyPath([-bw + 9, -bh + 9, bw - 9, -bh + 9, bw - 9, bh - 9, -bw + 9, bh - 9]), P.deco, 1), L(lines(win), P.cross, 1.2, null, 0.7)], t: [[-bw, -bh - 8, 'Д-7 · 24 ЭТ.']] });
    const zebra = []; for (let y = -16; y <= 16; y += 6) zebra.push([120, y, 140, y]);
    D.push({ r: 150, s: [L(lines([[-150, -18, 150, -18], [-150, 18, 150, 18]]), P.deco2, 1.2), L(lines([[-150, 0, 150, 0]]), P.deco, 1, [12, 10]), L(lines(zebra), P.cross, 2, null, 0.6)] });
    const rad = []; for (let i = 0; i < 8; i++) { const a = i * TAU / 8; rad.push([Math.cos(a) * 18, Math.sin(a) * 18, Math.cos(a) * 56, Math.sin(a) * 56]); }
    D.push({ r: 60, s: [L(circ(0, 0, 56), P.deco2, 1.2), L(circ(0, 0, 18), P.deco, 1), L(lines(rad), P.deco, 0.8, [4, 4])], t: [[24, -60, 'ПЛ. «РАССВЕТ»']] });
    const arcs = new Path2D(); for (const r of [16, 24, 32]) { arcs.moveTo(Math.cos(-0.7) * r, Math.sin(-0.7) * r); arcs.arc(0, 0, r, -0.7, 0.7); }
    D.push({ r: 40, s: [L(circ(0, 0, 9), P.deco2, 1.2), L(lines([[-9, 0, 9, 0], [0, -9, 0, 9]]), P.cross, 1), L(arcs, '#ff3fa4', 1.2, null, 0.7)] });
  } else {
    const cells = []; for (let i = 0; i < 6; i++) { const a = i * TAU / 6 + 0.4, d = i ? 34 : 0; cells.push(blobPoly(Math.cos(a) * d, Math.sin(a) * d, i ? 16 : 18, 10, 0.35, i * 5 + 1)); }
    D.push({ r: 60, s: cells.map(p => L(polyPath(p), P.deco2, 1.1)).concat(cells.map((p, i) => L(circ(p[0] * 0.15 + (i ? Math.cos(i * TAU / 6 + 0.4) * 34 * 0.85 : 0), (i ? Math.sin(i * TAU / 6 + 0.4) * 34 * 0.85 : 0), 3.5), '#ff3d5a', 1, null, 0.6))) });
    const vein = new Path2D(); vein.moveTo(-120, 10); vein.bezierCurveTo(-60, -40, 0, 50, 60, -10); vein.bezierCurveTo(90, -30, 110, -10, 130, -30);
    vein.moveTo(-40, 0); vein.quadraticCurveTo(-30, 30, -10, 40); vein.moveTo(40, 0); vein.quadraticCurveTo(50, -30, 70, -44);
    D.push({ r: 130, s: [L(vein, P.deco2, 2.2, null, 0.8), L(vein, '#ff3d5a', 0.8, null, 0.6)] });
    const cont = []; for (let k = 0; k < 3; k++) cont.push(L(polyPath(blobPoly(0, 0, 22 + k * 16, 14, 0.25, 9)), k === 0 ? P.deco2 : P.deco, 1, k === 2 ? [5, 5] : null));
    D.push({ r: 70, s: cont, t: [[30, -56, '−4.20']] });
    const eggs = new Path2D(); for (let i = 0; i < 7; i++) { const a = i * 0.9, d = 8 + i * 4; eggs.moveTo(Math.cos(a) * d + 6, Math.sin(a) * d); eggs.ellipse(Math.cos(a) * d, Math.sin(a) * d, 6, 8.5, a, 0, TAU); }
    D.push({ r: 45, s: [L(eggs, '#ffb43d', 1, null, 0.75)] });
  }
  // на полу остаются только круглые мотивы: остальное (кучи, рельсы, дома, дороги, прожилки) — шум
  const keep = { rust: [0, 3], neon: [2, 3], hive: [0, 2], cryo: [0, 3], orbit: [2, 3] }[S.id] || null;
  SPR.decoV = keep ? keep.map(i => D[i]).filter(Boolean) : D;
  SPR.deco = [];
}

/* ---------- Иконки (для интерфейса) ---------- */
function iconCanvas(fn, col) {
  const cv = makeCanvas(96, 96), c = cv.getContext('2d');
  c.translate(48, 48); c.scale(3, 3);
  c.lineCap = 'round'; c.lineJoin = 'round';
  glow(c, 0, 0, 16, col, 0.35);
  fn(c, col);
  return cv;
}
const ICON_DRAW = {
  deflector(c, k) {
    pathPoly(c, [-11,-8, -8,-11, 8,-11, 11,-8, 9,5, 5,10, -5,10, -9,5]);
    c.fillStyle = '#425c72'; c.fill();
    c.strokeStyle = '#c9e6f4'; c.lineWidth = 1.25; c.stroke();
    c.fillStyle = k; c.fillRect(-6,-3,12,2.4);
    c.fillStyle = '#66899f'; c.fillRect(-7,6,14,2);
  },
  returnshield(c, k) {
    for (const side of [-1,1]) {
      c.save(); c.scale(side,1);
      pathPoly(c, [.85,-10, 7,-9, 10.5,-5, 8,6, 4,10, .85,8]);
      c.fillStyle = '#657580'; c.fill();
      c.strokeStyle = '#eef4ff'; c.lineWidth = 1.15; c.stroke();
      c.fillStyle = k; c.fillRect(2.4,-3.3,4.7,2);
      c.restore();
    }
    c.fillStyle = '#fff3cb'; c.fillRect(-.65,-7,1.3,9);
  },
  blaster(c, k) {
    for (let i = -1; i <= 1; i++) { c.strokeStyle = rgba(k, 0.5 - Math.abs(i) * 0.2); c.lineWidth = 1.5; c.beginPath(); c.moveTo(-11, i * 5); c.lineTo(-3, i * 5); c.stroke(); }
    pathRR(c, -4, -3.2, 15, 6.4, 3.2); c.fillStyle = k; c.fill();
    pathRR(c, -1, -1.4, 10, 2.8, 1.4); c.fillStyle = '#fff'; c.fill();
    glow(c, 9, 0, 9, k, 0.9);
  },
  needleline(c, k) {
    pathRR(c,-12,-5.7,7.8,11.4,1.3);
    c.fillStyle='#324a60'; c.fill();
    c.strokeStyle='#c2dfed'; c.lineWidth=1.05; c.stroke();
    c.strokeStyle=k; c.lineWidth=1.7; c.beginPath();
    c.moveTo(-5,-3.3); c.lineTo(9,-3.3); c.lineTo(11,-1.62);
    c.moveTo(-5,3.3); c.lineTo(9,3.3); c.lineTo(11,1.62);
    c.stroke();
    c.fillStyle='#f0fbff';
    for (const x of [-4,1,6]) c.fillRect(x,-.64,3.22,1.28);
  },
  drones(c, k) {
    c.strokeStyle = rgba(k, 0.45); c.lineWidth = 1; c.beginPath(); c.arc(0, 0, 10, 0, TAU); c.stroke();
    c.beginPath(); c.arc(0, 0, 3.5, 0, TAU); c.fillStyle = '#c9d4e2'; c.fill();
    for (let i = 0; i < 3; i++) { const a = i * TAU / 3 - 0.5; c.beginPath(); c.arc(Math.cos(a) * 10, Math.sin(a) * 10, 3, 0, TAU); c.fillStyle = k; c.fill(); glow(c, Math.cos(a) * 10, Math.sin(a) * 10, 6, k, 0.8); }
  },
  wingpair(c,k) {
    c.save(); c.rotate(.39);
    for (const [x,y] of [[-5,-2],[5,2]]) {
      pathPoly(c,[x,y-8,x+4,y-2,x+4.4,y+4,x,y+2.6,x-4.4,y+4,x-4,y-2]);
      c.fillStyle='#324a4f'; c.strokeStyle=k; c.lineWidth=1.35; c.fill(); c.stroke();
      c.fillStyle='#edfff7'; c.fillRect(x-.65,y-4.3,1.3,4);
    }
    c.restore();
  },
  arc(c, k) {
    const pts = [[-12, -6], [-5, -2], [-7, 3], [2, 1], [0, 7], [11, 4]];
    c.strokeStyle = k; c.lineWidth = 2.4; c.beginPath(); pts.forEach((p, i) => i ? c.lineTo(p[0], p[1]) : c.moveTo(p[0], p[1])); c.stroke();
    c.strokeStyle = '#fff'; c.lineWidth = 0.9; c.stroke();
    for (const p of [pts[0], pts[3], pts[5]]) { c.beginPath(); c.arc(p[0], p[1], 2.2, 0, TAU); c.fillStyle = '#fff'; c.fill(); glow(c, p[0], p[1], 6, k, 0.9); }
  },
  circuitbreaker(c, k) {
    pathRR(c,-9,4.1,18,4.2,1.15); c.fillStyle='#3f3657'; c.fill();
    c.strokeStyle='#d5bedc'; c.lineWidth=1; c.stroke();
    for (const side of [-1,1]) {
      c.save(); c.scale(side,1);
      pathPoly(c, [5.4,4.1, 10.5,4.1, 6.1,-7.4, 2.1,-8.7, 2.6,-4.7]);
      c.fillStyle='#675e82';c.fill(); c.stroke();
      c.strokeStyle=k; c.lineWidth=1.65;
      c.beginPath(); c.moveTo(5.22,-7.31); c.lineTo(2.55,-4.63); c.stroke();
      c.restore();
    }
    c.strokeStyle='#fff3f9';c.lineWidth=1.24;
    c.beginPath();c.moveTo(-2.2,-6.2);c.lineTo(.1,-8);c.lineTo(1.05,-5.25);c.lineTo(2.2,-6.4);c.stroke();
  },
  missiles(c, k) {
    c.save(); c.rotate(-0.7);
    pathRR(c, -3, -11, 6, 17, 3); c.fillStyle = grad(c, -3, 0, 3, 0, ['#f2f5fa', '#9aa6b5', '#55606e']); c.fill();
    pathPoly(c, [-3, -6, 0, -14, 3, -6]); c.fillStyle = k; c.fill();
    pathPoly(c, [-3, 2, -6.5, 7, -3, 6]); pathPoly(c, [3, 2, 6.5, 7, 3, 6]); c.fillStyle = shade(k, -0.2); c.fill();
    const g = c.createLinearGradient(0, 6, 0, 14); g.addColorStop(0, '#fff'); g.addColorStop(1, rgba(k, 0));
    c.fillStyle = g; c.beginPath(); c.moveTo(-2.5, 6); c.lineTo(0, 15); c.lineTo(2.5, 6); c.fill();
    c.restore();
  },
  skyguard(c, k) {
    pathRR(c, -8.5, 6, 17, 4.8, 1.4);
    c.fillStyle = '#405b70';
    c.fill();
    c.fillStyle = k;
    c.fillRect(-1.3, 5, 2.6, 2.4);
    for (const side of [-1, 1]) {
      c.save();
      c.translate(side * 4.4, 3.2);
      c.rotate(side * .22);
      pathPoly(c, [-2.2, 4.2, -2.2, -6.5, 0, -11.4, 2.2, -6.5, 2.2, 4.2]);
      c.fillStyle = '#c9dde4';
      c.fill();
      pathPoly(c, [-2.2, -6.4, 0, -11.4, 2.2, -6.4]);
      c.fillStyle = k;
      c.fill();
      c.fillRect(-2.2, .5, 4.4, 1.4);
      c.restore();
    }
  },
  flamer(c, k) {
    c.beginPath(); c.moveTo(0, 12); c.bezierCurveTo(-11, 6, -6, -4, -2, -12); c.bezierCurveTo(0, -5, 4, -6, 5, -10); c.bezierCurveTo(10, -2, 10, 8, 0, 12);
    c.fillStyle = grad(c, 0, -12, 0, 12, ['#fff6c8', '#ffcf5a', k, shade(k, -0.4)]); c.fill();
    c.beginPath(); c.moveTo(0, 10); c.bezierCurveTo(-5, 6, -3, 0, 0, -3); c.bezierCurveTo(3, 1, 5, 6, 0, 10); c.fillStyle = '#fffbe6'; c.fill();
  },
  forgejet(c, k) {
    pathPoly(c,[-12,-3.5, -8.3,-4.8, -3.2,-3.35, -.15,-5.6, 2.3,-5.4, 2.3,5.4, -.15,5.6, -3.2,3.35, -8.3,4.8, -12,3.5]);
    c.fillStyle='#53433d'; c.fill();
    c.strokeStyle='#cbb3a0'; c.lineWidth=1.0; c.stroke();
    pathPoly(c,[2.45,-2.61,8.0,-3.41,13.2,0,8.0,3.41,2.45,2.61]);
    c.fillStyle=k;c.fill();
    pathPoly(c,[2.4,-1.22, 7.7,-1.75,11.0,0,7.7,1.75,2.4,1.22]);
    c.fillStyle='#fff3ce';c.fill();
  },
  mines(c, k) {
    for (let i = 0; i < 8; i++) { const a = i * TAU / 8; c.strokeStyle = '#8b95a5'; c.lineWidth = 2; c.beginPath(); c.moveTo(Math.cos(a) * 7, Math.sin(a) * 7); c.lineTo(Math.cos(a) * 11, Math.sin(a) * 11); c.stroke(); }
    c.beginPath(); c.arc(0, 0, 8, 0, TAU); c.fillStyle = grad(c, -6, -6, 6, 6, ['#6b7484', '#2c323c', '#14181f']); c.fill();
    c.beginPath(); c.arc(0, 0, 3, 0, TAU); c.fillStyle = k; c.fill(); glow(c, 0, 0, 8, k, 1);
  },
  trailmine(c,k) {
    for (const x of [-1,1]) for (const y of [-1,1]) {
      c.strokeStyle='#93a3b2'; c.lineWidth=2.2;
      c.beginPath(); c.moveTo(x*5,y*4); c.lineTo(x*10.4,y*8.15); c.stroke();
    }
    pathPoly(c,[-6.8,-6,6.8,-6,8.35,-4.25,8.35,4.2,6.8,6,-6.8,6,-8.35,4.2,-8.35,-4.25]);
    c.fillStyle='#484234'; c.strokeStyle=k; c.lineWidth=1.4; c.fill(); c.stroke();
    c.fillStyle=k; c.fillRect(-3,-.56,6,1.12);
  },
  gravity(c, k) {
    for (let i = 0; i < 3; i++) { c.strokeStyle = rgba(k, 0.9 - i * 0.25); c.lineWidth = 2 - i * 0.4; c.beginPath(); c.arc(0, 0, 5 + i * 3.5, i * 2.1, i * 2.1 + 4); c.stroke(); }
    c.beginPath(); c.arc(0, 0, 4.2, 0, TAU); c.fillStyle = '#05030a'; c.fill(); c.strokeStyle = '#fff'; c.lineWidth = 0.8; c.stroke();
  },
  anchorwell(c,k) {
    c.strokeStyle=k; c.lineWidth=1.45;
    for (let i=0;i<4;i++) {
      c.save(); c.rotate(i*Math.PI/2+.24);
      c.beginPath(); c.moveTo(-2.2,9.9); c.lineTo(0,7); c.lineTo(2.2,9.9); c.stroke();
      c.restore();
    }
    pathPoly(c,[-5,1.6,0,-8,5,1.6,3.8,4.6,-3.8,4.6]);
    c.fillStyle='#4b4c66'; c.fill(); c.stroke();
    c.fillStyle='#e6e8ff'; c.fillRect(-.65,-4.2,1.3,5.1);
  },
  cryo(c, k) {
    c.strokeStyle = rgba(k, 0.55); c.lineWidth = 5; c.beginPath(); c.moveTo(-13, 8); c.lineTo(12, -8); c.stroke();
    c.strokeStyle = '#fff'; c.lineWidth = 1.5; c.stroke();
    for (let i = 0; i < 3; i++) { const a = i * Math.PI / 3; c.strokeStyle = k; c.lineWidth = 1.6; c.beginPath(); c.moveTo(6 + Math.cos(a) * 6, -4 + Math.sin(a) * 6); c.lineTo(6 - Math.cos(a) * 6, -4 - Math.sin(a) * 6); c.stroke(); }
  },
  cryofork(c) {
    c.fillStyle = '#283b51'; c.strokeStyle = '#bcdcf6'; c.lineWidth = 1.15;
    pathRR(c, -7, 3, 14, 5, 1.2); c.fill(); c.stroke();
    pathRR(c, -3, 7.5, 6, 3, 0.9); c.fill(); c.stroke();
    for (const [index, side] of [-1, 1].entries()) {
      const ink = CRYO_FORK_COLORS[index];
      c.save(); c.translate(side * 4.1, 4); c.rotate(side * 0.30);
      c.fillStyle = '#233b54'; c.strokeStyle = '#c9e6f4';
      pathRR(c, -2.6, -6.2, 5.2, 7.4, 1); c.fill(); c.stroke();
      c.strokeStyle = ink; c.lineWidth = 1.6; c.beginPath(); c.moveTo(-2, -6); c.lineTo(2, -6); c.stroke();
      c.lineWidth = 1.23; c.beginPath(); c.moveTo(0, -7); c.lineTo(0, -14); c.stroke();
      c.restore();
    }
  },
  rail(c, k) {
    c.strokeStyle = rgba(k, 0.4); c.lineWidth = 6; c.beginPath(); c.moveTo(-14, 0); c.lineTo(14, 0); c.stroke();
    c.strokeStyle = '#fff'; c.lineWidth = 2; c.stroke();
    c.strokeStyle = '#9aa6b5'; c.lineWidth = 1.6;
    for (const x of [-10, -4]) { c.beginPath(); c.moveTo(x, -6); c.lineTo(x, 6); c.stroke(); }
    pathRR(c, -14, -3.5, 8, 7, 1.5); c.fillStyle = '#4a5363'; c.fill();
  },
  longrail(c, k) {
    pathRR(c,-12.1,-5.3,8.4,10.6,1.2); c.fillStyle='#3e546b'; c.fill();
    c.strokeStyle='#a8c6df'; c.lineWidth=1; c.stroke();
    c.strokeStyle=k;c.lineWidth=1.75;
    c.beginPath(); c.moveTo(-7,-3.1);c.lineTo(11.9,-2.55); c.moveTo(-7,3.1);c.lineTo(11.9,2.55);c.stroke();
    c.strokeStyle='#eef8ff';c.lineWidth=1;
    c.beginPath();c.moveTo(7,-6.4);c.lineTo(11.5,-6.4);c.lineTo(11.5,-4.5);
    c.moveTo(7,6.4);c.lineTo(11.5,6.4);c.lineTo(11.5,4.5);c.stroke();
  },
  magnet(c, k) {
    c.lineCap = 'butt'; c.lineWidth = 6;
    c.strokeStyle = grad(c, -10, -10, 10, 10, ['#ffffff', '#c9d3e6', '#6f7c94']);
    c.beginPath(); c.arc(0, -1, 7, Math.PI, 0); c.lineTo(7, 8); c.moveTo(-7, -1); c.lineTo(-7, 8); c.stroke();
    c.fillStyle = '#ff5a6e'; c.fillRect(-10, 6, 6, 5); c.fillStyle = '#5aa8ff'; c.fillRect(4, 6, 6, 5);
    c.strokeStyle = rgba(k, 0.5); c.lineWidth = 1; for (const r of [11, 14]) { c.beginPath(); c.arc(0, 12, r, -2.6, -0.55); c.stroke(); }
  },
  trigon(c, k) {
    const corners = [[0, -10.5], [10, 7], [-10, 7]];
    c.beginPath(); c.moveTo(...corners[0]); c.lineTo(...corners[1]); c.lineTo(...corners[2]); c.closePath();
    c.lineJoin = 'bevel';
    c.strokeStyle = '#6f91a1'; c.lineWidth = 5.7; c.stroke();
    c.strokeStyle = '#182a36'; c.lineWidth = 4; c.stroke();
    c.strokeStyle = k; c.lineWidth = 1.55; c.stroke();
    for (const [index, [x, y]] of corners.entries()) {
      c.save(); c.translate(x, y); c.rotate(Math.atan2(y - 1, x) + Math.PI / 2);
      c.beginPath(); c.moveTo(-2.2, -2.4); c.lineTo(2.2, -2.4); c.lineTo(2.8, 0.4);
      c.lineTo(1.6, 2.7); c.lineTo(-1.6, 2.7); c.lineTo(-2.8, 0.4); c.closePath();
      c.fillStyle = index ? '#233b4a' : '#73523a'; c.fill();
      c.strokeStyle = index ? k : '#ffc180'; c.lineWidth = 1.1; c.stroke();
      c.fillStyle = '#f3fffd'; c.fillRect(-0.65, -1.05, 1.3, 2.1);
      c.restore();
    }
  },
  triad(c, k) {
    c.save(); c.translate(5, -3); c.scale(0.61, 0.61);
    ICON_DRAW.trigon(c, '#aa83ff'); c.restore();
    c.save(); c.translate(-3, 2.6); c.scale(0.85, 0.85);
    ICON_DRAW.trigon(c, k); c.restore();
  },
  longcurve(c, k) {
    c.lineJoin = 'bevel';
    const silhouette = [-2,-12, 2,-12, 12,7, 9.5,10, -9.5,10, -12,7];
    pathPoly(c, silhouette); c.fillStyle = '#293342'; c.fill();
    c.strokeStyle = '#b48458'; c.lineWidth = 1.4; c.stroke();
    pathPoly(c, [0,-5, 6,6, -6,6]); c.fillStyle = '#131d28'; c.fill();
    c.strokeStyle = k; c.lineWidth = 1.28; c.stroke();
    c.beginPath(); c.moveTo(-2,-10); c.lineTo(0,-12); c.lineTo(2,-10);
    c.moveTo(-9.2,5.1); c.lineTo(-8.1,7.5); c.moveTo(9.2,5.1); c.lineTo(8.1,7.5);
    c.strokeStyle = '#fff2d6'; c.lineWidth = 1.7; c.stroke();
  },
  beltgun(c, k) {
    c.fillStyle = '#3a4654'; c.strokeStyle = k; c.lineWidth = 1.4;
    pathRR(c, -10, -6, 13, 10, 2); c.fill(); c.stroke();
    pathRR(c, -8, 5, 9, 5, 1.2); c.fill(); c.stroke();
    c.beginPath(); c.moveTo(3, -3); c.lineTo(12, -3); c.moveTo(3, 1); c.lineTo(12, 1); c.stroke();
    c.beginPath(); c.moveTo(-5, 4); c.lineTo(-5, 7); c.moveTo(-2, 4); c.lineTo(-2, 7); c.stroke();
  },
  cannon(c, k) {
    c.fillStyle = '#303945'; c.strokeStyle = k; c.lineWidth = 1.2;
    pathRR(c, -13, -5, 11, 10, 2); c.fill(); c.stroke();
    pathRR(c, -2, -3.5, 13, 7, 1.2); c.fill(); c.stroke();
    pathRR(c, 8.5, -5.2, 5, 10.4, 1.3); c.fill(); c.stroke();
    c.beginPath(); c.moveTo(-12, 7); c.lineTo(6, 7); c.stroke();
    c.beginPath(); c.arc(-7, 0, 2.4, 0, TAU); c.fillStyle = k; c.fill();
  },
  siegeSlug(c, k) {
    c.fillStyle = '#303945'; c.strokeStyle = '#a8a09d'; c.lineWidth = 1.2;
    pathRR(c, -14, -5, 11, 10, 2); c.fill(); c.stroke();
    c.fillStyle = '#48423d'; c.strokeStyle = '#8f969a';
    pathRR(c, -3, -3.1, 15, 6.2, 1.2); c.fill(); c.stroke();
    c.fillStyle = '#6f5435'; c.strokeStyle = k;
    pathRR(c, 9.5, -5.9, 5.2, 11.8, 1.25); c.fill(); c.stroke();
    c.fillStyle = k; c.fillRect(-11.3, -1.25, 6.2, 2.5);
    c.beginPath(); c.moveTo(-12.2, 6.6); c.lineTo(6.7, 6.6); c.stroke();
  },
  grenadeLauncher(c, k) {
    c.save(); c.rotate(-.27);
    c.fillStyle = '#303d49'; c.strokeStyle = '#a5b2b9'; c.lineWidth = 1.3;
    pathRR(c,-12,-4.6,17,9.2,2); c.fill(); c.stroke();
    c.fillStyle = '#69563b'; c.strokeStyle = k;
    pathRR(c,2.4,-5.7,5.1,11.4,1.4); c.fill(); c.stroke();
    c.beginPath(); c.moveTo(-10,6); c.lineTo(3,6); c.strokeStyle = '#9babb0'; c.stroke();
    c.restore();
    c.beginPath(); c.moveTo(6,-6); c.quadraticCurveTo(13,-11,14,-3); c.strokeStyle = k; c.stroke();
  },
  pinpoint(c, k) {
    c.save(); c.rotate(-.43);
    c.fillStyle = '#303d49'; c.strokeStyle = '#a5b2b9'; c.lineWidth = 1.25;
    pathRR(c,-12,-4.5,19,9,2); c.fill(); c.stroke();
    c.fillStyle = '#5b4840'; c.strokeStyle = k;
    for (const x of [1.4,6.1]) { pathRR(c,x,-5.7,2.9,11.4,.7); c.fill(); c.stroke(); }
    c.fillStyle = k; c.beginPath(); c.arc(-8,0,1.9,0,TAU); c.fill();
    c.restore();
    c.strokeStyle = k; c.beginPath();
    c.moveTo(4,-8); c.quadraticCurveTo(13,-14,14,-3); c.stroke();
  },
  saw(c, k) {
    c.beginPath();
    for (let i = 0; i < 24; i++) { const a = i * TAU / 24, r = i % 2 ? 9 : 12; c.lineTo(Math.cos(a) * r, Math.sin(a) * r); }
    c.closePath(); c.fillStyle = grad(c, -12, -12, 12, 12, ['#ffffff', k, shade(k, -0.45)]); c.fill();
    c.beginPath(); c.arc(0, 0, 3, 0, TAU); c.fillStyle = '#2a2f38'; c.fill();
  },
  relaySaw(c, k) {
    c.lineWidth=1.6; c.strokeStyle=k;
    for (const [x,y] of [[-5,4],[5,-4]]) {
      c.beginPath();
      for (let i=0;i<14;i++) { const a=i*TAU/14, r=i%2?5:7; c.lineTo(x+Math.cos(a)*r,y+Math.sin(a)*r); }
      c.closePath(); c.stroke();
    }
    c.fillStyle='#edf4ff'; c.fillRect(-6,3,2,2); c.fillRect(4,-5,2,2);
  },
  repairSwarm(c, k) {
    c.strokeStyle=k; c.lineWidth=1.8;
    for (const x of [-7,0,7]) { pathRR(c,x-2,-7,4,14,.9); c.stroke(); }
    c.fillStyle='#e7ffe9'; c.fillRect(-4,-.8,8,1.6); c.fillRect(-.8,-4,1.6,8);
  },
  magRail(c, k) {
    c.strokeStyle=k; c.lineWidth=1.7;
    for (const y of [-5,5]) { pathRR(c,-10,y-1.6,21,3.2,.7); c.stroke(); }
    c.fillStyle='#ffe2d8'; c.fillRect(-7,-3.3,3.6,6.6);
    pathPoly(c, [3,-2,10,-2,13,0,10,2,3,2]); c.fill();
  },
  burstBelt(c, k) {
    c.strokeStyle=k; c.lineWidth=1.55; c.fillStyle='#2e3442';
    pathRR(c,-12,-6,16,12,1.3); c.fill(); c.stroke();
    c.fillStyle=k;
    for (const x of [-8,-4,0]) c.fillRect(x,-4,2,5);
    c.fillRect(4,1,7,3); c.fillRect(10,-1,3,7);
  },
  nanites(c, k) {
    for (let i = 0; i < 34; i++) { const a = i * 2.4, r = 2 + (i % 11); c.beginPath(); c.arc(Math.cos(a) * r, Math.sin(a) * r * 0.85, 1 + (i % 3) * 0.4, 0, TAU); c.fillStyle = i % 4 ? k : '#fff'; c.fill(); }
  },
  shock(c, k) {
    for (let i = 0; i < 3; i++) { c.strokeStyle = rgba(k, 1 - i * 0.28); c.lineWidth = 2.4 - i * 0.5; c.beginPath(); c.arc(0, 0, 4 + i * 4.5, 0, TAU); c.stroke(); }
    c.beginPath(); c.arc(0, 0, 2.2, 0, TAU); c.fillStyle = '#fff'; c.fill();
  },
  faultline(c,k) {
    c.save(); c.rotate(-.43);
    pathPoly(c,[-11,-4.4,-5.7,-4.4,-1.7,0,-5.7,4.4,-11,4.4]);
    c.fillStyle='#54483e'; c.strokeStyle=k; c.lineWidth=1.4; c.fill(); c.stroke();
    const seam=[[-2,0],[1,-.8],[3.3,1.05],[5.3,-1.34],[9.1,.92],[12.8,-.4]];
    c.beginPath(); seam.forEach(([x,y],i)=>i ? c.lineTo(x,y) : c.moveTo(x,y));
    c.lineWidth=2.7; c.stroke();
    c.strokeStyle='#fff4d8'; c.lineWidth=.9; c.stroke();
    c.restore();
  },
};
const PART_ICON = {
  core(c, k) {
    pathPoly(c, [-10, -9, 10, -9, 8, 9, -8, 9]); c.fillStyle = grad(c, 0, -9, 0, 9, ['#c9d4e2', '#7d8899', '#3b4350']); c.fill(); c.strokeStyle = '#0a0d14'; c.lineWidth = 1; c.stroke();
    c.beginPath(); c.arc(0, -1, 4.5, 0, TAU); c.fillStyle = k; c.fill(); glow(c, 0, -1, 12, k, 0.9);
    c.beginPath(); c.arc(0, -1, 1.8, 0, TAU); c.fillStyle = '#fff'; c.fill();
  },
  legs(c, k) {
    for (const s of [-1, 1]) {
      c.strokeStyle = '#8b95a5'; c.lineWidth = 4; c.beginPath(); c.moveTo(s * 4, -10); c.lineTo(s * 5, 0); c.lineTo(s * 5.5, 9); c.stroke();
      c.beginPath(); c.arc(s * 5, 0, 2.4, 0, TAU); c.fillStyle = k; c.fill();
      pathRR(c, s * 5.5 - 4.5, 8, 9, 3.5, 1.5); c.fillStyle = '#4a5363'; c.fill();
    }
    glow(c, 0, 10, 12, k, 0.5);
  },
  arms(c, k) {
    c.strokeStyle = '#8b95a5'; c.lineWidth = 4; c.beginPath(); c.moveTo(-8, -10); c.lineTo(-6, -2); c.stroke();
    pathRR(c, -10.5, -3, 9, 15, 3); c.fillStyle = grad(c, -10, 0, -1, 0, ['#c9d4e2', '#7d8899', '#3b4350']); c.fill();
    c.beginPath(); c.ellipse(-6, 12, 4, 1.6, 0, 0, TAU); c.fillStyle = k; c.fill(); glow(c, -6, 12, 8, k, 0.9);
    for (let i = 0; i < 3; i++) { c.strokeStyle = rgba(k, 0.8 - i * 0.2); c.lineWidth = 1.4; c.beginPath(); c.moveTo(2 + i * 3, -6 + i * 5); c.lineTo(11, -6 + i * 5); c.stroke(); }
  },
  head(c, k) {
    pathRR(c, -9, -8, 18, 15, 5); c.fillStyle = grad(c, 0, -8, 0, 7, ['#c9d4e2', '#7d8899', '#3b4350']); c.fill(); c.strokeStyle = '#0a0d14'; c.lineWidth = 1; c.stroke();
    pathRR(c, -6.5, -2.5, 13, 4.5, 2.2); c.fillStyle = '#0a0d14'; c.fill();
    pathRR(c, -5.5, -1.8, 11, 3, 1.5); c.fillStyle = k; c.fill(); glow(c, 0, 0, 12, k, 0.8);
    c.strokeStyle = '#c9d4e2'; c.lineWidth = 1; c.beginPath(); c.moveTo(5, -8); c.lineTo(8, -13); c.stroke();
  },
  back(c, k) {
    for (const s of [-1, 1]) {
      c.strokeStyle = '#8b95a5'; c.lineWidth = 2; c.beginPath(); c.moveTo(s * 3, 2); c.lineTo(s * 13, -9); c.stroke();
      for (let i = 1; i <= 3; i++) { const x = s * (3 + i * 3.2), y = 2 - i * 3.6; c.strokeStyle = k; c.lineWidth = 1.6; c.beginPath(); c.moveTo(x, y); c.lineTo(x + s * 1.5, y + 8); c.stroke(); }
    }
    pathRR(c, -4.5, -2, 9, 11, 2); c.fillStyle = '#4a5363'; c.fill();
    glow(c, 0, 3, 10, k, 0.7);
  },
};
const ITEM_ICON = {
  f_heal(c, k) { pathRR(c, -9, -6, 18, 12, 6); c.fillStyle = '#d6dee6'; c.fill(); c.fillStyle = '#ff4d5e'; c.fillRect(-1.8, -4.5, 3.6, 9); c.fillRect(-4.5, -1.8, 9, 3.6); },
  f_scrap(c, k) { c.drawImage(SPR.items.scrap.cv, -12, -12, 24, 24); },
  f_might(c, k) { ICON_DRAW.blaster(c, k); },
  f_cdr(c, k) { c.strokeStyle = k; c.lineWidth = 2.4; c.beginPath(); c.arc(0, 0, 9, -Math.PI / 2, Math.PI); c.stroke(); pathPoly(c, [-12, 0, -6, 0, -9, -5]); c.fillStyle = k; c.fill(); c.beginPath(); c.moveTo(0, 0); c.lineTo(0, -6); c.moveTo(0, 0); c.lineTo(4, 2); c.stroke(); },
  f_hp(c, k) { PART_ICON.core(c, k); },
  f_area(c, k) { ICON_DRAW.shock(c, k); },
};

function buildIcons() {
  for (const id in WEAPONS) SPR.icons[id] = iconCanvas(ICON_DRAW[id], WEAPONS[id].color).toDataURL();
  for (const id in EVOS) {
    const e = EVOS[id];
    SPR.icons[id] = iconCanvas((c, k) => {
      c.save(); c.globalAlpha = 0.9;
      c.strokeStyle = '#ffd36b'; c.lineWidth = 1.2;
      for (let i = 0; i < 8; i++) { const a = i * TAU / 8; c.beginPath(); c.moveTo(Math.cos(a) * 13, Math.sin(a) * 13); c.lineTo(Math.cos(a) * 15.5, Math.sin(a) * 15.5); c.stroke(); }
      c.restore();
      c.save(); c.scale(1.06, 1.06); (ICON_DRAW[id] || ICON_DRAW[e.from])(c, k); c.restore();
      glow(c, 0, 0, 14, '#ffd36b', 0.35);
    }, e.color).toDataURL();
  }
  for (const id in PARTS) SPR.icons['part_' + id] = iconCanvas(PART_ICON[id], PARTS[id].color).toDataURL();
  for (const f of FILLERS) SPR.icons[f.id] = iconCanvas(ITEM_ICON[f.id], f.color).toDataURL();
}

/* ---------- Светящиеся точки для частиц ---------- */
function dotSprite(col) {
  let s = SPR.glowDots[col];
  if (s) return s;
  s = makeCanvas(32, 32);
  const c = s.getContext('2d');
  const g = c.createRadialGradient(16, 16, 0, 16, 16, 16);
  g.addColorStop(0, '#ffffff'); g.addColorStop(0.2, rgba(col, 1)); g.addColorStop(0.5, rgba(col, 0.35)); g.addColorStop(1, rgba(col, 0));
  c.fillStyle = g; c.fillRect(0, 0, 32, 32);
  SPR.glowDots[col] = s;
  return s;
}
