'use strict';
/* ===== Снаряды и эффекты в 3D: модели в технике робота (стекло граней + светящиеся рёбра),
   один раз пререндерятся в кадры вращения или курса — сотни снарядов рисуются как картинки ===== */

/* ---------- Палитры: тёмное стекло, рёбра — насыщенный цвет орудия (как у робота; свечение не выбеливает) ---------- */
// глубокий оттенок: насыщенность вверх, светлота не выше 0,56
function deepen(col) {
  const [r, g, b] = hexToRgb(col).map(v => v / 255), mx = Math.max(r, g, b), mn = Math.min(r, g, b), l = (mx + mn) / 2, d = mx - mn;
  let h = 0, sat = d === 0 ? 0 : d / (1 - Math.abs(2 * l - 1));
  if (d) h = mx === r ? ((g - b) / d) % 6 : mx === g ? (b - r) / d + 2 : (r - g) / d + 4;
  h *= 60; if (h < 0) h += 360;
  const L = Math.min(l, 0.56), S = Math.min(1, sat * 1.15 + 0.1), C2 = (1 - Math.abs(2 * L - 1)) * S, X = C2 * (1 - Math.abs((h / 60) % 2 - 1)), m = L - C2 / 2;
  const [r1, g1, b1] = h < 60 ? [C2, X, 0] : h < 120 ? [X, C2, 0] : h < 180 ? [0, C2, X] : h < 240 ? [0, X, C2] : h < 300 ? [X, 0, C2] : [C2, 0, X];
  const hx = v => Math.round((v + m) * 255).toString(16).padStart(2, '0');
  return '#' + hx(r1) + hx(g1) + hx(b1);
}
const _vpal = {};
// оболочка молнии/луча: насыщенный оттенок цвета (белое и почти белое остаётся как есть)
const _sheath = {};
function sheathCol(col) {
  let s = _sheath[col];
  if (s) return s;
  const [r, g, b] = hexToRgb(col), mx = Math.max(r, g, b), mn = Math.min(r, g, b);
  return (_sheath[col] = mx - mn < 40 ? col : deepen(col));
}
function vpal(col0, metal) {
  const key = col0 + (metal ? 'M' : '');
  let p = _vpal[key];
  if (p) return p;
  const C = hexToRgb, col = metal ? col0 : deepen(col0);
  p = {
    T: {
      m: [C(mixHex('#050c1a', col, 0.06)), C(mixHex(metal ? '#46566e' : '#1d3d6c', col, metal ? 0.08 : 0.16)), 0.97],
      l: [C(mixHex('#081428', col, 0.07)), C(mixHex(metal ? '#7f90a8' : '#2c5a94', col, metal ? 0.1 : 0.2)), 0.97],
      d: [C('#02060d'), C(mixHex('#122036', col, 0.1)), 0.98],
      r: [C('#02050b'), C('#0c1626'), 0.98],
      a: [C(shade(col, -0.7)), C(shade(col, -0.2)), 0.96],
    },
    ln: metal ? mixHex('#dfe8f5', col, 0.3) : mixHex(col, '#ffffff', 0.12), ls: shade(col, -0.2), ag: mixHex(col, '#ffffff', 0.3),
    a: col, ad: shade(col, -0.35), e: '#ffffff', t: '#ffd36b', o: '#ffffff',
  };
  p.FS = fillSteps(p.T);
  return (_vpal[key] = p);
}

/* ---------- Атлас кадров: модель → n кадров (вращение или курс) с общим якорем ---------- */
const VFX = { view: null, res: 0, cache: {} };
// проекция модели в координатах мира кадра: экранные величины делятся на сжатие пола (см. floorK)
const vfxSp = () => Math.max(0.42, Math.sin(VIEW_PITCH[enemyView()] || 0.42)) / RENDER.k;
const vfxCp = () => Math.cos(VIEW_PITCH[enemyView()] || 0.42) / RENDER.k;
function vfxSprites(key, n, build, pal) {
  const view = enemyView(), res = clamp((VIEW.scale || 1) * (VIEW.dpr || 1) * 1.3, 1.6, 3.4);
  if (VFX.view !== view || Math.abs(VFX.res - res) > 0.35) { VFX.view = view; VFX.res = res; VFX.cache = {}; }
  let S = VFX.cache[key];
  if (S) return S;
  const phi = VIEW_PITCH[view], sp = Math.sin(phi), cp = Math.cos(phi), meshes = [];
  let x0 = 1e9, x1 = -1e9, y0 = 1e9, y1 = -1e9;
  for (let f = 0; f < n; f++) {
    const m = new Mesh(); m.zc = 0; build(m, f); meshes.push(m);
    for (const v of m.V) { const sx = v[0], sy = -v[1] * sp - v[2] * cp; if (sx < x0) x0 = sx; if (sx > x1) x1 = sx; if (sy < y0) y0 = sy; if (sy > y1) y1 = sy; }
  }
  const mg = 3.5; x0 -= mg; x1 += mg; y0 -= mg; y1 += mg;
  const pw = Math.max(2, Math.ceil((x1 - x0) * res)), ph = Math.max(2, Math.ceil((y1 - y0) * res)), ax = -x0 * res, ay = -y0 * res;
  const cv = meshes.map(m => { const c = makeCanvas(pw, ph), g = c.getContext('2d'); g.setTransform(res, 0, 0, res, ax, ay); renderMesh(g, m, pal, view, {}); return c; });
  S = { cv, pw, ph, ax, ay, res, n };
  return (VFX.cache[key] = S);
}
// кадр модели рисуется вертикально: высота растягивается обратно на сжатие пола
function vfxDraw(c, S, f, x, y, k, alpha) {
  const cv = S.cv[((f % S.n) + S.n) % S.n], s = (k || 1) / S.res, sy = s / RENDER.k;
  if (alpha !== undefined && alpha < 1) { const ga = c.globalAlpha; c.globalAlpha = ga * alpha; c.drawImage(cv, x - S.ax * s, y - S.ay * sy, S.pw * s, S.ph * sy); c.globalAlpha = ga; }
  else c.drawImage(cv, x - S.ax * s, y - S.ay * sy, S.pw * s, S.ph * sy);
}
// экранный курс → кадр (модель в кадре f смотрит в мировой угол f·2π/n)
const yawFrame = (a, n) => Math.round((((a % TAU) + TAU) % TAU) / TAU * n) % n;
// тень на полу под летящим предметом
function vfxShadow(c, x, y, r, a) {
  const sp = floorRy();
  c.globalAlpha = a; c.drawImage(shadowBlob(), x - r, y - r * sp, r * 2, r * 2 * sp); c.globalAlpha = 1;
}

/* ---------- Пила: тот же съёмный венец, что и на оси руки ---------- */
const SAW_FLIGHT_TILT = 0.53;

// стальная палитра (пила, рукоять меча): тёмная сталь со стальными рёбрами (свечение её не выбеливает), акцент — цвет орудия
function steelPal(col) {
  const key = 'saw' + col;
  if (_vpal[key]) return _vpal[key];
  const base = vpal(col, true), C = hexToRgb, dc = deepen(col);
  const p = Object.assign({}, base, {
    T: Object.assign({}, base.T, ROCKET_TONES, { m: [C('#04070d'), C('#1c2636'), 0.98], a: [C(shade(dc, -0.6)), C(shade(dc, -0.12)), 0.97], d: [C('#010204'), C('#0a1019'), 0.99] }),
    ln: '#8ea2ba', ag: mixHex(dc, '#ffffff', 0.25), ls: '#4c5d73',
  });
  p.FS = fillSteps(p.T);
  return (_vpal[key] = p);
}
// дуги вращения по ободу (две «кометы») и линии скорости позади — чёткие, без свечения
function drawSaw3D(c, p, col) {
  const stage = p.sawStage || (p.kind === 'bigsaw' ? 4 : 1);
  const frames = 24;
  const sprites = vfxSprites('sawRotor' + stage + (p.relay ? 'relay' : ''), frames, (m, index) => {
    m.rx(SAW_FLIGHT_TILT);
    workshopSawRotor(m, stage, 10, index / frames * TAU, p.relay);
  }, steelPal(col));
  const frame = yawFrame(p.rot, frames);
  const dockRadius = (p.relay ? RELAY_SAW_RADIUS : WORKSHOP_SAW_RADII[stage]) * robotK(P.look, P.view === 'top' ? 'top' : 'front');
  let flight = clamp(p.t / 0.13, 0, 1);
  if (p.returning && p.w) {
    const socket = muzzleWorld(p.w);
    flight = Math.min(flight, Math.hypot(p.x - socket.x, p.y - socket.y) / (p.speed * 0.13));
  }
  // Preserve the native projectile footprint in flight and meet the mounted rim at either end.
  const radius = lerp(dockRadius, p.r * (p.kind === 'bigsaw' ? 1.25 : 1.5), flight);
  const scale = radius / 10;
  const sp = vfxSp(), cp = vfxCp();
  const ry = Math.cos(SAW_FLIGHT_TILT) * sp + Math.sin(SAW_FLIGHT_TILT) * cp;
  const speed = Math.hypot(p.vx, p.vy);
  vfxShadow(c, p.x, p.y + upY(4 * scale * cp), radius * 0.75, 0.35);
  if (speed > 40) {
    const ux = p.vx / speed, uy = p.vy / speed;
    const length = Math.min(radius * 1.65, speed * 0.05) * flight;
    c.save(); c.globalCompositeOperation = 'lighter'; c.lineCap = 'round';
    for (const side of [-1, 1]) {
      const x = p.x - uy * side * radius * .72, y = p.y + ux * side * radius * .72 * ry;
      const gradient = c.createLinearGradient(x, y, x - ux * length, y - uy * length);
      gradient.addColorStop(0, rgba(col,.48)); gradient.addColorStop(1,rgba(col,0));
      c.strokeStyle = gradient; c.lineWidth = 1; c.beginPath();
      c.moveTo(x,y); c.lineTo(x-ux*length,y-uy*length); c.stroke();
    }
    c.restore();
  }
  // muzzleWorld has already projected the axle, including its height.
  vfxDraw(c, sprites, frame, p.x, p.y, scale);
}

