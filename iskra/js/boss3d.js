'use strict';
/* ===== Боссы в 3D: модели, позы по состоянию ИИ, высадка по деталям с неба, гибель по деталям ===== */

const BOSS_NOM = { hammer: 34, hive: 42, serpent: 24, core: 56, reaper: 28, arachna: 40, warden: 36, sluice: 38, dockkeeper: 38 };
const BOSS_ZC = { hammer: 34, hive: 28, serpent: 12, core: 52, reaper: 34, arachna: 20, warden: 24, sluice: 22, dockkeeper: 23 };   // высота точки привязки над полом (номинал)
const BOSS_INTRO = 2.2;
// босс визуально заметно крупнее своего круга столкновения — он должен нависать над героем
const BOSS_VIS = { hammer: 1.75, hive: 1.45, serpent: 1.3, core: 1.0, reaper: 1.55, arachna: 1.3, warden: 1.4, sluice: 1.4, dockkeeper: 1.32 };
const bossSc = e => e.r / BOSS_NOM[e.bid] * BOSS_VIS[e.bid];

// Matte hull and panel ramps are independent of the encounter's emissive signals.
const BOSS_ARMOR = {
  rust: { hammer: [['#36292a', '#77473b'], ['#694533', '#ca9266'], '#c98e6b'] },
  cryo: {
    hammer: [['#223541', '#537b89'], ['#74939a', '#d2e8e9'], '#a8d7e5'],
    arachna: [['#2f3445', '#686d86'], ['#838fa8', '#e3e5e9'], '#c4ceeb'],
    sluice: [['#293b45', '#54727b'], ['#536d78', '#b8dbdb'], '#aacbd3'],
  },
  neon: {
    reaper: [['#211d36', '#4b386b'], ['#523569', '#aa72a4'], '#bc8bbb'],
    arachna: [['#282039', '#5b3e76'], ['#613761', '#bb7eaa'], '#c489bd'],
  },
  orbit: { hive: [['#2e3948', '#66788a'], ['#7a8a99', '#d2dbe4'], '#c4d2e2'] },
  hive: { core: [['#3a2531', '#825563'], ['#82716c', '#d7bd99'], '#d2a3a0'] },
};
const BOSS_ARMOR_PALS = new WeakMap();
function bossArmorPalette(bid, sector, pal) {
  const armor = BOSS_ARMOR[sector]?.[bid];
  if (!armor) return pal;
  const key = sector + '/' + bid;
  let skins = BOSS_ARMOR_PALS.get(pal);
  if (!skins) { skins = new Map(); BOSS_ARMOR_PALS.set(pal, skins); }
  if (skins.has(key)) return skins.get(key);
  const ramp = ([shadow, light]) => [hexToRgb(shadow), hexToRgb(light), 0.97];
  const [hull, panels, edge] = armor;
  const T = { ...pal.T, m: ramp(hull), l: ramp(panels) };
  const painted = { ...pal, T, FS: fillSteps(T), ln: edge, ls: mixHex(edge, '#121721', 0.43) };
  skins.set(key, painted);
  return painted;
}

function bossPal(bid, sector = G.sector || SECTORS[0]) {
  return bossArmorPalette(bid, sector.id, enemyPal(sector.pal, BOSSES[bid].color, false));
}
const BOSS_ENCOUNTER_PALS = new WeakMap();
function encounterBossPal(e, sector = G.sector || SECTORS[0]) {
  const encounter = e.campaignEncounter, accent = encounter?.signature?.accent, base = sector.pal;
  if (!accent) return bossPal(e.bid, sector);
  let pal = BOSS_ENCOUNTER_PALS.get(encounter);
  if (pal) return pal;
  pal = enemyPal({
    enemy: mixHex(base.enemy, accent, sector.id === 'cryo' ? 0.88 : 0.64),
    enemyD: mixHex('#121626', accent, 0.16),
    enemyL: mixHex(accent, '#e1eaf2', 0.28), eye: accent,
  }, accent, false);
  pal = bossArmorPalette(e.bid, sector.id, pal);
  BOSS_ENCOUNTER_PALS.set(encounter, pal);
  return pal;
}

// икосаэдр: ядро Роя и его бронеплиты
const ICO = (() => {
  const t = (1 + Math.sqrt(5)) / 2, v = [[-1, t, 0], [1, t, 0], [-1, -t, 0], [1, -t, 0], [0, -1, t], [0, 1, t], [0, -1, -t], [0, 1, -t], [t, 0, -1], [t, 0, 1], [-t, 0, -1], [-t, 0, 1]].map(p => { const l = Math.hypot(p[0], p[1], p[2]); return [p[0] / l, p[1] / l, p[2] / l]; });
  const f = [[0, 11, 5], [0, 5, 1], [0, 1, 7], [0, 7, 10], [0, 10, 11], [1, 5, 9], [5, 11, 4], [11, 10, 2], [10, 7, 6], [7, 1, 8], [3, 9, 4], [3, 4, 2], [3, 2, 6], [3, 6, 8], [3, 8, 9], [4, 9, 5], [2, 4, 11], [6, 2, 10], [8, 6, 7], [9, 8, 1]];
  return { v, f };
})();
const OCTA = { v: [[1, 0, 0], [-1, 0, 0], [0, 1, 0], [0, -1, 0], [0, 0, 1], [0, 0, -1]], f: [[0, 2, 4], [2, 1, 4], [1, 3, 4], [3, 0, 4], [2, 0, 5], [1, 2, 5], [3, 1, 5], [0, 3, 5]] };

const hiveHeight = t => 28 + Math.sin(t * 1.4) * 2;
const HIVE_HEX = Array.from({ length: 6 }, (_, i) => [Math.cos(i * TAU / 6), Math.sin(i * TAU / 6)]);
// The port depth is shared by the turret mesh and the start of the locked lane.
const WARDEN_PULSE = {
  port: 26, width: 48, length: 360, impact: 0.22,
  windup: [0.98, 0.89, 0.80], offsets: [[0], [0, 0.5], [-0.48, 0, 0.48]],
};
const SLUICE_FLOW = {
  portX: 28, portY: 24, length: 300,
  gaps: [52, 44, 36], warning: [1.08, 1.0, 0.95],
  pulseInterval: 0.52, tail: [0.22, 0.43, 0.22],
};

