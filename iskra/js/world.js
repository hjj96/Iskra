'use strict';
/* ===== Живые локации: опасности секторов и ретрансляторы Роя ===== */

/* ---------- Опасности: стоят на карте и работают по циклу ----------
   цикл: [0, t0) — покой, [t0, t1) — предупреждение, [t1, per) — удар/работа */
const CHANNEL_HALF_LENGTH = 128, CHANNEL_HALF_WIDTH = 56;
const DOCK_SHUTTERS = { offset: 64, halfWidth: 52, halfDepth: 16, halfPeriod: 3.2, warning: 1.1 };
const PRESS_IMPACT_CUE = 0.35;
const HAZ = {
  rust: { id: 'press', name: 'Пресс-молоты', col: '#ffb43d', per: 4.4, t0: 2.8, t1: 3.6, cell: 760, ch: 0.42, r: 44,
    d: 'Пунктирный круг отмечает зону удара пресса. Заманите Рой под молот: он давит обычные машины и наносит тяжёлый урон элите и боссам.' },
  neon: { id: 'fence', name: 'Лазерные заборы', col: '#ff3fa4', per: 5.2, t0: 2.4, t1: 3.2, cell: 800, ch: 0.45, len: 240, w: 14,
    d: 'Пунктир показывает полосу, в которой включится луч на 2 секунды. Луч режет машины Роя и ранит робота. Рывок проходит насквозь.' },
  hive: { id: 'geyser', name: 'Кислотные гейзеры', col: '#c6ff3d', per: 6.2, t0: 3.6, t1: 4.5, cell: 720, ch: 0.45, r: 56,
    d: 'Жерла выбрасывают столб кислоты, пузыри — за секунду до извержения. Кислота плавит всё вокруг, и Рой тоже.' },
  cryo: { id: 'vent', name: 'Криовыбросы', col: '#9ff0ff', per: 6.6, t0: 4.0, t1: 4.8, cell: 740, ch: 0.45, r: 72,
    d: 'Решётки сброса раз в несколько секунд выбрасывают облако жидкого азота: Рой вмерзает намертво, робота ранит и замедляет. Белые кольца и туман — сигнал.' },
  orbit: { id: 'lock', name: 'Шлюзы', col: '#ffd36b', per: 7.2, t0: 4.6, t1: 5.4, cell: 820, ch: 0.42, r: 150, hole: 30,
    d: 'Люки шлюзов раскрываются почти на две секунды: разгерметизация тянет всё к проёму, а машины в самом проёме выбрасывает за борт. Мигающие полосы — сигнал.' },
  foundry: { id: 'inductor', name: 'Индукционные плиты', col: '#ffb86a', per: 7.5, t0: 5.6, t1: 6.7, cell: 770, ch: 0.38, r: 74,
    d: 'Штриховка предупреждает, какая половина плиты даст импульс. Перейдите за шов или выйдите за обод. Следующий импульс ударит по другой половине.' },
  spillway: { id: 'current', name: 'Сбросные каналы', col: '#85edf5', per: 6.85, t0: 3.6, t1: 4.75, cell: 790, ch: 0.42,
    r: Math.hypot(CHANNEL_HALF_LENGTH, CHANNEL_HALF_WIDTH), halfLength: CHANNEL_HALF_LENGTH, halfWidth: CHANNEL_HALF_WIDTH, speed: 76,
    d: 'Пунктир предупреждает о сбросе воды. Стрелки показывают, куда поток сдвинет наземные машины. Пересеките канал поперёк или воспользуйтесь сухим настилом.' },
  dock: { id: 'shutters', name: 'Сборочные створки', col: '#ffc777', ch: 0, r: 148,
    d: 'Створки перекрывают проходы по очереди. Пунктир предупреждает о смыкании, бирюзовая стрелка показывает открытый проход. Боковая галерея открыта всегда.' },
};
const HZ_CACHE = new Map(), HZ_LIST = [];
function hazDef() { return G.sector ? HAZ[G.sector.id] || null : null; }
function resetWorld() { HZ_CACHE.clear(); HZ_LIST.length = 0; resetStructures(); resetSectorRoute(); G.relay = null; G.nestT = undefined; G.nestKills = 0; G.relayT = 70; G.relayN = 0; G.surgeT = 0; }
const smooth01 = q => q * q * (3 - 2 * q);

function addHazardForFrame(h, H) {
  if (H.id === 'shutters') {
    const time = G.time + h.off, { halfPeriod, warning } = DOCK_SHUTTERS;
    const cycle = Math.floor((time + 1e-8) / halfPeriod);
    h.u = Math.max(0, time - cycle * halfPeriod);
    h.ph = h.u + 1e-8 < warning ? 1 : 2;
    h.cycle = cycle;
    const chosen = h.zones[cycle % 2];
    for (const zone of h.zones) {
      zone.state = zone !== chosen ? 'open' : h.ph === 1 ? 'warning' : 'closed';
      zone.progress = zone.state === 'warning' ? h.u / warning : 0;
    }
    h.closedZone = h.ph === 2 ? chosen : null;
    HZ_LIST.push(h);
    return;
  }
  h.u = (G.time + h.off) % H.per;
  h.ph = h.u < H.t0 ? 0 : h.u < H.t1 ? 1 : 2;
  HZ_LIST.push(h);
}

function dockShutterZone(x, y, side, halfDepth = DOCK_SHUTTERS.halfDepth) {
  return { x: x + side * DOCK_SHUTTERS.offset, y, hw: DOCK_SHUTTERS.halfWidth, hd: halfDepth };
}

function dockShutterCovers(o, zone, r = 0) {
  const dx = Math.max(0, Math.abs(o.x - zone.x) - zone.hw);
  const dy = Math.max(0, Math.abs(o.y - zone.y) - zone.hd);
  return r > 0 ? dx * dx + dy * dy < r * r : dx === 0 && dy === 0;
}

function resolveDockShutter(zone, closing, dmg) {
  const radius = P.r * 0.7;
  if (!dockShutterCovers(P, zone, radius)) return null;
  if (closing) hurtPlayer(dmg, null);
  return pushOut(P, radius, zone);
}

function setHazardGeometry(h, H) {
  if (H.id === 'shutters') {
    h.zones = [-1, 1].map(side => ({ ...dockShutterZone(h.x, h.y, side), side, state: 'open', progress: 0 }));
    h.closedZone = null;
    return;
  }
  if (H.id !== 'fence') return;
  const dx = Math.cos(h.ang) * H.len / 2;
  const dy = Math.sin(h.ang) * H.len / 2;
  h.ax = h.x - dx; h.ay = h.y - dy;
  h.bx = h.x + dx; h.by = h.y + dy;
}

