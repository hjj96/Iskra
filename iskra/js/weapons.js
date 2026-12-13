'use strict';
/* ===== Орудия: поведение, снаряды, зоны поражения ===== */

const WB = {};   // логика орудий
const WD = {};   // постоянная отрисовка (дроны, лучи, ауры) — под корпусом
const WF = {};   // второй проход поверх корпуса: то, что ближе к камере (наниты на передней дуге орбит)
const WG = {};   // проход по полу — под врагами (поля, воронки)

function cdReady(w, dt, spd) { w.t -= dt * spd; return w.t <= 0; }
function updateWeapons(dt) {
  refreshLinks();
  P.gooOn = false; P.novaOn = false; P.zeroBonus = false; P.leechBudget = Math.min((P.leechBudget || 0) + dt * 4, 4);
  const spd = prototypeOverdriveActive() ? 2 : 1;
  for (const w of P.weapons) {
    const b = WB[w.id]; if (b) b(w, dt, spd);
    if (w.p.deathCascade) dischargeArcCascade(w);
    else if (w.st.cascadeMarks) {
      delete w.st.cascadeMarks;
      delete w.st.cascadeReadyAt;
    }
    if (w.p.heatDump) updateWeaponHeatDump(w);
    else if (w.st.heat) {
      delete w.st.heat;
      delete w.anim.thermalCharge;
      delete w.anim.thermalFlashAt;
    }
    const A = w.anim || (w.anim = { fire: 0, out: 0 });
    A.fire = Math.max(0, A.fire - dt * 7);
    const out = (w.st.outN || 0) > 0 || w.st.triangle ? 1 : 0;
    if (A.out !== out && (baseOf(w) === 'saw' || baseOf(w) === 'trigon')) invalidateRobotGeometry(P);
    A.out = out;
  }
}
// отдача корпуса по типу орудия: рельса бьёт сильнее всего
const KICK = { rail: 1, missiles: 0.45, gravity: 0.5, shock: 0.35, saw: 0.3, mines: 0.25, cryo: 0.2, arc: 0.18, blaster: 0.12, flamer: 0.04, trigon: 0.20, beltgun: 0.11, cannon: 0.78, magnet: 0.45 };
function fired(w, k) {
  const q = k === undefined ? 1 : k;
  if (w.anim) w.anim.fire = Math.max(w.anim.fire, q);
  if (P) P.kick = Math.max(P.kick || 0, (KICK[baseOf(w)] || 0) * q);
}
function leech(v) {
  if (P.leechBudget <= 0 || P.hp >= P.stats.maxHp) return;
  const h = Math.min(v, P.leechBudget);
  P.leechBudget -= h; P.hp = Math.min(P.stats.maxHp, P.hp + h);
}
function aimAt(e) { return e ? Math.atan2(e.y - P.y, e.x - P.x) : P.aim; }
function lineEnemies(x, y, ang, len, width, fn) {
  const dx = Math.cos(ang), dy = Math.sin(ang);
  for (const e of G.enemies) {
    if (!e.alive) continue;
    const ex = e.x - x, ey = e.y - y, t = ex * dx + ey * dy;
    if (t < -e.r || t > len + e.r) continue;
    const px = ex - dx * t, py = ey - dy * t, rr = width / 2 + e.r;
    if (px * px + py * py <= rr * rr) fn(e, t);
  }
}
function eachEnemyOnSegment(x, y, tx, ty, radius, fn) {
  const length = Math.hypot(tx - x, ty - y);
  if (length < 0.001) return;
  const dx = (tx - x) / length, dy = (ty - y) / length;
  eachEnemyIn((x + tx) / 2, (y + ty) / 2, length / 2 + radius, e => {
    const ex = e.x - x, ey = e.y - y;
    const offset = dx * ey - dy * ex;
    const chord2 = (radius + e.r) ** 2 - offset * offset;
    if (chord2 < 0) return;
    const along = ex * dx + ey * dy, chord = Math.sqrt(chord2);
    if (along + chord >= 0 && along - chord <= length) fn(e, Math.max(0, along - chord));
  });
}
function icdOk(e, key, cd) {
  const ic = e.icd || (e.icd = {});
  if ((ic[key] || 0) > G.time) return false;
  ic[key] = G.time + cd;
  return true;
}

/* ---------- Заслон ---------- */
WB.deflector = WB.returnshield = (w, dt, speed) => {
  w.t = Math.max(0, w.t - dt * speed);
};

function interceptEnemyBullet(bullet, previousX, previousY) {
  if (!bullet.guardable || bullet.life <= 0 || P.iframes > 0 || P.od.active || P.dash.t > 0 || P.split) return false;
  const weapon = ownedBase('deflector');
  if (!weapon?.p || weapon.hidden || weapon.t > 0) return false;

  const stepX = bullet.x - previousX, stepY = bullet.y - previousY;
  const step = Math.hypot(stepX, stepY);
  if (step < 1e-8) return false;
  const vx = stepX / step, vy = stepY / step;
  const dx = P.x - previousX, dy = P.y - previousY;
  const along = dx * vx + dy * vy, offset = dx * vy - dy * vx;
  const hitRadius = P.r + bullet.r - 4;
  if (along <= 0 || Math.abs(offset) >= hitRadius) return false;
  // Open the plate only for a shot that would cross the player, at the entry
  // to the swept front sector. Large time steps cannot tunnel past the plate.
  const reach = hitRadius + weapon.p.guardReach;
  const distance = Math.max(0, along - Math.sqrt(reach * reach - offset * offset));
  if (distance > step) return false;
  const x = previousX + distance * vx, y = previousY + distance * vy;
  const angle = Math.atan2(y - P.y, x - P.x);
  if (Math.abs(angDiff(P.aim, angle)) > weapon.p.guardHalf) return false;

  const { color } = weaponDef(weapon);
  weapon.t = weapon.p.cd;
  weapon.deflections = (weapon.deflections || 0) + 1;
  weapon.anim.deflectorAt = G.time;
  invalidateRobotGeometry(P);
  const port = muzzleWorld(weapon, weapon.slot + 'ShieldFace');
  FX.beam(port.x, port.y, x, y, 2.25, .16, color);
  FX.star(x, y, 8, '#ebfaff', .14);
  FX.hexRing(x, y, 3, 17, .24, color, 1.55);
  if (!reduceGameMotion()) FX.sparks(x, y, 5, color, 100, Math.atan2(-vy, -vx), .7, .22);
  AUDIO.sfx('clank');
  if (G.benchmark && !G.benchmark.finished) G.benchmark.interceptions = (G.benchmark.interceptions || 0) + 1;
  if (weapon.evo) {
    const p = weapon.p;
    let returnAngle = Math.atan2(-vy, -vx);
    const source = bullet.guardSource;
    if (source && targetable(source) && !source.inv) {
      const lead = Math.min(.50, Math.hypot(source.x - x, source.y - y) / p.speed);
      const aim = Math.atan2(source.y + source.vy * lead - y, source.x + source.vx * lead - x);
      returnAngle += clamp(angDiff(returnAngle, aim), -.27, .27);
    }
    spawnProj('bolt', x, y, Math.cos(returnAngle) * p.speed, Math.sin(returnAngle) * p.speed, {
      dmg: p.dmg, pierce: 1, r: 4, life: .95, col: color, src: weapon.id,
    });
  }
  return true;
}

/* ---------- Импульсный бластер ---------- */
WB.blaster = (w, dt, spd) => {
  const p = w.p, st = w.st;
  if (st.q && st.q.length) {
    st.qt -= dt * spd;
    while (st.q.length && st.qt <= 0) { fireBolt(w, st.q.shift()); st.qt += 0.07; }
    return;
  }
  if (!cdReady(w, dt, spd)) return;
  const tg = nearestK(P.x, P.y, p.amount, p.range);
  if (!tg.length) { w.t = 0.15; return; }
  st.q = []; for (let i = 0; i < p.amount; i++) st.q.push(tg[i % tg.length]);
  st.qt = 0; w.t = p.cd;
};
function fireBolt(w, tgt) {
  const p = w.p;
  const m = muzzleWorld(w), sx = m.x, sy = m.y;
  const ang = (tgt && tgt.alive ? Math.atan2(tgt.y - sy, tgt.x - sx) : aimAt(null)) + gameRand(-0.04, 0.04);
  fired(w);
  spawnProj('bolt', sx, sy, Math.cos(ang) * p.speed, Math.sin(ang) * p.speed, { dmg: p.dmg, pierce: p.pierce, r: p.size, life: p.life, src: w.id, col: WEAPONS.blaster.color, kb: 40 });
  droneVolley(tgt, p.dmg);
  P.fire = 1;
  AUDIO.sfx('shoot', { f: 920 });
  FX.mflash(sx, sy, ang, 4.2, WEAPONS.blaster.color);
}
WB.annihilator = (w, dt, spd) => {
  if (!cdReady(w, dt, spd)) return;
  const p = w.p, tgt = nearestEnemy(P.x, P.y, p.range);
  if (!tgt) { w.t = 0.15; return; }
  const m = muzzleWorld(w), base = Math.atan2(tgt.y - m.y, tgt.x - m.x), n = p.amount;
  fired(w);
  for (let i = 0; i < n; i++) {
    const a = base + (i - (n - 1) / 2) * 0.17;
    spawnProj('orb', m.x, m.y, Math.cos(a) * p.speed, Math.sin(a) * p.speed,
      { dmg: p.dmg, pierce: 999, r: p.size * Math.sqrt(p.area), life: p.life, src: w.id, col: EVOS.annihilator.color, blast: p.blast * p.area, kb: 60 });
  }
  droneVolley(tgt, p.dmg * 0.6);
  w.t = p.cd; P.fire = 1; AUDIO.sfx('laser');
};

WB.needleline = (w, dt, spd) => {
  if (w.hidden) return;
  const { p, st } = w;
  w.t -= dt * spd;
  if (!st.remaining) {
    if (w.t > 0) return;
    const m = muzzleWorld(w), target = targetInLane(m, p.range);
    if (!target) { w.t = .15; return; }
    st.target = target;
    st.remaining = p.amount;
    st.next = 0;
    st.angle = Math.atan2(target.y - m.y, target.x - m.x);
    w.t = p.cd;
  }
  st.next -= dt * spd;
  while (st.remaining > 0 && st.next <= 0) {
    const m = muzzleWorld(w), target = st.target;
    if (targetable(target) && !target.inv && d2(m.x, m.y, target.x, target.y) <= p.range ** 2) {
      st.angle = Math.atan2(target.y - m.y, target.x - m.x);
    }
    const { angle } = st, col = EVOS.needleline.color;
    spawnProj('needlePulse', m.x, m.y, Math.cos(angle) * p.speed, Math.sin(angle) * p.speed, {
      dmg: p.dmg, pierce: p.pierce, r: p.size * Math.sqrt(p.area), life: p.life, src: w.id, col, kb: 26, noHit: true,
    });
    if (st.remaining === p.amount) droneVolley(target, p.dmg);
    fired(w, .7);
    P.fire = 1;
    FX.mflash(m.x, m.y, angle, 3.3, col);
    AUDIO.sfx('shoot', { f: 1140 });
    st.remaining--;
    st.next += p.interval;
  }
};

function targetInLane(m, range, center, halfArc, previous, exclude) {
  const max2 = range * range;
  function inArc(e) {
    if (e === exclude || !targetable(e) || e.inv || d2(m.x, m.y, e.x, e.y) > max2) return false;
    return center === undefined || Math.abs(angDiff(center, Math.atan2(e.y - m.y, e.x - m.x))) <= halfArc;
  }
  if (previous && inArc(previous)) return previous;
  let best = null, score = Infinity;
  eachEnemyIn(m.x, m.y, range, e => {
    if (!inArc(e)) return;
    const d = d2(m.x, m.y, e.x, e.y) * tgtPrio(e);
    if (d < score) { score = d; best = e; }
  });
  return best;
}

/* ---------- Ленточный пулемёт ---------- */
const BELT_HALF_ARC = 0.30;
const BELT_DESIGNATION_COLOR = '#ffd37a';
const BELT_SPREAD = [0, -0.8, 0.72, -0.48, 0.50, -1, 0.96, 0.30, -0.28, 0.65, -0.58];

function beltMuzzle(w, port) {
  return muzzleWorld(w, w.slot + 'Belt' + port);
}

function beltTick(w, dt, spd) {
  const st = w.st, p = w.p, a = w.anim;
  if (w.hidden) return;
  a.beltShot0 = Math.max(0, (a.beltShot0 || 0) - dt * BELT_RECOIL_DECAY);
  a.beltShot1 = Math.max(0, (a.beltShot1 || 0) - dt * BELT_RECOIL_DECAY);
  if (!st.beltSize) {
    a.beltFeed = 0;
    delete a.beltReload;
  }
  const reload = st.beltReload;
  if (reload) {
    reload.elapsed += dt;
    reload.remaining = Math.max(0, reload.remaining - dt * spd);
    const progress = Math.min(1 - reload.remaining / reload.total, reload.elapsed / BELT_MIN_RELOAD);
    if (a.beltReload < 0.84 && progress >= 0.84) AUDIO.sfx('beltLatch');
    a.beltReload = progress;
    if (progress < 1) return;
    delete st.beltReload;
    delete a.beltReload;
    a.beltFeed = 0;
  }
  if (st.beltLeft > 0) {
    st.beltNext -= dt * spd;
    if (st.beltNext > 0) return;
  } else {
    if (!cdReady(w, dt, spd)) return;
    const m = beltMuzzle(w, 0), target = targetInLane(m, p.range);
    if (!target) { w.t = 0.12; return; }
    st.beltAngle = Math.atan2(target.y - m.y, target.x - m.x);
    st.beltSize = st.beltLeft = p.rounds;
    st.beltNext = 0;
    st.beltInterval = p.interval;
    st.beltTwin = w.id !== 'burstBelt' && workshopWeaponStage(w) >= 3;
    st.beltTarget = target;
    if (p.pause) st.beltUsed = new Set([target]);
    st.beltDesignationTime = p.designationTime;
  }

  const index = st.beltSize - st.beltLeft;
  const port = st.beltTwin ? index % 2 : 0;
  const stabilized = w.id === 'crossbelt' && index >= 3 && index <= 8;
  if (port === 0) a.beltShot0 = 1; else a.beltShot1 = 1;
  a.beltFeed = (index + 1) / st.beltSize;
  fired(w, 0.56);
  P.fire = Math.max(P.fire, 0.38);
  invalidateRobotGeometry(P);
  const m = beltMuzzle(w, port);
  if (p.pause && index > 0 && index % 3 === 0) {
    const next = nearestEnemy(m.x, m.y, p.range, st.beltUsed);
    if (next) {
      st.beltUsed.add(next);
      st.beltTarget = next;
      st.beltAngle = Math.atan2(next.y - m.y, next.x - m.x);
    }
  }
  // The next opponent can take over the burst only inside the original lane.
  const target = targetInLane(m, p.range, st.beltAngle, BELT_HALF_ARC, st.beltTarget);
  st.beltTarget = target;
  const correction = target ? angDiff(st.beltAngle, Math.atan2(target.y - m.y, target.x - m.x)) : 0;
  const spread = BELT_SPREAD[index % BELT_SPREAD.length] * (stabilized ? 0.010 : 0.052);
  const angle = st.beltAngle + clamp(correction + spread, -BELT_HALF_ARC, BELT_HALF_ARC);
  const designationTime = st.beltLeft === 1 ? st.beltDesignationTime : undefined;
  const col = designationTime ? BELT_DESIGNATION_COLOR : weaponDef(w).color;
  spawnProj('beltRound', m.x, m.y, Math.cos(angle) * p.speed, Math.sin(angle) * p.speed, {
    w, port, stabilized, designationTime, src: w.id, col, dmg: p.dmg, kb: p.pause ? 31 : 12, r: 3, life: p.range / p.speed, noHit: true,
  });
  beltMuzzleFlash(m.x, m.y, angle, col);
  AUDIO.sfx('beltShot', port);

  st.beltLeft--;
  st.beltNext += st.beltInterval;
  if (p.pause && st.beltLeft && (index + 1) % 3 === 0) st.beltNext += p.pause;
  if (!st.beltLeft) {
    st.beltTarget = null;
    st.beltReload = { elapsed: 0, remaining: p.cd, total: p.cd };
    a.beltReload = 0;
    AUDIO.sfx('beltRelease');
  }
}
WB.beltgun = beltTick;
WB.crossbelt = beltTick;
WB.burstBelt = beltTick;

/* ---------- Осадная пушка ---------- */
function cannonMuzzle(w) {
  return muzzleWorld(w, w.slot + 'Cannon');
}

function fireCannon(w, secondary, lockedPoint) {
  const st = w.st, p = w.p, a = w.anim, center = st.cannonAim;
  const halfArc = secondary ? 0.24 : 0.42;
  const target = lockedPoint || targetInLane(cannonMuzzle(w), p.range, center, halfArc, st.cannonTarget);
  delete a.cannonCharge;
  if (!target && !secondary) return null;

  st.cannonLastShot = G.time;
  a.cannonCell = Number(secondary);
  cannonShotPose(a, 0, Boolean(lockedPoint));
  fired(w, lockedPoint ? 1 : secondary ? 0.47 : 0.76);
  P.fire = Math.max(P.fire, lockedPoint ? 0.86 : secondary ? 0.46 : 0.68);
  invalidateRobotGeometry(P);
  const m = cannonMuzzle(w);
  const correction = target ? angDiff(center, Math.atan2(target.y - m.y, target.x - m.x)) : 0;
  const angle = center + (lockedPoint ? correction : clamp(correction, -halfArc, halfArc));
  const fraction = secondary ? 0.60 : 1, col = weaponDef(w).color;
  spawnProj('siegeShell', m.x, m.y, Math.cos(angle) * p.speed, Math.sin(angle) * p.speed, {
    w, secondary, ...(lockedPoint ? { heavy: true } : {}), src: w.id, col, angle,
    r: lockedPoint ? 6.4 : secondary ? 5 : 5.8, life: p.range / p.speed, noHit: true,
    dmg: p.dmg * fraction, pierce: p.pierce, blast: p.blast * Math.sqrt(p.area),
    blastDmg: p.blastDmg * P.stats.might * fraction, hitCount: 0, blastDone: false, hitIds: new Set(),
  });
  siegeMuzzleFlash(m.x, m.y, angle, col);
  if (lockedPoint) AUDIO.sfx('siegeSlugShot');
  else AUDIO.sfx('siegeShot', secondary);
  return angle;
}

function cannonTick(w, dt, spd) {
  if (w.hidden) return;
  const st = w.st, p = w.p, a = w.anim;
  cannonShotPose(a, G.time - (st.cannonLastShot ?? -Infinity));
  const ready = cdReady(w, dt, spd);

  if (st.cannonRepeatAt !== undefined) {
    const chargeAt = st.cannonRepeatAt - CANNON_FOLLOW_DELAY + CANNON_FLASH_DURATION;
    if (G.time >= chargeAt) {
      a.cannonCell = 1;
      a.cannonCharge = seg(G.time, chargeAt, st.cannonRepeatAt);
    }
    if (G.time + 1e-8 < st.cannonRepeatAt) return;
    fireCannon(w, true);
    st.cannonExtraAt = G.time + CANNON_EXTRA_INTERVAL;
    delete st.cannonRepeatAt;
    delete st.cannonAim;
    st.cannonTarget = null;
    return;
  }
  if (st.cannonStarted !== undefined) {
    a.cannonCharge = seg(G.time, st.cannonStarted, st.cannonStarted + p.windup);
    if (a.cannonCharge < 1) return;
    const angle = fireCannon(w, false);
    delete st.cannonStarted;
    w.t = angle === null ? 0.15 : p.cd;
    if (angle !== null && w.id === 'twinchamber' && G.time + CANNON_FOLLOW_DELAY + 1e-8 >= (st.cannonExtraAt || 0)) {
      st.cannonRepeatAt = G.time + CANNON_FOLLOW_DELAY;
      st.cannonAim = angle;
    } else {
      delete st.cannonAim;
      st.cannonTarget = null;
    }
    return;
  }
  delete a.cannonCharge;
  if (!ready) return;
  const m = cannonMuzzle(w), target = targetInLane(m, p.range);
  if (!target) { w.t = 0.15; return; }
  st.cannonTarget = target;
  st.cannonAim = Math.atan2(target.y - m.y, target.x - m.x);
  st.cannonStarted = G.time;
  a.cannonCell = 0;
  a.cannonCharge = 0;
  AUDIO.sfx('siegeWind');
}
WB.cannon = cannonTick;
WB.twinchamber = cannonTick;

