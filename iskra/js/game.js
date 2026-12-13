'use strict';
/* ===== Ядро игры: состояние, игрок, характеристики, урон, подбор, волны, уровни ===== */

const STEP = 1 / 60;
const GEM_CAP = 340;
const systemGameMotion = matchMedia('(prefers-reduced-motion: reduce)');

function reduceGameMotion() {
  const mode = SAVE?.settings.motion;
  return mode === 'reduce' || (mode !== 'full' && systemGameMotion.matches);
}
function syncGameMotion() {
  document.documentElement.toggleAttribute('data-reduced-motion', reduceGameMotion());
}

const G = {
  state: 'boot', time: 0, rt: 0,
  robot: null, sector: null, threat: 0,
  enemies: [], hacked: [], bigs: [], projs: [], ebullets: [], areas: [], gems: [], items: [], warns: [], wrecks: [],
  cascade: null, cascadeEcho: [],
  grid: new Grid(64, 72, 72),
  kills: 0, eid: 0, pendingLevels: 0, pendingChests: [],
  eliteIdx: 0, eventIdx: 0, bossIdx: 0, airRaid: null, slowField: null, interruptPulse: null, shovePulse: null, decoy: null, spawnAcc: 0, propT: 0, nextEliteEndless: 0,
  banished: new Set(), rerolls: 0, banishes: 0,
  buildGoal: '', buildGoalMisses: 0, buildGoalForced: false,
  newModuleVariants: [],
  benchmark: null,
  operation: null,
  campaign: null,
  stabilizerPatch: null,
  dmgBy: {}, scrapRun: 0, bossKills: 0, bossesAlive: 0, evolvedThisRun: [],
  cam: { x: 0, y: 0, zoom: 1 },
  hitstop: 0, freezeT: 0, dmgMul: 1, endless: false, won: false, final: null,
  tf: new Transformer(reduceGameMotion, () => G.state === 'play'),
  runAch: new Set(), statusT: 0, lastHurtT: -99,
};
let P = null;

const VIEW = { w: 1, h: 1, dpr: 1, scale: 1, hw: 500, hh: 300 };

/* ---------- Характеристики ---------- */
function xpReq(level) {
  const cost = 5 + level * 5 + level * level * 0.42;
  if (!G.campaign) return Math.round(cost);
  const lateLevels = Math.max(0, level - 31);
  const campaignScale = 1 + clamp((level - 4) * 0.035, 0, 0.62) + 0.0038 * lateLevels ** 2;
  return Math.round(cost * campaignScale);
}

function collectMods() {
  const m = {};
  const add = st => { if (!st) return; for (const k in st) m[k] = (m[k] || 0) + st[k]; };
  add(G.robot.st);
  add(P.protocol?.stats);
  if (!G.benchmark && !G.operation) for (const u of UPGRADES) {
    const r = SAVE.upg[u.id] || 0;
    if (r) for (const k in u.st) m[k] = (m[k] || 0) + u.st[k] * r;
  }
  for (const id of PART_ORDER) {
    const pr = P.parts[id];
    for (let r = 1; r <= pr.rank; r++) add(partRankDef(id, r, pr.branch).st);
    if (pr.variant) add(moduleVariant(partVariantGroup(id, pr.branch), pr.variant)?.stats);
  }
  add(FORMS[P.form].st);
  add(P.fillerSt);
  return m;
}
function computeStats() {
  const m = collectMods(), g = k => m[k] || 0;
  const thr = 1 + G.threat * 0.0;
  const s = {
    maxHp: Math.max(20, Math.round(100 + g('maxHp'))),
    armor: g('armor'), regen: g('regen'),
    speed: 150 * Math.max(0.45, 1 + g('speed')),
    might: 1 + g('might'), area: 1 + g('area'), cdMul: Math.max(0.35, 1 - g('cdr')),
    projSpd: 1 + g('projSpd'), duration: 1 + g('duration'), amount: Math.round(g('amount')),
    magnet: 55 * (1 + g('magnet')), luck: 1 + g('luck'), growth: 1 + g('growth'),
    crit: 0.05 + g('crit'), critDmg: 1.6 + g('critDmg'), greed: 1 + g('greed'),
    odRate: 1 + g('odRate'), odStart: g('odStart'), odDur: 8 + g('odDur'), burn: 1 + g('burn'),
    dashCd: Math.max(0.3, 1 - g('dashCd')) * (P.protocol?.dashRecovery ?? 1),
    dashCharges: 1 + Math.round(g('dashCharges')),
    kb: 1 + g('kb'), kbRes: clamp(g('kbRes'), 0, 0.95), arcDmg: 1 + g('arcDmg'),
    revive: g('revive'), reroll: g('reroll'), banish: g('banish'), thr,
  };
  const turbine = hasBranch('legs', 'E') ? moduleVariant('turbine', P.parts.legs.variant) : null;
  if (turbine?.id === 'thrust') { s.speed *= 1.13; s.dashCd *= 1.25; }
  if (turbine?.id === 'step') s.dashCd *= 0.75;
  if (turbine?.id === 'reverse') s.speed *= 0.92;
  if (hasBranch('core', 'E') && P.parts.core.variant === 'brace-release') s.dashCd *= 1.15;
  return s;
}
function recompute() {
  const prevMax = P.stats ? P.stats.maxHp : null;
  P.stats = computeStats();
  if (prevMax !== null && P.stats.maxHp > prevMax) P.hp += P.stats.maxHp - prevMax;
  P.hp = Math.min(P.hp, P.stats.maxHp);
  P.dash.max = P.stats.dashCharges;
  P.dash.charges = Math.min(P.dash.charges, P.dash.max);
  const core = P.parts.core;
  P.shield.has = core.branch === 'B' && core.rank >= 3;
  P.shield.cd = core.rank >= 4 ? 8 : 12;
  for (const w of P.weapons) computeWeapon(w);
}
function computeWeapon(w) {
  const p = weaponLevelStats(w);
  const S = P.stats;
  const base = w.evo ? EVOS[w.id].from : w.id;
  p.dmg = (p.dmg || 0) * S.might * (base === 'arc' ? S.arcDmg : 1);
  if (p.cd) p.cd = p.cd * S.cdMul;
  if (base === 'deflector') p.cd = Math.max(DEFLECTOR_MIN_COOLDOWN, p.cd);
  if (base === 'beltgun') applyBeltVariantStats(w, p);
  p.area = (p.area || 1) * S.area;
  if (p.speed) p.speed *= S.projSpd;
  if (p.dur) p.dur *= S.duration;
  if (p.amount !== undefined) p.amount += S.amount;
  if (p.burn) p.burn *= S.burn;
  w.p = p;
  invalidateRobotGeometry(P);
}
function partRank(id) { return P.parts[id].rank; }
function hasBranch(id, b, minRank) { const pr = P.parts[id]; return pr.branch === b && pr.rank >= (minRank || 3); }

/* ---------- Создание забега ---------- */
// стартовые модули прототипа: у каждого класса свой модуль уже МК-I — другой силуэт и бонус с первой минуты
function startPartsFor(robot) {
  const parts = {};
  for (const k of PART_ORDER) parts[k] = { rank: robot.startParts || 0, branch: null };
  if (robot.startPart) parts[robot.startPart].rank = Math.max(1, parts[robot.startPart].rank);
  return parts;
}
function newPlayer(robot) {
  const parts = startPartsFor(robot);
  return {
    x: 0, y: 0, vx: 0, vy: 0, r: 13, face: 1, wp: 0, dist: 0, moving: 0,
    hp: 100, stats: null, weapons: [], parts, form: 0, fillerSt: {},
    xp: 0, level: 1, xpNext: xpReq(1),
    iframes: 0, hurtFlash: 0, fire: 0,
    dash: { charges: 1, max: 1, cdT: 0, t: 0, dx: 1, dy: 0, trailT: 0 },
    od: { meter: 0, active: false, t: 0, duration: 0, count: 0, mode: '' },
    shield: { has: false, ready: true, t: 0, cd: 12 },
    revives: 0, phoenixUsed: false, still: 0, siege: false,
    look: null, pulseBankT: 0, haloT: 0, ramT: 0, pulseT: 40, citadelT: 0, regenAcc: 0,
    aim: Math.PI / 2, hd: Math.PI / 2, back: false, view: (SAVE && SAVE.settings.view) || 'front', squash: 0, split: null,
    kick: 0, hitA: undefined, hy: 0, stepS: 1,
    time() { return G.time; },
  };
}

function campaignNextSector(id) {
  const index = CAMPAIGN_SECTORS.indexOf(id);
  return index < 0 ? null : CAMPAIGN_SECTORS[index + 1] ?? null;
}

function campaignSectorUnlocked(sector) {
  const index = CAMPAIGN_SECTORS.indexOf(typeof sector === 'string' ? sector : sector?.id);
  if (index < 0) return false;
  return CAMPAIGN_SECTORS.slice(0, index).every(id => Boolean(SAVE?.campaign?.clears?.[id]));
}

function campaignBest(id) {
  if (!CAMPAIGN_SECTORS.includes(id)) return 0;
  return SAVE?.campaign?.clears?.[id] ? campaignBossSchedule(id).length : SAVE?.campaign?.best?.[id] || 0;
}

function campaignMastery(progress = SAVE?.campaign) {
  const entries = Object.values(progress?.mastery || {}).filter(ids => ids.length > 0);
  const robots = new Set(entries.flat()).size, sectors = entries.length;
  return { robots, sectors, ready: robots >= CAMPAIGN_MASTERY_ROBOTS && sectors >= CAMPAIGN_MASTERY_SECTORS };
}

function campaignProtocolUnlocked(protocol) {
  return Boolean(!workshopTrialContext() && protocol &&
    (protocol.mastery ? campaignMastery().ready : SAVE?.ach[protocol.ach]));
}

function campaignProtocolById(id) {
  const protocol = CAMPAIGN_PROTOCOLS.find(option => option.id === id);
  return campaignProtocolUnlocked(protocol) ? protocol : null;
}

function syncCampaignUnlocks(stored = store.get(SAVE_KEY)) {
  if (!stored || stored.v !== SAVE.v) return;
  SAVE.campaign = mergeCampaignProgress(SAVE.campaign, stored.campaign);
  for (const { id } of ACHIEVEMENTS) if (stored.ach?.[id] === true) SAVE.ach[id] = true;
  if (stored.operations) SAVE.operations = stored.operations;
}

function persistCampaignSetup(changes) {
  Object.assign(SAVE.last, changes);
  const stored = store.get(SAVE_KEY);
  if (stored?.v === SAVE.v) {
    // Choosing equipment in another tab must leave its wallet and records intact.
    store.set(SAVE_KEY, { ...stored, last: { ...stored.last, ...changes } });
  } else persist();
}

function startCampaignRun(robotId, sectorId, { seed } = {}) {
  if (workshopTrialContext() || (G.state !== 'menu' && G.state !== 'over')) return false;
  syncCampaignUnlocks();
  const robot = ROBOTS.find(r => r.id === robotId);
  if (!robot || !robotUnlocked(robot) || !campaignSectorUnlocked(sectorId)) return false;
  const protocol = campaignProtocolById(SAVE.last.campaignProtocol);
  persistCampaignSetup({ robot: robotId, sector: sectorId });
  startRun(robotId, sectorId, 0, protocol?.id || '', '', { seed, campaign: true, buildGoal: SAVE.last.buildGoal });
  return true;
}

function startRun(robotId, sectorId, threat, protocolId, overdriveId, { starterWeapon = true, seed, buildGoal = '', operation = null, campaign = false } = {}) {
  const robot = ROBOTS.find(r => r.id === robotId) || ROBOTS[0];
  const sectorBase = SECTORS.find(s => s.id === sectorId) || SECTORS[0];
  if (campaign && (operation || workshopTrialContext() || !campaignSectorUnlocked(sectorId))) return;
  const sector = campaign ? campaignSector(sectorBase) : sectorBase;
  seedGameRandom(seed);
  G.benchmark = null;
  G.operation = operation ? newOperation(operation) : null;
  G.campaign = campaign ? { kills: 0, active: null, nextAt: 0, cleared: false, next: null, unlocked: null, drops: [] } : null;
  if (G.campaign) DEBUG_GOD = false;
  G.robot = robot; G.sector = sector; G.threat = G.campaign ? 0 : threat || 0;
  G.time = 0; G.rt = 0;
  G.enemies.length = 0; G.hacked.length = 0; G.bigs.length = 0; G.projs.length = 0; G.ebullets.length = 0; G.areas.length = 0;
  G.cascade = null; G.cascadeEcho.length = 0;
  G.gems.length = 0; G.items.length = 0; G.warns.length = 0; G.wrecks.length = 0; G.webs = [];
  G.kills = 0; G.eid = 0; G.pendingLevels = 0; G.pendingChests.length = 0;
  G.newModuleVariants.length = 0;
  G.eliteIdx = 0; G.eventIdx = 0; G.bossIdx = 0; G.spawnAcc = 0; G.propT = 4; G.nextEliteEndless = 0;
  G.airRaid = null;
  G.slowField = null;
  G.stabilizerPatch = null;
  G.interruptPulse = null;
  G.shovePulse = null;
  G.decoy = null;
  G.techniquesSeen = new Set();
  G.banished = new Set(); G.dmgBy = {}; G.scrapRun = 0; G.bossKills = 0; G.bossesAlive = 0; G.evolvedThisRun = [];
  setBuildGoal(G.operation ? '' : buildGoal);
  G.buildGoalMisses = 0;
  G.buildGoalForced = false;
  G.hitstop = 0; G.freezeT = 0; G.endless = false; G.won = false; G.final = null;
  G.runAch = new Set(); G.statusT = 0; G.lastHurtT = -99; G.pendingWin = false; G.dmgTaken = 0; G.endlessBossT = undefined;
  G.dps = 0; G.dmgWin = 0; G.dmgWinT = 0; G.rxN = {}; G.rxLbl = {}; G.twinN = 0; G.alert = 1; G.alertLvl = 1; G.alertEliteT = 40; G.ltIdx = 0;
  G.schedule = G.operation ? [] : G.campaign ? campaignBossSchedule(sector.id) : bossSchedule(sector.id);
  G.strikeT = 10; G.podT = 14;
  resetWorld();
  G.tf.clear(); FX.clear(); LATER.length = 0;
  RENDER.ghostKey = '';
  P = newPlayer(robot);
  syncViewBounds();
  P.protocol = G.operation ? null : G.campaign ? campaignProtocolById(protocolId) : expeditionProtocol(protocolId);
  P.od.mode = G.operation || G.campaign ? '' : overdriveChoice(overdriveId);
  P.repairUsed = false;
  P.stats = computeStats();
  P.hp = P.stats.maxHp;
  P.revives = P.stats.revive;
  G.rerolls = 2 + P.stats.reroll; G.banishes = 1 + P.stats.banish;
  P.od.meter = P.stats.odStart;
  P.dash.charges = P.stats.dashCharges;
  const wid = (starterWeapon || G.campaign) ? robot.weapon || gamePick(WEAPON_ORDER.filter(id => WEAPONS[id].base.dmg > 0)) : null;
  P.form = formFor(totalRanks());
  P.look = makeLook(robot, P.parts, P.form, 0);
  if (wid) addWeapon(wid);
  G.cam.x = 0; G.cam.y = 0; G.cam.zoom = 1;
  buildEnemySprites(sector.pal);
  buildBackground(sector);
  recompute();
  P.hp = P.stats.maxHp;
  G.state = 'play';
  if (!G.operation) SAVE.stats.runs = (SAVE.stats.runs || 0) + 1;
  if (wid) discover('weapons', wid);
  AUDIO.music(2, SECTORS.indexOf(sectorBase));
  UI.onRunStart();
  G.tf.startNext();
}

function addWeapon(id, silent) {
  const slot = assignSlot(id, P.weapons, !G.campaign || silent);
  if (!slot) return null;
  const w = { id, slot, lvl: 1, evo: false, t: 0.3, st: {}, p: null, anim: { fire: 0, out: 0 } };
  P.weapons.push(w);
  if (P.stats) computeWeapon(w);
  discover('weapons', id);
  if (!silent && P.look) {
    w.hidden = true;
    queueAssembly(`weapon/${id}/1`, WEAPONS[id].name, compact => seqMount(P, w, {
      compact, onStart(sequence) { if (!sequence.montage && !compact) UI.mountCard(w); },
    }));
  }
  return w;
}
function canRepositionWeapons() {
  return Boolean(G.campaign && !G.campaign.cleared && hasBranch('core', 'C', 5) && !P.weaponRepositioned && !G.tf.busy);
}
function repositionWeapon(from, to) {
  if (G.state !== 'pause' || !canRepositionWeapons()) return false;
  const weapon = P.weapons.find(item => item.slot === from);
  if (!weapon) return false;
  const move = compatibleWeaponMoves(weapon, P.weapons).find(item => item.slot === to);
  if (!move) return false;
  weapon.slot = to;
  if (move.other) move.other.slot = from;
  // Delayed rockets keep their lane and use its new port. Airborne rounds
  // continue with the trajectory and launch direction already recorded.
  for (const projectile of G.projs) {
    if (projectile.delay > 0 && projectile.rackPort && projectile.mw && (projectile.mw === weapon || projectile.mw === move.other)) {
      projectile.rackPort = workshopMissilePort(projectile.mw.slot, projectile.lane);
    }
  }
  P.weaponRepositioned = true;
  if (!reduceGameMotion()) P.look.mountShiftAt = G.time;
  RENDER.ghostKey = '';
  invalidateRobotGeometry(P);
  return true;
}
function totalRanks() { let s = 0; for (const k of PART_ORDER) s += P.parts[k].rank; return s; }
function formFor(total) { let f = 0; for (let i = 0; i < FORMS.length; i++) if (total >= FORMS[i].at) f = i; return f; }

/* ---------- Поиск целей ---------- */
function rebuildGrid() {
  const g = G.grid;
  g.reset(P.x, P.y);
  G.bigs.length = 0;
  for (const e of G.enemies) { if (!e.alive) continue; if (e.r > 22) G.bigs.push(e); else g.insert(e); }
}
function eachEnemyIn(x, y, r, fn) {
  G.grid.each(x, y, r + 22, e => {
    if (!e.alive) return;
    const rr = r + e.r;
    if (d2(x, y, e.x, e.y) <= rr * rr) return fn(e);
  });
  for (let i = 0; i < G.bigs.length; i++) {
    const e = G.bigs[i];
    if (!e.alive) continue;
    const rr = r + e.r;
    if (d2(x, y, e.x, e.y) <= rr * rr) if (fn(e) === true) return;
  }
}
function targetable(e) { return e.alive && !e.T.prop && !e.phased; }
// босс, лейтенант и щитовые узлы — приоритетные цели: прицел считает их ближе, чем они есть; неуязвимых — дальше
function tgtPrio(e) {
  if (e.inv) return 3;
  if (e.airGroup?.operationRaid && e.airGroup.leader === e) return 0.05;
  if (e.boss || e.lt || e.T.ai === 'node') return 0.3;
  return e.T.ai === 'nest' ? 0.55 : 1;
}
function nearestEnemy(x, y, maxD, skip) {
  let best = null, bd = Infinity;
  const md = (maxD || 1e9) * (maxD || 1e9);
  for (const e of G.enemies) {
    if (!targetable(e) || (skip && skip.has(e))) continue;
    const d = d2(x, y, e.x, e.y);
    if (d > md) continue;
    const ed = d * tgtPrio(e);
    if (ed < bd) { bd = ed; best = e; }
  }
  return best;
}
function nearestK(x, y, k, maxD) {
  const out = [], md = maxD * maxD;
  for (const e of G.enemies) {
    if (!targetable(e)) continue;
    let d = d2(x, y, e.x, e.y);
    if (d > md) continue;
    d *= tgtPrio(e);
    if (out.length < k) { out.push({ e, d }); out.sort((a, b) => a.d - b.d); }
    else if (d < out[k - 1].d) { out[k - 1] = { e, d }; out.sort((a, b) => a.d - b.d); }
  }
  return out.map(o => o.e);
}
function onScreen(e, m) {
  m = m || 0;
  return Math.abs(e.x - G.cam.x) < VIEW.hw + m && Math.abs(e.y - G.cam.y) < VIEW.hh + m;
}
function randomOnScreen(skip) {
  const list = [];
  for (const e of G.enemies) if (targetable(e) && onScreen(e, -10) && !(skip && skip.has(e))) list.push(e);
  return list.length ? gamePick(list) : null;
}
function densestPoint(maxD, samples) {
  let best = null, bc = -1;
  for (let i = 0; i < (samples || 10); i++) {
    const e = randomOnScreen();
    if (!e) break;
    if (maxD && d2(P.x, P.y, e.x, e.y) > maxD * maxD) continue;
    let n = 0;
    eachEnemyIn(e.x, e.y, 80, () => { n++; });
    if (n > bc) { bc = n; best = e; }
  }
  return best;
}

