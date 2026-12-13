'use strict';

const OPERATION_REWARD = 30;
const OPERATION_XP = 1.7;
const INTERCEPT_RAIDS = [
  { time: 130, leaderHp: 170, pairSize: 1 },
  { time: 315, leaderHp: 260, pairSize: 2 },
];
const DISTRIBUTOR_HOLD = 60;
const OPERATION_MISSIONS = [
  {
    id: 'beacon', name: 'Маяк', sector: 'rust', duration: 360, seed: 0x156802,
    summary: 'Заберите тайник под прессом, отметьтесь у маяка и дождитесь эвакуации.',
    goals: ['Забрать тайник', 'Достичь маяка', 'Дожить до эвакуации'],
  },
  {
    id: 'intercept', name: 'Перехват', sector: 'orbit', duration: 420, seed: 0x27de41,
    summary: 'Сбейте ведущих двух налётов, пока они не ушли, и дождитесь эвакуации.',
    goals: ['Сбить ведущих тарелок', 'Дожить до эвакуации'],
  },
  {
    id: 'distributor', name: 'Распределитель', sector: 'spillway', duration: 480, seed: 0x383c62,
    summary: 'Соберите оружие, затем удерживайте кольцо у канала во время сбросов. Нужно 60 секунд в сумме.',
    goals: ['Удерживать зону во время сбросов', 'Дожить до эвакуации'],
  },
];

function operationUnlocked(spec) {
  const sector = SECTORS.find(s => s.id === spec?.sector);
  return Boolean(!workshopTrialContext() && SAVE?.ach?.first && sector && sectorUnlocked(sector));
}

function operationRecord(id, records = SAVE.operations) {
  const stored = records?.[id];
  const saved = key => Number.isFinite(stored?.[key]) ? Math.max(0, stored[key]) : 0;
  return { attempts: saved('attempts'), clears: saved('clears'), bestTime: saved('bestTime'),
    bestProgress: saved('bestProgress'), bestHp: saved('bestHp') };
}

function startOperation(id) {
  const spec = OPERATION_MISSIONS.find(m => m.id === id);
  if (!operationUnlocked(spec) || (G.operation && (!G.operation.finished || G.operation.saving))) return false;
  startRun('iskra', spec.sector, 0, '', '', { seed: spec.seed, operation: spec });
  return true;
}

function newOperation(spec) {
  return { spec, nextRaid: 0, leaders: 0, escaped: false, hold: 0, beaconReady: false, finished: false };
}

function operationHoldZone() {
  const hazard = G.sectorRoute?.hazard;
  if (G.operation?.spec.id !== 'distributor' || hazard?.kind !== 'current') return null;
  return { x: hazard.x, y: hazard.y, r: 48 };
}

function isOperationHoldFlowing() {
  return G.operation?.spec.id === 'distributor' && G.sectorRoute?.hazard?.ph === 2;
}

function operationProgress() {
  const op = G.operation;
  if (!op) return null;
  const { spec } = op, { id } = spec;
  const remaining = G.time + 1e-8 < spec.duration ? spec.duration - G.time : 0;
  const elapsed = remaining ? G.time : spec.duration;
  const aliveAtDeadline = remaining === 0 && P.hp > 0;
  const zone = operationHoldZone(), inZone = Boolean(zone && d2(P.x, P.y, zone.x, zone.y) <= zone.r ** 2);
  const flowing = isOperationHoldFlowing();
  let progress, target, goals;
  if (id === 'beacon') {
    const taken = Boolean(G.sectorRoute?.taken), reached = Boolean(G.sectorRoute?.reached);
    progress = Number(taken) + Number(reached);
    target = 2;
    goals = [{ label: spec.goals[0], done: taken }, { label: spec.goals[1], done: reached }];
  } else {
    progress = id === 'intercept' ? op.leaders : op.hold;
    target = id === 'intercept' ? INTERCEPT_RAIDS.length : DISTRIBUTOR_HOLD;
    const suffix = id === 'intercept' ? '' : ' с';
    goals = [{ label: spec.goals[0], done: progress >= target, text: `${Math.floor(progress)}/${target}${suffix}` }];
  }
  goals.push({ label: spec.goals.at(-1), done: aliveAtDeadline });
  return { id, spec, elapsed, remaining, progress, target, goals, inZone, flowing };
}