function siegeSlugTarget(muzzle, range) {
  let closestOpening = null, closestDistance = range ** 2;
  for (const enemy of G.enemies) {
    if (!targetable(enemy) || !bossOpening(enemy)) continue;
    const distance = d2(muzzle.x, muzzle.y, enemy.x, enemy.y);
    if (distance > closestDistance) continue;
    closestDistance = distance;
    closestOpening = enemy;
  }
  return closestOpening || targetInLane(muzzle, range);
}

WB.siegeSlug = (w, dt, spd) => {
  if (w.hidden) return;
  const { st, p, anim } = w;
  cannonShotPose(anim, G.time - (st.cannonLastShot ?? -Infinity), true);
  if (st.cannonStarted === undefined) {
    if (!cdReady(w, dt, spd)) return;
    st.cannonTarget = siegeSlugTarget(cannonMuzzle(w), p.range);
    if (!st.cannonTarget) { w.t = 0.15; return; }
    st.cannonStarted = G.time;
    AUDIO.sfx('siegeWind', true);
  }

  const elapsed = G.time - st.cannonStarted;
  anim.cannonCharge = clamp(elapsed / p.windup, 0, 1);
  if (!st.cannonLocked) {
    const muzzle = cannonMuzzle(w);
    const target = targetInLane(muzzle, p.range, st.cannonAim, 0.59, st.cannonTarget);
    if (!target) {
      delete anim.cannonCharge;
      delete st.cannonStarted;
      delete st.cannonAim;
      delete st.cannonPoint;
      st.cannonTarget = null;
      w.t = 0.15;
      return;
    }
    const lead = Math.min(0.39, Math.sqrt(d2(muzzle.x, muzzle.y, target.x, target.y)) / p.speed + p.lockTime);
    st.cannonPoint = { x: target.x + target.vx * lead, y: target.y + target.vy * lead };
    st.cannonAim = Math.atan2(st.cannonPoint.y - muzzle.y, st.cannonPoint.x - muzzle.x);
    st.cannonTarget = target;
    st.cannonLocked = elapsed + 1e-8 >= p.windup - p.lockTime;
  }
  if (elapsed + 1e-8 < p.windup) return;
  fireCannon(w, false, st.cannonPoint);
  delete st.cannonStarted;
  delete st.cannonAim;
  delete st.cannonPoint;
  delete st.cannonLocked;
  st.cannonTarget = null;
  w.t = p.cd;
};

WF.siegeSlug = (c, w) => {
  const { cannonPoint: point, cannonLocked: locked } = w.st;
  if (!point || w.hidden) return;
  const m = cannonMuzzle(w), dx = point.x - m.x, dy = (point.y - m.y) * RENDER.k;
  const px = VIEW.dpr / RENDER.z, length = Math.hypot(dx, dy), color = EVOS.siegeSlug.color;
  if (length < 15 * px) return;
  c.save();
  c.translate(m.x, m.y); c.scale(1, 1 / RENDER.k); c.rotate(Math.atan2(dy, dx));
  c.lineCap = 'round';
  c.setLineDash(locked ? [] : [5 * px, 6 * px]);
  c.beginPath(); c.moveTo(8 * px, 0); c.lineTo(length - 7 * px, 0);
  c.strokeStyle = '#211b15'; c.lineWidth = 2.5 * px; c.stroke();
  c.strokeStyle = rgba(color, locked ? 0.94 : 0.56); c.lineWidth = px; c.stroke();
  c.setLineDash([]);
  c.beginPath(); c.moveTo(length - 5 * px, -4 * px); c.lineTo(length - px, 0); c.lineTo(length - 5 * px, 4 * px);
  c.moveTo(length + 5 * px, -4 * px); c.lineTo(length + px, 0); c.lineTo(length + 5 * px, 4 * px); c.stroke();
  c.restore();
};

function stepSiegeShell(p, dt) {
  const duration = Math.min(dt, p.life);
  const speed = Math.hypot(p.vx, p.vy), contacts = [];
  eachEnemyOnSegment(p.x, p.y, p.x + p.vx * duration, p.y + p.vy * duration, p.r, (enemy, entry) => {
    if (!enemy.phased && !(p.heavy && (enemy.inv || enemy.parent?.inv)) &&
      !p.hitIds.has(enemy.parent || enemy)) contacts.push({ enemy, entry });
  });
  contacts.sort((a, b) => a.entry - b.entry || a.enemy.id - b.enemy.id);
  for (const { enemy, entry } of contacts) {
    const identity = enemy.parent || enemy;
    if (!enemy.alive || !identity.alive || p.hitIds.has(identity)) continue;
    const x = p.x + p.vx * entry / speed, y = p.y + p.vy * entry / speed;
    const first = p.hitCount === 0;
    p.hitIds.add(identity);
    p.hitCount++;
    hitEnemy(enemy, p.dmg * (first ? 1 : 0.65), { src: p.src, kb: first ? 125 : 75 });
    const radius = first ? p.blast : 0;
    siegeShellImpact(x, y, radius, p.angle, p.col);
    if (radius > 0) {
      p.blastDone = true;
      const splashed = new Set([identity]);
      eachEnemyIn(x, y, radius, e => {
        const body = e.parent || e;
        if (splashed.has(body) || e.phased || d2(x, y, e.x, e.y) > radius * radius) return;
        splashed.add(body);
        hitEnemy(e, p.blastDmg, { src: p.src, kb: 60 });
      });
    }
    if (p.hitCount < p.pierce) continue;
    p.x = x; p.y = y;
    p.dead = true; p.vx = p.vy = 0;
    break;
  }
}

/* ---------- Орбитальные дроны ---------- */
WB.drones = (w, dt, spd) => {
  const p = w.p, st = w.st;
  st.a = (st.a || 0) + p.rot * dt * spd;
  const R = p.orbit * p.area, n = p.amount;
  for (let i = 0; i < n; i++) {
    const a = st.a + i * TAU / n, x = P.x + Math.cos(a) * R, y = P.y + Math.sin(a) * R;
    eachEnemyIn(x, y, p.size, e => { if (icdOk(e, 'dr', p.icd)) { hitEnemy(e, p.dmg, { src: w.id, kb: p.kb }); const hy = bodyY(e); FX.hexRing(e.x, hy, 2, 8, 0.15, WEAPONS.drones.color, 1.1); FX.sparks(e.x, hy, 3, '#ffffff', 150, Math.atan2(e.y - P.y, e.x - P.x), 0.8, 0.18); } });
  }
};
function drawDrone(c, x, y, a, col, sz) {
  glow(c, x, y, sz * 2.2, col, 0.6);
  c.save(); c.translate(x, y); c.rotate(a);
  c.fillStyle = '#2a313c'; c.beginPath(); c.arc(0, 0, sz * 0.75, 0, TAU); c.fill();
  c.strokeStyle = col; c.lineWidth = 1.6; c.beginPath(); c.arc(0, 0, sz * 0.75, 0, TAU); c.stroke();
  c.fillStyle = '#e6eef8'; c.fillRect(-sz * 1.05, -sz * 0.18, sz * 2.1, sz * 0.36);
  c.fillStyle = '#ffffff'; c.beginPath(); c.arc(0, 0, sz * 0.28, 0, TAU); c.fill();
  c.restore();
}
// дроны на орбите: позиция, радиус и направление облёта (+1 — по часовой на экране)
function droneList(w) {
  const p = w.p, st = w.st, out = [];
  if (w.id === 'halo') {
    const half = Math.ceil(p.amount / 2), R1 = p.orbit * p.area, R2 = p.orbit2 * p.area;
    for (let i = 0; i < p.amount; i++) {
      const inner = i < half, k = inner ? i : i - half, n = inner ? half : p.amount - half;
      out.push({ a: (inner ? (st.a || 0) : -(st.a || 0) * 0.8) + k * TAU / n, R: inner ? R1 : R2, dir: inner ? 1 : -1, ph: i * 1.3 });
    }
  } else for (let i = 0; i < p.amount; i++) out.push({ a: (st.a || 0) + i * TAU / p.amount, R: p.orbit * p.area, dir: 1, ph: i * 1.7 });
  return out;
}
// задняя половина орбиты рисуется до корпуса, передняя — после: дроны честно облетают робота
function drawDrones(c, w, front) {
  const halo = w.id === 'halo', col = halo ? '#9dffcf' : WEAPONS.drones.color;
  for (const d of droneList(w)) {
    if ((Math.sin(d.a) > 0) !== front) continue;
    drawDroneOrbit(c, P.x, P.y, d.a, d.R, d.dir, col, w.p.size, halo, d.ph);
  }
}
WD.drones = (c, w) => drawDrones(c, w, false);
WF.drones = (c, w) => drawDrones(c, w, true);
WB.halo = (w, dt, spd) => {
  const p = w.p, st = w.st;
  st.a = (st.a || 0) + p.rot * dt * spd;
  st.l = (st.l || 0) - dt * spd;
  const half = Math.ceil(p.amount / 2), R1 = p.orbit * p.area, R2 = p.orbit2 * p.area;
  const fireL = st.l <= 0;
  if (fireL) st.l = p.lcd;
  for (let i = 0; i < p.amount; i++) {
    const inner = i < half, k = inner ? i : i - half, n = inner ? half : p.amount - half;
    const a = (inner ? st.a : -st.a * 0.8) + k * TAU / n, R = inner ? R1 : R2;
    const x = P.x + Math.cos(a) * R, y = P.y + Math.sin(a) * R;
    eachEnemyIn(x, y, p.size, e => { if (icdOk(e, 'hl', p.icd)) hitEnemy(e, p.dmg, { src: w.id, kb: 70 }); });
    if (fireL) {
      const t = nearestEnemy(x, y, 220);
      if (t) { const ey = y - droneEmit(p.size) * vfxCp(), ty = bodyY(t); FX.beam(x, ey, t.x, ty, 1, 0.12, '#9dffcf'); FX.hexRing(t.x, ty, 1.5, 6, 0.14, '#9dffcf', 1); hitEnemy(t, p.laser * P.stats.might, { src: w.id }); }
    }
  }
  if (fireL) AUDIO.sfx('laser');
};
WD.halo = (c, w) => drawDrones(c, w, false);
WF.halo = (c, w) => drawDrones(c, w, true);

const ESCORT_LIFT = 10;

function escortShot(w, drone, target, damage, source = w.id) {
  const y = drone.y - (ESCORT_LIFT + 3.2) * vfxCp();
  const angle = Math.atan2(target.y - y, target.x - drone.x);
  const x = drone.x + Math.cos(angle) * 7;
  const sy = y + Math.sin(angle) * 7;
  drone.angle = angle;
  const color = EVOS.wingpair.color, speed = source === w.id ? w.p.speed : 520;
  spawnProj('bolt', x, sy, Math.cos(angle) * speed, Math.sin(angle) * speed, {
    dmg: damage, pierce: 1, r: 3.4, life: w.p.range / speed + .16, src: source, col: color, kb: 24,
  });
  if (!reduceGameMotion()) FX.sparks(x, sy, 2, color, 90, angle, .25, .14);
}

WB.wingpair = (w, dt, spd) => {
  if (w.hidden) return;
  const { st, p } = w;
  if (!st.escorts) {
    st.escorts = [-1, 1].map((side, index) => {
      const { x, y } = muzzleWorld(w, w.slot + 'Escort' + index);
      return { x, y: y + ESCORT_LIFT * vfxCp(), side, angle: P.aim, phase: index * Math.PI };
    });
    invalidateRobotGeometry(P);
  }
  const angle = P.hd, dx = Math.cos(angle), dy = Math.sin(angle);
  const easing = 1 - Math.exp(-7 * dt);
  for (const drone of st.escorts) {
    const offset = drone.side * (44 + Math.sin(G.time * 2.8 + drone.phase) * 3);
    const stagger = drone.side * 8 - 13;
    drone.x = lerp(drone.x, P.x - dy * offset + dx * stagger, easing);
    drone.y = lerp(drone.y, P.y + dx * offset + dy * stagger, easing);
    drone.angle += angDiff(drone.angle, P.aim) * easing;
  }
  if (!cdReady(w, dt, spd)) return;
  const target = nearestEnemy(P.x, P.y, p.range);
  if (!target) { w.t = .16; return; }
  for (const drone of st.escorts) escortShot(w, drone, target, p.dmg);
  w.t = p.cd;
  AUDIO.sfx('laser');
};

function drawWingpair(c, w, front) {
  for (const drone of w.st.escorts || []) {
    if ((drone.y > P.y) === front) drawEscortDrone(c, drone, EVOS.wingpair.color, ESCORT_LIFT);
  }
}
WD.wingpair = (c, w) => drawWingpair(c, w, false);
WF.wingpair = (c, w) => drawWingpair(c, w, true);

/* ---------- Дуговой разрядник ---------- */
// точка попадания — середина корпуса врага, а не пол под ним
const bodyY = e => e.y - (e.r || 10) * 0.5 * vfxCp();
function zapMark(x, y, col) { FX.hexRing(x, y, 2, 9, 0.16, col, 1.1); FX.sparks(x, y, 3, '#ffffff', 170, undefined, 0, 0.16); }
// цепной разряд: каждый перескок появляется на 22 мс позже предыдущего; o — вид первого отрезка (небесный удар купола)
function chainZap(x, y, first, chains, range, dmg, src, stunChance, col, o, weapon) {
  let cx = x, cy = y, cur = first, dl = 0;
  const hit = new Set();
  for (let i = 0; i <= chains && cur; i++) {
    const ty = bodyY(cur), mx = cur.x, fx = cur.x, fy = cur.y;
    if (i === 0 && o) FX.lightning(cx, cy, mx, ty, o.col || col, o.w, o.life, o.jag, { fk: o.fk });
    else FX.lightning(cx, cy, mx, ty, col, 1.3, 0.17, 8, { d: dl, fk: i === 0 || Math.random() < 0.4 ? 1 : 0 });
    FX.later(dl, () => zapMark(mx, ty, col));
    dl += 0.022;
    hit.add(cur);
    markArcCascade(weapon, cur);
    hitEnemy(cur, dmg, { src, stun: 0.4, stunChance, kb: 15 });
    cx = mx; cy = ty;
    let nx = null, bd = range * range;
    eachEnemyIn(fx, fy, range, n => { if (!hit.has(n) && targetable(n)) { const q = d2(fx, fy, n.x, n.y); if (q < bd) { bd = q; nx = n; } } });
    cur = nx;
  }
}
WB.arc = (w, dt, spd) => {
  if (!cdReady(w, dt, spd)) return;
  const p = w.p, firsts = nearestK(P.x, P.y, p.amount, p.reach);
  if (!firsts.length) { w.t = 0.15; return; }
  const m = muzzleWorld(w);
  FX.hexRing(m.x, m.y, 1, 7, 0.14, '#ffffff', 1);
  for (const f of firsts) chainZap(m.x, m.y, f, p.chains, p.range, p.dmg, w.id, p.stun, WEAPONS.arc.color, null, w);
  w.t = p.cd; P.fire = 1; fired(w); AUDIO.sfx('zap');
};
WB.stormdome = (w, dt, spd) => {
  const p = w.p, st = w.st;
  st.big = (st.big === undefined ? p.bigCd : st.big) - dt * spd;
  if (st.big <= 0) {
    const tg = densestPoint(0, 8);
    if (tg) {
      st.big = p.bigCd;
      const x = tg.x, y = tg.y, R = 64 * p.area, sx = x + rand(-30, 30);
      FX.lightning(sx, y - 420, x, y, '#ffffff', 1.8, 0.3, 24, { fk: 3 });
      FX.lightning(sx, y - 420, x, y, '#c9a6ff', 1.1, 0.26, 34, { fk: 2 });
      crispBurst(x, y, R, '#c9a6ff'); FX.addShake(5);
      AUDIO.sfx('boom', { big: true });
      eachEnemyIn(x, y, R, e => {
        markArcCascade(w, e);
        hitEnemy(e, p.big * P.stats.might, { src: w.id, stun: 0.6, kb: 160 });
      });
    } else st.big = 0.3;
  }
  if (!cdReady(w, dt, spd)) return;
  const t = randomOnScreen();
  if (!t) { w.t = 0.2; return; }
  chainZap(t.x + rand(-40, 40), t.y - 360, t, p.chains, p.range, p.dmg, w.id, p.stun, '#e2d4ff', { w: 1.7, life: 0.2, jag: 22, fk: 2 }, w);
  FX.ering(t.x, t.y, 3, 18, 0.22, '#e2d4ff', 1.2, true);
  FX.light(t.x, t.y, 70, '#c9a6ff', 0.35);
  w.t = p.cd; fired(w, 0.7); AUDIO.sfx('zap');
};

WB.circuitbreaker = (w, dt, spd) => {
  if (w.hidden || !cdReady(w, dt, spd)) return;
  const p = w.p, range = p.reach * Math.sqrt(p.area), targets = [];
  eachEnemyIn(P.x, P.y, range, enemy => {
    if (!targetable(enemy) || enemy.inv) return;
    const distance = d2(P.x, P.y, enemy.x, enemy.y);
    if (distance > range ** 2) return;
    const stoppable = groundedCombatTarget(enemy) && !enemy.boss && !enemy.lt && !enemy.elite && !enemy.mag;
    const ready = stoppable && G.time >= (enemy.circuitbreakerReadyAt ?? 0);
    const winding = ready && enemy.T.ai === 'charger' && enemy.ai.s === 'wind';
    targets.push({ enemy, distance, ready, winding });
  });
  if (!targets.length) { w.t = .15; return; }
  targets.sort((a, b) => Number(b.winding) - Number(a.winding) || Number(b.ready) - Number(a.ready) ||
    a.distance - b.distance || a.enemy.id - b.enemy.id);
  const col = EVOS.circuitbreaker.color;
  fired(w);
  invalidateRobotGeometry(P);
  for (const [index, { enemy, ready, winding }] of targets.slice(0, 2).entries()) {
    // Break only the ordinary charge. Never stamp the chassis Grenade exposure for this weapon.
    if (ready) enemy.circuitbreakerReadyAt = G.time + p.recovery;
    if (winding) { enemy.ai.s = 'rest'; enemy.ai.t = .35; }
    const m = muzzleWorld(w, w.slot + 'Breaker' + index), y = bodyY(enemy);
    FX.lightning(m.x, m.y, enemy.x, y, col, 1.8, .22, 7, { fk: 1 });
    zapMark(enemy.x, y, col);
    if (winding) FX.ering(enemy.x, enemy.y, 3, enemy.r + 11, .26, col, 1.25, true);
    markArcCascade(w, enemy);
    hitEnemy(enemy, p.dmg, { src: w.id, stun: ready ? p.stun : 0 });
  }
  w.t = p.cd;
  P.fire = 1;
  AUDIO.sfx('zap');
};

function markArcCascade(w, enemy) {
  if (!w?.p.deathCascade || !ordinaryGroundEnemy(enemy) || enemy.mag) return;
  const marks = w.st.cascadeMarks || (w.st.cascadeMarks = new Map());
  if (!marks.has(enemy)) {
    if (marks.size >= 24) return;
    FX.hexRing(enemy.x,bodyY(enemy),enemy.r*.48,enemy.r+4,.22,CASCADE_COLOR,1.08);
  }
  marks.set(enemy,G.time+2.3);
}

function dischargeArcCascade(w) {
  const marks = w.st.cascadeMarks;
  if (w.hidden || !marks?.size) return;
  let origin = null;
  for (const [enemy,expiry] of marks) {
    if (enemy.alive && G.time < expiry) continue;
    marks.delete(enemy);
    if (!origin && enemy.hp <= 0 && G.time < expiry && G.time >= (w.st.cascadeReadyAt || 0)) origin = enemy;
  }
  if (!origin) return;
  const seen = new Set([origin]), col = CASCADE_COLOR;
  let point = origin;
  for (let hop=0; hop<3; hop++) {
    const target = cascadeNearby(point.x,point.y,104,seen)[0]?.e;
    if (!target) break;
    // A chain consumes any own mark at its impact. Derived damage cannot start another chain.
    seen.add(target);
    marks.delete(target);
    FX.lightning(point.x,bodyY(point),target.x,bodyY(target),col,1.3,.24,7,{d:hop*.055,fk:1});
    hitEnemy(target,24*P.stats.might*.68**hop,{src:w.id,nocrit:true,combo:true});
    point = target;
  }
  if (seen.size>1) {
    w.st.cascadeReadyAt=G.time+1.6;
    FX.ering(origin.x,origin.y,4,origin.r+12,.35,col,1.15,true);
    AUDIO.sfx('zap');
  }
}