/* ---------- Урон по врагам ---------- */
const NOOPT = {};
function bossy(e) { return e.boss || !!e.parent || !!(e.ai && e.ai.node); }
function hitEnemy(e, dmg, o) {
  if (!e.alive || e.inv || G.campaign?.cleared) return 0;
  if (e.parent) {
    if (e.flash < -0.14) e.flash = 0.07;
    const B = e.parent;
    if (!B.alive || !icdOk(B, 'seg' + ((o && o.src) || ''), 0.12)) return 0;
    return hitEnemy(B, dmg * 0.6, o);
  }
  o = o || NOOPT;
  let d = dmg * G.dmgMul;
  let crit = false;
  if (!o.nocrit) {
    const base = P.stats.crit;
    const chance = base + Math.min(slowFieldCrit(e), Math.max(0, 0.95 - base));
    if (gameRandom() < chance) {
      crit = true;
      d *= P.stats.critDmg;
      if (hasBranch('head', 'A', 5)) d *= 1.15;
    }
  }
  const s = e.st;
  if (s.corrT > 0) d *= 1 + s.corr;
  if (s.markT > 0) d *= 1.15;
  // The added Icebreaker impact already uses a frozen-target multiplier.
  if (s.freezeT > 0 && P.zeroBonus && o.src !== 'link_icebreak') d *= 1.5;
  if (e.shieldT > 0) d *= 0.5;
  if (e.T.armor) d *= 1 - e.T.armor;
  if (e.dmgRes) d *= 1 - e.dmgRes;
  const guard = campaignBossGuard(e);
  if (guard && o.src !== 'hazard' && o.src !== 'relay' && o.src !== 'burn'
    && Math.abs(angDiff(e.campaignAttack.heading, Math.atan2(P.y - e.y, P.x - e.x))) <= guard.arc) d *= guard.scale;
  if (e.armored) d *= 0.55;
  if ((e.boss || e.lt) && e.bossK !== undefined) { e.rawAcc = (e.rawAcc || 0) + d; d *= e.bossK; }
  const opening = bossOpening(e);
  if (opening) d *= opening.damage;
  if (e.shp > 0) { d = variantShield(e, d); if (d <= 0) { if (e.flash < -0.14) e.flash = 0.05; return 0; } }
  const before = e.hp;
  e.hp -= d;
  const real = Math.max(0, Math.min(before, d));
  if (!G.benchmark && o.src !== 'hazard' && o.src !== 'relay') G.dmgWin += real;
  if (e.armored && e.hp < e.maxHp * ELITE_ARMOR_AT && e.hp > 0) {
    // бронеплиты слетают, обнажённая машина ускоряется
    e.armored = false; e.spd *= 1.25;
    eliteWreck(e, true);
    FX.sparks(e.x, e.y, 18, '#9fdcff', 300, undefined, 0, 0.4); FX.ring(e.x, e.y, 6, e.r * 3, 0.35, '#9fdcff', 3);
    AUDIO.sfx('clank'); FX.text(e.x, e.y - e.r - 14, 'БРОНЯ СБИТА', '#9fdcff', 11);
  }
  if (e.flash < -0.14) e.flash = 0.07;
  const src = o.src || 'other';
  if (G.benchmark) recordBenchmarkHit(e, real, opening, src);
  G.dmgBy[src] = (G.dmgBy[src] || 0) + real;
  if (FX.dmgNumbers && (crit || (FX.texts.length < 26 && d >= 2 && Math.random() < 0.45))) FX.dmg(e.x, e.y - e.r, d, crit);
  if (o.kb) pushEnemy(e, o.kb, o.kx, o.ky);
  if (o.burn) applyBurn(e, o.burn, o.combo);
  if (o.chill) applyChill(e, o.chill, o.frost || 0, o.freeze, o.combo, o.freezeLedger);
  if (o.corrode) {
    const fresh = s.corrT <= 0;
    s.corr = Math.max(s.corr, o.corrode); s.corrT = Math.max(s.corrT, 2.5);
    // свежая коррозия на горящей / замороженной / оглушённой машине — реакция
    if (fresh && !o.combo && e.alive) {
      if (s.burnT > 0) react(e, 'thermite');
      else if (s.freezeT > 0 || s.frost >= 50 || (e.boss && s.chillT > 0)) react(e, 'brittle');
      else if (s.stunT > 0 || s.shockT > 0) react(e, 'short');
    }
  }
  if (o.stun && (o.stunChance === undefined || gameRandom() < o.stunChance)) applyEnemyStun(e, o.stun, o.combo);
  if (crit) {
    if (hasBranch('head', 'A')) P.look.tacticalFiredAt = G.time;
    if (hasBranch('head', 'A', 4)) s.markT = 3;
    if (hasBranch('head', 'A', 5) && !o.combo && gameRandom() < 0.25) critChain(e, d);
  }
  if (e.hp <= 0) killEnemy(e, o);
  return d;
}
function applyEnemyStun(e, duration, combo) {
  const s = e.st;
  if (!e.boss) s.stunT = Math.max(s.stunT, duration);
  else if (!combo) s.shockT = Math.max(s.shockT, duration);
  if (combo || !e.alive) return;
  if (s.corrT > 0) react(e, 'short');
  else if (s.chillT > 0 || s.freezeT > 0) react(e, 'super');
  else if (s.burnT > 0) react(e, 'plasma');
}
function enemyPushResistance(e) { return (e.T.kbRes || 0) + (e.boss ? 0.92 : 0) + (e.elite ? 0.5 : 0); }
function pushEnemy(e, strength, kx, ky) {
  const resistance = enemyPushResistance(e);
  if (resistance >= 1) return;
  if (kx === undefined) {
    const dx = e.x - P.x, dy = e.y - P.y;
    const distance = Math.hypot(dx, dy) || 1;
    kx = dx / distance;
    ky = dy / distance;
  }
  const push = strength * (1 - resistance) * P.stats.kb;
  e.kbx += kx * push;
  e.kby += ky * push;
}
function applyBurn(e, dps, combo) {
  const s = e.st, fresh = s.burnT <= 0;
  if (!combo && e.alive) {
    // огонь по замороженной (боссу — по охлаждённому) — термошок; свежий огонь по разъеденной / оглушённой — термит / пробой
    if ((s.freezeT > 0 || s.frost >= 50 || (e.boss && s.chillT > 0)) && react(e, 'thermo')) return;
    if (fresh) { if (s.corrT > 0) react(e, 'thermite'); else if (s.stunT > 0 || s.shockT > 0) react(e, 'plasma'); }
  }
  s.burn = Math.max(s.burn, dps); s.burnT = Math.max(s.burnT, 2.6);
}
function applyChill(e, slow, frost, freezeDur, combo, freezeLedger) {
  const s = e.st, fresh = s.chillT <= 0;
  s.chill = Math.max(s.chill, slow); s.chillT = Math.max(s.chillT, 1.2);
  if (!combo && fresh && e.alive) {
    if (s.stunT > 0 || s.shockT > 0) react(e, 'super');
    else if (e.boss && s.burnT > 0) react(e, 'thermo');
    else if (e.boss && s.corrT > 0) react(e, 'brittle');
  }
  if (e.boss) return;
  if (freezeLedger) {
    if (s.freezeT > 0) freezeLedger.add(e);
    if (freezeLedger.has(e)) frost = 0;
  }
  s.frost += frost;
  // полузамёрзшая горящая / разъеденная машина уже реагирует — огонь редко даёт дождаться полной заморозки
  if (!combo && s.frost >= 50 && s.burnT > 0 && react(e, 'thermo')) return;
  if (!combo && s.frost >= 50 && s.corrT > 0 && react(e, 'brittle')) return;
  if (s.frost >= 100) {
    s.frost = 0;
    // замерзает горящая — термошок, разъеденная — хрупкость
    if (!combo && s.burnT > 0 && react(e, 'thermo')) return;
    if (!combo && s.corrT > 0 && react(e, 'brittle')) return;
    s.freezeT = freezeDur || 1.5;
    if (freezeLedger) freezeLedger.add(e);
    AUDIO.sfx('freeze');
  }
}
function critChain(e, d) {
  let cur = e;
  const hit = new Set([e]);
  for (let i = 0; i < 3; i++) {
    let nx = null, bd = 120 * 120;
    eachEnemyIn(cur.x, cur.y, 120, n => { if (!hit.has(n) && targetable(n)) { const dd = d2(cur.x, cur.y, n.x, n.y); if (dd < bd) { bd = dd; nx = n; } } });
    if (!nx) break;
    FX.lightning(cur.x, cur.y, nx.x, nx.y, '#ff4d5e', 1.2, 0.14);
    hit.add(nx);
    hitEnemy(nx, d * 0.3, { src: 'crit', nocrit: true, combo: true });
    cur = nx;
  }
}

function killEnemy(e, o) {
  if (!e.alive) return;
  e.alive = false;
  if (G.benchmark) recordBenchmarkKill(e);
  cascadeDeath(e);
  const T = e.T;
  if (T.prop) {
    FX.debris(e.x, e.y, 10, '#5d6673', 160); FX.sparks(e.x, e.y, 8, '#ffb43d', 200);
    AUDIO.sfx('kill');
    dropPropLoot(e);
    return;
  }
  if (e.boss) { bossKilled(e); return; }
  if (T.ai === 'nest') { nestKilled(e); return; }
  if (e.airGroup) airRaidPilotDown(e);
  if (e.var) variantDeath(e);
  G.kills++;
  if (e.elite) {
    eliteWreck(e, false);
    if (e.affix === 'volatile') {
      // нестабильная элита: через секунду рвётся — круг предупреждает
      const x = e.x, y = e.y, dmg = e.dmg * 1.4;
      warnCircle(x, y, 92, 1.1, w => { FX.explosion(w.x, w.y, 92, '#ff4d2e', true); FX.addShake(8); AUDIO.sfx('boom', { big: true }); if (d2(w.x, w.y, P.x, P.y) < (w.r + P.r * 0.5) ** 2) hurtPlayer(dmg, null); });
    }
  }
  const odGain = (e.elite ? 7 : 0.38) * P.stats.odRate;
  if (!P.od.active) P.od.meter = Math.min(100, P.od.meter + odGain);
  const m = G.time / 60;
  const xp = e.xp * (1 + m * 0.02) * (e.elite ? 10 : 1) * (e.xpK || 1);
  dropGem(e.x, e.y, xp);
  if (e.ate) dropGem(e.x + 6, e.y, e.ate * 1.5);
  const luck = P.stats.luck;
  if (gameRandom() < 0.018 * luck) dropItem(e.x, e.y, 'scrap', gameRandi(1, 3));
  if (gameRandom() < 0.0025 * luck) dropItem(e.x, e.y, 'heal');
  if (e.elite) {
    dropItem(e.x, e.y, 'chest', 0, true);
    rollFieldVariant('elite');
  }
  // эффекты гибели
  const col = G.sector.pal.enemy;
  FX.debris(e.x, e.y, e.elite ? 12 : 3, col, 140);
  FX.sparks(e.x, e.y, e.elite ? 14 : 3, e.T.acc, 160);
  if (e.elite) { FX.explosion(e.x, e.y, 40, '#ffd36b', true); AUDIO.sfx('boom', { big: true }); }
  AUDIO.sfx('kill');
  if (T.split) for (let i = 0; i < 3; i++) { const a = i * TAU / 3 + gameRand(-0.3, 0.3); spawnEnemy(T.split, e.x + Math.cos(a) * 10, e.y + Math.sin(a) * 10); }
  // эффекты орудий
  if (P.gooOn && d2(e.x, e.y, P.x, P.y) < P.gooR * P.gooR) spawnArea('cloud', e.x, e.y, { r: 40 * P.stats.area, life: 2, dmg: 5 * P.stats.might, tick: 0.3, src: 'goo' });
  if (P.novaOn && e.st.burnT > 0) { FX.explosion(e.x, e.y, 22, '#ffb35c'); eachEnemyIn(e.x, e.y, 38 * P.stats.area, n => { hitEnemy(n, 20 * P.stats.might, { src: 'supernova', nocrit: true }); }); }
  if (P.zeroBonus && e.st.freezeT > 0) {
    FX.burst(e.x, e.y, 8, '#d8f7ff', 180, 0.4, 5);
    for (let i = 0; i < 6; i++) { const a = i * TAU / 6 + gameRand(-0.2, 0.2); spawnProj('shard', e.x, e.y, Math.cos(a) * 340, Math.sin(a) * 340, { dmg: 15 * P.stats.might, pierce: 2, r: 4, life: 0.5, src: 'zero' }); }
  }
}

/* ---------- Урон по игроку ---------- */
function hurtPlayer(dmg, src) {
  if (G.state !== 'play' || G.campaign?.cleared || P.iframes > 0 || P.od.active || G.tf.blocking || P.dash.t > 0 || DEBUG_GOD) return;
  const S = P.stats;
  if (P.shield.has && P.shield.ready) {
    P.shield.ready = false; P.shield.t = P.shield.cd; P.iframes = 0.6;
    FX.ring(P.x, P.y, 10, 60, 0.4, '#ff9a4a', 4); FX.burst(P.x, P.y, 14, '#ffb36b', 200, 0.4, 5);
    AUDIO.sfx('shield');
    if (P.parts.core.rank >= 4) { FX.explosion(P.x, P.y, 70, '#ff7a35', true); eachEnemyIn(P.x, P.y, 120 * S.area, e => { hitEnemy(e, 50 * S.might, { src: 'core', kb: 200, nocrit: true }); }); }
    return;
  }
  if (hasBranch('core', 'A', 4) && gameRandom() < 0.12) { P.iframes = 0.3; FX.text(P.x, P.y - 30, 'ПОГЛОЩЕНО', '#ffb43d', 12); FX.ring(P.x, P.y, 8, 40, 0.25, '#ffb43d', 2); return; }
  const brace = stabilizerBrace();
  const incoming = dmg * G.sector.dmg * (1 + G.threat * 0.08) - S.armor;
  const d = Math.max(1, incoming * (brace?.damageScale ?? 1));
  if (G.benchmark) recordBenchmarkLoss(P.hp, d);
  P.hp -= d; P.iframes = 0.42; P.hurtFlash = 1; G.lastHurtT = G.time; G.dmgTaken = (G.dmgTaken || 0) + d;
  P.hitA = src && src.x !== undefined ? Math.atan2(P.y - src.y, P.x - src.x) : undefined;
  FX.addShake(4); FX.flash('#ff2a3a', 0.18);
  FX.text(P.x, P.y - 30, '−' + Math.round(d), '#ff4d5e', 13);
  AUDIO.sfx('hurt');
  if (brace && P.parts.core.rank === 5 && P.hp > 0) stabilizerRelease();
  const protocol = P.protocol;
  if (protocol?.repairFraction && !P.repairUsed && P.hp > 0 && P.hp <= S.maxHp * protocol.repairAt) {
    P.repairUsed = true;
    heal(S.maxHp * protocol.repairFraction);
    FX.ring(P.x, P.y, 8, 55, 0.35, '#5dff9b', 3);
    AUDIO.sfx('heal');
    UI.banner(protocol.name.toUpperCase(), 'Восстановлено ' + Math.round(protocol.repairFraction * 100) + '% прочности', 'cyan');
  }
  if (src && src.alive && hasBranch('core', 'A')) {
    const thorns = moduleVariant('bastion', P.parts.core.variant)?.thorns ?? 1;
    const th = (P.parts.core.rank >= 4 ? 30 : 15) * S.might * thorns;
    hitEnemy(src, th, { src: 'core', kb: 160, nocrit: true });
  }
  if (hasBranch('core', 'A', 5) && G.time - P.citadelT > 0.8) {
    P.citadelT = G.time;
    FX.ring(P.x, P.y, 10, 130, 0.4, '#ffb43d', 5);
    eachEnemyIn(P.x, P.y, 130 * S.area, e => { hitEnemy(e, 40 * S.might, { src: 'core', kb: 260, nocrit: true }); });
  }
  if (P.hp <= 0) {
    if (G.campaign?.cleared) P.hp = 0;
    else playerDown();
  }
}
function playerDown() {
  if (hasBranch('core', 'B', 5) && !P.phoenixUsed) {
    P.phoenixUsed = true; revive(0.6, 'ФЕНИКС');
    return;
  }
  if (P.revives > 0) { P.revives--; revive(0.5, 'РЕЗЕРВНАЯ КОПИЯ'); return; }
  P.hp = 0;
  endRun(false);
}
function revive(frac, label) {
  P.hp = P.stats.maxHp * frac; P.iframes = 2.5;
  FX.flash('#ffd36b', 0.8); FX.addShake(12);
  FX.explosion(P.x, P.y, 140, '#ff7a35', true);
  FX.ring(P.x, P.y, 10, 380, 0.8, '#ffd36b', 6);
  eachEnemyIn(P.x, P.y, 300, e => { if (e.parent) return; if (!bossy(e)) hitEnemy(e, 9999, { src: 'core', nocrit: true }); else hitEnemy(e, 300, { src: 'core', nocrit: true }); });
  AUDIO.sfx('formBoom');
  UI.banner(label, 'Корпус восстановлен', 'gold');
}