// опасности вокруг игрока: детерминированно по ячейкам, состояние ячейки — в кэше
function hazardsAround() {
  const H = hazDef();
  HZ_LIST.length = 0;
  if (!H) return HZ_LIST;
  const C = H.cell, seed = 501 + SECTORS.findIndex(s => s.id === G.sector.id) * 37;
  const reach = (H.id === 'fence' ? (H.len + H.w) / 2 : H.r || 0) + P.r;
  const x0 = P.x - 1000, x1 = P.x + 1000, y0 = P.y - 800, y1 = P.y + 800;
  const authored = G.sectorRoute?.hazard;
  if (authored && authored.x >= x0 && authored.x <= x1 && authored.y >= y0 && authored.y <= y1) addHazardForFrame(authored, H);
  if (!H.ch) return HZ_LIST;
  if (HZ_CACHE.size > 400) HZ_CACHE.clear();
  for (let cy = Math.floor(y0 / C); cy <= Math.floor(y1 / C); cy++) for (let cx = Math.floor(x0 / C); cx <= Math.floor(x1 / C); cx++) {
    if (hash2(cx, cy, seed) > H.ch) continue;
    const key = cx * 65536 + cy;
    let h = HZ_CACHE.get(key);
    if (!h) {
      const x = (cx + 0.18 + hash2(cx, cy, seed + 1) * 0.64) * C, y = (cy + 0.18 + hash2(cx, cy, seed + 2) * 0.64) * C;
      const ang = hash2(cx, cy, seed + 4) * (H.id === 'current' ? TAU : Math.PI);
      h = { key, kind: H.id, x, y, off: hash2(cx, cy, seed + 3) * H.per, ang, u: 0, ph: 0, safe: x * x + y * y < 340 * 340 };
      // уже идущий удар не срабатывает «задним числом» у только что замеченной опасности
      h.cyc = ((G.time + h.off) % H.per) >= H.t1 ? Math.floor((G.time + h.off) / H.per) : -1;
      setHazardGeometry(h, H);
      HZ_CACHE.set(key, h);
    }
    if (h.safe || sectorRouteReserves(h.x, h.y, reach)) continue;
    addHazardForFrame(h, H);
  }
  return HZ_LIST;
}
function segD2(px, py, ax, ay, bx, by) {
  const dx = bx - ax, dy = by - ay, l2 = dx * dx + dy * dy || 1, t = clamp(((px - ax) * dx + (py - ay) * dy) / l2, 0, 1);
  const qx = ax + dx * t - px, qy = ay + dy * t - py;
  return qx * qx + qy * qy;
}
function hazardPlayerReach(H) {
  return H.id === 'fence' ? H.w / 2 + P.r * 0.5 : H.r + P.r * 0.3;
}
// The angle that starts the marked arc also defines the normal pointing into its live half.
function inductionSector(h, H, cycle) {
  const start = h.ang + (cycle % 2 ? Math.PI : 0);
  return { start, r: H.r, nx: -Math.sin(start), ny: Math.cos(start) };
}
function inInductionSector(h, sector, x, y) {
  const dx = x - h.x, dy = y - h.y;
  return dx * dx + dy * dy <= sector.r ** 2 && dx * sector.nx + dy * sector.ny > 1e-6;
}
function inSpillwayChannel(h, H, x, y, nx, ny) {
  const dx = x - h.x, dy = y - h.y;
  return Math.abs(dx * nx + dy * ny) <= H.halfLength && Math.abs(dy * nx - dx * ny) <= H.halfWidth;
}
function updateSpillwayCurrents(hazards, H, dt) {
  let playerMoved = P.dash.t > 0 || P.split || hasBranch('back', 'C');
  const moved = new Set();
  for (const h of hazards) {
    if (h.ph !== 2) continue;
    const nx = Math.cos(h.ang), ny = Math.sin(h.ang);
    const strength = smooth01(clamp((h.u - H.t1) / 0.18, 0, 1)) * smooth01(clamp((H.per - h.u) / 0.18, 0, 1));
    const drift = H.speed * strength * dt;
    if (!drift) continue;
    if (!playerMoved && inSpillwayChannel(h, H, P.x, P.y, nx, ny)) {
      const scale = clamp(stabilizerCurrentScale(), 0, 1);
      P.x += nx * drift * scale; P.y += ny * drift * scale;
      collideStructures(P, P.r * 0.7);
      playerMoved = true;
    }
    eachEnemyIn(h.x, h.y, H.r, e => {
      if (e.boss || e.parent || e.T.prop || e.T.airborne || e.T.ai === 'nest' || e.T.ai === 'node' || e.leapH > 12 || EM[e.tid]?.fly || moved.has(e)) return;
      if (!inSpillwayChannel(h, H, e.x, e.y, nx, ny)) return;
      moved.add(e);
      e.x += nx * drift; e.y += ny * drift;
      collideStructures(e, e.r * 0.85);
    });
  }
}
// урон среды — долей прочности: рядовых машин уничтожает, элите и боссам — ощутимо, но не насмерть
function envHit(e, frac, src) {
  if (!e.alive || e.inv || e.parent || e.T.prop || e.T.ai === 'node') return;
  const k = e.boss ? 0.05 : e.lt ? 0.1 : e.elite ? 0.2 : 1.05;
  hitEnemy(e, e.maxHp * frac * k / (G.dmgMul || 1), { src, nocrit: true });
}
function updateHazards(dt) {
  const H = hazDef();
  if (!H) return;
  const hazards = hazardsAround();
  if (H.id === 'shutters') {
    for (const h of hazards) {
      if (!h.closedZone) continue;
      const closing = h.cyc !== h.cycle;
      h.cyc = h.cycle;
      resolveDockShutter(h.closedZone, closing, 13 + G.time / 60 * 0.6);
      if (closing && onScreen(h.closedZone, 130)) AUDIO.sfx('thump');
    }
    return;
  }
  if (H.id === 'current') { updateSpillwayCurrents(hazards, H, dt); return; }
  const m = G.time / 60;
  for (const h of hazards) {
    const cyc = Math.floor((G.time + h.off) / H.per), first = h.ph === 2 && h.cyc !== cyc, near = onScreen(h, 140);
    if (first) h.cyc = cyc;
    if (h.kind === 'press') {
      if (h.ph === 1 && near && Math.random() < dt * 6) FX.dot(h.x + rand(-30, 30), h.y + rand(-30, 30), 0, rand(-20, -5), 0.4, 1.6, H.col, 0.6);
      if (!first) continue;
      eachEnemyIn(h.x, h.y, H.r, e => {
        if (e.T.airborne) return;
        const hp = e.hp;
        envHit(e, 1, 'hazard');
        if (e.bid === 'hammer' && e.ai.s === 'charge' && e.alive && e.hp < hp
          && bossHealthPhase(e) === (e.phase || 1)) brakeHammerCharge(e, true);
      });
      if (d2(h.x, h.y, P.x, P.y) < hazardPlayerReach(H) ** 2) hurtPlayer(14 + m * 0.8, null);
      if (near) {
        FX.ring(h.x, h.y, H.r * 0.5, H.r * 1.7, 0.35, H.col, 3); FX.debris(h.x, h.y, 8, '#8a7a5c', 190);
        FX.smoke(h.x, h.y, 5, '#3a3428', 14); FX.addShake(2.5); AUDIO.sfx('thump');
      }
    } else if (h.kind === 'fence') {
      if (first && near) AUDIO.sfx('laser');
      if (h.ph !== 2) continue;
      const w = H.w / 2;
      eachEnemyIn(h.x, h.y, H.len / 2 + 24, e => {
        if (segD2(e.x, e.y, h.ax, h.ay, h.bx, h.by) < (w + e.r * 0.8) ** 2 && icdOk(e, 'hz', 0.3)) { envHit(e, 1, 'hazard'); if (near) FX.sparks(e.x, e.y, 4, H.col, 200, undefined, 0, 0.25); }
      });
      if (segD2(P.x, P.y, h.ax, h.ay, h.bx, h.by) < hazardPlayerReach(H) ** 2) hurtPlayer(10 + m * 0.6, null);
    } else if (h.kind === 'vent') {
      // криовыброс: туман нарастает, затем облако азота вмораживает Рой и ранит, замедляет робота
      if (h.ph === 1 && near && Math.random() < dt * 22) FX.dot(h.x + rand(-H.r, H.r) * 0.5, h.y + rand(-H.r, H.r) * 0.35, rand(-10, 10), rand(-40, -15), 0.7, rand(2, 3.5), '#dff8ff', 0.5);
      if (first) {
        eachEnemyIn(h.x, h.y, H.r, e => { if (!e.boss) applyChill(e, 0.6, 100, 2.4, true); envHit(e, 0.25, 'hazard'); });
        if (d2(h.x, h.y, P.x, P.y) < hazardPlayerReach(H) ** 2) { hurtPlayer(8 + m * 0.5, null); if (!hasBranch('legs', 'C')) P.slowT = Math.max(P.slowT || 0, 2); }
        if (near) { FX.ering(h.x, h.y, 8, H.r * 1.5, 0.45, '#dff8ff', 1.6, true); FX.shards(h.x, h.y, 14, '#bff0ff', 260); FX.light(h.x, h.y, H.r * 2, '#9ff0ff', 0.35, 0.35); AUDIO.sfx('thermo'); FX.addShake(2); }
      }
      if (h.ph === 2 && near && Math.random() < dt * 30) FX.dot(h.x + rand(-22, 22), h.y + rand(-8, 8), rand(-30, 30), rand(-210, -110), 0.7, rand(2, 4), '#dff8ff', 0.3);
    } else if (h.kind === 'lock') {
      // шлюз: разгерметизация тянет всё к проёму; машины в проёме — за борт, робота в проёме ранит
      if (first && near) { AUDIO.sfx('dash'); FX.ering(h.x, h.y, H.r, H.hole, 0.4, '#ffd36b', 1.4, true); }
      if (h.ph !== 2) continue;
      const open = clamp((h.u - H.t1) / 0.25, 0, 1) * clamp((H.per - h.u) / 0.2, 0, 1);
      eachEnemyIn(h.x, h.y, H.r, e => {
        if (e.boss) return;
        const dx = h.x - e.x, dy = h.y - e.y, d = Math.hypot(dx, dy) || 1;
        if (d < H.hole) { if (icdOk(e, 'hz', 0.3)) { envHit(e, 1, 'hazard'); if (near && !e.alive) FX.sparks(h.x, h.y, 3, '#ffd36b', 140); } return; }
        const pull = (40 + 300 * (1 - d / H.r)) * open * dt; e.x += dx / d * Math.min(pull, d); e.y += dy / d * Math.min(pull, d);
      });
      { const dx = h.x - P.x, dy = h.y - P.y, d = Math.hypot(dx, dy) || 1;
        if (d < H.r && !(P.dash.t > 0)) { const pull = (25 + 150 * (1 - d / H.r)) * open * dt; P.x += dx / d * Math.min(pull, d); P.y += dy / d * Math.min(pull, d); }
        if (d < H.hole) hurtPlayer(12 + m * 0.7, null); }
      if (near && Math.random() < dt * 50 * open) { const a = rand(0, TAU), rr = H.r * rand(0.6, 1); FX.sparks(h.x + Math.cos(a) * rr, h.y + Math.sin(a) * rr, 1, '#fff2c0', rr * 3, a + Math.PI, 0.05, 0.3); }
    } else if (h.kind === 'inductor') {
      if (!first) continue;
      const sector = inductionSector(h, H, cyc);
      eachEnemyIn(h.x, h.y, H.r, e => {
        if (!e.T.airborne && inInductionSector(h, sector, e.x, e.y)) envHit(e, 0.65, 'hazard');
      });
      if (inInductionSector(h, sector, P.x, P.y)) hurtPlayer(12 + m * 0.6, null);
      if (near) AUDIO.sfx('thermo');
    } else {
      if (h.ph === 1 && near && Math.random() < dt * 24) FX.dot(h.x + rand(-18, 18), h.y + rand(-10, 10), rand(-8, 8), rand(-50, -20), 0.5, rand(1.5, 3), H.col, 0.6);
      if (first && near) { AUDIO.sfx('thermo'); FX.ring(h.x, h.y, 14, H.r * 1.5, 0.4, H.col, 3); FX.addShake(2); }
      if (h.ph !== 2) continue;
      eachEnemyIn(h.x, h.y, H.r, e => { if (icdOk(e, 'hz', 0.3)) envHit(e, 0.6, 'hazard'); });
      if (d2(h.x, h.y, P.x, P.y) < hazardPlayerReach(H) ** 2) hurtPlayer(9 + m * 0.6, null);
      if (near && Math.random() < dt * 34) FX.dot(h.x + rand(-16, 16), h.y + rand(-6, 6), rand(-40, 40), rand(-230, -120), 0.75, rand(2, 4.5), H.col, 0.3);
    }
  }
}