/* ===== Модели (номинальный масштаб; локально y — вперёд, z — вверх) ===== */
const BOSS_M = {
  // МОЛОТ: штурмовой шагатель на обратных коленях с молотом-кувалдой и пушкой-клешнёй
  hammer(m, ps) {
    const st = ps.st, q = ps.q, wp = ps.wp;
    const icebreaker = ps.sector === 'cryo';
    const rust = ps.sector === 'rust';
    const walk = st === 'walk' ? 1 : st === 'charge' ? 1.5 : 0;
    const accent = ps.accent || '#ffae63';
    const strike = st === 'slam' ? ease.inOutCubic(seg(q, 0.67, 1)) : 0;
    const hold = st === 'recover' && ps.recoverFromSlam ? 1 - ease.outCubic(seg(q, 0, 0.43)) : 0;
    const open = st === 'recover' ? ease.outCubic(seg(q, 0, 0.15)) * (1 - ease.inOutCubic(seg(q, 0.78, 1))) : 0;
    const brace = st === 'wind' ? ease.outCubic(q) : 0;
    const crouch = st === 'wind' ? (icebreaker ? 8 : 5) * brace : st === 'slam' ? 8 * strike : lerp(6 * open, 8, hold);
    for (const s of [-1, 1]) {
      const ph = wp + (s > 0 ? 0 : Math.PI), sw = Math.sin(ph) * 7 * walk, up = Math.max(0, Math.cos(ph)) * 6 * walk;
      const H = [s * 13, -3, 33 - crouch], K = [s * 15.5, 9 + sw * 0.5, 20 - crouch * 0.6 + up * 0.5], A = [s * 15.5, -5 + sw, 7 + up], F = [s * 15.5, 2 + sw, up];
      m.side = s;
      m.push(); m.t(H[0], H[1], H[2]); m.ry(Math.PI / 2); m.cyl(5.2, 5.2, -3.2, 3.2, 8, 'd'); m.pop();
      m.strut(H, K, 5, 4.2, 6, 'm'); m.strut(K, A, 3.8, 3.2, 6, 'l'); m.strut(A, F, 2.6, 2.2, 5, 'd');
      m.box(F[0] - 5, F[1] - 6, F[2], F[0] + 5, F[1] + 9, F[2] + 3.5, 'd');
      if (icebreaker) {
        m.prism([[-13, 1], [17, 1], [19, 5], [8, 4], [-11, 4]].map(([y, z]) => [F[1] + y, F[2] + z]),
          F[0] - 5.7, F[0] + 5.7, 'x', 'l');
      } else if (rust) {
        m.prism([[-5, 1], [7, 1], [9, 5.3], [4, 7], [-6, 6]].map(([y, z]) => [F[1] + y, F[2] + z]),
          F[0] - 5.15, F[0] + 5.15, 'x', 'l');
        for (const tx of [-3.2, 3.2]) m.strut([F[0] + tx, F[1] + 8, F[2] + 1.8], [F[0] + tx * 1.1, F[1] + 12.5, F[2] + 0.2], 1.4, 0.3, 4, 'd', true);
      } else {
        for (const tx of [-3.2, 0, 3.2]) m.strut([F[0] + tx, F[1] + 8, F[2] + 1.8], [F[0] + tx * 1.1, F[1] + 12.5, F[2] + 0.2], 1.4, 0.3, 4, 'a', true);
      }
    }
    m.side = 0;
    m.box(-11, -9, 29 - crouch, 11, 6, 37 - crouch, 'd');
    let lean = 0;
    if (st === 'wind') lean = (icebreaker ? 0.12 : 0.26) * brace; else if (st === 'charge') lean = 0.36;
    else if (st === 'slam') lean = lerp(-0.15 * ease.outCubic(seg(q, 0, 0.6)), 0.16, strike);
    else if (st === 'recover') lean = lerp(0.36, 0.12, ease.outCubic(seg(q, 0, 0.16))) * (1 - seg(q, 0.8, 1));
    lean = lerp(lean, 0.16, hold);
    m.push(); m.t(0, 0, 35 - crouch); m.rx(-lean); m.t(0, 0, -35);
    m.prism([[-13, 36], [9, 34], [15, 44], [8, 58], [-11, 56]], -17, 17, 'x', 'm');
    const flank = icebreaker
      ? [[-12, 39], [12, 37], [15, 44], [5, 53], [-11, 53]]
      : rust ? [[-10, 38], [8, 37], [13, 45], [6, 55], [-8, 54]]
        : [[-10, 38], [8, 37], [11, 45], [6, 54], [-8, 53]];
    for (const s of [-1, 1]) {
      if (rust || icebreaker) m.prism(flank, Math.min(s * 17, s * 20.2), Math.max(s * 17, s * 20.2), 'x', 'l');
      else m.prism(flank, s * 17, s * 19.6, 'x', 'l');
    }
    for (const side of [-1, 1]) {
      m.push(); m.t(side * 8.6, 2, 57.4); m.rx(0.105);
      m.box(-5.9, -5.2, -0.35, 5.9, 5.2, 0.9, 'd');
      if (open > 0.04) {
        const throat = m.box(-4.55, -4.35, 0.82, 4.55, 4.35, 1.07, 'a');
        throat[5].signalColor = mixHex(accent, '#19121d', 0.46);
        for (const y of [-2.8, 0, 2.8]) {
          m.box(-4.4, y - 0.32, 1.06, 4.4, y + 0.32, 1.21, 'd');
          m.line(throat[5], -3.75, y + 0.64, 1.09, 3.75, y + 0.64, 1.09, mixHex(accent, '#ffffff', 0.36), 1.35, 0.95).signal = true;
        }
      }
      m.t(0, -4.8, 0.95); m.rx(1.17 * open);
      m.box(-5.25, 0, 0, 5.25, 9.6, 1.2, 'l');
      m.pop();
    }
    const vz = m.box(-9, 12.4, 45, 9, 14.6, 49.6, 'a');
    const pressure = Math.max(brace, st === 'charge' ? 1 : 0);
    const signalAlpha = icebreaker || rust ? 0.52 + 0.43 * pressure : 0.95;
    for (const x of [-5, 0, 5]) {
      m.line(vz[3], x - 1.58, 14.65, 47.3, x + 1.58, 14.65, 47.3, accent, 2.1, 0.95).signal = true;
      m.line(vz[3], x - 1.05, 14.68, 47.3, x + 1.05, 14.68, 47.3,
        icebreaker ? '#e5f7ff' : '#fff4db', 0.76, signalAlpha).signal = true;
    }
    for (const s of [-1, 1]) {
      m.push(); m.t(s * 7, -10, 55);
      const port = m.cyl(2.5, 2.1, 0, 11, 8, 'l').cap1;
      const lit = st === 'wind' || st === 'charge';
      port.signalColor = mixHex('#20212d', accent, lit ? 0.64 : 0.32);
      m.line(port, -1.35, 0, 11.03, 1.35, 0, 11.03, accent, 1.35, lit ? 0.98 : 0.52).signal = true;
      m.pop();
    }
    // люк на спине: раскрывается, когда выпускает клещей
    const hatch = st === 'summon' ? ease.outBack(Math.min(1, q * 2)) * 1.15 : 0;
    for (const s of [-1, 1]) { m.push(); m.t(s * 0.5, -12.4, 54); m.ry(s * hatch); m.box(s > 0 ? 0 : -9, -0.9, -12, s > 0 ? 9 : 0, 0.9, 0, 'l'); m.pop(); }
    if (hatch > 0.1) { const g = m.glow(null, 0, -13, 47, 12 * hatch, accent, 0.8); g.auto = true; }
    // рука-молот
    let P2 = 0.25 + Math.sin(wp) * 0.2 * walk, el = 0.15;
    if (st === 'slam') {
      const raised = ease.inOutCubic(seg(q, 0, 0.66));
      P2 = lerp(lerp(0.3, 2.65, raised), 0.47, strike);
      el = lerp(lerp(0.15, 0.58, raised), 0.22, strike);
    }
    else if (st === 'wind') { P2 = -0.9; el = 0.5; } else if (st === 'charge') { P2 = 1.5; el = 0; } else if (st === 'summon') P2 = 0.45;
    else if (st === 'recover') P2 = lerp(1.5, 0.25, ease.inOutCubic(seg(q, 0, 0.35)));
    P2 = lerp(P2, 0.47, hold); el = lerp(el, 0.22, hold);
    m.push(); m.t(21, 0, 50); { m.push(); m.ry(Math.PI / 2); m.cyl(5.5, 5.5, -3, 3, 8, 'd'); m.pop(); } m.rx(P2);
    m.cyl(5, 4.5, -15, 0, 8, 'm'); m.t(0, 0, -15); { m.push(); m.ry(Math.PI / 2); m.cyl(4.4, 4.4, -2.6, 2.6, 8, 'd'); m.pop(); } m.rx(el);
    m.cyl(4.2, 4, -14, 0, 8, 'l'); m.t(0, 0, -14);
    // The short wrist seats the broad strike face flat at the end of the swing.
    m.rx(-0.53 * Math.max(strike, hold));
    m.box(-5.4, -5.8, -4.5, 5.4, 5.8, 0.8, 'd');
    if (icebreaker) {
      // The wrist carries one broad chisel. Its bevel meets the ground along a straight edge.
      m.box(-6.3, -6.3, -10.2, 6.3, 5.4, -3.9, 'm');
      m.prism([[-13.2, -8.3], [13.2, -8.3], [16.8, -11.2], [14.5, -15.2],
        [-14.5, -15.2], [-16.8, -11.2]], -5.1, 6.2, 'y', 'l');
      m.prism([[-14.5, -14.1], [14.5, -14.1], [13.2, -16.3], [-13.2, -16.3]], -4.2, 4.8, 'y', 'd');
    } else {
      const hh = m.box(-8.5, -8.8, -13.1, 8.5, 8.8, -3.8, 'a');
      if (ps.cold) m.box(-10.7, -7.6, -15.5, 10.7, 7.6, -12.7, 'l');
      else m.box(-9.8, -9.75, -15.5, 9.8, 9.75, -12.7, 'l');
      for (const side of [-1, 1]) {
        const face = hh[side > 0 ? 3 : 2], y = side * 8.82;
        m.line(face, -6.8, y, -9.8, 6.8, y, -9.8,
          accent, st === 'slam' ? 1.6 : 1.08, st === 'slam' ? 0.92 : 0.55).signal = true;
      }
    }
    m.mark('hammerStrike', 0, 0, -15.5);
    m.pop();
    // левая рука: пушка-клешня
    m.push(); m.t(-21, 0, 50); { m.push(); m.ry(Math.PI / 2); m.cyl(5, 5, -3, 3, 8, 'd'); m.pop(); } m.rx(st === 'charge' ? 1.45 : 1.25 + Math.sin(wp + 1) * 0.12 * walk);
    m.cyl(4, 3.6, -13, 0, 8, 'm'); m.t(0, 0, -13); m.cyl(3.4, 3, -10, 0, 8, 'l');
    for (const s of [-1, 1]) m.strut([s * 2, 0, -10], [s * 4.5, 0, -17], 1.4, 0.4, 4, 'a', true);
    const g2 = m.glow(null, 0, 0, -12, 4, accent, 0.7); g2.auto = true;
    m.pop();
    m.pop();
  },
  // УЛЕЙ: парящая матка — шестигранный корпус, кольцо сот-ангаров с люками, двигатели снизу
  hive(m, ps) {
    const t = ps.t, col = ps.accent || BOSSES.hive.color, vent = ps.expose || 0;
    const orbital = ps.sector === 'orbit';
    m.push(); m.t(0, 0, hiveHeight(t));
    m.cyl(22, 9, -8, -15, 6, 'd', true);
    m.cyl(22, 22, -8, 8, 6, 'm', true);
    m.cyl(22, 12, 8, 15, 6, 'l', true);
    if (orbital) {
      for (const side of [-1, 1]) {
        m.prism([[side * 10, 5], [side * 32, -4], [side * 39, -15], [side * 26, -19], [side * 8, -12]], 12, 17, 'z', 'l');
        m.box(side * 28 - 3.5, -17.5, 16, side * 28 + 3.5, -9, 19.2, 'a');
      }
    } else if (ps.sector === 'hive') {
      for (let i = 0; i < 3; i++) {
        m.push(); m.rz(i * TAU / 3);
        m.prism([[9, 7], [18, 12], [20, 25], [13, 22], [8, 13]], -5.3, 5.3, 'x', 'l');
        m.pop();
      }
    }
    m.push(); m.t(0, 0, 19); m.cyl(0.1, 4, -4, 0, 6, 'a', true); m.cyl(4, 0.1, 0, 4, 6, 'a', true); m.pop();
    { const g = m.glow(null, 0, 0, 19, 11 + ps.fire * 6, col, 0.85); g.auto = true; }
    for (let i = 0; i < 6; i++) {
      const a = (ps.rot || 0) + i * Math.PI / 3, cx = Math.cos(a), cy = Math.sin(a);
      m.strut([cx * 18, cy * 18, 0], [cx * 24, cy * 24, 0], 2.2, 2.2, 5, 'd', true);
      m.push(); m.t(cx * HIVE_HATCH.radius, cy * HIVE_HATCH.radius, 0); m.rz(a);
      m.mark('hiveBay' + i, 0, 0, HIVE_HATCH.mouth);
      m.cyl(8, 9, -6, 2.4, 6, 'l', true);
      for (let k = 0; k < HIVE_HEX.length; k++) {
        const [ax, ay] = HIVE_HEX[k], [bx, by] = HIVE_HEX[(k + 1) % HIVE_HEX.length];
        m.prism([[ax * 9, ay * 9], [bx * 9, by * 9], [bx * 6.9, by * 6.9], [ax * 6.9, ay * 6.9]],
          2.3, 6.15, 'z', k < 3 ? 'm' : 'l');
      }
      const socket = m.cyl(6.9, 6.9, 2.35, 3.35, 6, 'd', true).cap1;
      if (ps.open > 0.04) {
        socket.signalColor = vent > 0.04 ? mixHex('#3b564f', '#a6ffbf', vent * 0.65)
          : ps.st === 'launch' ? '#ac662e' : '#674133';
        const bars = vent > 0.04 ? '#d5ffe2' : '#ffe194';
        for (const y of [-2.5, 0, 2.5]) {
          m.line(socket, -4.2, y, 3.38, 4.2, y, 3.38, bars, 1.25, 0.92).signal = true;
        }
      }
      m.strut([8, -4.1, 6.2], [8, 4.1, 6.2], 1.22, 1.22, 6, 'd', true);
      m.push(); m.t(8, 0, 6.2); m.ry(ps.open * 1.42); m.t(-8, 0, 0);
      const lid = m.cyl(8.65, 7.5, 0, 1.8, 6, orbital ? 'l' : 'm', true);
      m.line(lid.cap1, -4.5, 0, 1.82, 1.8, 0, 1.82, '#f5c476', 1.1, 0.65);
      if (ps.st === 'launch') {
        lid.cap0.signalColor = '#754125';
        m.line(lid.cap0, -3.4, -3.5, -0.02, -3.4, 3.5, -0.02, '#ffda93', 1.35, 0.92).signal = true;
      }
      m.pop();
      m.pop();
    }
    for (let k = 0; k < 3; k++) {
      const a = k * TAU / 3 + 0.5;
      m.push(); m.t(Math.cos(a) * 12, Math.sin(a) * 12, -15); m.cyl(3.6, 4.6, -5, 0, 8, 'd');
      m.flame(0, 0, -5, 0, 0, -1, 9 + Math.sin(t * 25 + k) * 2, 3.2, col);
      m.pop();
    }
    const rg = m.ring(0, 0, 0, 40, 'z', col, 1.3, 0.3 + ps.fire * 0.6); rg.auto = true;
    m.pop();
  },
  // ЗМЕЙ: голова механической многоножки с жвалами
  serpent(m, ps) {
    const open = ps.open, vent = ps.expose || 0, col = ps.accent || BOSSES.serpent.color;
    m.prism([[-20, 4], [14, 5], [24, 12], [12, 22], [-16, 20]], -15, 15, 'x', 'm');
    for (const s of [-1, 1]) {
      m.push(); m.t(s * 8.6 * vent, 0, 1.8 * vent);
      m.prism([[-14, 20], [6, 21.5], [2, 26.5], [-12, 25]], s * 0.4, s * 6.4, 'x', 'l');
      m.pop();
    }
    if (vent > 0.05) {
      const throat = m.box(-4.4, -9, 20.5, 4.4, 8, 23.8, 'a');
      throat[5].signalColor = '#ddffb8';
      for (const y of [-6, -1, 4]) m.box(-4.3, y, 23.8, 4.3, y + 1.05, 24.4, 'd');
    }
    for (const s of [-1, 1]) {
      m.side = s;
      const root = [s * 10, 19, 10], mid = [s * (13 + open * 7), 30, 9], tip = [s * (6 + open * 13), 38 + open * 2, 7];
      m.strut(root, mid, 2.6, 2, 5, 'a', true); m.strut(mid, tip, 2, 0.3, 4, 'a', true);
      eEye(m, null, s * 7.5, 20.5, 16, 1.5, col);
      if (ps.sector === 'cryo') {
        m.prism([[s * 4, 18], [s * 12, 19], [s * 19, -10], [s * 14, -17], [s * 6, -11]], 17, 26, 'z', 'l');
      } else if (ps.sector === 'neon') {
        const x = s * 12;
        m.box(x - 4.5, -16, 20, x + 4.5, 14, 26, 'm');
        m.box(x - 2, -13, 26, x + 2, 11, 28.1, 'a');
      } else if (ps.sector === 'hive') {
        m.prism([[s * 12, 8], [s * 22, 16], [s * 21, 28], [s * 11, 19]], 8, 15, 'z', 'l');
        m.strut([s * 20, 22, 12], [s * 24, 35, 18], 2.5, 0.55, 5, 'a');
      } else {
        m.strut([s * 5, 12, 22], [s * 12, 26, 31], 0.7, 0.5, 4, 'l', true);
        const g = m.glow(null, s * 12, 26, 31.5, 2.2, col, 0.85); g.auto = true;
      }
      m.strut([s * 12, 2, 8], [s * 20, 6 + Math.sin(ps.t * 12 + s) * 3, 0], 1.6, 0.8, 4, 'l', true);
    }
    m.side = 0;
  },
  // позвонок многоножки: панцирь, две пары бегущих ног, у каждого третьего — турель
  seg(m, ps) {
    const t = ps.t, idx = ps.idx, col = BOSSES.serpent.color;
    for (const y of [-5, 5]) for (const s of [-1, 1]) {
      const ph = t * 11 + idx * 0.85 + (y > 0 ? 0 : Math.PI) + (s > 0 ? 0 : Math.PI / 2), sw = Math.sin(ph) * 4, up = Math.max(0, Math.cos(ph)) * 3.5;
      m.side = s;
      m.strut([s * 10, y, 10], [s * 16.5, y + sw * 0.5, 14 + up * 0.3], 1.6, 1.3, 4, 'l', true);
      m.strut([s * 16.5, y + sw * 0.5, 14 + up * 0.3], [s * 19, y + sw, up], 1.2, 0.4, 4, 'd', true);
    }
    m.side = 0;
    m.push(); m.t(0, 0, 12); m.barrel(12, 12, -9.5, 9.5, 8, 'm'); m.pop();
    m.plate([[-8, 22.5], [8, 22.5], [4, 28.5], [-6, 27.5]], 'x', 0, 'l');
    if (idx % 3 === 1) {
      m.push(); m.t(0, 3, 22); m.cyl(5, 4, 0, 4, 8, 'l'); m.t(0, 0, 2.5); m.barrel(1.3, 1.1, 2, 11, 6, 'a'); m.pop();
      const g = m.glow(null, 0, 14, 24.5, 3 + (ps.flash > 0 ? 4 : 0), col, 0.8); g.auto = true;
    }
    const g = m.glow(null, 0, 0, 24, 5, col, 0.35 + Math.sin(t * 4 + idx) * 0.2); g.auto = true;
  },
  // ЯДРО РОЯ: икосаэдр-реактор в броне из двадцати плит; плиты расходятся по фазам, вокруг — орбиты, глаз смотрит на вас
  core(m, ps) {
    const t = ps.t, col = BOSSES.core.color, rot = ps.rot || 0, ph = ps.ph || 1;
    const vent = ps.expose || 0;
    const armorGap = ph === 1 ? 1.5 : ph === 2 ? 7 + Math.sin(t * 2) * 1.2 : 14 + Math.sin(t * 3) * 2.5;
    const open = armorGap + vent * 13;
    m.push(); m.t(0, 0, 52 + Math.sin(t * 1.2) * 2.5);
    m.push(); m.rz(rot * 0.6);
    const radius = 24 + vent * 4.5;
    const reactor = m.poly(ICO.v.map(v => v.map(axis => axis * radius)), ICO.f, 'a');
    if (vent > 0.15) for (const face of reactor) if (face.n[2] > 0.35)
      face.signalColor = mixHex(col, '#fff1c5', vent * .68);
    m.pop();
    { const g = m.glow(null, 0, 0, 0, 46 + open, col, 0.55 + Math.sin(t * 2) * 0.1); g.auto = true; }
    m.push(); m.rz(rot * 0.35); m.rx(rot * 0.22);
    for (const f of ICO.f) {
      const A = ICO.v[f[0]], B = ICO.v[f[1]], C = ICO.v[f[2]], cx = (A[0] + B[0] + C[0]) / 3, cy = (A[1] + B[1] + C[1]) / 3, cz = (A[2] + B[2] + C[2]) / 3;
      const R0 = 38 + open, R1 = R0 + 3.2, ins = 0.8;
      const P3 = (V, R) => { const x = cx + (V[0] - cx) * ins, y = cy + (V[1] - cy) * ins, z = cz + (V[2] - cz) * ins, l = Math.hypot(x, y, z); return [x / l * R, y / l * R, z / l * R]; };
      const vs = [P3(A, R0), P3(B, R0), P3(C, R0), P3(A, R1), P3(B, R1), P3(C, R1)];
      const paleArmor = ps.sector === 'hive' && Math.abs(cx) > 0.42 && cz >= -0.15;
      m.poly(vs, [[0, 1, 2], [3, 4, 5], [0, 1, 4, 3], [1, 2, 5, 4], [2, 0, 3, 5]], paleArmor ? 'l' : 'm');
    }
    m.pop();
    for (let i = 0; i < 3; i++) { m.push(); m.rz(rot * (0.5 + i * 0.3) + i * 2); m.rx(1.05 + i * 0.42); const rg = m.ring(0, 0, 0, 60 + i * 8, 'z', i === 1 ? '#ffd23f' : col, 1.3, 0.55); rg.auto = true; m.pop(); }
    // глаз-линза к игроку
    m.push(); m.t(0, 40 + open + 3, 0); m.rx(-Math.PI / 2);
    const ey = m.cyl(10, 8, 0, 3.5, 12, 'a');
    if (ey.cap1) { m.glow(ey.cap1, 0, 0, 3.55, ps.laser ? 26 : 14, '#ffe14d', 0.9); m.glow(ey.cap1, 0, 0, 3.55, 4, '#ffffff', 1); }
    m.pop();
    m.pop();
  },
  // ЖНЕЦ: парящий призрак — плащ из пластин, череп с прорезью, две энергокосы
  reaper(m, ps) {
    const st = ps.st, q = ps.q, t = ps.t, vent = ps.expose || 0, col = ps.accent || BOSSES.reaper.color;
    m.push(); m.t(0, 0, 14 + Math.sin(t * 2) * 2 - 7.5 * vent);
    if (ps.spin) m.rz(ps.spin);
    if (st === 'dash') m.rx(-0.45); else if (st === 'wind') m.rx(0.2 * q);
    if (ps.sector === 'orbit') {
      for (const side of [-1, 1]) {
        m.prism([[side * 7, 5], [side * 14, -4], [side * 18, -16], [side * 9, -18], [side * 5, -10]], 16, 23, 'z', 'm');
        m.push(); m.t(side * 11.6, -13.6, 14.5); m.rx(-0.2);
        m.cyl(4.4, 4.8, -8, 3.5, 6, 'd');
        m.cyl(3.2, 3.2, -8.6, -8, 6, 'a'); m.pop();
      }
    } else if (ps.sector === 'neon') {
      for (const side of [-1, 1]) {
        const outer = 13 + 3.3 * vent;
        m.prism([[side * 5, 24], [side * outer, 23], [side * (outer + 2), 10],
          [side * 10, -5], [side * 4, 10]], -7.5, -4.3, 'y', 'l');
      }
      m.prism([[-4.8, 17], [4.8, 17], [6.8, 2], [2.4, -10], [-4.6, -7]], -8.7, -6.1, 'y', 'm');
    } else {
      for (let i = 0; i < 7; i++) { const a = i * TAU / 7; m.push(); m.rz(a); m.t(0, 6.5, 14); m.rx(0.32 + Math.sin(t * 4 + i) * 0.1); m.plate([[-4, 0], [4, 0], [2.2, -17], [-1, -22]], 'y', 0, i % 2 ? 'd' : 'm'); m.pop(); }
    }
    m.prism([[-8, 14], [8, 14], [10, 26], [6, 32], [-6, 32], [-10, 26]], -4.5, 4.5, 'y', 'm');
    if (vent > 0.05) {
      const drive = m.box(-3.8, -5.8, 17, 3.8, 5.8, 30, 'a');
      for (const face of [drive[2], drive[3], drive[5]]) face.signalColor = '#ffe4f6';
      for (const z of [20, 25]) m.box(-4, -6, z, 4, 6, z + 1.4, 'd');
    }
    for (const s of [-1, 1]) {
      const x = s * (3.1 + vent * 5.6);
      m.push(); m.t(x, 0, 0); m.ry(s * vent * 0.22);
      m.box(-2.9, -5.15, 15, 2.9, 5.15, 31.6, 'l');
      m.pop();
    }
    const hd = m.prism([[0, 7.5], [-5, 3], [-4.4, -4], [4.4, -4], [5, 3]], 33, 41, 'z', 'd');
    m.glow(hd.s[0], -2.4, 5.4, 37.5, 3, col, 0.95); m.glow(hd.s[4], 2.4, 5.4, 37.5, 3, col, 0.95);
    for (const s of [-1, 1]) m.strut([s * 3, -2, 40], [s * 8, -9, 50], 1.2, 0.2, 4, 'a', true);
    for (const s of [-1, 1]) {
      let sw = 0.9, fw = 0.3;
      if (st === 'wind' || st === 'dash') { sw = -0.6; fw = 0.1; } else if (st === 'throw') { sw = 1.7 - q * 0.4; fw = 0; } else if (st === 'whirl') { sw = 1.57; fw = 0; }
      else if (ps.recovering) { sw -= 1.18 * vent; fw += 0.48 * vent; }
      else if (st === 'brake') {
        const park = ease.outCubic(seg(q, 0, 0.38));
        sw = lerp(1.57, 0.9 - 1.18 * vent, park);
        fw = lerp(0, 0.3 + 0.48 * vent, park);
      }
      m.push(); m.t(s * 10, 0, 29); m.rz(s * 0.35); m.rx(sw);
      m.cyl(1.8, 1.4, -11, 0, 6, 'l'); m.t(0, 0, -11); m.rx(fw); m.cyl(1.4, 1.1, -10, 0, 6, 'm'); m.t(0, 0, -10);
      if (!ps.thrown) {
        m.strut([0, 0, 4], [0, 0, -26], 0.9, 0.9, 5, 'd', true);
        if (ps.sector === 'hive') {
          m.prism([[-2, -26], [13, -30], [24, -23], [12, -20], [20, -14], [8, -16], [-2, -21]], -1.1, 1.1, 'x', 'a');
        } else {
          const blade = []; for (let k = 0; k <= 7; k++) { const a = k / 7 * 2.2; blade.push([Math.sin(a) * 19, -26 + (1 - Math.cos(a)) * 10 - 2]); }
          for (let k = 7; k >= 0; k--) { const a = k / 7 * 2.2; blade.push([Math.sin(a) * 12.5, -26 + (1 - Math.cos(a)) * 6.5]); }
          m.plate(blade, 'x', 0, 'a');
          const g = m.glow(null, 0, 10, -24, 7, col, 0.5); g.auto = true;
        }
      }
      m.pop();
    }
    m.pop();
  },
  // ПАУЧИХА: восемь трёхзвенных ног, головогрудь с шестью глазами, брюшко с кислотной меткой
  arachna(m, ps) {
    const t = ps.t, col = ps.accent || BOSSES.arachna.color, lift = ps.leapH || 0;
    const vent = ps.expose || 0, crouch = ps.st === 'crouch' ? ps.brace ?? 1 : vent * 1.2;
    m.push(); m.t(0, 0, lift - crouch * 5);
    for (let i = 0; i < 4; i++) for (const s of [-1, 1]) {
      const y0 = 9 - i * 5, ph = ps.wp + i * Math.PI / 2 + (s > 0 ? 0 : Math.PI), sw = Math.sin(ph) * 5 * ps.mv, up = Math.max(0, Math.cos(ph)) * 6 * ps.mv, fan = (1.5 - i) * 0.5;
      const tuck = lift > 4 ? 0.55 : 1;
      m.side = s;
      const hip = [s * 7, y0, 17], knee = [s * (22 * tuck + vent * 1.7), y0 + fan * 14 + sw * 0.5, 32 + up * 0.5 - crouch * 3], foot = [s * (35 * tuck + vent * 4.5), y0 + fan * 28 + sw, lift > 4 ? 8 - lift * 0.2 : up + crouch * 5];
      m.strut(hip, knee, 2.5, 2.1, 5, 'm'); m.strut(knee, foot, 2.1, 0.5, 5, 'l');
    }
    m.side = 0;
    const oc = []; for (let i = 0; i < 8; i++) { const a = i * TAU / 8 + TAU / 16; oc.push([Math.cos(a) * 11, Math.sin(a) * 12 + 3]); }
    const ce = m.prism(oc, 12, 22, 'z', 'm');
    for (let k = 0; k < 6; k++) { const x = (k % 3 - 1) * 3.2, z = 18.5 + Math.floor(k / 3) * 2.6; eEye(m, null, x, 14.6, z, k < 3 ? 1.2 : 0.9, col); }
    for (const s of [-1, 1]) m.strut([s * 3, 14, 14], [s * 1.5, 20, 6], 1.6, 0.3, 4, 'a', true);
    bicone(m, 0, -17, 21, 16, 10, 12, 8, 'm', 'l');
    if (ps.sector === 'cryo' || ps.sector === 'orbit') {
      for (const side of [-1, 1]) {
        m.push(); m.t(side * (10 + 3 * vent), -18, 24);
        if (ps.sector === 'cryo') {
          m.prism([[-8, -4], [5, -4], [8, 2], [4, 9], [-7, 8]], -5.3, 5.3, 'x', 'l');
        } else {
          m.ry(side * Math.PI / 2);
          m.cyl(10, 8, -4, 2, 8, 'm');
          m.cyl(6.6, 5.8, 2, 3.7, 8, 'a');
        }
        m.pop();
      }
    } else if (ps.sector === 'neon') {
      for (const side of [-1, 1]) {
        const x = 14 + 3 * vent;
        m.prism([[side * 4, -27], [side * x, -25], [side * (x + 3), -14], [side * 7, -10]],
          22, 26.8, 'z', 'l');
      }
    } else if (ps.sector === 'hive') {
      for (const side of [-1, 1]) m.prism([[-32, 23], [-21, 32], [-16, 40], [-24, 36]],
        side * 4 - 2.7, side * 4 + 2.7, 'x', 'l');
    }
    m.push(); m.t(0, -17, 32.5);
    const cell = m.cyl(5.75, 5.25, 0, 1.8, 8, 'a');
    if (vent > 0.05) cell.cap1.signalColor = mixHex(col, '#fff8ca', 0.7 * vent);
    for (const s of [-1, 1]) {
      m.push(); m.t(s * (2.75 + vent * 6.9), 0, 0.85 + vent * 3.2); m.ry(-s * vent * 0.65);
      m.prism([[-2.9, -4.6], [2.6, -4.6], [3.3, 0], [2.6, 4.6], [-2.9, 4.6]], 0, 1.8, 'z', 'l');
      m.pop();
    }
    m.pop();
    const pulse = ps.st === 'eggs' ? 1 : 0.4 + Math.sin(t * 3) * 0.2;
    const g = m.glow(null, 0, -17, 26, 14 * pulse, col, 0.55); g.auto = true;
    m.pop();
  },
  // СТРАЖ РЕЛЕ: гусеничное основание, поворотная головка и две сдвижные створки.
  warden(m, ps) {
    const col = ps.accent || BOSSES.warden.color, opening = ps.expose || 0, charge = ps.charge || 0;
    for (const side of [-1, 1]) {
      const track = [[-23, 5], [-18, 0], [18, 0], [23, 5], [23, 11], [17, 16], [-17, 16], [-23, 11]];
      m.prism(track, Math.min(side * 14, side * 27), Math.max(side * 14, side * 27), 'x', 'd');
      for (const y of [-12, 12]) {
        m.push(); m.t(side * 26.7, y, 7.4); m.ry(side * Math.PI / 2);
        m.cyl(5.3, 5.3, 0, 1.55, 8, 'm'); m.pop();
      }
      const end = m.box(side * 20 - 4.6, 19.9, 6.2, side * 20 + 4.6, 23.15, 9.8, 'a');
      m.line(end[3], side * 20 - 3.2, 23.18, 8, side * 20 + 3.2, 23.18, 8, col, 1.3, 0.85).signal = true;
    }
    m.box(-15.2, -17.5, 8, 15.2, 16.2, 15.8, 'd');
    m.cyl(16.5, 15.4, 14.6, 21.4, 10, 'l');
    m.push(); m.rz(ps.turn || 0);
    m.prism([[-20, 21], [20, 21], [20, 33], [15.5, 45], [-15.5, 45], [-20, 33]], -14.3, 17.2, 'y', 'm');
    m.box(-10, -15, 40, 10, -8, 49.5, 'l');
    if (ps.sector === 'rust') {
      for (const y of [-12, -4, 4]) m.prism([[-13, 43], [13, 43], [11, 55], [-11, 55]], y - 1.6, y + 1.6, 'y', 'm');
    } else if (ps.sector === 'cryo') {
      for (const side of [-1, 1]) {
        const x = side * (19 + opening * 4);
        m.prism([[12, 28], [20, 27], [20, 47], [15, 49]], x - 3.1, x + 3.1, 'x', 'l');
      }
    } else if (ps.sector === 'neon') {
      m.strut([0, -5, 47], [0, -5, 59], 2.8, 1.9, 5, 'm');
      m.prism([[-10, 58], [10, 58], [7, 64], [-7, 64]], -8, -2, 'y', 'a');
    } else if (ps.sector === 'orbit') {
      for (const x of [-10.8, 0, 10.8]) {
        m.push(); m.t(x, 0, 44);
        m.cyl(4.5, 4.5, 0, 4.2, 6, 'd'); m.cyl(3.7, 3.7, 4.2, 6, 6, 'a'); m.pop();
      }
    }
    const lens = m.box(-8.6, 16.7, 20.3, 8.6, WARDEN_PULSE.port, 27.9, 'd')[3];
    const port = WARDEN_PULSE.port, z = BOSS_ZC.warden;
    m.mark('wardenPort', 0, port, z);
    lens.signalColor = mixHex('#653a25', '#ffeba8', charge * 0.8);
    m.line(lens, -6.6, port + 0.02, z, 6.6, port + 0.02, z, col, 1.5, 0.5 + charge * 0.45).signal = true;
    if (charge > 0.05) m.glow(lens, 0, port + 0.03, z, 1.5 + charge * 5, col, charge * 0.86);
    const rail = m.box(-24.2, 14.8, 44.0, 24.2, 21.0, 46.5, 'd');
    if (opening > 0.05) {
      const core = m.box(-12.6, 17.1, 32.3, 12.6, 17.8, 42.8, 'a')[3];
      core.signalColor = mixHex(col, '#fff6c9', 0.6);
      for (const x of [-5, 5]) m.box(x - 0.8, 17.8, 32.9, x + 0.8, 18.05, 41.9, 'd');
      m.glow(core, 0, 17.82, 37.5, 5 + opening * 5, col, opening * 0.52);
    }
    for (const side of [-1, 1]) {
      const inner = side * 0.55, outer = side * 14.75;
      m.push(); m.t(side * 9 * opening, 0, opening * 2);
      m.mark(side < 0 ? 'wardenDoorL' : 'wardenDoorR', (inner + outer) / 2, 21.4, 38.3);
      m.box(Math.min(inner, outer), 17.5, 31.2, Math.max(inner, outer), 21.4, 45.4, 'l');
      m.pop();
    }
    m.line(rail[5], -15.6, 18.6, 46.52, 15.6, 18.6, 46.52, col, 1.4, 0.68).signal = true;
    m.pop();
  },
  // ЗАТВОР: короткие полозья, два шлюза и один центральный привод.
  sluice(m, ps) {
    const color = BOSSES.sluice.color, press = ps.press || 0, expose = ps.expose || 0;
    const xPort = SLUICE_FLOW.portX, yPort = SLUICE_FLOW.portY;
    for (const side of [-1, 1]) {
      const x = side * xPort;
      m.side = side;
      m.prism([[-22, 5], [-16, 0], [15, 0], [22, 4], [21, 8], [-21, 8]],
        x - 5.6, x + 5.6, 'x', 'd');
      m.strut([x, -12, 7], [x, -8, 32], 4.0, 3.1, 6, 'm');
      m.strut([x, 10, 6], [x, -8, 27], 4.1, 3.0, 6, 'd');
      const outlet = m.box(x - 6.8, 12.3, 6.3, x + 6.8, yPort, 12.6, 'm')[3];
      m.mark(side < 0 ? 'sluicePortL' : 'sluicePortR', x, yPort, 9.3);
      for (const edge of [-1, 1]) {
        const lipX = x + edge * 6.6;
        m.box(lipX - 1.25, 16, 5.7, lipX + 1.25, yPort + 0.05, 13.2, 'l');
      }
      m.line(outlet, x - 4.6, yPort + 0.02, 9.3, x + 4.6, yPort + 0.02, 9.3,
        color, 1.8, 0.45 + 0.54 * press).signal = true;
      const jointX = side * (24.05 + 11.25 * expose), jointZ = 28.7 - 5.5 * press + 0.8 * expose;
      m.strut([x, 9.8, 38.5], [jointX, 16.1, jointZ], 1.9, 2.5, 8, 'l');
    }
    m.side = 0;
    m.box(-26.5, -17, 5.1, 26.5, 15.8, 15.3, 'd');
    m.prism([[-20.3, 15], [20.3, 15], [20.3, 30], [13, 41.5], [-13, 41.5], [-20.3, 30]],
      -17, 17.3, 'y', 'm');
    m.box(-34.5, 3.3, 36.5, 34.5, 14.2, 42.5, 'l');
    m.mark('sluiceDrive', 0, 19.5, 28.6);
    m.push(); m.t(0, 17.1, 28.6); m.rx(-Math.PI / 2);
    m.cyl(9.4, 9.4, 0, 1.6, 8, 'd');
    const drive = m.cyl(6.7, 6.7, 1.4, 2.4, 8, 'a');
    drive.cap1.signalColor = mixHex('#36535c', '#cafff5', expose);
    if (expose > 0.03) m.glow(drive.cap1, 0, 0, 2.42, 8, color, expose * 0.7);
    m.pop();
    for (const side of [-1, 1]) {
      m.side = side;
      const panel = [[1.0, 15.2], [20.5, 15.2], [25.5, 20.5],
        [25.5, 34.1], [21.3, 37.8], [1.0, 37.8]].map(([x, z]) => [side * x, z]);
      m.push(); m.t(side * 11.25 * expose, 0, -5.5 * press + 0.8 * expose);
      m.mark(side < 0 ? 'sluiceGateL' : 'sluiceGateR', side * 13, 22.8, 26.5);
      m.prism(panel, 19.8, 23.1, 'y', 'l');
      m.box(Math.min(side * 23.1, side * 25.0), 13.4, 26.4,
        Math.max(side * 23.1, side * 25.0), 21.1, 31.5, 'd');
      m.pop();
    }
    m.side = 0;
  },
  // КРАНОВЩИК: портальная рама с двумя направляющими и приводом под верхней фермой.
  dockkeeper(m, ps) {
    const color = ps.accent || BOSSES.dockkeeper.color, expose = ps.expose || 0;
    const beam = m.prism([[-37, 45], [37, 45], [37, 52], [32, 57], [-32, 57], [-37, 52]], -10, 12, 'y', 'm');
    m.box(-15.5, 5, 30, 15.5, 18, 45.4, 'd');
    const drive = m.box(-10.5, 17.8, 33.2, 10.5, 19.8, 42.6, 'a');
    m.mark('dockDrive', 0, 19.82, 37.9);
    if (expose > 0.05) {
      drive[3].signalColor = mixHex(color, '#effde7', 0.6);
      m.line(drive[3], -7.5, 19.82, 37.9, 7.5, 19.82, 37.9, '#f3ffe5', 1.6, 0.95).signal = true;
    }
    m.line(beam.t, -22, 12.02, 52, 22, 12.02, 52, color, 1.15, 0.72).signal = true;
    if (ps.sector === 'rust') {
      const hookZ = lerp(35, 18, ps.press);
      m.box(-7.3, 5, 52, 7.3, 15, 60, 'm');
      m.strut([-4.4, 12, 57], [-4.4, 24, 50], 2.8, 2.2, 5, 'l');
      m.strut([4.4, 12, 57], [4.4, 24, 50], 2.8, 2.2, 5, 'l');
      m.strut([0, 24, 50], [0, 24, hookZ], 1.3, 1.3, 5, 'd');
      m.prism([[-5.7, hookZ + 3], [3, hookZ + 3], [7, hookZ - 3], [6.8, hookZ - 10],
        [0, hookZ - 13], [-5.7, hookZ - 9], [-4, hookZ - 5], [0, hookZ - 8], [2.4, hookZ - 4], [-5.7, hookZ - 2]], 22, 26, 'y', 'l');
    } else if (ps.sector === 'neon') {
      for (const x of [-21, 21]) {
        m.box(x - 5, -6.5, 55.8, x + 5, 7.5, 64, 'd');
        m.box(x - 2, -4.5, 63.8, x + 2, 5.5, 65.6, 'a');
      }
    }
    for (const side of [-1, 1]) {
      m.side = side;
      m.push(); m.t(side * 28, 0, 0);
      m.prism([[-19, 3], [-15, 0], [15, 0], [19, 3], [19, 7], [15, 10], [-15, 10], [-19, 7]], -8, 8, 'x', 'd');
      m.box(-4.2, -8.7, 9.5, 4.2, 7.5, 46, 'm');
      m.box(-2.2, 7.2, 9.6, 2.2, 11.6, 45.7, 'l');
      if (ps.sector === 'orbit') m.box(-7.6, -12, 12, 7.6, 12, 45.1, 'l');
      const down = ps.side === side ? ps.press : 0;
      const plateY = 11.24, plateZ = 27.1 - 19.2 * down;
      m.box(-7.3, plateY, plateZ, 7.3, plateY + 3.5, plateZ + 13.7, 'm');
      const signal = ps.side === side ? (ps.closed ? '#ffae98' : '#ffd08a') : color;
      const bar = m.box(-5.3, plateY + 3.4, plateZ + 2.3, 5.3, plateY + 4.05, plateZ + 4.55, 'a');
      bar[3].signalColor = mixHex('#3b324e', signal, ps.side === side ? 0.85 : 0.58);
      m.mark(side < 0 ? 'dockHoistL' : 'dockHoistR', 0, plateY + 4.05, plateZ + 3.3);
      m.pop();
    }
    m.side = 0;
    for (const side of [-1, 1]) {
      m.push(); m.t(side * 8.6 * expose, -1.6 * expose, 2.7 * expose);
      const inner = side * 0.45, outer = side * 13.5;
      m.box(Math.min(inner, outer), 19.4, 32, Math.max(inner, outer), 22, 43.8, 'l');
      m.pop();
    }
  },
  // щитовой узел ядра: октаэдр-пилон с кольцом
  node(m, ps) {
    m.push(); m.t(0, 0, 22 + Math.sin(ps.t * 3 + ps.idx) * 2); m.rz(ps.t * 1.5);
    m.poly(OCTA.v.map(v => [v[0] * 9, v[1] * 9, v[2] * 13]), OCTA.f, 'm');
    const belt = m.cyl(8.7, 8.7, -2, 2, 4, 'l', true);
    for (const face of belt.s) face.signalColor = '#32636a';
    const rg = m.ring(0, 0, 0, 13, 'z', '#46e3ff', 1.1, 0.8); rg.auto = true;
    const g = m.glow(null, 0, 0, 0, 12, '#46e3ff', 0.7); g.auto = true;
    m.pop();
  },
};

