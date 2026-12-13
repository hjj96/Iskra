'use strict';
/* ===== Рой: появление волн, поведение врагов, боссы, вражеские снаряды ===== */

function minutes() { return G.time / 60; }
function enemyHpMul() {
  const m = minutes();
  let k = G.sector.hp * (1 + G.threat * 0.15) * (1 + 0.08 * m + 0.032 * m * m);
  if (m > 20) k *= Math.pow(1.1, m - 20);
  return k;
}
function newStatus() { return { burn: 0, burnT: 0, burnTick: 0, burnSrc: null, chill: 0, chillT: 0, frost: 0, freezeT: 0, stunT: 0, shockT: 0, corr: 0, corrT: 0, markT: 0 }; }
function spawnEnemy(tid, x, y, o) {
  const T = ENEMIES[tid], m = minutes(), A = T.prop ? 1 : (G.alert || 1);
  const hp = T.hp * (T.prop ? 1 : enemyHpMul()) * A;
  const e = {
    id: ++G.eid, tid, T, x, y, vx: 0, vy: 0, kbx: 0, kby: 0, r: T.r, hp, maxHp: hp,
    spd: T.spd * G.sector.spd * (1 + Math.min(0.25, m * 0.007)) * (1 + G.threat * 0.03) * (1 + Math.max(0, A - 1) * 0.06) * gameRand(0.92, 1.08), xpK: Math.sqrt(Math.max(1, A)),
    dmg: T.dmg * (1 + m * 0.035) * (1 + Math.max(0, A - 1) * 0.1), xp: T.xp, alive: true, flash: 0, t: 0, face: 1, anim: rand(0, 10),
    st: newStatus(), ai: {}, elite: false, boss: false, icd: null, shieldT: 0, phased: false, scale: 1,
  };
  if (o && o.elite) { e.elite = true; e.r *= 1.4; e.scale = 1.4; e.hp *= 9; e.maxHp = e.hp; e.dmg *= 1.5; e.xp *= 1; }
  if (o && o.ai) e.ai = o.ai;
  if (!T.prop) rollVariant(e, o);
  G.enemies.push(e);
  if (!T.prop) discover('enemies', tid);
  return e;
}
function spawnPoint(margin) {
  const m = margin || 60, hw = VIEW.hw + m, hh = VIEW.hh + m;
  const L1 = 2 * hw, L2 = 2 * hh;
  let r = gameRandom() * 2 * (L1 + L2);
  if (r < L1) return { x: P.x - hw + r, y: P.y - hh };
  r -= L1; if (r < L1) return { x: P.x - hw + r, y: P.y + hh };
  r -= L1; if (r < L2) return { x: P.x - hw, y: P.y - hh + r };
  r -= L2; return { x: P.x + hw, y: P.y - hh + r };
}
function weightedKey(pool) {
  let tot = 0; for (const k in pool) tot += pool[k];
  let r = gameRandom() * tot;
  for (const k in pool) { r -= pool[k]; if (r <= 0) return k; }
  return Object.keys(pool)[0];
}
const GROUP = { bug: [3, 5], kami: [2, 3], mini: [3, 4], splitter: [1, 2], blinker: [1, 2] };
function spawnGroup(pool, limit = Infinity) {
  let tid = weightedKey(pool);
  // на высокой тревоге Рой отвечает огнём издалека: пули достают даже ту сборку, что выкашивает всё вблизи
  const A = G.alert || 1;
  if (!G.campaign && A >= 2.6 && G.time > 240 && gameRandom() < Math.min(0.3, (A - 2.6) * 0.15 + 0.1)) tid = gameRandom() < 0.6 ? 'gunner' : 'spitter';
  const g = GROUP[tid] || [1, 2];
  const n = Math.min(limit, gameRandi(g[0], g[1]));
  const p = spawnPoint();
  for (let i = 0; i < n; i++) spawnEnemy(tid, p.x + gameRand(-20, 20), p.y + gameRand(-20, 20));
  return n;
}

/* ---------- Режиссёр волн ---------- */
function currentWave() {
  const m = Math.floor(minutes()), waves = SECTOR_WAVES[G.sector.id] || WAVES;
  const wave = waves[m] || { rate: 38 + (m - 20) * 1.5, cap: 540, pool: ENDLESS_POOL };
  return G.campaign ? campaignWave(G.sector.id, m, wave) : wave;
}
function director(dt) {
  const t = G.time, m = Math.floor(t / 60);
  const W = currentWave();
  const waves = SECTOR_WAVES[G.sector.id] || WAVES;
  const next = waves[m + 1];
  const N = next && G.campaign ? campaignWave(G.sector.id, m + 1, next) : next || W;
  const f = (t % 60) / 60;
  const A = G.alert || 1;
  const rate = lerp(W.rate, N.rate, f) * G.sector.rate * (1 + G.threat * 0.08) * (G.bossesAlive ? 0.55 : 1) * (A > 1 ? 1 + (A - 1) * 0.35 : 1);
  const cap = Math.min(600, W.cap * (1 + G.threat * 0.05) * (A > 1 ? Math.min(1.3, 1 + (A - 1) * 0.12) : 1));
  let alive = G.hacked.length;
  for (const e of G.enemies) if (e.alive && !e.T.prop && !e.boss && !e.parent) alive++;
  G.spawnAcc += rate * dt * (alive < cap * 0.25 && t > 4 ? 1.6 : 1);
  if (G.freezeT > 0) G.spawnAcc = Math.min(G.spawnAcc, 1);
  // The new minute raises the ordinary cap. Keep a few of those slots for the sector's first encounter.
  const opening = G.campaign && t >= 60 && t < 105
    ? EVENTS.find((event, index) => index >= G.eventIdx && event.campaignOnly && event.sector === G.sector.id) : null;
  const packCap = opening ? Math.ceil(cap) - (opening.members?.length ?? 1 + opening.pairSize * 2) : cap;
  let guard = 0;
  while (G.spawnAcc >= 1 && alive < packCap && guard++ < 20) {
    const n = spawnGroup(W.pool, opening ? packCap - alive : Infinity);
    G.spawnAcc -= n;
    alive += n;
  }
  if (G.spawnAcc > 8) G.spawnAcc = 8;
  // элитные
  if (G.eliteIdx < ELITE_TIMES.length && t >= ELITE_TIMES[G.eliteIdx]) { G.eliteIdx++; spawnElite(W.pool); }
  if (!G.campaign && t > RUN_LENGTH) { G.nextEliteEndless -= dt; if (G.nextEliteEndless <= 0) { G.nextEliteEndless = 40; spawnElite(W.pool); } }
  // на высокой тревоге элита выходит сверх расписания
  if (A >= 2 && !G.bossesAlive) { G.alertEliteT -= dt; if (G.alertEliteT <= 0) { G.alertEliteT = A >= 3 ? 28 : 42; spawnElite(W.pool); } }
  // удары Роя по координатам и десант — угроза, которую не перебить огнём
  if (A >= 1.7 && t > 90) {
    G.strikeT -= dt;
    if (G.strikeT <= 0) { G.strikeT = gameRand(10, 16) / Math.min(2, A / 1.7); swarmStrike(Math.min(8, 2 + Math.floor(A * 1.2))); }
  }
  if (A >= 2.3 && t > 120 && !G.bossesAlive) {
    G.podT -= dt;
    if (G.podT <= 0) { G.podT = gameRand(16, 24) / Math.min(1.6, A / 2.3); dropPod(W.pool); }
  }
  // лейтенанты Роя между боссами
  if (!G.campaign && G.ltIdx < LIEUTENANT_TIMES.length && t >= LIEUTENANT_TIMES[G.ltIdx]) { G.ltIdx++; spawnLieutenant(W.pool); }
  // события
  const event = EVENTS[G.eventIdx];
  if (event && t >= event.t) {
    G.eventIdx++;
    const skipRaid = event.kind === 'airRaid' && (G.operation || G.campaign && event.sector === 'rust');
    const matchesMode = event.campaignOnly === undefined || event.campaignOnly === Boolean(G.campaign);
    if (!skipRaid && matchesMode && (!event.sector || event.sector === G.sector.id)) {
      runEvent(event.kind, event, Math.max(0, Math.ceil(cap) - alive));
    }
  }
  // боссы
  const SCH = G.schedule || BOSS_SCHEDULE;
  if (G.campaign) {
    const campaign = G.campaign, encounter = SCH[campaign.kills];
    if (encounter && !campaign.active && !G.bossesAlive && t + 1e-8 >= Math.max(encounter.t, campaign.nextAt)) {
      G.bossIdx = campaign.kills + 1;
      campaign.active = spawnBoss(encounter.id, encounter.final, campaign.kills === 0 ? routeBossEntry() : null, encounter);
    }
  } else if (G.bossIdx < SCH.length && t >= SCH[G.bossIdx].t) {
    const b = SCH[G.bossIdx++];
    spawnBoss(b.id, b.final, G.bossIdx === 1 ? routeBossEntry() : null);
  }
  if (!G.campaign && G.endless && !G.bossesAlive) { G.endlessBossT = (G.endlessBossT === undefined ? 120 : G.endlessBossT) - dt; if (G.endlessBossT <= 0) { G.endlessBossT = 150; spawnBoss(gamePick(['hammer', 'hive', 'serpent', 'reaper', 'arachna']), false); } }
  // контейнеры снабжения
  G.propT -= dt;
  if (G.propT <= 0) {
    G.propT = gameRand(16, 26);
    let props = 0; for (const e of G.enemies) if (e.alive && e.T.prop) props++;
    if (props < 4) { const a = gameRand(0, TAU), d = gameRand(300, 560); spawnEnemy('prop', P.x + Math.cos(a) * d, P.y + Math.sin(a) * d); }
  }
  if (G.freezeT > 0) G.freezeT -= dt;
}
// свойство элиты (броня, разгон, матка, нестабильность) и его следствия; plain — без свойства
function eliteSetup(e, plain) {
  const af = plain ? null : gamePick(Object.keys(ELITE_AFFIX));
  e.affix = af;
  if (af === 'armored') e.armored = true;
  else if (af === 'overclock') { e.spd *= 1.55; e.hp *= 0.8; e.maxHp = e.hp; }
  else if (af === 'brood') e.ai.brood = 2.5;
  return af;
}
function spawnElite(pool) {
  const keys = Object.keys(pool).filter(k => k !== 'bug' && k !== 'kami' && k !== 'mini');
  const tid = keys.length ? gamePick(keys) : 'tank';
  const p = spawnPoint();
  const e = spawnEnemy(tid, p.x, p.y, { elite: true });
  // первая элита — без свойства, дальше — со случайным
  const af = eliteSetup(e, G.eliteIdx <= 1 && !G.endless);
  UI.banner('ЭЛИТНЫЙ ВРАГ', (af ? ELITE_AFFIX[af].name + ' ' + ENEMIES[tid].name.toLowerCase() + ' · ' + ELITE_AFFIX[af].d.toLowerCase() : ENEMIES[tid].name + ' · внутри контейнер'), 'gold');
  AUDIO.sfx('elite');
}
// удар по координатам: круги вокруг игрока и чуть впереди по ходу — через 1,3 с взрываются
function swarmStrike(n) {
  const lead = 0.8, base = minutes();
  for (let i = 0; i < n; i++) {
    const a = gameRand(0, TAU), r = i === 0 ? 0 : gameRand(40, 150);
    const x = P.x + P.vx * lead + Math.cos(a) * r, y = P.y + P.vy * lead + Math.sin(a) * r;
    warnCircle(x, y, 58, 1.3 + i * 0.12, w => { FX.explosion(w.x, w.y, 58, '#ff4d5e', true); FX.addShake(3); AUDIO.sfx('boom'); if (d2(w.x, w.y, P.x, P.y) < (w.r + P.r * 0.5) ** 2) hurtPlayer(12 + base * 1.6, null); });
  }
  AUDIO.sfx('warn');
}
// десант: кольцо машин высаживается вокруг игрока (кольцо разметки предупреждает)
function dropPod(pool) {
  const n = gameRandi(7, 10), R = gameRand(120, 170), off = gameRand(0, TAU), keys = Object.keys(pool).filter(k => k !== 'kami');
  for (let i = 0; i < n; i++) {
    const a = off + i * TAU / n, x = P.x + Math.cos(a) * R, y = P.y + Math.sin(a) * R;
    later(0.8, () => { if (G.state === 'play') spawnEnemy(keys.length ? gamePick(keys) : 'bug', x, y); });
  }
  G.warns.push({ kind: 'c', x: P.x, y: P.y, r: R, t: 0, dur: 0.8, fn: null });
  UI.banner('ДЕСАНТ РОЯ', 'Кольцо смыкается — прорывайтесь', 'red');
}
// лейтенант Роя: огромная элита со свойством, ударной волной и подкреплением на половине прочности
function spawnLieutenant(pool) {
  const heavy = ['tank', 'charger', 'gunner', 'shielder', 'spitter', 'eater'], keys = Object.keys(pool).filter(k => heavy.includes(k));
  const tid = keys.length ? gamePick(keys) : gamePick(['tank', 'charger']);
  const a = gameRand(0, TAU), d = Math.min(VIEW.hw, VIEW.hh) * 0.75 + 60;
  const e = spawnEnemy(tid, P.x + Math.cos(a) * d, P.y + Math.sin(a) * d, { elite: true });
  e.lt = true; e.r = ENEMIES[tid].r * 2.1; e.scale = 2.1; e.hp *= 3.2; e.dmg *= 1.25; e.xpK = (e.xpK || 1) * 2;
  if ((G.alert || 1) < 1.05) e.hp = Math.min(e.hp, Math.max(e.hp * 0.3, (G.dps || 0) * 25 * 0.5));
  e.maxHp = e.hp;
  e.affix = gamePick(Object.keys(ELITE_AFFIX));
  if (e.affix === 'armored') e.armored = true; else if (e.affix === 'overclock') e.spd *= 1.3; else if (e.affix === 'brood') e.ai.brood = 3;
  e.ai.wave = 3; e.ai.called = false;
  UI.banner('ЛЕЙТЕНАНТ РОЯ', ELITE_AFFIX[e.affix].name + ' ' + ENEMIES[tid].name.toLowerCase() + ' · ударные волны, зовёт подкрепление', 'gold');
  AUDIO.sfx('elite'); AUDIO.sfx('warn');
}
// поведение свойств элиты, работающее поверх обычного ИИ
function eliteTick(e, dt) {
  if (e.lt) {
    // лейтенант тоже не тает за секунду: адаптивная броня под бой ~25 с
    e.fightT = (e.fightT || 0) + dt;
    e.bossK = paceBoss(e, dt, 25, 0.05);
    e.ai.wave -= dt;
    if (e.ai.wave <= 0 && onScreen(e, 60)) { e.ai.wave = 4.2; radial(e, 14, 125, e.dmg * 0.45, gameRand(0, TAU), '#ffd36b'); FX.ring(e.x, e.y, 10, e.r * 3, 0.4, '#ffd36b', 4); AUDIO.sfx('thump'); }
    if (!e.ai.called && e.hp < e.maxHp * 0.5) { e.ai.called = true; for (let i = 0; i < 6; i++) { const a = i * TAU / 6; spawnEnemy(gamePick(['bug', 'mini', 'kami']), e.x + Math.cos(a) * e.r * 2, e.y + Math.sin(a) * e.r * 2); } FX.ring(e.x, e.y, 10, e.r * 4, 0.5, '#ff4d5e', 5); }
  }
  if (e.affix === 'brood') {
    e.ai.brood -= dt;
    if (e.ai.brood <= 0 && onScreen(e, 120)) {
      e.ai.brood = 5;
      const kid = minutes() > 8 ? 'mini' : 'bug';
      for (let i = 0; i < 3; i++) { const a = gameRand(0, TAU); spawnEnemy(kid, e.x + Math.cos(a) * e.r * 1.6, e.y + Math.sin(a) * e.r * 1.6); }
      FX.ring(e.x, e.y, 6, e.r * 3, 0.4, '#8dff6a', 3); AUDIO.sfx('thump');
    }
  } else if (e.affix === 'overclock' && Math.random() < 0.5 && (Math.abs(e.vx) + Math.abs(e.vy)) > 20) {
    FX.dot(e.x + rand(-e.r, e.r) * 0.4, e.y + rand(-e.r, e.r) * 0.3, 0, 0, 0.35, e.r * 0.7, '#ff5a3a', 0);
  }
}
function runEvent(kind, event, room) {
  if (kind === 'airRaid') {
    if (event.campaignOnly && room < 1 + event.pairSize * 2) return;
    startAirRaid(event);
  } else if (kind === 'formation') {
    if (G.bossesAlive || G.time - event.t >= 1) return;
    const members = event.members.slice(0, room);
    for (const [type, east, north, firstAttack] of members) {
      const point = { x: P.x + east, y: P.y - north };
      collideStructures(point, ENEMIES[type].r * 0.85);
      spawnEnemy(type, point.x, point.y, { noVar: true, ai: firstAttack === undefined ? {} : { cd: firstAttack } });
    }
    G.spawnAcc -= members.length;
  } else if (kind === 'ring') {
    const n = 26, R = Math.max(VIEW.hw, VIEW.hh) * 0.85 + 40;
    const tid = minutes() > 8 ? 'tank' : 'bug';
    for (let i = 0; i < n; i++) { const a = i * TAU / n; spawnEnemy(tid, P.x + Math.cos(a) * R, P.y + Math.sin(a) * R); }
    UI.banner('ОКРУЖЕНИЕ', 'Прорывайтесь рывком', 'red');
    AUDIO.sfx('elite');
  } else if (kind === 'rush') {
    const a = gameRand(0, TAU), dx = Math.cos(a), dy = Math.sin(a);
    const R = Math.max(VIEW.hw, VIEW.hh) + 120;
    const cx = P.x - dx * R, cy = P.y - dy * R;
    const tid = minutes() > 10 ? 'mini' : 'bug';
    for (let i = 0; i < 36; i++) {
      const off = gameRand(-160, 160), back = gameRand(0, 260);
      spawnEnemy(tid, cx - dy * off - dx * back, cy + dx * off - dy * back, { ai: { rush: true, dx, dy, life: 9 } });
    }
    UI.banner('РОЙ-ПОТОК', 'Уходите с линии!', 'red');
    AUDIO.sfx('warn');
  }
}