/* ---------- Ретрансляторы Роя: захват под огнём ради награды ---------- */
const RELAY = { r: 84, cap: 5.5, life: 42 };
const RELAY_REWARD_PATHS = {
  strike: 'M8 1v8M4 6l4 4 4-4M2 12h12M5 15h6',
  repair: 'M6 2h4v4h4v4h-4v4H6v-4H2V6h4z',
  od: 'M9 1L4 9h4l-1 6 5-8H8z',
  surge: 'M2 3h7v4h5v6H7V9H2zM5 6h1m4 4h1',
  cache: 'M8 2l5 3v6l-5 3-5-3V5zM8 6l2 1v2l-2 1-2-1V7z',
};
const RELAY_REW = {
  strike: { icon: 'strike', color: '#c7b1ff', short: 'Удар с орбиты', name: 'Орбитальный удар', d: 'Поражает Рой вокруг мачты.', w: () => 3 },
  repair: { icon: 'repair', color: '#71ffc3', short: 'Ремонт +40%', name: 'Ремонтный пакет', d: 'Восстанавливает до 40% прочности.', w: () => (P.hp < P.stats.maxHp * 0.5 ? 4 : P.hp < P.stats.maxHp * 0.9 ? 1.5 : 0.2) },
  od: { icon: 'od', color: '#ff80bd', short: 'Заряд +60%', name: 'Перегрузка реактора', d: 'Добавляет 60% заряда вне овердрайва.', w: () => (P.od.active ? 0.2 : 2) },
  surge: { icon: 'surge', color: '#6ae6ff', short: 'Урон +25%', name: 'Энергосеть', d: 'Повышает урон на 25% на 30 секунд.', w: () => 2.5 },
  cache: { icon: 'cache', color: '#ffd36b', short: 'Тайник лома', name: 'Тайник лома', d: 'Зачисляет лом в итог забега.', w: () => 1.5 },
};
function relayReward(R) { return Object.hasOwn(RELAY_REW, R?.rew) ? RELAY_REW[R.rew] : null; }
function rollRelayReward(random) { return weighted(Object.keys(RELAY_REW), key => RELAY_REW[key].w(), random); }
function relayPlacementClear(x, y) {
  const clearance = RELAY.r + 22;
  if (sectorRouteReserves(x, y, clearance)) return false;
  const H = hazDef();
  const hazardReach = (H?.id === 'fence' ? H.w / 2 : H?.r) || 0;
  const margin = Math.max(190, clearance + hazardReach);
  if (HZ_LIST.some(h => (h.kind === 'fence' ? segD2(x, y, h.ax, h.ay, h.bx, h.by) : d2(h.x, h.y, x, y)) < margin * margin)) return false;
  if (BLD_LIST.some(b => Math.abs(b.x - x) < b.ex + RELAY.r + 30 && Math.abs(b.y - y) < b.ey + RELAY.r + 30)) return false;
  return !G.enemies.some(e => e.alive && e.tid === 'nest' && d2(e.x, e.y, x, y) < (e.r + clearance) ** 2);
}
function spawnRelay() {
  for (let i = 0; i < 12; i++) {
    const a = gameRand(0, TAU), d = gameRand(400, 540), x = P.x + Math.cos(a) * d, y = P.y + Math.sin(a) * d;
    if (!relayPlacementClear(x, y)) continue;
    const rew = rollRelayReward(gameRandom);
    G.relay = { x, y, t: 0, prog: 0, st: 'idle', waveT: 1.2, doneT: 0, rew };
    UI.banner('РЕТРАНСЛЯТОР РОЯ', `${RELAY_REW[rew].short} · удерживайте круг ${String(RELAY.cap).replace('.', ',')} с`, 'gold');
    AUDIO.sfx('reveal');
    return true;
  }
  return false;
}
function relayWave(R) {
  const W = currentWave(), n = 3 + Math.min(4, Math.floor(G.time / 240));
  for (let i = 0; i < n; i++) { const a = gameRand(0, TAU), d = gameRand(250, 320); spawnEnemy(weightedKey(W.pool), R.x + Math.cos(a) * d, R.y + Math.sin(a) * d); }
}
function updateRelay(dt) {
  const R = G.relay;
  if (!R) {
    G.relayT -= dt;
    if (G.relayT <= 0) {
      if (G.bossesAlive || (!G.endless && G.time > RUN_LENGTH - 40)) G.relayT = 6;
      else G.relayT = spawnRelay() ? gameRand(75, 100) : 3;
    }
    return;
  }
  R.t += dt;
  if (R.st === 'done' || R.st === 'off') { R.doneT += dt; if (R.doneT > (R.st === 'done' ? 3 : 1.2)) G.relay = null; return; }
  const inside = d2(R.x, R.y, P.x, P.y) < RELAY.r * RELAY.r;
  if (inside) {
    R.prog = Math.min(1, R.prog + dt / RELAY.cap); R.st = 'cap';
    R.waveT -= dt;
    if (R.waveT <= 0) { R.waveT = 2; relayWave(R); }
  } else { R.prog = Math.max(0, R.prog - dt / 16); R.st = 'idle'; }
  if (R.prog >= 1) { relayCaptured(R); return; }
  if (R.t > RELAY.life && !inside) {
    R.st = 'off'; R.doneT = 0;
    FX.ring(R.x, R.y, 10, RELAY.r, 0.5, '#ff4d5e', 3); FX.sparks(R.x, R.y - 40, 10, '#ff4d5e', 160);
    FX.text(R.x, R.y - 70, 'РЕТРАНСЛЯТОР ОТКЛЮЧЁН', '#ff4d5e', 12);
  }
}
function relayCaptured(R) {
  if (R.st === 'done' || R.st === 'off') return;
  R.st = 'done'; R.doneT = 0; G.relayN = (G.relayN || 0) + 1;
  for (const g of G.gems) if (d2(g.x, g.y, R.x, R.y) < 650 * 650) g.mag = true;
  const id = relayReward(R) ? R.rew : rollRelayReward(gameRandom);
  R.rew = id;
  const reward = RELAY_REW[id];
  FX.ring(R.x, R.y, 10, RELAY.r + 22, 0.6, reward.color, 3); AUDIO.sfx('formUp');
  if (id === 'strike') {
    warnCircle(R.x, R.y, 330, 0.55, w => {
      FX.beam(w.x, w.y - 1100, w.x, w.y, 70, 0.7, '#9ff0ff'); FX.explosion(w.x, w.y, 140, '#46e3ff', true);
      FX.ring(w.x, w.y, 30, 330, 0.7, '#bff6ff', 7); FX.flash('#bff6ff', 0.32); FX.addShake(12); AUDIO.sfx('boom', { big: true });
      eachEnemyIn(w.x, w.y, 330, e => { envHit(e, e.boss ? 1.2 : e.elite || e.lt ? 1.3 : 1, 'relay'); });
    });
    G.warns[G.warns.length - 1].ally = true;
  } else if (id === 'repair') {
    heal(P.stats.maxHp * 0.4);
    FX.ring(P.x, P.y, 10, 70, 0.5, reward.color, 3); AUDIO.sfx('heal');
  } else if (id === 'od') {
    if (!P.od.active) P.od.meter = Math.min(100, P.od.meter + 60);
    AUDIO.sfx('od');
  } else if (id === 'surge') {
    G.surgeT = 30; AUDIO.sfx('tfBoom');
  } else {
    const v = Math.round((22 + G.time / 60 * 3) * P.stats.greed * G.sector.scrap);
    G.scrapRun += v; FX.text(R.x, R.y - 60, '+' + v + ' лома', '#ffb43d', 14); AUDIO.sfx('coin');
  }
  UI.banner('РЕТРАНСЛЯТОР ЗАХВАЧЕН', `${reward.name} · ${reward.d}`, 'gold');
}
function updateWorld(dt) {
  structuresAround();
  updateHazards(dt);
  updateSectorRoute();
  updateRelay(dt);
  updateNests(dt);
  if (G.surgeT > 0) G.surgeT = Math.max(0, G.surgeT - dt);
}