/* ---------- Подбор ---------- */
function dropGem(x, y, v) {
  if (G.benchmark) return;
  if (G.gems.length >= GEM_CAP) {
    // переполнение: самый дальний от игрока кристалл вливается в новый, у места боя
    let fi = 0, fd = -1;
    for (let i = 0; i < G.gems.length; i++) { const g = G.gems[i]; if (g.mag) continue; const d = d2(g.x, g.y, P.x, P.y); if (d > fd) { fd = d; fi = i; } }
    v += G.gems[fi].v;
    G.gems[fi].dead = true;
    removeAt(G.gems, fi);
  }
  G.gems.push({ x: x + gameRand(-4, 4), y: y + gameRand(-4, 4), v, tier: gemTier(v), mag: false, sp: 0, t: rand(0, 6) });
}
function dropItem(x, y, kind, v, elite = false) {
  if (G.benchmark) return;
  const item = { x, y, kind, v: v || 0, t: 0, mag: false, sp: 0 };
  if (elite) item.elite = true;
  if (G.campaign && kind === 'chest') item.supply = rollCampaignSupply();
  G.items.push(item);
}
function dropPropLoot(e) {
  const r = gameRandom();
  const kind = r < 0.36 ? 'heal' : r < 0.62 ? 'scrap' : r < 0.76 ? 'magnet' : r < 0.9 ? 'bomb' : 'freeze';
  dropItem(e.x, e.y, kind, kind === 'scrap' ? gameRandi(3, 8) : 0);
  rollFieldVariant('cache');
}
function gainXp(v) {
  P.xp += v * P.stats.growth * (G.operation ? OPERATION_XP : 1);
  while (P.xp >= P.xpNext) {
    P.xp -= P.xpNext; P.level++; P.xpNext = xpReq(P.level); G.pendingLevels++;
    if (P.level >= 50) achieve('lvl50');
  }
}
function heal(v) {
  const before = P.hp;
  P.hp = Math.min(P.stats.maxHp, P.hp + v);
  if (P.hp - before >= 1) FX.text(P.x, P.y - 32, '+' + Math.round(P.hp - before), '#5dff9b', 13);
}
function rollCampaignSupply(random = gameRandom) {
  const roll = random();
  if (roll < 0.38) return 'heal';
  if (roll < 0.72) return 'scrap';
  return roll < 0.97 ? 'xp' : 'freeze';
}
function campaignSupplyKind(supply) {
  if (supply === 'heal' && P.hp > P.stats.maxHp - 2) return 'scrap';
  if (supply === 'freeze' && G.freezeT >= 2) return 'xp';
  return supply;
}
function collectCampaignSupply(item) {
  const kind = campaignSupplyKind(item.supply || rollCampaignSupply());
  if (kind === 'xp') {
    const xp = 12 + Math.floor(minutes()) * 2;
    gainXp(xp);
    FX.text(P.x, P.y - 32, '+' + Math.round(xp * P.stats.growth) + ' опыта', '#46e3ff', 13);
    AUDIO.sfx('gem');
    return;
  }
  const value = kind === 'heal' ? 10 + P.stats.maxHp * 0.07 : kind === 'scrap' ? gameRandi(3, 6) : 2;
  collectItem({ kind, v: value });
}
function collectItem(it) {
  switch (it.kind) {
    case 'heal':
      heal(it.v || 30 + P.stats.maxHp * 0.12);
      AUDIO.sfx('heal'); FX.ring(P.x, P.y, 8, 50, 0.35, '#5dff9b', 3);
      break;
    case 'scrap': { const v = Math.round(it.v * P.stats.greed * G.sector.scrap); G.scrapRun += v; FX.text(P.x, P.y - 34, '+' + v + ' лома', '#ffb43d', 12); AUDIO.sfx('coin'); break; }
    case 'magnet': for (const g of G.gems) g.mag = true; AUDIO.sfx('pick'); FX.ring(P.x, P.y, 10, 300, 0.6, '#46e3ff', 3); break;
    case 'bomb': empBlast(); break;
    case 'freeze': {
      const duration = it.v || 5;
      G.freezeT = Math.max(G.freezeT, duration);
      AUDIO.sfx('freeze'); FX.flash('#8fe8ff', 0.4);
      UI.banner('СТОП-КАДР', 'Рой заморожен на ' + duration + ' с', 'cyan');
      break;
    }
    case 'chest':
      if (G.campaign) collectCampaignSupply(it);
      else G.pendingChests.push({ big: false, elite: it.elite === true });
      break;
    case 'bigchest': {
      const chest = { big: true, elite: it.elite === true };
      if (G.campaign && it.v) chest.bossNumber = it.v;
      G.pendingChests.push(chest);
      break;
    }
  }
}
function empBlast() {
  FX.flash('#ff4f9a', 0.6); FX.addShake(10);
  FX.ring(P.x, P.y, 20, Math.max(VIEW.hw, VIEW.hh) * 1.3, 0.7, '#ff4f9a', 8);
  AUDIO.sfx('boom', { big: true });
  for (const e of G.enemies) if (e.alive && !e.T.prop && !e.parent && onScreen(e, 40)) hitEnemy(e, bossy(e) ? e.maxHp * 0.04 : Math.max(200, e.maxHp * 0.6), { src: 'emp', nocrit: true });
}
function updatePickups(dt) {
  const mr = P.stats.magnet, mr2 = mr * mr, cr = P.r + 7, cr2 = cr * cr;
  const arr = G.gems;
  for (let i = arr.length - 1; i >= 0; i--) {
    const g = arr[i];
    g.t += dt;
    const dd = d2(g.x, g.y, P.x, P.y);
    if (!g.mag && dd < mr2) g.mag = true;
    if (g.mag) {
      g.sp = Math.min(g.sp + 900 * dt, 900);
      const d = Math.sqrt(dd) || 1;
      const s = Math.max(g.sp, 120);
      g.x += (P.x - g.x) / d * s * dt; g.y += (P.y - g.y) / d * s * dt;
      if (dd < cr2 || d < s * dt) { gainXp(g.v); AUDIO.sfx('gem'); g.dead = true; removeAt(arr, i); }
    }
  }
  const it = G.items;
  for (let i = it.length - 1; i >= 0; i--) {
    const o = it[i];
    o.t += dt;
    const dd = d2(o.x, o.y, P.x, P.y);
    const isChest = o.kind === 'chest' || o.kind === 'bigchest';
    if (!o.mag && dd < (isChest ? 30 * 30 : mr2 * 0.5)) o.mag = true;
    if (o.mag) {
      o.sp = Math.min(o.sp + 700 * dt, 700);
      const d = Math.sqrt(dd) || 1, s = Math.max(o.sp, 100);
      o.x += (P.x - o.x) / d * s * dt; o.y += (P.y - o.y) / d * s * dt;
      if (dd < (cr + 4) * (cr + 4)) { collectItem(o); removeAt(it, i); continue; }
    }
    if (!isChest && o.t > 60 && !o.mag) removeAt(it, i);
  }
}

/* ---------- Игрок ---------- */
function trackSpiderWalk(dx, dy, dt, speed, walking) {
  const gait = P.spiderMotion ||= { travel: 0, weight: 0, x: 0, y: 1 };
  const distance = Math.hypot(dx, dy);
  const travel = walking ? Math.min(distance, speed * dt) : 0;
  const blend = 1 - Math.exp(-19 * dt);
  gait.weight = lerp(gait.weight, clamp(travel / (speed * dt || 1), 0, 1), blend);
  if (travel < 1e-6) return;
  const view = P.view === 'top' ? 'top' : 'front';
  // The playing field and the model use different vertical projections.
  const x = dx / distance, y = -dy / distance * Math.min(1.48, floorK() / Math.sin(VIEW_PITCH[view]));
  const c = Math.cos(P.hd), s = Math.sin(P.hd);
  gait.x = lerp(gait.x, -s * x - c * y, blend);
  gait.y = lerp(gait.y, c * x - s * y, blend);
  gait.travel += travel / robotK(P.look, view);
}

function trackSnakeTail() {
  const {x, y} = P;
  const trail = P.snakeTrail;
  if (!trail || P.split || trail.split || Math.hypot(x - trail.x, y - trail.y) > 28) {
    P.snakeTrail = {x, y, heading: P.hd + Math.PI, points: [{x, y}], split: !!P.split};
    invalidateRobotGeometry(P);
    return;
  }
  if (x === trail.x && y === trail.y) return;
  const last = trail.points[trail.points.length - 1];
  if (Math.hypot(x - last.x, y - last.y) >= 3) {
    trail.points.push({x, y});
    if (trail.points.length > 28) trail.points.shift();
  }
  trail.x = x;
  trail.y = y;
  invalidateRobotGeometry(P);
}

function updatePlayer(dt) {
  const S = P.stats;
  const mv = INPUT.move();
  const radiator = hasBranch('back', 'F');
  const mineLayer = hasBranch('back', 'I');
  const walking = P.dash.t <= 0 && !P.split;
  const beforeX = P.x, beforeY = P.y;
  if (P.slowT > 0) { P.slowT -= dt; if (Math.random() < dt * 10) FX.sparks(P.x + rand(-12, 12), P.y - upY(rand(4, 30)), 1, '#bff0ff', 40, -Math.PI / 2, 0.6, 0.4); }
  const noSlow = hasBranch('legs', 'C'), flying = hasBranch('back', 'C');
  if (noSlow && P.slowT > 0) P.slowT = 0;
  let sp = S.speed * (prototypeOverdriveActive() ? 1.2 : 1) * (G.webs && G.webs.length && !noSlow && !flying && inWeb(P.x, P.y) ? 0.5 : 1) * (P.slowT > 0 ? 0.6 : 1);
  let spiderLanded = false;
  if (P.dash.t > 0) {
    const spiderLeap = P.dash.leap;
    P.dash.t -= dt;
    spiderLanded = spiderLeap && P.dash.t <= 0;
    const ds = 640;
    P.x += P.dash.dx * ds * dt; P.y += P.dash.dy * ds * dt;
    if (G.benchmark) constrainWorkshopBenchmarkPlayer();
    if (!P.split && Math.random() < 0.9 && (!spiderLeap || P.dash.t <= P.dash.spiderGhostAt)) {
      const life = spiderLeap ? 0.11 : 0.25;
      FX.ghosts.push({ x: P.x, y: P.y, life, max: life, face: P.face, alpha: spiderLeap ? 0.26 : undefined });
      if (spiderLeap) P.dash.spiderGhostAt = P.dash.t - 0.054;
    }
    if (hasBranch('legs', 'B') && !hasBranch('legs', 'B', 5)) {
      P.dash.trailT -= dt;
      if (P.dash.trailT <= 0) { P.dash.trailT = 0.03; spawnArea('fire', P.x, P.y + 12, { r: 20, life: 2.2, dmg: (P.parts.legs.rank >= 4 ? 9 : 5) * S.might, tick: 0.25, burn: 4 * S.burn, src: 'legs' }); }
    }
    if (hasBranch('legs', 'A', 5)) {
      eachEnemyIn(P.x, P.y, P.r + 14, e => {
        if (P.dash.hit.has(e)) return;
        P.dash.hit.add(e);
        hitEnemy(e, 80 * S.might, { src: 'legs', kb: 360, kx: P.dash.dx, ky: P.dash.dy, stun: 0.8 });
        FX.sparks(e.x, e.y, 6, '#ffd23f', 240);
      });
    }
    if (hasBranch('back', 'C', 4)) {
      eachEnemyIn(P.x, P.y, P.r + 22, e => {
        if (P.dash.hit.has(e)) return;
        P.dash.hit.add(e);
        hitEnemy(e, 60 * S.might, { src: 'back', kb: 300, kx: P.dash.dx, ky: P.dash.dy });
        FX.slash(e.x, bodyY(e), Math.atan2(P.dash.dy, P.dash.dx) + Math.PI / 2, 1.2, 18, 0.18, '#ffd36b');
      });
    }
    if (P.dash.leap && !spiderLanded) P.hop = Math.sin(Math.PI * (1 - P.dash.t / P.dash.T)) * 26;
  } else {
    P.vx = mv.x * sp; P.vy = mv.y * sp;
    P.x += P.vx * dt; P.y += P.vy * dt;
    if (G.benchmark) constrainWorkshopBenchmarkPlayer();
  }
  // постройки: робот обходит их (и в рывке тоже упирается)
  if (BLD_LIST.length) collideStructures(P, P.r * 0.7);
  if (spiderLanded) spiderLand();
  const moving = Math.hypot(mv.x, mv.y);
  const dx = P.x - beforeX, dy = P.y - beforeY;
  const radiatorTravel = radiator && walking && moving > 0.1 ? Math.hypot(dx, dy) : 0;
  P.moving = lerp(P.moving, moving > 0.1 ? 1 : 0, 1 - Math.exp(-10 * dt));
  // корпус доворачивается к цели; без цели — по ходу, а в покое — лицом к камере
  const tgt = nearestEnemy(P.x, P.y, 560), mvA = Math.atan2(mv.y, mv.x);
  const holding = P.weapons.find(w => !w.hidden && (w.st.beltLeft > 0 || w.st.cannonAim !== undefined ||
    w.st.magnetAim !== undefined || w.st.faultAngle !== undefined));
  const lane = holding?.st.cannonAim ?? holding?.st.magnetAim ?? holding?.st.beltAngle ?? holding?.st.faultAngle;
  const want = lane ?? (tgt ? Math.atan2(tgt.y - P.y, tgt.x - P.x) : (moving > 0.1 ? mvA : P.still > 1.6 ? Math.PI / 2 : P.aim));
  P.aim += angDiff(P.aim, want) * Math.min(1, dt * (lane !== undefined || tgt || moving > 0.1 ? 14 : 3));
  // ноги идут по ходу движения; если цель за спиной — шагают задом, не выкручивая корпус
  if (moving > 0.1) {
    const dd = Math.abs(angDiff(P.aim, mvA));
    if (P.back ? dd < 1.35 : dd > 1.95) P.back = !P.back;
    P.hd += angDiff(P.hd, P.back ? mvA + Math.PI : mvA) * Math.min(1, dt * 12);
  } else if (Math.abs(angDiff(P.hd, P.aim)) > 1.1) P.hd += angDiff(P.hd, P.aim) * Math.min(1, dt * 5);
  if (tgt) P.face = Math.cos(P.aim) >= 0 ? 1 : -1;
  else if (mv.x > 0.15) P.face = 1; else if (mv.x < -0.15) P.face = -1;
  P.squash = Math.max(0, P.squash - dt * 5);
  P.kick = Math.max(0, P.kick - dt * 6);
  // голова опережает корпус: смотрит прямо на цель; в бою — короткие доглядывания, без целей — осматривается
  const hyT = tgt ? clamp(angDiff(P.aim, Math.atan2(tgt.y - P.y, tgt.x - P.x)) * 1.6, -0.9, 0.9) + Math.sin(G.time * 1.7) * 0.12
    : moving > 0.1 ? 0 : Math.sin(G.time * 0.55) * 0.55 + Math.sin(G.time * 1.9) * 0.12;
  P.hy += (hyT - P.hy) * Math.min(1, dt * 9);
  if (P.split) { P.split.t += dt; if (P.split.t >= P.split.dur + 0.04) splitArrive(); }
  if (noSlow) trackSpiderWalk(dx, dy, dt, sp, walking && !flying && moving > 0.1);
  P.wp += dt * (6 + S.speed / 30) * moving;
  // шаги: каждая постановка стопы отмечается на чертеже пола
  const lg = P.parts.legs, walker = lg.rank < 3 || lg.branch === 'D' || lg.branch === 'F';
  if (moving > 0.1 && Math.sign(Math.cos(P.wp)) !== P.stepS) {
    P.stepS = Math.sign(Math.cos(P.wp)) || 1;
    if (walker && P.look && !P.split) {
      const view = P.view === 'top' ? 'top' : 'front', k = robotK(P.look, view), side = P.stepS, sp = Math.sin(VIEW_PITCH[view]);
      const fx = P.x - Math.sin(P.hd) * side * 5.2 * k, fy = P.y + upY(feetY(P.look, view) + Math.cos(P.hd) * side * 5.2 * k * sp);
      FX.ring(fx, fy, 1.5, 9 * k, 0.32, '#46e3ff', 1);
      FX.dot(fx, fy, rand(-20, 20), rand(-14, 4), 0.3, 1.6, '#bff6ff', 0.4);
    }
  } else if (moving > 0.1 && lg.rank >= 3 && lg.branch === 'A' && Math.random() < dt * 14) {
    // гусеницы поднимают крошку
    const view = P.view === 'top' ? 'top' : 'front', k = robotK(P.look, view);
    FX.dot(P.x - Math.cos(P.hd) * 14 * k + rand(-6, 6), P.y + upY(feetY(P.look, view) - Math.sin(P.hd) * 5 * k), -Math.cos(P.hd) * 40 + rand(-15, 15), rand(-25, -5), 0.35, 1.8, '#6f86a6', 0.5);
  }
  P.dist += Math.hypot(P.vx, P.vy) * dt;
  if (moving < 0.1) P.still += dt; else P.still = 0;
  P.siege = hasBranch('arms', 'A', 5) && P.still > 0.7;
  G.dmgMul = (prototypeOverdriveActive() ? 1.5 : 1) * (P.siege ? 1.35 : 1) * (G.surgeT > 0 ? 1.25 : 1);
  if (walking && moving > 0.1 && dx * mv.x + dy * mv.y > 1e-8) {
    const mineWeapon = P.weapons.find(w => w.id === 'trailmine' && !w.hidden);
    if (mineLayer || mineWeapon) {
      const travel = Math.min(Math.hypot(dx, dy), sp * moving * dt);
      if (mineLayer) updateMineLayer(beforeX, beforeY, dx, dy, travel);
      if (mineWeapon) layMineRoute(mineWeapon, beforeX, beforeY, dx, dy, travel);
    }
  }
  // рывок
  if (P.dash.charges < P.dash.max) {
    P.dash.cdT -= dt;
    if (P.dash.cdT <= 0) { P.dash.charges++; P.dash.cdT = (P.dash.charges < P.dash.max) ? 2.6 * S.dashCd : 0; }
  }
  if (INPUT.consume('dash')) tryDash(mv);
  if (INPUT.consume('od')) tryOverdrive();
  // таймеры
  if (P.iframes > 0) P.iframes -= dt;
  P.hurtFlash = Math.max(0, P.hurtFlash - dt * 3);
  P.fire = Math.max(0, P.fire - dt * 6);
  if (S.regen > 0 && P.hp < S.maxHp) { P.hp = Math.min(S.maxHp, P.hp + S.regen * dt); }
  branchTick(dt);
  if (hasBranch('core', 'E')) updateStabilizer(dt, moving);
  if (radiator) updateRadiator(radiatorTravel);
  if (P.shield.has && !P.shield.ready) { P.shield.t -= dt; if (P.shield.t <= 0) { P.shield.ready = true; FX.ring(P.x, P.y, 30, 16, 0.3, '#ff9a4a', 2); } }
  // овердрайв
  if (P.od.active) {
    P.od.t -= dt;
    P.od.meter = clamp(100 * P.od.t / (P.od.duration || S.odDur), 0, 100);
    if (prototypeOverdriveActive() && Math.random() < 0.6) FX.ghosts.push({ x: P.x, y: P.y, life: 0.18, max: 0.18, face: P.face, od: true });
    odClassTick(dt);
    if (P.od.t <= 0) endOverdrive();
  } else if (P.od.meter < 100) {
    P.od.meter = Math.min(100, P.od.meter + 0.12 * S.odRate * dt);
  }
  // давление гусеницами
  if (hasBranch('legs', 'A') && P.moving > 0.3) {
    P.ramT -= dt;
    if (P.ramT <= 0) {
      P.ramT = 0.3;
      const dmg = (P.parts.legs.rank >= 4 ? 26 : 13) * S.might;
      eachEnemyIn(P.x, P.y + 10, P.r + 10, e => { if (!e.T.prop || true) { hitEnemy(e, dmg, { src: 'legs', kb: 140, nocrit: true }); FX.sparks(e.x, e.y, 3, '#ffd23f', 160); } });
    }
  }
  // Кассеты выпускают по заряду из каждой активной ячейки.
  if (hasBranch('back', 'A')) {
    P.pulseBankT -= dt * (prototypeOverdriveActive() ? 2 : 1);
    if (P.pulseBankT <= 0) {
      const r = P.parts.back.rank;
      P.pulseBankT = 2.4 * S.cdMul;
      const n = r === 3 ? 2 : r === 4 ? 4 : 6;
      const dmg = (r >= 5 ? 20 : 12) * S.might;
      P.look.pulseBankFiredAt = G.time;
      invalidateRobotGeometry(P);
      const ports = playerPoints().an;
      const pitch = meshPitch(P.view);
      for (let i = 0; i < n; i++) {
        const right = i % 2 === 1, row = Math.floor(i / 2), side = right ? 1 : -1;
        const port = ports['cell' + (right ? 'R' : 'L') + row];
        let x = P.x + side * 10, y = P.y - 18;
        let angle = -Math.PI / 2 + side * (0.5 + row * 0.35);
        if (port) {
          x = P.x + port.x;
          y = P.y + upY(port.y - (P.hop || 0));
          const [dx,dy,dz] = port.dir;
          const dyWorld = upY(-dy * Math.sin(pitch) - dz * Math.cos(pitch));
          if (Math.hypot(dx,dyWorld) > .04) angle = Math.atan2(dyWorld,dx);
        }
        spawnProj('pulseBolt', x, y, Math.cos(angle) * 260, Math.sin(angle) * 260, { dmg, pierce: 1, r: 5, life: 2.2, src: 'back', homing: 7, speed: 420 * S.projSpd, delay: 0.18 });
      }
    }
  }
  // гало-кольцо
  if (hasBranch('back', 'B')) {
    P.haloT -= dt;
    if (P.haloT <= 0) {
      P.haloT = 0.4;
      const r = P.parts.back.rank;
      const rad = (r >= 5 ? 72 : 48) * S.area, dmg = (r >= 4 ? 8 : 5) * S.might;
      eachEnemyIn(P.x, P.y, rad, e => {
        P.look.haloFiredAt = G.time;
        hitEnemy(e, dmg, { src: 'back', nocrit: true, burn: 2 * S.burn });
      });
    }
  }
  // импульс радара
  if (hasBranch('head', 'B', 4)) {
    P.pulseT -= dt;
    if (P.pulseT <= 0) {
      P.pulseT = 40;
      P.look.radarFiredAt = G.time;
      for (const g of G.gems) g.mag = true;
      FX.radarSweep(P.x, P.y);
      AUDIO.sfx('pick');
    }
  }
}