/* ---------- Поведение ---------- */
function steer(e, tx, ty, k) {
  const dx = tx - e.x, dy = ty - e.y, d = Math.hypot(dx, dy) || 1;
  e.vx = dx / d * e.spd * k; e.vy = dy / d * e.spd * k;
  return d;
}
function eBullet(x, y, a, spd, dmg, o) {
  const b = { x, y, vx: Math.cos(a) * spd, vy: Math.sin(a) * spd, r: 5, dmg, life: 4, col: '#ff4f9a', kind: 'b' };
  if (o) for (const k in o) b[k] = o[k];
  G.ebullets.push(b);
  return b;
}
const GUNNER_SHOT = { initial: [1, 2.5], cadence: [2.2, 2.9], lead: 0.40, range: 430, predict: 0, speed: 165, radius: 5, color: '#ff5fd2' };
const SPITTER_SHOT = { initial: [1.5, 3], cadence: [2.8, 3.6], lead: 0.46, range: 340, predict: 0.5, flight: 0.8, radius: 34, color: '#c6ff3d' };
const ARACHNA_WEB_RADIUS = 48;

function groundShotTarget(e, dt, distance, shot) {
  const a = e.ai;
  a.cd = (a.cd === undefined ? gameRand(...shot.initial) : a.cd) - dt;
  if (distance >= shot.range) { a.shotTarget = null; return null; }
  if (a.cd > shot.lead) return null;
  if (!a.shotTarget) {
    a.shotTarget = { x: P.x + P.vx * shot.predict, y: P.y + P.vy * shot.predict };
    a.cd = shot.lead;
  }
  if (a.cd > 1e-8) return null;
  const target = a.shotTarget;
  a.shotTarget = null;
  a.cd = gameRand(...shot.cadence);
  return target;
}

function groundShotLine(e, target) {
  const muzzle = enemyMuzzle(e);
  return { ...muzzle, ang: Math.atan2(target.y - muzzle.y, target.x - muzzle.x) };
}

const AI = {
  chase(e, dt) { steer(e, P.x, P.y, 1); },
  none(e) { e.vx = 0; e.vy = 0; },
  kami(e, dt) {
    const a = e.ai;
    if (a.fuse !== undefined) {
      a.fuse -= dt; e.vx = 0; e.vy = 0;
      if (a.fuse <= 0) {
        e.alive = false;
        FX.explosion(e.x, e.y, 34, '#ff3b3b'); AUDIO.sfx('boom');
        if (d2(e.x, e.y, P.x, P.y) < 54 * 54) hurtPlayer(e.dmg, null);
      }
      return;
    }
    const d = steer(e, P.x, P.y, 1);
    if (d < 36) { a.fuse = 0.45; }
  },
  ranged(e, dt) {
    const d = Math.sqrt(d2(e.x, e.y, P.x, P.y));
    if (d > 250) steer(e, P.x, P.y, 1);
    else if (d < 170) steer(e, P.x, P.y, -0.8);
    else { const ang = Math.atan2(P.y - e.y, P.x - e.x) + Math.PI / 2; e.vx = Math.cos(ang) * e.spd * 0.5; e.vy = Math.sin(ang) * e.spd * 0.5; }
    const target = groundShotTarget(e, dt, d, GUNNER_SHOT);
    if (!target) return;
    const { x, y, ang } = groundShotLine(e, target);
    eBullet(x, y, ang, GUNNER_SHOT.speed, e.dmg, { kind: 'needle', guardable: true, guardSource: e, r: GUNNER_SHOT.radius, col: GUNNER_SHOT.color });
    FX.sparks(x, y, 3, '#ff9ae6', 120, undefined, 0, 0.18);
  },
  charger(e, dt) {
    const a = e.ai;
    a.cd = (a.cd === undefined ? gameRand(1, 2) : a.cd) - dt;
    if (!a.s) a.s = 'walk';
    if (a.s === 'walk') {
      const d = steer(e, P.x, P.y, 1);
      if (d < 290 && a.cd <= 0) { a.s = 'wind'; a.t = 0.7; a.ang = Math.atan2(P.y - e.y, P.x - e.x); }
    } else if (a.s === 'wind') {
      e.vx = 0; e.vy = 0; a.t -= dt;
      a.ang += clamp(angDiff(a.ang, Math.atan2(P.y - e.y, P.x - e.x)), -2 * dt, 2 * dt);
      if (a.t <= 0) { a.s = 'dash'; a.t = 0.5; }
    } else if (a.s === 'dash') {
      e.vx = Math.cos(a.ang) * 430; e.vy = Math.sin(a.ang) * 430; a.t -= dt;
      if (Math.random() < 0.5) FX.dot(e.x, e.y, 0, 0, 0.25, e.r, e.T.acc, 0);
      if (a.t <= 0) { a.s = 'rest'; a.t = 0.6; }
    } else { e.vx = 0; e.vy = 0; a.t -= dt; if (a.t <= 0) { a.s = 'walk'; a.cd = gameRand(2.2, 3.4); } }
  },
  shielder(e, dt) {
    steer(e, P.x, P.y, 0.9);
    const a = e.ai;
    a.t = (a.t || 0) - dt;
    if (a.t <= 0) { a.t = 0.25; eachEnemyIn(e.x, e.y, 95, n => { if (n !== e && !n.boss) n.shieldT = 0.35; }); }
  },
  medic(e, dt) {
    const a = e.ai, d = Math.sqrt(d2(e.x, e.y, P.x, P.y));
    if (d < 190) steer(e, P.x, P.y, -0.9); else if (d > 260) steer(e, P.x, P.y, 1);
    else { const ang = Math.atan2(P.y - e.y, P.x - e.x) - Math.PI / 2; e.vx = Math.cos(ang) * e.spd * 0.6; e.vy = Math.sin(ang) * e.spd * 0.6; }
    a.cd = (a.cd === undefined ? 1 : a.cd) - dt;
    if (a.cd <= 0) {
      a.cd = 1.2;
      let n = 0;
      eachEnemyIn(e.x, e.y, 120, o => {
        if (o === e || o.boss || o.hp >= o.maxHp || n > 6) return;
        n++; o.hp = Math.min(o.maxHp, o.hp + o.maxHp * 0.1);
        FX.beam(e.x, e.y, o.x, o.y, 1, 0.25, '#5dff9b');
      });
      if (n) FX.ring(e.x, e.y, 4, 30, 0.3, '#5dff9b', 2);
    }
  },
  blinker(e, dt) {
    const a = e.ai;
    a.cd = (a.cd === undefined ? gameRand(2, 4) : a.cd) - dt;
    if (a.fade > 0) {
      a.fade -= dt; e.vx = 0; e.vy = 0;
      if (a.fade <= 0) {
        const an = gameRand(0, TAU), d = gameRand(85, 135);
        FX.burst(e.x, e.y, 6, e.T.acc, 120, 0.3, 4);
        e.x = P.x + Math.cos(an) * d; e.y = P.y + Math.sin(an) * d;
        e.phased = false; a.cd = gameRand(3, 4.5);
        FX.burst(e.x, e.y, 8, e.T.acc, 140, 0.35, 5); FX.ring(e.x, e.y, 2, 24, 0.25, e.T.acc, 2);
      }
      return;
    }
    steer(e, P.x, P.y, 1);
    if (a.cd <= 0 && d2(e.x, e.y, P.x, P.y) > 120 * 120) { a.fade = 0.3; e.phased = true; }
  },
  eater(e, dt) {
    const a = e.ai;
    a.scan = (a.scan || 0) - dt;
    if (a.scan <= 0) {
      a.scan = 0.5; a.gem = null;
      let bd = 330 * 330;
      for (const g of G.gems) { const d = d2(e.x, e.y, g.x, g.y); if (d < bd && !g.mag) { bd = d; a.gem = g; } }
    }
    const g = a.gem;
    if (g && !g.dead && !g.mag) {
      const d = steer(e, g.x, g.y, 1.1);
      if (d < e.r + 4) {
        e.ate = (e.ate || 0) + g.v;
        const i = G.gems.indexOf(g); if (i >= 0) removeAt(G.gems, i);
        g.dead = true; a.gem = null;
        e.r = Math.min(e.T.r * 1.8, e.r + 0.35); e.scale = e.r / e.T.r;
        e.hp = Math.min(e.maxHp * 2, e.hp + e.maxHp * 0.05);
        FX.burst(e.x, e.y, 3, '#b38bff', 60, 0.25, 4);
      }
    } else steer(e, P.x, P.y, 0.9);
  },
  spitter(e, dt) {
    const d = Math.sqrt(d2(e.x, e.y, P.x, P.y));
    if (d > 230) steer(e, P.x, P.y, 1); else if (d < 150) steer(e, P.x, P.y, -0.8);
    else { e.vx *= 0.9; e.vy *= 0.9; }
    const target = groundShotTarget(e, dt, d, SPITTER_SHOT);
    if (!target) return;
    const { x, y } = enemyMuzzle(e), { flight, color } = SPITTER_SHOT;
    G.ebullets.push({ x, y, sx: x, sy: y, tx: target.x, ty: target.y, t: 0, dur: flight, vx: 0, vy: 0, r: 5, dmg: e.dmg, life: flight, col: color, kind: 'glob' });
    FX.burst(x, y, 4, color, 80, 0.25, 3);
  },
  // гнездо: раз в 2,6 с раскрывает лепестки и выпускает машины текущей волны (не больше cap живых «детей»);
  // через 45 с созревает — выпускает чаще и раз в 16 с добавляет элиту
  nest(e, dt) {
    e.vx = e.vy = 0; e.kbx = e.kby = 0;
    const a = e.ai;
    a.age = (a.age || 0) + dt;
    if (a.open > 0) a.open -= dt;
    if (!a.mature && a.age > 45) {
      a.mature = true; a.eT = 4;
      FX.hexRing(e.x, bodyY(e), 6, 60, 0.5, '#ffd36b', 2); AUDIO.sfx('warn');
      if (onScreen(e, 0)) FX.text(e.x, e.y - 56, 'ГНЕЗДО СОЗРЕЛО', '#ffd36b', 12);
    }
    a.cd = (a.cd === undefined ? 1.2 : a.cd) - dt;
    if (a.mature) a.eT -= dt;
    if (a.cd > 0 && !(a.mature && a.eT <= 0)) return;
    let kids = 0;
    for (const k of G.enemies) if (k.alive && k.nest === e) kids++;
    if (kids >= a.cap) { a.cd = 0.8; return; }
    const elite = a.mature && a.eT <= 0, n = elite ? 1 : 2 + Math.min(3, Math.floor(minutes() / 4)), W = currentWave(), y0 = bodyY(e);
    for (let i = 0; i < n; i++) {
      const an = gameRand(0, TAU), d = e.r + 12;
      const k = spawnEnemy(elite ? gamePick(['tank', 'charger', 'gunner']) : weightedKey(W.pool), e.x + Math.cos(an) * d, e.y + Math.sin(an) * d, elite ? { elite: true } : undefined);
      if (elite) eliteSetup(k);
      k.nest = e; k.kbx = Math.cos(an) * 160; k.kby = Math.sin(an) * 160;
    }
    if (elite) a.eT = 16; else a.cd = a.mature ? 1.7 : 2.6;
    a.open = 0.6;
    FX.hexRing(e.x, y0, 4, 34, 0.3, '#ff3b5c', 1.4); FX.sparks(e.x, y0, 8, '#ffb0bb', 200, undefined, 0, 0.3);
    if (onScreen(e, 40)) AUDIO.sfx('thump');
  },
  // кладка: отсчитывает до вылупления; разбили раньше — выводка нет
  egg(e, dt) {
    e.vx = e.vy = 0;
    if (e.ai.owner && !e.ai.owner.alive) { e.alive = false; return; }
    e.ai.h = (e.ai.h === undefined ? 2.4 : e.ai.h) - dt;
    if (e.ai.h <= 0) {
      e.alive = false;
      const hatch = e.ai.hatch;
      const owner = e.ai.owner;
      const room = owner ? 5 - owner.campaignSupport.filter(unit => unit.alive).length : Infinity;
      for (let i = 0; i < Math.min(room, hatch?.count ?? 3); i++) {
        const a = gameRand(0, TAU);
        const child = spawnEnemy(hatch?.tid ?? (minutes() > 9 ? 'mini' : 'bug'), e.x + Math.cos(a) * 10, e.y + Math.sin(a) * 10, hatch ? { noVar: true } : undefined);
        if (owner) owner.campaignSupport.push(child);
      }
      FX.burst(e.x, e.y, 8, '#c6ff3d', 120, 0.35, 4); AUDIO.sfx('thump');
    }
  },
  rush(e, dt) {
    const a = e.ai;
    e.vx = a.dx * e.spd * 1.6; e.vy = a.dy * e.spd * 1.6;
    a.life -= dt;
    if (a.life <= 0) e.alive = false;
  },
};