/* ---------- Отрисовка ---------- */
const WORLD_PAL = {};
function hazPal(col) { return WORLD_PAL[col] || (WORLD_PAL[col] = enemyPal({ enemy: col, enemyD: mixHex('#06070c', col, 0.18), eye: '#ffffff', enemyL: mixHex('#ffffff', col, 0.5) }, col, false)); }
const RELAY_IDLE = '#ffd36b', RELAY_CAPTURE = '#83eeff', RELAY_OFF = '#8a97a8';
const RELAY_FRAME = { enemy: '#a3becb', enemyD: '#273646', eye: '#f1fbff', enemyL: '#d9edf7' };
const RELAY_ANTENNA_HEIGHT = 48;
function relaySignal(R) {
  if (R.st === 'cap') return RELAY_CAPTURE;
  if (R.st === 'off') return RELAY_OFF;
  return relayReward(R)?.color || (R.st === 'done' ? RELAY_CAPTURE : RELAY_IDLE);
}
function relayPal(R) { return enemyPal(RELAY_FRAME, relaySignal(R), false); }
function relayFade(R) {
  const elapsed = R.doneT || 0;
  if (R.st === 'off') return clamp(1 - elapsed / 1.2, 0, 1);
  if (R.st === 'done') return clamp((3 - elapsed) / 0.65, 0, 1);
  return clamp((R.t ?? 0.4) / 0.4, 0, 1);
}
const viewSp = view => Math.max(0.35, Math.sin(VIEW_PITCH[view] || 0.42));
// растяжка глубины моделей на полу: основание совпадает с кругом на полу (с проекцией пола — с его эллипсом)
const floorFit = view => RENDER.k / viewSp(view);
const viewCp = view => Math.cos(VIEW_PITCH[view] || 0.42);

// пресс: четыре стойки, рама, гидроцилиндр и плита-молот; глубина растянута, чтобы основание совпадало с кругом удара
// пресс: задняя рама → плита-молот → гидрошток → передняя рама; слои рисуются по порядку,
// поэтому шток не «протыкает» плиту при подъёме, как было при общей сортировке граней
function pressMeshes(h, H, view) {
  const R = 36, top = 70, ky = floorFit(view);
  let hz;
  if (h.ph === 0) {
    const liftTime = h === G.sectorRoute?.hazard ? 0.52 : H.t0;
    hz = 4 + 46 * smooth01(Math.min(1, h.u / liftTime));
  }
  else if (h.ph === 1) hz = 50 + Math.sin(G.time * 70) * 1.2;
  else { const q = (h.u - H.t1) / 0.07; hz = q < 1 ? 50 - 46 * q : 4; }
  const mk = fn => { const m = new Mesh(); m.zc = 0; m.push(); m.sc(1, ky, 1); fn(m); m.pop(); return m; };
  const back = mk(m => {
    for (const sx of [-1, 1]) m.box(sx * R - 3.5, R - 3.5, 0, sx * R + 3.5, R + 3.5, top, 'd');
    m.box(-R - 4.5, R - 4, top, R + 4.5, R + 4, top + 7, 'm');
  });
  const ram = mk(m => {
    const b = m.box(-30, -30, hz, 30, 30, hz + 12, 'm');
    // полосы опасности по передней кромке плиты
    for (let k = 0; k < 4; k++) m.line(b[2], -26 + k * 14, -30, hz + 2, -20 + k * 14, -30, hz + 10, H.col, 1.1, 0.75);
  });
  const rod = mk(m => {
    const r = m.cyl(3.4, 3.4, hz + 15, top + 1, 8, 'l'); if (r.cap0) r.cap0.hid = true;
    m.cyl(6.5, 5.6, hz + 12, hz + 15.5, 8, 'd');   // фланец на плите: шток выходит из втулки
  });
  const front = mk(m => {
    for (const sx of [-1, 1]) m.box(sx * R - 3.5, -R - 3.5, 0, sx * R + 3.5, -R + 3.5, top, 'd');
    m.box(-R - 4.5, -R - 4, top, R + 4.5, -R + 4, top + 7, 'm');
    m.box(-6, -R + 4, top + 1, 6, R - 4, top + 6, 'l');
  });
  const g = front.glow(null, 0, 0, top + 11, h.ph === 1 ? 9 : 4, h.ph === 1 ? '#ff4d5e' : H.col, h.ph === 1 ? (Math.sin(G.time * 28) > 0 ? 1 : 0.25) : 0.55); g.auto = true;
  return [back, ram, rod, front];
}
// пилон лазерного забора: шестигранная колонна, излучатель смотрит на пару
function pylonMesh(h, H, s) {
  const m = new Mesh(); m.zc = 0;
  const hex = [], hex2 = [];
  for (let i = 0; i < 6; i++) { const a = i * TAU / 6; hex.push([Math.cos(a) * 9, Math.sin(a) * 9]); hex2.push([Math.cos(a) * 5, Math.sin(a) * 5]); }
  m.prism(hex, 0, 4, 'z', 'd');
  m.prism(hex2, 4, 44, 'z', 'm');
  m.push(); m.t(0, 0, 40); m.rz(-h.ang + (s > 0 ? Math.PI : 0)); m.box(-3.5, -4, -4.5, 7, 4, 4.5, 'l'); m.pop();
  const on = h.ph === 2, g = m.glow(null, 0, 0, 47, on ? 6 : 3, H.col, on ? 1 : h.ph === 1 ? (Math.sin(G.time * 30) > 0 ? 0.9 : 0.2) : 0.5); g.auto = true;
  return m;
}
// решётка криовыброса: шестигранный ворот и три патрубка с вентилями
function ventMesh(h, H, view) {
  const m = new Mesh(), R = H.r * 0.42; m.zc = 0;
  m.push(); m.sc(1, floorFit(view), 1); m.rz(h.ang);
  m.cyl(R + 3, R + 2, 0, 4, 6, 'd'); m.cyl(R + 3.4, R + 3.4, 2.2, 3.2, 6, 'a');
  for (let i = 0; i < 3; i++) { const a = i * TAU / 3 + 0.5, x = Math.cos(a) * (R + 6), y = Math.sin(a) * (R + 6); m.push(); m.t(x, y, 0); m.cyl(2.4, 2.4, 0, 9, 6, 'm'); m.cyl(3.2, 3.2, 9, 10.5, 6, 'l'); m.pop(); }
  m.pop();
  return m;
}
// маяк шлюза: стойка с мигающим огнём — горит, пока люк открыт или вот-вот откроется
function beaconMesh(h, H) {
  const m = new Mesh(); m.zc = 0;
  m.cyl(3, 3.4, 0, 3, 6, 'd'); m.cyl(1.6, 1.4, 3, 22, 6, 'm');
  const on = h.ph === 1 ? Math.sin(G.time * 20) > 0 : h.ph === 2;
  m.cyl(2.4, 2.4, 22, 26, 6, on ? 'a' : 'l');
  const g = m.glow(null, 0, 0, 24, on ? 7 : 3, on ? '#ff4d5e' : H.col, on ? 1 : 0.5); g.auto = true;
  return m;
}
// гейзер: кольцо камней по кромке жерла
function geyserMesh(h, H, view) {
  const m = new Mesh(); m.zc = 0;
  m.push(); m.sc(1, floorFit(view), 1);
  for (let i = 0; i < 8; i++) {
    const a = i * TAU / 8 + h.ang, rr = H.r * (0.86 + hash2(h.key, i, 7) * 0.16), hh = 6 + hash2(h.key, i, 9) * 12, w = 7 + hash2(h.key, i, 11) * 5;
    m.push(); m.t(Math.cos(a) * rr, Math.sin(a) * rr, 0); m.rz(a);
    m.prism([[-w * 0.5, -w * 0.4], [w * 0.5, -w * 0.5], [w * 0.4, w * 0.5], [-w * 0.45, w * 0.4]], 0, hh, 'z', i % 2 ? 'd' : 'm');
    m.pop();
  }
  m.pop();
  return m;
}
let relayModel;
function relayMesh() {
  if (relayModel) return relayModel;
  const m = new Mesh(); m.zc = 0; m.rv = 1;
  // Опорная плита, шкаф с индикатором и вилка антенны образуют три крупные детали.
  m.prism([[-13, -12], [13, -12], [18, -7], [18, 7], [13, 12], [-13, 12], [-18, 7], [-18, -7]], 0, 5, 'z', 'd');
  m.box(-10, -7, 5, 10, 7, 8, 'r');
  m.prism([[-12, -8], [12, -8], [15, -5], [15, 5], [12, 8], [-12, 8], [-15, 5], [-15, -5]], 8, 24, 'z', 'm');
  m.box(-8, -8.7, 15, 8, -8, 19, 'a');
  m.box(-8, -5.5, 24, 8, 5.5, 28, 'l');
  m.box(-4, -3.4, 28, 4, 3.4, 37, 'm');
  m.prism([[-9, 36], [9, 36], [12, 40], [12, RELAY_ANTENNA_HEIGHT], [7, RELAY_ANTENNA_HEIGHT],
    [6, 41], [-6, 41], [-7, RELAY_ANTENNA_HEIGHT], [-12, RELAY_ANTENNA_HEIGHT], [-12, 40]], -4, 4, 'y', 'l');
  m.box(-5, -2.7, 40, 5, 2.7, 44, 'a');
  relayModel = m;
  return m;
}
const relayPictograms = {};
function drawRelayRewardPlate(c, R, view) {
  if (R.st !== 'idle') return;
  const reward = relayReward(R);
  if (!reward) return;
  const dpr = VIEW.dpr, ppu = RENDER.z / dpr, pitch = VIEW_PITCH[view] || VIEW_PITCH.front;
  const pos = worldToScreen(R.x, R.y), y = pos.y - (23 * Math.cos(pitch) + 2 * Math.sin(pitch)) * ppu;
  const scale = clamp(0.9 * ppu, 0.84, 1.08);
  relayPictograms[reward.icon] ??= new Path2D(RELAY_REWARD_PATHS[reward.icon]);
  c.save();
  c.setTransform(scale * dpr, 0, 0, scale * dpr, (pos.x - 8 * scale) * dpr, (y - 8 * scale) * dpr);
  c.globalAlpha *= relayFade(R);
  c.fillStyle = '#0b1520'; c.fillRect(0, 0, 16, 16);
  c.strokeStyle = rgba(reward.color, 0.55); c.lineWidth = 0.9; c.strokeRect(0.5, 0.5, 15, 15);
  c.strokeStyle = reward.color; c.lineWidth = 1.65; c.lineJoin = c.lineCap = 'round'; c.stroke(relayPictograms[reward.icon]);
  c.restore();
}
function drawMeshAt(c, m, pal, x, y, z, e0, f0, view, alpha) {
  c.setTransform(z, 0, 0, z, x * z + e0, y * z * RENDER.k + f0);
  if (alpha !== undefined && alpha < 1) { const ga = c.globalAlpha; c.globalAlpha = ga * alpha; renderMesh(c, m, pal, view, {}); c.globalAlpha = ga; }
  else renderMesh(c, m, pal, view, {});
}
function inductionPost(h) {
  if (h.coilMesh) return h.coilMesh;
  const m = new Mesh(); m.zc = 0;
  m.cyl(8.6, 7, 0, 4, 8, 'd');
  m.cyl(5.4, 5.4, 3.5, 16, 8, 'm');
  for (const z of [6, 11]) m.cyl(6.5, 6.5, z, z + 2, 8, 'l');
  m.cyl(6.2, 4.1, 15, 19, 8, 'a');
  h.coilMesh = m;
  return m;
}