/* ---------- Ракеты ---------- */
function rackMissile(w, index, first, end, interval, angle, speed, props) {
  const stage=workshopWeaponStage(w), rack=workshopMissileRack(w,stage);
  const lane=index % rack.stations.length, port=workshopMissilePort(w.slot,lane);
  const m=muzzleWorld(w,port), delay=(index-first)*interval;
  const reload=index+rack.stations.length<end ? interval*rack.stations.length : .46;
  const p=spawnProj('missile',m.x,m.y,Math.cos(angle)*speed,Math.sin(angle)*speed,
    {...props, delay, mw:w, rackPort:port, lane, reload, rocketStage:stage});
  if (!delay) releaseRackMissile(p);
}
function releaseRackMissile(p) {
  const w=p.mw;
  const an=playerPoints().an[p.rackPort];
  if (an) p.launchDir=an.dir;
  p.launchedAt=G.time;
  p.rocketScale=workshopMissileRack(w,p.rocketStage).length*robotK(P.look,P.view)/(2*MSL_TAIL);
  const shots=w.anim.rackShots || (w.anim.rackShots=[]);
  shots[p.lane]={time:G.time,reload:p.reload};
  P._mesh=null;P._pts=null;
}

function fanRocketTargets(candidates, limit) {
  const leaders = [], directions = [];
  for (const e of candidates) {
    if (e.inv) continue;
    const direction = aimAt(e);
    if (directions.some(angle => Math.abs(angDiff(angle, direction)) < 0.53)) continue;
    directions.push(direction);
    leaders.push(e);
    if (leaders.length >= limit) break;
  }
  return leaders.length ? leaders : candidates;
}
function fireRocketWave(w, targets, first, end, interval, carpet, shot) {
  fired(w);
  const interceptor = w.id === 'skyguard';
  // Соседние ракеты отделяются под разными углами и зажигают двигатели после схода с направляющих.
  for (let i = first; i < end; i++) {
    const target = targets[(i - first) % targets.length];
    if (interceptor) {
      const deflection = i % 2 ? .18 : -.18;
      rackMissile(w, i, first, end, interval, aimAt(target) + deflection, 228, { ...shot, target });
      continue;
    }
    const side = i % 2 ? 1 : -1, ring = Math.floor(i / 2);
    const angle = P.aim + side * (carpet ? 0.45 + ring % 5 * 0.22 : 0.6 + ring * 0.3);
    rackMissile(w, i, first, end, interval, angle, carpet ? 170 : 140, { ...shot, target });
  }
  AUDIO.sfx('missile');
}
function resolveRocketFollowups(w, carpet) {
  const pending = w.st.rocketFollowups;
  if (!pending) return;
  for (let i = pending.length - 1; i >= 0; i--) {
    const { at, zone, salvo } = pending[i];
    if (G.time < at) continue;
    removeAt(pending, i);
    const targets = w.id === 'skyguard'
      ? interceptorTargets(zone.x, zone.y, zone.r, salvo.shot.airLock)
      : rocketZoneTargets(zone);
    if (targets.length) {
      const { first, end, interval, shot } = salvo;
      fireRocketWave(w, targets, first, end, interval, carpet, { ...shot, strikeZone: zone });
    }
  }
}
function rocketTargetInZone(e, zone) {
  return e && targetable(e) && !e.inv && d2(zone.x, zone.y, e.x, e.y) <= zone.r ** 2;
}
function rocketZoneTargets(zone) {
  const targets = G.enemies.filter(e => rocketTargetInZone(e, zone));
  targets.sort((a, b) => d2(zone.x, zone.y, a.x, a.y) - d2(zone.x, zone.y, b.x, b.y));
  return targets;
}

function isValidInterceptorTarget(e, airborne) {
  return e && targetable(e) && !e.inv && Boolean(e.T.airborne) === airborne;
}

function interceptorTargets(x, y, range, airborne) {
  const candidates = [];
  for (const e of G.enemies) {
    if (!isValidInterceptorTarget(e, airborne)) continue;
    const distance = d2(x, y, e.x, e.y);
    if (distance > range ** 2) continue;
    const sort = e.airGroup?.leader === e ? 0 : e.tid === 'saucer' ? 1 : 2;
    candidates.push({ e, sort, distance: airborne ? distance : distance * tgtPrio(e) });
  }
  candidates.sort((a, b) => a.sort - b.sort || a.distance - b.distance || a.e.id - b.e.id);
  return candidates.map(candidate => candidate.e);
}

function selectRocketSalvo(w, targets, interval, carpet, shot, mode) {
  if (mode === 'second') {
    const first = Math.ceil(w.p.amount / 2);
    const salvo = { first, end: w.p.amount, interval, shot, triggered: false };
    fireRocketWave(w, targets, 0, first, interval, carpet, { ...shot, salvo });
  } else fireRocketWave(w, targets, 0, w.p.amount, interval, carpet, shot);
  w.t = w.p.cd * (mode === 'quick' ? 1.18 : mode === 'second' ? 1.10 : 1);
}

function updateRockets(w, dt, spd, carpet) {
  resolveRocketFollowups(w, carpet);
  if (!cdReady(w, dt, spd)) return;
  const p = w.p, variant = moduleVariant('rockets', w.variant), mode = variant?.id;
  let targets = carpet
    ? G.enemies.filter(e => targetable(e) && onScreen(e, 20))
    : nearestK(P.x, P.y, 8, 520);
  if (!targets.length) { w.t = 0.2; return; }
  if (carpet) shuffle(targets, gameRandom);
  const W = linkK('focus') ? wellNear(P.x, P.y, 600) : null, ft = W ? nearestEnemy(W.x, W.y, W.r + 30) : null;
  if (mode === 'fan') {
    if (ft) targets.unshift(ft);
    if (!carpet) {
      // Ближайшие восемь целей могут стоять в одной группе. Ищем и соседние направления.
      for (const e of G.enemies) {
        if (targetable(e) && d2(P.x, P.y, e.x, e.y) <= 520 ** 2) targets.push(e);
      }
    }
    targets = fanRocketTargets(targets, p.amount);
  } else if (ft) {
    if (carpet) for (let i = 0; i < targets.length; i += 2) targets[i] = ft;
    else targets.unshift(ft, ft, ft);
  }
  const interval = (carpet ? 0.045 : 0.06) * (mode === 'quick' ? 0.5 : 1);
  const shot = {
    dmg: p.dmg, pierce: 1, r: 5, life: p.life, src: w.id, speed: p.speed, turn: p.turn,
    blast: p.blast * p.area * (mode === 'fan' ? 0.78 : 1), col: carpet ? '#ffb35c' : '#ff9a3d',
    fire: carpet ? p.fire : undefined, ign: carpet ? 0.08 : 0.1,
  };
  selectRocketSalvo(w, targets, interval, carpet, shot, mode);
}
WB.missiles = (w, dt, spd) => updateRockets(w, dt, spd, false);
WB.carpet = (w, dt, spd) => updateRockets(w, dt, spd, true);

WB.skyguard = (w, dt, spd) => {
  resolveRocketFollowups(w, false);
  if (!cdReady(w, dt, spd)) return;
  const p = w.p, mode = moduleVariant('rockets', w.variant)?.id;
  let targets = interceptorTargets(P.x, P.y, p.range, true);
  const airLock = targets.length > 0;
  if (!airLock) {
    targets = interceptorTargets(P.x, P.y, p.groundRange, false);
    if (!targets.length) { w.t = 0.2; return; }
    const well = linkK('focus') && wellNear(P.x, P.y, p.groundRange);
    const preferred = well && targets.find(e => d2(well.x, well.y, e.x, e.y) <= (well.r + 14) ** 2);
    if (preferred) targets.unshift(preferred);
  } else {
    w.st.lock = { target: targets[0], until: G.time + .42 };
  }
  const priority = mode === 'fan' ? fanRocketTargets(targets, p.amount) : [targets[0]];
  const interval = .13 * (mode === 'quick' ? .5 : 1);
  const shot = {
    airLock, airMul: p.airMul, dmg: p.dmg, noHit: true, r: 5, life: p.life, src: w.id,
    speed: p.speed * (airLock ? 1 : .80), turn: p.turn,
    blast: p.blast * p.area * (mode === 'fan' ? .78 : 1), col: EVOS.skyguard.color, ign: .065
  };
  selectRocketSalvo(w, priority, interval, false, shot, mode);
};

WF.skyguard = (c, w) => {
  const { target, until } = w.st.lock || {};
  if (!target?.alive || until <= G.time) return;
  const opacity = Math.min(1, (until - G.time) * 5);
  const r = Math.max(14, target.r + 6), x = target.x, y = bodyY(target);
  c.save();
  c.translate(x, y);
  c.strokeStyle = rgba(EVOS.skyguard.color, opacity * .92);
  c.lineWidth = 1.25;
  c.beginPath();
  for (const sx of [-1, 1]) for (const sy of [-1, 1]) {
    c.moveTo(sx * r * .60, sy * r * .58);
    c.lineTo(sx * r, sy * r * .58);
    c.lineTo(sx * r, sy * r * .30);
  }
  c.stroke();
  c.restore();
};

/* ---------- Огнемёт ---------- */
function emitFlame(w, ang, mouth) {
  const {dmg,burn,cone,range,area} = w.p;
  const a = ang + gameRand(-cone / 2, cone / 2), s = 300 * range * gameRand(0.85, 1.15);
  spawnProj('flame', mouth.x, mouth.y-upY(P.hop||0), Math.cos(a) * s, Math.sin(a) * s,
    { dmg, pierce: 999, r: 6 * area, grow: 28 * area, life: 0.42 * range, src: w.id, burn });
}
WB.flamer = (w, dt, spd) => {
  const p = w.p, st = w.st;
  if (st.on > 0) {
    st.on -= dt;
    st.acc = (st.acc || 0) + p.rate * dt * spd;
    st.aimT = (st.aimT || 0) - dt;
    if (st.aimT <= 0) { st.aimT = 0.15; const t = nearestEnemy(P.x, P.y, 300); st.ang = aimAt(t); }
    const m = muzzleWorld(w);
    const rear = p.amount>1 ? muzzleWorld(w,w.slot+'Rear') : m;
    while (st.acc >= 1) {
      st.acc -= 1;
      for (let k = 0; k < p.amount; k++) emitFlame(w, k ? st.ang+Math.PI : st.ang, k ? rear : m);
    }
    P.fire = 0.6; fired(w, 0.55);
    if (Math.random() < 0.3) FX.light(m.x + Math.cos(st.ang) * 30, m.y + Math.sin(st.ang) * 30, 70, '#ff7a2e', 0.25);
    AUDIO.sfx('flame');
    return;
  }
  if (!cdReady(w, dt, spd)) return;
  if (!nearestEnemy(P.x, P.y, 280)) { w.t = 0.2; return; }
  st.on = p.dur; st.aimT = 0; w.t = p.cd;
};
WB.supernova = (w, dt, spd) => {
  const p = w.p, st = w.st;
  P.novaOn = true;
  st.a = (st.a || 0) + p.spin * dt * spd;
  st.acc = (st.acc || 0) + p.rate * dt * spd;
  while (st.acc >= 1) {
    st.acc -= 1;
    st.k = ((st.k || 0) + 1) % p.amount;
    const angle = st.a + st.k * TAU / p.amount;
    const ports = playerPoints().an;
    let outlet = w.slot, best = -Infinity;
    for (const key of [w.slot,w.slot+'Jet1',w.slot+'Jet2']) {
      if (!ports[key]) continue;
      const [dx,dy] = ports[key].dir;
      const alignment = (dx*Math.cos(angle)-dy*Math.sin(angle))/(Math.hypot(dx,dy)||1);
      if (alignment>best) { best=alignment;outlet=key; }
    }
    emitFlame(w,angle,muzzleWorld(w,outlet));
  }
  AUDIO.sfx('flame');
};

const FORGE_JET_MOUTH = 2.7;
const FORGE_JET_FAN = .74;
function forgeJetTargets(m, ang, range, width, visit) {
  const sx = Math.sin(ang), sy = Math.cos(ang);
  lineEnemies(m.x, m.y, ang, range, width, (enemy, along) => {
    if (!targetable(enemy) || enemy.inv) return;
    const u = clamp(along / range, 0, 1);
    const halfWidth = u < FORGE_JET_FAN ? lerp(FORGE_JET_MOUTH,width/2,u/FORGE_JET_FAN)
      : width/2*(1-seg(u,FORGE_JET_FAN,1));
    if (Math.abs((enemy.x-m.x)*sx - (enemy.y-m.y)*sy) <= halfWidth + enemy.r) visit(enemy);
  });
}

WB.forgejet = (w, dt, spd) => {
  if (w.hidden) return;
  const { p, st, anim } = w;
  const m = muzzleWorld(w), direction = playerPoints().an[w.slot]?.dir;
  const ang = direction ? Math.atan2(-direction[1], direction[0]) : P.aim;
  const width = p.width * Math.sqrt(p.area), range = p.range * Math.sqrt(p.area);
  if (!(st.jet > 0)) {
    anim.plume = 0;
    if (!cdReady(w, dt, spd)) return;
    let hasTarget = false;
    forgeJetTargets(m, ang, range, width, () => { hasTarget = true; });
    if (!hasTarget) { w.t = .13; return; }
    st.jet = p.dur; st.tick = 0; w.t = p.cd;
  }
  st.jet = Math.max(0, st.jet - dt);
  st.tick -= dt * spd;
  anim.plume = .98;
  st.angle = ang;
  while (st.tick <= 0) {
    const struck = new Set();
    forgeJetTargets(m, ang, range, width, e => {
      const target = e.parent || e;
      if (struck.has(target)) return;
      struck.add(target);
      hitEnemy(e, p.dmg, { src: w.id, burn: p.burn, kb: 6 });
    });
    st.tick += p.tick;
  }
  P.fire = .7;
  fired(w, .45);
  AUDIO.sfx('flame');
};

WF.forgejet = (c, w) => {
  if (!(w.st.jet > 0)) return;
  const m = muzzleWorld(w), { p, st } = w;
  const reach = p.range * Math.sqrt(p.area), width = p.width * Math.sqrt(p.area) * .5;
  const swell = reduceGameMotion() ? 1 : .93 + .07 * Math.sin(G.time * 17);
  c.save();
  c.translate(m.x, m.y); c.rotate(st.angle);
  c.fillStyle = '#d26435';
  c.globalAlpha = .28;
  c.beginPath(); c.moveTo(0, -FORGE_JET_MOUTH); c.lineTo(reach * FORGE_JET_FAN, -width);
  c.lineTo(reach, 0); c.lineTo(reach * FORGE_JET_FAN, width); c.lineTo(0, FORGE_JET_MOUTH); c.closePath(); c.fill();
  c.globalAlpha = .8;
  c.fillStyle = '#ffac62';
  c.beginPath(); c.moveTo(0, -1.65); c.lineTo(reach * .49, -width * .49 * swell);
  c.lineTo(reach * .94, 0); c.lineTo(reach * .49, width * .49 * swell); c.lineTo(0, 1.65); c.closePath(); c.fill();
  c.fillStyle = '#fff2ca';
  c.beginPath(); c.moveTo(0, -1.35); c.lineTo(reach * .32, -width * .21);
  c.lineTo(reach * .65, 0); c.lineTo(reach * .32, width * .21); c.lineTo(0, 1.35); c.closePath(); c.fill();
  c.restore();
};

const HEAT_DUMP_DISTANCE = 245;
function updateWeaponHeatDump(w) {
  if (w.hidden) return;
  const heat = w.st.heat || (w.st.heat = { previous:P.dist, charge:0, travelAngle:P.aim });
  const distance = Math.max(0, P.dist - heat.previous);
  heat.previous = P.dist;
  if (distance > .01 && P.moving > .10 && P.dash.t <= 0 && !P.split) {
    heat.charge = Math.min(1,heat.charge + distance/HEAT_DUMP_DISTANCE);
    heat.travelAngle = Math.atan2(P.vy,P.vx);
  }
  w.anim.thermalCharge = heat.charge;
  if (heat.charge < 1 || P.still < .2 || P.dash.t > 0 || P.split) return;
  const angle = heat.travelAngle + Math.PI, col = '#ffae65', radius = 121 * Math.sqrt(P.stats.area);
  const {x,y} = muzzleWorld(w,w.slot+'ThermalVent');
  const targets = cascadeNearby(x,y,radius).filter(({e})=>Math.abs(angDiff(angle,Math.atan2(e.y-P.y,e.x-P.x)))<=RADIATOR_HALF_ANGLE &&
    Math.abs(angDiff(angle,Math.atan2(e.y-y,e.x-x)))<=RADIATOR_HALF_ANGLE);
  if (!targets.length) return;
  heat.charge = 0;
  w.anim.thermalCharge = 0;
  w.anim.thermalFlashAt = G.time;
  invalidateRobotGeometry(P);
  FX.sparks(x,y,reduceGameMotion() ? 3 : 7,col,125,angle,.55,.26);
  spawnArea('radiator',x,y,{r:radius,angle,life:.42});
  for (const {e} of targets.slice(0,5)) {
    hitEnemy(e,47*P.stats.might,{src:w.id,kb:133,burn:7*P.stats.burn,nocrit:true});
  }
  AUDIO.sfx('thump');
}

/* ---------- Мины ---------- */
function activeMineCount(trailOnly = false) {
  let count = 0;
  for (const a of G.areas) if (a.kind === 'mine' && a.life > 0 && (!trailOnly || a.trailRank)) count++;
  return count;
}

function placeMine(w, x, y, arm = w.p.arm) {
  if (activeMineCount() >= MINE_TOTAL_LIMIT) return false;
  const p = w.p;
  const a = spawnArea('mine', x, y, { r: p.trig, life: p.life, dmg: p.dmg, blast: p.blast * p.area,
    arm, src: w.id, stun: p.stun, w, col: weaponDef(w).color, bomblets: p.bomblets });
  if (!a) return false;
  w.st.n = (w.st.n || 0) + 1;
  return true;
}
WB.mines = (w, dt, spd) => {
  const p = w.p, st = w.st;
  st.n = st.n || 0;
  if (!cdReady(w, dt, spd)) return;
  if (st.n >= p.max) { w.t = 0.25; return; }
  let placed = false;
  for (let i = 0; i < p.amount && st.n < p.max; i++) {
    if (!placeMine(w, P.x + gameRand(-12, 12) - P.vx * 0.06, P.y + 12 + gameRand(-6, 6))) break;
    placed = true;
  }
  if (placed) { fired(w, 0.7); AUDIO.sfx('mine'); }
  w.t = placed ? p.cd : 0.25;
};
WB.cluster = (w, dt, spd) => {
  const p = w.p, st = w.st;
  st.n = st.n || 0;
  if (!cdReady(w, dt, spd)) return;
  w.t = P.moving > 0.3 ? p.cd : p.cd * 2.5;
  if (st.n >= p.max) return;
  if (placeMine(w, P.x + gameRand(-14, 14), P.y + 12 + gameRand(-8, 8))) AUDIO.sfx('mine');
};

function layMineRoute(w, beforeX, beforeY, dx, dy, travel) {
  const { st, p } = w;
  const needed = p.distance - (st.routeWalk || 0);
  st.routeWalk = Math.min(p.distance, (st.routeWalk || 0) + travel);
  if (travel + 1e-8 < needed || (st.n || 0) >= p.max || activeMineCount() >= MINE_TOTAL_LIMIT) return;
  const fraction = Math.max(0, needed / travel);
  const length = Math.hypot(dx, dy);
  const landing = { x: beforeX + dx * fraction - dx / length * 18, y: beforeY + dy * fraction - dy / length * 18 };
  if (BLD_LIST.length) collideStructures(landing, 8);
  const { x, y } = muzzleWorld(w);
  spawnArea('mine', landing.x, landing.y, {
    r: p.trig, life: p.life, arm: p.arm, dmg: p.dmg, blast: p.blast * p.area, stun: p.stun,
    src: w.id, w, routeMine: true, dropX: x, dropY: y, col: weaponDef(w).color,
  });
  st.routeWalk = Math.max(0, travel - needed);
  st.n = (st.n || 0) + 1;
  fired(w, .7);
  AUDIO.sfx('mine');
}