function updateStabilizer(dt, moving) {
  const stage = stabilizerStage(P.parts.core);
  const settled = moving < 0.1 && P.dash.t <= 0 && !P.split;
  P.stabilizerHold = settled ? Math.min(stage.settle, (P.stabilizerHold || 0) + dt) : 0;
  P.look.stabilizerSet = Math.max(P.stabilizerHold / stage.settle, (P.look.stabilizerSet || 0) - 8 * dt);
}

function stabilizerBrace() {
  if (!P || !hasBranch('core', 'E') || P.dash.t > 0 || P.split) return null;
  const stage = stabilizerStage(P.parts.core);
  return P.stabilizerHold >= stage.settle ? stage : null;
}

function stabilizerCurrentScale() { return stabilizerBrace()?.currentScale ?? 1; }

function leaveStabilizerPatch() {
  if (P.parts.core.variant !== 'brace-release' || !stabilizerBrace() || G.time < (P.stabilizerPatchReadyAt || 0)) return;
  const { radius, duration, cooldown, color } = STABILIZER_PATCH;
  G.stabilizerPatch = { x: P.x, y: P.y, r: radius, until: G.time + duration };
  P.stabilizerHold = 0;
  P.stabilizerPatchReadyAt = G.time + cooldown;
  P.look.stabilizerFiredAt = G.time;
  invalidateRobotGeometry(P);
  FX.ring(P.x, P.y, 13, radius, 0.32, color, 2);
  AUDIO.sfx('clank');
}

function stabilizerRelease() {
  if (G.time < (P.stabilizerReadyAt || 0)) return;
  P.stabilizerReadyAt = G.time + 4;
  P.look.stabilizerFiredAt = G.time;
  invalidateRobotGeometry(P);
  const radius = 68;
  eachEnemyIn(P.x, P.y, radius, e => {
    if (targetable(e) && !e.inv && !bossy(e) && !e.T.airborne && d2(P.x, P.y, e.x, e.y) <= radius * radius)
      pushEnemy(e, 210);
  });
  FX.ring(P.x, P.y, 18, radius, 0.34, '#7ee9e2', 2);
  AUDIO.sfx('clank');
}

function updateRadiator(distance) {
  const stage = RADIATOR_STAGES[P.parts.back.rank - 3];
  const previous = P.look.radiatorCharge || 0;
  const charge = Math.min(1, previous + distance / stage.distance);
  P.look.radiatorCharge = charge;
  if (charge < 1 || P.still < 0.16 || P.dash.t > 0 || P.split) return;

  const angle = P.aim + Math.PI;
  const x = P.x + Math.cos(angle) * 10, y = P.y + Math.sin(angle) * 10;
  const radius = stage.radius * P.stats.area;
  const targets = [];
  eachEnemyIn(x, y, radius, e => {
    if (e.inv || e.parent || e.T.airborne || e.leapH > 12 || !targetable(e)) return;
    const dx = e.x - x, dy = e.y - y, distance = dx * dx + dy * dy;
    if (distance <= radius * radius && Math.abs(angDiff(angle, Math.atan2(dy, dx))) <= RADIATOR_HALF_ANGLE) {
      targets.push({ enemy: e, distance });
    }
  });
  if (!targets.length) return;

  P.look.radiatorCharge = 0;
  P.look.radiatorFiredAt = G.time;
  invalidateRobotGeometry(P);
  const port = playerPoints().an.radiatorVent;
  if (port && !reduceGameMotion()) FX.sparks(P.x + port.x, P.y + upY(port.y), 7, '#ffad57', 125, angle, 0.7, 0.3);
  spawnArea('radiator', x, y, { r: radius, angle, life: 0.42 });
  AUDIO.sfx('thump');
  targets.sort((a, b) => a.distance - b.distance);
  for (const { enemy } of targets.slice(0, stage.targets)) {
    hitEnemy(enemy, stage.damage * P.stats.might, {
      src: 'back', kb: stage.push, burn: (stage.burn || 0) * P.stats.burn, nocrit: true,
    });
  }
}
function tryDash(mv) {
  if (P.dash.charges <= 0 || P.dash.t > 0) return;
  leaveStabilizerPatch();
  let dx = mv.x, dy = mv.y;
  const l = Math.hypot(dx, dy);
  if (l < 0.1) { dx = Math.cos(P.aim); dy = Math.sin(P.aim); } else { dx /= l; dy /= l; }
  if (P.dash.charges === P.dash.max) P.dash.cdT = 2.6 * P.stats.dashCd;
  P.dash.charges--;
  if (hasBranch('back','C',4)) {
    P.look.repulsorFiredAt = G.time;
    invalidateRobotGeometry(P);
  }
  if (hasBranch('legs', 'C', 5)) {
    // прыжок паука: длиннее и выше обычного рывка, при приземлении — волна и паутина
    P.dash.t = P.dash.T = 0.36; P.dash.dx = dx * 0.62; P.dash.dy = dy * 0.62; P.dash.hit = new Set(); P.dash.leap = true;
    P.dash.spiderGhostAt = P.dash.t;
    P.iframes = Math.max(P.iframes, 0.45);
    AUDIO.sfx('dash'); FX.ring(P.x, P.y, 6, 36, 0.25, '#c6ff3d', 2);
    return;
  }
  P.dash.leap = false;
  if (hasBranch('legs', 'B', 5)) {
    // фазовый скачок
    const S = P.stats, dist = 160;
    const ox = P.x, oy = P.y;
    blinkBoom(ox, oy);
    P.x += dx * dist; P.y += dy * dist;
    if (G.benchmark) constrainWorkshopBenchmarkPlayer();
    startSplit(ox, oy, P.x, P.y, 0.14);
    blinkBoom(P.x, P.y);
    P.iframes = Math.max(P.iframes, 0.35);
    for (let i = 0; i < 6; i++) FX.ghosts.push({ x: lerp(ox, P.x, i / 6), y: lerp(oy, P.y, i / 6), life: 0.3, max: 0.3, face: P.face });
    AUDIO.sfx('blink');
    return;
  }
  const turbine = hasBranch('legs', 'E') ? moduleVariant('turbine', P.parts.legs.variant) : null;
  const duration = turbine?.id === 'step' ? 0.15 : 0.22;
  P.dash.t = duration; P.dash.dx = dx; P.dash.dy = dy; P.dash.hit = new Set();
  P.iframes = Math.max(P.iframes, 0.34);
  startSplit(P.x, P.y, P.x + dx * 640 * duration, P.y + dy * 640 * duration, duration);
  AUDIO.sfx('dash');
  FX.ring(P.x, P.y, 6, 40, 0.25, '#bff6ff', 2);
}
// робот разлетается на модули, каждый летит своей дугой и собирается в точке назначения
const SPLIT_PARTS = [
  { only: 'legs', d: 0.0 }, { only: 'back', d: 0.05 }, { only: 'core', d: 0.02 },
  { only: 'arms', armSide: -1, d: 0.07 }, { only: 'arms', armSide: 1, d: 0.04 }, { only: 'head', d: 0.09 },
];
function startSplit(fx, fy, tx, ty, dur) {
  if (G.benchmark) {
    tx = clamp(tx, -BENCHMARK_ARENA.halfWidth, BENCHMARK_ARENA.halfWidth);
    ty = clamp(ty, -BENCHMARK_ARENA.halfHeight, BENCHMARK_ARENA.halfHeight);
  }
  const dx = tx - fx, dy = ty - fy, l = Math.hypot(dx, dy) || 1, nx = -dy / l, ny = dx / l;
  P.split = { t: 0, dur, fx, fy, tx, ty, parts: SPLIT_PARTS.map((p, i) => Object.assign({}, p, { bend: (i % 2 ? 1 : -1) * rand(28, 64), nx, ny, spin: rand(-2.4, 2.4), ax: [rand(-1, 1), rand(-1, 1), rand(-0.4, 0.4)] })) };
  FX.speedDir = Math.atan2(dy, dx); FX.speedT = dur + 0.1;
  FX.shards(fx, fy, 6, '#bff6ff', 140);
}
function splitArrive() {
  const s = P.split;
  P.split = null;
  if (hasBranch('legs', 'F', 5)) P.interruptDashAngle = Math.atan2(s.ty - s.fy, s.tx - s.fx);
  if (hasBranch('legs', 'E') && P.parts.legs.variant === 'reverse') P.turbineReversalPending = true;
  P.squash = 0.75;
  FX.ring(P.x, P.y, 4, 64, 0.3, '#eaf6ff', 2.5);
  FX.sparks(P.x, P.y, 12, '#bff6ff', 240, undefined, 0, 0.35);
  FX.light(P.x, P.y, 110, '#46e3ff', 0.5);
  AUDIO.sfx('clank');
}
function updateTurbineReversal() {
  if (!P.turbineReversalPending) return;
  P.turbineReversalPending = false;
  if (G.time < (P.turbineReversalReadyAt || 0) || !hasBranch('legs', 'E') || P.parts.legs.variant !== 'reverse') return;
  P.turbineReversalReadyAt = G.time + 3;
  const { x, y } = P, radius = 62;
  const nearby = [];
  eachEnemyIn(x, y, radius, e => {
    const distance = d2(x, y, e.x, e.y);
    if (distance <= radius ** 2 && groundedCombatTarget(e) && !bossy(e)) nearby.push({ e, distance });
  });
  nearby.sort((a, b) => a.distance - b.distance || a.e.id - b.e.id);
  for (const { e } of nearby.slice(0, 5)) pushEnemy(e, 180);
  FX.ring(x, y, 15, radius, 0.3, '#bdf7ff', 1.8);
}
/* ---------- Новые блоки трансформации: паук, многорук, репульсоры ---------- */
// приземление прыжка паука: ударная волна и паутина, в которой вязнет Рой
function spiderLand() {
  const S = P.stats;
  P.hop = 0; P.dash.leap = false;
  P.spiderTouchdownAt = G.time;
  spawnArea('ring', P.x, P.y, { r: 0, maxR: 95 * S.area, life: 0.3, dmg: 40 * S.might, kb: 220, stun: 0.4, src: 'legs', hits: new Set(), col: '#c6ff3d', rot: rand(0, TAU) });
  spawnArea('eweb', P.x, P.y, { r: 85 * S.area, life: 3.2, tick: 0.25, src: 'legs', rot: rand(0, TAU) });
  FX.addShake(4); AUDIO.sfx('thump');
}
function spiderSting(targets) {
  if (!targets.length) return;
  const { pa } = playerPoints();
  const toes = Object.entries(pa).filter(([id]) => /^ankle[LR]\d$/.test(id))
    .map(([, p]) => ({ x: P.x + p.x, y: P.y + upY(p.y - (P.hop || 0)) }));
  for (const e of targets) {
    const y = bodyY(e);
    let nearest = 0;
    for (let i = 1; i < toes.length; i++) {
      if (d2(toes[i].x, toes[i].y, e.x, y) < d2(toes[nearest].x, toes[nearest].y, e.x, y)) nearest = i;
    }
    const [toe] = toes.splice(nearest, 1);
    hitEnemy(e, 12 * P.stats.might, { src: 'legs', corrode: 0.2, nocrit: false });
    FX.beam(toe?.x ?? P.x, toe?.y ?? P.y, e.x, y, 0.8, 0.1, '#c6ff3d');
    FX.hexRing(e.x, y, 1.5, 7, 0.14, '#c6ff3d', 1);
  }
}
function branchTick(dt) {
  workshopVisorTick(dt);
  const S = P.stats;
  // жала паука: до трёх ближайших целей у лап, урон и коррозия
  if (hasBranch('legs', 'C', 4)) {
    P.stingT = (P.stingT || 0) - dt;
    if (P.stingT <= 0) {
      P.stingT = 0.5;
      const k = robotK(P.look, P.view === 'top' ? 'top' : 'front');
      spiderSting(nearestK(P.x, P.y, 3, 26 * k + 22));
    }
  }
  // мини-пушки многорука: каждая по своей цели, стволы и руки наводятся (P.mg — углы от курса корпуса)
  if (hasBranch('arms', 'C')) miniGuns(dt);
  else if (P.mg && P.mg.length) { P.mg.length = 0; P.mgF.length = 0; }
  // Диски сбрасывают накопленный заряд общей волной тяги.
  if (hasBranch('back', 'C', 5)) {
    P.repulsorT = (P.repulsorT ?? 2.5) - dt * (P.moving > 0.3 ? 1 : 0.5);
    if (P.repulsorT <= 0) {
      P.repulsorT = 2.5;
      P.look.repulsorFiredAt = G.time;
      invalidateRobotGeometry(P);
      spawnArea('ring', P.x, P.y, { r: 0, maxR: 120 * S.area, life: 0.32, dmg: 16 * S.might, kb: 340, src: 'back', hits: new Set(), col: '#ffd36b', rot: rand(0, TAU) });
      AUDIO.sfx('thump');
    }
  }
}

function groundedCombatTarget(e) {
  return targetable(e) && !e.hackRank && !e.inv && !e.parent && !e.ai?.node && !e.T.airborne && !EM[e.tid]?.fly && !(e.leapH > 12) && (e.boss || e.T.spd > 0);
}

function interruptible(e) {
  return groundedCombatTarget(e) && !e.boss && !e.lt && !e.elite && !e.mag && G.time >= (e.interruptReadyAt || 0);
}

function interruptTarget(e, duration) {
  e.interruptReadyAt = G.time + INTERRUPT_TARGET_COOLDOWN;
  e.interruptExposureUntil = G.time + TECHNIQUE_LINKS.grenadeInterrupt.window;
  if (e.T.ai === 'charger' && e.ai.s === 'wind') {
    e.ai.s = 'rest';
    e.ai.t = 0.35;
  }
  applyEnemyStun(e, duration, false);
}

function relayInterrupt(from, primary) {
  const { radius, stun } = INTERRUPT_RELAY;
  let next = null, nearest = radius ** 2;
  eachEnemyIn(from.x, from.y, radius, e => {
    if (!interruptible(e) || primary.some(item => item.enemy === e) || Math.max(e.st.stunT, e.st.freezeT) >= stun) return;
    const distance = d2(from.x, from.y, e.x, e.y);
    if (distance > nearest || (distance === nearest && next && e.id >= next.id)) return;
    nearest = distance;
    next = e;
  });
  if (!next) return;
  interruptTarget(next, stun);
  FX.beam(from.x, bodyY(from), next.x, bodyY(next), 1.55, 0.19, INTERRUPT_COLOR);
}

function updateInterrupt() {
  if (G.interruptPulse && G.time >= G.interruptPulse.until) G.interruptPulse = null;
  const dashAngle = P.interruptDashAngle;
  P.interruptDashAngle = undefined;
  if (!hasBranch('legs', 'F') || P.look.parts.legs.branch !== 'F' || P.split || P.dash.t > 0 || G.time < (P.interruptReadyAt || 0)) return;
  const { x, y } = P, rank = P.parts.legs.rank, stage = INTERRUPT_STAGES[rank - 3];
  const mode = P.parts.legs.variant;
  const dash = dashAngle !== undefined && rank === 5;
  const angle = dash ? dashAngle : P.aim;
  const r = (dash ? stage.dashRadius : stage.radius) * (mode === 'long-pad' ? 1.18 : 1);
  const half = (dash ? stage.dashHalf : stage.half) * (mode === 'long-pad' ? 0.8 : 1);
  const duration = stage.stun * (mode === 'motor-pause' ? 1.45 : 1);
  const targets = [];
  eachEnemyIn(x, y, r, enemy => {
    if (!interruptible(enemy)) return;
    const winding = enemy.T.ai === 'charger' && enemy.ai.s === 'wind';
    if (!winding && Math.max(enemy.st.stunT, enemy.st.freezeT) >= duration) return;
    const dx = enemy.x - x, dy = enemy.y - y, distance = dx * dx + dy * dy;
    if (distance > r * r || Math.abs(angDiff(angle, Math.atan2(dy, dx))) > half) return;
    targets.push({ enemy, distance, winding });
  });
  if (!targets.length) return;
  targets.sort((a, b) => Number(b.winding) - Number(a.winding) || a.distance - b.distance || a.enemy.id - b.enemy.id);
  G.interruptPulse = { x, y, angle, half, r, rank, dash, start: G.time, until: G.time + (dash ? 0.42 : 0.35) };
  P.interruptReadyAt = G.time + INTERRUPT_COOLDOWN + (mode === 'motor-pause' ? 0.7 : mode === 'relay-pad' ? 0.55 : 0);
  P.look.interruptFiredAt = G.time;
  P.squash = Math.max(P.squash, 0.35);
  invalidateRobotGeometry(P);
  AUDIO.sfx('thump');
  if (!reduceGameMotion()) {
    const { interruptPadL, interruptPadR } = playerPoints().an;
    for (const pad of [interruptPadL, interruptPadR]) if (pad) FX.sparks(x + pad.x, y + upY(pad.y), 4, INTERRUPT_COLOR, 70, angle, 0.7, 0.22);
  }
  const primary = targets.slice(0, stage.count);
  for (const { enemy } of primary) if (enemy.alive) interruptTarget(enemy, duration);
  if (mode === 'relay-pad') relayInterrupt(primary[0].enemy, primary);
}