/* ---------- Дроны: корпус-октагон, купол, сенсор, две пушки и четыре ротора; дрон гало — кольцо вокруг кристалла ---------- */
function droneMesh(m, f, n, halo, col) {
  m.push(); m.rz(-f / n * TAU);
  if (!halo) {
    // компактный дрон: сплюснутая шестигранная бипирамида и глаз по курсу
    m.cyl(1.4, 4.6, 2.2, 3.8, 6, 'm');
    m.cyl(4.6, 1.8, 3.8, 5.6, 6, 'l');
    const g = m.glow(null, 4.5, 0, 3.8, 1.1, '#ffffff', 0.9); g.auto = true;
  } else {
    // дрон гало: тот же силуэт дрона (не путать с кристаллами опыта), сверху — светящийся излучатель
    m.cyl(1.4, 4.8, 2.2, 3.8, 8, 'm');
    m.cyl(4.8, 2.0, 3.8, 5.2, 8, 'l');
    m.poly(OCTA.v.map(v => [v[0] * 1.5, v[1] * 1.5, v[2] * 1.9 + 6.4]), OCTA.f, 'a');
    const g = m.glow(null, 0, 0, 6.4, 1.6, '#ffffff', 0.85); g.auto = true;
  }
  m.pop();
}
const DRONE_H = 9;   // высота полёта дронов над полом
const droneEmit = sz => DRONE_H + 6.4 * sz / 8 * 1.7;   // высота излучателя гало-дрона (для лазера)
function drawDrone3D(c, x, y, ang, col, sz, halo, ph, hov) {
  const S = vfxSprites((halo ? 'halo' : 'drone') + col, 16, (m, f) => droneMesh(m, f, 16, halo, deepen(col)), vpal(col));
  const k = sz / 8 * 1.7, cp = vfxCp(), lift = ((hov || 0) + Math.sin(G.time * 6 + (ph || 0)) * 1.2) * cp;
  vfxShadow(c, x, y, 6 * k, hov ? 0.3 : 0.4);
  vfxDraw(c, S, yawFrame(ang, 16), x, y - lift, k);
  c.save(); c.globalCompositeOperation = 'lighter';
  c.globalAlpha = 0.55; c.drawImage(dotSprite(col), x - 3 * k, y - 2.4 * k * cp - lift - 3 * k, 6 * k, 6 * k);   // тяга под корпусом
  c.restore();
}
// дрон на орбите вокруг корпуса: след-дуга по орбите позади (три сегмента: тонкий хвост → плотная голова), затем сам дрон
function drawDroneOrbit(c, cx, cy, a, R, dir, col, sz, halo, ph) {
  const cp = vfxCp(), oy = cy - DRONE_H * cp, cs = sheathCol(col);
  c.save(); c.globalCompositeOperation = 'lighter'; c.lineCap = 'round'; c.strokeStyle = cs;
  for (let s = 0; s < 3; s++) {
    const a0 = a - dir * (0.62 - s * 0.19), a1 = a - dir * (0.43 - s * 0.19) - dir * 0.02;
    c.globalAlpha = 0.14 + s * 0.17; c.lineWidth = 0.6 + s * 0.45;
    c.beginPath(); c.arc(cx, oy, R, Math.min(a0, a1), Math.max(a0, a1)); c.stroke();
  }
  c.restore();
  drawDrone3D(c, cx + Math.cos(a) * R, cy + Math.sin(a) * R, a + dir * Math.PI / 2, col, sz, halo, ph, DRONE_H);
}


function drawEscortDrone(c, drone, color, lift) {
  const S = vfxSprites('wingpair',16,(m,i)=>{
    m.push(); m.rz(-TAU * i / 16 - Math.PI / 2); escortDroneMesh(m,color); m.pop();
  },vpal(color));
  const bob = reduceGameMotion() ? 0 : Math.sin(G.time * 5 + drone.phase) * .85;
  vfxShadow(c,drone.x,drone.y,8,.35);
  vfxDraw(c,S,yawFrame(drone.angle,16),drone.x,drone.y - (lift + bob) * vfxCp(),1.82);
}

/* ---------- Ракета и след ---------- */
const MSL_TAIL = 7.2;
function missileMesh(m, yaw, elevation, interceptor = false) {
  m.push(); m.rz(-yaw); m.ry(Math.PI/2-elevation);
  const radius = interceptor ? WORKSHOP_INTERCEPTOR_RACK.radius * MSL_TAIL * 2 / WORKSHOP_INTERCEPTOR_RACK.length : 2.32;
  workshopRocketRound(m,radius,MSL_TAIL*2,-Infinity,interceptor);
  m.pop();
}
// инверсионный след по траектории: у сопла — горячий и белый, дальше — тонкая остывающая синевато-серая линия
function missileTrail(c, tr, w, interceptor = false) {
  if (!tr || tr.length < 2) return;
  c.save(); c.lineCap = 'round';
  const n = tr.length - 1;
  for (let i = 0; i < n; i++) {
    const q = 1 - i / n, A = tr[i], B = tr[i + 1];
    if (Math.abs(A.x - B.x) + Math.abs(A.y - B.y) > 60) break;
    c.strokeStyle = i < 3 ? rgba(interceptor ? '#efffff' : '#fff0c8', 0.85 * q)
      : rgba(interceptor ? '#72c7d4' : '#a8b8d4', 0.42 * q);
    c.lineWidth = (0.45 + 1.25 * q) * w;
    c.beginPath(); c.moveTo(A.x, A.y); c.lineTo(B.x, B.y); c.stroke();
  }
  c.restore();
}
function drawMissile3D(c, p, col, k) {
  if (p.delay > 0) return;
  k = p.rocketScale || k*1.45;
  const pal=steelPal(col), interceptor=p.src==='skyguard';
  const S=vfxSprites('rackMissile'+col,32,(m,f)=>missileMesh(m,f/32*TAU,0,interceptor),pal);
  const turn=p.launchDir ? clamp((G.time-p.launchedAt)/.22,0,1) : 1;
  const q=turn*turn*(3-2*turn);
  const sp = vfxSp(), cp = vfxCp(), a = Math.atan2(p.vy, p.vx), h = (p.h || 0) * cp;
  const ca = Math.cos(a), sa = Math.sin(a) * sp, x = p.x, y = p.y - h;
  if (p.h > 4) vfxShadow(c, p.x, p.y, 4 * k, 0.32);
  missileTrail(c, p.tr, k * (interceptor ? 0.62 : 0.8), interceptor);
  // выхлоп: узкий язык пламени с белым ядром, длина дрожит; до зажигания — нет
  if (!(p.ign > 0)) {
    const tx = x - ca * MSL_TAIL * k, ty = y - sa * MSL_TAIL * k, fl = 0.7 + 0.3 * Math.sin(G.time * 70 + p.x * 0.3);
    const L = (6 + 5 * fl) * k, W = 1.05 * k;
    c.save(); c.globalCompositeOperation = 'lighter';
    c.translate(tx, ty); c.rotate(Math.atan2(sa, ca) + Math.PI);
    c.fillStyle = rgba(sheathCol(col), 0.9); c.beginPath(); c.moveTo(0, -W); c.lineTo(L, 0); c.lineTo(0, W); c.closePath(); c.fill();
    c.fillStyle = 'rgba(255,248,225,0.95)'; c.beginPath(); c.moveTo(0, -W * 0.5); c.lineTo(L * 0.42, 0); c.lineTo(0, W * 0.5); c.closePath(); c.fill();
    c.restore();
  }
  if (turn<1) {
    const [dx,dy,dz]=p.launchDir;
    const from=Math.atan2(-dy,dx), yaw=from+angDiff(from,a)*q;
    const m=new Mesh();m.zc=0;missileMesh(m,yaw,Math.asin(clamp(dz,-1,1))*(1-q),interceptor);
    c.save();c.translate(x,y);c.scale(k,k/RENDER.k);renderMesh(c,m,pal,enemyView(),{});c.restore();
  } else vfxDraw(c,S,yawFrame(a,32),x,y,k);
}
/* ---------- Гранёный огненный шар: неровная икосфера с плоской заливкой граней (низкополигональный взрыв) ---------- */
const FBALL_R = 16;
let _lump = null;
// подразбитый икосаэдр, каждая вершина на своём радиусе — «клуб», а не кристалл
function lumpMesh() {
  if (_lump) return _lump;
  const v = ICO.v.map(p => p.slice()), f = [], mid = {};
  const mp = (a, b) => {
    const k = a < b ? a + '_' + b : b + '_' + a;
    if (mid[k] === undefined) { const p = v[a], q = v[b], x = p[0] + q[0], y = p[1] + q[1], z = p[2] + q[2], l = Math.hypot(x, y, z); v.push([x / l, y / l, z / l]); mid[k] = v.length - 1; }
    return mid[k];
  };
  for (const [a, b, c] of ICO.f) { const ab = mp(a, b), bc = mp(b, c), ca = mp(c, a); f.push([a, ab, ca], [b, bc, ab], [c, ca, bc], [ab, bc, ca]); }
  const R = v.map((p, i) => FBALL_R * (0.8 + 0.3 * (((Math.sin(i * 12.9898 + 4.1) * 43758.5453) % 1 + 1) % 1)));
  // грани делятся на два тона; весь клуб — одним примитивом с центром в начале координат (нормали наружу)
  return (_lump = { v: v.map((p, i) => [p[0] * R[i], p[1] * R[i], p[2] * R[i] * 0.92]), fl: f.filter((_, i) => i % 5 !== 2), fm: f.filter((_, i) => i % 5 === 2) });
}
// огонь: освещённые грани светло-жёлтые, теневые — красно-оранжевые; остывший шар — тот же силуэт в тёмно-красном
function firePal(col, cool) {
  const key = (cool ? 'E' : 'F') + col;
  let p = _vpal[key];
  if (p) return p;
  const C = hexToRgb, hot = mixHex(cool ? '#e8642c' : '#ffe9a8', col, 0.12), lo = mixHex(cool ? '#8a2810' : '#e0501e', col, 0.15);
  p = {
    T: { l: [C(lo), C(hot), 1], m: [C(shade(lo, cool ? -0.12 : -0.25)), C(mixHex(lo, hot, 0.62)), 1], d: [C('#2a0c06'), C(lo), 1], r: [C('#2a0c06'), C(lo), 1], a: [C(lo), C(hot), 1] },
    ln: rgba(hot, cool ? 0.22 : 0.32), ls: rgba(lo, 0.4), ag: rgba(hot, 0.3), a: col, ad: lo, e: '#ffffff', t: '#ffd36b', o: '#ffffff',
  };
  p.FS = fillSteps(p.T);
  return (_vpal[key] = p);
}
const FBALL_N = 8;
// кадры — разные повороты одного клуба; часть граней на тон темнее — пятнистость огня
function fireBallSprites(col, cool) {
  return vfxSprites((cool ? 'eball' : 'fball') + col, FBALL_N, (m, f) => { const L = lumpMesh(); m.push(); m.rz(f * 2.4); m.rx(f * 1.3); m.poly(L.v, L.fl, 'l'); m.poly(L.v, L.fm, 'm'); m.pop(); }, firePal(col, cool));
}
// t — доля прожитой жизни: шар вспухает за первые 14 %, дальше сжимается и остывает (тот же кадр в тёмно-красной палитре)
function drawFireBall(c, p, cp) {
  const t = 1 - p.life / p.max, y = p.y - p.z * cp, fr = p.rot | 0;
  const s = p.size * (t < 0.14 ? 0.45 + 0.55 * Math.sqrt(t / 0.14) : 1 - 0.6 * (t - 0.14) / 0.86) / FBALL_R;
  if (t > 0.22) vfxDraw(c, fireBallSprites(p.col, true), fr, p.x, y, s, t > 0.56 ? 1 - (t - 0.56) / 0.44 : 1);
  if (t < 0.56) vfxDraw(c, fireBallSprites(p.col), fr, p.x, y, s, t < 0.3 ? 1 : 1 - (t - 0.3) / 0.26);
}
// взрыв ракеты: звезда-вспышка, тонкое кольцо по радиусу поражения, гранёные огненные шары, искры и осколки
function missileBlast(x, y, r, col) {
  FX.star(x, y - upY(3), Math.min(r * 0.2, 9), '#ffd9a0', 0.1);
  FX.ering(x, y, r * 0.25, r, 0.3, col, 1.5, true);
  const n = FX.parts.length > 1200 ? 2 : 3;
  for (let i = 0; i < n; i++) {
    const a = rand(0, TAU), d = i ? r * rand(0.16, 0.26) : 0, big = i === 0;
    FX.add({ k: 10, x: x + Math.cos(a) * d, y: y + Math.sin(a) * d * 0.6, z: big ? r * 0.12 : rand(0, r * 0.08), vx: Math.cos(a) * r * (big ? 0 : 0.7), vy: Math.sin(a) * r * (big ? 0 : 0.45), vz: r * (big ? 0.9 : rand(0.4, 0.9)),
      life: big ? 0.5 : rand(0.36, 0.46), max: big ? 0.5 : 0.46, size: r * (big ? 0.3 : rand(0.17, 0.22)), col, drag: 3.6, rot: rand(0, FBALL_N) });
  }
  FX.sparks(x, y - upY(3), 8, '#ffd9a0', r * 6, undefined, 0, 0.24);
  FX.shards(x, y, 4, col, r * 3);
  FX.light(x, y, r * 1.6, col, 0.28, 0.24);
}