/* ===== Поза босса по состоянию ИИ ===== */
function exposedMechanism(e) {
  const ai = e.ai, opening = BOSSES[e.bid].opening;
  const attack = e.campaignAttack;
  if (e.inv || e.phaseT > 0 || (e.bid === 'core' && (e.dmgRes || ai.waitingForShield))) return 0;
  if (attack?.recovering) {
    const q = attack.t / (attack.opening?.time ?? attack.profile.recovery);
    return ease.outCubic(seg(q, 0, 0.19)) * (1 - ease.inOutCubic(seg(q, 0.78, 1)));
  }
  if (!opening || ai.s !== opening.state) return 0;
  const q = clamp(1 - ai.t / (ai.openingDuration ?? opening.time), 0, 1);
  return ease.outCubic(seg(q, 0, 0.19)) * (1 - ease.inOutCubic(seg(q, 0.78, 1)));
}

function bossPose(e, t) {
  const a = e.ai, bid = e.bid, toP = Math.atan2(P.y - e.y, P.x - e.x);
  const accent = e.campaignEncounter?.signature?.accent;
  const skin = { sector: e.campaignEncounter && G.sector?.id, accent };
  const attack = e.campaignAttack?.profile ? e.campaignAttack : null;
  const winding = attack && !attack.recovering;
  const direction = winding ? attack.shapes.find(shape => shape.len)?.ang ?? attack.heading : toP;
  const signal = winding ? clamp(attack.t / attack.dur, 0, 1) : 0;
  const pal = encounterBossPal(e);
  if (bid === 'hammer') {
    const impact = a.s === 'slamImpact';
    const st = attack ? attack.recovering ? 'recover' : attack.fired ? 'charge' : 'wind' : impact ? 'slam' : a.s || 'walk';
    const dur = { slam: HAMMER_SLAM.warning, wind: a.windDuration, summon: HAMMER_SUMMON, recover: a.openingDuration }[st] || 1;
    const yaw = attack ? attack.recovering ? attack.heading : direction : st === 'walk' ? toP : a.ang;
    const q = attack ? attack.recovering ? attack.t / (attack.opening?.time || 1) : signal
      : impact ? 1 : st === 'charge' ? a.charge.travel / (a.charge.len || 1) : clamp(1 - a.t / dur, 0, 1);
    const accent = hammerAccent(e), cold = hammerIsCold(e);
    return { ...skin, st, q, wp: e.t * (st === 'charge' ? 9 : 4.2), yaw, t, accent,
      recoverFromSlam: a.recoverFromSlam, cold,
      pal: cold ? bossArmorPalette(bid, skin.sector,
        enemyPal({ ...G.sector.pal, enemy: '#79d6ef', enemyD: '#264967', enemyL: '#d8f8ff' }, accent, false)) : pal };
  }
  if (bid === 'hive') {
    const launching = winding && attack.shapes.some(shape => shape.kind === 'beacon');
    const st = launching ? attack.fired ? 'launch' : 'unseal' : a.s;
    const expose = e.campaignAttack?.recovering ? exposedMechanism(e) : 0;
    const nativeOpen = st === 'launch' ? 1 :
      st === 'unseal' ? ease.outCubic(launching ? signal : clamp(1 - a.t / HIVE_HATCH.unseal, 0, 1)) :
        st === 'seal' ? ease.inOutCubic(clamp(a.t / HIVE_HATCH.seal, 0, 1)) : 0;
    return { ...skin, st, t, rot: e.rot || 0, open: Math.max(nativeOpen, expose), expose,
      fire: st === 'spiral' ? 1 : Math.max(signal * 0.65, clamp(a.flare || 0, 0, 1)), yaw: Math.PI / 2, pal };
  }
  if (bid === 'reaper') {
    const st = winding ? attack.fired ? (skin.sector === 'neon' ? 'whirl' : 'dash') : 'wind' : a.s || 'walk';
    const dur = { wind: 0.65, dash: 0.8, throw: 0.5, whirl: 2.2, brake: BOSSES.reaper.opening.time }[st] || 1;
    const q = winding ? signal : st === 'walk' ? 0 : clamp(1 - a.t / dur, 0, 1);
    const spin = st === 'whirl' ? (winding ? (attack.t - attack.dur) * 13 : t * 14) : st === 'brake' ? lerp(a.brakeSpin || 0, TAU, ease.outCubic(seg(q, 0, 0.38))) : 0;
    return { ...skin, st, q, t, yaw: winding ? direction : st === 'dash' || st === 'wind' ? a.ang : toP, spin, thrown: G.ebullets.some(b => b.kind === 'scythe' && b.host === e),
      recovering: e.campaignAttack?.recovering, expose: exposedMechanism(e), pal };
  }
  if (bid === 'arachna') {
    const st = winding ? attack.shapes.some(shape => shape.kind === 'beacon') ? 'eggs' : 'crouch' : a.s || 'walk';
    return { ...skin, st, q: 0, wp: e.t * 7, mv: st === 'walk' && !e.campaignAttack ? 1 : 0, t, leapH: e.leapH || 0,
      brace: winding ? ease.outCubic(signal) : undefined,
      yaw: winding ? direction : st === 'leap' || st === 'crouch' ? Math.atan2(a.ty - e.y, a.tx - e.x) : toP, expose: exposedMechanism(e), pal };
  }
  if (bid === 'serpent') {
    const expose = exposedMechanism(e), idle = 0.15 + Math.sin(t * 5) * 0.1;
    const contraction = a.s === 'jawOpen' ? ease.inOutCubic(seg(1 - a.t / (a.openingDuration ?? BOSSES.serpent.opening.time), 0.72, 1)) : 1;
    const open = winding ? lerp(idle, 1.02, signal) : e.campaignAttack?.recovering ? lerp(idle, 1.10, expose)
      : a.s === 'wind' || a.s === 'lunge' ? 1 : lerp(1, idle, contraction) + expose * 0.22;
    return { ...skin, t, open, expose, yaw: winding ? a.ang ?? direction : a.ang ?? toP, pal };
  }
  if (bid === 'warden') {
    const walking = a.s === 'walk', yaw = (walking ? e.ang : a.yaw) ?? toP;
    const turn = winding ? -angDiff(yaw, attack.profile.guard ? attack.heading : direction)
      : walking || a.ang === undefined ? 0 : -angDiff(yaw, a.ang);
    const charge = winding ? signal : a.s === 'charge' ? clamp(1 - a.t / a.chargeDuration, 0, 1) : a.s === 'impact' ? 1 : 0;
    return { ...skin, t, yaw, turn, charge, expose: exposedMechanism(e), pal };
  }
  if (bid === 'sluice') {
    const flow = a.s === 'sluicing' ? a.flow : null;
    const press = winding ? 0.6 * signal : flow ? ease.inOutCubic(seg(flow.t, flow.warning - 0.24, flow.warning + 0.12)) *
      (1 - ease.inOutCubic(seg(flow.t, flow.dur - 0.16, flow.dur))) : 0;
    return { ...skin, t, yaw: winding ? direction : a.s === 'walk' ? e.ang ?? toP : a.ang ?? toP, press, expose: exposedMechanism(e), pal };
  }
  if (bid === 'dockkeeper') {
    const closed = winding ? attack.fired : a.s === 'gateClosed', gates = a.gates;
    const easingOut = attack?.recovering && skin.sector === 'rust' ? 0.7 * (1 - ease.outCubic(seg(attack.t, 0, 0.38))) : 0;
    const press = winding ? attack.fired ? 1 : signal * 0.52 : closed ? 1 - ease.inOutCubic(1 - clamp(a.t / 0.14, 0, 1))
      : gates ? 0.22 * ease.inCubic(clamp(1 - a.t / gates.warning, 0, 1)) : easingOut;
    return { ...skin, t, yaw: Math.PI / 2, side: winding ? 1 - 2 * (attack.index % 2) : gates ? 1 - 2 * gates.index : 0, press, closed, expose: exposedMechanism(e), pal };
  }
  return { ...skin, t, rot: e.rot || 0, ph: a.ph || 1, laser: !!a.laserOn, yaw: toP, expose: exposedMechanism(e), pal };
}
function bossMesh(bid, ps, sc) {
  const m = new Mesh(); m.zc = BOSS_ZC[bid] * sc;
  m.push(); m.mul(m3yaw(ps.yaw || 0)); m.sc(sc); BOSS_M[bid](m, ps); m.pop();
  return m;
}
// высадка: детали падают с неба по порядку постройки (сначала ноги, потом корпус) и защёлкиваются
function skyAssemble(q, seed) {
  return m => {
    const n = m.prims.length;
    m.animate(pr => {
      const i = pr.i, p = clamp((q - (i / n) * 0.55) / 0.42, 0, 1);
      if (p <= 0) return PRIM_HIDE;
      if (p >= 1) return null;
      const h1 = hsh(i + 1, seed), h2 = hsh(i + 5, seed + 2), r = 1 - ease.outBack(p);
      return { m: animMat(pr.c, (h1 - 0.5) * 40 * r, (h2 - 0.5) * 40 * r, 170 * r, h2 - 0.5, h1 - 0.5, 0.4, (1 - p) * (2 + h1 * 3), 1), al: Math.min(1, p * 3), nodec: true };
    }, d => (q < 0.97 ? PRIM_HIDE : null));
  };
}
function drawBoss3D(c, e, z, e0, f0, t) {
  const bid = e.bid, sc = bossSc(e), ps = bossPose(e, t), view = enemyView();
  const m = bossMesh(bid, ps, sc);
  if (e.intro > 0) skyAssemble(1 - e.intro / BOSS_INTRO, e.id)(m);
  // смена фазы: броня «вздыхает» — детали расходятся и возвращаются
  else if (e.phaseT > 0) explodeAnim(0.45 * Math.sin(Math.PI * (1 - e.phaseT / 1.4)))(m);
  c.setTransform(z, 0, 0, z, e.x * z + e0, e.y * z * RENDER.k + f0);
  renderMesh(c, m, ps.pal, view, {});
  if (e.flash > 0.035) { c.save(); c.globalCompositeOperation = 'lighter'; c.globalAlpha = 0.16; renderMesh(c, m, ps.pal, view, { flat: '#ffffff' }); c.restore(); }
  if (e.st.chillT > 0 || e.st.freezeT > 0) { c.save(); c.globalCompositeOperation = 'lighter'; c.globalAlpha = 0.18; renderMesh(c, m, ps.pal, view, { flat: '#9ff0ff' }); c.restore(); }
  if (e.enraged) { c.save(); c.globalCompositeOperation = 'lighter'; c.globalAlpha = 0.1 + Math.sin(t * 10) * 0.06; renderMesh(c, m, ps.pal, view, { flat: '#ff2a3a' }); c.restore(); }
  worldT(c);
  if (bid === 'core') {
    if (e.dmgRes) { c.save(); c.globalCompositeOperation = 'lighter'; c.strokeStyle = rgba('#46e3ff', 0.5 + Math.sin(t * 8) * 0.2); c.lineWidth = 2; c.beginPath(); c.arc(e.x, e.y, e.r * 1.25, 0, TAU); c.stroke(); c.restore(); }
    if (e.ai.laserOn) {
      c.save(); c.globalCompositeOperation = 'lighter'; c.lineCap = 'round';
      for (const off of [0, Math.PI]) {
        const a = e.ai.lang + off, x2 = e.x + Math.cos(a) * 720, y2 = e.y + Math.sin(a) * 720;
        c.strokeStyle = rgba('#ff3d5a', 0.7); c.lineWidth = 30 + Math.sin(t * 50) * 3; c.beginPath(); c.moveTo(e.x, e.y); c.lineTo(x2, y2); c.stroke();
        c.strokeStyle = '#ffffff'; c.lineWidth = 8; c.stroke();
      }
      c.restore();
    }
  }
}
function drawBossShadow(c, e) {
  const sc = bossSc(e), view = enemyView(), cp = Math.cos(VIEW_PITCH[view]), sn = Math.max(0.42, Math.sin(VIEW_PITCH[view]));
  const q = e.intro > 0 ? 1 - e.intro / BOSS_INTRO : 1, rx = e.r * BOSS_VIS[e.bid] * (e.bid === 'serpent' ? 1.1 : 1.25) * (0.4 + 0.6 * q), ry = rx * (RENDER.k < 1 ? 1 : sn);
  c.drawImage(shadowBlob(), e.x - rx, e.y + upY(BOSS_ZC[e.bid] * sc * cp) - ry, rx * 2, ry * 2);
}