function shoveTarget(e) {
  return groundedCombatTarget(e) && !e.boss && !e.lt && !e.mag && enemyPushResistance(e) < 1;
}

function updateShove() {
  if (G.shovePulse && G.time >= G.shovePulse.until) G.shovePulse = null;
  if (!hasBranch('arms', 'E') || P.look.parts.arms.branch !== 'E' || P.split || P.dash.t > 0 || G.time < (P.shoveReadyAt || 0)) return;
  const { x, y } = P, rank = P.parts.arms.rank, stage = SHOVE_STAGES[rank - 3];
  const r = stage.radius, half = stage.half;
  const angle = Math.hypot(P.vx, P.vy) > 0.15 * P.stats.speed ? Math.atan2(P.vy, P.vx) : P.aim;
  const targets = [];
  eachEnemyIn(x, y, r, enemy => {
    if (!shoveTarget(enemy)) return;
    const dx = enemy.x - x, dy = enemy.y - y, distance = dx * dx + dy * dy;
    if (distance > r * r || Math.abs(angDiff(angle, Math.atan2(dy, dx))) > half) return;
    targets.push({ enemy, distance });
  });
  if (!targets.length) return;
  targets.sort((a, b) => a.distance - b.distance || a.enemy.id - b.enemy.id);
  const moved = targets.slice(0, stage.count).map(item => item.enemy);
  const dx = Math.cos(angle), dy = Math.sin(angle);
  for (const enemy of moved) pushEnemy(enemy, stage.impulse, dx, dy);
  const travel = stage.transfer ? { source: moved[0], moved, dx, dy, until: G.time + stage.transferWindow } : null;
  G.shovePulse = { x, y, angle, half, r, rank, start: G.time, until: G.time + 0.47, impact: null, travel };
  P.shoveReadyAt = G.time + SHOVE_COOLDOWN;
  P.look.shoveFiredAt = G.time;
  invalidateRobotGeometry(P);
  AUDIO.sfx('thump');
  if (!reduceGameMotion()) {
    const { shovePadL, shovePadR } = playerPoints().an;
    for (const pad of [shovePadL, shovePadR]) if (pad) FX.sparks(x + pad.x, y + upY(pad.y), 4, SHOVE_COLOR, 100, angle, 0.36, 0.21);
  }
}

function transferShove(pulse, x0, y0) {
  const travel = pulse.travel, source = travel.source;
  if (G.time >= travel.until || !shoveTarget(source)) { pulse.travel = null; return; }
  if (source.kbx * travel.dx + source.kby * travel.dy <= 0) { pulse.travel = null; return; }
  const mx = source.x - x0, my = source.y - y0, length = Math.hypot(mx, my);
  if (length < 0.01 || mx * travel.dx + my * travel.dy <= 0) return;
  const ux = mx / length, uy = my / length;
  let first = null, entry = Infinity;
  eachEnemyIn(x0 + mx / 2, y0 + my / 2, source.r + length / 2, enemy => {
    if (travel.moved.includes(enemy) || !shoveTarget(enemy)) return;
    const dx = enemy.x - x0, dy = enemy.y - y0;
    const along = dx * ux + dy * uy;
    if (along <= 0 || dx * travel.dx + dy * travel.dy <= 0) return;
    const radii = source.r + enemy.r;
    const overlap = radii * radii - (dx * dx + dy * dy - along * along);
    if (overlap < 0) return;
    const touch = Math.max(0, along - Math.sqrt(overlap));
    if (touch > length || touch > entry || (touch === entry && first && enemy.id >= first.id)) return;
    first = enemy;
    entry = touch;
  });
  if (!first) return;
  pulse.travel = null;
  const share = source.r / (source.r + first.r);
  pulse.impact = { x: lerp(x0 + ux * entry, first.x, share), y: lerp(y0 + uy * entry, first.y, share), angle: pulse.angle };
  pulse.until = Math.max(pulse.until, G.time + 0.2);
  pushEnemy(first, SHOVE_STAGES[2].transfer, travel.dx, travel.dy);
  AUDIO.sfx('clank');
}

function targetInSlowField(e, field) {
  return G.time < field.until && d2(e.x, e.y, field.x, field.y) <= field.r * field.r && groundedCombatTarget(e);
}

function slowFieldAmount(e) {
  const field = G.slowField;
  const patch = G.stabilizerPatch;
  const normal = field && targetInSlowField(e, field) ? SLOW_FIELD_STRENGTH : 0;
  const braced = patch && targetInSlowField(e, patch) ? STABILIZER_PATCH.slow : 0;
  return Math.max(normal, braced) * (e.boss ? 0.5 : 1);
}

function slowFieldArmed(field) {
  return field && (field.rank === 5 || field.carry) && G.time >= field.start + SLOW_FIELD_STAGES[2].armTime && G.time < field.until;
}

function slowFieldCrit(e) {
  const field = G.slowField;
  const lingering = P.parts.back.variant === 'afterimage' && e.slowFieldMarkUntil > G.time;
  if (!lingering && !slowFieldArmed(field)) return 0;
  if (e.boss || e.lt || e.elite || !groundedCombatTarget(e)) return 0;
  return lingering || targetInSlowField(e, field) ? SLOW_FIELD_STAGES[2].crit : 0;
}

function ordinaryGroundEnemy(e) {
  return groundedCombatTarget(e) && !bossy(e) && !e.lt && !e.elite;
}

function showTechnique(id, e) {
  if (G.techniquesSeen.has(id)) return;
  G.techniquesSeen.add(id);
  const { name, color } = TECHNIQUE_LINKS[id];
  FX.text(e.x, e.y - e.r - 16, name, color, 12, { life: 0.9 });
}

function grenadeInterruptDamage(e) {
  if (!ordinaryGroundEnemy(e) || !(e.interruptExposureUntil > G.time)) return 1;
  showTechnique('grenadeInterrupt', e);
  return 1 + TECHNIQUE_LINKS.grenadeInterrupt.bonus;
}

function triangleReturnDamage(e) {
  return G.slowField && ordinaryGroundEnemy(e) && targetInSlowField(e, G.slowField)
    ? 1 + TECHNIQUE_LINKS.returnCut.bonus : 1;
}

function updateSlowField() {
  if (!hasBranch('back', 'G') || P.look.parts.back.branch !== 'G') { G.slowField = null; return; }
  const field = G.slowField;
  if (field && G.time < field.until) {
    if (field.carry && slowFieldArmed(field)) {
      eachEnemyIn(field.x, field.y, field.r, e => {
        if (!e.boss && !e.lt && !e.elite && targetInSlowField(e, field)) e.slowFieldMarkUntil = G.time + field.carry;
      });
    }
    return;
  }
  G.slowField = null;
  if (G.time < (P.slowFieldReadyAt || 0) || P.split) return;
  const rank = P.parts.back.rank, stage = SLOW_FIELD_STAGES[rank - 3];
  const mode = P.parts.back.variant, { x, y } = P;
  const r = stage.radius * (mode === 'wide-rim' ? 1.2 : 1);
  const life = stage.life * (mode === 'delay-line' ? 1.35 : mode === 'wide-rim' ? 0.85 : 1);
  let found = false;
  eachEnemyIn(x, y, r, e => {
    if (d2(x, y, e.x, e.y) <= r * r && groundedCombatTarget(e)) { found = true; return true; }
  });
  if (!found) return;
  G.slowField = { x, y, r, rank, start: G.time, until: G.time + life, carry: mode === 'afterimage' ? 0.8 : 0 };
  P.slowFieldReadyAt = G.time + stage.cooldown + (mode === 'afterimage' ? 0.9 : mode === 'delay-line' ? 0.7 : 0);
  P.look.slowFieldFiredAt = G.time;
  invalidateRobotGeometry(P);
  const port = playerPoints().an.slowFieldEmitter;
  if (port) FX.beam(x + port.x, y + upY(port.y), x, y, 1.7, 0.19, SLOW_FIELD_COLOR);
  AUDIO.sfx('beam');
}

function decoyCandidate(e) {
  if (!groundedCombatTarget(e) || e.boss || e.elite || e.lt || e.mag) return false;
  return e.T.ai !== 'charger' || (e.ai.s !== 'wind' && e.ai.s !== 'dash');
}

function decoyCandidates(x, y, radius) {
  const targets = [];
  eachEnemyIn(x, y, radius, e => {
    if (!decoyCandidate(e)) return;
    const distance = d2(x, y, e.x, e.y);
    if (distance <= radius * radius) targets.push({ e, distance });
  });
  return targets;
}

function assignDecoyTargets(decoy, stage) {
  const nearby = decoyCandidates(decoy.x, decoy.y, decoy.radius);
  nearby.sort((a, b) => a.distance - b.distance || a.e.id - b.e.id);
  decoy.targets = new Set(nearby.slice(0, stage.count).map(item => item.e));
}

function warnDecoy(decoy, stage) {
  if (decoy.blastAt !== null) return;
  decoy.blastAt = Math.min(decoy.until, G.time + DECOY_WARNING_TIME);
  decoy.until = decoy.blastAt;
  if (decoy.rank === 5) assignDecoyTargets(decoy, stage);
  AUDIO.sfx('charge');
}

function decoyTarget(e) {
  const decoy = G.decoy;
  return decoy?.targets?.has(e) && decoyCandidate(e) ? decoy : null;
}

function approachBait(e, bait, radius) {
  const reach = radius + e.r + 2;
  if (d2(e.x, e.y, bait.x, bait.y) > reach * reach) {
    steer(e, bait.x, bait.y, 1);
    return false;
  }
  e.vx = e.vy = 0;
  return true;
}

function approachDecoy(e, decoy) {
  if (!approachBait(e, decoy, decoy.body)) return;
  if (decoy.blastAt !== null || G.time < (e.decoyHitReadyAt || 0)) return;
  e.decoyHitReadyAt = G.time + 0.55;
  decoy.hp = Math.max(0, decoy.hp - e.dmg);
  decoy.hitAt = G.time;
  if (decoy.hp <= 0) warnDecoy(decoy, DECOY_STAGES[decoy.rank - 3]);
}

function updateDecoy() {
  if (!hasBranch('back', 'H') || P.look.parts.back.branch !== 'H') { G.decoy = null; return; }
  const decoy = G.decoy;
  if (decoy) {
    const stage = DECOY_STAGES[decoy.rank - 3];
    if (G.time < decoy.activeAt) return;
    if (!decoy.targets) {
      assignDecoyTargets(decoy, stage);
      AUDIO.sfx('clank');
    }
    if (G.time >= decoy.until - DECOY_WARNING_TIME) warnDecoy(decoy, stage);
    if (decoy.blastAt === null || G.time < decoy.blastAt) return;
    G.decoy = null;
    FX.explosion(decoy.x, decoy.y, decoy.blast * 0.75, DECOY_COLOR);
    FX.ring(decoy.x, decoy.y, 5, decoy.blast, 0.32, DECOY_COLOR, 2);
    AUDIO.sfx('boom');
    eachEnemyIn(decoy.x, decoy.y, decoy.blast, e => {
      if (groundedCombatTarget(e) && !e.boss && !e.lt && d2(e.x, e.y, decoy.x, decoy.y) <= decoy.blast ** 2)
        hitEnemy(e, stage.damage * P.stats.might, { src: 'decoy', nocrit: true });
    });
    return;
  }
  if (G.time < (P.decoyReadyAt || 0) || P.split || P.dash.t > 0) return;
  const rank = P.parts.back.rank, stage = DECOY_STAGES[rank - 3];
  const angle = Math.hypot(P.vx, P.vy) > 0.15 * P.stats.speed ? Math.atan2(P.vy, P.vx) : P.aim;
  const spot = { x: P.x - Math.cos(angle) * 18, y: P.y - Math.sin(angle) * 18 };
  if (BLD_LIST.length) collideStructures(spot, stage.body);
  if (decoyCandidates(spot.x, spot.y, stage.radius).length < 2) return;
  const activeAt = G.time + DECOY_LAND_TIME;
  G.decoy = { ...spot, rank, start: G.time, activeAt, until: activeAt + stage.life, blastAt: null,
    hp: stage.hp, maxHp: stage.hp, body: stage.body, radius: stage.radius, blast: stage.blast, targets: null };
  P.decoyReadyAt = G.time + DECOY_COOLDOWN;
  P.look.decoyFiredAt = G.time;
  invalidateRobotGeometry(P);
  const outlet = playerPoints().an.decoyOutlet;
  if (outlet && !reduceGameMotion()) FX.sparks(P.x + outlet.x, P.y + upY(outlet.y), 5, DECOY_COLOR, 55, angle + Math.PI, 0.45, 0.22);
  AUDIO.sfx('mine');
}

function cascadeNearby(x, y, radius, seen) {
  const targets = [];
  eachEnemyIn(x, y, radius, e => {
    if (seen?.has(e) || !groundedCombatTarget(e) || e.boss || e.elite || e.lt || e.mag) return;
    const distance = d2(x, y, e.x, e.y);
    if (distance <= radius * radius) targets.push({ e, distance });
  });
  targets.sort((a, b) => a.distance - b.distance || a.e.id - b.e.id);
  return targets;
}

function cascadeDeath(enemy) {
  const chain = G.cascade;
  if (!chain || G.time >= chain.until || !chain.marks.has(enemy)) return;
  const depth = chain.marks.get(enemy), stage = CASCADE_STAGES[chain.rank - 3];
  chain.marks.delete(enemy);
  if (depth < stage.depth || stage.blast)
    chain.pending.push({ x: enemy.x, y: enemy.y, r: enemy.r, depth, due: G.time + CASCADE_JUMP_DELAY });
}

function advanceCascade(chain, stage, origin) {
  const remaining = stage.maxTargets - chain.seen.size;
  if (origin.depth === stage.depth) {
    G.cascadeEcho.push({ kind: 'burst', x: origin.x, y: origin.y, r: stage.blast, start: G.time, until: G.time + 0.32 });
    AUDIO.sfx('thump');
    if (remaining <= 0) return;
    for (const { e } of cascadeNearby(origin.x, origin.y, stage.blast, chain.seen).slice(0, remaining)) {
      chain.seen.add(e);
      hitEnemy(e, stage.blastDamage * chain.might, { src: 'cascade', nocrit: true, combo: true });
    }
    return;
  }
  if (remaining <= 0) return;
  const next = cascadeNearby(origin.x, origin.y, stage.jump, chain.seen)[0]?.e;
  if (!next) return;
  const depth = origin.depth + 1;
  chain.seen.add(next);
  chain.marks.set(next, depth);
  G.cascadeEcho.push({ kind: 'link', x: origin.x, y: bodyY(origin), tx: next.x, ty: bodyY(next), start: G.time, until: G.time + 0.24 });
  AUDIO.sfx('zap');
  hitEnemy(next, stage.damage * chain.might * CASCADE_FALLOFF ** depth, { src: 'cascade', nocrit: true, combo: true });
}

function updateCascade() {
  for (let i = G.cascadeEcho.length - 1; i >= 0; i--) if (G.time >= G.cascadeEcho[i].until) removeAt(G.cascadeEcho, i);
  if (!hasBranch('head', 'F') || P.look.parts.head.branch !== 'F') { G.cascade = null; return; }
  const chain = G.cascade;
  if (chain && G.time < chain.until) {
    const stage = CASCADE_STAGES[chain.rank - 3];
    while (chain.pending.length && G.time >= chain.pending[0].due) advanceCascade(chain, stage, chain.pending.shift());
    if (chain.marks.size || chain.pending.length) return;
  }
  G.cascade = null;
  if (G.time < (P.cascadeReadyAt || 0)) return;
  const rank = P.parts.head.rank, stage = CASCADE_STAGES[rank - 3];
  const targets = cascadeNearby(P.x, P.y, stage.range).slice(0, stage.marks);
  if (!targets.length) return;
  G.cascade = { rank, until: G.time + stage.life, might: P.stats.might,
    seen: new Set(targets.map(item => item.e)), marks: new Map(targets.map(item => [item.e, 0])), pending: [] };
  P.cascadeReadyAt = G.time + stage.cooldown;
  P.look.cascadeFiredAt = G.time;
  invalidateRobotGeometry(P);
  const emitter = playerPoints().an.cascadeEmitter;
  if (emitter && !reduceGameMotion()) FX.hexRing(P.x + emitter.x, P.y + upY(emitter.y), 2, 10, 0.20, CASCADE_COLOR, 1.2);
  AUDIO.sfx('charge');
}

const HACKABLE_ENEMIES = new Set(['bug', 'tank', 'gunner', 'charger', 'splitter', 'mini', 'shielder', 'eater', 'spitter']);
const HACKER_FORMATION = [0, -0.95, 0.95];

function hackerCandidate(stage, range = stage.range) {
  let nearest = null, distance = range ** 2;
  eachEnemyIn(P.x, P.y, range, e => {
    if (!HACKABLE_ENEMIES.has(e.tid) || !groundedCombatTarget(e) || e.elite || e.lt || bossy(e) || e.mag || e.shp > 0 || e.ate) return;
    // Let late damaged targets remain eligible without capturing whole high-HP enemies.
    const hpLimit = clamp(e.maxHp * stage.captureShare, stage.captureHp, stage.captureHp * HACKER_CAPTURE_MAX_SCALE);
    const threshold = hpLimit * (e.st.freezeT > 0 ? HACKER_FROZEN_CAPTURE_SCALE : 1);
    if (e.hp > threshold) return;
    const squared = d2(P.x, P.y, e.x, e.y);
    if (squared < distance || (squared === distance && (!nearest || e.id < nearest.id))) { nearest = e; distance = squared; }
  });
  return nearest;
}

function hackerBait(e) {
  const ally = e.hackBait;
  return ally?.alive && ally.hp > 0 && G.time < ally.hackCommandUntil && decoyCandidate(e) ? ally : null;
}

function issueHackerCommand(ally) {
  const { radius, duration, maxTargets } = HACKER_COMMAND;
  const nearby = decoyCandidates(ally.x, ally.y, radius).filter(({ e }) => !decoyTarget(e) && !hackerBait(e));
  nearby.sort((a, b) => a.distance - b.distance || a.e.id - b.e.id);
  if (!nearby.length) return;
  ally.hackCommandUntil = G.time + duration;
  ally.hackCommandTargets = nearby.slice(0, maxTargets).map(item => item.e);
  for (const enemy of ally.hackCommandTargets) enemy.hackBait = ally;
  FX.hexRing(ally.x, ally.y, ally.r + 5, ally.r + 23, 0.34, ally.hackColor, 1.8);
}

function clearHackerCommand(ally) {
  if (!ally.hackCommandTargets) return;
  for (const enemy of ally.hackCommandTargets) if (enemy.hackBait === ally) delete enemy.hackBait;
  ally.hackCommandTargets = null;
  ally.hackCommandUntil = undefined;
}