/* ---------- Импульс бластера: плазменная комета — круглая голова с белым ядром и острый затухающий хвост ----------
   края чёткие, прозрачность оболочки спадает к концу хвоста; свечение даёт общий проход bloom */
const _boltGr = {};
// градиент оболочки в локальных координатах импульса: от носа (w) до кончика хвоста (-L)
function boltGrad(c, cs, w, L) {
  const key = cs + w.toFixed(1) + '|' + L;
  let g = _boltGr[key];
  if (!g) { g = c.createLinearGradient(w, 0, -L, 0); g.addColorStop(0, rgba(cs, 0.95)); g.addColorStop(0.3, rgba(cs, 0.8)); g.addColorStop(1, rgba(cs, 0)); _boltGr[key] = g; }
  return g;
}
function drawBolt3D(c, p) {
  const col = p.col || '#46e3ff', cs = sheathCol(col), a = Math.atan2(p.vy, p.vx);
  const w = 0.6 + p.r * 0.5, L = Math.round(10 + p.r * 3.4), g = Math.min(1, p.t / 0.07);
  c.save(); c.translate(p.x, p.y); c.rotate(a);
  // вылет из ствола: хвост дорастает за 0,07 с, чтобы не торчать назад из пушки
  if (g < 1) c.scale(0.3 + 0.7 * g, 1);
  c.globalCompositeOperation = 'lighter';
  c.fillStyle = boltGrad(c, cs, w, L);
  c.beginPath(); c.arc(0, 0, w, -Math.PI / 2, Math.PI / 2); c.lineTo(-L, 0); c.closePath(); c.fill();
  c.fillStyle = 'rgba(255,255,255,0.95)';
  c.beginPath(); c.arc(0, 0, w * 0.45, -Math.PI / 2, Math.PI / 2); c.lineTo(-L * 0.55, 0); c.closePath(); c.fill();
  c.restore();
}
// попадание импульса: короткая звезда в цвет выстрела и брызги искр назад, к стрелку
function boltHit(p) {
  const col = p.col || '#46e3ff', a = Math.atan2(p.vy, p.vx);
  FX.star(p.x, p.y, 2.5 + p.r * 0.55, col, 0.09);
  FX.sparks(p.x, p.y, 3, mixHex(col, '#ffffff', 0.4), 240, a + Math.PI, 0.9, 0.14);
}

/* ---------- Ленточное оружие: короткий прямой трассер ---------- */
function drawBeltRound(c, p) {
  const px = VIEW.dpr / RENDER.z, quiet = reduceGameMotion();
  const angle = Math.atan2(p.vy * RENDER.k, p.vx);
  const birth = clamp((p.t ?? 0.035) / 0.035, 0.4, 1);
  const tail = Math.max(8 * px, p.r * 3.1) * birth * (quiet ? 0.78 : 1);
  const nose = Math.min(1.9 * px, p.r * 0.65);
  c.save(); c.translate(p.x, p.y); c.scale(1, 1 / RENDER.k); c.rotate(angle);
  c.fillStyle = '#21170e'; c.fillRect(-tail - 0.5 * px, -1.5 * px, tail + nose + px, 3 * px);
  c.fillStyle = p.col || '#ffb85d'; c.fillRect(-tail, -0.68 * px, tail + nose, 1.36 * px);
  c.fillStyle = '#fff0c0'; c.fillRect(-2.5 * px, -0.85 * px, nose + 2.5 * px, 1.7 * px);
  c.restore();
}

function beltMuzzleFlash(x, y, angle, color = '#ffb85d') {
  if (reduceGameMotion()) return;
  FX.sparks(x, y, 1, color, 95, angle, 0.18, 0.056);
}

/* ---------- Тяжёлая пушка: короткий снаряд с раскалённым сердечником ---------- */
function drawSiegeShell(c, p) {
  const px = VIEW.dpr / RENDER.z, quiet = reduceGameMotion(), r = p.r;
  const color = p.col || '#ff9361', heat = mixHex('#ff5832', color, p.secondary ? 0.64 : 0.44);
  const angle = Math.atan2(p.vy * RENDER.k, p.vx);
  const burn = clamp((p.t ?? 0.055) / 0.055, 0, 1);
  const tail = r * (p.secondary ? 1.8 : 2.55) * burn * (quiet ? 0.62 : 1);
  c.save(); c.translate(p.x, p.y); c.scale(1, 1 / RENDER.k); c.rotate(angle);
  if (p.heavy) c.scale(1.55, 0.86);
  if (tail > 0) {
    c.fillStyle = rgba(heat, quiet ? 0.47 : 0.65);
    c.beginPath(); c.moveTo(-r * 0.72 - tail, 0); c.lineTo(-r * 0.72, -r * 0.32); c.lineTo(-r * 0.72, r * 0.32); c.closePath(); c.fill();
  }

  c.beginPath(); c.moveTo(-r * 0.94, -r * 0.29); c.lineTo(-r * 0.55, -r * 0.66);
  c.lineTo(r * 0.26, -r * 0.67); c.lineTo(r * 0.96, 0); c.lineTo(r * 0.26, r * 0.67);
  c.lineTo(-r * 0.55, r * 0.66); c.lineTo(-r * 0.94, r * 0.29); c.closePath();
  c.fillStyle = '#3e2523'; c.fill();
  c.lineJoin = 'round'; c.strokeStyle = '#130e11'; c.lineWidth = 2.7 * px; c.stroke();
  c.strokeStyle = rgba(color, 0.64); c.lineWidth = 0.9 * px; c.stroke();

  c.beginPath(); c.moveTo(-r * 0.59, -r * 0.30); c.lineTo(r * 0.24, -r * 0.43);
  c.lineTo(r * 0.72, 0); c.lineTo(r * 0.24, r * 0.43); c.lineTo(-r * 0.59, r * 0.30); c.closePath();
  c.fillStyle = heat; c.fill();
  c.beginPath(); c.moveTo(-r * 0.25, -r * 0.14); c.lineTo(r * 0.25, -r * 0.23); c.lineTo(r * 0.57, 0);
  c.lineTo(r * 0.22, r * 0.19); c.lineTo(-r * 0.25, r * 0.14); c.closePath();
  c.fillStyle = '#fff0c0'; c.fill();
  c.restore();
}

function siegeMuzzleFlash(x, y, angle, color = '#ff9361') {
  if (reduceGameMotion()) return;
  FX.mflash(x, y, angle, 5.7, color);
  FX.sparks(x, y, 2, color, 112, angle, 0.27, 0.08);
}

function siegeShellImpact(x, y, radius, angle, color = '#ff9361') {
  const quiet = reduceGameMotion(), blast = radius > 0;
  if (quiet) FX.dot(x, y, 0, 0, 0.105, blast ? 3.8 : 2.8, color, 0);
  else {
    FX.star(x, y, blast ? 4.2 : 3.1, color, 0.096);
    FX.sparks(x, y, blast ? 3 : 2, color, 107, angle + Math.PI, 0.65, 0.10);
  }
  if (blast) FX.ring(x, y, radius, radius, 0.20, '#ffe2b5', 1.65);
}