function updateEnemies(dt) {
  const frozen = G.freezeT > 0;
  const far = Math.max(VIEW.hw, VIEW.hh) + 420;
  const arr = G.enemies;
  const sepOdd = (Math.floor(G.time * 60) & 1);
  for (let i = arr.length - 1; i >= 0; i--) {
    const e = arr[i];
    if (!e.alive) { removeAt(arr, i); continue; }
    e.t += dt;
    if (e.flash > -1) e.flash -= dt;
    if (e.shieldT > 0) e.shieldT -= dt;
    const s = e.st;
    if (s.burnT > 0) {
      s.burnT -= dt; s.burnTick -= dt;
      if (s.burnTick <= 0) { s.burnTick = 0.5; hitEnemy(e, s.burn * 0.5, { src: 'burn', nocrit: true }); if (!e.alive) { removeAt(arr, i); continue; } }
      if (Math.random() < 0.15) FX.dot(e.x + rand(-e.r, e.r) * 0.6, e.y - e.r * 0.3, 0, -50, 0.35, rand(3, 5), '#ff7a2e', 1);
    }
    if (s.chillT > 0) { s.chillT -= dt; if (s.chillT <= 0) s.chill = 0; }
    if (s.freezeT > 0) s.freezeT -= dt;
    if (s.stunT > 0) s.stunT -= dt;
    if (s.shockT > 0) s.shockT -= dt;
    if (s.corrT > 0) s.corrT -= dt;
    if (s.markT > 0) s.markT -= dt;
    if (s.frost > 0) s.frost = Math.max(0, s.frost - dt * 12);
    // высадка босса: собирается из деталей, неуязвим и неподвижен
    if (e.boss && e.intro > 0) {
      e.intro -= dt; e.vx = e.vy = 0;
      if (e.intro <= 0) { e.inv = false; FX.ring(e.x, e.y, 10, e.r * 4, 0.6, BOSSES[e.bid].color, 6); FX.sparks(e.x, e.y, 30, '#ffd36b', 380, undefined, 0, 0.5); FX.addShake(10); AUDIO.sfx('boom', { big: true }); }
      continue;
    }
    if (e.parent && e.parent.intro > 0) { segAI(e, dt); continue; }
    // во власти электромагнита: летит, кружит или висит в поле — обычный ИИ не работает
    if (e.mag && magnetStep(e, dt)) { e.ai.shotTarget = null; if (!e.alive) removeAt(arr, i); continue; }
    if (e.boss) {
      if (e.bid !== 'core') { const ph = bossHealthPhase(e); if (ph > (e.phase || 1)) bossPhase(e, ph); }
      if (e.phaseT > 0) { e.phaseT -= dt; e.vx = e.vy = 0; if (e.phaseT <= 0) e.inv = false; continue; }
      e.fightT = (e.fightT || 0) + dt;
      // темп боя: тает быстрее задуманного — адаптивная броня; затянулся — броня «устаёт», урон по боссу растёт
      const T = (BOSSES[e.bid].t || 60) * (e.campaignEncounter?.timeMul ?? 1);
      e.bossK = G.benchmark ? 1 : paceBoss(e, dt, T * (e.bid === 'core' ? 1 : 0.9), 0.02);
      if (!e.enraged && e.fightT > T * 2.1) { e.enraged = true; UI.banner(e.name + ' В ЯРОСТИ', 'Атаки чаще и быстрее', 'red'); AUDIO.sfx('warn'); FX.ring(e.x, e.y, 20, e.r * 5, 0.7, '#ff2a3a', 6); }
    }
    // движение
    const decoy = decoyTarget(e);
    const bait = decoy || hackerBait(e);
    const immobile = frozen || s.freezeT > 0 || s.stunT > 0;
    if (e.ai.shotTarget && (immobile || bait || e.ai.rush)) e.ai.shotTarget = null;
    if (e.boss) {
      updateCampaignFields(e, dt, frozen);
      if (!updateCampaignTactic(e, dt, frozen)) {
        BOSS_AI[e.bid](e, dt, frozen);
        if (!frozen && !e.inv && e.ai.s === 'walk') campaignFootwork(e);
      }
    }
    else if (e.parent) segAI(e, dt);
    else if (immobile) { e.vx = 0; e.vy = 0; }
    else if (decoy) approachDecoy(e, decoy);
    else if (bait) approachBait(e, bait, bait.r);
    else if (e.T.ai === 'airRaid') airRaidPilot(e, dt);
    else if (e.ai.rush) AI.rush(e, dt);
    else (AI[e.T.ai] || AI.chase)(e, dt);
    if (e.affix && !immobile) eliteTick(e, dt);
    if (e.var && !bait && !frozen && !(s.freezeT > 0) && !(s.stunT > 0)) variantTick(e, dt);
    if (e.shF > 0) e.shF -= dt;
    if (!e.alive) { removeAt(arr, i); continue; }
    const chill = s.chillT > 0 ? s.chill * (e.boss ? 0.5 : 1) : 0;
    let slow = 1 - Math.max(chill, slowFieldAmount(e));
    if (frozen && !e.boss) slow = 0;
    if (odId() === 'avatar') slow *= 0.5;
    const x0 = e.x, y0 = e.y;
    if (e.bid === 'hammer' && e.ai.s === 'charge' && !frozen) advanceHammerCharge(e, dt * slow);
    else {
      e.x += (e.vx * slow + e.kbx) * dt;
      e.y += (e.vy * slow + e.kby) * dt;
    }
    enemyVsStructures(e, dt, bait || P);
    if (G.shovePulse?.travel?.source === e) transferShove(G.shovePulse, x0, y0);
    const kd = Math.exp(-8 * dt);
    e.kbx *= kd; e.kby *= kd;
    if (e.vx > 5) e.face = 1; else if (e.vx < -5) e.face = -1;
    {
      const vv = Math.abs(e.vx) + Math.abs(e.vy);
      const toP = e.tid === 'gunner' || e.tid === 'spitter' || e.tid === 'shielder' || vv < 6;
      const focus = bait || e.ai.shotTarget || P;
      const want = e.airLane?.ang ?? (toP ? Math.atan2(focus.y - e.y, focus.x - e.x) : Math.atan2(e.vy, e.vx));
      e.ang = e.ang === undefined ? want : e.ang + angDiff(e.ang, want) * Math.min(1, dt * 9);
    }
    // расталкивание
    if (!e.boss && !e.parent && !e.T.prop && !e.T.airborne && !e.campaignAimLocked && e.T.ai !== 'nest' && ((e.id & 1) === sepOdd)) {
      let k = 0;
      G.grid.each(e.x, e.y, e.r + 14, n => {
        if (n === e || !n.alive || n.T.airborne || k > 6) return;
        const dx = e.x - n.x, dy = e.y - n.y, rr = e.r + n.r, dd = dx * dx + dy * dy;
        if (dd < rr * rr && dd > 0.01) {
          const d = Math.sqrt(dd), push = (rr - d) * 0.5;
          e.x += dx / d * push; e.y += dy / d * push;
          k++;
        }
      });
    }
    // контакт с игроком
    if (e.T.ai === 'nest') {
      // гнездо — твёрдое: выталкивает робота, само не сдвигается
      const rr = e.r + P.r * 0.7, dx = P.x - e.x, dy = P.y - e.y, dd = dx * dx + dy * dy;
      if (dd < rr * rr) { const d = Math.sqrt(dd) || 1; P.x = e.x + dx / d * rr; P.y = e.y + dy / d * rr; }
    } else if (!e.T.prop && !e.T.airborne) {
      const rr = e.r + P.r - 3, dx = e.x - P.x, dy = e.y - P.y, dd = dx * dx + dy * dy;
      if (dd < rr * rr && (e.bid !== 'hammer' || e.ai.s === 'walk' && !e.campaignAttack)) {
        if ((e.boss || !immobile) && e.T.ai !== 'kami' && e.T.ai !== 'egg' && !e.phased && !(e.leapH > 12) &&
            !e.campaignAttack?.profile && !e.parent?.campaignAttack?.profile?.suppressSegmentContact && !bossOpening(e)) hurtPlayer(e.dmg, e);
        if (!e.boss) { const d = Math.sqrt(dd) || 1, push = (rr - d) * 0.6; e.x += dx / d * push; e.y += dy / d * push; }
      }
    }
    // переброска отставших
    if (!e.boss && !e.parent && !e.ai.rush && !e.airGroup && e.T.ai !== 'nest' && (Math.abs(e.x - P.x) > far || Math.abs(e.y - P.y) > far)) {
      if (e.T.prop) { e.alive = false; removeAt(arr, i); continue; }
      const p = spawnPoint(); e.x = p.x; e.y = p.y; e.kbx = e.kby = 0;
    }
  }
}

function updateEnemyBullets(dt) {
  const arr = G.ebullets;
  for (let i = arr.length - 1; i >= 0; i--) {
    const b = arr[i];
    b.life -= dt;
    if (b.kind === 'glob') {
      b.t += dt;
      const q = Math.min(1, b.t / b.dur);
      b.x = lerp(b.sx, b.tx, q); b.y = lerp(b.sy, b.ty, q); b.h = Math.sin(q * Math.PI) * 50;
      if (q >= 1) {
        if (b.web) { (G.webs || (G.webs = [])).push({ x: b.tx, y: b.ty, r: ARACHNA_WEB_RADIUS, life: 7, max: 7, rot: rand(0, TAU) }); FX.burst(b.tx, b.ty, 6, '#e8ffe0', 90, 0.3, 3); }
        else { spawnArea('acid', b.tx, b.ty, { r: SPITTER_SHOT.radius, life: 3.2, dmg: b.dmg, src: 'spitter' }); FX.burst(b.tx, b.ty, 6, SPITTER_SHOT.color, 90, 0.3, 4); }
        removeAt(arr, i);
      }
      continue;
    }
    if (b.kind === 'scythe') {
      const h = b.host && b.host.alive ? b.host : null;
      b.u += dt * b.du; b.rot += dt * 16;
      const loop = Math.floor(b.u), u = b.u - loop;
      if (!h || loop >= b.loops) { removeAt(arr, i); continue; }
      if (loop !== b.lp) { b.lp = loop; b.ox = h.x; b.oy = h.y; b.ang = Math.atan2(P.y - h.y, P.x - h.x) + b.side * 0.25; }
      const ca = Math.cos(b.ang), sa = Math.sin(b.ang), f = Math.sin(Math.PI * u) * b.R, l = b.side * Math.sin(TAU * u) * b.R * 0.45, qq = u * u;
      const hx = lerp(b.ox, h.x, qq), hy = lerp(b.oy, h.y, qq);
      b.x = hx + ca * f - sa * l; b.y = hy + sa * f + ca * l;
      if (d2(b.x, b.y, P.x, P.y) < (b.r + P.r - 4) ** 2) hurtPlayer(b.dmg, null);
      continue;
    }
    if (G.freezeT > 0) { b.life -= dt * 2; }
    else {
      const x = b.x, y = b.y;
      b.x += b.vx * dt; b.y += b.vy * dt;
      if (b.guardable && interceptEnemyBullet(b, x, y)) { removeAt(arr, i); continue; }
    }
    if (b.accel) { b.vx *= 1 + b.accel * dt; b.vy *= 1 + b.accel * dt; }
    const rr = b.r + P.r - 4;
    if (d2(b.x, b.y, P.x, P.y) < rr * rr && !(b.kind === 'fire' && hasBranch('back', 'C'))) {
      // ледяной сгусток: кроме урона, замедляет робота (если удар прошёл — не в рывке, не в неуязвимости)
      if (b.frost && P.iframes <= 0 && !(P.dash.t > 0) && !P.od.active) { P.slowT = Math.max(P.slowT || 0, b.frost); FX.hexRing(P.x, P.y - upY(18), 4, 22, 0.3, '#bff0ff', 1.2); }
      hurtPlayer(b.dmg, null); FX.burst(b.x, b.y, 4, b.col, 100, 0.2, 4); removeAt(arr, i); continue;
    }
    if (b.rot !== undefined) b.rot += dt * 7;
    if (b.life <= 0) removeAt(arr, i);
  }
}