function updateMineLayer(beforeX, beforeY, dx, dy, travel) {
  if (travel <= 1e-6 || P.look.parts.back.branch !== 'I') return;
  const rank = P.parts.back.rank, stage = MINE_LAYER_STAGES[rank - 3];
  const needed = stage.distance - (P.mineLayerTravel || 0);
  P.mineLayerTravel = Math.min(stage.distance, stage.distance - needed + travel);
  if (travel + 1e-6 < needed || activeMineCount(true) >= stage.cap || activeMineCount() >= MINE_TOTAL_LIMIT) return;

  const side = rank === 3 ? 0 : -(P.mineLayerSide || 1);
  const crossing = clamp(needed / travel, 0, 1), moved = Math.hypot(dx, dy);
  const ux = dx / moved, uy = dy / moved;
  const landing = { x: beforeX + dx * crossing - ux * 18 - uy * side * 15,
    y: beforeY + dy * crossing - uy * 18 + ux * side * 15 };
  if (BLD_LIST.length) collideStructures(landing, 6);
  P.mineLayerTravel = Math.max(0, travel - Math.max(0, needed));
  P.mineLayerSide = side;
  P.look.mineLayerFiredAt = G.time;
  P.look.mineLayerSide = side;
  invalidateRobotGeometry(P);
  const points = playerPoints(), key = side ? (side < 0 ? 'mineLayerDropL' : 'mineLayerDropR') : 'mineLayerDrop';
  const port = points.an[key] || points.pa[key];
  spawnArea('mine', landing.x, landing.y, {
    r: stage.trigger, life: stage.life, arm: stage.arm, dmg: stage.damage * P.stats.might,
    blast: stage.radius, src: 'mineLayer', col: MINE_LAYER_COLOR, trailRank: rank,
    dropX: port ? P.x + port.x : P.x, dropY: port ? P.y + upY(port.y) : P.y,
  });
  AUDIO.sfx('mine');
}

function relayTrailMine(a) {
  if (a.trailRank !== 5 || a.trailRelayed) return;
  let neighbor = null, nearest = MINE_LAYER_STAGES[2].relay ** 2;
  for (const other of G.areas) {
    if (other === a || !other.trailRank || other.life <= MINE_LAYER_RELAY_DELAY || other.t < other.arm ||
        other.trailRelayAt !== undefined || other.trailRelayed) continue;
    const distance = d2(a.x, a.y, other.x, other.y);
    if (distance <= nearest && (!neighbor || distance < nearest)) { neighbor = other; nearest = distance; }
  }
  if (!neighbor) return;
  neighbor.trailRelayAt = G.time + MINE_LAYER_RELAY_DELAY;
  FX.beam(a.x, a.y, neighbor.x, neighbor.y, 1.2, MINE_LAYER_RELAY_DELAY, MINE_LAYER_COLOR);
}

/* ---------- Гранатомёт ---------- */
function grenadeTarget(stage, first) {
  const candidates = [], max = stage.range ** 2;
  const lane = first ? Math.atan2(first.y - P.y, first.x - P.x) : 0;
  eachEnemyIn(P.x, P.y, stage.range, e => {
    if (!groundedCombatTarget(e)) return;
    const distance = d2(e.x, e.y, P.x, P.y);
    if (distance > max) return;
    if (first && (d2(e.x, e.y, first.x, first.y) < (stage.radius * 0.8) ** 2 ||
      Math.abs(angDiff(lane, Math.atan2(e.y - P.y, e.x - P.x))) > 0.82)) return;
    candidates.push({ e, distance });
  });
  candidates.sort((a, b) => a.distance - b.distance || a.e.id - b.e.id);
  const radius = stage.radius * (first ? 0.70 : 1);
  let target = null, best = 0;
  for (const { e } of candidates.slice(0, 10)) {
    let count = 0;
    eachEnemyIn(e.x, e.y, radius, other => {
      if (groundedCombatTarget(other) && d2(e.x, e.y, other.x, other.y) <= radius ** 2) count++;
    });
    if (count > best) { best = count; target = e; }
  }
  if (target || !first) return target;
  const distance = clamp(Math.sqrt(d2(first.x, first.y, P.x, P.y)), 62, stage.range);
  const side = lane + clamp(40 / distance, 0.24, 0.55);
  return { x: P.x + Math.cos(side) * distance, y: P.y + Math.sin(side) * distance };
}

function precisionGrenadeTarget(stage) {
  let target = null, bestScore = Infinity;
  eachEnemyIn(P.x, P.y, stage.range, e => {
    if (!groundedCombatTarget(e)) return;
    const distance = d2(e.x, e.y, P.x, P.y);
    if (distance > stage.range ** 2) return;
    // Keep a threat ahead of bordering scrap. Exposed bosses are the best use of one shell.
    const priority = bossOpening(e) ? 0 : e.boss || e.elite || e.lt ? 1 : 2;
    const score = priority * stage.range ** 2 + distance;
    if (score < bestScore || (score === bestScore && e.id < target.id)) {
      target = e;
      bestScore = score;
    }
  });
  if (!target) return null;

  const { st, vx, vy } = target;
  const chill = st.chillT > 0 ? st.chill * (target.boss ? 0.5 : 1) : 0;
  const slow = Math.max(chill, slowFieldAmount(target));
  const velocity = Math.hypot(vx, vy);
  const timeScale = odId() === 'avatar' ? 0.5 : 1;
  const lead = Math.min(stage.flight * (1 - slow) * timeScale, 94 / Math.max(velocity, 1));
  return { x: target.x + vx * lead, y: target.y + vy * lead };
}

function spawnArcCharge(x, y, target, stage, damage, src, secondary) {
  const h0 = 18, groundY = y + upY(h0);
  const color = src === 'pinpoint' ? EVOS.pinpoint.color : GRENADE_COLOR;
  spawnProj('arcCharge', x, groundY, 0, 0, {
    sx: x, sy: groundY, tx: target.x, ty: target.y, h: h0, h0, secondary, noHit: true,
    r: stage.radius * (secondary ? 0.70 : 1), dmg: damage * (secondary ? 0.60 : 1),
    focus: stage.focus, outerDamage: stage.outerDamage, centerPush: stage.centerPush, life: stage.flight, src, col: color,
  });
  if (!reduceGameMotion()) FX.sparks(x, y, 3, color, 95, undefined, 0, 0.16);
  AUDIO.sfx('thump');
}

function launchLegacyGrenade(target, stage, secondary) {
  P.look.grenadeFiredAt = G.time;
  P.look.grenadeSide = secondary ? 1 : -1;
  invalidateRobotGeometry(P);
  const key = secondary ? 'grenadePortR' : 'grenadePortL';
  const mouth = playerPoints().an[key];
  const x = P.x + (mouth?.x ?? 0), y = P.y + upY(mouth?.y ?? 0);
  spawnArcCharge(x, y, target, stage, stage.damage * P.stats.might, 'grenade', secondary);
}

function updateGrenadeLauncher() {
  if (!hasBranch('arms', 'F') || P.look.parts.arms.branch !== 'F' || P.split || ownedBase('grenadeLauncher')) {
    P.grenadeFollow = null;
    return;
  }
  const stage = GRENADE_STAGES[P.parts.arms.rank - 3];
  if (P.grenadeFollow) {
    const follow = P.grenadeFollow;
    if (G.time + 1e-8 < follow.at) return;
    P.grenadeFollow = null;
    launchLegacyGrenade(grenadeTarget(stage, follow), stage, true);
    return;
  }
  if (G.time < (P.grenadeReadyAt || 0)) return;
  const target = grenadeTarget(stage);
  if (!target) { P.grenadeReadyAt = G.time + 0.12; return; }
  launchLegacyGrenade(target, stage, false);
  P.grenadeReadyAt = G.time + Math.max(3.2, stage.cooldown * P.stats.cdMul);
  if (stage.follow) P.grenadeFollow = { x: target.x, y: target.y, at: G.time + GRENADE_SECOND_DELAY };
}

WB.grenadeLauncher = WB.barrage = WB.pinpoint = (w, dt, speed) => {
  if (w.hidden) return;
  const ready = cdReady(w, dt, speed), { p, st } = w;
  const follow = st.grenadeFollow;
  if (follow ? G.time < follow.at : !ready) return;
  const stage = { range: p.range, radius: p.blast * p.area, flight: p.flight, centerPush: p.centerPush };
  if (p.focus) {
    stage.focus = Math.min(stage.radius, p.focus * Math.sqrt(p.area));
    stage.outerDamage = p.outerDamage;
  }
  const target = stage.focus ? precisionGrenadeTarget(stage) : grenadeTarget(stage, follow);
  if (!target) { w.t = 0.12; return; }

  const secondary = Boolean(follow);
  const { x, y } = muzzleWorld(w, w.slot + 'Grenade' + Number(secondary));
  spawnArcCharge(x, y, target, stage, p.dmg, w.id, secondary);
  const shots = w.anim.grenadeShots || (w.anim.grenadeShots = []);
  shots[Number(secondary)] = G.time;
  invalidateRobotGeometry(P);
  fired(w, 0.5);

  if (secondary) { delete st.grenadeFollow; return; }
  w.t = p.cd;
  if (p.follow) st.grenadeFollow = { x: target.x, y: target.y, at: G.time + GRENADE_SECOND_DELAY };
};

/* ---------- Гравитон ---------- */
WB.gravity = (w, dt, spd) => {
  if (!cdReady(w, dt, spd)) return;
  const p = w.p;
  let any = false;
  for (let i = 0; i < p.amount; i++) {
    const tgt = densestPoint(400, 8) || nearestEnemy(P.x, P.y, 400);
    if (!tgt) break;
    any = true;
    const m = muzzleWorld(w); fired(w);
    spawnProj('grav', m.x, m.y, 0, 0, { noHit: true, sx: m.x, sy: m.y, tx: tgt.x + gameRand(-24, 24), ty: tgt.y + gameRand(-24, 24), life: 0.42, src: w.id,
      well: { r: p.radius * p.area, life: p.dur, dmg: p.dmg, tick: p.tick, pull: p.pull, collapse: (p.collapse || 0) * P.stats.might } });
  }
  w.t = any ? p.cd : 0.3;
};
WB.horizon = (w, dt, spd) => {
  const p = w.p, st = w.st;
  if (!st.h) st.h = { x: P.x + 80, y: P.y, t: 0, retarget: 0, tx: P.x, ty: P.y, grow: 0 };
  const h = st.h;
  h.t += dt * spd; h.retarget -= dt;
  if (h.retarget <= 0) {
    h.retarget = 0.8;
    const d = densestPoint(330, 8);
    if (d) { h.tx = d.x; h.ty = d.y; } else { h.tx = P.x + Math.cos(G.time) * 90; h.ty = P.y + Math.sin(G.time) * 90; }
  }
  const dx = h.tx - h.x, dy = h.ty - h.y, dd = Math.hypot(dx, dy);
  if (dd > 1) { const s = Math.min(dd, 150 * dt); h.x += dx / dd * s; h.y += dy / dd * s; }
  if (d2(h.x, h.y, P.x, P.y) > 420 * 420) { h.x = lerp(h.x, P.x, 0.1); h.y = lerp(h.y, P.y, 0.1); }
  h.grow = Math.min(1, h.grow + dt * 1.5);
  const R = p.radius * p.area * h.grow;
  st.tick = (st.tick || 0) - dt * spd;
  const doTick = st.tick <= 0;
  if (doTick) st.tick = p.tick;
  eachEnemyIn(h.x, h.y, R, e => {
    const ex = h.x - e.x, ey = h.y - e.y, d = Math.hypot(ex, ey) || 1;
    if (!e.boss) { const pull = p.pull * (1 - d / (R + e.r)) * dt; e.x += ex / d * Math.min(pull, d); e.y += ey / d * Math.min(pull, d); }
    if (doTick) {
      if (!e.boss && !e.elite && e.hp < e.maxHp * p.exec && d < R * 0.6) { FX.burst(e.x, e.y, 4, '#c08bff', 80, 0.3, 4); killEnemy(e, { src: w.id }); G.dmgBy[w.id] = (G.dmgBy[w.id] || 0) + e.hp; }
      else hitEnemy(e, p.dmg, { src: w.id, nocrit: false });
    }
  });
  if (Math.random() < 0.6) { const a = rand(0, TAU), r = R * rand(0.75, 1.1); FX.sparks(h.x + Math.cos(a) * r, h.y + Math.sin(a) * r, 1, '#d8c2ff', r * 2.4, a + Math.PI + 0.9, 0.1, 0.34); }
  if (h.t >= p.cycle) {
    h.t = 0; h.grow = 0.15;
    const BR = R * 1.3;
    gravBurst(h.x, h.y, BR, '#c08bff'); FX.addShake(7);
    AUDIO.sfx('boom', { big: true });
    eachEnemyIn(h.x, h.y, BR, e => { hitEnemy(e, p.burst * P.stats.might, { src: w.id, kb: 300 }); });
  }
};
WG.horizon = (c, w) => { const h = w.st.h; if (h) drawHole3D(c, h.x, h.y, w.p.radius * w.p.area * h.grow, G.time, '#c08bff', 1); };

function groundWeaponTarget(x, y, range) {
  let best = null, distance = range ** 2;
  eachEnemyIn(x, y, range, enemy => {
    if (!groundedCombatTarget(enemy)) return;
    const d = d2(x, y, enemy.x, enemy.y);
    if (d < distance) { best = enemy; distance = d; }
  });
  return best;
}

WB.anchorwell = (w, dt, spd) => {
  if (w.hidden || !cdReady(w, dt, spd)) return;
  if (G.time < (w.st.anchorUntil || 0)) { w.t = .15; return; }
  const p = w.p, target = groundWeaponTarget(P.x, P.y, p.range);
  if (!target) { w.t = .20; return; }
  const m = muzzleWorld(w), landing = { x: target.x, y: target.y };
  if (BLD_LIST.length) collideStructures(landing, 8);
  fired(w);
  spawnProj('grav', m.x, m.y, 0, 0, {
    noHit: true, sx: m.x, sy: m.y, tx: landing.x, ty: landing.y, life: .54, src: w.id,
    well: { r: p.radius * p.area, life: p.dur, dmg: p.dmg, tick: p.tick, pull: p.pull, anchored: true, col: weaponDef(w).color },
  });
  w.st.anchorUntil = G.time + .54 + p.dur;
  w.t = p.cd;
  AUDIO.sfx('charge');
};

/* ---------- Криолуч ---------- */
const CRYO_TICK = 0.10;
const CRYO_FORK_OUTER_ANGLE = 1.03;
const CRYO_FORK_MIN_GAP = 0.34;

function cryoBeam(w, previous, dt, main) {
  const aux = !!main, p = w.p;
  const m = muzzleWorld(w, w.slot + (aux ? 'CryoAux' : 'CryoMain'));
  const range = p.range * (aux ? 0.63 : 1), width = p.width * Math.sqrt(p.area) * (aux ? 0.62 : 1);
  const target = aux
    ? targetInLane(m, range, main.ang, 0.85, previous?.tgt, main.tgt)
      || targetInLane(m, range, main.ang, 0.85)
    : targetInLane(m, range, undefined, undefined, previous?.tgt);
  if (!target) return { x: m.x, y: m.y, ang: previous?.ang ?? P.aim, range, width, aux, tgt: null };
  const direction = Math.atan2(target.y - m.y, target.x - m.x);
  const angle = previous ? previous.ang + angDiff(previous.ang, direction) * Math.min(1, dt * 14) : direction;
  return { x: m.x, y: m.y, ang: angle, range, width, aux, tgt: target };
}

function cryoUpdate(w, dt, spd, evolved) {
  const p = w.p, st = w.st, a = w.anim;
  if (evolved) P.zeroBonus = true;
  if (w.hidden) return;
  if (!st.on) {
    if (!cdReady(w, dt, spd)) return;
    const initial = cryoBeam(w, null, dt);
    if (!initial.tgt) { w.t = 0.2; return; }
    startCryoPass(w, [initial]);
  }
  const age = G.time - st.cryoStartedAt;
  if (age >= p.dur - 1e-8) {
    stopCryoPass(w);
    return;
  }
  st.on = p.dur - age;
  const extra = evolved && age + 1e-8 >= CRYO_AUX_START && age + 1e-8 < CRYO_AUX_START + CRYO_AUX_TIME;
  const active = (0.3 + 0.7 * seg(age, 0, 0.10)) * Math.min(1, st.on / 0.15);
  const auxPose = evolved ? cryoAuxPose(age) : 0;
  if (a.cryoActive !== active || a.cryoAux !== auxPose) {
    a.cryoActive = active;
    a.cryoAux = auxPose;
    invalidateRobotGeometry(P);
  }
  const main = cryoBeam(w, st.beams[0], dt);
  st.beams[0] = main;
  if (extra) st.beams[1] = cryoBeam(w, st.beams[1], dt, main);
  else st.beams.length = 1;
  tickCryoPass(w);
}
WB.cryo = (w, dt, spd) => cryoUpdate(w, dt, spd, false);
WB.zero = (w, dt, spd) => cryoUpdate(w, dt, spd, true);

function startCryoPass(w, beams) {
  const { st, p } = w;
  st.cryoStartedAt = G.time;
  st.cryoNextTick = G.time;
  st.on = p.dur;
  st.frozen = new Set();
  st.beams = beams;
  w.t = p.cd + p.dur * 0.5;
}

function stopCryoPass(w) {
  w.st.on = 0;
  w.st.beams = [];
  w.anim.cryoActive = w.anim.cryoAux = 0;
  delete w.anim.cryoForkYaw;
  invalidateRobotGeometry(P);
}

function tickCryoPass(w) {
  const { p, st } = w;
  if (G.time + 1e-8 < st.cryoNextTick) return;
  st.cryoNextTick += CRYO_TICK;
  // Both optics share one contact per tick and one freeze per body per pass.
  const hit = new Set();
  for (const b of st.beams) {
    if (!b.tgt && b.fork === undefined) continue;
    lineEnemies(b.x, b.y, b.ang, b.range, b.width, e => {
      const body = e.parent || e;
      if (e.phased || e.inv || body.inv || hit.has(body)) return;
      hit.add(body);
      hitEnemy(e, p.dmg, { src: w.id, chill: p.slow, frost: p.frost, freeze: p.freeze, nocrit: true,
        freezeLedger: st.frozen });
    });
  }
  if (st.beams.some(b => b.tgt || b.fork !== undefined)) AUDIO.sfx('beam');
}

function cryoForkPlan(w) {
  const { an } = playerPoints();
  const axis = an[w.slot + 'CryoForkAxis']?.dir;
  const heading = axis ? Math.atan2(-axis[1], axis[0]) : P.aim;
  const pivots = [0, 1].map(i => muzzleWorld(w, w.slot + 'CryoForkPivot' + i));
  const offset = (index, target) => angDiff(heading,
    Math.atan2(target.y - pivots[index].y, target.x - pivots[index].x));
  function choose(index, low, high, exclude) {
    if (high <= low) return null;
    return targetInLane(pivots[index], w.p.range, heading + (low + high) / 2, (high - low) / 2,
      w.st.beams?.[index]?.tgt, exclude);
  }
  const targets = [choose(0, -CRYO_FORK_OUTER_ANGLE, 0.13), choose(1, -0.13, CRYO_FORK_OUTER_ANGLE)];
  if (targets[0] && targets[1] && (targets[0] === targets[1] ||
    offset(1, targets[1]) - offset(0, targets[0]) < CRYO_FORK_MIN_GAP)) {
    const priority = targets.map((target, i) => d2(target.x, target.y, pivots[i].x, pivots[i].y) * tgtPrio(target));
    if (priority[0] <= priority[1]) {
      targets[1] = choose(1, offset(0, targets[0]) + CRYO_FORK_MIN_GAP, CRYO_FORK_OUTER_ANGLE, targets[0]);
    } else {
      targets[0] = choose(0, -CRYO_FORK_OUTER_ANGLE, offset(1, targets[1]) - CRYO_FORK_MIN_GAP, targets[1]);
    }
  }
  const offsets = targets.map((target, i) => target ? offset(i, target) : (i ? 0.56 : -0.56));
  if (!targets[0]) offsets[0] = Math.min(offsets[0], offsets[1] - CRYO_FORK_MIN_GAP);
  if (!targets[1]) offsets[1] = Math.max(offsets[1], offsets[0] + CRYO_FORK_MIN_GAP);
  return { heading, targets, offsets };
}