/* ---------- Дуговой заряд: тень, место падения и капсула ---------- */
function drawArcChargeTarget(c, p) {
  const px = VIEW.dpr / RENDER.z, color = p.col || '#ffe09a';
  const quiet = reduceGameMotion(), progress = clamp(p.t / p.max, 0, 1);
  c.save();
  if (p.h > 2) vfxShadow(c, p.x, p.y, p.secondary ? 5.5 : 7.5, quiet ? 0.28 : 0.25);
  c.lineCap = c.lineJoin = 'round';
  c.setLineDash([(p.secondary ? 4.5 : 8) * px, 5.5 * px]);
  c.beginPath(); c.arc(p.tx, p.ty, p.r, 0, TAU);
  c.strokeStyle = 'rgba(29,21,18,0.87)'; c.lineWidth = 3.7 * px; c.stroke();
  c.strokeStyle = rgba(color, quiet ? 0.86 : 0.67 + 0.28 * progress); c.lineWidth = 1.5 * px; c.stroke();
  c.setLineDash([]);
  if (p.focus) {
    c.beginPath(); c.arc(p.tx, p.ty, p.focus, 0, TAU);
    c.strokeStyle = 'rgba(27,18,18,0.87)'; c.lineWidth = 3.9 * px; c.stroke();
    c.strokeStyle = color; c.lineWidth = 1.9 * px; c.stroke();
  }
  c.translate(p.tx, p.ty); c.scale(px, px);
  c.beginPath(); c.moveTo(0, -5); c.lineTo(5, 0); c.lineTo(0, 5); c.lineTo(-5, 0); c.closePath();
  // Leave short sight marks clear of a machine covering the center.
  const reach = Math.min(20, p.r / px * 0.55);
  for (const s of [-1, 1]) {
    c.moveTo(s * reach, 0); c.lineTo(s * (reach - 5), 0);
    c.moveTo(0, s * reach); c.lineTo(0, s * (reach - 4));
  }
  c.strokeStyle = '#231916'; c.lineWidth = 3.5; c.stroke();
  c.strokeStyle = color; c.lineWidth = 1.5; c.stroke();
  c.restore();
}

function drawArcCharge(c, p) {
  const px = VIEW.dpr / RENDER.z, color = p.col || '#ffe09a', quiet = reduceGameMotion();
  const travel = clamp(p.t / p.max, 0, 1);
  const r = Math.max((p.focus ? 7 : p.secondary ? 4.8 : 6) * px, p.focus ? 7.3 : p.secondary ? 5.1 : 6.3);
  const dx = p.tx - p.x, dy = (p.ty - p.y) * RENDER.k;
  const angle = Math.atan2(dy, dx) + (quiet ? 0 : (travel - 0.5) * 0.92);
  c.save(); c.translate(p.x, p.y - upY(Math.max(0, p.h))); c.scale(1, 1 / RENDER.k); c.rotate(angle);
  c.lineJoin = c.lineCap = 'round';
  if (!quiet && p.h > 3) {
    c.beginPath(); c.moveTo(-r * 1.0, 0); c.lineTo(-r * 1.95, 0);
    c.moveTo(-r * 1.05, r * 0.29); c.lineTo(-r * 1.58, r * 0.36);
    c.strokeStyle = rgba(color, 0.43); c.lineWidth = 1.1 * px; c.stroke();
  }

  c.beginPath(); c.moveTo(-r, -r * 0.37); c.lineTo(-r * 0.53, -r * 0.66); c.lineTo(r * 0.59, -r * 0.66);
  c.lineTo(r, -r * 0.34); c.lineTo(r, r * 0.34); c.lineTo(r * 0.59, r * 0.66);
  c.lineTo(-r * 0.53, r * 0.66); c.lineTo(-r, r * 0.37); c.closePath();
  c.fillStyle = '#463127'; c.fill();
  c.strokeStyle = '#161113'; c.lineWidth = 2.9 * px; c.stroke();
  c.strokeStyle = rgba(color, 0.88); c.lineWidth = 1.1 * px; c.stroke();

  // The central collar distinguishes the lobbed charge from a pointed shell.
  c.fillStyle = color; c.fillRect(-r * 0.27, -r * 0.65, r * 0.54, r * 1.3);
  c.fillStyle = '#fff3d3'; c.fillRect(-r * 0.27, -r * 0.49, r * 0.54, r * 0.24);
  if (p.focus) c.fillRect(r * 0.40, -r * 0.53, r * 0.19, r * 1.06);
  c.restore();
}

function arcChargeImpact(x, y, r, color = '#ffe09a', focus = 0) {
  if (r > 0) FX.ring(x, y, r, r, 0.22, mixHex(color, '#fff7e5', 0.47), 1.65);
  if (focus > 0) FX.ring(x, y, focus * 0.65, focus, 0.14, '#fff3d3', 2.15);
  if (reduceGameMotion()) FX.dot(x, y, 0, 0, 0.115, 4, color, 0);
  else {
    FX.star(x, y, 4.6, color, 0.10);
    FX.sparks(x, y, 3, color, 114, undefined, 0, 0.11);
  }
}

/* ---------- Криополе: ледяная кромка и несколько крупных изломов ---------- */
function drawCryoField(c, a) {
  const { x, y, r } = a, px = VIEW.dpr / RENDER.z;
  const quiet = reduceGameMotion(), color = a.col || CRYO_FIELD_COLOR;
  const fade = quiet ? 1 : (0.62 + 0.38 * seg(a.t, 0, 0.18)) * (0.28 + 0.72 * seg(a.life, 0, 0.34));
  const pulse = quiet ? 0 : 1 - clamp((a.t - (a.nextPulse - CRYO_FIELD_TICK)) / CRYO_FIELD_TICK, 0, 1);
  c.save(); c.lineCap = c.lineJoin = 'round';
  c.beginPath(); c.arc(x, y, r, 0, TAU);
  c.fillStyle = rgba('#60b9ff', 0.094 * fade); c.fill();
  c.strokeStyle = rgba('#071b29', 0.90 * fade); c.lineWidth = 3.6 * px; c.stroke();
  c.strokeStyle = rgba(color, 0.65 * fade); c.lineWidth = 1.45 * px; c.stroke();

  // Bright frost gathers on short stretches of the same physical circumference.
  c.beginPath();
  const gap = Math.min(0.17, 9 * px / r);
  for (let i = 0; i < 6; i++) {
    const angle = i * TAU / 6 + Math.PI / 12;
    c.moveTo(x + Math.cos(angle - gap) * r, y + Math.sin(angle - gap) * r);
    c.arc(x, y, r, angle - gap, angle + gap);
  }
  c.strokeStyle = rgba(color, (0.84 + 0.12 * pulse) * fade); c.lineWidth = 2.45 * px; c.stroke();

  // The six teeth brighten on each frost tick, inside the fixed hit boundary.
  c.beginPath();
  for (let i = 0; i < 6; i++) {
    const ang = i * TAU / 6 + Math.PI / 12, dx = Math.cos(ang), dy = Math.sin(ang);
    const inner = r - Math.min(7 * px, r * 0.16);
    const width = Math.min(5 * px, r * 0.12);
    c.moveTo(x + inner * dx - width * dy, y + inner * dy + width * dx);
    c.lineTo(x + (r - 2 * px) * dx, y + (r - 2 * px) * dy);
    c.lineTo(x + inner * dx + width * dy, y + inner * dy - width * dx);
  }
  c.strokeStyle = rgba(color, (0.55 + 0.25 * pulse) * fade); c.lineWidth = 1.4 * px; c.stroke();

  // Open forks read as ice fractures even when the middle of the field is crowded.
  c.beginPath();
  const fractures = a.rank === 5 ? 4 : 3;
  for (let i = 0; i < fractures; i++) {
    const angle = i * TAU / fractures + Math.PI / 9, dx = Math.cos(angle) * r, dy = Math.sin(angle) * r;
    const jointX = x + dx * 0.49 + dy * 0.08, jointY = y + dy * 0.49 - dx * 0.08;
    c.moveTo(x + dx * 0.32, y + dy * 0.32); c.lineTo(jointX, jointY);
    c.lineTo(x + dx * 0.71 + dy * 0.035, y + dy * 0.71 - dx * 0.035);
    c.moveTo(jointX, jointY); c.lineTo(x + dx * 0.58 - dy * 0.13, y + dy * 0.58 + dx * 0.13);
  }
  c.strokeStyle = rgba(color, 0.49 * fade); c.lineWidth = 1.45 * px; c.stroke();
  c.restore();
}

function cryoFieldCast(x, y, tx, ty, r, color = CRYO_FIELD_COLOR) {
  const quiet = reduceGameMotion();
  FX.beam(x, y, tx, ty, quiet ? 1.05 : 1.55, quiet ? 0.105 : 0.15, color);
  if (!quiet) FX.sparks(tx, ty, 3, color, Math.min(88, r * 0.95), undefined, 0, 0.11);
}

/* ---------- Лазерный треугольник ---------- */
// The workshop apex faces +Y. Flight defines zero rotation along +X.
const LASER_TRIANGLE_VERTICES = WORKSHOP_TRIGON_POINTS.map(([x, y]) => [y, -x]);

function flyingTriangleVertices(x, y, radius, rotation, width = 1) {
  const cos = Math.cos(rotation), sin = Math.sin(rotation);
  return LASER_TRIANGLE_VERTICES.map(([u, v]) => [x + radius * (u * cos - v * width * sin),
    y + radius * (u * sin + v * width * cos)]);
}

function traceTriangle(c, vertices) {
  c.moveTo(...vertices[0]); c.lineTo(...vertices[1]); c.lineTo(...vertices[2]); c.closePath();
}

function triangleProjection(vertices) {
  const [nose, left, right] = vertices;
  const x = (nose[0] + left[0] + right[0]) / 3, y = (nose[1] + left[1] + right[1]) / 3;
  const sideX = (right[0] - left[0]) / Math.sqrt(3), sideY = (right[1] - left[1]) / Math.sqrt(3);
  const noseX = nose[0] - x, noseY = nose[1] - y;
  return ([u, v], height = 0) => [x + u * sideX + v * noseX, y + u * sideY + v * noseY - height];
}

function triangleFlightVertices(p, quiet) {
  const bank = !quiet && p.phase === 'turn' ? Math.sin(Math.PI * (p.turn || 0)) : 0;
  return flyingTriangleVertices(p.x, p.y - upY(p.r * bank * 0.16), p.r, p.rot, 1 - 0.25 * bank);
}