function startOperationRaid() {
  const op = G.operation;
  const scheduled = INTERCEPT_RAIDS[op.nextRaid];
  if (op.spec.id !== 'intercept' || G.airRaid || !scheduled || G.time + 1e-8 < scheduled.time) return;
  startAirRaid({ operationRaid: ++op.nextRaid, leaderHp: scheduled.leaderHp, pairSize: scheduled.pairSize, approach: 2.6, regroup: 2.4 });
}

function operationRaidEnded(raid, escaped) {
  const op = G.operation;
  if (op?.spec.id !== 'intercept' || op.finished || !raid.operationRaid || raid.operationReported) return;
  raid.operationReported = true;
  if (escaped) op.escaped = true;
  else op.leaders++;
}

function updateOperation(dt) {
  const op = G.operation;
  if (G.state !== 'play' || op.finished) return;
  if (op.spec.id === 'distributor' && op.hold < DISTRIBUTOR_HOLD && isOperationHoldFlowing()) {
    const zone = operationHoldZone();
    if (zone && d2(P.x, P.y, zone.x, zone.y) <= zone.r ** 2) {
      op.hold += dt;
      if (op.hold + 1e-8 >= DISTRIBUTOR_HOLD) op.hold = DISTRIBUTOR_HOLD;
    }
  }
  if (op.escaped) finishOperation('escaped');
  else if (G.time + 1e-8 >= op.spec.duration) {
    const progress = operationProgress();
    finishOperation(progress.progress >= progress.target ? 'complete' : 'requirements');
  }
}

function saveOperationResult(id, complete, elapsed, progress, hp) {
  // Another tab can finish a campaign or operation while this one is running.
  const latest = store.get(SAVE_KEY);
  const profile = latest?.v === SAVE.v ? latest : SAVE;
  const record = operationRecord(id, profile.operations ?? {});
  const reward = complete && record.clears === 0 ? OPERATION_REWARD : 0;
  record.attempts++;
  record.bestTime = Math.max(record.bestTime, elapsed);
  record.bestProgress = Math.max(record.bestProgress, progress);
  if (complete) {
    record.clears++;
    record.bestHp = Math.max(record.bestHp, hp);
  }
  profile.operations = { ...profile.operations, [id]: record };
  profile.scrap = (Number.isFinite(profile.scrap) ? profile.scrap : 0) + reward;
  const saved = store.set(SAVE_KEY, profile);
  if (profile !== SAVE && saved) loadSave();
  else { SAVE.operations = profile.operations; SAVE.scrap = profile.scrap; }
  return { reward, record };
}

function finishOperation(outcome) {
  const op = G.operation;
  if (!op || op.finished) return;
  const { spec, elapsed, progress, target, goals } = operationProgress();
  const complete = outcome === 'complete';
  op.finished = true;
  G.state = 'over';
  const hp = Math.max(0, P.hp);
  G.tf.settleInstalls();
  UI.clearTransformCards();
  AUDIO.music(1); AUDIO.muffle(false);
  if (outcome !== 'withdrawn') AUDIO.sfx(complete ? 'victory' : 'defeat');
  const summary = { spec, outcome, elapsed, progress, target, goals, level: P.level, kills: G.kills, hp };
  const save = () => saveOperationResult(spec.id, complete, elapsed, progress, hp);
  const show = settlement => {
    op.saving = false;
    if (G.operation === op) UI.showOperationResult({ ...summary, ...settlement });
  };
  const locks = navigator.locks;
  if (!locks?.request) { show(save()); return; }
  op.saving = true;
  let entered = false;
  const storageTurn = () => new Promise(resolve => setTimeout(resolve, 0));
  const settleLocked = async () => {
    entered = true;
    // Let another document's write invalidate this renderer's storage cache.
    await storageTurn();
    const settlement = save();
    await storageTurn();
    return settlement;
  };
  op.settlement = Promise.resolve().then(() => locks.request(SAVE_KEY + ':operations', settleLocked)).then(show, error => {
    if (entered) throw error;
    show(save());
  });
}