WB.cryofork = (w, dt, spd) => {
  if (w.hidden) return;
  const { st, p, anim } = w;
  let plan;
  if (!st.on) {
    if (!cdReady(w, dt, spd)) return;
    plan = cryoForkPlan(w);
    if (!plan.targets.some(Boolean)) { w.t = 0.15; return; }
    startCryoPass(w, []);
  }
  const age = G.time - st.cryoStartedAt;
  if (age >= p.dur - 1e-8) { stopCryoPass(w); return; }
  st.on = p.dur - age;
  plan ||= cryoForkPlan(w);
  const previous = anim.cryoForkYaw || [-0.28, 0.28];
  const yaw = plan.offsets.map((angle, i) => {
    const next = lerp(previous[i], clamp(angle, -CRYO_FORK_OUTER_ANGLE, CRYO_FORK_OUTER_ANGLE), Math.min(1, 21 * dt));
    return Math.abs(next - previous[i]) > 0.004 ? next : previous[i];
  });
  const power = (0.25 + 0.75 * seg(age, 0, 0.08)) * Math.min(1, st.on / 0.16);
  if (yaw[0] !== previous[0] || yaw[1] !== previous[1] || power !== anim.cryoActive) {
    anim.cryoForkYaw = yaw;
    anim.cryoActive = power;
    invalidateRobotGeometry(P);
  }
  const width = p.width * Math.sqrt(p.area);
  st.beams = yaw.map((angle, i) => {
    const muzzle = muzzleWorld(w, w.slot + 'CryoFork' + i);
    return { ...muzzle, ang: plan.heading + angle, range: p.range, width, fork: i, tgt: plan.targets[i] };
  });
  tickCryoPass(w);
};

function drawCryo(c, w) {
  const st = w.st;
  if (!st.on || !st.beams) return;
  const quiet = reduceGameMotion(), age = G.time - st.cryoStartedAt, px = VIEW.dpr / RENDER.z;
  const alpha = quiet ? 0.82 : 0.65 + 0.35 * clamp(age / 0.09, 0, 1) * clamp(st.on / 0.15, 0, 1);
  c.save(); c.lineCap = 'round';
  for (const b of st.beams) {
    if (!b.tgt && b.fork === undefined) continue;
    const dx = Math.cos(b.ang), dy = Math.sin(b.ang), x2 = b.x + dx * b.range, y2 = b.y + dy * b.range;
    const ice = CRYO_FORK_COLORS[b.fork] || (b.aux ? '#a0c8ff' : '#8fe8ff');
    const col = c.createLinearGradient(b.x, b.y, x2, y2);
    col.addColorStop(0, rgba(ice, 0.88 * alpha));
    col.addColorStop(0.70, rgba(ice, 0.63 * alpha));
    col.addColorStop(1, rgba(ice, 0.23 * alpha));
    c.strokeStyle = col; c.lineWidth = Math.max(2 * px, b.width * 0.25);
    c.beginPath(); c.moveTo(b.x, b.y); c.lineTo(x2, y2); c.stroke();
    c.strokeStyle = rgba('#effaff', 0.73 * alpha); c.lineWidth = px;
    c.stroke();
    c.strokeStyle = rgba(ice, (b.aux ? 0.29 : 0.22) * alpha); c.lineWidth = 0.8 * px;
    c.beginPath();
    for (const sign of [-1, 1]) {
      const offset = sign * b.width / 2;
      c.moveTo(b.x - dy * offset, b.y + dx * offset);
      c.lineTo(x2 - dy * offset, y2 + dx * offset);
    }
    c.stroke();
    if (!quiet) {
      const n = b.aux ? 3 : 5;
      c.strokeStyle = rgba('#d8f7ff', 0.65 * alpha); c.lineWidth = 0.9 * px; c.beginPath();
      for (let i = 0; i < n; i++) {
        const u = (age * 1.8 + i / n) % 1, x = b.x + u * dx * b.range, y = b.y + u * dy * b.range;
        const len = b.width * 0.32, depth = Math.min(3.8 * px, len);
        c.moveTo(x - dy * len - dx * depth, y + dx * len - dy * depth);
        c.lineTo(x, y);
        c.lineTo(x + dy * len - dx * depth, y - dx * len - dy * depth);
      }
      c.stroke();
    }
  }
  c.restore();
}
WD.cryo = drawCryo; WD.zero = drawCryo; WD.cryofork = drawCryo;

function updateCryoField() {
  if (!hasBranch('back', 'J') || P.look.parts.back.branch !== 'J' || P.split ||
      G.time < (P.cryoFieldReadyAt || 0) || G.areas.some(a => a.kind === 'cryoField' && a.life > 0)) return;
  const rank = P.parts.back.rank, stage = CRYO_FIELD_STAGES[rank - 3];
  const mode = moduleVariant('cryofield', P.parts.back.variant)?.id;
  const { x, y } = P, r = stage.radius * (mode === 'wide' ? 1.17 : mode === 'reserve' ? 0.80 : 1);
  const life = stage.life * (mode === 'wide' ? 0.86 : mode === 'reserve' ? 1.35 : 1);
  let nearby = false;
  eachEnemyIn(x, y, r, e => {
    if (groundedCombatTarget(e) && d2(x, y, e.x, e.y) <= r ** 2) { nearby = true; return true; }
  });
  if (!nearby) { P.cryoFieldReadyAt = G.time + 0.15; return; }

  spawnArea('cryoField', x, y, { r, life, rank, stage, nextPulse: CRYO_FIELD_TICK, frozen: new Set(), echoPending: mode === 'echo' });
  P.cryoFieldReadyAt = G.time + stage.cooldown + (mode === 'echo' ? 1.25 : 0);
  P.look.cryoFieldFiredAt = G.time;
  invalidateRobotGeometry(P);
  const { an, pa } = playerPoints();
  const port = an.cryoFieldPort || pa.cryoFieldPort, aux = rank === 5 && (an.cryoFieldAux || pa.cryoFieldAux);
  if (port) cryoFieldCast(x + port.x, y + upY(port.y), x, y, r, CRYO_FIELD_COLOR);
  if (aux) cryoFieldCast(x + aux.x, y + upY(aux.y), x, y, r, CRYO_FIELD_COLOR);
  AUDIO.sfx('freeze');
}

/* ---------- Рельсотрон ---------- */
function railShot(w, ang, dmg, width, length, kb, stun) {
  const m = muzzleWorld(w), x = m.x, y = m.y;
  const col = w.id === 'longrail' ? EVOS.longrail.color : '#9fd8ff';
  fired(w);
  FX.light(x, y, 70, col, 0.28);
  const ik = linkK('icebreak');
  lineEnemies(x, y, ang, length, width, e => {
    const frozen = e.st.freezeT > 0, cold = frozen || e.st.chillT > 0;
    hitEnemy(e, dmg, ik ? { src: w.id, kb, kx: Math.cos(ang), ky: Math.sin(ang), stun: stun || 0, chill: 0.3, frost: 30, freeze: 1.2 } : { src: w.id, kb, kx: Math.cos(ang), ky: Math.sin(ang), stun: stun || 0 });
    FX.sparks(e.x, e.y, 3, ik ? '#bff6ff' : '#eaf6ff', 220, ang, 0.6, 0.25);
    if (ik && cold) {
      hitEnemy(e, dmg * (frozen ? 3 : 1.5) * ik, { src: 'link_icebreak', nocrit: true });
      if (frozen) {
        FX.shards(e.x, e.y, 12, '#dff8ff', 260); AUDIO.sfx('clank');
        eachEnemyIn(e.x, e.y, 64 * P.stats.area, n => { if (n !== e) hitEnemy(n, dmg * 0.4 * ik, { src: 'link_icebreak', nocrit: true, chill: 0.3, frost: 30 }); });
      }
    }
  });
  FX.rail(x, y, x + Math.cos(ang) * length, y + Math.sin(ang) * length, width, 0.3, col);
  FX.dot(x, y, 0, 0, 0.1, 6, '#ffffff', 0);
  FX.addShake(3);
  P.fire = 1;
  AUDIO.sfx('rail');
}

function railTargets(nearest, count, range) {
  if (!linkK('icebreak')) return nearest;
  const cold = G.enemies.filter(e => targetable(e) && !e.inv &&
    (e.st.freezeT > 0 || e.st.chillT > 0) && d2(e.x, e.y, P.x, P.y) < range ** 2);
  cold.sort((a, b) => Number(b.st.freezeT > 0) - Number(a.st.freezeT > 0) ||
    d2(a.x, a.y, P.x, P.y) - d2(b.x, b.y, P.x, P.y));
  const targets = new Set([...cold, ...nearest]);
  return Array.from(targets).slice(0, count);
}

WB.rail = (w, dt, spd) => {
  const p = w.p, st = w.st;
  if (st.charge > 0) {
    st.charge -= dt * spd;
    if (st.charge <= 0) for (const a of st.angs) railShot(w, a, p.dmg, p.width, p.length, p.kb, p.stun);
    return;
  }
  if (!cdReady(w, dt, spd)) return;
  const tg = railTargets(nearestK(P.x, P.y, p.amount, 700), p.amount, 700);
  if (!tg.length) { w.t = 0.2; return; }
  st.angs = tg.map(aimAt);
  while (st.angs.length < p.amount) st.angs.push(st.angs[0] + Math.PI * (st.angs.length % 2 ? 1 : 0.5));
  st.charge = 0.22; w.t = p.cd;
  AUDIO.sfx('charge');
};
// зарядка рельсы: две пунктирные направляющие сходятся к линии выстрела, у излучателя смыкаются три дуги-конденсатора
WF.rail = (c, w) => {
  const st = w.st, p = w.p;
  if (!(st.charge > 0) || !st.angs) return;
  const precision = w.id === 'longrail', col = precision ? EVOS.longrail.color : '#9fd8ff';
  const m = muzzleWorld(w), u = ease.outCubic(clamp(1 - st.charge / (precision ? p.windup : .22), 0, 1));
  c.save(); c.globalCompositeOperation = 'lighter'; c.lineCap = 'round';
  c.setLineDash([10, 8]); c.lineDashOffset = -G.time * 300;
  c.strokeStyle = rgba(col, 0.25 + 0.5 * u); c.lineWidth = 1;
  for (const a of st.angs) {
    const ca = Math.cos(a), sa = Math.sin(a), hw = p.width * 1.4 * (1 - u) + 1, L = precision ? p.length : 900;
    c.beginPath();
    c.moveTo(m.x - sa * hw, m.y + ca * hw); c.lineTo(m.x - sa * hw + ca * L, m.y + ca * hw + sa * L);
    c.moveTo(m.x + sa * hw, m.y - ca * hw); c.lineTo(m.x + sa * hw + ca * L, m.y - ca * hw + sa * L);
    c.stroke();
  }
  c.setLineDash([]);
  c.strokeStyle = rgba('#ffffff', 0.55 + 0.45 * u); c.lineWidth = 1.2;
  const r = 10 - 6 * u;
  for (let i = 0; i < 3; i++) { const a0 = G.time * 14 + i * TAU / 3; c.beginPath(); c.arc(m.x, m.y, r, a0, a0 + 1.3); c.stroke(); }
  c.restore();
};
WB.lance = (w, dt, spd) => {
  const p = w.p;
  if (!cdReady(w, dt, spd)) return;
  const nearest = nearestEnemy(P.x, P.y, 800);
  const [t] = railTargets(nearest ? [nearest] : [], 1, 800);
  if (!t) { w.t = 0.2; return; }
  railShot(w, aimAt(t), p.rail * P.stats.might, p.width, p.length, 120, 0.4);
  // удары ложатся розеткой вокруг самого плотного скопления, а не друг на друга; с небольшим разбросом по времени
  const d0 = densestPoint(0, 6) || randomOnScreen(), R = p.radius * p.area, a0 = gameRand(0, TAU);
  if (d0) for (let i = 0; i < p.amount; i++) {
    const an = a0 + i * TAU / Math.max(1, p.amount - 1), off = i === 0 ? 0 : R * 1.15;
    spawnArea('strike', d0.x + Math.cos(an) * off + gameRand(-8, 8), d0.y + Math.sin(an) * off + gameRand(-8, 8), { r: R, life: 0.9 + i * 0.08, delay: 0.6 + i * 0.08, dmg: p.dmg, src: w.id });
  }
  w.t = p.cd;
};

WB.longrail = (w, dt, spd) => {
  if (w.hidden) return;
  const {p, st} = w, m = muzzleWorld(w);
  function usable(e) {
    return e && targetable(e) && !e.inv && d2(m.x, m.y, e.x, e.y) <= p.reach ** 2;
  }
  function lock() {
    const leading = G.airRaid?.leader;
    const nearest = targetInLane(m, p.reach);
    const [cold] = railTargets(nearest ? [nearest] : [], 1, p.reach);
    st.target = usable(leading) ? leading : usable(cold) ? cold : nearest;
  }
  if (st.charge > 0) {
    if (!usable(st.target)) lock();
    if (st.target) st.angs[0] = Math.atan2(st.target.y - m.y, st.target.x - m.x);
    st.charge -= dt * spd;
    if (st.charge <= 0 && st.target) railShot(w, st.angs[0], p.dmg, p.width, p.length, p.kb, 0);
    return;
  }
  if (!cdReady(w, dt, spd)) return;
  lock();
  if (!st.target) { w.t = .15; return; }
  st.angs = [Math.atan2(st.target.y - m.y, st.target.x - m.x)];
  st.charge = p.windup;
  w.t = p.cd;
  AUDIO.sfx('charge');
};
WF.longrail = WF.rail;

/* ---------- Пила-диск ---------- */
WB.saw = (w, dt, spd) => {
  if (!cdReady(w, dt, spd)) return;
  const p = w.p, relay = w.id === 'relaySaw', tg = nearestK(P.x, P.y, p.amount, 420);
  if (relay && (w.st.outN || 0) > 0) return;
  if (!tg.length) { w.t = 0.2; return; }
  const m = muzzleWorld(w);
  for (let i = 0; i < (relay ? Math.min(2, tg.length) : p.amount); i++) {
    const t = tg[i % tg.length], a = Math.atan2(t.y - m.y, t.x - m.x);
    spawnProj('saw', m.x, m.y, Math.cos(a) * p.speed, Math.sin(a) * p.speed,
      { dmg: p.dmg, pierce: 999, r: p.size * p.area, life: 5, src: w.id, target: t, bounces: p.bounces, speed: p.speed, corrode: p.corrode || 0, kb: 50, rot: 0, sawStage: workshopWeaponStage(w), w, relay, seek: p.seek || 260 });
    w.st.outN = (w.st.outN || 0) + 1;
  }
  fired(w, 0.8);
  w.t = p.cd; AUDIO.sfx('saw');
};
WB.relaySaw = WB.saw;
WB.sawmill = (w, dt, spd) => {
  if (!cdReady(w, dt, spd)) return;
  const p = w.p;
  for (let i = 0; i < p.amount; i++) {
    const a = i * TAU / p.amount + gameRand(-0.3, 0.3);
    const m = muzzleWorld(w);
    spawnProj('bigsaw', m.x, m.y, Math.cos(a) * p.speed, Math.sin(a) * p.speed,
      { dmg: p.dmg, r: p.size * p.area, life: p.dur, src: w.id, icd: p.icd, icdKey: 'sm', kb: 60, rot: 0, pierce: 1, sawStage: workshopWeaponStage(w), w });
    w.st.outN = (w.st.outN || 0) + 1;
  }
  w.t = p.cd; AUDIO.sfx('saw');
};

/* ---------- Нанорой ---------- */
function auraUpdate(w, dt, spd, isGoo) {
  const p = w.p, st = w.st, R = p.radius * p.area;
  if (isGoo) { P.gooOn = true; P.gooR = R; }
  st.tick = (st.tick || 0) - dt * spd;
  if (st.tick > 0) return;
  st.tick = p.tick;
  // укус: нанит бросается к машине, на ней вспыхивает шестиугольник коррозии
  const col = isGoo ? EVOS.goo.color : WEAPONS.nanites.color, cy = P.y - 14 * vfxCp();
  let darts = 0;
  eachEnemyIn(P.x, P.y, R, e => {
    hitEnemy(e, p.dmg, { src: w.id, corrode: p.corrode, nocrit: true }); if (p.leech) leech(p.leech);
    if (darts < (isGoo ? 5 : 3) && Math.random() < 0.5) {
      darts++; const a = Math.atan2(e.y - P.y, e.x - P.x) + rand(-0.6, 0.6);
      FX.beam(P.x + Math.cos(a) * R * 0.55, cy + Math.sin(a) * R * 0.22, e.x, e.y - 3, 1, 0.12, col); FX.hexRing(e.x, e.y - 3, 1.5, 7, 0.2, col, 1);
    }
  });
}
WB.nanites = (w, dt, spd) => auraUpdate(w, dt, spd, false);
WB.goo = (w, dt, spd) => auraUpdate(w, dt, spd, true);
WB.repairSwarm = (w, dt) => {
  const { tick, radius, area, dmg, corrode, repair } = w.p;
  w.st.tick = (w.st.tick || 0) - dt;
  if (w.st.tick > 0) return;
  w.st.tick = tick;
  const m = muzzleWorld(w), color = EVOS.repairSwarm.color;
  let repaired = 0;
  eachEnemyIn(P.x, P.y, radius * area, e => {
    if (!targetable(e)) return;
    const canRepair = repaired < 3 && ordinaryGroundEnemy(e);
    const damaged = hitEnemy(e, dmg, { src: w.id, corrode, nocrit: true });
    if (!canRepair || damaged <= 0) return;
    repaired++;
    FX.beam(e.x, bodyY(e), m.x, m.y, 1.1, 0.13, color);
  });
  if (repaired) {
    heal(repair * repaired);
    fired(w, 0.5);
    FX.hexRing(m.x, m.y, 3, 10, 0.19, color, 1.4);
  }
};
function drawAuraCloud(c, w, col, n) {
  const R = w.p.radius * w.p.area, t = G.time;
  c.save(); c.globalCompositeOperation = 'lighter';
  const g = c.createRadialGradient(P.x, P.y, R * 0.2, P.x, P.y, R);
  g.addColorStop(0, rgba(col, 0.02)); g.addColorStop(0.8, rgba(col, 0.09)); g.addColorStop(1, rgba(col, 0));
  c.fillStyle = g; c.beginPath(); c.arc(P.x, P.y, R, 0, TAU); c.fill();
  c.fillStyle = rgba(col, 0.75);
  for (let i = 0; i < n; i++) {
    const a = t * (0.6 + (i % 5) * 0.15) * (i % 2 ? 1 : -1) + i * 2.399;
    const rr = R * (0.25 + ((i * 0.618) % 1) * 0.75) + Math.sin(t * 3 + i) * 4;
    const s = 1 + (i % 3) * 0.5;
    c.fillRect(P.x + Math.cos(a) * rr - s / 2, P.y + Math.sin(a) * rr - s / 2, s, s);
  }
  c.restore();
}
WD.nanites = (c, w) => nanoSwarm(c, P.x, P.y, w.p.radius * w.p.area, WEAPONS.nanites.color, 30, G.time, false, 14, 3);
WF.nanites = (c, w) => nanoSwarm(c, P.x, P.y, w.p.radius * w.p.area, WEAPONS.nanites.color, 30, G.time, true, 14, 3);
WD.goo = (c, w) => nanoSwarm(c, P.x, P.y, w.p.radius * w.p.area, EVOS.goo.color, 46, G.time, false, 14, 4);
WF.goo = (c, w) => nanoSwarm(c, P.x, P.y, w.p.radius * w.p.area, EVOS.goo.color, 46, G.time, true, 14, 4);
WD.repairSwarm = (c, w) => nanoSwarm(c, P.x, P.y, w.p.radius * w.p.area, EVOS.repairSwarm.color, 18, G.time, false, 14, 3);
WF.repairSwarm = (c, w) => nanoSwarm(c, P.x, P.y, w.p.radius * w.p.area, EVOS.repairSwarm.color, 18, G.time, true, 14, 3);