function triangleBlendSeat(mounted, flying, progress) {
  if (progress === 0) return mounted;
  const axes = vertices => {
    const [nose, left, right] = vertices;
    const x = (nose[0] + left[0] + right[0]) / 3, y = (nose[1] + left[1] + right[1]) / 3;
    const dx = nose[0] - x, dy = (nose[1] - y) * RENDER.k;
    const angle = Math.atan2(dy, dx), length = Math.hypot(dx, dy);
    const sx = (right[0] - left[0]) / Math.sqrt(3), sy = (right[1] - left[1]) * RENDER.k / Math.sqrt(3);
    const cos = Math.cos(angle), sin = Math.sin(angle);
    return { x, y, angle, length, shear: sx * cos + sy * sin, width: -sx * sin + sy * cos };
  };
  // Keep the nose facing through the turn rather than interpolating opposite
  // corners directly. The aperture stays open even during a half-turn into the cradle.
  const a = axes(mounted), b = axes(flying), angle = a.angle + angDiff(a.angle, b.angle) * progress;
  const cos = Math.cos(angle), sin = Math.sin(angle);
  const width = lerp(a.width, b.width, progress), shear = lerp(a.shear, b.shear, progress);
  const length = lerp(a.length, b.length, progress);
  const x = lerp(a.x, b.x, progress), y = lerp(a.y, b.y, progress);
  return WORKSHOP_TRIGON_POINTS.map(([u, v]) => [x + (u * shear + v * length) * cos - u * width * sin,
    y + ((u * shear + v * length) * sin + u * width * cos) / RENDER.k]);
}

function laserTriangleSeatPose(p, px, flying = triangleFlightVertices(p, reduceGameMotion())) {
  const reach = p.r + 14 * px;
  if (!p.w || p.phase === 'turn' || (p.phase === 'out' && p.travel > reach)) return null;
  const { pa } = playerPoints(), tag = 'trigonSeat' + p.w.slot + Number(Boolean(p.secondary));
  const seat = pa[tag];
  if (!seat) return null;
  const distance = Math.hypot(p.x - P.x - seat.x, (p.y - P.y) * RENDER.k - seat.y);
  if (distance >= reach) return null;
  const tips = [pa[tag + 'Tip0'], pa[tag + 'Tip1'], pa[tag + 'Tip2']];
  if (tips.some(tip => !tip)) return null;

  const mounted = tips.map(tip => [P.x + tip.x, P.y + upY(tip.y)]);
  const [a, b, c] = mounted;
  if ((b[0] - a[0]) * (c[1] - a[1]) < (b[1] - a[1]) * (c[0] - a[0])) [mounted[1], mounted[2]] = [mounted[2], mounted[1]];
  const progress = ease.inOutCubic(distance / reach);
  const radius = Math.max(...tips.map(tip => Math.hypot(tip.x - seat.x, tip.y - seat.y)));
  return { vertices: triangleBlendSeat(mounted, flying, progress), radius: lerp(radius, p.r, progress), progress };
}

function drawLaserTriangleTrail(c, p, vertices, color, px, quiet, seating) {
  if (!p.tr?.length || p.phase === 'dock' || seating < 0.2) return;
  const past = p.tr.slice(0, quiet ? 4 : p.secondary ? 10 : 14);
  const tail = past.at(-1);
  const extent = Math.hypot(tail.x - p.x, tail.y - p.y) + p.r * 3;
  const frames = past.map(({ x, y, rotation, bank = 0 }) => triangleProjection(flyingTriangleVertices(x,
    y - upY(quiet ? 0 : p.r * bank * 0.16), p.r, rotation, 1 - (quiet ? 0 : bank * 0.25))));
  const project = triangleProjection(vertices);
  c.save();
  c.beginPath(); c.rect(p.x - extent, p.y - extent, extent * 2, extent * 2);
  traceTriangle(c, vertices); c.clip('evenodd');
  const coreCount = Math.ceil(frames.length * 0.55);
  const spread = quiet ? 1 : p.secondary ? 2 : 3.1;
  const core = mixHex(color, '#ffffff', 0.55);
  for (const emitter of [[-0.64, -0.39], [0.64, -0.39]]) {
    const points = [project(emitter), ...frames.map(frame => frame(emitter))];
    const normals = points.map((_, i) => {
      const [x0, y0] = points[Math.max(0, i - 1)], [x1, y1] = points[Math.min(points.length - 1, i + 1)];
      // Calculate the perpendicular in the same projected space as the flight frame.
      const dx = x1 - x0, dy = (y1 - y0) * RENDER.k;
      const length = Math.hypot(dx, dy) || 1;
      return [-dy / length, dx / (length * RENDER.k)];
    });
    const ribbon = (i, start, end) => {
      const [ax, ay] = points[i], [bx, by] = points[i + 1];
      const [nx, ny] = normals[i], [mx, my] = normals[i + 1];
      c.beginPath();
      c.moveTo(ax + nx * start, ay + ny * start); c.lineTo(bx + mx * end, by + my * end);
      c.lineTo(bx - mx * end, by - my * end); c.lineTo(ax - nx * start, ay - ny * start);
      c.closePath(); c.fill();
    };
    for (let i = 0; i < frames.length; i++) {
      const fade = 1 - i / frames.length;
      const next = 1 - (i + 1) / frames.length;
      c.fillStyle = rgba(color, fade * fade * seating * (quiet ? 0.52 : 0.79));
      ribbon(i, (1 + fade * spread) * px / 2, next > 0 ? (1 + next * spread) * px / 2 : 0);
      if (!quiet && i < coreCount) {
        c.fillStyle = rgba(core, 0.72 * seating * fade);
        ribbon(i, (0.55 + 0.76 * fade) * px / 2, i + 1 < coreCount ? (0.55 + 0.76 * next) * px / 2 : 0);
      }
    }
  }
  c.restore();
}

function triangleRailPulse(c, points, project, start, end) {
  const spans = points.length - 1;
  for (let i = 0; i < spans; i++) {
    const from = Math.max(0, start * spans - i), to = Math.min(1, end * spans - i);
    if (from >= to) continue;
    const a = points[i], b = points[i + 1];
    const onRail = t => project([lerp(a[0], b[0], t), lerp(a[1], b[1], t)]);
    c.moveTo(...onRail(from)); c.lineTo(...onRail(to));
  }
}

function drawLaserTriangle(c, p) {
  const px = VIEW.dpr / RENDER.z;
  const quiet = reduceGameMotion(), flying = triangleFlightVertices(p, quiet);
  const seat = laserTriangleSeatPose(p, px, flying), vertices = seat?.vertices || flying;
  const longReach = p.src === 'longcurve';
  const color = trigonFrameColor(p.col, p.secondary, longReach);
  const tones = trigonFrameTones(color, p.secondary, longReach, p.editionGrade);
  const radius = seat?.radius ?? p.r, blend = seat?.progress ?? 1;
  const unit = px * clamp(radius / (17 * px), 0.4, 1);
  const project = triangleProjection(vertices);
  const { blocks, traces } = trigonFrameLayout(p.stage, p.secondary, longReach);
  const wake = p.phase === 'back' ? mixHex(color, longReach ? '#fff1be' : '#87cfff', 0.49) : color;
  drawLaserTriangleTrail(c, p, vertices, wake, px, quiet, blend);
  c.save(); c.lineJoin = 'round'; c.lineCap = 'round';
  const face = (points, height) => {
    c.beginPath(); c.moveTo(...project(points[0], height));
    for (let i = 1; i < points.length; i++) c.lineTo(...project(points[i], height));
    c.closePath();
  };
  for (const { points, depth } of blocks) {
    const offset = -upY(radius * depth);
    face(points, offset);
    c.fillStyle = '#0a1422'; c.fill();
    c.fillStyle = '#162437';
    for (let i = 0; i < points.length; i++) {
      const a = points[i], b = points[(i + 1) % points.length];
      c.beginPath(); c.moveTo(...project(a, 0)); c.lineTo(...project(b, 0));
      c.lineTo(...project(b, offset)); c.lineTo(...project(a, offset)); c.closePath(); c.fill();
    }
  }
  const edge = mixHex(tones.outline, '#657d94', 0.62);
  for (const { points, tone } of blocks) {
    face(points, 0);
    c.fillStyle = tones[tone]; c.fill();
    c.strokeStyle = edge; c.lineWidth = 0.92 * unit; c.stroke();
  }
  for (const { points, kind } of traces) {
    c.beginPath(); c.moveTo(...project(points[0]));
    for (let i = 1; i < points.length; i++) c.lineTo(...project(points[i]));
    if (kind === 'seam') {
      c.strokeStyle = edge; c.lineWidth = 0.86 * unit; c.stroke();
      continue;
    }
    if (kind === 'contact') {
      c.strokeStyle = tones.contact; c.lineWidth = 1.7 * unit; c.stroke();
      continue;
    }
    c.strokeStyle = color; c.lineWidth = (kind === 'beam' ? 1.97 : 1.58) * unit; c.stroke();
    c.strokeStyle = tones.core; c.lineWidth = (kind === 'beam' ? 0.76 : 0.9) * unit; c.stroke();
    if (!quiet && kind === 'beam' && blend > 0.65) {
      const pos = ((p.t || 0) * (p.phase === 'turn' ? 3.7 : 2.45)) % 1;
      const from = p.phase === 'back' ? 1 - pos : pos;
      c.beginPath();
      triangleRailPulse(c, points, project, clamp(from - 0.11, 0, 1), clamp(from + 0.11, 0, 1));
      c.strokeStyle = '#f7ffff'; c.lineWidth = 1.2 * unit; c.stroke();
    }
  }
  c.restore();
}

function triangleLaunchCue(p) {
  const quiet = reduceGameMotion();
  const color = trigonFrameColor(p.col, p.secondary, p.src === 'longcurve');
  const length = quiet ? 8 : p.secondary ? 13 : 18;
  for (const side of [-1, 1]) {
    const x = p.x - p.dirY * 3.7 * side, y = p.y + p.dirX * 3.7 * side;
    FX.beam(x, y, x + p.dirX * length, y + p.dirY * length, 1.25, 0.11, color);
  }
}

function triangleCutCue(p, e, x, y, distance) {
  if (G.time < (p.visualCutAfter || 0)) return;
  const dx = p.x - x, dy = p.y - y, travel = Math.hypot(dx, dy);
  if (!travel) return;
  const quiet = reduceGameMotion();
  p.visualCutAfter = G.time + (quiet ? 0.13 : 0.072);
  const contactX = x + dx * distance / travel, contactY = y + dy * distance / travel;
  const sx = lerp(contactX, e.x, 0.63), sy = lerp(contactY, bodyY(e), 0.63);
  const hardReturn = p.src === 'longcurve' && p.phase === 'back';
  const span = (quiet ? 6.5 : hardReturn ? 16.5 : p.secondary ? 9 : 13) / travel;
  const color = trigonFrameColor(p.col, p.secondary, p.src === 'longcurve');
  FX.beam(sx - dy * span, sy + dx * span, sx + dy * span, sy - dx * span, hardReturn ? 2.4 : 1.8, 0.11, color);
  if (!quiet) FX.beam(sx + (dx - dy * 0.45) * span, sy + (dy + dx * 0.45) * span,
    sx + (dx + dy * 0.45) * span, sy + (dy - dx * 0.45) * span, 1.05, 0.105, color);
}