/* ===== Боссы ===== */
function bossHpMul() {
  let k = G.sector.hp * (1 + G.threat * 0.2) * (0.6 + 0.02 * P.level);
  if (G.endless) k *= Math.pow(1.12, Math.max(0, minutes() - 20));
  return k;
}
function bossHealthPhase(e) {
  const hp = e.hp / e.maxHp;
  return hp > 0.66 ? 1 : hp > 0.33 ? 2 : 3;
}
function coreHealthPhase(e) {
  return e.hp > e.maxHp * 0.6 ? 1 : e.hp > e.maxHp * 0.25 ? 2 : 3;
}
function spawnBoss(id, final, entry, campaignEncounter) {
  const B = BOSSES[id];
  const name = campaignEncounter?.name ?? B.name;
  // высаживается сбоку или снизу — там, где сборку видно (табличка тревоги — вверху)
  const pa = gamePick([0, Math.PI, Math.PI / 2, Math.PI / 2]) + gameRand(-0.45, 0.45), pd = Math.min(VIEW.hw, VIEW.hh) * 0.55 + B.r;
  const p = entry || { x: P.x + Math.cos(pa) * pd, y: P.y + Math.sin(pa) * pd };
  let hp = B.hp * bossHpMul() * Math.pow(Math.max(1, G.alert || 1), 0.85);
  // слабой сборке (тревога ниже обычной) босс не стена: не больше, чем она наносит примерно за целевое время боя
  if ((G.alert || 1) < 1.05) hp = Math.min(hp, Math.max(B.hp * 0.6, (G.dps || 0) * (B.t || 60) * 0.5));
  hp *= campaignEncounter?.hpMul ?? 1;
  const speed = B.spd * G.sector.spd * (campaignEncounter?.speedMul ?? 1);
  const damage = B.dmg * (1 + minutes() * 0.02) * (1 + Math.max(0, (G.alert || 1) - 1) * 0.15) * (campaignEncounter?.dmgMul ?? 1);
  const e = {
    id: ++G.eid, tid: 'boss', T: { r: B.r, acc: B.color, kbRes: 1, ai: 'boss', name }, bid: id, name,
    x: p.x, y: p.y, vx: 0, vy: 0, kbx: 0, kby: 0, r: B.r, hp, maxHp: hp, spd: speed, dmg: damage,
    xp: 0, alive: true, flash: 0, t: 0, face: 1, anim: 0, st: newStatus(), ai: { s: 'walk', t: 0, cd: 2.5, k: 0 },
    elite: false, boss: true, final: !!final, icd: null, shieldT: 0, phased: false, scale: 1,
    intro: BOSS_INTRO, inv: true,
  };
  if (campaignEncounter) e.campaignEncounter = campaignEncounter;
  if (id === 'hammer' && campaignEncounter) e.campaignTacticCd = 5.2;
  G.enemies.push(e); G.bossesAlive++;
  warnCircle(e.x, e.y, B.r * 1.6, BOSS_INTRO * 0.95, null);
  if (id === 'serpent') {
    e.segs = [];
    let prev = e;
    for (let i = 0; i < B.segs; i++) {
      const s = { id: ++G.eid, tid: 'seg', T: { r: 17, acc: B.color, kbRes: 1, ai: 'seg' }, parent: e, prev, idx: i,
        x: e.x, y: e.y, vx: 0, vy: 0, kbx: 0, kby: 0, r: 17, hp: 1, maxHp: 1, spd: 0, dmg: e.dmg * 0.7, xp: 0, alive: true, flash: 0, t: 0, face: 1, anim: i,
        st: newStatus(), ai: { cd: 2 + i * 0.25 }, elite: false, boss: false, icd: null, shieldT: 0, phased: false, scale: 1 };
      G.enemies.push(s); e.segs.push(s); prev = s;
    }
  }
  if (final) G.final = e;
  discover('enemies', 'boss_' + id);
  AUDIO.sfx('warn'); AUDIO.music(3);
  UI.bossWarn(campaignEncounter ? { ...B, name,
    title: campaignEncounter.signature?.label || campaignEncounter.nativeLabel || B.title,
    d: campaignEncounter.signature?.hint || campaignEncounter.nativeHint || B.d,
  } : B);
  return e;
}
function segAI(s, dt) {
  const p = s.prev, sp = 22;
  if (!s.parent.alive) { s.alive = false; return; }
  const dx = p.x - s.x, dy = p.y - s.y, d = Math.hypot(dx, dy) || 1;
  if (d > sp) { s.x = p.x - dx / d * sp; s.y = p.y - dy / d * sp; }
  s.vx = 0; s.vy = 0; s.ang = Math.atan2(dy, dx);
  if (s.parent.campaignAttack?.profile?.suppressSegmentContact) return;
  s.ai.cd -= dt;
  if (s.ai.cd <= 0 && G.freezeT <= 0 && !(s.parent.intro > 0)) {
    const ph = s.parent.phase || 1;
    s.ai.cd = gameRand(3.5, 5.5) * (ph >= 3 ? 0.8 : 1);
    if ((ph >= 3 || (ph >= 2 ? s.idx % 2 === 1 : s.idx % 3 === 1)) && onScreen(s)) { eBullet(s.x, s.y, Math.atan2(P.y - s.y, P.x - s.x), 150, s.parent.dmg * 0.6, { col: '#8dff6a', r: 6 }); }
  }
}
// смена фазы: короткая неуязвимость, броня «вздыхает», новые приёмы
function bossPhase(e, ph) {
  e.phase = ph; e.inv = true; e.phaseT = 1.4;
  if (e.campaignAttack) e.campaignAttack = null;
  e.campaignFields = null;
  const a = e.ai; a.s = 'walk'; a.t = 0; a.cd = 1.4; a.chain = 0; a.second = false;
  if (e.bid === 'arachna') e.leapH = 0;
  if (e.bid === 'sluice') a.flow = null;
  if (e.bid === 'dockkeeper') a.gates = null;
  G.warns = G.warns.filter(w => w.follow !== e && w.owner !== e);
  const B = BOSSES[e.bid];
  FX.ring(e.x, e.y, 20, e.r * 6, 0.8, B.color, 6); FX.flash(B.color, 0.25); FX.addShake(10); FX.impact = 2;
  UI.banner(e.name + ' · ФАЗА ' + ROMAN[ph], e.campaignEncounter?.phaseNotes?.[ph - 2] ?? BOSS_PHASE_TXT[e.bid]?.[ph - 2] ?? '', 'red');
  AUDIO.sfx('warn'); AUDIO.sfx('tfBoom');
}
const bossK = e => (e.phase >= 3 ? 0.72 : e.phase >= 2 ? 0.86 : 1) * (e.enraged ? 0.6 : 1);
// темп боя с боссом/лейтенантом — множитель урона по нему. Прямая связь: сырой урон (до брони, сглажен ~1,5 с) против
// нужного темпа «уложиться в целевое время T»; обратная связь: опережает график — броня крепче, отстаёт — слабее.
// Слишком быстро — броня до предела lo; слишком медленно — после 30% времени броня «устаёт», урон растёт до ×4 (×8 к двойному времени)
function paceBoss(e, dt, T, lo) {
  const raw = (e.rawAcc || 0) / Math.max(dt, 1e-4); e.rawAcc = 0;
  const need = e.hp / Math.max(3, T - e.fightT);
  if (e.rawR === undefined) e.rawR = Math.max(need, G.dps || 0);
  e.rawR += (raw - e.rawR) * Math.min(1, dt / 1.5);
  const lost = 1 - e.hp / e.maxHp, want = Math.min(1, (e.fightT + 3) / T);
  const corr = Math.pow(clamp(want / Math.max(lost, 0.01), 0.25, 4), 2);
  let k = need / Math.max(e.rawR, 1e-3) * corr;
  const top = 4 + 4 * clamp(e.fightT / T - 1, 0, 1);   // совсем затянувшийся бой: до ×8 к двойному времени
  if (k > 1) k = 1 + (Math.min(top, k) - 1) * clamp((e.fightT / T - 0.3) / 0.7, 0, 1);
  return clamp(k, lo, top);
}

const CAMPAIGN_TACTICS = {
  crater: { label: 'ОБСТРЕЛ', hint: 'Выйдите из круга' },
  rail: { label: 'ПРОЧЕРК', hint: 'Уходите поперёк полосы' },
  ring: { label: 'КОЛЬЦО', hint: 'Измените дистанцию до босса' },
  cross: { label: 'ПЕРЕКРЁСТНЫЕ ЛУЧИ', hint: 'Уйдите в диагональный просвет' },
  reinforcements: { label: 'ПОДКРЕПЛЕНИЕ', hint: 'Машины выйдут у меток' },
};
const CAMPAIGN_TACTIC_WINDUP = 1.18, CAMPAIGN_TACTIC_IMPACT = 0.23;
const CAMPAIGN_SUPPORT = { rust: 'tank', cryo: 'charger', neon: 'gunner', orbit: 'shielder', hive: 'splitter' };

function campaignBossCue(e) {
  const attack = e.campaignAttack;
  if (!attack || attack.recovering || !e.alive || e.inv || e.phaseT > 0) return null;
  if (attack.profile) {
    const cue = attack.profile.cue?.(e, attack) ?? attack.profile;
    return { label: cue.label + (attack.beats.length > 1 ? ` ${attack.index + 1}/${attack.beats.length}` : ''),
      hint: cue.hint, tone: attack.fired ? 'active' : 'warning' };
  }
  return { ...CAMPAIGN_TACTICS[attack.kind], tone: attack.fired ? 'active' : 'warning' };
}

function campaignSignature(e, profile) {
  const boss = { x: e.x, y: e.y, r: e.r }, player = { x: P.x, y: P.y, r: P.r };
  const heading = Math.atan2(player.y - boss.y, player.x - boss.x);
  const dx = Math.cos(heading), dy = Math.sin(heading);
  const point = (anchor, along, side) => {
    const origin = anchor === 'boss' ? boss : anchor === 'player' ? player : anchor;
    return { x: origin.x + dx * along - dy * side, y: origin.y + dy * along + dx * side };
  };
  let supportBudget = 5 - (e.campaignSupport || []).filter(unit => unit.alive).length;
  const beats = profile.plan({
    boss, player, heading, distance: Math.hypot(player.x - boss.x, player.y - boss.y), phase: e.phase || 1,
    shielded: !!e.ai.waitingForShield, nodes: (e.nodes || []).filter(node => node.alive),
    circle: (anchor, along, side, r) => ({ ...point(anchor, along, side), r, kind: 'circle' }),
    lane: (anchor, along, side, turn, len, w) => ({ ...point(anchor, along, side), ang: heading + turn, len, w, kind: 'lane' }),
    band: (anchor, along, side, r, half) => ({ ...point(anchor, along, side), r: r + half, inner: Math.max(0, r - half), kind: 'band' }),
    safe: (anchor, along, side, r) => ({ ...point(anchor, along, side), r, kind: 'safe' }),
    beacon(anchor, along, side, tid, ai) {
      const marker = { ...point(anchor, along, side), r: 19, tid, ai, kind: 'beacon' };
      collideStructures(marker, marker.r + 10);
      return marker;
    },
  }).map(beat => beat.filter(shape => shape.kind !== 'beacon' || supportBudget-- > 0)).filter(beat => beat.length);
  if (!beats.length) return null;
  return { kind: 'signature', profile, heading, beats, shapes: beats[0], index: 0, t: 0, dur: profile.warning, fired: false, recovering: false };
}

function campaignFootwork(e) {
  const stance = e.campaignEncounter?.stance;
  if (!stance) return;
  const { range, orbit = 0, speed = 1 } = typeof stance === 'function' ? stance(e.phase || 1) : stance;
  const dx = P.x - e.x, dy = P.y - e.y, distance = Math.hypot(dx, dy) || 1;
  const forward = range === undefined ? 1 : clamp((distance - range) / 62, -0.75, 1);
  const across = orbit * (1 - 0.72 * Math.max(0, forward));
  const step = e.spd * speed * (e.enraged ? 1.15 : 1) / (distance * Math.max(1, Math.hypot(forward, across)));
  e.vx = (dx * forward - dy * across) * step;
  e.vy = (dy * forward + dx * across) * step;
}

function makeCampaignAttack(e, kind) {
  const aim = Math.atan2(P.y - e.y, P.x - e.x);
  const distance = Math.hypot(P.x - e.x, P.y - e.y);
  const attack = { kind, t: 0, dur: CAMPAIGN_TACTIC_WINDUP, fired: false, shapes: [] };
  if (kind === 'crater') attack.shapes = [{ x: P.x, y: P.y, r: 64 }];
  else if (kind === 'rail') attack.shapes = [{ x: e.x, y: e.y, ang: aim, len: distance + 156, w: 60 }];
  else if (kind === 'ring') {
    const r = Math.max(e.r + P.r + 47, distance);
    attack.shapes = [{ x: e.x, y: e.y, r: r + 23, inner: r - 23 }];
  } else if (kind === 'cross') {
    attack.shapes = [aim, aim + Math.PI / 2].map(ang => ({
      x: P.x - Math.cos(ang) * 112, y: P.y - Math.sin(ang) * 112, ang, len: 224, w: 46,
    }));
  } else if (kind === 'reinforcements') {
    const tid = e.campaignEncounter.reinforcement || CAMPAIGN_SUPPORT[G.sector.id] || 'bug';
    attack.reinforcement = ENEMIES[tid] ? tid : 'bug';
    attack.shapes = [-1, 1].map(side => {
      const ang = aim + side * 0.92;
      const beacon = { x: P.x + Math.cos(ang) * 116, y: P.y + Math.sin(ang) * 116, ang, r: 17 };
      collideStructures(beacon, beacon.r + 10);
      return beacon;
    });
  }
  return attack;
}

function campaignShapeContains(shape, x, y) {
  if (shape.len) return inLine(x, y, shape.x, shape.y, shape.ang, shape.len, shape.w, 0);
  const dd = d2(x, y, shape.x, shape.y);
  return dd < shape.r ** 2 && (shape.inner === undefined || dd >= shape.inner ** 2);
}