// позвонки змея: живые модели, при высадке собираются вслед за головой
function drawSeg3D(c, e, z, e0, f0, t) {
  const B = e.parent, sc = e.r / 17 * BOSS_VIS.serpent, view = enemyView(), cp = Math.cos(VIEW_PITCH[view]), sn = Math.max(0.42, Math.sin(VIEW_PITCH[view]));
  const ps = { t, idx: e.idx, flash: e.flash, pal: B ? encounterBossPal(B) : bossPal('serpent'), yaw: e.ang || 0 };
  const m = new Mesh(); m.zc = 12 * sc;
  m.push(); m.mul(m3yaw(ps.yaw)); m.sc(sc); BOSS_M.seg(m, ps); m.pop();
  if (B && B.intro > 0) { const q = 1 - B.intro / BOSS_INTRO; skyAssemble(clamp((q - 0.25 - e.idx * 0.025) / 0.6, 0, 1), e.id)(m); }
  worldT(c);
  const rx = e.r * 1.15, ry = rx * (RENDER.k < 1 ? 1 : sn); c.drawImage(shadowBlob(), e.x - rx, e.y + upY(12 * sc * cp) - ry, rx * 2, ry * 2);
  c.setTransform(z, 0, 0, z, e.x * z + e0, e.y * z * RENDER.k + f0);
  renderMesh(c, m, ps.pal, view, {});
  if (e.flash > 0) { c.save(); c.globalCompositeOperation = 'lighter'; c.globalAlpha = 0.4; renderMesh(c, m, ps.pal, view, { flat: '#ffffff' }); c.restore(); }
}
// щитовые узлы ядра: пилоны с лучом к хозяину
function drawNode3D(c, e, z, e0, f0, t) {
  const view = enemyView(), cp = Math.cos(VIEW_PITCH[view]), ps = { t, idx: e.id % 7, pal: bossPal('core') };
  const m = new Mesh(); m.zc = 22;
  m.push(); BOSS_M.node(m, ps); m.pop();
  if (e.host && e.host.alive) {
    worldT(c);
    c.save(); c.globalCompositeOperation = 'lighter'; c.strokeStyle = rgba('#46e3ff', 0.35 + Math.sin(t * 9 + e.id) * 0.15); c.lineWidth = 2; c.setLineDash([6, 5]);
    c.beginPath(); c.moveTo(e.x, e.y); c.lineTo(e.host.x, e.host.y); c.stroke(); c.restore();
  }
  worldT(c);
  { const ry = RENDER.k < 1 ? 14 : 7; c.drawImage(shadowBlob(), e.x - 14, e.y + upY(22 * cp) - ry, 28, ry * 2); }
  c.setTransform(z, 0, 0, z, e.x * z + e0, e.y * z * RENDER.k + f0);
  renderMesh(c, m, ps.pal, view, {});
  if (e.flash > 0) { c.save(); c.globalCompositeOperation = 'lighter'; c.globalAlpha = 0.5; renderMesh(c, m, ps.pal, view, { flat: '#ffffff' }); c.restore(); }
}
// гибель: корпус разваливается на детали
function bossWreck(e) {
  const bid = e.bid, sc = bossSc(e), ps = bossPose(e, G.time);
  addWreck({ x: e.x, y: e.y, k: 1, dur: 1.9, pal: ps.pal, D: e.r * 1.5, build: () => bossMesh(bid, ps, sc) });
  if (e.segs) e.segs.forEach((s, i) => {
    const sps = { t: G.time, idx: s.idx, flash: 0, pal: ps.pal, yaw: s.ang || 0 }, ssc = s.r / 17 * BOSS_VIS.serpent;
    addWreck({ x: s.x, y: s.y, k: 1, dur: 1.1 + i * 0.04, pal: ps.pal, D: s.r * 1.6, build: () => { const m = new Mesh(); m.zc = 12 * ssc; m.push(); m.mul(m3yaw(sps.yaw)); m.sc(ssc); BOSS_M.seg(m, sps); m.pop(); return m; } });
  });
}
/* --- превью для справочника --- */
function drawBossPreview(cv, bid) {
  const c = cv.getContext('2d'), w = cv.width, h = cv.height;
  const previewSector = { hammer: 'rust', sluice: 'cryo', arachna: 'cryo', reaper: 'neon', hive: 'orbit', core: 'hive' }[bid] || 'rust';
  const sector = campaignSector(previewSector) || SECTORS[0];
  const encounter = campaignBossSchedule(sector.id).find(item => item.id === bid);
  const pal = encounterBossPal({ bid, campaignEncounter: encounter }, sector);
  const ps = { sector: sector.id, accent: pal.a, st: 'walk', q: 0, wp: 0.6, t: 1, rot: 0.4,
    open: 0.3, fire: 0, ph: 2, idx: 1, pal, yaw: Math.PI / 2 - 0.55 };
  const m = bossMesh(bid, ps, 1);
  let x0 = 1e9, x1 = -1e9, y0 = 1e9, y1 = -1e9;
  const phi = VIEW_PITCH.front, sp = Math.sin(phi), cp = Math.cos(phi);
  for (const v of m.V) { const x = v[0], y = -v[1] * sp - (v[2] - m.zc) * cp; x0 = Math.min(x0, x); x1 = Math.max(x1, x); y0 = Math.min(y0, y); y1 = Math.max(y1, y); }
  const s = Math.min(w / (x1 - x0), h / (y1 - y0)) * 0.86;
  c.setTransform(1, 0, 0, 1, 0, 0); c.clearRect(0, 0, w, h);
  c.setTransform(s, 0, 0, s, w / 2 - (x0 + x1) / 2 * s, h / 2 - (y0 + y1) / 2 * s);
  renderMesh(c, m, pal, 'front', {});
}