function triangleLatchCue(p) {
  const { pa } = playerPoints();
  const tag = 'trigonSeat' + p.w.slot + Number(Boolean(p.secondary));
  const left = pa[tag + 'Tip1'], right = pa[tag + 'Tip2'];
  if (!left || !right) return;
  const color = trigonFrameColor(p.col, p.secondary, p.src === 'longcurve');
  const y1 = P.y + upY(left.y), y2 = P.y + upY(right.y), x1 = P.x + left.x, x2 = P.x + right.x;
  FX.beam(x1, y1, lerp(x1, x2, 0.28), lerp(y1, y2, 0.28), 1.35, 0.13, color);
  FX.beam(x2, y2, lerp(x2, x1, 0.28), lerp(y2, y1, 0.28), 1.35, 0.13, color);
  if (!reduceGameMotion()) {
    FX.star((x1 + x2) / 2, (y1 + y2) / 2, 4.5, color, 0.09);
  }
}

/* ---------- Плазменная сфера аннигилятора: икосаэдр, вращается, вокруг — треск ---------- */
function drawOrb3D(c, p) {
  const S = vfxSprites('orb', 8, (m, f) => { m.push(); m.rx(0.5); m.rz(f / 8 * TAU / 5); m.poly(ICO.v.map(v => { const l = Math.hypot(v[0], v[1], v[2]) || 1; return [v[0] / l * 5, v[1] / l * 5, v[2] / l * 5]; }), ICO.f, f % 2 ? 'l' : 'a'); m.pop(); }, vpal(p.col || '#bff6ff'));
  const k = p.r / 5;
  c.save(); c.globalCompositeOperation = 'lighter';
  c.globalAlpha = 0.35; c.drawImage(dotSprite(p.col), p.x - p.r * 1.5, p.y - p.r * 1.5, p.r * 3, p.r * 3);
  c.restore();
  vfxDraw(c, S, Math.floor(G.time * 14 + p.x * 0.1), p.x, p.y, k * 1.25);

}

/* ---------- Мина: диск с куполом, кольцом и тремя упорами; бомбочка кластера; ледяной осколок ---------- */

// мина: шестигранный корпус с цветной полосой, купол-детонатор, три лапы-упора. Падает с подскоком,
// раскрывается; на взводе от неё расходится тонкое кольцо до радиуса срабатывания и остаётся пунктир
function drawMine3D(c, a) {
  const S = vfxSprites('mine' + a.col + (a.routeMine ? 'route' : ''), 1, m => {
    if (a.routeMine) { routeMineMesh(m,a.col); return; }
    m.cyl(5.2, 5.6, 0, 1.5, 6, 'd');
    m.cyl(5.75, 5.75, 0.55, 1.05, 6, 'a');
    m.cyl(3.0, 1.8, 1.5, 3.0, 6, 'm');
    for (let i = 0; i < 3; i++) { const an = i * TAU / 3 + 0.5; m.strut([Math.cos(an) * 4.8, Math.sin(an) * 4.8, 0.6], [Math.cos(an) * 7.6, Math.sin(an) * 7.6, 0], 0.55, 0.38, 4, 'm'); }
  }, vpal(a.col));
  const u = clamp(a.t / a.arm, 0, 1), armed = a.t >= a.arm, cp = vfxCp();
  const trail = Number.isFinite(a.dropX) && Number.isFinite(a.dropY), quietTrail = trail && reduceGameMotion();
  const settle = trail ? ease.outCubic(seg(a.t, 0, 0.19)) : 0;
  const drop = !trail && a.t < 0.22 ? (1 - ease.outBounce(a.t / 0.22)) * 14 : 0;
  const x = trail ? lerp(a.dropX, a.x, settle) : a.x;
  const y = trail ? lerp(a.dropY, a.y, settle) : a.y - drop * cp;
  const K = trail ? 1.75 : 1.75 * (0.7 + 0.3 * ease.outBack(clamp(a.t / 0.3, 0, 1)));
  if (armed) {
    const ta = a.t - a.arm;
    c.save(); c.globalCompositeOperation = 'lighter';
    if (ta < 0.35 && !quietTrail) { const v = ease.outCubic(ta / 0.35); c.strokeStyle = rgba(a.col, 0.8 * (1 - v)); c.lineWidth = 1.4; c.beginPath(); c.arc(a.x, a.y, 6 + (a.r - 6) * v, 0, TAU); c.stroke(); }
    c.strokeStyle = rgba(a.col, 0.22); c.lineWidth = 1; c.setLineDash([3, 5]); c.lineDashOffset = quietTrail ? 0 : -G.time * 6;
    c.beginPath(); c.arc(a.x, a.y, a.r, 0, TAU); c.stroke(); c.setLineDash([]);
    c.restore();
  }
  vfxShadow(c, a.x, a.y, 10, 0.4);
  vfxDraw(c, S, 0, x, y, K);
  // огонёк детонатора: при взведении мигает красным всё чаще
  const blink = armed && !trail && Math.sin(G.time * 12 + a.x) > 0, ly = y - 3.2 * K * cp;
  const relayLeft = a.trailRelayAt - G.time;
  const relay = trail && armed && relayLeft > 0 && relayLeft <= MINE_LAYER_RELAY_DELAY + 1e-8;
  c.save(); c.globalCompositeOperation = 'lighter';
  c.fillStyle = relay ? '#fff0bd' : blink ? '#ff4d5e' : armed ? a.col : rgba(a.col, 0.4 + 0.6 * u);
  c.beginPath(); c.arc(x, ly, relay ? 2.25 : blink ? 2.2 : 1.6, 0, TAU); c.fill();
  if (blink) { c.strokeStyle = rgba('#ff4d5e', 0.6); c.lineWidth = 1; c.beginPath(); c.arc(a.x, ly, 4.5, 0, TAU); c.stroke(); }
  c.restore();
}
function drawBomblet3D(c, p) {
  const S = vfxSprites('bomblet', 8, (m, f) => { m.push(); m.t(0, 0, 2.5); m.rx(f / 8 * TAU); m.ry(0.6); m.cyl(1.6, 1.6, -1.6, 1.0, 8, 'm'); m.cyl(1.6, 0.3, 1.0, 2.4, 8, 'a'); m.cyl(1.0, 1.0, -2.4, -1.6, 6, 'd'); m.pop(); }, vpal('#fff08a'));
  c.save(); c.globalCompositeOperation = 'lighter'; c.drawImage(dotSprite('#fff08a'), p.x - 5, p.y - 5, 10, 10); c.restore();
  vfxDraw(c, S, Math.floor(p.t * 24), p.x, p.y, 1.35);
}
function drawShard3D(c, p) {
  const S = vfxSprites('shard', 16, (m, f) => { m.push(); m.t(0, 0, 3); m.rz(-f / 16 * TAU); m.poly(OCTA.v.map(v => [v[0] * 6, v[1] * 1.7, v[2] * 1.7]), OCTA.f, f % 2 ? 'l' : 'a'); m.pop(); }, vpal('#8fe8ff'));
  c.save(); c.globalCompositeOperation = 'lighter'; c.drawImage(dotSprite('#8fe8ff'), p.x - 6, p.y - 6, 12, 12); c.restore();
  vfxDraw(c, S, yawFrame(Math.atan2(p.vy, p.vx), 16), p.x, p.y, 1.35);
}