function campaignAttackContains(attack, x, y) {
  if (attack.shapes.some(shape => shape.kind === 'safe' && campaignShapeContains(shape, x, y))) return false;
  return attack.shapes.some(shape => shape.kind !== 'beacon' && shape.kind !== 'safe' && shape.hits !== false
    && (!shape.node || shape.node.alive) && campaignShapeContains(shape, x, y));
}

function campaignPullPlayer(x, y, distance) {
  if (G.state !== 'play' || P.hp <= 0 || P.dash.t > 0 || P.od.active || P.split) return;
  const dx = x - P.x, dy = y - P.y, d = Math.hypot(dx, dy);
  if (d < 0.01) return;
  const step = Math.min(d, distance) / d;
  moveCampaignActor(P, P.x + dx * step, P.y + dy * step, P.r * 0.7);
}

function moveCampaignBoss(e, x, y) {
  return moveCampaignActor(e, x, y, e.r);
}

function moveCampaignActor(actor, x, y, radius) {
  const shutter = G.sectorRoute?.hazard.closedZone;
  if (!BLD_LIST.length && !shutter) { actor.x = x; actor.y = y; return true; }
  const startX = actor.x, startY = actor.y, dx = x - startX, dy = y - startY;
  const steps = Math.ceil(Math.hypot(dx, dy) / 5);
  if (!steps) return true;
  const overlap = (px, py) => {
    const spot = { x: px, y: py };
    collideStructures(spot, radius);
    if (shutter) pushOut(spot, radius, shutter);
    return Math.hypot(spot.x - px, spot.y - py);
  };
  // Base AI can leave a boss partly in a prop. Allow it to move out, then
  // keep every subsequent step on the near side of any other solid object.
  let depth = overlap(startX, startY);
  for (let i = 1; i <= steps; i++) {
    const nextX = startX + dx * i / steps, nextY = startY + dy * i / steps;
    const nextDepth = overlap(nextX, nextY);
    if (nextDepth > 1e-5 && nextDepth >= depth - 1e-5) return false;
    actor.x = nextX; actor.y = nextY;
    depth = nextDepth;
  }
  return true;
}

function resolveCampaignPanel(shape) {
  const dx = Math.cos(shape.ang), dy = Math.sin(shape.ang);
  const x = P.x - shape.x, y = P.y - shape.y;
  const local = { x: x * dx + y * dy, y: y * dx - x * dy };
  if (!pushOut(local, P.r * 0.7, { x: shape.len / 2, y: 0, hw: shape.len / 2, hd: shape.w / 2 })) return;
  P.x = shape.x + local.x * dx - local.y * dy;
  P.y = shape.y + local.x * dy + local.y * dx;
  collideStructures(P, P.r * 0.7);
}

function updateCampaignFields(e, dt, frozen) {
  const fields = e.campaignFields;
  if (!fields?.length) return;
  for (let i = fields.length - 1; i >= 0; i--) {
    const field = fields[i], { shape, solid, slow, harm, force } = field;
    if (!frozen) field.left -= dt;
    if (field.left <= 0 || (shape.node && !shape.node.alive)) { removeAt(fields, i); continue; }
    if (solid && shape.len) resolveCampaignPanel(shape);
    if (frozen) continue;
    field.hitIn = Math.max(0, field.hitIn - dt);
    if (P.dash.t > 0 || P.od.active || P.split || !campaignShapeContains(shape, P.x, P.y)) continue;
    if (slow && !hasBranch('legs', 'C')) P.slowT = Math.max(P.slowT || 0, slow);
    if (force) campaignPullPlayer(shape.x + Math.cos(shape.ang || 0) * (shape.len || 0) / 2,
      shape.y + Math.sin(shape.ang || 0) * (shape.len || 0) / 2, force * dt);
    if (harm && field.hitIn <= 0) {
      hurtPlayer(e.dmg * harm, null);
      field.hitIn = 0.65;
    }
  }
}

function campaignValue(value, e, attack) {
  return typeof value === 'function' ? value(e, attack) : value;
}

function releaseCampaignAttack(e, attack) {
  if (attack.profile) {
    const profile = attack.profile;
    const support = (e.campaignSupport || []).filter(unit => unit.alive);
    for (const shape of attack.shapes) {
      if (shape.node && !shape.node.alive) continue;
      if (shape.field) {
        const fields = e.campaignFields ??= [];
        fields.push({ ...shape.field, shape, left: shape.field.time, hitIn: 0.45, color: shape.field.color ?? profile.accent });
      }
      if (shape.kind !== 'beacon' || support.length >= 5 || !ENEMIES[shape.tid]) continue;
      const ai = shape.tid === 'egg' ? { ...shape.ai, owner: e } : shape.ai ? { ...shape.ai } : undefined;
      support.push(spawnEnemy(shape.tid, shape.x, shape.y, { noVar: true, ai }));
    }
    e.campaignSupport = support;
    const damage = campaignValue(profile.damageScale, e, attack) ?? 0.92;
    if (damage > 0 && campaignAttackContains(attack, P.x, P.y)) {
      const before = G.dmgTaken || 0;
      hurtPlayer(e.dmg * damage, null);
      if (P.hp > 0 && (G.dmgTaken || 0) > before) profile.onHit?.(e, attack);
    }
    if (e.alive && G.state === 'play') profile.onBeat?.(e, attack);
    AUDIO.sfx(attack.shapes.some(shape => shape.kind === 'lane') ? 'rail' : 'thump');
    return;
  }
  if (attack.kind === 'reinforcements') {
    e.campaignSupport = [];
    for (const shape of attack.shapes) {
      FX.ring(shape.x, shape.y, 5, 32, 0.35, '#8fedff', 2);
      for (const side of [-1, 1]) {
        const x = shape.x - Math.sin(shape.ang) * side * 12;
        const y = shape.y + Math.cos(shape.ang) * side * 12;
        e.campaignSupport.push(spawnEnemy(attack.reinforcement, x, y, { noVar: true }));
      }
    }
    AUDIO.sfx('thump');
    return;
  }
  if (campaignAttackContains(attack, P.x, P.y)) hurtPlayer(e.dmg * 0.92, null);
  AUDIO.sfx(attack.kind === 'rail' || attack.kind === 'cross' ? 'rail' : 'thump');
}

function updateCampaignTactic(e, dt, frozen) {
  const kind = e.campaignEncounter?.tactic, profile = e.campaignEncounter?.signature;
  if (profile === false || (!profile && !CAMPAIGN_TACTICS[kind]) || G.state !== 'play') return false;
  const shielded = e.bid === 'core' && e.ai.waitingForShield;
  if (e.inv || e.phaseT > 0 || (e.bid === 'core' && coreHealthPhase(e) !== e.ai.ph)
    || (shielded && (!profile?.duringShield || !e.nodes?.some(node => node.alive)))) {
    e.campaignAttack = null;
    return false;
  }
  const attack = e.campaignAttack;
  if (attack) {
    e.vx = e.vy = e.kbx = e.kby = 0;
    if (frozen) return true;
    attack.t += dt;
    if (attack.recovering) {
      if (attack.t >= (attack.opening?.time ?? attack.profile.recovery)) e.campaignAttack = null;
      return true;
    }
    attack.profile?.motion?.(e, attack, dt);
    if (!attack.fired && attack.t + 1e-8 >= attack.dur) {
      attack.fired = true;
      releaseCampaignAttack(e, attack);
    }
    if (attack.t + 1e-8 >= attack.dur + (attack.profile?.activeTime ?? CAMPAIGN_TACTIC_IMPACT)) {
      if (!attack.profile) e.campaignAttack = null;
      else if (attack.index + 1 < attack.beats.length) {
        attack.index++;
        attack.shapes = attack.beats[attack.index];
        attack.dur = attack.profile.interval;
        attack.t = 0;
        attack.fired = false;
      } else if (shielded) e.campaignAttack = null;
      else {
        const profile = attack.profile;
        profile.onRecover?.(e, attack);
        attack.opening = {
          time: campaignValue(profile.recovery, e, attack),
          label: campaignValue(profile.openingLabel, e, attack) ?? CAMPAIGN_SIGNATURE_OPENING.label,
          damage: campaignValue(profile.openingDamage, e, attack) ?? CAMPAIGN_SIGNATURE_OPENING.damage,
        };
        attack.t = 0;
        attack.recovering = true;
        AUDIO.sfx('clank');
      }
    }
    return true;
  }
  if (frozen) return false;
  e.campaignTacticCd = Math.max(0, (e.campaignTacticCd ?? 1) - dt);
  if (e.campaignTacticCd > 1e-8 || e.ai.s !== 'walk' || d2(e.x, e.y, P.x, P.y) > 320 ** 2) return false;
  if (!profile && kind === 'reinforcements' && e.campaignSupport?.some(unit => unit.alive)) return false;
  e.campaignTacticCd = profile?.cooldown ?? 10.5;
  e.campaignAttack = profile ? campaignSignature(e, profile) : makeCampaignAttack(e, kind);
  if (!e.campaignAttack) return false;
  e.vx = e.vy = e.kbx = e.kby = 0;
  AUDIO.sfx('charge');
  return true;
}

function warnCircle(x, y, r, dur, fn, owner) { G.warns.push({ kind: 'c', x, y, r, t: 0, dur, fn, owner }); }
function warnLine(x, y, ang, len, w, dur, fn, follow, pauseOnFreeze = false) {
  G.warns.push({ kind: 'l', x, y, ang, len, w, t: 0, dur, fn, follow, pauseOnFreeze });
}
function updateWarns(dt) {
  for (let i = G.warns.length - 1; i >= 0; i--) {
    const w = G.warns[i];
    if (w.pauseOnFreeze && G.freezeT > 0) continue;
    w.t += dt;
    if (w.follow) { w.x = w.follow.x; w.y = w.follow.y; }
    if (w.t >= w.dur) { if (w.fn) w.fn(w); removeAt(G.warns, i); }
  }
}
function inLine(px, py, x, y, ang, len, w, padding = P.r * 0.6) {
  const dx = Math.cos(ang), dy = Math.sin(ang), ex = px - x, ey = py - y, t = ex * dx + ey * dy;
  if (t < 0 || t > len) return false;
  const qx = ex - dx * t, qy = ey - dy * t;
  return qx * qx + qy * qy < (w / 2 + padding) ** 2;
}
function radial(e, n, spd, dmg, off, col) { for (let i = 0; i < n; i++) eBullet(e.x, e.y, off + i * TAU / n, spd, dmg, { col: col || '#ffd23f', r: 6 }); }

function launchHiveDrone(e, index) {
  const bay = [0, 3, 1, 4, 2, 5][index], angle = (e.rot || 0) + bay * TAU / 6;
  const sc = bossSc(e), radius = HIVE_HATCH.radius * sc;
  const dx = -Math.cos(angle), dy = Math.sin(angle);
  const x = e.x + radius * dx, y = e.y + radius * dy;
  const drone = spawnEnemy('wingdrone', x, y, { ai: { cd: 0.9 + index * 0.14 } });
  drone.t = 0.4;
  drone.ang = Math.atan2(dy, dx);
  drone.kbx = dx * 180;
  drone.kby = dy * 180;

  const pitch = VIEW_PITCH[enemyView()];
  const lift = (hiveHeight(G.time) + HIVE_HATCH.mouth - BOSS_ZC.hive) * sc;
  const bayY = e.y + upY(radius * dy * Math.sin(pitch) - lift * Math.cos(pitch));
  FX.sparks(x, bayY, 3, '#ffd27e', 95, Math.atan2(dy * Math.sin(pitch), dx), 0.55, 0.22);
  AUDIO.sfx('thump');
}

function wardenCharge(e) {
  const a = e.ai, phase = e.phase || 1;
  const ang = a.aim + a.direction * WARDEN_PULSE.offsets[phase - 1][a.pulse];
  const reach = WARDEN_PULSE.port * bossSc(e);
  const dx = Math.cos(ang), dy = Math.sin(ang);
  a.s = 'charge';
  a.t = a.chargeDuration = WARDEN_PULSE.windup[phase - 1];
  a.ang = ang;
  const lane = {
    kind: 'l', owner: e, pauseOnFreeze: true, x: e.x + dx * reach, y: e.y + dy * reach,
    ang, len: WARDEN_PULSE.length, w: WARDEN_PULSE.width, t: 0, dur: a.t,
    fn(w) {
      if (!e.alive || e.inv || e.phaseT > 0 || a.s !== 'charge' || (e.phase || 1) !== bossHealthPhase(e)) return;
      a.s = 'impact';
      a.t = WARDEN_PULSE.impact;
      // Each shot uses the same locked rectangle the player saw during its charge.
      if (inLine(P.x, P.y, w.x, w.y, w.ang, w.len, w.w, 0)) hurtPlayer(e.dmg * 1.2, null);
      FX.beam(w.x, w.y, w.x + dx * w.len, w.y + dy * w.len, w.w * 0.37, a.t, BOSSES[e.bid].color);
      AUDIO.sfx('rail');
    },
  };
  G.warns.push(lane);
  AUDIO.sfx('charge');
}

function sluiceCharge(e) {
  const a = e.ai, phase = e.phase || 1, stage = phase - 1;
  const ang = a.aim + a.direction * (a.second ? -0.4 : phase === 3 ? 0.4 : 0.32);
  const sc = bossSc(e), portOffset = SLUICE_FLOW.portX * sc, reach = SLUICE_FLOW.portY * sc;
  const warning = SLUICE_FLOW.warning[stage], pulses = phase === 3 ? 3 : 2;
  a.ang = ang;
  a.s = 'sluicing';
  a.flow = {
    kind: 'sluice', owner: e, pauseOnFreeze: true,
    x: e.x + Math.cos(ang) * reach, y: e.y + Math.sin(ang) * reach, ang,
    length: SLUICE_FLOW.length, width: portOffset * 2 - SLUICE_FLOW.gaps[stage], portOffset,
    t: 0, warning, pulses, nextPulse: 0,
    dur: warning + (pulses - 1) * SLUICE_FLOW.pulseInterval + SLUICE_FLOW.tail[stage],
  };
  e.vx = e.vy = e.kbx = e.kby = 0;
  G.warns.push(a.flow);
  AUDIO.sfx('charge');
}