/* ---------- Ударная волна ---------- */
function emitShockRing(w, R, impactOrdinal) {
  const { dmg, kb, stun } = w.p, col = weaponDef(w).color;
  spawnArea('ring', P.x, P.y, { r: 0, maxR: R, life: 0.36, dmg, kb, stun: stun || 0,
    src: w.id, hits: new Set(), col, rot: rand(0, TAU), impactOrdinal });
  AUDIO.sfx('thump');
  P.fire = 1; P.squash = 1;
  for (const w of P.weapons) if (baseOf(w) === 'shock') fired(w);
  if (w.anim) w.anim.shockIndex = impactOrdinal;
  if (!reduceGameMotion()) FX.light(P.x, P.y, Math.min(42, R * 0.34), col, 0.16, 0.16);
}
function emitSeismicFissures(w, R) {
  const p = w.p, off = gameRand(0, TAU), length = R * 1.1, width = 22;
  const x = P.x, y = P.y + 8;
  for (let i = 0; i < p.fissures; i++) {
    const a = off + i * TAU / p.fissures;
    FX.crack(x, y, a, length, width, '#ff9856', 0.68);
    lineEnemies(x, y, a, length, width, e => { hitEnemy(e, p.fdmg * P.stats.might, { src: w.id, stun: 0.5 }); });
  }
  if (!reduceGameMotion()) FX.addShake(4);
  AUDIO.sfx('boom', { big: true });
}
WB.shock = WB.seismic = (w, dt, spd) => {
  const p = w.p, st = w.st, radius = p.radius * p.area, evolved = w.id === 'seismic';
  if (st.q > 0) {
    st.qt -= dt * spd;
    if (st.qt <= 0) {
      st.q--;
      st.qt = shockPulseInterval(evolved);
      emitShockRing(w, radius, st.shockOrdinal++);
    }
  }
  if (cdReady(w, dt, spd)) {
    st.shockAwaitingTarget = !nearestEnemy(P.x, P.y, radius * (evolved ? 1.2 : 1.3));
    if (st.shockAwaitingTarget) w.t = 0.2;
    else {
      st.q = p.amount; st.qt = 0; st.shockOrdinal = 0; w.t = p.cd;
      if (evolved) emitSeismicFissures(w, radius);
    }
  }
  if (w.anim) {
    const timeLeft = st.q > 0 ? st.qt : st.shockAwaitingTarget ? Infinity : w.t;
    const lead = st.q > 0 ? .09 : .16;
    w.anim.shockLead = clamp(1 - timeLeft / (lead * spd), 0, 1);
    w.anim.shockNext = st.q > 0 ? st.shockOrdinal : 0;
  }
};

function faultlineOrigin(angle) {
  return { x: P.x + Math.cos(angle) * 15, y: P.y + Math.sin(angle) * 15 };
}

WB.faultline = (w, dt, spd) => {
  if (w.hidden) return;
  const { st, p, anim } = w;
  if (st.faultAngle !== undefined) {
    st.faultWind -= dt * spd;
    anim.shockLead = clamp(1 - st.faultWind / p.windup, 0, 1);
    if (st.faultWind > 0) return;
    const angle = st.faultAngle, point = faultlineOrigin(angle);
    spawnArea('faultline', point.x, point.y, {
      r: p.width * Math.sqrt(p.area) / 2, life: p.travel + .26, distance: p.range,
      travel: p.travel, angle, reach: 0, dmg: p.dmg, kb: p.kb, stun: p.stun,
      hits: new Set(), src: w.id, col: weaponDef(w).color,
    });
    delete st.faultAngle;
    anim.shockLead = 0;
    fired(w);
    const piston = muzzleWorld(w);
    FX.beam(piston.x,piston.y,point.x,point.y,1.4,.15,weaponDef(w).color);
    AUDIO.sfx('thump');
    P.fire = 1; P.squash = 1;
    w.t = p.cd;
    return;
  }
  if (!cdReady(w, dt, spd)) return;
  const target = groundWeaponTarget(P.x, P.y, p.range);
  if (!target) { w.t = .16; return; }
  st.faultAngle = aimAt(target);
  st.faultWind = p.windup;
};

WG.faultline = (c, w) => {
  const { p, st } = w;
  if (st.faultAngle === undefined) return;
  const { x, y } = faultlineOrigin(st.faultAngle);
  drawFaultlineLane(c, x, y, st.faultAngle, p.range, p.width * Math.sqrt(p.area) / 2, weaponDef(w).color,
    clamp(1 - st.faultWind / p.windup, 0, 1), false, 1);
};

/* ===== Снаряды ===== */
const TRIGON_STAGES = [
  { radius: 11, bend: 14 },
  { radius: 14, bend: 21 },
  { radius: 17, bend: 30 },
  { radius: 18, bend: 32, secondaryBend: 18 },
];
const LONG_CONTOUR_FLIGHT = { radius: 21, bend: 56, returnSweep: 0.58 };
const TRIGON_RELOAD = 0.18;

function fireTriangle(w, dt, spd) {
  const ready = cdReady(w, dt, spd), p = w.p, st = w.st;
  if (w.hidden || st.triangle) return;
  const secondary = st.repeatAt !== undefined;
  if (secondary ? G.time < st.repeatAt : !ready) return;
  const index = Number(secondary), m = triangleMount(w, index);
  const target = nearestEnemy(m.x, m.y, p.range);
  if (!target && !secondary) { w.t = 0.2; return; }

  const stage = workshopWeaponStage(w);
  const shape = w.id === 'longcurve' ? LONG_CONTOUR_FLIGHT : TRIGON_STAGES[stage - 1];
  const edition = w.lvl >= MODULE_VARIANTS.trigon.minRank && moduleVariant('trigon', w.variant);
  const bend = secondary ? shape.secondaryBend : shape.bend;
  const angle = target ? Math.atan2(target.y - m.y, target.x - m.x) : st.angle;
  st.angle = angle;
  delete st.repeatAt;
  if (!secondary) w.t = p.cd;
  st.triangle = spawnProj('trigon', m.x, m.y, 0, 0, {
    stage, phase: 'out', secondary, w, src: w.id, noHit: true, life: 7.5, editionGrade: edition?.rarity,
    dmg: p.dmg * (secondary ? 0.5 : 1), col: weaponDef(w).color,
    r: shape.radius * Math.sqrt(p.area), rot: angle, speed: p.speed, bend,
    returnSweep: shape.returnSweep, returnMultiplier: (p.returnMultiplier || 1) * (p.returnScale || 1),
    outboundScale: p.outboundScale || 1,
    dirX: Math.cos(angle), dirY: Math.sin(angle), side: (w.slot === 'armL' ? -1 : 1) * (secondary ? -1 : 1),
    homeX: m.x, homeY: m.y, reach: p.range - bend, travel: 0, turn: 0,
    outHits: new Set(), backHits: new Set(), tr: [],
  });
  w.anim.out = 1;
  w.anim.triangleIndex = index;
  invalidateRobotGeometry(P);
  fired(w, secondary ? 0.4 : 0.6);
  triangleLaunchCue(st.triangle);
  AUDIO.sfx('swing');
}
WB.trigon = fireTriangle;
WB.triad = fireTriangle;
WB.longcurve = fireTriangle;

function triangleMount(w, index) {
  return muzzleWorld(w, w.slot + 'Triangle' + index);
}

function seatTriangle(p, caught) {
  const w = p.w;
  if (w.st.triangle !== p) return;
  delete w.st.triangle;
  w.anim.out = 0;
  invalidateRobotGeometry(P);
  if (!caught) return;
  if (w.id === 'triad' && !p.secondary) w.st.repeatAt = G.time + TRIGON_RELOAD;
  triangleLatchCue(p);
  AUDIO.sfx('clank');
}

function triangleContacts(p, x, y, hits) {
  // Sweep the whole step, then deduplicate contact with a multipart boss for this pass.
  eachEnemyOnSegment(x, y, p.x, p.y, p.r, (e, distance) => {
    const identity = e.parent || e;
    if (e.phased || e.inv || identity.inv || hits.has(identity)) return;
    hits.add(identity);
    const returning = hits === p.backHits;
    const boost = returning ? triangleReturnDamage(e) : 1;
    const damage = p.dmg * boost * (returning ? p.returnMultiplier : p.outboundScale);
    if (hitEnemy(e, damage, { src: p.src, kb: 25 }) > 0) {
      if (boost > 1) showTechnique('returnCut', e);
      triangleCutCue(p, e, x, y, distance);
    }
  });
}

function stepTriangle(p, dt) {
  if (p.w.st.triangle !== p || !P.weapons.includes(p.w)) { p.dead = true; return; }
  const phase = p.phase, x = p.x, y = p.y;
  const bank = phase === 'turn' ? Math.sin(Math.PI * p.turn) : 0;
  if (phase === 'out') {
    p.travel = Math.min(p.reach, p.travel + dt * p.speed);
    p.x = p.homeX + p.dirX * p.travel;
    p.y = p.homeY + p.dirY * p.travel;
    if (p.travel === p.reach) p.phase = 'turn';
  } else if (phase === 'turn') {
    p.turn = Math.min(1, p.turn + dt * p.speed / (Math.PI * p.bend));
    const a = p.turn * Math.PI, along = p.reach + Math.sin(a) * p.bend;
    const across = (1 - Math.cos(a)) * p.bend * 0.6 * p.side;
    p.x = p.homeX + p.dirX * along - p.dirY * across;
    p.y = p.homeY + p.dirY * along + p.dirX * across;
    if (p.turn === 1) p.phase = 'back';
  } else {
    const mount = triangleMount(p.w, Number(p.secondary));
    const { x: tx, y: ty } = mount;
    const distance = Math.hypot(tx - x, ty - y);
    // Catch up even if the runner has chained several phase dashes.
    const pursuit = Math.max(0, p.t - 3) * P.stats.speed * 0.5;
    const step = (Math.max(p.speed * 1.25, P.stats.speed * 1.65 + 90) + pursuit) * dt;
    if (distance <= step) {
      p.x = tx; p.y = ty; p.dead = true;
    } else if (p.returnSweep) {
      // Start outside the straight path to the moving wrist and straighten before docking.
      const bearing = Math.atan2(ty - y, tx - x) - p.side * p.returnSweep * seg(distance, 26, 220);
      p.x += Math.cos(bearing) * step;
      p.y += Math.sin(bearing) * step;
    } else {
      const ratio = step / distance;
      p.x += (tx - x) * ratio;
      p.y += (ty - y) * ratio;
    }
  }

  triangleContacts(p, x, y, phase === 'back' ? p.backHits : p.outHits);
  if (p.dead) { seatTriangle(p, true); return; }
  if (d2(x, y, p.x, p.y) < 1e-6) return;
  const desired = Math.atan2(p.y - y, p.x - x);
  const rotation = p.rot;
  p.rot += Math.atan2(Math.sin(desired - rotation), Math.cos(desired - rotation)) * Math.min(1, dt * 19);
  p.tr.unshift({ x, y, rotation, bank });
  if (p.tr.length > 14) p.tr.pop();
}

/* ---------- Электромагнит: хватает врагов, крутит и швыряет в толпу ---------- */
function magnetAnchor(w, k, n) {
  const m = muzzleWorld(w), a = (w.st.magnetAim ?? P.aim) + (n > 1 ? (k / (n - 1) - 0.5) * 1.2 : 0);
  return { x: m.x + Math.cos(a) * 26, y: m.y + Math.sin(a) * 26 };
}
const magnetable = e => e.alive && !e.boss && !e.parent && !e.elite && !e.mag && !e.T.prop && e.T.ai !== 'node' && e.T.ai !== 'nest';
WB.magnet = (w, dt, spd) => {
  const linear = w.id === 'magRail', st = w.st;
  if (linear && st.magnetAim !== undefined && !st.magnetLoad?.alive) {
    delete st.magnetAim;
    delete st.magnetLoad;
  }
  if (!cdReady(w, dt, spd)) return;
  const p = w.p, R = p.range * p.area, cand = [];
  eachEnemyIn(P.x, P.y, R, e => { if (magnetable(e) && (!linear || ordinaryGroundEnemy(e))) cand.push(e); });
  if (!cand.length) { w.t = 0.25; return; }
  cand.sort((a, b) => d2(a.x, a.y, P.x, P.y) - d2(b.x, b.y, P.x, P.y));
  const n = linear ? 1 : Math.min(p.amount, cand.length);
  if (linear) {
    st.magnetAim = Math.hypot(P.vx, P.vy) > 10 ? Math.atan2(P.vy, P.vx) : P.aim;
    st.magnetLoad = cand[0];
  }
  for (let k = 0; k < n; k++) cand[k].mag = { w, k, n, t: 0, ph: 'pull', hits: new Set(), linear };
  for (const g of G.gems) if (!g.mag && d2(g.x, g.y, P.x, P.y) < (R * 1.6) ** 2) g.mag = true;
  fired(w, 0.8); w.t = p.cd; AUDIO.sfx('charge');
  // импульс захвата: два кольца полюсов сжимаются к корпусу одно за другим
  FX.ring(P.x, P.y, R, 12, 0.3, '#ff5a6e', 1.4);
  FX.later(0.07, () => FX.ring(P.x, P.y, R * 0.92, 12, 0.3, '#5aa8ff', 1.4));
};
WB.magRail = WB.magnet;
// Магнитная буря: враги на орбите таранят остальных, раз в цикл разлетаются во все стороны
WB.magstorm = (w, dt, spd) => {
  const p = w.p, st = w.st, R = p.orbit * p.area;
  st.a = (st.a || 0) + p.rot * dt * spd;
  st.ring = (st.ring || []).filter(e => e.alive && e.mag && e.mag.w === w && e.mag.ph === 'orbit');
  st.pullT = (st.pullT || 0) - dt * spd;
  if (st.ring.length < p.amount && st.pullT <= 0) {
    st.pullT = 0.18;
    let best = null, bd = (p.range * p.area) ** 2;
    eachEnemyIn(P.x, P.y, p.range * p.area, e => { if (!magnetable(e)) return; const d = d2(e.x, e.y, P.x, P.y); if (d < bd) { bd = d; best = e; } });
    if (best) { best.mag = { w, ph: 'orbit', t: 0, hits: new Set() }; st.ring.push(best); }
    for (const g of G.gems) if (!g.mag && d2(g.x, g.y, P.x, P.y) < (p.range * 1.3) ** 2) g.mag = true;
  }
  st.ring.forEach((e, i) => { const a = st.a + i * TAU / Math.max(1, st.ring.length); e.mag.tx = P.x + Math.cos(a) * R; e.mag.ty = P.y - 4 + Math.sin(a) * R; });
  st.c = (st.c === undefined ? p.cycle : st.c) - dt * spd;
  if (st.c <= 0) {
    st.c = p.cycle;
    if (st.ring.length) {
      for (const e of st.ring) { const a = Math.atan2(e.y - P.y, e.x - P.x); e.mag = { w, ph: 'fly', t: 0, vx: Math.cos(a) * p.speed, vy: Math.sin(a) * p.speed, hits: new Set() }; }
      st.ring = []; FX.ring(P.x, P.y, R, R * 2.6, 0.4, '#ff9aa6', 5); AUDIO.sfx('dash'); fired(w, 1);
    }
  }
};
// поле магнита: две силовые линии (красный и синий полюс) выгибаются в разные стороны и плавно «дышат»;
// по ним бегут светлые штрихи потока — от врага к модулю; на враге — две встречные дуги захвата
function drawMagnetArcs(c, w) {
  const m = muzzleWorld(w), t = G.time;
  c.save(); c.globalCompositeOperation = 'lighter'; c.lineWidth = 1.1; c.lineCap = 'round';
  for (const e of G.enemies) {
    if (!e.mag || e.mag.w !== w || e.mag.ph === 'fly') continue;
    const ex = e.x, ey = bodyY(e), dx = ex - m.x, dy = ey - m.y, L = Math.hypot(dx, dy) || 1, nx = -dy / L, ny = dx / L;
    const b = Math.min(24, L * 0.3) * (0.8 + 0.2 * Math.sin(t * 6 + (e.id || 0)));
    for (let k = 0; k < 2; k++) {
      const sd = k ? 1 : -1, cx = (m.x + ex) / 2 + nx * b * sd, cy = (m.y + ey) / 2 + ny * b * sd;
      c.beginPath(); c.moveTo(m.x, m.y); c.quadraticCurveTo(cx, cy, ex, ey);
      c.strokeStyle = k ? 'rgba(90,168,255,0.7)' : 'rgba(255,90,110,0.7)'; c.setLineDash([]); c.stroke();
      c.strokeStyle = k ? 'rgba(205,230,255,0.9)' : 'rgba(255,210,216,0.9)'; c.setLineDash([3, 11]); c.lineDashOffset = t * 60; c.stroke();
    }
    c.setLineDash([]);
    const r = (e.r || 10) + 5;
    c.strokeStyle = 'rgba(255,90,110,0.85)'; c.beginPath(); c.arc(ex, ey, r, t * 5, t * 5 + 1.6); c.stroke();
    c.strokeStyle = 'rgba(90,168,255,0.85)'; c.beginPath(); c.arc(ex, ey, r, -t * 5 + Math.PI, -t * 5 + Math.PI + 1.6); c.stroke();
  }
  c.restore();
}
WD.magnet = drawMagnetArcs;
WD.magRail = drawMagnetArcs;
WD.magstorm = (c, w) => {
  drawMagnetArcs(c, w);
  const p = w.p, R = p.orbit * p.area;
  c.save(); c.globalCompositeOperation = 'lighter'; c.strokeStyle = rgba('#ff9aa6', 0.22); c.lineWidth = 1; c.setLineDash([6, 6]);
  c.beginPath(); c.arc(P.x, P.y - 4, R, (w.st.a || 0), (w.st.a || 0) + TAU); c.stroke(); c.restore();
};
// шаг удерживаемого врага: подтягивание, удержание, орбита, полёт; true — обычный ИИ пропускается
function magnetStep(e, dt) {
  const M = e.mag, w = M.w, p = w.p;
  if (!P.weapons.includes(w)) { e.mag = null; return false; }
  M.t += dt; e.vx = e.vy = 0; e.kbx = e.kby = 0; e.ang = (e.ang || 0) + dt * 12;
  if (M.ph === 'pull' || M.ph === 'hold' || M.ph === 'orbit') {
    let tx, ty;
    if (M.ph === 'orbit') { tx = M.tx === undefined ? e.x : M.tx; ty = M.ty === undefined ? e.y : M.ty; }
    else { const an = magnetAnchor(w, M.k, M.n), sp = M.t * 9 + M.k * TAU / M.n; tx = an.x + Math.cos(sp) * 12; ty = an.y + Math.sin(sp) * 12; }
    const k = 1 - Math.exp(-dt * (M.ph === 'pull' ? 9 : 16));
    e.x += (tx - e.x) * k; e.y += (ty - e.y) * k;
    if (M.ph === 'orbit') eachEnemyIn(e.x, e.y, e.r + 6, o => { if (o !== e && !o.mag && icdOk(o, 'ms' + e.id, 0.35)) { hitEnemy(o, p.dmg * 0.5, { src: w.id, kb: 180 }); FX.sparks(o.x, o.y, 2, '#ffd0d6', 160); } });
    if (M.ph === 'pull' && M.t > 0.35) M.ph = 'hold';
    if (M.ph === 'hold' && M.t > 0.62) {
      let best = null, bd = 460 * 460;
      for (const o of G.enemies) { if (o === e || o.mag || !o.alive || o.T.prop) continue; const d = d2(o.x, o.y, e.x, e.y); if (d < bd) { bd = d; best = o; } }
      const a = M.linear ? w.st.magnetAim ?? P.aim : best ? Math.atan2(best.y - e.y, best.x - e.x) : P.aim;
      M.ph = 'fly'; M.t = 0; M.vx = Math.cos(a) * p.speed; M.vy = Math.sin(a) * p.speed;
      if (M.linear) {
        delete w.st.magnetAim;
        delete w.st.magnetLoad;
        fired(w, 1);
        FX.beam(e.x, bodyY(e), e.x + Math.cos(a) * 55, bodyY(e) + Math.sin(a) * upY(55), 2, 0.19, EVOS.magRail.color);
      }
      FX.sparks(e.x, e.y, 6, '#ff9aa6', 220); AUDIO.sfx('dash');
    }
    return true;
  }
  e.x += M.vx * dt; e.y += M.vy * dt;
  const meteor = linkK('meteor') > 0;
  // след полёта: у метеора — огонь, иначе чёткие штрихи назад по курсу
  if (meteor) { if (Math.random() < 0.6) FX.dot(e.x, e.y, 0, 0, 0.35, e.r * 0.9, Math.random() < 0.5 ? '#ffb35c' : '#ff5a1f', 0); }
  else if (Math.random() < 0.8) FX.sparks(e.x + rand(-e.r, e.r) * 0.5, bodyY(e) + rand(-e.r, e.r) * 0.3, 1, Math.random() < 0.5 ? '#ffb0bb' : '#b0d4ff', Math.hypot(M.vx, M.vy) * 0.35, Math.atan2(-M.vy, -M.vx), 0.12, 0.2);
  const l = Math.hypot(M.vx, M.vy) || 1;
  eachEnemyIn(e.x, e.y, e.r + 4, o => {
    if (o === e || o.mag || M.hits.has(o)) return;
    M.hits.add(o);
    hitEnemy(o, p.dmg, { src: w.id, kb: 240, kx: M.vx / l, ky: M.vy / l });
    if (e.alive) hitEnemy(e, p.dmg * 0.35, { src: w.id, nocrit: true });
    FX.sparks(o.x, o.y, 4, '#ffd0d6', 200);
  });
  if (M.t > 0.55 || !e.alive) {
    if (meteor) meteorBlast(e, w);
    if (e.alive) {
      hitEnemy(e, p.slam || p.dmg * 0.8, { src: w.id, nocrit: true });
      if (p.blast) { FX.explosion(e.x, e.y, p.blast, '#ff5a6e'); const x = e.x, y = e.y; eachEnemyIn(x, y, p.blast, o => { if (o !== e) hitEnemy(o, p.dmg * 0.6, { src: w.id, kb: 150 }); }); }
    }
    FX.hexRing(e.x, bodyY(e), 4, 26, 0.24, '#ff9aa6', 1.3);
    e.mag = null;
  }
  return true;
}
function spawnProj(kind, x, y, vx, vy, o) {
  const p = { kind, x, y, vx, vy, r: 4, dmg: 0, pierce: 1, life: 1, src: 'other', hits: null, dead: false, t: 0 };
  if (o) for (const k in o) p[k] = o[k];
  if (!isFinite(p.x) || !isFinite(p.y) || !isFinite(p.vx) || !isFinite(p.vy)) return p;
  if (p.pierce > 1 && !p.icd) p.hits = new Set();
  p.max = p.life;
  G.projs.push(p);
  return p;
}
function missileBoom(p, impact) {
  if (p.boomed) return;
  p.boomed = true;
  const salvo = p.salvo;
  if (salvo && !salvo.triggered && p.mw.id === p.src && impact && targetable(impact) && !impact.inv) {
    salvo.triggered = true;
    const pending = p.mw.st.rocketFollowups || (p.mw.st.rocketFollowups = []);
    pending.push({ at: G.time + 0.32, zone: { x: p.x, y: p.y, r: clamp(p.blast * 2.35, 95, 150) }, salvo });
  }
  if (p.src === 'skyguard') {
    interceptorImpact(p, impact);
    return;
  }
  let blast = p.blast, dmg = p.dmg, src = p.src;
  const fk = linkK('focus'), W = fk ? wellNear(p.x, p.y, 260) : null;
  if (W && d2(W.x, W.y, p.x, p.y) < (W.r + 14) ** 2) { blast *= 1.4; dmg *= 1 + fk; src = 'link_focus'; FX.ring(p.x, p.y, 6, blast, 0.3, '#b78bff', 3); }
  // компактный огненный шар; радиус поражения показывает тонкое кольцо взрыва
  missileBlast(p.x, p.y, blast, p.col || '#ff9a3d');
  AUDIO.sfx('boom');
  eachEnemyIn(p.x, p.y, blast, e => { hitEnemy(e, dmg, { src, kb: 120, kx: undefined }); });
  if (p.fire) spawnArea('fire', p.x, p.y, { r: p.blast * 0.55, life: 1.3, dmg: p.fire * P.stats.might, tick: 0.25, burn: 4 * P.stats.burn, src: p.src });
}