function hackerCapture(e, rank, stage, variant) {
  let slot = 0;
  while (G.hacked.some(ally => ally.hackSlot === slot)) slot++;
  const hackColor = P.look.pal.a;
  const hp = stage.hp * (variant === 'armored' ? 1.35 : 1);
  const life = stage.life * (variant === 'reach' ? 0.8 : 1);
  const ally = {
    id: e.id, tid: e.tid, T: e.T, x: e.x, y: e.y, vx: 0, vy: 0, kbx: 0, kby: 0, ang: e.ang ?? P.aim,
    t: Math.max(e.t, 0.4), anim: e.anim, ai: {}, st: newStatus(), alive: true, flash: 0,
    scale: stage.scale, r: e.T.r * stage.scale, hp, maxHp: hp,
    hackRank: rank, hackSlot: slot, hackColor, hackUntil: G.time + life, hackLife: life, hackStrikeAt: G.time + 0.36,
    hackDamageScale: variant === 'armored' ? 0.8 : 1,
  };
  G.hacked.push(ally);
  if (e.st.freezeT > 0) showTechnique('frozenCapture', e);
  // Retire the original from all hostile queries without running its death rewards or AI.
  e.alive = false;
  P.hackReadyAt = G.time + stage.cooldown + (variant === 'false-command' ? HACKER_COMMAND.delay : 0);
  if (variant === 'false-command') issueHackerCommand(ally);
  P.look.hackFiredAt = G.time;
  invalidateRobotGeometry(P);
  const emitter = playerPoints().an.hackEmitter;
  if (emitter) FX.beam(P.x + emitter.x, P.y + upY(emitter.y), e.x, bodyY(e), 2.0, 0.23, hackColor);
  FX.hexRing(e.x, e.y, e.r, e.r + 16, 0.34, hackColor, 1.5);
  if (!reduceGameMotion()) FX.star(e.x, bodyY(e), 4.3, mixHex(hackColor, '#ffffff', 0.55), 0.16);
  AUDIO.sfx('zap');
}

function hackerTarget(ally) {
  let target = null, nearest = 150 ** 2;
  eachEnemyIn(ally.x, ally.y, 150, e => {
    if (!targetable(e) || e.inv || e.T.airborne || e.parent || e.ai?.node || d2(P.x, P.y, e.x, e.y) > 230 ** 2) return;
    const distance = d2(ally.x, ally.y, e.x, e.y) + (bossy(e) ? 120 ** 2 : 0);
    if (distance < nearest) { target = e; nearest = distance; }
  });
  return target;
}

function updateHackerAlly(ally, dt) {
  ally.t += dt;
  ally.flash = Math.max(0, ally.flash - dt);
  const offset = HACKER_FORMATION[ally.hackSlot];
  const target = hackerTarget(ally);
  const angle = (target ? Math.atan2(P.y - target.y, P.x - target.x) : P.aim + Math.PI) + offset;
  const stand = target ? ally.r + target.r + 3 : 32 + ally.r;
  const x = ally.x, y = ally.y;
  const dx = (target?.x ?? P.x) + Math.cos(angle) * stand - x;
  const dy = (target?.y ?? P.y) + Math.sin(angle) * stand - y;
  const distance = Math.hypot(dx, dy);
  const speed = d2(x, y, P.x, P.y) > 104 ** 2 ? Math.max(168, P.stats.speed * 1.12) : 124;
  const step = Math.min(distance, speed * dt);
  const movement = distance > 0.1 ? step / distance : 0;
  ally.spd = speed;
  ally.x += dx * movement; ally.y += dy * movement;
  enemyVsStructures(ally, dt, target || P);
  ally.vx = (ally.x - x) / dt; ally.vy = (ally.y - y) / dt;
  if (target) ally.ang = Math.atan2(target.y - ally.y, target.x - ally.x);
  else if (d2(x, y, ally.x, ally.y) > 0.04) ally.ang = Math.atan2(ally.vy, ally.vx);
  if (!target || G.time < ally.hackStrikeAt || d2(ally.x, ally.y, target.x, target.y) > (ally.r + target.r + 9) ** 2) return;
  const boss = bossy(target);
  const stage = HACKER_STAGES[ally.hackRank - 3];
  ally.hackStrikeAt = G.time + 1.1;
  FX.beam(ally.x, bodyY(ally), target.x, bodyY(target), 1.15, 0.12, ally.hackColor);
  hitEnemy(target, stage.strike * (ally.hackDamageScale ?? 1) * P.stats.might * (boss ? 0.35 : 1), { src: 'hack', nocrit: true });
  if (target.alive && G.freezeT <= 0 && target.st.stunT <= 0 && target.st.freezeT <= 0) {
    ally.hp = Math.max(0, ally.hp - Math.max(2, target.dmg));
    ally.flash = 0.16;
  }
}

function finishHackerAlly(ally) {
  const stage = HACKER_STAGES[ally.hackRank - 3], color = ally.hackColor;
  if (!stage.blastRadius) { FX.hexRing(ally.x, ally.y, ally.r, ally.r * 1.45, 0.28, color, 1.2); return; }
  const radius = stage.blastRadius, targets = [];
  FX.ring(ally.x, ally.y, 4, radius, 0.33, color, 2.3);
  FX.sparks(ally.x, bodyY(ally), 10, color, 100, undefined, 0, 0.3);
  FX.light(ally.x, ally.y, radius, color, 0.55);
  AUDIO.sfx('thump');
  eachEnemyIn(ally.x, ally.y, radius, e => {
    if (!targetable(e) || e.inv || bossy(e) || e.lt || e.elite || e.T.airborne) return;
    const distance = d2(ally.x, ally.y, e.x, e.y);
    if (distance <= radius ** 2) targets.push({ e, distance });
  });
  targets.sort((a, b) => a.distance - b.distance);
  for (const { e } of targets.slice(0, 4)) hitEnemy(e, stage.blastDamage * (ally.hackDamageScale ?? 1) * P.stats.might, { src: 'hack', nocrit: true });
}

function updateHacker(dt) {
  if (!hasBranch('head', 'E') || P.look.parts.head.branch !== 'E') {
    for (const ally of G.hacked) clearHackerCommand(ally);
    G.hacked.length = 0;
    return;
  }
  for (let i = G.hacked.length - 1; i >= 0; i--) {
    const ally = G.hacked[i];
    if (ally.hp > 0 && G.time < ally.hackUntil) updateHackerAlly(ally, dt);
    if (ally.hackCommandTargets && (ally.hp <= 0 || G.time >= Math.min(ally.hackUntil, ally.hackCommandUntil))) clearHackerCommand(ally);
    if (ally.hp <= 0 && ally.hackRank === 5 && !ally.hackOffline) {
      ally.hackOffline = true;
      ally.vx = ally.vy = 0;
      ally.hackUntil = Math.min(ally.hackUntil, G.time + HACKER_STAGES[2].blastLead);
    }
    if (ally.hackOffline) ally.flash = Math.max(0, ally.flash - dt);
    if (G.time < ally.hackUntil && (ally.hp > 0 || ally.hackOffline)) continue;
    ally.alive = false;
    G.hacked.splice(i, 1);
    finishHackerAlly(ally);
  }
  const rank = P.parts.head.rank, stage = HACKER_STAGES[rank - 3];
  if (G.hacked.length >= stage.count || G.time < (P.hackReadyAt || 0)) return;
  const variant = P.parts.head.variant;
  const enemy = hackerCandidate(stage, stage.range * (variant === 'reach' ? 1.2 : 1));
  if (enemy) hackerCapture(enemy, rank, stage, variant);
}

function miniGuns(dt) {
  const S = P.stats, arms = P.parts.arms, r = arms.rank;
  const gun = moduleVariant('multiarms', arms.variant)?.gun;
  const n = r >= 5 ? 6 : r >= 4 ? 4 : 2, cd = (r >= 5 ? 0.42 : r >= 4 ? 0.52 : 0.6) * S.cdMul * (gun?.cd ?? 1);
  if (!P.mg) { P.mg = []; P.mgF = []; P.mgT = []; }
  const targets = nearestK(P.x, P.y, n, 380 * (gun?.range ?? 1));
  const elapsed = dt * (prototypeOverdriveActive() ? 2 : 1);
  const turn = Math.min(1, dt * 12);
  let firing;
  for (let i = 0; i < n; i++) {
    P.mgF[i] = Math.max(0, (P.mgF[i] || 0) - dt * 6);
    P.mgT[i] = (P.mgT[i] ?? i * cd / n) - elapsed;
    const target = targets.length ? targets[i % targets.length] : null;
    const rest = (i % 2 ? -1 : 1) * (0.6 + Math.floor(i / 2) * 0.35);
    const want = target ? angDiff(P.aim, Math.atan2(target.y - P.y, target.x - P.x)) : rest;
    P.mg[i] = P.mg[i] === undefined ? want : P.mg[i] + angDiff(P.mg[i], want) * turn;
    if (!target || P.mgT[i] > 0) continue;
    P.mgT[i] = cd;
    P.mgF[i] = 1;
    (firing ||= []).push(i);
  }
  if (!firing) return;
  // Sample the barrel tips after every arm has turned for this volley.
  invalidateRobotGeometry(P);
  const ports = playerPoints().an;
  const floorScale = floorK(), hop = P.hop || 0;
  const speed = 560 * (gun?.speed ?? 1);
  const damage = 5.5 * S.might * (r >= 5 ? 1.3 : 1) * (gun?.damage ?? 1);
  const pierce = (r >= 5 ? 2 : 1) + (gun?.pierce ?? 0);
  for (const i of firing) {
    const target = targets[i % targets.length], port = ports['mg' + i];
    const x = P.x + (port?.x ?? 0), y = P.y + ((port?.y ?? -20) - hop) / floorScale;
    const angle = Math.atan2(bodyY(target) - y, target.x - x);
    spawnProj('bolt', x, y, Math.cos(angle) * speed, Math.sin(angle) * speed, { dmg: damage, pierce, r: 2.4, life: 0.8, src: 'mg', col: '#9ff0ff', kb: 10 });
    FX.mflash(x, y, angle, 2.2, '#9ff0ff');
  }
}
/* ---------- Овердрайв класса: у каждого прототипа своя форма поверх общей ---------- */
const prototypeOverdriveActive = () => P?.od.active && P.od.mode !== CORE_SHIELD.id;
const odId = () => prototypeOverdriveActive() ? G.robot?.od?.id : null;
const overdriveCharge = () => P.od.mode === CORE_SHIELD.id ? CORE_SHIELD.charge : 100;
function odClassTick(dt) {
  const id = odId(), S = P.stats;
  if (!id) return;
  P.odT = (P.odT || 0) - dt;
  if (id === 'storm' && P.odT <= 0) {
    P.odT = 0.25;
    const t = randomOnScreen();
    if (t) chainZap(t.x + rand(-40, 40), t.y - 360, t, 2, 120, 26 * S.might, 'od', 0.3, '#e2d4ff', { w: 1.6, life: 0.2, jag: 22, fk: 2 });
  } else if (id === 'quake' && P.odT <= 0) {
    P.odT = 0.7;
    spawnArea('ring', P.x, P.y, { r: 0, maxR: 150 * S.area, life: 0.36, dmg: 30 * S.might, kb: 280, stun: 0.5, src: 'od', hits: new Set(), col: '#ffb43d', rot: rand(0, TAU) });
    P.squash = 1; FX.addShake(4); AUDIO.sfx('thump');
  } else if (id === 'firestorm' && P.odT <= 0) {
    P.odT = 0.11;
    const a = G.time * 4.2, R = 95 * S.area;
    for (let k = 0; k < 3; k++) spawnArea('fire', P.x + Math.cos(a + k * TAU / 3) * R, P.y + Math.sin(a + k * TAU / 3) * R, { r: 24, life: 1.3, dmg: 8 * S.might, tick: 0.25, burn: 5 * S.burn, src: 'od' });
  } else if (id === 'swarm') {
    P.odA = (P.odA || 0) + dt * 3.4;
    const R = 62 * S.area;
    for (let i = 0; i < 8; i++) {
      const a = P.odA + i * TAU / 8, x = P.x + Math.cos(a) * R, y = P.y + Math.sin(a) * R;
      eachEnemyIn(x, y, 12, e => { if (icdOk(e, 'osw', 0.3)) { hitEnemy(e, 16 * S.might, { src: 'od', kb: 120 }); FX.hexRing(e.x, bodyY(e), 2, 8, 0.15, '#ffef5c', 1.1); } });
    }
  }
}
// осиный рой: восемь дронов на орбите, задняя половина — за корпусом, передняя — перед ним;
// у Аватара — поле замедленного времени: пунктирный круг и бегущие по нему засечки-«стрелки»
function drawOdSwarm(c, front) {
  if (P.od.active && P.od.mode === CORE_SHIELD.id) {
    drawCoreShield(c, front, P.od.t, P.od.duration);
    return;
  }
  if (P.coreShieldPulseUntil > G.time) drawCoreShield(c, front, P.coreShieldPulseUntil - G.time, P.protocol.pulse);
  if (!front && odId() === 'avatar') {
    const R = 210, t = G.time;
    c.save(); c.globalCompositeOperation = 'lighter'; c.strokeStyle = rgba('#ff4f9a', 0.35); c.lineWidth = 1.2;
    c.setLineDash([10, 10]); c.lineDashOffset = -t * 20; c.beginPath(); c.arc(P.x, P.y, R, 0, TAU); c.stroke(); c.setLineDash([]);
    c.strokeStyle = rgba('#ffd6ea', 0.6); c.beginPath();
    for (let i = 0; i < 12; i++) { const a = i * TAU / 12 + t * 0.25; c.moveTo(P.x + Math.cos(a) * (R - 8), P.y + Math.sin(a) * (R - 8)); c.lineTo(P.x + Math.cos(a) * (R + 6), P.y + Math.sin(a) * (R + 6)); }
    c.stroke(); c.restore();
  }
  if (odId() !== 'swarm') return;
  const R = 62 * P.stats.area;
  for (let i = 0; i < 8; i++) { const a = (P.odA || 0) + i * TAU / 8; if ((Math.sin(a) > 0) === front) drawDroneOrbit(c, P.x, P.y, a, R, 1, '#ffef5c', 7, false, i * 1.3); }
}
function drawCoreShield(c, front, remaining, duration) {
  const opening = reduceGameMotion() ? 1 : clamp((duration - remaining) / 0.12, 0, 1);
  const opacity = clamp(remaining / 0.22, 0, 1);
  const radius = lerp(24, 35, opening);
  const lift = upY(P.hop || 0);
  const top = upY(27) + lift, bottom = upY(17) - lift;
  c.save(); c.translate(P.x, P.y); c.globalAlpha = opacity;
  c.lineJoin = 'round';
  c.lineWidth = front ? 1.4 : 1.1;
  c.strokeStyle = rgba(CORE_SHIELD.color, front ? 0.86 : 0.46);
  c.fillStyle = rgba(CORE_SHIELD.color, front ? 0.055 : 0.09);
  for (let i = 0; i < 6; i++) {
    const a = i * TAU / 6, b = (i + 1) * TAU / 6;
    const y1 = Math.sin(a) * radius, y2 = Math.sin(b) * radius;
    if ((y1 + y2 > 0) !== front) continue;
    const x1 = Math.cos(a) * radius, x2 = Math.cos(b) * radius;
    c.beginPath();
    c.moveTo(x1, y1 + bottom); c.lineTo(x2, y2 + bottom);
    c.lineTo(x2 * 0.83, y2 * 0.83 - top); c.lineTo(x1 * 0.83, y1 * 0.83 - top);
    c.closePath(); c.fill(); c.stroke();
  }
  c.restore();
}
function blinkBoom(x, y) {
  const S = P.stats;
  FX.explosion(x, y, 50, '#b38bff');
  eachEnemyIn(x, y, 65 * S.area, e => { hitEnemy(e, 55 * S.might, { src: 'legs', kb: 200, nocrit: true }); });
}
function tryOverdrive() {
  if (P.od.active || P.od.meter < overdriveCharge() || G.tf.busy) return;
  P.od.count++;
  if (P.od.count >= 10) achieve('od10');
  if (P.od.mode === CORE_SHIELD.id) {
    activateCoreShield();
    return;
  }
  G.tf.push(seqOverdrive(P, {
    onCommit() {
      P.od.active = true;
      P.od.t = P.od.duration = P.stats.odDur + (G.robot.od && G.robot.od.id === 'boost' ? 2 : 0);
      P.odT = 0; P.odA = 0;
      if (G.campaign && P.protocol?.id === CORE_SHIELD.id) {
        P.coreShieldPulseUntil = G.time + P.protocol.pulse;
        emitCoreShieldPulse();
      }
      eachEnemyIn(P.x, P.y, 170, e => { hitEnemy(e, 30 * P.stats.might, { src: 'od', kb: 300, nocrit: true }); });
      if (hasBranch('back', 'B', 5)) {
        spawnArea('well', P.x, P.y, { r: 200 * P.stats.area, life: 1.6, dmg: 20 * P.stats.might, tick: 0.2, pull: 260, src: 'back', collapse: 200 * P.stats.might });
      }
      const od = G.robot.od;
      UI.banner('ОВЕРДРАЙВ' + (od ? ' · ' + od.name.toUpperCase() : ''), 'Урон ×1,5 · перезарядка ×2 · неуязвимость' + (od && od.id !== 'boost' ? ' · ' + od.d : ''), 'magenta');
    },
  }));
}
function activateCoreShield() {
  P.od.active = true;
  P.od.t = P.od.duration = CORE_SHIELD.duration;
  P.od.meter = 100;
  emitCoreShieldPulse();
  UI.banner(CORE_SHIELD.name.toUpperCase(), 'Корпус защищён · 3,2 с', 'cyan');
}
function emitCoreShieldPulse() {
  let sparks = 0;
  for (let i = G.ebullets.length - 1; i >= 0; i--) {
    const b = G.ebullets[i];
    if (b.kind === 'fire' || d2(P.x, P.y, b.x, b.y) > CORE_SHIELD.radius ** 2) continue;
    if (sparks++ < 8 && !reduceGameMotion()) FX.sparks(b.x, b.y, 3, CORE_SHIELD.color, 140, undefined, 0.16);
    removeAt(G.ebullets, i);
  }
  eachEnemyIn(P.x, P.y, CORE_SHIELD.radius, e => {
    if (targetable(e) && !e.inv && !bossy(e) && e.T.ai !== 'nest' &&
        d2(P.x, P.y, e.x, e.y) <= CORE_SHIELD.radius ** 2) pushEnemy(e, CORE_SHIELD.push);
  });
  if (!reduceGameMotion()) FX.hexRing(P.x, P.y, 32, CORE_SHIELD.radius, 0.35, CORE_SHIELD.color, 2);
  AUDIO.sfx('shield');
}
function endOverdrive() {
  P.od.active = false; P.od.t = 0; P.od.meter = 0;
  AUDIO.sfx('odEnd');
  if (P.od.mode === CORE_SHIELD.id) return;
  P.look.od = 0; refreshSubjectLook(P);
  FX.smoke(P.x, P.y - 10, 14, '#c8ccd6', 10);
  FX.ring(P.x, P.y, 10, 90, 0.4, OD_COLOR, 3);
  P.iframes = Math.max(P.iframes, 0.8);
}

/* ---------- Повышение уровня ---------- */
function unlockedWeapons() {
  return G.operation ? WEAPON_ORDER.filter(id => !WEAPONS[id].campaignOnly) : WEAPON_ORDER;
}
function ownedBase(id) { return P.weapons.find(w => (w.evo ? EVOS[w.id].from : w.id) === id); }