function sluicePulse(e, flow) {
  AUDIO.sfx('thump');
  const dx = Math.cos(flow.ang), dy = Math.sin(flow.ang);
  const x = P.x - flow.x, y = P.y - flow.y;
  const forwards = x * dx + y * dy, cross = y * dx - x * dy;
  // The same two rectangles are used for the floor markings and the hit test.
  if (forwards < 0 || forwards > flow.length || Math.abs(Math.abs(cross) - flow.portOffset) >= flow.width / 2) return;
  const push = 18 * stabilizerCurrentScale(), hp = P.hp;
  hurtPlayer(e.dmg * 0.72, null);
  if (P.hp > 0 && P.hp < hp) {
    P.x += dx * push;
    P.y += dy * push;
    collideStructures(P, P.r * 0.7);
  }
}

function dockkeeperShutters(e) {
  const { gates, s, t } = e.ai;
  if (!gates || !e.alive || e.inv || e.phaseT > 0) return null;
  return gates.zones.map((zone, i) => ({
    ...zone,
    state: i !== gates.index ? 'open' : s === 'gateClosed' ? 'closed' : 'warning',
    progress: i === gates.index && s === 'gateWarning' ? clamp(1 - t / gates.warning, 0, 1) : 0,
  }));
}

function dockkeeperWarn(e) {
  const a = e.ai;
  a.s = 'gateWarning';
  a.t = a.gates.warning;
  AUDIO.sfx('charge');
}

function bossOpening(e) {
  if (!e.boss || !e.alive || e.inv || e.phaseT > 0) return null;
  if (e.campaignAttack?.recovering) return e.campaignAttack.opening ?? CAMPAIGN_SIGNATURE_OPENING;
  const opening = BOSSES[e.bid]?.opening;
  if (!opening || e.ai.s !== opening.state) return null;
  return e.ai.openingLabel ? { ...opening, label: e.ai.openingLabel } : opening;
}

const CAMPAIGN_SIGNATURE_OPENING = { label: 'ПРИВОД ОТКРЫТ', damage: 1.24 };

function campaignBossGuard(e) {
  const attack = e.campaignAttack;
  return attack && !attack.recovering ? attack.profile?.guard : null;
}

function hammerChargeZone(e) {
  const plan = e.ai.charge;
  return { x: e.x, y: e.y, ang: e.ai.ang, len: plan.len - plan.travel, w: plan.radius * 2 };
}
function hammerWallLimit(e, dx, dy, length) {
  const ox = e.x, oy = e.y, tx = ox + dx * length, ty = oy + dy * length;
  const loX = Math.min(ox, tx) - e.r, hiX = Math.max(ox, tx) + e.r;
  const loY = Math.min(oy, ty) - e.r, hiY = Math.max(oy, ty) + e.r;
  const blockers = [];
  for (const b of BLD_LIST) {
    if (b.x + b.ex < loX || b.x - b.ex > hiX || b.y + b.ey < loY || b.y - b.ey > hiY) continue;
    for (const shape of b.cols) {
      const overlap = pushOut({ x: ox, y: oy }, e.r, shape);
      if (!overlap) blockers.push(shape);
      else if (dx * overlap.nx + dy * overlap.ny < 0) return 0;
      // Permit a boss whose approach already overlaps a prop to step out of it.
    }
  }
  if (!blockers.length) return length;
  const blocked = distance => blockers.some(shape => pushOut({ x: ox + dx * distance, y: oy + dy * distance }, e.r, shape));
  for (let distance = 0; distance < length;) {
    let lo = distance, hi = Math.min(length, distance + 4);
    distance = hi;
    if (!blocked(hi)) continue;
    // Refine the braked pose at the first contact, reusing the floor collision footprint.
    for (let i = 0; i < 10; i++) {
      const m = (lo + hi) / 2;
      if (blocked(m)) hi = m; else lo = m;
    }
    return lo;
  }
  return length;
}
function windUpHammerCharge(e, time) {
  const a = e.ai;
  e.vx = e.vy = 0;
  a.s = 'wind'; a.t = a.windDuration = time; a.ang = Math.atan2(P.y - e.y, P.x - e.x);
  const dx = Math.cos(a.ang), dy = Math.sin(a.ang);
  const speed = HAMMER_CHARGE.speed * (e.enraged ? HAMMER_CHARGE.enragedSpeed : 1);
  const range = speed * HAMMER_CHARGE.duration;
  const len = hammerWallLimit(e, dx, dy, range);
  a.charge = { dx, dy, speed, len, radius: e.r + P.r - 3, travel: 0, trail: 0, braked: len < range };
  a.recoverFromSlam = false;
  warnLine(e.x, e.y, a.ang, len, a.charge.radius * 2, time, null, e, true);
  AUDIO.sfx('charge');
}

function advanceHammerCharge(e, dt) {
  const a = e.ai, plan = a.charge;
  const distance = Math.min(plan.len - plan.travel, plan.speed * dt);
  if (distance > 0) {
    const along = clamp((P.x - e.x) * plan.dx + (P.y - e.y) * plan.dy, 0, distance);
    if (d2(P.x, P.y, e.x + plan.dx * along, e.y + plan.dy * along) < plan.radius ** 2) hurtPlayer(e.dmg, e);
    e.x += plan.dx * distance; e.y += plan.dy * distance;
    plan.travel += distance;
    e.vx = plan.dx * plan.speed; e.vy = plan.dy * plan.speed;
    if (e.phase >= 3 && plan.travel >= plan.trail) {
      plan.trail = plan.travel + 34;
      const cold = hammerIsCold(e);
      eBullet(e.x, e.y, 0, 0, e.dmg * 0.35, {
        kind: 'fire', hammerTrail: true, r: 12, life: 1.7, col: hammerAccent(e), frost: cold ? 0.7 : 0,
      });
    }
  }
  if (plan.travel + 1e-8 < plan.len || !e.alive || G.state !== 'play') return;
  FX.addShake(4);
  if (plan.braked) brakeHammerCharge(e);
  else if (--a.chain > 0) windUpHammerCharge(e, 0.78);
  else openAfterAttack(e);
}

function brakeHammerCharge(e, fromPress = false) {
  const { dx, dy } = e.ai.charge;
  FX.sparks(e.x + dx * e.r, e.y + dy * e.r, 6, hammerAccent(e), 170);
  e.ai.chain = 0;
  openAfterAttack(e, 2.05, fromPress ? 'ПРЕСС СОРВАЛ ТАРАН' : undefined);
}

const HAMMER_SLAM = { warning: 1.04, interval: 0.24, impact: 0.20, side: 21, reach: 14.06, floorBias: 42, gap: 91 };
const HAMMER_SUMMON = 0.72;
const hammerIsCold = e => e.campaignEncounter?.tactic === 'ring';
const hammerAccent = e => hammerIsCold(e) ? '#91e6ff' : '#ffae63';
function windUpHammerSlam(e, phase) {
  const { warning, interval, impact, side, reach, floorBias, gap } = HAMMER_SLAM;
  const a = e.ai, ang = Math.atan2(P.y - e.y, P.x - e.x);
  const dx = Math.cos(ang), dy = Math.sin(ang), scale = bossSc(e);
  const x = e.x + (dx * reach - dy * side) * scale;
  const y = e.y + (dy * reach + dx * side) * scale + floorBias;
  a.s = 'slam'; a.t = warning; a.ang = ang; a.slamClock = 0;
  a.craters = Array.from({ length: phase }, (_, index) => {
    const delay = warning + index * interval;
    return { kind: 'hammerSlam', owner: e, pauseOnFreeze: true, x: x + dx * gap * index,
      y: y + dy * gap * index, r: index ? 52 : 64, t: 0, warning: delay, dur: delay + impact, index, fired: false };
  });
  G.warns.push(...a.craters);
  e.vx = e.vy = 0;
  AUDIO.sfx('charge');
}

function advanceHammerSlam(e, dt) {
  const a = e.ai;
  a.slamClock += dt;
  for (const w of a.craters) {
    if (w.fired || a.slamClock + 1e-8 < w.warning) continue;
    w.fired = true;
    a.s = 'slamImpact';
    // A ground fracture, with the original footprint reserved for damage and its border.
    FX.ering(w.x, w.y, w.r * 0.22, w.r, HAMMER_SLAM.impact, hammerAccent(e), 2.6);
    if (!reduceGameMotion()) FX.shards(w.x, w.y, w.index ? 5 : 8, hammerAccent(e), w.r * 1.6);
    AUDIO.sfx(w.index ? 'thump' : 'boom');
    if (!w.index) FX.addShake(5);
    if (d2(w.x, w.y, P.x, P.y) < w.r ** 2) hurtPlayer(e.dmg * (w.index ? 0.84 : 1.42), null);
  }
  if (a.slamClock + 1e-8 >= a.craters.at(-1).dur) {
    a.recoverFromSlam = true;
    openAfterAttack(e, 1.23);
  }
}

function windUpHammerSummon(e, phase) {
  const a = e.ai;
  a.ang = Math.atan2(P.y - e.y, P.x - e.x);
  a.s = 'summon'; a.t = HAMMER_SUMMON;
  e.vx = e.vy = 0;
  a.bays = [-1, 1].map(side => {
    const angle = a.ang + side * 1.82;
    const mark = { x: e.x + Math.cos(angle) * 70, y: e.y + Math.sin(angle) * 70, r: 19 };
    collideStructures(mark, mark.r + 10);
    G.warns.push({ kind: 'hammerBay', owner: e, pauseOnFreeze: true, ...mark, t: 0, dur: HAMMER_SUMMON });
    return mark;
  });
  a.summonPhase = phase;
  AUDIO.sfx('clank');
}
function releaseHammerSummon(e) {
  for (const mark of e.ai.bays) {
    FX.hexRing(mark.x, mark.y, 5, mark.r, 0.30, hammerAccent(e), 1.5);
    for (const side of [-1, 1]) spawnEnemy('bug', mark.x + side * 9, mark.y, { noVar: true });
    if (e.ai.summonPhase >= 2) spawnEnemy(hammerIsCold(e) ? 'charger' : 'kami', mark.x, mark.y + 8, { noVar: true });
  }
  e.ai.s = 'walk';
  AUDIO.sfx('thump');
}

const HIVE_RUSH = { wind: 0.8, duration: 0.75, speed: 330 };
const HIVE_VOLLEY = { warning: 0.58, interval: 0.5, count: [18, 24, 30] };
const HIVE_SPIRAL_WARNING = 0.62;
function hiveChargeZone(e) {
  const remaining = e.ai.s === 'dash' ? e.ai.t : HIVE_RUSH.duration;
  const ticks = Math.max(0, Math.ceil(remaining / STEP));
  return { x: e.x, y: e.y, ang: e.ai.ang, len: ticks * STEP * HIVE_RUSH.speed, w: 2 * (e.r + P.r - 3) };
}

function windUpHiveCharge(e) {
  const a = e.ai;
  a.s = 'windd'; a.t = HIVE_RUSH.wind; a.ang = Math.atan2(P.y - e.y, P.x - e.x);
  e.vx = e.vy = 0;
  const { x, y, ang, len, w } = hiveChargeZone(e);
  warnLine(x, y, ang, len, w, a.t, null, e, true);
}