function drawInductor(c, h, H, t) {
  const { x, y } = h, r = H.r;
  c.save();
  c.fillStyle = 'rgba(12,14,16,0.62)';
  c.strokeStyle = rgba(H.col, 0.45);
  c.lineWidth = 1.5;
  c.beginPath(); c.arc(x, y, r, 0, TAU); c.fill(); c.stroke();

  const tx = Math.cos(h.ang) * r, ty = Math.sin(h.ang) * r;
  c.strokeStyle = rgba(H.col, 0.53);
  c.lineWidth = 2;
  c.beginPath(); c.moveTo(x + tx, y + ty); c.lineTo(x - tx, y - ty); c.stroke();
  if (h.ph) {
    const sector = inductionSector(h, H, Math.floor((t + h.off) / H.per));
    const warning = h.ph === 1;
    const q = warning ? clamp((h.u - H.t0) / (H.t1 - H.t0), 0, 1) : 1;
    const fade = warning ? 1 : clamp(1 - (h.u - H.t1) / (H.per - H.t1), 0, 1);
    c.beginPath(); c.arc(x, y, sector.r, sector.start, sector.start + Math.PI); c.closePath();
    c.fillStyle = rgba(H.col, warning ? 0.09 + 0.11 * q : 0.14 + 0.44 * fade);
    c.strokeStyle = rgba(H.col, warning ? 0.82 : 0.55 + 0.42 * fade);
    c.lineWidth = 2; c.fill(); c.stroke();
    if (warning) {
      c.clip();
      c.strokeStyle = rgba(H.col, 0.26 + 0.2 * q); c.lineWidth = 2.2; c.beginPath();
      for (let k = -r * 2; k <= r * 2; k += 16) {
        c.moveTo(x + k - r, y - r); c.lineTo(x + k + r, y + r);
      }
      c.stroke();
    }
  }
  c.restore();
}
// объекты мира — в общую сортировку по глубине вместе с машинами Роя
function worldDrawables(vis) {
  const H = hazDef(), view = enemyView();
  if (H) for (const h of HZ_LIST) {
    if (h.kind === 'fence') {
      for (const s of [-1, 1]) {
        const x = s < 0 ? h.ax : h.bx, y = s < 0 ? h.ay : h.by;
        if (Math.abs(x - G.cam.x) < VIEW.hw + 60 && Math.abs(y - G.cam.y) < VIEW.hh + 90) vis.push({ dz: (c, z, e0, f0) => drawMeshAt(c, pylonMesh(h, H, s), hazPal(H.col), x, y, z, e0, f0, view), y });
      }
    } else if (h.kind === 'shutters') {
      for (const zone of h.zones) {
        if (onScreen(zone, zone.hw + 40)) vis.push({
          dz: (c, z, e0, f0) => drawMeshAt(c, dockShutterMesh(zone, view), hazPal(DOCK_SHUTTER_COLORS[zone.state]), zone.x, zone.y, z, e0, f0, view),
          y: zone.y,
        });
      }
    } else if (h.kind === 'lock') {
      const S = H.hole * 1.25 + 9;
      for (const [sx, sy] of [[-1, -1], [1, 1]]) { const x = h.x + sx * S, y = h.y + sy * S; if (onScreen({ x, y }, 60)) vis.push({ dz: (c, z, e0, f0) => drawMeshAt(c, beaconMesh(h, H), hazPal('#8a96ff'), x, y, z, e0, f0, view), y }); }
    } else if (h.kind === 'inductor') {
      for (const side of [-1, 1]) {
        const offset = (H.r + 7) * side, x = h.x + Math.cos(h.ang) * offset, y = h.y + Math.sin(h.ang) * offset;
        if (onScreen({ x, y }, 45)) vis.push({
          dz: (c, z, e0, f0) => drawMeshAt(c, inductionPost(h), hazPal(H.col), x, y, z, e0, f0, view), y,
        });
      }
    } else if (h.kind !== 'current' && onScreen(h, 110)) {
      vis.push({ dz: (c, z, e0, f0) => {
        if (h.kind === 'press') { for (const m of pressMeshes(h, H, view)) drawMeshAt(c, m, hazPal('#c9a46a'), h.x, h.y, z, e0, f0, view); }
        else if (h.kind === 'vent') drawMeshAt(c, ventMesh(h, H, view), hazPal('#7fd0ff'), h.x, h.y, z, e0, f0, view);
        else drawMeshAt(c, geyserMesh(h, H, view), hazPal('#8fb83a'), h.x, h.y, z, e0, f0, view);
      }, y: h.y + (h.kind === 'press' ? 30 : 0) });
    }
  }
  for (const b of BLD_LIST) if (onScreen(b, b.ex + 60)) vis.push({ dz: (c, z, e0, f0) => drawStructure(c, b, z, e0, f0, view), y: b.y + b.ey - 2 });
  sectorRouteDrawables(vis, view);
  const R = G.relay;
  if (R && onScreen(R, RELAY.r + 18)) {
    vis.push({ dz: (c, z, e0, f0) => {
      drawMeshAt(c, relayMesh(), relayPal(R), R.x, R.y, z, e0, f0, view, relayFade(R));
      drawRelayRewardPlate(c, R, view);
    }, y: R.y });
  }
}
const DOCK_SHUTTER_COLORS = { open: '#8cebf0', warning: '#ffc777', closed: '#ff707b' };