function interceptorImpact(p, impact) {
  const fk = linkK('focus'), well = !p.airLock && fk && wellNear(p.x, p.y, 240);
  const groundedFocus = well && d2(well.x, well.y, p.x, p.y) < (well.r + 14) ** 2;
  const radius = p.blast * (groundedFocus ? 1.4 : 1);
  const damage = p.dmg * (groundedFocus ? 1 + fk : 1), src = groundedFocus ? 'link_focus' : p.src;
  if (p.airLock) {
    const y = bodyY(impact);
    FX.star(impact.x, y, 7.5, '#efffff', .12);
    FX.ring(impact.x, y, radius * .32, radius, .24, p.col, 1.5);
    FX.sparks(impact.x, y, 7, p.col, 145, undefined, 0, .22);
  } else missileBlast(p.x, p.y, radius, p.col);
  AUDIO.sfx(p.airLock ? 'zap' : 'boom');
  eachEnemyIn(p.x, p.y, radius, e => {
    if (!isValidInterceptorTarget(e, p.airLock)) return;
    const multiplier = p.airLock ? (e === impact ? p.airMul : .65) : 1;
    hitEnemy(e, damage * multiplier, { src, kb: p.airLock ? 26 : 72 });
  });
}

function updateInterceptorFlight(p, dt) {
  if (!isValidInterceptorTarget(p.target, p.airLock)) {
    p.target = p.retargeted ? null : interceptorTargets(p.x, p.y, 280, p.airLock)[0] || null;
    p.retargeted = true;
    if (!p.target) p.life = Math.min(p.life, .16);
  }
  const target = p.target, speed = Math.min(p.speed, Math.hypot(p.vx, p.vy) + 1450 * dt);
  let a = Math.atan2(p.vy, p.vx);
  const distance = target ? Math.hypot(target.x - p.x, target.y - p.y) : 0;
  if (target) {
    const lead = clamp((distance - 46) / speed, 0, .16);
    const angle = Math.atan2(target.y + target.vy * lead - p.y, target.x + target.vx * lead - p.x);
    a += clamp(angDiff(a, angle), -p.turn * dt, p.turn * dt);
  }
  const ca = Math.cos(a), sa = Math.sin(a);
  p.vx = ca * speed; p.vy = sa * speed;
  const lift = p.airLock ? (target?.r || 14) * .5 + Math.min(16, distance * .09) : Math.min(21, distance * .18);
  p.h = lerp(p.h || 0, lift, Math.min(1, dt * 13));
  const k = p.rocketScale || 1.45;
  (p.tr || (p.tr = [])).unshift({ x: p.x - ca * MSL_TAIL * k, y: p.y - p.h * vfxCp() - sa * vfxSp() * MSL_TAIL * k });
  const length = reduceGameMotion() ? 9 : 13;
  if (p.tr.length > length) p.tr.length = length;
  if (!target) return;
  const advance = clamp((target.x - p.x) * ca + (target.y - p.y) * sa, 0, speed * dt);
  const x = p.x + ca * advance, y = p.y + sa * advance;
  if (d2(x, y, target.x, target.y) > (target.r + p.r) ** 2) return;
  p.x = x; p.y = y; p.vx = p.vy = 0;
  missileBoom(p, target);
  p.dead = true;
}
const PK = {
  arcCharge: {
    update(p) {
      const u = clamp(p.t / p.max, 0, 1);
      p.x = lerp(p.sx, p.tx, u);
      p.y = lerp(p.sy, p.ty, u);
      p.h = (1 - u) * p.h0 + Math.sin(Math.PI * u) * (p.focus ? 49 : 34);
    },
    expire(p) {
      arcChargeImpact(p.tx, p.ty, p.r, p.col, p.focus);
      if (p.centerPush) FX.ring(p.tx, p.ty, p.r * 0.18, p.r * 0.5, 0.24, MODULE_RARITIES.legendary.color, 1.6);
      AUDIO.sfx('boom');
      eachEnemyIn(p.tx, p.ty, p.r, e => {
        if (!groundedCombatTarget(e)) return;
        const distance = d2(p.tx, p.ty, e.x, e.y);
        if (distance > p.r ** 2) return;
        const force = p.focus && distance > p.focus ** 2 ? p.outerDamage : 1;
        const combo = p.src === 'grenade' ? 1 : grenadeInterruptDamage(e);
        const knockback = { src: p.src, kb: p.secondary ? 70 : 115 };
        if (p.centerPush && distance <= (p.r * 0.5) ** 2 && !bossy(e) && !e.lt && !e.elite) {
          const angle = distance ? Math.atan2(e.y - p.ty, e.x - p.tx) : P.aim;
          knockback.kb += p.centerPush;
          knockback.kx = Math.cos(angle); knockback.ky = Math.sin(angle);
        }
        hitEnemy(e, p.dmg * force * combo, knockback);
      });
    },
    draw(c, p) { drawArcCharge(c, p); },
  },
  siegeShell: {
    update: stepSiegeShell,
    draw(c, p) { drawSiegeShell(c, p); },
  },
  beltRound: {
    update(p, dt) {
      const duration = Math.min(dt, p.life);
      let distance = Infinity, target = null;
      eachEnemyOnSegment(p.x, p.y, p.x + p.vx * duration, p.y + p.vy * duration, p.r, (e, along) => {
        if (!e.phased && along < distance) { distance = along; target = e; }
      });
      if (!target) return;
      const travel = distance / Math.hypot(p.vx, p.vy);
      p.x += p.vx * travel;
      p.y += p.vy * travel;
      const damage = hitEnemy(target, p.dmg, p);
      if (p.designationTime && damage > 0) {
        const marked = target.parent || target;
        if (targetable(marked) && !marked.inv) {
          marked.st.markT = Math.max(marked.st.markT, p.designationTime);
          FX.hexRing(marked.x, marked.y, marked.r, marked.r + 6, 0.22, BELT_DESIGNATION_COLOR, 1.3);
        }
      }
      if (!reduceGameMotion()) FX.sparks(p.x, p.y, 2, p.col, 95, undefined, 0, 0.09);
      p.dead = true; p.vx = p.vy = 0;
    },
    draw(c, p) { drawBeltRound(c, p); },
  },
  trigon: {
    update: stepTriangle,
    expire(p) { seatTriangle(p, false); },
    draw(c, p) { drawLaserTriangle(c, p); },
  },
  bolt: {
    // попадание: звезда-вспышка и искры назад — чётко, без пятна
    hit(p, e) { hitEnemy(e, p.dmg, p); boltHit(p); },
    draw(c, p) { drawBolt3D(c, p); },
  },
  needlePulse: {
    update(p, dt) {
      const step = Math.min(dt, p.life), speed = Math.hypot(p.vx, p.vy);
      const contacts = [];
      eachEnemyOnSegment(p.x,p.y,p.x+p.vx*step,p.y+p.vy*step,p.r,(enemy,distance) => {
        const identity = enemy.parent || enemy;
        if (targetable(enemy) && !enemy.inv && !identity.inv && !p.hits.has(identity)) contacts.push({ enemy, identity, distance });
      });
      contacts.sort((a,b) => a.distance - b.distance || a.enemy.id - b.enemy.id);
      for (const { enemy, identity, distance } of contacts) {
        if (p.hits.has(identity)) continue;
        p.hits.add(identity);
        hitEnemy(enemy,p.dmg,p);
        boltHit({ ...p, x:p.x + p.vx * distance/speed, y:p.y + p.vy * distance/speed });
        if (--p.pierce <= 0) { p.dead = true; break; }
      }
    },
    draw(c, p) { drawBolt3D(c, p); },
  },
  orb: {
    hit(p, e) {
      hitEnemy(e, p.dmg, p);
      p.nb = (p.nb || 0) + 1;
      if (p.nb % 2 === 1) {
        // микровзрыв: звезда-вспышка, тонкое кольцо по земле на радиус поражения и искры — без шестиугольника и пятна
        FX.star(e.x, e.y, Math.min(p.blast * 0.22, 9), p.col, 0.1); FX.ering(e.x, e.y, p.blast * 0.3, p.blast, 0.24, p.col, 1.3, true);
        FX.sparks(e.x, e.y, 4, '#ffffff', p.blast * 6, undefined, 0, 0.18);
        eachEnemyIn(e.x, e.y, p.blast, n => { if (n !== e) hitEnemy(n, p.dmg * 0.5, { src: p.src, nocrit: true }); });
      }
    },
    draw(c, p) {
      // чёткие линии скорости вместо мягкого хвоста
      const a = Math.atan2(p.vy, p.vx), ca = Math.cos(a), sa = Math.sin(a);
      c.save(); c.globalCompositeOperation = 'lighter'; c.lineCap = 'round'; c.strokeStyle = rgba(p.col, 0.45); c.lineWidth = 1.2;
      c.beginPath();
      for (const o of [-0.55, 0, 0.55]) { const ox = -sa * p.r * o, oy = ca * p.r * o, L0 = p.r * (o ? 1.2 : 1.0), L1 = p.r * (o ? 3.2 : 4.4); c.moveTo(p.x + ox - ca * L0, p.y + oy - sa * L0); c.lineTo(p.x + ox - ca * L1, p.y + oy - sa * L1); }
      c.stroke(); c.restore();
      drawOrb3D(c, p);
    },
  },
  missile: {
    update(p, dt) {
      if (p.strikeZone && !rocketTargetInZone(p.target, p.strikeZone)) {
        if (p.src === 'skyguard') {
          const zone = p.strikeZone;
          p.target = p.retargeted ? null : interceptorTargets(zone.x, zone.y, zone.r, p.airLock)[0];
          p.retargeted = true;
        } else p.target = rocketZoneTargets(p.strikeZone)[0];
        if (!p.target) { p.dead = true; return; }
      }
      // ждёт своей очереди в пусковой — стартует из текущего положения пусковой, а не оттуда, где был залп
      if (p.delay > 0) {
        p.delay -= dt; p.life += dt;
        if (p.mw) {
          const m=muzzleWorld(p.mw,p.rackPort);
          p.x=m.x-p.vx*dt; p.y=m.y-p.vy*dt;
          if (p.delay<=0 && p.rackPort) releaseRackMissile(p);
        }
        return;
      }
      if (p.ign > 0) {
        // выброс из пусковой: летит по инерции и тормозит, затем зажигание с дымком
        p.ign -= dt; p.vx *= Math.exp(-5 * dt); p.vy *= Math.exp(-5 * dt);
        if (p.launchDir) p.h=(p.h || 0)+82*dt*p.launchDir[2];
        if (p.ign <= 0) FX.puff(p.x, p.y - (p.h || 0) * vfxCp(), 3, '#8090a8', 0.5, 0, -8);
        return;
      }
      if (p.src === 'skyguard') { updateInterceptorFlight(p, dt); return; }
      if (!p.target || !p.target.alive) {
        const W = linkK('focus') ? wellNear(p.x, p.y, 420) : null;
        p.target = (W && nearestEnemy(W.x, W.y, W.r + 30)) || nearestEnemy(p.x, p.y, 420);
      }
      const sp = Math.hypot(p.vx, p.vy);
      let a = Math.atan2(p.vy, p.vx);
      if (p.target) a += clamp(angDiff(a, Math.atan2(p.target.y - p.y, p.target.x - p.x)), -p.turn * dt, p.turn * dt);
      const ns = Math.min(p.speed, sp + 520 * dt);
      p.vx = Math.cos(a) * ns; p.vy = Math.sin(a) * ns;
      // высота: свечка вверх после пуска и пикирование к цели
      const dist = p.target ? Math.hypot(p.target.x - p.x, p.target.y - p.y) : 160;
      p.h = (p.h || 0) + (Math.min(34, dist * 0.3) * Math.min(1, p.t / 0.3) - (p.h || 0)) * Math.min(1, dt * 6);
      // след: точки сопла за последние ~0,3 с (в координатах кадра — с высотой полёта)
      const cp = vfxCp(), k = p.rocketScale || 1.45, ca = Math.cos(a), sa = Math.sin(a) * vfxSp(), nT = p.src === 'carpet' ? 12 : 18;
      (p.tr || (p.tr = [])).unshift({ x: p.x - ca * MSL_TAIL * k, y: p.y - p.h * cp - sa * MSL_TAIL * k });
      if (p.tr.length > nT) p.tr.length = nT;
    },
    hit(p, e) { missileBoom(p, e); },
    expire(p) {
      if (p.src === 'skyguard') {
        if (!p.delay) FX.star(p.x, p.y - (p.h || 0) * vfxCp(), 3.2, p.col, .14);
      } else missileBoom(p);
    },
    draw(c, p) { drawMissile3D(c, p, p.src === 'skyguard' ? p.col : p.src === 'carpet' ? '#ffd36b' : '#ff9a3d', p.src === 'carpet' ? 0.75 : 1); },
  },
  flame: {
    update(p, dt) { p.r += (p.grow || 0) * dt; },
    // догорая, порция огня оставляет дымок
    expire(p) { if (Math.random() < 0.3) FX.puff(p.x, p.y, p.r * 0.7, '#5a6272', 0.6, p.vx * 0.15, p.vy * 0.15 - 14); },
    draw(c, p) {
      // язык пламени вдоль полёта: раскалённая голова, хвост тянется назад; цвет остывает с возрастом
      const q = p.life / p.max, s = p.r * 1.2, a = Math.atan2(p.vy, p.vx), al = Math.min(1, q * 2);
      const col = q > 0.72 ? '#ffc04d' : q > 0.42 ? '#ff7a2e' : '#c8361a';
      c.globalAlpha = al * 0.35; c.drawImage(dotSprite(col), p.x - s * 1.2, p.y - s * 1.2, s * 2.4, s * 2.4);
      c.globalAlpha = al * 0.6;
      c.save(); c.translate(p.x, p.y); c.rotate(a - Math.PI / 2);
      c.drawImage(flameSprite(col), -s * 0.5, -s * 0.45, s, s * 3.2);
      c.restore();
      if (q > 0.6) { c.globalAlpha = (q - 0.6) * 1.1; c.drawImage(dotSprite('#fff2c8'), p.x - s * 0.3, p.y - s * 0.3, s * 0.6, s * 0.6); }
      c.globalAlpha = 1;
    },
  },
  saw: {
    update(p, dt) {
      p.rot += dt * 22;
      if (p.returning) {
        const hm = p.w ? muzzleWorld(p.w) : P;
        const dx = hm.x - p.x, dy = hm.y - p.y, d = Math.hypot(dx, dy) || 1;
        p.vx = dx / d * p.speed * 1.3; p.vy = dy / d * p.speed * 1.3;
        // Pass through the previous catch radius without dealing new hits;
        // take the final movement step all the way to the actual axle.
        if (d < 18) p.noHit = true;
        if (d <= dt * p.speed * 1.3) {
          p.x = hm.x; p.y = hm.y; p.vx = 0; p.vy = 0; p.dead = true;
        }
        return;
      }
      if (!p.target || !p.target.alive) { p.target = nearestEnemy(p.x, p.y, p.seek || 260, p.hits); if (!p.target) { p.returning = true; if (p.relay) p.noHit = true; return; } }
      const dx = p.target.x - p.x, dy = p.target.y - p.y, d = Math.hypot(dx, dy) || 1;
      p.vx = dx / d * p.speed; p.vy = dy / d * p.speed;
    },
    hit(p, e) {
      hitEnemy(e, p.dmg, p);
      rustSawHit(e, p);
      AUDIO.sfx('saw');
      FX.sparks(e.x, bodyY(e), 5, '#ffd9a0', 240, Math.atan2(p.vy, p.vx), 0.9, 0.22);
      if (e === p.target) {
        p.bounces--;
        if (p.bounces < 0) { p.returning = true; if (p.relay) p.noHit = true; return; }
        p.hits.add(e);
        if (p.relay) p.speed = Math.min(780, p.speed + 52);
        p.target = nearestEnemy(p.x, p.y, p.seek || 260, p.hits);
        if (!p.target) { p.returning = true; if (p.relay) p.noHit = true; }
      }
    },
    draw(c, p) { drawSaw3D(c, p, p.relay ? EVOS.relaySaw.color : '#ff9a3d'); },
  },
  bigsaw: {
    update(p, dt) {
      p.rot += dt * 16;
      const hw = VIEW.hw - p.r, hh = VIEW.hh - p.r;
      if (p.x < G.cam.x - hw && p.vx < 0) p.vx = -p.vx;
      if (p.x > G.cam.x + hw && p.vx > 0) p.vx = -p.vx;
      if (p.y < G.cam.y - hh && p.vy < 0) p.vy = -p.vy;
      if (p.y > G.cam.y + hh && p.vy > 0) p.vy = -p.vy;
      if (Math.random() < 0.3) FX.sparks(p.x, p.y, 1, '#ffd9a0', 160);
    },
    hit(p, e) { hitEnemy(e, p.dmg, p); rustSawHit(e, p); },
    draw(c, p) { drawSaw3D(c, p, '#ffb36b'); },
  },
  shard: {
    draw(c, p) { drawShard3D(c, p); },
  },
  pulseBolt: {
    update(p, dt) {
      if (p.delay > 0) { p.delay -= dt; p.vx *= Math.exp(-4 * dt); p.vy *= Math.exp(-4 * dt); return; }
      if (!p.target || !p.target.alive) p.target = nearestEnemy(p.x, p.y, 500);
      let a = Math.atan2(p.vy, p.vx);
      if (p.target) a += clamp(angDiff(a, Math.atan2(p.target.y - p.y, p.target.x - p.x)), -p.homing * dt, p.homing * dt);
      const s = Math.min(p.speed, Math.hypot(p.vx, p.vy) + 900 * dt);
      p.vx = Math.cos(a) * s; p.vy = Math.sin(a) * s;
    },
    draw(c, p) {
      const a = Math.atan2(p.vy, p.vx), col = P.look ? P.look.pal.a : '#ff4f9a';
      c.save(); c.translate(p.x, p.y); c.rotate(a);
      c.fillStyle = rgba(col, .93);
      c.beginPath();
      c.moveTo(...PULSE_BOLT_OUTLINE[0]);
      for (let i=1;i<PULSE_BOLT_OUTLINE.length;i++) c.lineTo(...PULSE_BOLT_OUTLINE[i]);
      c.closePath(); c.fill();
      c.fillStyle = '#ffffff'; c.fillRect(-2.5,-.5,5.5,1);
      c.restore();
    },
  },
  bomblet: {
    update(p, dt) { p.vx *= Math.exp(-3 * dt); p.vy *= Math.exp(-3 * dt); },
    hit(p, e) { p.life = 0; },
    expire(p) { FX.explosion(p.x, p.y, p.blast * 0.7, '#fff08a'); AUDIO.sfx('boom'); eachEnemyIn(p.x, p.y, p.blast, e => { hitEnemy(e, p.dmg, { src: p.src, kb: 80, nocrit: true }); }); },
    draw(c, p) { drawBomblet3D(c, p); },
  },
  grav: {
    update(p, dt) {
      const q = 1 - p.life / p.max;
      p.x = lerp(p.sx, p.tx, q); p.y = lerp(p.sy, p.ty, q) - Math.sin(q * Math.PI) * 40;
    },
    expire(p) {
      const W = p.well;
      spawnArea('well', p.tx, p.ty, { ...W, src: p.src });
      FX.ring(p.tx, p.ty, 4, W.r, 0.4, W.col || '#a77bff', W.anchored ? 1.8 : 3);
    },
    draw(c, p) { drawGravSeed(c, p); },
  },
};
function drawSaw(c, x, y, r, rot, col) {
  c.save(); c.translate(x, y); c.rotate(rot);
  c.beginPath();
  for (let i = 0; i < 16; i++) { const a = i * TAU / 16, rr = i % 2 ? r * 0.72 : r; c.lineTo(Math.cos(a) * rr, Math.sin(a) * rr); }
  c.closePath(); c.fillStyle = rgba(col, 0.95); c.fill();
  c.fillStyle = '#3a3f48'; c.beginPath(); c.arc(0, 0, r * 0.4, 0, TAU); c.fill();
  c.fillStyle = '#ffffff'; c.beginPath(); c.arc(0, 0, r * 0.14, 0, TAU); c.fill();
  c.restore();
}