const BUILD_GOAL_MISS_LIMIT = 3;
const BUILD_GOAL_CATALYST_LEVEL = 7;

function buildGoalSpec(key, campaign = Boolean(G.campaign)) {
  if (typeof key !== 'string') return null;
  const [kind, id, branch, ...extra] = key.split(':');
  if (extra.length) return null;
  if (kind === 'part' && PART_ORDER.includes(id) && Object.hasOwn(PARTS[id].branches, branch)) {
    const part = PARTS[id], target = part.branches[branch];
    if (!isActivePartBranch(id, branch)) return null;
    const available = partBranchUnlocked(id, branch);
    return { key, kind, id, branch, group: part.name, name: target.name, available, targetRank: 3,
      detail: available ? 'До МК-III' : target.unlock.text };
  }
  if (kind === 'weapon' && branch === undefined && WEAPON_ORDER.includes(id)) {
    const available = unlockedWeapons().includes(id);
    const targetRank = campaign ? WEAPON_MAX_LEVEL : 4;
    return { key, kind, id, group: 'Орудия', name: WEAPONS[id].name, available, targetRank,
      detail: available ? `До уровня ${targetRank}` : 'Орудие ещё закрыто' };
  }
  return null;
}

function buildGoalCatalog(campaign = G.state === 'menu' || Boolean(G.campaign)) {
  return [
    ...PART_ORDER.flatMap(id => Object.keys(activePartBranches(id)).map(branch => `part:${id}:${branch}`)),
    ...WEAPON_ORDER.map(id => `weapon:${id}`),
  ].map(key => buildGoalSpec(key, campaign));
}

function normalizeBuildGoal(key, campaign = Boolean(G.campaign)) {
  const target = key === 'part:arms:F' ? 'weapon:grenadeLauncher'
    : typeof key === 'string' && key.startsWith('weapon:') ? 'weapon:' + legacyWeaponBase(key.slice(7)) : key;
  const spec = buildGoalSpec(target, campaign);
  return spec?.available ? spec.key : '';
}

function setBuildGoal(key) {
  const goal = workshopTrialContext() ? '' : normalizeBuildGoal(key);
  if (G.buildGoal !== goal) {
    G.buildGoal = goal;
    G.buildGoalMisses = 0;
    G.buildGoalForced = false;
  }
  return goal;
}

function buildGoalInfo(key = G.buildGoal) {
  if (workshopTrialContext()) return null;
  const spec = buildGoalSpec(key);
  if (!spec) return null;
  const currentGoal = key === G.buildGoal;
  const info = { ...spec, rank: 0, status: 'active', reason: '',
    misses: currentGoal ? G.buildGoalMisses : 0, guaranteed: false };
  if (!spec.available) return { ...info, status: 'locked', reason: spec.detail };
  if (!P || G.state === 'menu' || G.state === 'boot') return info;
  const part = spec.kind === 'part';
  const item = part ? P.parts[spec.id] : ownedBase(spec.id);
  info.rank = (part ? item?.rank : item?.lvl) ?? 0;
  if (info.rank < spec.targetRank && G.banished.has(part ? 'part_' + spec.id : spec.id)) {
    return { ...info, status: 'unavailable', reason: 'Блокировка в этой вылазке' };
  }
  if (!part && G.campaign && item && !item.evo && item.lvl >= BUILD_GOAL_CATALYST_LEVEL) {
    const catalysts = weaponEvolutionParts(spec.id, true);
    if (!catalysts.some(id => P.parts[id].rank >= EVO_RANK)) {
      const viable = catalysts.filter(id => !G.banished.has('part_' + id));
      const catalyst = viable.sort((a, b) => P.parts[b].rank - P.parts[a].rank)[0];
      if (!catalyst && info.rank >= info.targetRank) {
        return { ...info, status: 'unavailable', reason: 'Карточки всех катализаторов заблокированы' };
      }
      if (catalyst) {
        return { ...info, catalyst, catalystRank: P.parts[catalyst].rank,
          guaranteed: currentGoal && G.state === 'levelup' && G.buildGoalForced };
      }
    }
  }
  if (info.rank >= spec.targetRank) {
    if (!part || item.branch === spec.branch) return { ...info, status: 'complete', trophyReady: Boolean(G.campaign && !part && !item.evo) };
    return { ...info, status: 'unavailable', reason: `Установлена ветка «${PARTS[spec.id].branches[item.branch].name}»` };
  }
  if (!part && !item && P.weapons.length >= MAX_WEAPONS) {
    return { ...info, status: 'unavailable', reason: 'Все крепления орудий заняты' };
  }
  if (!part && !item && G.campaign && !assignSlot(spec.id, P.weapons)) {
    const slots = SLOT_PREF[spec.id].map(slot => SLOT_NAME[slot]).join(', ');
    return { ...info, status: 'unavailable', reason: 'Совместимые крепления заняты · ' + slots };
  }
  info.guaranteed = currentGoal && G.state === 'levelup' && G.buildGoalForced;
  return info;
}

function matchesBuildGoal(choice, goal) {
  if (!choice || goal?.status !== 'active') return false;
  if (goal.catalyst) return choice.kind === 'part' && choice.id === goal.catalyst;
  if (choice.id !== goal.id) return false;
  return goal.kind === 'part' ? choice.kind === 'part' : choice.kind === 'wnew' || choice.kind === 'wup';
}

function buildGoalMatchesChoice(choice) { return matchesBuildGoal(choice, buildGoalInfo()); }

function weaponLevelLimit() { return G.campaign ? WEAPON_MAX_LEVEL : OPERATIONS_WEAPON_MAX_LEVEL; }

function buildPool() {
  const pool = [];
  // орудие, которое достроит связку с уже стоящим, предлагается чаще
  for (const w of P.weapons) if (!w.evo && w.lvl < weaponLevelLimit() && !G.banished.has(w.id)) pool.push({ kind: 'wup', id: w.id, w: linksFor(w.id).some(l => l.have) ? 11 : 10 });
  if (P.weapons.length < MAX_WEAPONS) for (const id of unlockedWeapons()) {
    if (!ownedBase(id) && !G.banished.has(id) && assignSlot(id, P.weapons, !G.campaign)) {
      pool.push({ kind: 'wnew', id, w: linksFor(id).some(l => l.have) ? 9 : 6 });
    }
  }
  for (const id of PART_ORDER) if (P.parts[id].rank < 5 && !G.banished.has('part_' + id)) pool.push({ kind: 'part', id, w: 9 });
  return pool;
}
function rollChoices(newLevel = false) {
  const pool = buildPool();
  const goal = buildGoalInfo();
  const target = pool.find(choice => matchesBuildGoal(choice, goal));
  const weight = choice => choice.w * (G.campaign && choice === target && goal.kind === 'weapon' && goal.rank ? 2 : 1);
  if (!target || newLevel) G.buildGoalForced = Boolean(target && G.buildGoalMisses >= BUILD_GOAL_MISS_LIMIT);
  const n = gameRandom() < clamp(0.08 + (P.stats.luck - 1) * 0.6, 0, 0.7) ? 4 : 3;
  const out = [];
  const tmp = pool.slice();
  if (G.campaign) {
    // Keep an installed weapon and a chassis progression route in view even with many free sockets.
    const kinds = P.weapons.length < 3 ? ['wup', 'part', 'wnew'] : ['wup', 'part'];
    for (const kind of kinds) {
      const options = tmp.filter(choice => choice.kind === kind);
      if (!options.length) continue;
      const choice = weighted(options, weight, gameRandom);
      out.push(choice);
      tmp.splice(tmp.indexOf(choice), 1);
    }
  }
  while (out.length < n && tmp.length) {
    const c = weighted(tmp, weight, gameRandom);
    out.push(c); tmp.splice(tmp.indexOf(c), 1);
  }
  // гарантируем и орудие, и модуль, если возможно
  const hasW = out.some(c => c.kind !== 'part'), hasP = out.some(c => c.kind === 'part');
  if (!hasP) { const alt = tmp.find(c => c.kind === 'part'); if (alt) out[out.length - 1] = alt; }
  else if (!hasW) { const alt = tmp.find(c => c.kind !== 'part'); if (alt) out[out.length - 1] = alt; }
  if (target) {
    if (G.buildGoalForced && !out.includes(target)) {
      // Keep at least one choice from each category while reserving the goal.
      const matchingKind = out.findIndex(choice => choice.kind === target.kind);
      const index = matchingKind >= 0 ? matchingKind : out.findIndex(choice => (choice.kind === 'part') === (target.kind === 'part'));
      if (index >= 0) out[index] = target;
    }
    if (out.includes(target)) G.buildGoalMisses = 0;
    else if (newLevel) G.buildGoalMisses++;
  }
  const fill = shuffle(FILLERS.slice(), gameRandom);
  while (out.length < 3) out.push({ kind: 'filler', id: fill.pop().id });
  return G.campaign ? shuffle(out, gameRandom) : out;
}
function openLevelUp() {
  G.state = 'levelup';
  AUDIO.sfx('levelup'); AUDIO.muffle(true);
  UI.showLevelUp(rollChoices(true));
}
function legendaryVariantUnlocked(variant) {
  return Boolean(variant?.unlock && (workshopTrialContext() || SAVE?.ach[variant.unlock.ach]));
}
function installedVariantItem(group) {
  const spec = MODULE_VARIANTS[group];
  if (!P || !spec?.variants) return null;
  if (spec.kind === 'weapon') {
    const weapon = ownedBase(spec.weapon);
    return weapon && weapon.lvl >= spec.minRank ? weapon : null;
  }
  const part = P.parts[spec.part];
  return part.branch === spec.branch && part.rank >= spec.minRank ? part : null;
}
function discoverModuleVariant(group, id) {
  if (!id || G.operation || workshopTrialContext()) return;
  const key = group + '/' + id;
  if (SAVE.discovered.moduleVariants?.[key]) return;
  discover('moduleVariants', key);
  G.newModuleVariants.push({ group, id });
  persist();
}
function queueAssembly(stage, label, create) {
  const canRecord = !G.operation && !workshopTrialContext();
  const compact = !workshopTrialContext() && SAVE.discovered.transformations?.[stage] === true;
  const sequence = create(compact);
  sequence.label = label;
  sequence.acceptedInstall = true;
  if (canRecord && !compact) sequence.onPlayed = () => {
    discover('transformations', stage);
    persist();
  };
  G.tf.push(sequence);
}
function upgradeWeaponLevel(id) {
  const w=P.weapons.find(item=>item.id===id);
  if (!w || w.evo || w.lvl >= weaponLevelLimit()) return;
  const oldLevel=w.lvl, previous=workshopWeaponLevelStage(oldLevel);
  w.lvl++;
  computeWeapon(w);
  const stage = workshopWeaponLevelStage(w.lvl);
  if (previous!==stage) {
    // Several rewards can be applied together. Stats advance immediately while
    // other queued transformations continue to see the last displayed stage.
    w.workshopStage??=previous;
    queueAssembly(`weapon/${id}/${stage}`, `${WEAPONS[id].name} · ${ROMAN[stage]}`,
      compact => seqWeaponTier(P,w,oldLevel,w.lvl,compact));
  }
}
function applyChoice(ch, branch) {
  if (ch.kind === 'wnew') { addWeapon(ch.id); }
  else if (ch.kind === 'wup') upgradeWeaponLevel(ch.id);
  else if (ch.kind === 'part') upgradePart(ch.id, branch);
  else if (ch.kind === 'filler') {
    const f = FILLERS.find(x => x.id === ch.id);
    if (f.id === 'f_heal') heal(P.stats.maxHp * 0.35);
    else if (f.id === 'f_scrap') { G.scrapRun += Math.round(30 * P.stats.greed); }
    else if (f.st) { for (const k in f.st) P.fillerSt[k] = (P.fillerSt[k] || 0) + f.st[k]; recompute(); }
  }
}
function upgradePart(id, branch) {
  const pr = P.parts[id];
  if (pr.rank >= 5) return;
  const nr = pr.rank + 1;
  const br = currentPartBranch(id, nr === 3 ? (branch || pr.branch || 'A') : pr.branch);
  if (nr === 3 && !partBranchUnlocked(id, br)) return;
  P.parts[id] = partVariantRecord(id, nr, br, br === pr.branch ? pr.variant : undefined, pr.finish);
  if (nr === 3 && !G.operation) {
    SAVE.branches[id + br] = true;
    if (Object.keys(SAVE.branches).length >= 10) achieve('branches');
  }
  const prevForm = P.form;
  const nf = formFor(totalRanks());
  recompute();
  const def = partRankDef(id, nr, br);
  const subj = P;
  queueAssembly(`part/${id}/${nr >= 3 ? br : '-'}/${nr}`, `${PARTS[id].name} МК-${ROMAN[nr]}`, compact => seqPart(subj, id, nr, br, {
    compact,
    onCommit(sequence, settled) {
      shockwave(P.x, P.y, 150, 25);
      if (!settled && !sequence.montage && !compact) UI.tfBanner(id, nr, br, def);
    },
  }));
  if (nf > prevForm) {
    P.form = nf;
    const look = ROBOT_RIG.resolveLook({ ...subj.look, parts: subj.parts, form: nf });
    const key = `form/${G.robot.id}/${look.workshopFamily || '-'}/${look.workshopPath || 'A'}/${nf}`;
    queueAssembly(key, FORMS[nf].name, compact => seqForm(subj, nf, {
      compact, onStart(sequence) { if (!sequence.montage && !compact) UI.formCard(nf); },
      onCommit() {
        recompute();
        shockwave(P.x, P.y, 380, 9999);
        if (nf >= 2) achieve('form3');
        if (nf >= 4) achieve('formO');
        if (!G.operation) SAVE.stats.maxForm = Math.max(SAVE.stats.maxForm || 0, nf);
      },
    }));
  }
}
function shockwave(x, y, r, dmg) {
  eachEnemyIn(x, y, r, e => {
    if (e.T.prop || e.parent) return;
    const d = bossy(e) ? Math.min(dmg, e.maxHp * 0.03) : dmg;
    hitEnemy(e, d * (dmg >= 9999 ? 1 : P.stats.might), { src: 'tf', kb: 420, nocrit: true });
  });
}

/* ---------- Контейнеры и эволюции ---------- */
function eligibleEvos() {
  const out = [];
  for (const w of P.weapons) {
    if (w.evo || w.pendingEvolution || w.lvl < weaponLevelLimit()) continue;
    if (!weaponEvolutionParts(w.id, Boolean(G.campaign)).some(part => P.parts[part].rank >= EVO_RANK)) continue;
    const paths = weaponEvolutionIds(w.id, Boolean(G.campaign));
    const evo = paths.includes(w.plannedEvolution) ? w.plannedEvolution : paths[0];
    out.push({ w, evo, paths });
  }
  return out;
}
function rollChestRewards(big, bossNumber = 1) {
  const rewards = [];
  const evos = eligibleEvos();
  if (evos.length) {
    if (G.campaign && G.buildGoal.startsWith('weapon:')) {
      const target = evos.findIndex(({ w }) => w.id === G.buildGoal.slice(7));
      if (target > 0) evos.unshift(evos.splice(target, 1)[0]);
    }
    const count = big && (!G.campaign || bossNumber >= 4) ? 2 : 1;
    for (const { w, evo, paths } of evos.slice(0, count)) {
      rewards.push({ kind: 'evo', id: w.id, evo, ...(paths.length > 1 ? { paths } : {}) });
    }
  }
  let n = G.campaign ? (bossNumber < 2 ? 1 : 2)
    : big ? (gameRandom() < 0.3 * P.stats.luck ? 5 : 3) : (gameRandom() < 0.12 * P.stats.luck ? 3 : 1);
  if (hasBranch('head', 'B', 5)) n++;
  const simW = {}; for (const w of P.weapons) simW[w.id] = w.lvl;
  const simP = {}; for (const id of PART_ORDER) simP[id] = P.parts[id].rank;
  let guard = 0;
  while (rewards.length < n && guard++ < 20) {
    const opts = [];
    for (const w of P.weapons) if (!w.evo && simW[w.id] < weaponLevelLimit() && !rewards.some(r => r.kind === 'evo' && r.id === w.id)) opts.push({ kind: 'wup', id: w.id });
    for (const id of PART_ORDER) if (simP[id] < 5 && simP[id] !== 2) opts.push({ kind: 'part', id });
    if (!opts.length) break;
    const o = gamePick(opts);
    if (o.kind === 'wup') simW[o.id]++; else { simP[o.id]++; o.rank = simP[o.id]; o.branch = P.parts[o.id].branch; }
    rewards.push(o);
  }
  const scrap = Math.round((big ? gameRandi(25, 45) : gameRandi(6, 14)) * P.stats.greed * G.sector.scrap);
  return { rewards, scrap, big };
}
function openChest(context) {
  const { big, bossNumber } = typeof context === 'object' && context ? context : { big: Boolean(context) };
  G.state = 'chest';
  AUDIO.sfx('chest'); AUDIO.muffle(true);
  UI.showChest(rollChestRewards(big, bossNumber));
}
function applyChestRewards(res) {
  G.scrapRun += res.scrap;
  G.tf.montage(() => {
    for (const r of res.rewards) {
      if (r.kind === 'evo') evolveWeapon(r.id, r.evo);
      else if (r.kind === 'wup') upgradeWeaponLevel(r.id);
      else if (r.kind === 'part') upgradePart(r.id);
    }
  }, (label, index, count) => UI.assemblyStep(label, index, count), () => UI.clearAssemblyCard());
}
function rollRarity(odds, random) {
  if (!odds) return 'standard';
  let roll = random() * 100;
  for (const [rarity, chance] of Object.entries(odds)) {
    roll -= chance;
    if (roll < 0) return rarity;
  }
  return 'standard';
}
function rollCampaignRarity(kills, random = gameRandom, dry = false) {
  const odds = dry && kills === 4 ? CAMPAIGN_DRY_FOURTH_ODDS : CAMPAIGN_RARITY_ODDS[kills];
  return rollRarity(odds, random);
}
const CAMPAIGN_GRADES = Object.keys(MODULE_RARITIES);
const campaignGrade = rarity => CAMPAIGN_GRADES.indexOf(rarity);

function campaignVariantCandidate(group, rarity) {
  const spec = MODULE_VARIANTS[group];
  const item = installedVariantItem(group);
  const variant = spec?.variants.find(v => v.rarity === rarity);
  if (!item || !variant || item.variant === variant.id) return null;
  return { group, item, spec, variant, current: moduleVariant(group, item.variant) };
}

function campaignVariantCandidates(rarity) {
  const candidates = [];
  for (const group of Object.keys(MODULE_VARIANTS)) {
    const candidate = campaignVariantCandidate(group, rarity);
    if (candidate) candidates.push(candidate);
  }
  return candidates;
}

function applyCampaignVariant(campaign, { rarity, boss, source }, { group, item, spec, variant }) {
  const previousVariant = item.variant || '';
  item.variant = variant.id;
  recompute();
  discoverModuleVariant(group, variant.id);
  campaign.drops.push({ group, id: variant.id, boss, source });
  const target = spec.kind === 'part' ? spec.part : item;
  queueAssembly(`variant/${group}/${rarity}`, variant.name, () => seqModuleVariant(P, target, {
    rarity, previousVariant,
    onStart() { UI.variantDrop(spec.name, variant); },
    onCommit() { UI.clearAssemblyCard(); },
  }));
}