function dockShutterMesh(zone, view) {
  const m = new Mesh(), w = zone.hw;
  m.zc = 0;
  m.push(); m.sc(1, floorFit(view), 1);
  const bottom = zone.state === 'closed' ? 0 : 48 - 9 * smooth01(zone.progress);
  m.box(-w - 3, -6, 54, w + 3, 6, 61, 'l');
  const plate = m.box(-w, -4.5, bottom, w, 4.5, 54, 'm');
  m.box(-w, -6, bottom, w, 6, bottom + 4, 'l');
  const color = DOCK_SHUTTER_COLORS[zone.state];
  m.line(plate[2], -w + 5, -4.6, bottom + 3.8, w - 5, -4.6, bottom + 3.8, color, 1.7, 0.9);
  m.line(plate[3], -w + 5, 4.6, bottom + 3.8, w - 5, 4.6, bottom + 3.8, color, 1.7, 0.9);
  if (zone.state === 'closed') {
    m.box(-w, -5.3, 23, w, 5.3, 27, 'd');
  }
  m.pop();
  return m;
}

// Trace the same rounded expansion as the actor versus rectangle contact test.
function traceDockShutter(c, zone, radius) {
  const left = zone.x - zone.hw - radius, right = zone.x + zone.hw + radius;
  const top = zone.y - zone.hd - radius, bottom = zone.y + zone.hd + radius;
  c.beginPath(); c.moveTo(left + radius, top);
  c.arcTo(right, top, right, bottom, radius);
  c.arcTo(right, bottom, left, bottom, radius);
  c.arcTo(left, bottom, left, top, radius);
  c.arcTo(left, top, right, top, radius);
  c.closePath();
}

function drawDockShutters(c, zones, { radius = 0, foreground = false } = {}) {
  const pixel = VIEW.dpr / RENDER.z;
  for (const zone of zones) {
    if (!onScreen(zone, Math.max(zone.hw, zone.hd) + radius + 16)) continue;
    const color = DOCK_SHUTTER_COLORS[zone.state];
    const open = zone.state === 'open', warning = zone.state === 'warning';
    c.save();
    traceDockShutter(c, zone, radius);
    if (!foreground) {
      c.fillStyle = rgba(color, open ? 0.07 : warning ? 0.14 : 0.25);
      c.fill();
      if (!open) {
        c.clip(); c.beginPath();
        const w = zone.hw + radius, d = zone.hd + radius;
        for (let x = -w - d * 1.4; x < w + d * 1.4; x += 16) {
          c.moveTo(zone.x + x - d * 0.65, zone.y + d);
          c.lineTo(zone.x + x + d * 0.65, zone.y - d);
        }
        c.strokeStyle = rgba(color, warning ? 0.32 : 0.62); c.lineWidth = 3.4 * pixel;
        c.stroke();
      }
    } else if (open) {
      c.beginPath(); c.moveTo(zone.x - 9 * pixel, zone.y + 7 * pixel);
      c.lineTo(zone.x, zone.y - 7 * pixel); c.lineTo(zone.x + 9 * pixel, zone.y + 7 * pixel);
      c.strokeStyle = '#091720'; c.lineWidth = 5 * pixel; c.stroke();
      c.strokeStyle = color; c.lineWidth = 2.4 * pixel; c.stroke();
    } else {
      if (warning) c.setLineDash([9 * pixel, 6 * pixel]);
      c.strokeStyle = '#190e16'; c.lineWidth = 4.5 * pixel; c.stroke();
      c.strokeStyle = color; c.lineWidth = 2.2 * pixel; c.stroke();
    }
    c.restore();
  }
}

function drawSpillwayChannel(c, h, H) {
  const l = H.halfLength, w = H.halfWidth, warning = h.ph === 1, running = h.ph === 2;
  const col = warning ? '#ffc777' : H.col;
  c.save(); c.translate(h.x, h.y); c.rotate(h.ang);
  c.beginPath(); c.rect(-l, -w, 2 * l, 2 * w); c.clip();
  c.fillStyle = rgba('#124358', running ? 0.47 : 0.31); c.fillRect(-l, -w, 2 * l, 2 * w);
  c.strokeStyle = rgba(col, h.ph ? 0.83 : 0.48); c.lineWidth = 4;
  if (warning) c.setLineDash([9, 6]);
  c.strokeRect(-l, -w, 2 * l, 2 * w); c.setLineDash([]);
  c.strokeStyle = rgba(col, running ? 0.81 : warning ? 0.67 : 0.32);
  c.lineWidth = running ? 2.8 : 2.2; c.lineCap = 'round'; c.lineJoin = 'round'; c.beginPath();
  const gap = 47, offset = running ? ((h.u - H.t1) * H.speed) % gap : 0;
  for (let x = -l - gap + 22 + offset; x < l + 12; x += gap) {
    for (const y of [-w * 0.58, w * 0.58]) {
      c.moveTo(x - 14, y - 8); c.lineTo(x, y); c.lineTo(x - 14, y + 8);
    }
  }
  c.stroke(); c.restore();
}

function drawOperationHoldZone(c) {
  if (G.operation.hold >= DISTRIBUTOR_HOLD) return;
  const zone = operationHoldZone();
  if (!zone || !onScreen(zone, zone.r + 18)) return;
  const flowing = isOperationHoldFlowing();
  const holding = flowing && d2(P.x, P.y, zone.x, zone.y) <= zone.r ** 2;
  const color = holding ? '#a6ffbf' : ROUTE_SAFE;
  const pixel = VIEW.dpr / RENDER.z;
  c.save();
  c.beginPath(); c.arc(zone.x, zone.y, zone.r, 0, TAU);
  c.fillStyle = rgba(color, holding ? 0.19 : 0.08); c.fill();
  if (!flowing) c.setLineDash([5 * pixel, 4 * pixel]);
  c.strokeStyle = '#071317'; c.lineWidth = 4 * pixel; c.stroke();
  c.strokeStyle = color; c.lineWidth = 1.8 * pixel; c.stroke();
  c.setLineDash([]);
  const half = 4 * pixel;
  c.translate(zone.x, zone.y); c.rotate(Math.PI / 4);
  c.fillStyle = '#071317'; c.fillRect(-half, -half, 2 * half, 2 * half);
  c.strokeRect(-half, -half, 2 * half, 2 * half);
  c.restore();
}