/* ---------- Взрывы: объёмный огненный шар, дым, обломки по баллистике ---------- */
const _fireSpr = {};
function fireSprite(col) {
  let s = _fireSpr[col];
  if (s) return s;
  s = makeCanvas(64, 64);
  const c = s.getContext('2d'), g = c.createRadialGradient(24, 21, 1, 30, 30, 30);
  g.addColorStop(0, '#fffbe8'); g.addColorStop(0.18, mixHex('#ffe08a', col, 0.2)); g.addColorStop(0.45, mixHex('#ff9a3d', col, 0.35)); g.addColorStop(0.75, mixHex('#c2361b', col, 0.3)); g.addColorStop(0.93, rgba(mixHex('#5a1208', col, 0.2), 0.85)); g.addColorStop(1, 'rgba(40,8,4,0)');
  c.fillStyle = g; c.beginPath(); c.arc(30, 30, 30, 0, TAU); c.fill();
  return (_fireSpr[col] = s);
}
let _smokeSpr = null;
function smokeSprite() {
  if (_smokeSpr) return _smokeSpr;
  const s = makeCanvas(64, 64), c = s.getContext('2d'), g = c.createRadialGradient(24, 22, 2, 32, 32, 31);
  g.addColorStop(0, 'rgba(150,162,182,0.85)'); g.addColorStop(0.45, 'rgba(72,82,100,0.75)'); g.addColorStop(0.8, 'rgba(36,42,54,0.45)'); g.addColorStop(1, 'rgba(20,24,32,0)');
  c.fillStyle = g; c.fillRect(0, 0, 64, 64);
  return (_smokeSpr = s);
}
function chunkSprites() {
  return vfxSprites('chunk', 8, (m, f) => { m.push(); m.rx(f / 8 * TAU); m.rz(f * 0.7); m.poly([[2.2, 0, 0], [-1.2, 1.8, 0.4], [-1, -1.6, 0.9], [0.2, 0.2, -2]], [[0, 1, 2], [0, 1, 3], [0, 2, 3], [1, 2, 3]], f % 2 ? 'm' : 'd'); m.pop(); }, vpal('#ffb36b', true));
}
/* ---------- Языки пламени: капля с раскалённым низом, для огненных луж ---------- */
const _flameSpr = {};
function flameSprite(col) {
  let s = _flameSpr[col];
  if (s) return s;
  s = makeCanvas(32, 48);
  const c = s.getContext('2d'), g = c.createLinearGradient(0, 46, 0, 2);
  g.addColorStop(0, 'rgba(255,250,225,0.95)'); g.addColorStop(0.3, rgba(mixHex('#ffd36b', col, 0.4), 0.9)); g.addColorStop(0.65, rgba(col, 0.6)); g.addColorStop(1, rgba(col, 0));
  c.fillStyle = g;
  c.beginPath(); c.moveTo(16, 2); c.bezierCurveTo(30, 20, 30, 34, 26, 40); c.bezierCurveTo(22, 47, 10, 47, 6, 40); c.bezierCurveTo(2, 34, 2, 20, 16, 2); c.fill();
  return (_flameSpr[col] = s);
}
function drawFirePool(c, a) {
  const q = Math.min(1, a.life / a.max * 3), col = a.col || '#ff5a1f', t = G.time, ry = floorRy();
  // зона: тонкий эллипс по краю и едва заметная заливка — без светящегося пятна
  c.globalAlpha = q;
  c.fillStyle = rgba(col, 0.1); c.strokeStyle = rgba(col, 0.42); c.lineWidth = 1;
  c.beginPath(); c.ellipse(a.x, a.y, a.r, a.r * ry, 0, 0, TAU); c.fill(); c.stroke();
  // языки пламени: две плоские грани (освещённая и теневая) и светлая сердцевина; дальние рисуются первыми
  const lit = mixHex(col, '#ffd36b', 0.5), dark = mixHex(col, '#b8301a', 0.45), core = '#fff1c4', n = a.r > 40 ? 6 : 4, F = [];
  for (let i = 0; i < n; i++) {
    const ph = (t * 1.5 + i / n + a.x * 0.013) % 1, k = 0.8 + 0.4 * ((i * 0.618 + a.y * 0.007) % 1);
    F.push({ x: a.x + Math.cos(i * 2.4 + a.y) * a.r * 0.52, y: a.y + Math.sin(i * 1.7 + a.x) * a.r * 0.52 * ry, h: a.r * k * (0.25 + 0.75 * Math.sin(ph * Math.PI)), al: ph > 0.8 ? (1 - ph) / 0.2 : 1, sw: Math.sin(t * 7 + i * 1.9) * 0.35 });
  }
  F.sort((u, v) => u.y - v.y);
  for (const f of F) {
    const h = upY(f.h), w = Math.max(2.4, f.h * 0.34), tx = f.x + f.sw * w;
    c.globalAlpha = q * f.al;
    // капля из семи вершин: пузатый низ, сужение и изогнутый кончик; шов по оси делит её на две грани
    const b0 = f.y + w * 0.3 * ry, mx = f.x + (tx - f.x) * 0.35;
    c.fillStyle = lit; c.beginPath(); c.moveTo(f.x, b0); c.lineTo(f.x - w * 0.85, f.y); c.lineTo(f.x - w, f.y - h * 0.26); c.lineTo(mx - w * 0.55, f.y - h * 0.6); c.lineTo(tx, f.y - h); c.lineTo(mx, f.y - h * 0.5); c.closePath(); c.fill();
    c.fillStyle = dark; c.beginPath(); c.moveTo(f.x, b0); c.lineTo(mx, f.y - h * 0.5); c.lineTo(tx, f.y - h); c.lineTo(mx + w * 0.5, f.y - h * 0.62); c.lineTo(f.x + w * 0.95, f.y - h * 0.24); c.lineTo(f.x + w * 0.8, f.y); c.closePath(); c.fill();
    c.fillStyle = core; c.beginPath(); c.moveTo(f.x, b0 - w * 0.1); c.lineTo(f.x - w * 0.5, f.y - h * 0.08); c.lineTo(f.x - w * 0.42, f.y - h * 0.3); c.lineTo(f.x + (tx - f.x) * 0.5, f.y - h * 0.55); c.lineTo(f.x + w * 0.4, f.y - h * 0.28); c.lineTo(f.x + w * 0.45, f.y - h * 0.06); c.closePath(); c.fill();
  }
  c.globalAlpha = 1;
}
/* ---------- Нанорой: крошечные огранённые наниты на наклонённых орбитах вокруг корпуса ----------
   front — рисовать только тех, кто ближе к камере (второй проход поверх робота), иначе — дальних */
function nanoSwarm(c, x, y, R, col, n, t, front, zc, rings) {
  const sp = vfxSp(), cp = vfxCp(), RN = rings || 3, per = Math.ceil(n / RN), edge = mixHex(col, '#ffffff', 0.25);
  c.lineJoin = 'round'; c.lineWidth = 0.9;
  for (let k = 0; k < n; k++) {
    const ring = k % RN, idx = Math.floor(k / RN), tilt = 0.32 + ring * 0.05, az = ring * TAU / RN + 0.4;
    const th = t * (1.2 + ring * 0.3) * (ring % 2 ? -1 : 1) + idx * TAU / per, r = R * (0.6 + 0.25 * Math.sin(idx * 1.7 + ring));
    const px = Math.cos(th) * r, py0 = Math.sin(th) * r, y1 = py0 * Math.cos(tilt), z1 = py0 * Math.sin(tilt);
    const x2 = px * Math.cos(az) - y1 * Math.sin(az), y2 = px * Math.sin(az) + y1 * Math.cos(az);
    if (front !== undefined && ((-y2 * cp + z1 * sp) > 0) !== front) continue;
    const sx = x + x2, sy = y - y2 * sp - (z1 + zc) * cp, s = 1.9 + (k % 3) * 0.55, ro = t * 5 + k * 1.3;
    c.beginPath();
    for (let i = 0; i < 3; i++) { const a = ro + i * TAU / 3, rr = i ? s : s * 1.5; i ? c.lineTo(sx + Math.cos(a) * rr, sy + Math.sin(a) * rr * 0.8) : c.moveTo(sx + Math.cos(a) * rr, sy + Math.sin(a) * rr * 0.8); }
    c.closePath(); c.fillStyle = rgba(col, 0.32); c.fill(); c.strokeStyle = edge; c.stroke();
  }
}
/* ---------- Сингулярность гравитона: гранёный чёрный кристалл над полом и кометные дуги аккреционного диска ---------- */
function singulSprite() {
  return vfxSprites('singul', 10, (m, f) => { m.push(); m.rx(0.55); m.rz(f / 10 * TAU / 5); m.poly(ICO.v.map(v => { const l = Math.hypot(v[0], v[1], v[2]) || 1; return [v[0] / l * 10, v[1] / l * 10, v[2] / l * 10]; }), ICO.f, 'd'); m.pop(); }, vpal('#b98cff'));
}
// кольца диска: каждая дуга — «комета» из 4 сегментов (яркая голова, тонкий хвост); задняя половина — за ядром, передняя — перед
function holeDisc(c, x, cy, R, t, col, a, sp, front) {
  const B = R * 2 + 40, head = mixHex(col, '#ffffff', 0.55);
  c.save(); c.translate(x, cy); c.rotate(-0.16);
  c.beginPath(); c.rect(-B, front ? 0 : -B, B * 2, B); c.clip();
  c.lineCap = 'round';
  for (let i = 0; i < 3; i++) {
    const rr = R * (0.34 + i * 0.22), ry = rr * sp * 0.6, w = t * (2.3 - i * 0.5) * (1 + 18 / Math.max(rr, 18)) * 0.6, nS = 2 + i, L = 1.15 - i * 0.15, A = (0.95 - i * 0.22) * a;
    for (let s = 0; s < nS; s++) {
      const h0 = w + s * TAU / nS + i * 1.3;
      for (let k = 0; k < 4; k++) {
        c.strokeStyle = rgba(k === 0 ? head : col, A * (1 - k * 0.22)); c.lineWidth = Math.max(0.5, (2 - i * 0.35) * (1 - k * 0.24));
        c.beginPath(); c.ellipse(0, 0, rr, ry, 0, h0 - L * (k + 1) / 4, h0 - L * k / 4); c.stroke();
      }
    }
  }
  c.restore();
}
function drawHole3D(c, x, y, R, t, col, a) {
  if (!(R >= 2) || !isFinite(x) || !isFinite(y)) return;
  const sp = vfxSp(), cp = vfxCp(), rc = clamp(R * 0.12, 5, 13), cy = y - (rc + 7) * cp;
  c.save();
  // провал на полу: тёмный эллипс и тонкий край зоны притяжения
  const fr = floorRy();
  c.globalAlpha = 0.55 * a; c.fillStyle = '#000000'; c.beginPath(); c.ellipse(x, y, R * 0.5, R * 0.5 * fr, 0, 0, TAU); c.fill();
  c.globalAlpha = 0.22 * a; c.strokeStyle = col; c.lineWidth = 1; c.setLineDash([5, 7]); c.lineDashOffset = t * 10;
  c.beginPath(); c.ellipse(x, y, R, R * fr, 0, 0, TAU); c.stroke(); c.setLineDash([]);
  c.globalAlpha = 1; c.globalCompositeOperation = 'lighter';
  holeDisc(c, x, cy, R, t, col, a, sp, false);
  c.globalCompositeOperation = 'source-over';
  // ядро: гранёный кристалл; фотонное кольцо — тонкая окружность с бегущим бликом
  vfxDraw(c, singulSprite(), Math.floor(t * 9), x, cy, rc / 10 * 1.1, a);
  c.globalCompositeOperation = 'lighter';
  c.strokeStyle = rgba(col, 0.75 * a); c.lineWidth = 1.1; c.beginPath(); c.arc(x, cy, rc * 1.45, 0, TAU); c.stroke();
  c.strokeStyle = rgba('#ffffff', 0.85 * a); c.lineWidth = 1.2; c.lineCap = 'round'; c.beginPath(); c.arc(x, cy, rc * 1.45, t * 2.2, t * 2.2 + 0.9); c.stroke();
  holeDisc(c, x, cy, R, t, col, a, sp, true);
  c.restore();
}
// зерно сингулярности в полёте: тот же кристалл, маленький, с двумя орбитальными бликами
function drawGravSeed(c, p) {
  if (p.well.anchored) { drawGravityAnchor(c,p.x,p.y,.9,p.well.col); return; }
  const cp = vfxCp(), cy = p.y - 9 * cp;
  vfxShadow(c, p.x, p.y + 9 * cp, 6, 0.35);
  vfxDraw(c, singulSprite(), Math.floor(G.time * 16), p.x, cy, 0.45);
  c.save(); c.globalCompositeOperation = 'lighter'; c.lineCap = 'round'; c.lineWidth = 1.1;
  const t = G.time * 9;
  for (let k = 0; k < 2; k++) { const a0 = t + k * Math.PI; c.strokeStyle = rgba(k ? '#c08bff' : '#ffffff', 0.9); c.beginPath(); c.ellipse(p.x, cy, 8, 8 * vfxSp() * 0.7, -0.16, a0, a0 + 1.2); c.stroke(); }
  c.restore();
}
function drawGravityAnchor(c,x,y,scale,color) {
  const S=vfxSprites('anchorwell-core',1,m=>gravityAnchorMesh(m,color),vpal(color));
  vfxDraw(c,S,0,x,y,scale);
}
function drawAnchoredWell(c,a,radius,opacity) {
  const {x,y,col}=a, px=VIEW.dpr / RENDER.z;
  if (radius < .5) return;
  c.save();
  c.fillStyle=rgba(col,.05*opacity);
  c.strokeStyle=rgba(col,.66*opacity);
  c.lineWidth=1.45*px;
  c.beginPath(); c.arc(x,y,radius,0,TAU); c.fill(); c.stroke();
  c.strokeStyle=rgba(col,.28*opacity);
  c.beginPath(); c.arc(x,y,radius*.49,0,TAU); c.stroke();
  c.strokeStyle=rgba(col,.66*opacity);
  c.beginPath();
  for (let i=0;i<6;i++) {
    const angle=i*TAU/6, dx=Math.cos(angle),dy=Math.sin(angle), tip=.68*radius, edge=.79*radius, wing=.043*radius;
    c.moveTo(x+dx*edge+dy*wing,y+dy*edge-dx*wing);
    c.lineTo(x+dx*tip,y+dy*tip);
    c.lineTo(x+dx*edge-dy*wing,y+dy*edge+dx*wing);
  }
  c.stroke();
  c.restore();
  drawGravityAnchor(c,x,y,2.18*opacity,col);
}
// схлопывание поля: имплозия без огненного шара — эллипс по полу, шестиугольник, осколки
// ударная волна: невысокая светящаяся стена-кольцо — круг на полу, тот же круг на высоте h и рёбра между ними
function drawShockWall(c, a) {
  const q = 1 - a.life / a.max, R = Math.max(2, a.r), cp = vfxCp(), h = 15 * (1 - q * 0.75), al = 1 - q * q, x = a.x, y = a.y, top = y - h * cp;
  c.save(); c.globalCompositeOperation = 'lighter';
  // внутренняя сторона дальней половины и наружная сторона ближней — полупрозрачные полосы
  c.fillStyle = rgba(a.col, 0.1 * al);
  c.beginPath(); c.moveTo(x + R, y); c.arc(x, y, R, 0, Math.PI, true); c.lineTo(x - R, top); c.arc(x, top, R, Math.PI, TAU); c.closePath(); c.fill();
  c.fillStyle = rgba(a.col, 0.2 * al);
  c.beginPath(); c.moveTo(x + R, y); c.arc(x, y, R, 0, Math.PI); c.lineTo(x - R, top); c.arc(x, top, R, Math.PI, 0, true); c.closePath(); c.fill();
  // рёбра стены
  c.strokeStyle = rgba(a.col, 0.45 * al); c.lineWidth = 0.9; c.beginPath();
  const n = R > 60 ? 28 : 18, r0 = (a.rot || 0) + q * 0.5;
  for (let i = 0; i < n; i++) { const an = r0 + i * TAU / n, px = x + Math.cos(an) * R, py = y + Math.sin(an) * R; c.moveTo(px, py); c.lineTo(px, py - h * cp); }
  c.stroke();
  // кромки: яркий круг на полу, тонкий сверху, рябь позади фронта
  c.strokeStyle = rgba(sheathCol(a.col), al); c.lineWidth = 2.2; c.beginPath(); c.arc(x, y, R, 0, TAU); c.stroke();
  c.strokeStyle = rgba('#ffffff', 0.85 * al); c.lineWidth = 0.9; c.stroke();
  c.strokeStyle = rgba(mixHex(a.col, '#ffffff', 0.5), 0.7 * al); c.lineWidth = 1; c.beginPath(); c.arc(x, top, R, 0, TAU); c.stroke();
  if (R > 20) { c.strokeStyle = rgba(a.col, 0.35 * al); c.lineWidth = 1; c.beginPath(); c.arc(x, y, R * 0.8, 0, TAU); c.stroke(); }
  c.restore();
}