function fitCampaignVariant(campaign, reward, candidates) {
  const empty = candidates.filter(item => !item.current);
  if (!empty.length) return false;
  applyCampaignVariant(campaign, reward, gamePick(empty));
  return true;
}

function announceCampaignReserve(reserve) {
  const { rarity, group } = reserve;
  const title = MODULE_RARITIES[rarity].name.toUpperCase() + ' ИСПОЛНЕНИЕ В РЕЗЕРВЕ';
  const variant = MODULE_VARIANTS[group]?.variants.find(v => v.rarity === rarity);
  const hint = variant ? `${variant.name} · сравните в паузе` : 'Ожидает подходящую деталь';
  UI.banner(title, hint, { rare: 'cyan', epic: 'magenta', legendary: 'gold' }[rarity]);
}

function receiveCampaignVariant(campaign, reward) {
  if (campaignGrade(reward.rarity) <= 0) return;
  const candidates = campaignVariantCandidates(reward.rarity);
  if (fitCampaignVariant(campaign, reward, candidates)) return;
  if (campaign.reserve && campaignGrade(campaign.reserve.rarity) >= campaignGrade(reward.rarity)) return;
  campaign.reserve = candidates.length ? { ...reward, group: gamePick(candidates).group } : { ...reward };
  announceCampaignReserve(campaign.reserve);
}

function fitCampaignReserve(campaign) {
  const reserve = campaign?.reserve;
  if (!reserve || reserve.group) return;
  const candidates = campaignVariantCandidates(reserve.rarity);
  if (fitCampaignVariant(campaign, reserve, candidates)) {
    campaign.reserve = null;
  } else if (candidates.length) {
    reserve.group = gamePick(candidates).group;
    if (!campaign.cleared) announceCampaignReserve(reserve);
  }
}

function installCampaignReserve() {
  const campaign = G.campaign;
  const reserve = campaign?.reserve;
  if (G.state !== 'pause' || !reserve?.group || campaign.cleared) return null;
  const candidate = campaignVariantCandidate(reserve.group, reserve.rarity);
  if (!candidate) return null;
  campaign.reserve = null;
  applyCampaignVariant(campaign, reserve, candidate);
  return candidate;
}

function grantCampaignVariant(campaign) {
  const rarity = rollCampaignRarity(campaign.kills, gameRandom, campaign.drops.length === 0 && !campaign.reserve);
  receiveCampaignVariant(campaign, { rarity, boss: campaign.kills, source: 'boss' });
}
function rollFieldVariant(source) {
  if (!G.campaign || G.campaign.cleared || G.state !== 'play') return;
  receiveCampaignVariant(G.campaign, { rarity: rollRarity(CAMPAIGN_FIELD_RARITY_ODDS[source], gameRandom), boss: 0, source });
}
function discoveredEvolutionCount() {
  return Object.keys(EVOS).filter(id => SAVE.discovered.evolutions?.[id]).length;
}

function evolveWeapon(wid, evo) {
  const w = P.weapons.find(x => x.id === wid);
  if (!w || w.evo || w.pendingEvolution || EVOS[evo]?.from !== wid) return;
  w.pendingEvolution = true;
  const step = evo === WEAPONS[wid].evo ? '4' : '4/' + evo;
  queueAssembly(`weapon/${wid}/${step}`, EVOS[evo].name, compact => seqMount(P, w, {
    evo, compact,
    onStart(sequence) { if (!sequence.montage && !compact) UI.evolveCard(wid, evo); },
    onCommit() {
      w.id = evo; w.evo = true; w.lvl = weaponLevelLimit(); w.st = {}; w.t = 0.2;
      w.anim = { fire: 0, out: 0 };
      delete w.plannedEvolution;
      delete w.pendingEvolution;
      computeWeapon(w);
      G.evolvedThisRun.push(evo);
      if (G.operation) return;
      discover('evolutions', evo);
      achieve('evolve1');
      const n = discoveredEvolutionCount();
      if (n >= 5) achieve('evolve5');
      if (n >= Object.keys(EVOS).length) achieve('evolveAll');
      SAVE.stats.evolutions = (SAVE.stats.evolutions || 0) + 1;
    },
  }));
}

/* ---------- Цикл ---------- */
let DEBUG_GOD = false;
function step(dt) {
  const campaign = G.campaign;
  if (campaign?.cleared && !G.tf.busy) { endRun(true); return; }
  G.rt += dt;
  if (G.tf.blocking) {
    G.tf.update(dt);
    FX.update(dt);
    updateCamera(dt);
    if (!G.tf.busy && G.pendingWin) { G.pendingWin = false; winRun(); }
    return;
  }
  if (G.hitstop > 0) { G.hitstop -= dt; FX.update(dt); updateCamera(dt); return; }
  G.time += dt;
  if (campaign) campaign.inTick = true;
  if (G.stabilizerPatch && G.time >= G.stabilizerPatch.until) G.stabilizerPatch = null;
  const benchmark = G.benchmark;
  if (benchmark) updateWorkshopBenchmark(dt);
  else {
    director(dt);
    if (G.operation) startOperationRaid();
  }
  updateLater(dt);
  updateWarns(dt);
  updatePlayer(dt);
  rebuildGrid();
  updateTurbineReversal();
  updateInterrupt();
  updateShove();
  updateSlowField();
  updateCascade();
  updateDecoy();
  updateHacker(dt);
  updateGrenadeLauncher();
  updateCryoField();
  updateWeapons(dt);
  updateProjectiles(dt);
  updateAreas(dt);
  if (!benchmark) updateWorld(dt);
  updateEnemies(dt);
  updateAirRaid(dt);
  updateEnemyBullets(dt);
  // Capture the route after the arena, structures and enemies resolve movement.
  if (hasBranch('legs', 'G')) trackSnakeTail();
  else P.snakeTrail = null;
  if (campaign) {
    campaign.inTick = false;
    if (campaign.cleared) {
      if (!G.tf.busy) endRun(true);
      return;
    }
  }
  if (!benchmark) updatePickups(dt);
  FX.update(dt);
  if (!benchmark) updatePower(dt);
  updateWrecks(dt);
  if (G.webs) for (let i = G.webs.length - 1; i >= 0; i--) { G.webs[i].life -= dt; if (G.webs[i].life <= 0) removeAt(G.webs, i); }
  G.tf.update(dt);
  updateCamera(dt);
  if (benchmark) {
    if (G.state === 'play') {
      updateBenchmarkMetrics(dt);
      if (workshopBenchmarkComplete()) finishBenchmark('complete');
      else if (G.time + 1e-8 >= benchmark.spec.duration) finishBenchmark('timeout');
    }
    return;
  }
  if (G.operation) updateOperation(dt);
  else checkProgress();
  if (G.state !== 'play') return;
  if (!G.tf.busy) fitCampaignReserve(campaign);
  if (!G.tf.busy) {
    if (G.pendingWin) { G.pendingWin = false; winRun(); }
    else if (G.pendingChests.length) openChest(G.pendingChests.shift());
    else if (G.pendingLevels > 0) { G.pendingLevels--; openLevelUp(); }
  }
}
function updateCamera(dt) {
  const k = 1 - Math.exp(-8 * dt);
  G.cam.x = lerp(G.cam.x, P.x, k);
  G.cam.y = lerp(G.cam.y, P.y - (G.tf.cur && !reduceGameMotion() ? 8 : 0), k);
  const tz = G.tf.zoom();
  G.cam.zoom = lerp(G.cam.zoom, tz, 1 - Math.exp(-10 * dt));
}
/* ---------- Тревога Роя: Рой подстраивается под мощь игрока ---------- */
// мощь — скользящий урон в секунду; ожидание — урон хорошей сборки к этой минуте
function expectedDps(m) { return 40 + 9 * m * m; }
function alertLevel(a) { return a < 1.25 ? 1 : a < 1.7 ? 2 : a < 2.3 ? 3 : a < 3 ? 4 : 5; }
function updatePower(dt) {
  G.dmgWinT += dt;
  if (G.dmgWinT >= 0.5) {
    const inst = G.dmgWin / G.dmgWinT;
    G.dps += (inst - G.dps) * (1 - Math.exp(-G.dmgWinT / 14));
    G.dmgWin = 0; G.dmgWinT = 0;
  }
  const m = G.time / 60, R = G.dps / (expectedDps(m) * Math.sqrt(Math.max(1, G.alert)));
  // сильнее ожидаемого — машины крепче и их больше; слабее — Рой чуть отступает
  let want = R >= 1 ? Math.min(5, Math.pow(R, 0.6)) : Math.max(0.7, Math.pow(R, 0.3));
  if (G.time < 60) want = 1;
  G.alert += (want - G.alert) * Math.min(1, dt / 16);
  const lvl = alertLevel(G.alert);
  if (lvl > G.alertLvl) {
    G.alertLvl = lvl;
    UI.banner('РОЙ АДАПТИРУЕТСЯ · ТРЕВОГА ' + ROMAN[lvl], ['', '', 'Машины крепче, их больше', 'Элита выходит чаще', 'Рой бросает всё, что есть', 'Предельная тревога'][lvl], 'red');
    AUDIO.sfx('warn');
  } else if (lvl < G.alertLvl - 1 || (lvl < G.alertLvl && G.alert < 1.1)) G.alertLvl = lvl;
}
function checkProgress() {
  const t = G.time;
  if (t >= 300) achieve('survive5');
  if (t >= 600) achieve('survive10');
  if (t >= 1800) achieve('endless30');
  if (G.kills >= 1000) achieve('kills1k');
  if (G.relayN >= 3) achieve('relay3');
}

const CAMPAIGN_BOSS_REST = 12;

function recordCampaignMastery(sector, robot) {
  const progress = SAVE.campaign.mastery ??= {};
  const roles = progress[sector] ??= [];
  if (roles.includes(robot)) return null;
  const wasUnlocked = campaignMastery().ready;
  roles.push(robot);
  return { robot, unlocked: !wasUnlocked && campaignMastery().ready };
}

function campaignBossKilled(e) {
  const campaign = G.campaign;
  if (!campaign || campaign.cleared || G.state !== 'play' || campaign.active !== e ||
      G.schedule[campaign.kills] !== e.campaignEncounter) return;
  campaign.active = null;
  campaign.kills++;
  campaign.nextAt = G.time + CAMPAIGN_BOSS_REST;
  grantCampaignVariant(campaign);
  const id = G.sector.id;
  syncCampaignUnlocks();
  SAVE.campaign.best[id] = Math.max(campaignBest(id), campaign.kills);
  if (campaign.kills < G.schedule.length) { persist(); return; }
  campaign.cleared = true;
  campaign.next = campaignNextSector(id);
  const alreadyUnlocked = campaignSectorUnlocked(campaign.next);
  SAVE.campaign.clears[id] = { time: Math.min(SAVE.campaign.clears[id]?.time ?? Infinity, G.time) };
  campaign.mastery = recordCampaignMastery(id, G.robot.id);
  campaign.unlocked = alreadyUnlocked ? null : campaign.next;
  const trophy = rollChestRewards(true, campaign.kills);
  campaign.finalLoot = { rewards: trophy.rewards, scrap: trophy.scrap };
  applyChestRewards(trophy);
  fitCampaignReserve(campaign);
  persist();
  if (id === CAMPAIGN_SECTORS.at(-1) && e.bid === 'core') recordWin();
  checkProgress();
  if (!campaign.inTick && !G.tf.busy) endRun(true);
}

function endRun(victory, withdrew = false) {
  if (G.state === 'over') return;
  if (G.benchmark) { finishBenchmark(victory ? 'complete' : withdrew ? 'withdrawn' : 'defeat'); return; }
  if (G.operation) { finishOperation(withdrew ? 'withdrawn' : 'defeat'); return; }
  G.state = 'over';
  G.tf.settleInstalls();
  UI.clearTransformCards();
  const reserve = G.campaign?.reserve;
  const reserveScrap = reserve ? { rare: 35, epic: 60, legendary: 95 }[reserve.rarity] : 0;
  G.scrapRun += reserveScrap;
  const campaign = G.campaign && { sector: G.sector.id, kills: G.campaign.kills, cleared: G.campaign.cleared,
    next: G.campaign.next, unlocked: G.campaign.unlocked, drops: G.campaign.drops.slice(),
    reserve, reserveScrap, finalLoot: G.campaign.finalLoot, mastery: G.campaign.mastery };
  victory = campaign ? campaign.cleared : Boolean(victory || G.won);
  AUDIO.music(1); AUDIO.muffle(false);
  if (victory || !withdrew) AUDIO.sfx(victory ? 'victory' : 'defeat');
  const m = Math.floor(G.time / 60);
  const bonus = Math.round((m * 6 + G.bossKills * 60 + P.level * 2) * G.sector.scrap * (1 + G.threat * 0.15) * P.stats.greed);
  const total = G.scrapRun + bonus;
  SAVE.scrap += total; SAVE.stats.scrapTotal = (SAVE.stats.scrapTotal || 0) + total;
  SAVE.stats.kills = (SAVE.stats.kills || 0) + G.kills;
  if (SAVE.stats.kills >= 10000) achieve('kills10k');
  achieve('first');
  const sid = G.sector.id;
  const best = SAVE.best[sid] || { time: 0, level: 0, kills: 0 };
  const rec = G.time > best.time;
  SAVE.best[sid] = { time: Math.max(best.time, G.time), level: Math.max(best.level, P.level), kills: Math.max(best.kills, G.kills) };
  const blueprint = workshopTrialContext() ? null : workshopBlueprintFromRun(P, G.robot);
  if (blueprint) SAVE.lastRunBuild = { blueprint, sector: sid };
  persist();
  UI.showGameOver({
    victory, withdrew, time: G.time, level: P.level, kills: G.kills, form: P.form,
    scrapRun: G.scrapRun, bonus, total, rec, dmgBy: G.dmgBy, ach: Array.from(G.runAch),
    blueprint, newVariants: G.newModuleVariants.slice(), campaign,
  });
}
function recordWin() {
  if (G.operation || G.won || G.campaign && (!G.campaign.cleared || G.sector.id !== CAMPAIGN_SECTORS.at(-1))) return;
  G.won = true;
  achieve('win');
  if (G.sector.id === 'hive') achieve('winHive');
  if (G.threat >= 5) achieve('threat5');
  SAVE.threat[G.sector.id] = Math.max(SAVE.threat[G.sector.id] || 0, Math.min(10, G.threat + 1));
  persist();
}
function winRun() {
  if (G.operation || G.campaign) return;
  recordWin();
  G.state = 'victory';
  AUDIO.muffle(true);
  UI.showVictory();
}
function continueEndless() {
  if (G.campaign) return;
  G.endless = true; G.state = 'play'; AUDIO.muffle(false); AUDIO.music(2);
  UI.banner('БЕСКОНЕЧНЫЙ РЕЖИМ', 'Рой не кончается. Сколько продержитесь?', 'magenta');
}

/* ---------- Сохранения и достижения ---------- */
const SAVE_KEY = 'iskra_save_v1';
let SAVE = null;
function defaultSave() {
  return { v: 1, scrap: 0, upg: {}, ach: {}, best: {}, threat: {}, branches: {}, stats: {}, lastRunBuild: {}, operations: {}, campaign: { clears: {}, best: {} }, discovered: { weapons: {}, evolutions: {}, enemies: {} },
    settings: { music: 0.55, sfx: 0.75, dmg: true, shake: true, motion: 'system', quality: 'auto', view: 'front', viewV: 2 }, last: { robot: 'iskra', sector: 'rust', threat: 0, protocol: '', overdrive: '', buildGoal: '', campaignProtocol: '' }, seenIntro: false };
}

function mergeCampaignProgress(...sources) {
  const progress = { clears: {}, best: {} };
  for (const id of CAMPAIGN_SECTORS) {
    const countLimit = campaignBossSchedule(id).length;
    let time = Infinity, best = 0;
    const mastered = new Set();
    for (const source of sources) {
      const clearTime = source?.clears?.[id]?.time, count = source?.best?.[id];
      if (Number.isFinite(clearTime) && clearTime > 0) time = Math.min(time, clearTime);
      if (Number.isFinite(count)) best = Math.max(best, Math.floor(count));
      const robots = source?.mastery?.[id];
      if (Number.isFinite(clearTime) && clearTime > 0 && Array.isArray(robots)) {
        for (const robot of robots) if (ROBOTS.some(item => item.id === robot)) mastered.add(robot);
      }
    }
    if (time < Infinity) {
      progress.clears[id] = { time };
      progress.best[id] = countLimit;
      if (mastered.size) {
        const mastery = progress.mastery ??= {};
        mastery[id] = ROBOTS.map(robot => robot.id).filter(robot => mastered.has(robot));
      }
    } else if (best) progress.best[id] = Math.min(best, countLimit - 1);
  }
  return progress;
}

function loadSave() {
  const d = defaultSave();
  const s = store.get(SAVE_KEY);
  if (s && typeof s === 'object') {
    for (const k in d) if (s[k] !== undefined) d[k] = (typeof d[k] === 'object' && !Array.isArray(d[k])) ? Object.assign({}, d[k], s[k]) : s[k];
    d.discovered = Object.assign({ weapons: {}, evolutions: {}, enemies: {} }, s.discovered || {});
  }
  d.campaign = mergeCampaignProgress(d.campaign);
  // с появлением поворачивающейся модели основной вид — «во весь рост»
  if (d.settings.viewV !== 2) { d.settings.view = 'front'; d.settings.viewV = 2; }
  SAVE = d;
  SAVE.last.buildGoal = normalizeBuildGoal(SAVE.last.buildGoal, true);
  SAVE.last.campaignProtocol = campaignProtocolById(SAVE.last.campaignProtocol)?.id || '';
}
function persist({ mergeCampaign = true } = {}) {
  if (workshopTrialContext()) return;
  if (mergeCampaign) syncCampaignUnlocks();
  store.set(SAVE_KEY, SAVE);
}
function expeditionProtocol(id) {
  if (!id || workshopTrialContext()) return null;
  return EXPEDITION_PROTOCOLS.find(protocol => protocol.id === id && SAVE.ach[protocol.ach]) || null;
}
function coreShieldUnlocked() { return !workshopTrialContext() && !!SAVE.ach.win; }
function overdriveChoice(id) { return id === CORE_SHIELD.id && coreShieldUnlocked() ? id : ''; }
function achieve(id) {
  if (G.benchmark || G.operation || SAVE.ach[id]) return;
  const a = ACHIEVEMENTS.find(x => x.id === id);
  if (!a) return;
  SAVE.ach[id] = true;
  SAVE.scrap += a.r;
  if (G.runAch) G.runAch.add(id);
  persist();
  UI.toast(a);
}
function discover(kind, id) {
  if (G.operation) return;
  if (!SAVE.discovered[kind]) SAVE.discovered[kind] = {};
  if (!SAVE.discovered[kind][id]) { SAVE.discovered[kind][id] = true; }
}
function robotUnlocked(r) { return !r.unlock || !!SAVE.ach[r.unlock.ach] || DEBUG; }
function sectorUnlocked(s) { return !s.unlock || !!SAVE.ach[s.unlock.ach] || DEBUG; }
function partBranchUnlocked(part, branch) {
  const spec = PARTS[part]?.branches[branch];
  return Boolean(spec && (isActivePartBranch(part, branch) || workshopTrialContext()) &&
    (!spec.unlock || SAVE.ach[spec.unlock.ach] || DEBUG || workshopTrialContext()));
}