function drawRelayGround(c, R) {
  const radius = RELAY.r, pixel = VIEW.dpr / RENDER.z, origin = -Math.PI / 2;
  const complete = R.st === 'done', active = R.st === 'cap', off = R.st === 'off';
  const progress = off ? 0 : complete ? 1 : clamp(R.prog || 0, 0, 1);
  const color = off ? RELAY_OFF : active || complete ? RELAY_CAPTURE : RELAY_IDLE;
  c.save();
  c.globalAlpha *= relayFade(R);
  c.beginPath(); c.arc(R.x, R.y, radius, 0, TAU);
  c.fillStyle = rgba(color, active ? 0.1 : 0.05); c.fill();
  c.lineWidth = 5 * pixel; c.strokeStyle = '#0a1219'; c.stroke();
  c.lineWidth = 2.2 * pixel; c.strokeStyle = rgba(color, active ? 0.44 : 0.72); c.stroke();
  c.beginPath();
  for (let i = 0; i < 4; i++) {
    const a = origin + i * TAU / 4, u = Math.cos(a), v = Math.sin(a);
    c.moveTo(R.x + u * (radius - 7 * pixel), R.y + v * (radius - 7 * pixel));
    c.lineTo(R.x + u * (radius + 4 * pixel), R.y + v * (radius + 4 * pixel));
  }
  c.stroke();
  if (progress > 0) {
    const end = origin + TAU * progress;
    c.beginPath(); c.arc(R.x, R.y, radius, origin, end);
    c.lineWidth = 5.2 * pixel; c.lineCap = 'round'; c.strokeStyle = active || complete ? RELAY_CAPTURE : '#8dbace'; c.stroke();
    if (active && progress < 1) {
      c.beginPath(); c.arc(R.x + radius * Math.cos(end), R.y + radius * Math.sin(end), 3.3 * pixel, 0, TAU);
      c.fillStyle = '#ecfcff'; c.fill();
    }
  }
  c.restore();
}

// пол: подложки опасностей, круги предупреждения, круг захвата
function drawWorldGround(c) {
  drawSectorRouteGround(c);
  drawStructureGround(c);
  const H = hazDef(), t = G.time;
  if (H) for (const h of HZ_LIST) {
    const extent = h.kind === 'fence' ? H.len / 2 + 40 : h.kind === 'current' ? H.r : 90;
    if (!onScreen(h, extent)) continue;
    if (h.kind === 'shutters') {
      drawDockShutters(c, h.zones, { radius: P.r * 0.7 });
    } else if (h.kind === 'press') {
      const S = H.r + 6;
      const R = hazardPlayerReach(H);
      c.save(); c.beginPath(); c.rect(h.x - S, h.y - S, S * 2, S * 2); c.clip();
      c.strokeStyle = rgba(H.col, 0.13); c.lineWidth = 7; c.beginPath();
      for (let k = -S * 2; k <= S * 2; k += 18) { c.moveTo(h.x - S + k, h.y - S); c.lineTo(h.x - S + k + S * 2, h.y + S); }
      c.stroke(); c.restore();
      c.strokeStyle = rgba(H.col, 0.45); c.lineWidth = 1.5; c.strokeRect(h.x - S, h.y - S, S * 2, S * 2);
      if (h.ph === 1) {
        drawWarningCircle(c, { x: h.x, y: h.y, r: R, t: h.u - H.t0, dur: H.t1 - H.t0 }, false, reduceGameMotion());
      } else if (h.ph === 2 && h.u - H.t1 < PRESS_IMPACT_CUE) {
        c.fillStyle = rgba(H.col, 0.4 * (1 - (h.u - H.t1) / PRESS_IMPACT_CUE)); c.beginPath(); c.arc(h.x, h.y, R, 0, TAU); c.fill();
      } else { c.strokeStyle = rgba(H.col, 0.3); c.lineWidth = 1; c.setLineDash([5, 6]); c.beginPath(); c.arc(h.x, h.y, R, 0, TAU); c.stroke(); c.setLineDash([]); }
    } else if (h.kind === 'fence') {
      c.save();
      c.lineCap = 'round';
      c.beginPath(); c.moveTo(h.ax, h.ay); c.lineTo(h.bx, h.by);
      if (h.ph === 0) { c.strokeStyle = rgba(H.col, 0.22); c.lineWidth = 2; c.setLineDash([6, 8]); c.stroke(); c.setLineDash([]); }
      else { c.strokeStyle = rgba(H.col, h.ph === 1 ? 0.16 : 0.36); c.lineWidth = 2 * hazardPlayerReach(H); c.stroke(); }
      c.fillStyle = rgba(H.col, 0.25);
      for (const [x, y] of [[h.ax, h.ay], [h.bx, h.by]]) { c.beginPath(); c.arc(x, y, 12, 0, TAU); c.fill(); }
      c.restore();
    } else if (h.kind === 'vent') {
      // решётка сброса: шестигранник с прутьями, круг зоны; предупреждение — белые кольца сходятся, выброс — заливка
      const R = hazardPlayerReach(H), hr = H.r * 0.42;
      c.save();
      c.beginPath(); for (let i = 0; i <= 6; i++) { const a = h.ang + i * TAU / 6, px = h.x + Math.cos(a) * hr, py = h.y + Math.sin(a) * hr; i ? c.lineTo(px, py) : c.moveTo(px, py); }
      c.fillStyle = 'rgba(2,8,14,0.75)'; c.fill(); c.strokeStyle = rgba(H.col, 0.6); c.lineWidth = 1.4; c.stroke();
      c.clip(); c.strokeStyle = rgba(H.col, 0.35); c.lineWidth = 1.2; c.beginPath();
      for (let k = -hr; k <= hr; k += 6) { c.moveTo(h.x + k, h.y - hr); c.lineTo(h.x + k, h.y + hr); }
      c.stroke(); c.restore();
      if (h.ph === 0) { c.strokeStyle = rgba(H.col, 0.28); c.lineWidth = 1; c.setLineDash([4, 6]); c.beginPath(); c.arc(h.x, h.y, R, 0, TAU); c.stroke(); c.setLineDash([]); }
      else if (h.ph === 1) {
        const q = (h.u - H.t0) / (H.t1 - H.t0);
        c.strokeStyle = rgba('#ffffff', Math.sin(t * 22) > 0 ? 0.85 : 0.35); c.lineWidth = 1.6; c.beginPath(); c.arc(h.x, h.y, R, 0, TAU); c.stroke();
        c.strokeStyle = rgba(H.col, 0.7); c.lineWidth = 1.2; c.beginPath(); c.arc(h.x, h.y, R * (1 - q * 0.6), 0, TAU); c.stroke();
        c.fillStyle = rgba('#dff8ff', 0.06 + 0.1 * q); c.beginPath(); c.arc(h.x, h.y, R, 0, TAU); c.fill();
      } else { const q = 1 - (h.u - H.t1) / (H.per - H.t1); c.fillStyle = rgba('#dff8ff', 0.28 * q); c.beginPath(); c.arc(h.x, h.y, R, 0, TAU); c.fill(); c.strokeStyle = rgba('#ffffff', 0.7 * q); c.lineWidth = 1.2; c.stroke(); }
    } else if (h.kind === 'lock') {
      // люк шлюза: рама с полосами опасности, створки разъезжаются, в проёме — космос; круг тяги
      const S = H.hole * 1.25, open = h.ph === 2 ? clamp((h.u - H.t1) / 0.25, 0, 1) * clamp((H.per - h.u) / 0.2, 0, 1) : 0;
      c.save(); c.beginPath(); c.rect(h.x - S - 9, h.y - S - 9, (S + 9) * 2, (S + 9) * 2); c.rect(h.x - S, h.y - S, S * 2, S * 2); c.clip('evenodd');
      c.fillStyle = 'rgba(6,6,10,0.85)'; c.fillRect(h.x - S - 9, h.y - S - 9, (S + 9) * 2, (S + 9) * 2);
      const blink = h.ph === 1 && Math.sin(t * 20) > 0;
      c.strokeStyle = rgba(blink ? '#ff4d5e' : H.col, blink ? 0.9 : 0.5); c.lineWidth = 4; c.beginPath();
      for (let k = -S * 3; k <= S * 3; k += 10) { c.moveTo(h.x - S - 9 + k, h.y - S - 9); c.lineTo(h.x - S - 9 + k + (S + 9) * 2, h.y + S + 9); }
      c.stroke(); c.restore();
      c.fillStyle = '#000000'; c.fillRect(h.x - S, h.y - S, S * 2, S * 2);
      if (open > 0) { c.fillStyle = '#ffffff'; for (let i = 0; i < 14; i++) { const sx = h.x - S + hash2(h.key, i, 1) * S * 2, sy = h.y - S + hash2(h.key, i, 2) * S * 2; c.globalAlpha = open * (0.3 + hash2(h.key, i, 3) * 0.7); c.fillRect(sx, sy, 1, 1); } c.globalAlpha = 1; }
      const w = S * (1 - open);
      c.fillStyle = '#121624'; c.strokeStyle = rgba(H.col, 0.7); c.lineWidth = 1;
      c.fillRect(h.x - S, h.y - S, w, S * 2); c.strokeRect(h.x - S, h.y - S, w, S * 2);
      c.fillRect(h.x + S - w, h.y - S, w, S * 2); c.strokeRect(h.x + S - w, h.y - S, w, S * 2);
      c.strokeStyle = rgba(H.col, 0.6); c.lineWidth = 1.4; c.strokeRect(h.x - S, h.y - S, S * 2, S * 2);
      if (h.ph >= 1) { c.strokeStyle = rgba(H.col, h.ph === 2 ? 0.4 : 0.22); c.lineWidth = 1; c.setLineDash([6, 8]); c.lineDashOffset = t * (h.ph === 2 ? 40 : 10); c.beginPath(); c.arc(h.x, h.y, H.r, 0, TAU); c.stroke(); c.setLineDash([]); }
      if (h === G.sectorRoute?.hazard && h.ph >= 1) {
        c.beginPath(); c.arc(h.x, h.y, H.hole, 0, TAU);
        c.fillStyle = rgba('#ff4d5e', h.ph === 2 ? 0.19 : 0.08); c.fill();
        c.strokeStyle = rgba(h.ph === 2 ? '#ff6675' : H.col, 0.9); c.lineWidth = 1.7; c.stroke();
      }
    } else if (h.kind === 'inductor') {
      drawInductor(c, h, H, t);
    } else if (h.kind === 'current') {
      drawSpillwayChannel(c, h, H);
    } else {
      const R = hazardPlayerReach(H);
      const g = c.createRadialGradient(h.x, h.y, 2, h.x, h.y, R);
      g.addColorStop(0, rgba(H.col, h.ph === 2 ? 0.55 : h.ph === 1 ? 0.32 : 0.16)); g.addColorStop(0.45, rgba('#0b1a04', 0.75)); g.addColorStop(1, rgba('#050a02', 0.2));
      c.fillStyle = g; c.beginPath(); c.arc(h.x, h.y, R, 0, TAU); c.fill();
      c.strokeStyle = rgba(H.col, 0.35); c.lineWidth = 1.2; c.stroke();
      if (h.ph === 1) {
        const q = (h.u - H.t0) / (H.t1 - H.t0);
        c.strokeStyle = rgba('#ff4d5e', Math.sin(t * 22) > 0 ? 0.9 : 0.4); c.lineWidth = 2; c.beginPath(); c.arc(h.x, h.y, R, 0, TAU); c.stroke();
        c.strokeStyle = rgba(H.col, 0.6); c.lineWidth = 2; c.beginPath(); c.arc(h.x, h.y, R * q, 0, TAU); c.stroke();
      } else if (h.ph === 2) { c.fillStyle = rgba(H.col, 0.2 + Math.sin(t * 30) * 0.05); c.beginPath(); c.arc(h.x, h.y, R, 0, TAU); c.fill(); }
    }
  }
  if (G.operation) drawOperationHoldZone(c);
  const R = G.relay;
  if (R && onScreen(R, RELAY.r + 20)) drawRelayGround(c, R);
}
// Сигнал остаётся над антенной в обеих проекциях.
function drawRelaySignal(c, R, view) {
  if ((R.st !== 'cap' && R.st !== 'done') || !onScreen(R, 74)) return;
  const pos = worldToScreen(R.x, R.y), dpr = VIEW.dpr;
  const y = pos.y - RELAY_ANTENNA_HEIGHT * viewCp(view) * RENDER.z / dpr + 1;
  c.save();
  c.setTransform(dpr, 0, 0, dpr, pos.x * dpr, y * dpr);
  c.globalCompositeOperation = 'source-over';
  c.globalAlpha *= relayFade(R);
  c.beginPath();
  if (R.st === 'done') {
    c.moveTo(-4.5, -2); c.lineTo(-1.5, 1); c.lineTo(4.5, -5);
  } else {
    const lift = reduceGameMotion() ? 0 : 1 + Math.sin(G.time * 4);
    c.moveTo(-4.5, -lift); c.lineTo(0, -3 - lift); c.lineTo(4.5, -lift);
  }
  c.lineJoin = 'round';
  c.strokeStyle = '#101b26'; c.lineWidth = 4.5; c.stroke();
  c.strokeStyle = relaySignal(R); c.lineWidth = 2; c.stroke();
  c.restore();
}