const BOSS_AI = {
  // МОЛОТ: таран, раскрытие люков, удар с расходящейся по меткам трещиной.
  hammer(e, dt, frozen) {
    const a = e.ai, ph = e.phase || 1;
    if (frozen) { e.vx = e.vy = 0; return; }
    if (a.s === 'charge') return;
    a.t -= dt;
    if (a.s === 'recover') {
      e.vx = e.vy = 0;
      if (a.t <= 0) a.s = 'walk';
      return;
    }
    a.cd -= dt;
    if (a.s === 'walk') {
      steer(e, P.x, P.y, e.enraged ? 1.2 : 1);
      if (a.cd <= 0) {
        a.k = (a.k + 1) % 3;
        if (a.k === 0) windUpHammerSlam(e, ph);
        else if (a.k === 1) { a.chain = ph >= 2 ? 2 : 1; windUpHammerCharge(e, 0.96); }
        else windUpHammerSummon(e, ph);
        a.cd = 3.6 * bossK(e);
      }
    } else if (a.s === 'slam' || a.s === 'slamImpact') {
      e.vx = e.vy = 0;
      advanceHammerSlam(e, dt);
    } else if (a.s === 'summon') {
      e.vx = e.vy = 0;
      if (a.t <= 0) releaseHammerSummon(e);
    } else if (a.s === 'wind') {
      e.vx = e.vy = 0;
      if (a.t <= 1e-8) { a.s = 'charge'; AUDIO.sfx('dash'); }
    }
  },
  // УЛЕЙ: чередует спираль, раскрытие сот, окружение и радиальные залпы.
  hive(e, dt, frozen) {
    const a = e.ai, ph = e.phase || 1;
    const hatches = a.s === 'unseal' || a.s === 'launch' || a.s === 'seal';
    if (frozen) { e.vx = e.vy = 0; return; }
    a.t -= dt;
    a.flare = Math.max(0, (a.flare || 0) - dt * 3);
    if (hatches) {
      e.vx = e.vy = 0;
      if (a.s === 'unseal' && a.t <= 0) {
        a.s = 'launch';
        a.t = BOSSES.hive.opening.time;
        AUDIO.sfx('clank');
      } else if (a.s === 'launch') {
        const elapsed = BOSSES.hive.opening.time - a.t;
        while (a.launched < 3 + ph && elapsed >= HIVE_HATCH.first + a.launched * HIVE_HATCH.interval) {
          launchHiveDrone(e, a.launched++);
        }
        if (a.t <= 0) { a.s = 'seal'; a.t = HIVE_HATCH.seal; }
      } else if (a.s === 'seal' && a.t <= 0) a.s = 'walk';
      return;
    }
    a.cd -= dt;
    e.rot = (e.rot || 0) + dt * (a.s === 'spiral' ? 2.2 : a.s === 'dash' ? 4 : 0.6);
    if (a.s === 'spiralWind') {
      e.vx = e.vy = 0;
      if (a.t <= 0) { a.s = 'spiral'; a.t = 2.6; a.sp = 0; }
      return;
    }
    if (a.s === 'volleyWind' || a.s === 'volley') {
      e.vx = e.vy = 0;
      if (a.t <= 0) {
        radial(e, HIVE_VOLLEY.count[ph - 1], 150, e.dmg * 0.7, a.volleyAngle);
        a.flare = 1;
        if (a.s === 'volleyWind') {
          a.s = 'volley'; a.t = HIVE_VOLLEY.interval; a.volleyAngle = gameRand(0, TAU);
        } else a.s = 'walk';
      }
      return;
    }
    if (a.s === 'dash') {
      e.vx = Math.cos(a.ang) * HIVE_RUSH.speed; e.vy = Math.sin(a.ang) * HIVE_RUSH.speed;
      if (Math.random() < 0.6) FX.dot(e.x, e.y, 0, 0, 0.3, e.r, '#ffd23f', 0);
      if (a.t <= 0) { a.s = 'walk'; a.flare = 1; radial(e, 16, 150, e.dmg * 0.6, gameRand(0, TAU)); FX.addShake(5); }
      return;
    }
    if (a.s === 'windd') {
      e.vx = e.vy = 0;
      if (a.t <= 0) { a.s = 'dash'; a.t = HIVE_RUSH.duration; AUDIO.sfx('dash'); }
      return;
    }
    const d = Math.sqrt(d2(e.x, e.y, P.x, P.y));
    // парит на средней дистанции, но подпускает ближе — ближнему бою тоже есть что делать
    if (d > 200) steer(e, P.x, P.y, 1); else if (d < 115) steer(e, P.x, P.y, -0.5); else { e.vx *= 0.95; e.vy *= 0.95; }
    if (a.s === 'spiral') {
      a.sp = (a.sp || 0) - dt;
      if (a.sp <= 0) {
        a.sp = ph >= 3 ? 0.075 : 0.09; a.ang = (a.ang || 0) + 0.45;
        const arms = ph >= 2 ? 3 : 2;
        for (let k = 0; k < arms; k++) eBullet(e.x, e.y, a.ang + k * TAU / arms, 140, e.dmg * 0.7, { col: '#ffd23f', r: 6 });
      }
      if (a.t <= 0) a.s = 'walk';
      return;
    }
    if (a.cd <= 0) {
      a.k = (a.k + 1) % (ph >= 3 ? 5 : 4); a.cd = 3.2 * bossK(e);
      if (a.k === 0) { a.s = 'volleyWind'; a.t = HIVE_VOLLEY.warning; a.volleyAngle = gameRand(0, TAU); e.vx = e.vy = 0; }
      else if (a.k === 1) { a.s = 'spiralWind'; a.t = HIVE_SPIRAL_WARNING; e.vx = e.vy = 0; }
      else if (a.k === 2) {
        a.s = 'unseal';
        a.t = HIVE_HATCH.unseal;
        a.launched = 0;
        e.vx = e.vy = 0;
        AUDIO.sfx('charge');
      }
      else if (a.k === 3) { const R = 230; for (let i = 0; i < 14; i++) { const an = i * TAU / 14; spawnEnemy('bug', P.x + Math.cos(an) * R, P.y + Math.sin(an) * R); } }
      else windUpHiveCharge(e);
    }
  },
  // ЗМЕЙ: бросок. Фаза II — кислотный след; фаза III — быстрее и двойной бросок
  serpent(e, dt, frozen) {
    const a = e.ai, ph = e.phase || 1;
    a.t -= dt;
    if (a.s === 'jawOpen') {
      e.vx = e.vy = 0;
      if (a.t <= 0) a.s = 'walk';
      return;
    }
    a.cd -= dt;
    if (frozen) { e.vx = e.vy = 0; return; }
    if (a.ang === undefined) a.ang = Math.atan2(P.y - e.y, P.x - e.x);
    const boost = (ph >= 3 ? 1.3 : 1) * (e.enraged ? 1.15 : 1);
    let spd = e.spd * boost, turn = 1.6;
    if (a.s === 'wind') {
      spd = 30; turn = a.t > 0.26 ? 3 : 0;
      if (a.t <= 0) { a.s = 'lunge'; a.t = 1.1; spd = 300 * boost; turn = 0; AUDIO.sfx('dash'); }
    }
    else if (a.s === 'lunge') {
      spd = 300 * boost; turn = 0;
      if (ph >= 2) { a.trail = (a.trail || 0) - dt; if (a.trail <= 0) { a.trail = 0.07; eBullet(e.x, e.y, 0, 0, e.dmg * 0.35, { r: 14, life: 3, col: '#8dff6a', kind: 'fire' }); } }
      if (a.t <= 0) {
        if (ph >= 3 && !a.second) {
          a.second = true;
          serpentAim(e, 0.55, boost);
          spd = 30; turn = 3;
        } else {
          a.second = false; a.cd = 5 * bossK(e);
          openAfterAttack(e);
          return;
        }
      }
    }
    else if (a.cd <= 0 && d2(e.x, e.y, P.x, P.y) < 380 * 380) {
      serpentAim(e, 0.8, boost);
      spd = 30; turn = 3;
    }
    const target = Math.atan2(P.y - e.y, P.x - e.x) + Math.sin(e.t * 2.2) * 0.5;
    a.ang += clamp(angDiff(a.ang, target), -turn * dt, turn * dt);
    if (a.s === 'wind') {
      const lane = G.warns.find(w => w.follow === e);
      if (lane) lane.ang = a.ang;
    }
    e.vx = Math.cos(a.ang) * spd; e.vy = Math.sin(a.ang) * spd;
    if (a.s === 'lunge' && Math.random() < 0.6) FX.dot(e.x, e.y, 0, 0, 0.3, e.r, '#8dff6a', 0);
  },
  // ЖНЕЦ: кружит рядом, рывок насквозь, косы-бумеранги, вихрь клинков. Фаза II — косы возвращаются дважды; фаза III — призраки повторяют рывок
  reaper(e, dt, frozen) {
    const a = e.ai, ph = e.phase || 1;
    a.t -= dt;
    if (a.s === 'brake') {
      e.vx = e.vy = 0;
      if (a.t <= 0) a.s = 'walk';
      return;
    }
    a.cd -= dt;
    if (frozen) { e.vx = e.vy = 0; return; }
    const ang = Math.atan2(P.y - e.y, P.x - e.x);
    if (a.s === 'walk') {
      const d = Math.sqrt(d2(e.x, e.y, P.x, P.y)), k = d > 230 ? 1 : d < 150 ? -0.7 : 0, side = ang + Math.PI / 2 * (a.dir || 1);
      e.vx = (Math.cos(ang) * k + Math.cos(side) * 0.6) * e.spd; e.vy = (Math.sin(ang) * k + Math.sin(side) * 0.6) * e.spd;
      if (gameRandom() < dt * 0.5) a.dir = -(a.dir || 1);
      if (a.cd <= 0) {
        a.k = ((a.k || 0) + 1) % 3;
        if (a.k === 0) {
          a.s = 'wind'; a.t = 0.65; a.ang = ang; a.len = Math.min(560, d + 190);
          warnLine(e.x, e.y, a.ang, a.len, e.r * 1.4, 0.65, null, e);
          a.ghosts = ph >= 3 ? [-1, 1].map(s => ({ ox: -Math.sin(ang) * 95 * s, oy: Math.cos(ang) * 95 * s })) : null;
          if (a.ghosts) for (const g of a.ghosts) warnLine(e.x + g.ox, e.y + g.oy, ang, a.len, e.r * 1.2, 0.65, null, null);
        } else if (a.k === 1) {
          a.s = 'throw'; a.t = 0.5; AUDIO.sfx('swing');
          for (const s of [-1, 1]) G.ebullets.push({ kind: 'scythe', x: e.x, y: e.y, ox: e.x, oy: e.y, host: e, ang: ang + s * 0.25, side: s, u: 0, du: 1 / 1.4, loops: ph >= 2 ? 2 : 1, R: 300, r: 13, dmg: e.dmg * 0.8, life: 8, col: '#ff4fd8', vx: 0, vy: 0, rot: 0 });
        } else { a.s = 'whirl'; a.t = 2.2; a.sp = 0; AUDIO.sfx('swing'); }
        a.cd = 2.6 * bossK(e);
      }
    } else if (a.s === 'wind') {
      e.vx = e.vy = 0; const w = G.warns.find(x => x.follow === e); if (w) w.ang = a.ang;
      if (a.t <= 0) { a.s = 'dash'; a.t = a.len / 760; AUDIO.sfx('dash'); }
    } else if (a.s === 'dash') {
      e.vx = Math.cos(a.ang) * 760; e.vy = Math.sin(a.ang) * 760;
      if (a.ghosts) for (const g of a.ghosts) {
        g.x = e.x + g.ox; g.y = e.y + g.oy;
        if (d2(g.x, g.y, P.x, P.y) < (e.r + P.r) ** 2) hurtPlayer(e.dmg, null);
      }
      if (a.t <= 0) { a.s = 'walk'; a.ghosts = null; }
    } else if (a.s === 'throw') {
      e.vx *= 0.9; e.vy *= 0.9;
      if (a.t <= 0) {
        if (!(G.campaign && G.sector.id === 'neon')) a.s = 'walk';
        else if (!G.ebullets.some(bullet => bullet.kind === 'scythe' && bullet.host === e)) {
          a.cd = Math.max(0, 2.6 * bossK(e) - 0.5);
          openAfterAttack(e, 0.90, 'КОСЫ ВЕРНУЛИСЬ');
        }
      }
    }
    else if (a.s === 'whirl') {
      e.vx = Math.cos(ang) * e.spd * 0.45; e.vy = Math.sin(ang) * e.spd * 0.45;
      a.sp -= dt;
      if (a.sp <= 0) { a.sp = ph >= 3 ? 0.12 : ph >= 2 ? 0.15 : 0.2; a.wa = (a.wa || 0) + 0.7; for (let k = 0; k < 3; k++) eBullet(e.x, e.y, a.wa + k * TAU / 3, 170, e.dmg * 0.5, { col: '#ff4fd8', r: 6 }); }
      if (a.t <= 0) {
        a.brakeSpin = G.time * 14 % TAU;
        openAfterAttack(e);
      }
    }
  },
  // ПАУЧИХА: прыжок на игрока, паутина замедляет, кладки вылупляются. Фаза II — паутины и кладок больше; фаза III — прыжок за прыжком
  arachna(e, dt, frozen) {
    const a = e.ai, ph = e.phase || 1;
    a.t -= dt;
    if (a.s === 'grounded') {
      e.vx = e.vy = 0;
      if (a.t <= 0) a.s = 'walk';
      return;
    }
    a.cd -= dt;
    if (frozen) { e.vx = e.vy = 0; return; }
    if (a.s === 'walk') {
      steer(e, P.x, P.y, e.enraged ? 1.2 : 1);
      if (a.cd <= 0) {
        a.k = ((a.k || 0) + 1) % 3;
        if (a.k === 0) { a.leaps = ph >= 3 ? 3 : 1; arachnaAim(e); }
        else if (a.k === 1) {
          a.s = 'spit'; a.t = 0.8; AUDIO.sfx('flame');
          for (let i = 0; i < (ph >= 2 ? 5 : 3); i++) { const tx = P.x + gameRand(-120, 120), ty = P.y + gameRand(-120, 120); G.ebullets.push({ x: e.x, y: e.y, sx: e.x, sy: e.y, tx, ty, t: 0, dur: 0.9, vx: 0, vy: 0, r: 5, dmg: e.dmg * 0.4, life: 0.9, col: '#e8ffe0', kind: 'glob', web: true }); }
        } else {
          a.s = 'eggs'; a.t = 0.7;
          const n = ph >= 2 ? 6 : 4;
          for (let i = 0; i < n; i++) { const an = i * TAU / n + gameRand(-0.3, 0.3), dd = e.r * 1.6 + gameRand(0, 40); const g = spawnEnemy('egg', e.x + Math.cos(an) * dd, e.y + Math.sin(an) * dd); g.ai.h = ph >= 2 ? 1.6 : 2.4; }
          FX.ring(e.x, e.y, 10, e.r * 3, 0.4, '#c6ff3d', 3);
        }
        a.cd = 3.2 * bossK(e);
      }
    } else if (a.s === 'crouch') { e.vx = e.vy = 0; if (a.t <= 0) { a.s = 'leap'; a.t = 0.7; a.x0 = e.x; a.y0 = e.y; AUDIO.sfx('dash'); } }
    else if (a.s === 'leap') {
      const q = clamp(1 - a.t / 0.7, 0, 1);
      e.x = lerp(a.x0, a.tx, q); e.y = lerp(a.y0, a.ty, q); e.vx = e.vy = 0; e.leapH = Math.sin(Math.PI * q) * 95;
      if (a.t <= 0) {
        e.leapH = 0; FX.explosion(e.x, e.y, e.r * 2, '#c6ff3d', true); FX.addShake(10); AUDIO.sfx('boom', { big: true });
        if (d2(e.x, e.y, P.x, P.y) < (e.r * 2.1 + P.r * 0.5) ** 2) hurtPlayer(e.dmg * 1.4, null);
        if (ph >= 2) radial(e, 10, 120, e.dmg * 0.4, gameRand(0, TAU), '#c6ff3d');
        if (--a.leaps > 0) arachnaAim(e, 0.42); else openAfterAttack(e);
      }
    } else { e.vx *= 0.85; e.vy *= 0.85; if (a.t <= 0) a.s = 'walk'; }
  },
  // СТРАЖ РЕЛЕ. Блокирует одну линию за раз и открывает реле после серии.
  warden(e, dt, frozen) {
    const a = e.ai, phase = e.phase || 1;
    e.vx = e.vy = 0;
    if (frozen) return;
    if (a.s === 'walk') {
      a.cd -= dt;
      const distance = Math.hypot(P.x - e.x, P.y - e.y);
      if (distance > 94) steer(e, P.x, P.y, e.enraged ? 1.15 : 1);
      if (a.cd <= 0 && distance < WARDEN_PULSE.length * 0.81) {
        a.yaw = e.ang ?? Math.atan2(P.y - e.y, P.x - e.x);
        a.aim = Math.atan2(P.y - e.y, P.x - e.x);
        a.direction = ++a.k % 2 ? 1 : -1;
        a.pulse = 0;
        e.vx = e.vy = 0;
        wardenCharge(e);
      }
      return;
    }
    a.t = Math.max(0, a.t - dt);
    if (a.t > 0) return;
    if (a.s === 'impact') {
      if (++a.pulse < WARDEN_PULSE.offsets[phase - 1].length) wardenCharge(e);
      else openAfterAttack(e);
    } else if (a.s === 'vent') {
      a.s = 'walk';
      a.cd = 2.7 * bossK(e);
    }
  },
  // ЗАТВОР: удерживает позицию на время сброса, затем открывает привод.
  sluice(e, dt, frozen) {
    const a = e.ai, phase = e.phase || 1;
    e.vx = e.vy = 0;
    if (a.s === 'sluicing') e.kbx = e.kby = 0;
    if (frozen) return;
    if (a.s === 'walk') {
      a.cd -= dt;
      const distance = Math.hypot(P.x - e.x, P.y - e.y);
      if (distance > 112) steer(e, P.x, P.y, e.enraged ? 1.15 : 1);
      if (a.cd <= 0 && distance < 235) {
        a.aim = Math.atan2(P.y - e.y, P.x - e.x);
        a.direction = ++a.k % 2 ? 1 : -1;
        a.second = false;
        sluiceCharge(e);
      }
      return;
    }
    if (a.s === 'unlatched') {
      a.t -= dt;
      if (a.t <= 0) { a.s = 'walk'; a.cd = 2.45 * bossK(e); }
      return;
    }
    const flow = a.flow;
    if (flow.nextPulse < flow.pulses && flow.t >= flow.warning + flow.nextPulse * SLUICE_FLOW.pulseInterval) {
      flow.nextPulse++;
      sluicePulse(e, flow);
    }
    if (flow.t >= flow.dur) {
      if (phase === 3 && !a.second) {
        a.second = true;
        sluiceCharge(e);
      } else {
        a.flow = null;
        openAfterAttack(e);
      }
    }
  },
  // КРАНОВЩИК: одна пара дорожек остаётся на месте до конца серии.
  dockkeeper(e, dt, frozen) {
    const a = e.ai, phase = e.phase || 1;
    e.vx = e.vy = 0;
    if (a.gates) e.kbx = e.kby = 0;
    if (frozen) {
      if (a.s === 'gateClosed') resolveDockShutter(a.gates.zones[a.gates.index], false, 0);
      return;
    }
    if (a.s === 'walk') {
      a.cd -= dt;
      const distance = Math.hypot(P.x - e.x, P.y - e.y);
      if (a.cd <= 0 && distance < 245) {
        const index = ++a.k % 2 === 1 ? 0 : 1;
        const side = index === 0 ? -1 : 1;
        const x = P.x - side * DOCK_SHUTTERS.offset, y = P.y;
        const zones = [-1, 1].map(side => dockShutterZone(x, y, side, DOCKKEEPER_ATTACK.halfDepth));
        a.gates = { zones, pass: 0, index, warning: DOCKKEEPER_ATTACK.warnings[phase - 1] };
        dockkeeperWarn(e);
      } else if (distance > 128) steer(e, P.x, P.y, e.enraged ? 1.15 : 1);
      return;
    }
    a.t = Math.max(0, a.t - dt);
    if (a.s === 'gateClosed' && a.t > 1e-8) {
      resolveDockShutter(a.gates.zones[a.gates.index], false, 0);
      return;
    }
    if (a.t > 1e-8) return;
    if (a.s === 'gateWarning') {
      a.s = 'gateClosed';
      a.t = DOCKKEEPER_ATTACK.closed;
      resolveDockShutter(a.gates.zones[a.gates.index], true, e.dmg * 1.1);
      AUDIO.sfx('thump');
    } else if (a.s === 'gateClosed') {
      if (++a.gates.pass < phase) {
        a.gates.index = 1 - a.gates.index;
        dockkeeperWarn(e);
      } else {
        a.gates = null;
        openAfterAttack(e);
      }
    } else if (a.s === 'driveOpen') {
      a.s = 'walk';
      a.cd = 2.65 * bossK(e);
    }
  },
  core(e, dt, frozen) {
    const a = e.ai;
    a.t -= dt; e.rot = (e.rot || 0) + dt;
    const ph = coreHealthPhase(e);
    if (ph !== a.ph) {
      if (a.ph && ph > a.ph) {
        bossPhase(e, ph);
        a.laserOn = false;
        e.vx = e.vy = 0;
      }
      a.ph = ph; e.phase = ph;
      if (ph === 3) {
        a.waitingForShield = true;
        e.nodes = [];
        e.dmgRes = 0.88;
        for (let i = 0; i < 4; i++) {
          const n = spawnEnemy('shielder', e.x, e.y, { ai: { node: true } });
          n.hp = n.maxHp = e.maxHp * 0.025; n.r = 16; n.boss = false; n.orbit = i * TAU / 4; n.host = e; n.T = Object.assign({}, n.T, { ai: 'node', kbRes: 1 });
          e.nodes.push(n);
        }
      }
      if (e.phaseT > 0) return;
    }
    if (e.nodes) {
      const shielded = e.nodes.some(n => n.alive);
      e.dmgRes = shielded ? 0.88 : 0;
      if (!shielded && a.waitingForShield) {
        a.waitingForShield = false;
        openAfterAttack(e, BOSSES.core.opening.shieldTime, 'РЕАКТОР ОТКРЫТ');
      }
    }
    if (a.s === 'vent') {
      e.vx = e.vy = 0;
      if (a.t <= 0) a.s = 'walk';
      return;
    }
    a.cd -= dt;
    if (frozen) { e.vx = e.vy = 0; return; }
    const d = Math.sqrt(d2(e.x, e.y, P.x, P.y));
    if (d > 200) steer(e, P.x, P.y, 1); else { e.vx *= 0.9; e.vy *= 0.9; }
    a.sp = (a.sp || 0) - dt;
    if (ph === 1) {
      if (a.sp <= 0) { a.sp = 0.16; a.ang = (a.ang || 0) + 0.32; for (let k = 0; k < 3; k++) eBullet(e.x, e.y, a.ang + k * TAU / 3, 135, e.dmg * 0.6, { col: '#ff3d5a', r: 6 }); }
      if (a.cd <= 0) {
        a.cd = 6;
        for (let i = 0; i < 10; i++) {
          const an = gameRand(0, TAU);
          spawnEnemy('kami', e.x + Math.cos(an) * 60, e.y + Math.sin(an) * 60);
        }
        openAfterAttack(e);
      }
    } else if (ph === 2) {
      if (a.s !== 'laser' && a.cd <= 0) {
        a.s = 'laser'; a.t = 4.2; a.lang = Math.atan2(P.y - e.y, P.x - e.x) - 1.1; a.dir = gameRandom() < 0.5 ? 1 : -1;
        warnLine(e.x, e.y, a.lang, 720, 30, 1.0, null, e);
        warnLine(e.x, e.y, a.lang + Math.PI, 720, 30, 1.0, null, e);
      }
      if (a.s === 'laser') {
        const on = a.t < 3.2;
        if (on) a.lang += a.dir * 0.85 * dt;
        a.laserOn = on;
        if (on) { for (const off of [0, Math.PI]) if (inLine(P.x, P.y, e.x, e.y, a.lang + off, 720, 30)) hurtPlayer(e.dmg * 1.2, null); }
        if (a.t <= 0) {
          a.cd = 2.5; a.laserOn = false;
          radial(e, 22, 150, e.dmg * 0.6, gameRand(0, TAU), '#ff3d5a');
          openAfterAttack(e);
          return;
        }
      }
      if (a.sp <= 0 && a.s !== 'laser') { a.sp = 0.6; eBullet(e.x, e.y, Math.atan2(P.y - e.y, P.x - e.x), 210, e.dmg * 0.7, { col: '#ff3d5a', r: 7 }); }
    } else {
      if (a.sp <= 0) { a.sp = 1.1; radial(e, 24, 140, e.dmg * 0.6, gameRand(0, TAU), '#ff3d5a'); }
      if (a.cd <= 0) { a.cd = 2.2; const b = Math.atan2(P.y - e.y, P.x - e.x); for (let k = -2; k <= 2; k++) eBullet(e.x, e.y, b + k * 0.14, 230, e.dmg * 0.7, { col: '#ffffff', r: 6 }); }
    }
  },
};
function openAfterAttack(e, time, label) {
  const opening = BOSSES[e.bid].opening;
  e.ai.s = opening.state;
  e.ai.t = e.ai.openingDuration = time ?? opening.time;
  e.ai.openingLabel = label;
  e.vx = e.vy = 0;
  AUDIO.sfx('clank');
}