// The bright edge is the native damage front. All seams sit behind it on the floor.
function drawShockImpact(c, a) {
  if (a.r <= 0) return;
  const { x, y, r, col } = a, quiet = reduceGameMotion(), px = VIEW.dpr / RENDER.z;
  const age = clamp(a.t / a.max, 0, 1), alpha = (1 - age) ** .62;
  const seismic = a.src === 'seismic';
  c.save();
  c.beginPath(); c.arc(x, y, r, 0, TAU);
  c.strokeStyle = rgba('#10121c', .86 * alpha); c.lineWidth = (seismic ? 6.2 : 4.3) * px; c.stroke();
  c.strokeStyle = rgba(col, .92 * alpha); c.lineWidth = (seismic ? 2.8 : 2) * px; c.stroke();
  if (!quiet) {
    c.strokeStyle = rgba('#fff4d8', .75 * alpha); c.lineWidth = .92 * px; c.stroke();
    if (r > 13 * px) {
      const sectors = seismic ? 12 : 8, span = TAU / sectors;
      const inner = r - Math.min(r * .36, (seismic ? 10 : 6) * px);
      const offset = (a.impactOrdinal % 3) * span / 3;
      c.beginPath();
      for (let i = 0; i < sectors; i++) {
        const from = offset + span * (i + .08), to = from + span * (seismic ? .57 : .49);
        c.moveTo(x + Math.cos(from) * r, y + Math.sin(from) * r);
        c.lineTo(x + Math.cos(from + span * .07) * inner, y + Math.sin(from + span * .07) * inner);
        c.arc(x, y, inner, from + span * .07, to);
        c.lineTo(x + Math.cos(to + span * .07) * r, y + Math.sin(to + span * .07) * r);
      }
      c.strokeStyle = rgba(col, .47 * alpha); c.lineWidth = 1.15 * px; c.stroke();
    }
  }
  c.restore();
}

const FISSURE_SEAM = [[0, 0], [.12, .18], [.18, -.12], [.31, .06], [.38, -.39],
  [.55, .28], [.62, -.16], [.73, .13], [.79, -.35], [.91, .21], [1, 0]];
function drawSeismicFissure(c, a) {
  const quiet = reduceGameMotion(), px = VIEW.dpr / RENDER.z;
  const fade = clamp(a.life / .46, 0, 1), sign = Math.sin(a.angle * 18.1) >= 0 ? 1 : -1;
  const half = a.width * .5 * sign;
  function seam(u) {
    c.beginPath(); c.moveTo(0, 0);
    for (let i = 1; i < FISSURE_SEAM.length; i++) {
      const [x, y] = FISSURE_SEAM[i];
      if (x >= u) {
        const [prevX, prevY] = FISSURE_SEAM[i - 1];
        c.lineTo(u * a.length, lerp(prevY, y, (u - prevX) / (x - prevX)) * half);
        break;
      }
      c.lineTo(x * a.length, y * half);
    }
  }
  c.save(); c.translate(a.x, a.y); c.rotate(a.angle); c.lineJoin = 'round';
  seam(1);
  c.strokeStyle = rgba('#10121b', .93 * fade); c.lineWidth = Math.min(7 * px, a.width * .36); c.stroke();
  c.strokeStyle = rgba(a.col, (quiet ? .60 : .48) * fade); c.lineWidth = (quiet ? 1.65 : 2) * px; c.stroke();
  if (!quiet) {
    const heat = 1 - ease.inQuad(clamp(a.t / .32, 0, 1));
    const release = ease.outCubic(clamp(a.t / .16, 0, 1));
    seam(release);
    c.strokeStyle = rgba(a.col, .88 * heat); c.lineWidth = 3.25 * px; c.stroke();
    c.strokeStyle = rgba('#fff1cd', .84 * heat); c.lineWidth = 1.05 * px; c.stroke();
  }
  c.restore();
}

function drawFaultlineLane(c,x,y,angle,length,half,col,charge,active,fade) {
  if (length < 1) return;
  const px = VIEW.dpr / RENDER.z;
  c.save();
  c.translate(x,y);
  c.rotate(angle);
  c.fillStyle=rgba(col,(active ? .08 : .035 + .04 * charge)*fade);
  c.fillRect(0,-half,length,half*2);
  c.strokeStyle=rgba(col,(active ? .47 : .48+.38*charge)*fade);
  c.lineWidth=(active ? 1.2 : 1.7)*px;
  if (!active) c.setLineDash([6*px,5*px]);
  c.beginPath(); c.moveTo(0,-half); c.lineTo(length,-half); c.lineTo(length,half); c.lineTo(0,half); c.stroke();
  c.setLineDash([]);
  if (active) {
    c.beginPath(); c.moveTo(0,0);
    for (const [ax,ay] of FISSURE_SEAM.slice(1)) c.lineTo(ax*length,ay*half*.72);
    c.strokeStyle=rgba('#11121c',fade); c.lineWidth=6*px; c.stroke();
    c.strokeStyle=rgba(col,fade); c.lineWidth=3.1*px; c.stroke();
    c.strokeStyle=rgba('#fff1cd',fade*.96); c.lineWidth=1.12*px; c.stroke();
  } else {
    const tip = length * (.22 + charge * .66), size=Math.min(half * .5,15);
    c.beginPath(); c.moveTo(tip-size,-size*.58); c.lineTo(tip,0); c.lineTo(tip-size,size*.58); c.stroke();
  }
  c.restore();
}
// чёткий удар без огненного шара: тонкие волны по полу, шестигранник, искры-штрихи, осколки
function crispBurst(x, y, R, col, cy) {
  if (cy === undefined) cy = y - 6 * vfxCp();
  FX.ering(x, y, 6, R * 1.25, 0.46, col, 2.2, true);
  FX.ering(x, y, 4, R * 0.75, 0.3, '#ffffff', 1, true);
  FX.hexRing(x, cy, 3, Math.min(R * 0.3, 34), 0.22, '#ffffff', 1.3);
  FX.dot(x, cy, 0, 0, 0.07, Math.min(R * 0.1, 12), '#ffffff', 0);
  FX.sparks(x, cy, 12, mixHex(col, '#ffffff', 0.6), R * 4.2, undefined, 0, 0.3);
  FX.shards(x, y, 8, col, R * 3);
  FX.light(x, y, R * 1.1, col, 0.3, 0.3);
}
function gravBurst(x, y, R, col) {
  FX.ering(x, y, R, R * 0.04, 0.16, '#e6d6ff', 1.4, true);          // всё стягивается в точку
  crispBurst(x, y, R, col, y - (clamp(R * 0.12, 5, 13) + 7) * vfxCp()); // и выплёвывается тонкой волной по полу
}