// свечение поверх машин: лучи заборов, столбы кислоты и сигнал антенны
function drawWorldGlow(c) {
  const H = hazDef(), t = G.time, view = enemyView(), cp = viewCp(view) / RENDER.k;
  const quiet = reduceGameMotion();
  c.save(); c.globalCompositeOperation = 'lighter'; c.lineCap = 'round';
  if (H) for (const h of HZ_LIST) {
    if (h.kind === 'shutters') {
      c.globalCompositeOperation = 'source-over';
      drawDockShutters(c, h.zones, { radius: P.r * 0.7, foreground: true });
      c.globalCompositeOperation = 'lighter';
    } else if (h.kind === 'fence' && h.ph >= 1) {
      if (!onScreen(h, H.len / 2 + 40)) continue;
      const hz = 40 * cp;
      if (h.ph === 1) {
        c.strokeStyle = rgba(H.col, 0.32); c.lineWidth = 1; c.beginPath();
        c.moveTo(h.ax, h.ay - hz); c.lineTo(h.bx, h.by - hz); c.stroke();
        continue;
      }
      const fl = quiet ? 0.85 : 0.85 + Math.sin(t * 60 + h.key) * 0.15;
      c.fillStyle = rgba(H.col, 0.1 * fl); c.beginPath(); c.moveTo(h.ax, h.ay); c.lineTo(h.bx, h.by); c.lineTo(h.bx, h.by - hz); c.lineTo(h.ax, h.ay - hz); c.closePath(); c.fill();
      c.strokeStyle = rgba(H.col, 0.75 * fl); c.lineWidth = 6; c.beginPath(); c.moveTo(h.ax, h.ay - hz); c.lineTo(h.bx, h.by - hz); c.stroke();
      c.strokeStyle = 'rgba(255,255,255,0.85)'; c.lineWidth = 1.8; c.stroke();
      c.strokeStyle = rgba(H.col, 0.55 * fl); c.lineWidth = 3; c.beginPath(); c.moveTo(h.ax, h.ay); c.lineTo(h.bx, h.by); c.stroke();
    } else if (h.kind === 'vent' && h.ph === 2) {
      if (!onScreen(h, 160)) continue;
      const k = Math.min(1, (h.u - H.t1) / 0.12) * Math.min(1, (H.per - h.u) / 0.4), top = 150 * cp + 30;
      const g = c.createLinearGradient(0, h.y, 0, h.y - top);
      g.addColorStop(0, rgba('#dff8ff', 0.5 * k)); g.addColorStop(0.6, rgba('#9ff0ff', 0.18 * k)); g.addColorStop(1, rgba('#9ff0ff', 0));
      c.fillStyle = g; c.beginPath(); c.moveTo(h.x - 26, h.y); c.lineTo(h.x - 44 + Math.sin(t * 7) * 5, h.y - top); c.lineTo(h.x + 44 + Math.sin(t * 6) * 5, h.y - top); c.lineTo(h.x + 26, h.y); c.closePath(); c.fill();
      c.strokeStyle = rgba('#ffffff', 0.5 * k); c.lineWidth = 1; c.beginPath();
      for (let i = 0; i < 5; i++) { const x = h.x - 20 + i * 10 + Math.sin(t * 9 + i) * 3; c.moveTo(x, h.y - 4); c.lineTo(x * 1 + Math.sin(i) * 8, h.y - top * (0.5 + 0.1 * i)); }
      c.stroke();
    } else if (h.kind === 'geyser' && h.ph === 2) {
      if (!onScreen(h, 160)) continue;
      const k = Math.min(1, (h.u - H.t1) / 0.15) * Math.min(1, (H.per - h.u) / 0.3), top = 170 * cp + 40;
      const g = c.createLinearGradient(0, h.y, 0, h.y - top);
      g.addColorStop(0, rgba(H.col, 0.55 * k)); g.addColorStop(0.6, rgba(H.col, 0.22 * k)); g.addColorStop(1, rgba(H.col, 0));
      c.fillStyle = g; c.beginPath(); c.moveTo(h.x - 22, h.y); c.lineTo(h.x - 36 + Math.sin(t * 9) * 4, h.y - top); c.lineTo(h.x + 36 + Math.sin(t * 7) * 4, h.y - top); c.lineTo(h.x + 22, h.y); c.closePath(); c.fill();
      c.fillStyle = rgba('#f4ffd8', 0.3 * k); c.beginPath(); c.moveTo(h.x - 7, h.y); c.lineTo(h.x - 10, h.y - top * 0.8); c.lineTo(h.x + 10, h.y - top * 0.8); c.lineTo(h.x + 7, h.y); c.closePath(); c.fill();
    }
  }
  const R = G.relay;
  if (R) drawRelaySignal(c, R, view);
  c.restore();
}