function serpentAim(e, time, speedBoost) {
  e.ai.s = 'wind';
  e.ai.t = time;
  e.ai.ang = Math.atan2(P.y - e.y, P.x - e.x);
  warnLine(e.x, e.y, e.ai.ang, 330 * speedBoost + e.r, e.r * 2, time, null, e);
}

// Паучиха целится: присед и круг приземления у игрока (с упреждением)
function arachnaAim(e, crouch) {
  const a = e.ai;
  a.s = 'crouch'; a.t = crouch || 0.55;
  a.tx = P.x + P.vx * 0.4; a.ty = P.y + P.vy * 0.4;
  warnCircle(a.tx, a.ty, e.r * 2.1, a.t + 0.7, null, e);
}
// паутина: замедляет игрока, пока он внутри
function inWeb(x, y) { for (const w of G.webs || []) if (d2(x, y, w.x, w.y) < w.r * w.r) return true; return false; }
AI.node = function (n, dt) {
  const h = n.host;
  if (!h || !h.alive) { n.alive = false; return; }
  const attack = h.campaignAttack;
  n.campaignAimLocked = Boolean(attack?.profile?.duringShield && !attack.recovering
    && attack.beats.slice(attack.index).some(beat => beat.some(shape => shape.node === n)));
  if (n.campaignAimLocked) { n.vx = n.vy = n.kbx = n.kby = 0; return; }
  n.orbit += dt * 0.9;
  const tx = h.x + Math.cos(n.orbit) * 120, ty = h.y + Math.sin(n.orbit) * 120;
  n.vx = (tx - n.x) * 6; n.vy = (ty - n.y) * 6;
};

const LATER = [];
function later(t, fn) { LATER.push({ t, fn }); }
function updateLater(dt) { for (let i = LATER.length - 1; i >= 0; i--) { LATER[i].t -= dt; if (LATER[i].t <= 0) { const f = LATER[i].fn; removeAt(LATER, i); f(); } } }

function bossKilled(e) {
  e.campaignFields = null;
  G.bossesAlive = Math.max(0, G.bossesAlive - 1);
  G.bossKills++;
  bossWreck(e);
  if (e.segs) for (const s of e.segs) { s.alive = false; FX.explosion(s.x, s.y, 26, '#8dff6a'); }
  if (e.nodes) for (const n of e.nodes) n.alive = false;
  if (e.bid === 'warden' || e.bid === 'sluice' || e.bid === 'hammer' || e.bid === 'hive') {
    G.warns = G.warns.filter(w => w.owner !== e && w.follow !== e);
  }
  for (const b of G.ebullets) b.life = Math.min(b.life, 0.05);
  G.hitstop = 0.12;
  FX.flash('#ffffff', 0.7); FX.addShake(16);
  AUDIO.sfx('bossDie');
  for (let i = 0; i < 6; i++) later(i * 0.15, () => { FX.explosion(e.x + rand(-e.r, e.r), e.y + rand(-e.r, e.r), 40 + i * 6, BOSSES[e.bid].color, true); });
  FX.ring(e.x, e.y, 20, 360, 0.9, BOSSES[e.bid].color, 8);
  for (let i = 0; i < 18; i++) { const a = gameRand(0, TAU), d = gameRand(10, 70); dropGem(e.x + Math.cos(a) * d, e.y + Math.sin(a) * d, 12 + minutes() * 1.5); }
  const encounter = G.campaign?.active === e ? e.campaignEncounter : null;
  const scrap = gameRandi(15, 30);
  if (encounter?.final) G.scrapRun += Math.round(scrap * P.stats.greed * G.sector.scrap);
  else {
    dropItem(e.x, e.y, 'bigchest', encounter ? G.campaign.kills + 1 : 0);
    dropItem(e.x + 20, e.y, 'scrap', scrap);
  }
  if (!P.od.active) P.od.meter = Math.min(100, P.od.meter + 30);
  const sid = G.sector.id;
  const trophySector = encounter?.rewardSector ?? sid;
  const campaignTrophies = !G.operation && !workshopTrialContext() && (!G.campaign || Boolean(encounter));
  const foundryReward = e.bid === 'warden' && trophySector === 'foundry';
  const newHeatSink = campaignTrophies && foundryReward && !SAVE.ach.foundryWarden;
  const spillwayReward = e.bid === 'sluice' && trophySector === 'spillway';
  const newStabilizer = campaignTrophies && spillwayReward && !SAVE.ach.spillwaySluice;
  const discovery = campaignTrophies && EXPEDITION_PROTOCOLS.find(protocol =>
    protocol.boss === e.bid && (!protocol.sector || protocol.sector === trophySector) && !SAVE.ach[protocol.ach]);
  const blueprint = campaignTrophies && Object.values(MODULE_VARIANTS)
    .flatMap(group => group.variants)
    .find(v => v.unlock?.boss === e.bid && v.unlock.sector === trophySector && !SAVE.ach[v.unlock.ach]);
  if (!G.campaign || encounter) {
    if (e.bid === 'hammer') achieve('boss1');
    if (e.bid === 'hive' && sid === 'rust') achieve('boss2');
    if (e.bid === 'serpent') { achieve('boss3'); if (sid === 'neon') achieve('neon3'); }
    if (foundryReward) achieve('foundryWarden');
    if (spillwayReward) achieve('spillwaySluice');
  }
  if (discovery) achieve(discovery.ach);
  if (blueprint) achieve(blueprint.unlock.ach);
  const reward = newHeatSink ? 'Генератор «Теплосброс»' : newStabilizer ? 'Опора «Стабилизатор»'
    : discovery ? 'Протокол «' + discovery.name + '»' : '';
  const next = encounter?.final ? 'Карта пройдена' : reward || blueprint ? 'заберите контейнер' : 'Заберите контейнер';
  const messages = [reward, blueprint ? 'Чертёж «' + blueprint.name + '»' : '', next].filter(Boolean).join(' · ');
  UI.banner(e.name + ' УНИЧТОЖЕН', messages, 'gold');
  if (!G.bossesAlive) AUDIO.music(2);
  if (G.campaign) { campaignBossKilled(e); return; }
  if (e.final && !G.operation) {
    recordWin();
    later(1.6, () => { if (G.state === 'play') winRun(); else G.pendingWin = true; });
  }
}