function updateProjectiles(dt) {
  const arr = G.projs;
  for (let i = arr.length - 1; i >= 0; i--) {
    const p = arr[i];
    const K = PK[p.kind];
    p.t += dt;
    if (K.update) K.update(p, dt);
    p.x += p.vx * dt; p.y += p.vy * dt;
    p.life -= dt;
    if (p.dead || p.life <= 0) {
      if (!p.dead && K.expire) K.expire(p);
      if (p.w && (p.kind === 'saw' || p.kind === 'bigsaw')) sawHome(p);
      removeAt(arr, i); continue;
    }
    if (!p.noHit && !(p.delay > 0)) {
      eachEnemyIn(p.x, p.y, p.r, e => {
        if (p.dead) return true;
        if (p.hits && p.hits.has(e)) return;
        if (p.icd && !icdOk(e, p.icdKey, p.icd)) return;
        if (K.hit) K.hit(p, e); else hitEnemy(e, p.dmg, p);
        if (p.icd) return;
        if (p.hits) p.hits.add(e);
        if (--p.pierce <= 0) { p.dead = true; if (K.expire && p.kind !== 'missile') K.expire(p); return true; }
      });
    }
    if (p.dead) { if (p.w && (p.kind === 'saw' || p.kind === 'bigsaw')) sawHome(p); removeAt(arr, i); }
  }
}
function sawHome(p) {
  const w = p.w; p.w = null;
  w.st.outN = Math.max(0, (w.st.outN || 1) - 1);
  if (w.st.outN === 0 && w.anim) { w.anim.out = 0; P._mesh = null; P._pts = null; }
  if (p.returning || p.kind === 'bigsaw') { const m = muzzleWorld(w); FX.sparks(m.x, m.y, 5, '#ffcf8a', 160); if (p.returning) AUDIO.sfx('clank'); }
}

/* ===== Зоны ===== */
function spawnArea(kind, x, y, o) {
  const a = { kind, x, y, r: 20, life: 1, dmg: 0, tick: 0.3, tickT: 0, src: 'other', t: 0 };
  if (o) for (const k in o) a[k] = o[k];
  if (!(a.life > 0) || !isFinite(a.x) || !isFinite(a.y) || !isFinite(a.r)) return a;
  a.max = a.life;
  G.areas.push(a);
  return a;
}
const acidHitRadius = radius => radius + P.r * 0.5;
function pulseCryoField(a, echo = false) {
  const { slow, frost, freeze } = a.stage;
  let frozeTarget = false;
  eachEnemyIn(a.x, a.y, a.r, e => {
    if (!groundedCombatTarget(e) || d2(a.x, a.y, e.x, e.y) > a.r ** 2) return;
    const wasFrozen = e.st.freezeT > 0;
    if (echo && (wasFrozen || a.frozen.has(e))) return;
    applyChill(e, slow, echo ? frost * 0.6 : frost, freeze, false, a.frozen);
    if (!wasFrozen && e.st.freezeT > 0 && e.alive) frozeTarget = true;
  });
  return frozeTarget;
}
const AK = {
  cryoField: {
    update(a) {
      if (a.t + 1e-8 < a.nextPulse || a.nextPulse > a.max + 1e-8) return;
      a.nextPulse += CRYO_FIELD_TICK;
      if (pulseCryoField(a) && a.echoPending) {
        a.echoPending = false;
        pulseCryoField(a, true);
        FX.ring(a.x, a.y, a.r * (reduceGameMotion() ? 0.96 : 0.54), a.r, 0.28, CRYO_FIELD_COLOR, 2);
      }
    },
    draw(c, a) { drawCryoField(c, a); },
  },
  radiator: {
    draw(c, a) {
      const q = a.life / a.max;
      const start = a.angle - RADIATOR_HALF_ANGLE, end = a.angle + RADIATOR_HALF_ANGLE;
      c.save();
      c.fillStyle = rgba('#ffad57', 0.14 * q);
      c.strokeStyle = rgba('#ffad57', 0.8 * q);
      c.lineWidth = 1.6;
      c.beginPath();
      c.moveTo(a.x, a.y);
      c.arc(a.x, a.y, a.r, start, end);
      c.closePath();
      c.fill(); c.stroke();
      if (!reduceGameMotion()) {
        c.beginPath();
        c.arc(a.x, a.y, a.r * (0.3 + 0.7 * (1 - q)), start, end);
        c.stroke();
      }
      c.restore();
    },
  },
  fire: {
    update(a, dt) {
      a.tickT -= dt;
      if (a.tickT <= 0) { a.tickT = a.tick; eachEnemyIn(a.x, a.y, a.r, e => { hitEnemy(e, a.dmg, { src: a.src, burn: a.burn || 0, corrode: a.corr || 0, nocrit: true, combo: a.combo }); }); }
      // искры над огнём: короткие чёткие штрихи вверх
      if (Math.random() < 0.2) FX.sparks(a.x + rand(-a.r, a.r) * 0.6, a.y + rand(-a.r, a.r) * 0.4 - upY(a.r * 0.3), 1, '#ffc56b', 90, -Math.PI / 2, 0.35, 0.45);
    },
    draw(c, a) { drawFirePool(c, a); },
  },
  acid: {
    update(a, dt) {
      a.tickT -= dt;
      // репульсоры удерживают робота над кислотой
      if (a.tickT <= 0) { a.tickT = 0.5; if (!hasBranch('back', 'C') && d2(a.x, a.y, P.x, P.y) < acidHitRadius(a.r) ** 2) hurtPlayer(a.dmg, null); }
    },
    draw(c, a) {
      c.fillStyle = rgba('#86b82b', 0.2 * Math.min(1, a.life / .55));
      c.beginPath(); c.arc(a.x, a.y, acidHitRadius(a.r), 0, TAU); c.fill();
    },
  },
  well: {
    update(a, dt) {
      const R = a.r * Math.min(1, a.t * 4);
      a.tickT -= dt;
      const doTick = a.tickT <= 0;
      if (doTick) a.tickT = a.tick;
      eachEnemyIn(a.x, a.y, R, e => {
        if (a.anchored && !groundedCombatTarget(e)) return;
        const dx = a.x - e.x, dy = a.y - e.y, d = Math.hypot(dx, dy) || 1;
        if (!e.boss) { const pull = Math.min(d, a.pull * dt * (0.4 + 0.6 * (1 - d / (R + e.r)))); e.x += dx / d * pull; e.y += dy / d * pull; }
        if (doTick) hitEnemy(e, a.dmg, { src: a.src, nocrit: true });
      });
      if (!a.anchored && Math.random() < 0.5) { const an = rand(0, TAU), rr = R * rand(0.7, 1); FX.sparks(a.x + Math.cos(an) * rr, a.y + Math.sin(an) * rr, 1, '#c9a6ff', rr * 2.6, an + Math.PI + 0.9, 0.1, 0.32); }
    },
    end(a) {
      if (!a.collapse) return;
      gravBurst(a.x, a.y, a.r * 0.8, '#a77bff'); AUDIO.sfx('boom');
      eachEnemyIn(a.x, a.y, a.r * 0.9, e => { hitEnemy(e, a.collapse, { src: a.src, kb: 250 }); });
    },
    draw(c, a) {
      const q = Math.min(1, a.life / .25), radius = a.r * Math.min(1, a.t * 4) * q;
      if (a.anchored) drawAnchoredWell(c, a, radius, q);
      else drawHole3D(c, a.x, a.y, radius, G.time + a.x, '#a77bff', q);
    },
  },
  cloud: {
    update(a, dt) {
      a.tickT -= dt;
      if (a.tickT <= 0) { a.tickT = a.tick; eachEnemyIn(a.x, a.y, a.r, e => { hitEnemy(e, a.dmg, { src: a.src, corrode: 0.2, nocrit: true }); }); }
    },
    draw(c, a) {
      const q = Math.min(1, a.life / a.max * 2);
      c.globalAlpha = q; nanoSwarm(c, a.x, a.y, a.r * 0.9, '#8dff6a', 9, G.time + a.x * 0.01, undefined, 4, 2); c.globalAlpha = 1;
    },
  },
  mine: {
    update(a, dt) {
      if (a.trailRelayAt !== undefined) {
        if (G.time + 1e-8 >= a.trailRelayAt) {
          a.trailRelayed = true; a.life = 0; a.boom = true;
        }
        return;
      }
      if (a.t < a.arm) return;
      let trig = false;
      eachEnemyIn(a.x, a.y, a.r, e => {
        if (a.trailRank || a.routeMine ? groundedCombatTarget(e) && d2(a.x, a.y, e.x, e.y) <= a.r ** 2 : !e.T.prop) {
          trig = true; return true;
        }
      });
      if (trig) { a.life = 0; a.boom = true; }
    },
    end(a) {
      if (a.w) a.w.st.n = Math.max(0, (a.w.st.n || 1) - 1);
      if (!a.boom) return;
      const dk = a.det ? 1 + 0.5 * linkK('detonator') : 1, blast = a.blast * dk;
      FX.explosion(a.x, a.y, blast * 0.75, a.det ? '#ffe066' : a.col);
      AUDIO.sfx('boom');
      eachEnemyIn(a.x, a.y, blast, e => {
        if ((a.trailRank || a.routeMine) && (!groundedCombatTarget(e) || d2(a.x, a.y, e.x, e.y) > blast ** 2)) return;
        hitEnemy(e, a.dmg * dk * (a.trailRelayed ? 0.65 : 1), { src: a.det ? 'link_detonator' : a.src, kb: 160, stun: a.stun || (a.det ? 0.3 : 0) });
      });
      relayTrailMine(a);
      if (a.bomblets) for (let i = 0; i < a.bomblets; i++) {
        const an = i * TAU / a.bomblets + gameRand(-0.3, 0.3), s = gameRand(160, 240);
        spawnProj('bomblet', a.x, a.y, Math.cos(an) * s, Math.sin(an) * s, { dmg: a.dmg * 0.5, r: 5, life: 0.45, src: a.src, blast: 32 * P.stats.area, pierce: 1 });
      }
    },
    draw(c, a) { drawMine3D(c, a); },
  },
  // паутина паука: Рой в ней вязнет (замедление), нити — чёткие радиальные линии и кольца на полу
  eweb: {
    update(a, dt) {
      a.tickT = (a.tickT || 0) - dt;
      if (a.tickT > 0) return;
      a.tickT = a.tick;
      eachEnemyIn(a.x, a.y, a.r, e => { if (!e.boss) applyChill(e, 0.55, 0, 0, true); });
    },
    draw(c, a) {
      const q = Math.min(1, a.life / a.max * 3) * Math.min(1, a.t * 6), R = a.r * Math.min(1, 0.4 + a.t * 4);
      c.save(); c.globalCompositeOperation = 'lighter'; c.strokeStyle = rgba('#d8ffb0', 0.45 * q); c.lineWidth = 0.9;
      c.beginPath();
      for (let i = 0; i < 8; i++) { const an = a.rot + i * TAU / 8; c.moveTo(a.x, a.y); c.lineTo(a.x + Math.cos(an) * R, a.y + Math.sin(an) * R); }
      for (let k = 1; k <= 3; k++) { const rr = R * k / 3.2; for (let i = 0; i <= 8; i++) { const an = a.rot + i * TAU / 8, px = a.x + Math.cos(an) * rr, py = a.y + Math.sin(an) * rr; i ? c.lineTo(px, py) : c.moveTo(px, py); } }
      c.stroke(); c.restore();
    },
  },
  ring: {
    update(a, dt) {
      const q = ease.outCubic(1 - a.life / a.max), R = a.maxR * q;
      a.r = R;
      eachEnemyIn(a.x, a.y, R, e => {
        if (a.hits.has(e)) return;
        const d = Math.sqrt(d2(a.x, a.y, e.x, e.y));
        if (d < R - 18 - e.r) return;
        a.hits.add(e);
        hitEnemy(e, a.dmg, { src: a.src, kb: a.kb, stun: a.stun });
      });
      if (a.src === 'shock' || a.src === 'seismic') ringDetonate(a);
      // обломки плит пола подлетают на фронте волны
      if (R > 12 && (a.impactOrdinal === undefined || !reduceGameMotion()) && Math.random() < 0.55 * FX.quality) { const an = rand(0, TAU); FX.add({ k: 5, x: a.x + Math.cos(an) * R, y: a.y + Math.sin(an) * R, z: 0, vx: Math.cos(an) * 60, vy: Math.sin(an) * 60, vz: rand(150, 240), life: rand(0.45, 0.7), max: 0.7, size: rand(0.5, 0.8), rot: rand(0, 8), vr: rand(-12, 12), col: a.col, drag: 1.4 }); }
    },
    draw(c, a) {
      if (a.impactOrdinal === undefined) drawShockWall(c, a);
      else drawShockImpact(c, a);
    },
  },
  faultline: {
    update(a) {
      const reach = a.distance * ease.outQuad(seg(a.t, 0, a.travel)), from = a.reach;
      if (reach <= from) return;
      a.reach = reach;
      const ux = Math.cos(a.angle), uy = Math.sin(a.angle);
      const x = a.x + ux * from, y = a.y + uy * from;
      const tx = a.x + ux * reach, ty = a.y + uy * reach;
      eachEnemyOnSegment(x, y, tx, ty, a.r, e => {
        if (!groundedCombatTarget(e) || a.hits.has(e)) return;
        a.hits.add(e);
        hitEnemy(e, a.dmg, { src: a.src, kb: a.kb, kx: ux, ky: uy, stun: a.stun });
      });
      ringDetonate(a, m => {
        const dx = m.x - x, dy = m.y - y, along = ux * dx + uy * dy;
        return along >= 0 && along <= reach - from && Math.abs(ux * dy - uy * dx) <= a.r;
      });
    },
    draw(c, a) {
      drawFaultlineLane(c, a.x, a.y, a.angle, a.reach, a.r, a.col, 1, true, clamp(a.life / .26, 0, 1));
    },
  },
  strike: {
    update(a, dt) {
      if (!a.hit && a.t >= a.delay) {
        a.hit = true;
        // колонна с орбиты — та же рельса со спиралью, сверху вниз; удар — тонкие волны, компактный огонь
        FX.rail(a.x, a.y - 600, a.x, a.y, 12, 0.32, '#9fd8ff');
        FX.explosion(a.x, a.y, a.r * 0.45, '#eaf6ff', true); crispBurst(a.x, a.y, a.r, '#9fd8ff'); FX.addShake(5);
        AUDIO.sfx('rail');
        eachEnemyIn(a.x, a.y, a.r, e => { hitEnemy(e, a.dmg, { src: a.src, kb: 220, stun: 0.5 }); });
        spawnArea('fire', a.x, a.y, { r: a.r * 0.45, life: 1.2, dmg: 6 * P.stats.might, tick: 0.25, burn: 4, src: a.src });
      }
    },
    // прицел орбитального удара: кольцо, четыре засечки, внутреннее кольцо-таймер смыкается к центру, луч наведения с неба
    draw(c, a) {
      if (a.hit) return;
      const q = clamp(a.t / a.delay, 0, 1), R = a.r, x = a.x, y = a.y, t = G.time, app = ease.outCubic(clamp(a.t / 0.15, 0, 1));
      c.save(); c.globalCompositeOperation = 'lighter'; c.lineCap = 'round';
      c.fillStyle = rgba('#9fd8ff', 0.03 + 0.05 * q); c.beginPath(); c.arc(x, y, R * app, 0, TAU); c.fill();
      c.strokeStyle = rgba('#eaf6ff', 0.75); c.lineWidth = 1.2; c.beginPath(); c.arc(x, y, R * app, 0, TAU); c.stroke();
      c.beginPath();
      for (let i = 0; i < 4; i++) { const an = i * Math.PI / 2 + t * 0.8; c.moveTo(x + Math.cos(an) * R * 0.8, y + Math.sin(an) * R * 0.8); c.lineTo(x + Math.cos(an) * R * 1.14, y + Math.sin(an) * R * 1.14); }
      c.stroke();
      c.strokeStyle = rgba('#9fd8ff', 0.9); c.lineWidth = 1.6; c.beginPath(); c.arc(x, y, Math.max(1, R * (1 - q)), 0, TAU); c.stroke();
      c.strokeStyle = rgba('#eaf6ff', 0.12 + 0.5 * q); c.lineWidth = 1; c.beginPath(); c.moveTo(x, y - 600); c.lineTo(x, y); c.stroke();
      c.restore();
    },
  },
};
function updateAreas(dt) {
  const arr = G.areas;
  for (let i = arr.length - 1; i >= 0; i--) {
    const a = arr[i], K = AK[a.kind];
    a.t += dt; a.life -= dt;
    if (K.update) K.update(a, dt);
    if (a.life <= 0) { if (K.end) K.end(a); removeAt(arr, i); }
  }
}
