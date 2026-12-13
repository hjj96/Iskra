'use strict';

// Archive branches remain valid in blueprints and scripted encounters.
const ACTIVE_PART_BRANCHES = {
  core: ['A', 'B', 'C', 'E'],
  legs: ['A', 'C', 'E', 'F'],
  arms: ['A', 'B', 'C', 'E'],
  head: ['A', 'B', 'C', 'E'],
  back: ['C', 'G', 'H', 'J'],
};

function isActivePartBranch(part, branch) {
  return ACTIVE_PART_BRANCHES[part]?.includes(currentPartBranch(part, branch)) ?? false;
}

function activePartBranches(part, { includeArchived = false } = {}) {
  const branches = PARTS[part].branches;
  return includeArchived ? branches : Object.fromEntries(ACTIVE_PART_BRANCHES[part].map(id => [id, branches[id]]));
}

/* Additional branches enter through the same MK-III cards, stat accumulation and
   transformation sequences as the original branches. Entries are per-rank increments. */
const WORKSHOP_NEW_RANKS = {
  head:{
    C:[['Парные линзы','Два красных луча бьют по ближайшей цели.',{}],['Бронешторки','Дальность и урон лучей возрастают.',{}],['Выносная рамка','Излучатели стреляют чаще и сильнее.',{}]],
    D:[['Стойки заслона','Броня +1.',{armor:1}],['Поворотные пятки','Броня +1, сопротивление отбрасыванию +12%.',{armor:1,kbRes:.12}],['Губки перехвата','Броня +2, прочность +12.',{armor:2,maxHp:12}]]
  },
  core:{
    C:[['Открытая ферма','Скорость снарядов +8%.',{projSpd:.08}],['Боковые рельсы','Перезарядка −5%.',{cdr:.05}],['Длинная рама','+1 заряд для совместимых орудий. В паузе кампании доступна одна перестановка на совместимое крепление.',{amount:1}]],
    D:[['Подвес груза','Прочность +18.',{maxHp:18}],['Опущенный противовес','Броня +1, сопротивление отбрасыванию +12%.',{armor:1,kbRes:.12}],['Разрезной груз','Прочность +20, урон +8%.',{maxHp:20,might:.08}]]
  },
  arms:{
    D:[['Челюсти','Отбрасывание +12%.',{kb:.12}],['Цепкие зубья','Урон +8%.',{might:.08}],['Парные тяги','Отбрасывание +18%, площадь +10%.',{kb:.18,area:.1}]]
  },
  legs:{
    D:[['Обратное колено','Скорость +7%.',{speed:.07}],['Пятка опоры','Восстановление рывка быстрее на 12%.',{dashCd:.12}],['Высокий шаг','Скорость +8%, броня +1.',{speed:.08,armor:1}]],
    E:[['Одна турбина','Вместо опор работает одна нижняя турбина. Скорость +9%.',{speed:.09}],['Кольцевое сопло','Восстановление рывка быстрее на 14%.',{dashCd:.14}],['Реверсивная юбка','Дополнительный заряд рывка.',{dashCharges:1}]],
    G:[['Сегментный хвост','Пять механических звеньев повторяют путь робота.',{}],['Шарнирный хвост','Широкие боковые пластины подчёркивают изгиб хвоста.',{}],['Киль гадюки','Усиленные передние секции и стреловидный киль.',{}]]
  }
};
for(const [part,branches] of Object.entries(WORKSHOP_NEW_RANKS)) {
  for(const [branch,ranks] of Object.entries(branches)) {
    const model=WORKSHOP_PARTS[part][branch];
    PARTS[part].branches[branch]={name:model.name,tag:PARTS[part].role,color:PARTS[part].color,
      ranks:ranks.map(([name,d,st])=>({name,d,st}))};
  }
}

PARTS.legs.branches.F = {
  name: 'Прерыватель', tag: 'Срыв атаки', color: INTERRUPT_COLOR, ranks: [
    { name: 'Контактный башмак', d: 'Оглушает одну наземную машину впереди на 0,32 с. Рогач прерывает подготовку тарана. Оглушённая машина не ранит при касании', st: {} },
    { name: 'Парный упор', d: 'Более широкая дуга оглушает до трёх машин на 0,45 с', st: {} },
    { name: 'Удар при сборке', d: 'Оглушение до 0,5 с. В конце рывка шасси бьёт по увеличенной дуге. Общая перезарядка 2,7 с', st: {} },
  ],
};

PARTS.arms.branches.E = {
  name: 'Толкатель', tag: 'Расчистка прохода', color: SHOVE_COLOR, ranks: [
    { name: 'Один упор', d: 'Отбрасывает до трёх наземных машин по ходу движения или по прицелу в покое. Перезарядка 3 с', st: {} },
    { name: 'Парные упоры', d: 'Сектор шире. Толчок отбрасывает дальше и захватывает до четырёх машин', st: {} },
    { name: 'Передача толчка', d: 'Первый отброшенный противник может толкнуть ещё одну машину при столкновении', st: {} },
  ],
};

PARTS.arms.branches.F = {
  name: 'Гранатомёт', tag: 'Навесной огонь', color: GRENADE_COLOR, ranks: [
    { name: 'Навесная камера', d: 'Выбрасывает заряд в отмеченную точку. Взрыв происходит через 0,62 с, радиус 46', st: {} },
    { name: 'Широкая камера', d: 'Радиус взрыва 56, выше урон и дальность броска', st: {} },
    { name: 'Парные камеры', d: 'Вторая камера с небольшой задержкой забрасывает заряд в соседний подход. У второго взрыва меньше радиус и 60% урона', st: {} },
  ],
};

PARTS.back.branches.I = {
  name: 'Минный укладчик', tag: 'Минный след', color: MINE_LAYER_COLOR, ranks: [
    { name: 'Один лоток', d: 'Оставляет мину через 150 единиц пути. До четырёх зарядов, взведение 0,50 с', st: {} },
    { name: 'Чередующиеся лотки', d: 'Две кассеты кладут мины вразбежку через 130 единиц пути. До пяти зарядов, взведение 0,46 с', st: {} },
    { name: 'Передача подрыва', d: 'До шести мин через 115 единиц пути, взведение 0,42 с. Взрыв передаётся одной соседней взведённой мине', st: {} },
  ],
};

PARTS.back.branches.J = {
  name: 'Криополе', tag: 'Заморозка области', color: CRYO_FIELD_COLOR, ranks: [
    { name: 'Нижнее сопло', d: 'Рядом с врагом раскрывает неподвижное поле радиусом 66 на 2,6 с. Машины копят холод внутри круга', st: {} },
    { name: 'Широкая юбка', d: 'Поле радиусом 80 работает 2,9 с и быстрее накапливает холод', st: {} },
    { name: 'Двойной распылитель', d: 'Два сопла питают одно поле радиусом 86 на 3,2 с. Каждая машина замерзает до одного раза за цикл', st: {} },
  ],
};

PARTS.core.branches.E = {
  name: 'Стабилизатор', tag: 'Удержание позиции', color: '#7ee9e2',
  unlock: { ach: 'spillwaySluice', text: 'Победите Полярный затвор на Криобазе' },
  ranks: [
    { name: 'Опорные ползуны', d: '+12 прочности. После остановки опоры снижают урон на 18% и силу течения вдвое', st: { maxHp: 12 } },
    { name: 'Двойной ход', d: '+1 броня. Опоры встают быстрее, уменьшают урон на 22% и крепче держат в потоке', st: { armor: 1 } },
    { name: 'Сброс давления', d: '+12 прочности. На опорах урон ниже на 26%. Пережитый удар отталкивает Рой рядом, раз в 4 с', st: { maxHp: 12 } },
  ],
};

PARTS.head.branches.E = {
  name: 'Хакер', tag: 'Перехват', color: '#8cebc1', ranks: [
    { name: 'Перехват', d: 'До одного союзника. Порог перехвата 35 прочности, для прочных целей растёт до 56. Полная заморозка повышает порог на 30%', st: {} },
    { name: 'Парный канал', d: 'До двух союзников. Они крупнее, прочнее и дольше держатся. Порог перехвата 52, для прочных целей до 83', st: {} },
    { name: 'Подрыв при отключении', d: 'До трёх союзников. Порог перехвата 70, для прочных целей до 112. В конце службы союзник взрывается', st: {} },
  ],
};

PARTS.head.branches.F = {
  name: 'Каскад', tag: 'Цепь от метки', color: CASCADE_COLOR, ranks: [
    { name: 'Один заряд', d: 'Помечает ближайшую машину. После её гибели заряд перепрыгивает на соседнюю один раз', st: {} },
    { name: 'Парная кассета', d: 'Две начальные метки, до двух перескоков от каждой. Каждый следующий перенос слабее', st: {} },
    { name: 'Замыкающий импульс', d: 'После гибели цели второго перескока заряд даёт локальный импульс. До пяти разных врагов на весь запуск', st: {} },
  ],
};

function workshopVisorTick(dt) {
  if(!hasBranch('head','C') || P.look.parts.head.branch!=='C') return;
  P.visorTime=Math.max(0,(P.visorTime||0)-dt);
  if(P.visorTime>0) return;
  const rank=P.parts.head.rank;
  const target=nearestEnemy(P.x,P.y,rank===3?175:220);
  if(!target) return;
  const points=playerPoints().an;
  if(!points.eyeL || !points.eyeR) return;
  for(const source of [points.eyeL,points.eyeR]) {
    FX.beam(P.x+source.x,P.y+upY(source.y),target.x,bodyY(target),1.35,.16,'#ff3f58');
  }
  P.look.visorFiredAt=G.time;
  P._mesh=null;P._pts=null;
  hitEnemy(target,(rank===5?26:rank===4?20:14)*P.stats.might,{src:'head',nocrit:true});
  P.visorTime=(rank===5?1.0:1.4)*P.stats.cdMul;
}

const BENCHMARK_ARENA = { halfWidth: 320, halfHeight: 280 };

function benchmarkRow(tid, count, x, y, dx, dy) {
  for (let i = 0; i < count; i++) {
    const enemy = spawnEnemy(tid, x + dx * i, y + dy * i, { noVar: true, ai: { cd: 0.9 + i * 0.15 } });
    enemy.hp = enemy.maxHp = tid === 'bug' ? 22 : tid === 'tank' ? 94 : 56;
  }
}

function benchmarkAirRaid(x, y, ang, pairSize) {
  if (G.airRaid) finishAirRaid(G.airRaid, true);
  startAirRaid({ entry: { x, y, ang }, pairSize });
  const raid = G.airRaid;
  raid.leader.hp = raid.leader.maxHp = 270;
  for (const drone of raid.drones) drone.hp = drone.maxHp = 54;
}

function benchmarkMovingTarget(e) {
  const phase = Math.max(0, e.t - 0.4) * 0.84;
  const dx = 138 * Math.cos(phase) - e.x, dy = 52 + 90 * Math.sin(phase) - e.y;
  const gain = Math.min(5, 145 / Math.max(1, Math.hypot(dx, dy)));
  e.vx = dx * gain;
  e.vy = dy * gain;
}

const BENCHMARK_WAVES = {
  swarm: [
    [0, () => { benchmarkRow('bug', 7, -152, -60, 0, 20); benchmarkRow('tank', 2, -184, -16, 0, 34); }],
    [9, () => { benchmarkRow('bug', 8, 151, -70, 0, 20); benchmarkRow('gunner', 2, 187, -17, 0, 34); }],
    [18, () => { benchmarkRow('bug', 8, -70, -158, 20, 0); benchmarkRow('charger', 2, -24, -192, 48, 0); }],
    [30, () => { benchmarkRow('bug', 8, -70, 135, 20, 0); benchmarkRow('tank', 3, -36, 174, 36, 0); }],
  ],
  air: [
    [0, () => benchmarkAirRaid(-310, -12, 0, 1)],
    [17, () => benchmarkAirRaid(310, 18, Math.PI, 2)],
  ],
  target: [[0, () => {
    AI.benchmarkTarget = benchmarkMovingTarget;
    const target = spawnEnemy('tank', 138, 52, { noVar: true });
    target.T = { ...target.T, ai: 'benchmarkTarget' };
    target.hp = target.maxHp = 10000;
  }]],
  boss: [[0, () => {
    spawnBoss('hammer', false, { x: 138, y: 25 });
    const boss = G.enemies.at(-1);
    boss.maxHp = 3600;
    boss.hp = 1980;
    boss.phase = 2;
    boss.ai.cd = 0.42;
  }]],
  crossfire: [
    [0, () => benchmarkRow('gunner', 1, 0, 164, 0, 0)],
    [7, () => benchmarkRow('gunner', 2, -136, 147, 272, 0)],
    [17, () => benchmarkRow('gunner', 2, 2, 160, -38, -320)],
  ],
};

function startWorkshopBenchmark(spec) {
  const benchmark = G.benchmark = startBenchmarkMetrics(spec);
  benchmark.spec = spec;
  benchmark.nextWave = 0;
  G.sectorRoute = null;
  recompute();
  P.hp = P.stats.maxHp;
  P.revives = P.stats.revive;
  P.dash.charges = P.dash.max;
  P.od.meter = 100;
  invalidateRobotGeometry(P);
  updateWorkshopBenchmark(0);
  rebuildGrid();
}

function updateWorkshopBenchmark(dt) {
  const benchmark = G.benchmark;
  const waves = BENCHMARK_WAVES[benchmark.scenario];
  while (benchmark.nextWave < waves.length && G.time + 1e-8 >= waves[benchmark.nextWave][0]) {
    const index = benchmark.nextWave++;
    // Loadout-dependent rolls in combat leave later formations unchanged.
    const prior = gameRandomState;
    seedGameRandom(benchmark.spec.seed ^ Math.imul(index + 1, 0x9e3779b9));
    try { waves[index][1](); } finally { gameRandomState = prior; }
  }
  if (G.freezeT > 0) G.freezeT = Math.max(0, G.freezeT - dt);
}

function workshopBenchmarkComplete() {
  const benchmark = G.benchmark;
  return benchmark.nextWave === BENCHMARK_WAVES[benchmark.scenario].length && !G.enemies.some(e => e.alive);
}

function constrainWorkshopBenchmarkPlayer() {
  const { halfWidth, halfHeight } = BENCHMARK_ARENA;
  P.x = clamp(P.x, -halfWidth, halfWidth);
  P.y = clamp(P.y, -halfHeight, halfHeight);
}

function drawWorkshopBenchmarkArena(c) {
  const { halfWidth, halfHeight } = BENCHMARK_ARENA;
  const px = VIEW.dpr / RENDER.z;
  c.save();
  c.strokeStyle = '#42646d';
  c.lineWidth = 2 * px;
  c.setLineDash([12 * px, 7 * px]);
  c.strokeRect(-halfWidth, -halfHeight, 2 * halfWidth, 2 * halfHeight);
  c.restore();
}

function workshopAwaitTrial() {
  if(window.parent===window) return;
  const receive=e=>{
    if(e.source!==window.parent || e.data?.type!=='iskra:trial-start') return;
    window.removeEventListener('message',receive);
    const state=workshopNormalize(e.data.blueprint);
    const benchmark = WORKSHOP_BENCHMARKS.find(item => item.id === e.data.benchmark);
    const sector = SECTORS.find(item => item.id === (benchmark?.sector ?? e.data.sector)) || SECTORS[0];
    startRun(state.base,sector.id,0,undefined,undefined,{starterWeapon:false,seed:benchmark?.seed});
    P.parts=state.parts;
    P.form=formFor(totalRanks());
    P.look=makeLook(G.robot,P.parts,P.form,0);
    P.look.workshopFamily=state.family;
    P.look.workshopPath=state.path;
    P.weapons=SLOTS.filter(slot=>state.slots[slot]).map(slot=>workshopWeaponForSlot(slot,state.slots[slot]));
    refreshLinks({notify:false});
    if (benchmark) { startWorkshopBenchmark(benchmark); return; }
    recompute();
    P.hp=P.stats.maxHp;P.dash.charges=P.dash.max;P.od.meter=100;
    P._mesh=null;P._pts=null;
    if (e.data.module) G.sectorRoute = null;
    if (e.data.module === 'head' && P.parts.head.branch === 'B') {
      // Start with crystals outside passive reach, then show the first real pulse on the spot.
      const radius=P.stats.magnet+24;
      for (let index=0;index<6;index++) {
        const angle=(index+.35)*TAU/6;
        dropGem(P.x+Math.cos(angle)*radius,P.y+Math.sin(angle)*radius,1);
      }
      if (P.parts.head.rank>=4) P.pulseT=1.9;
    }
    // Nearby regular enemies let the player immediately check sights and actual muzzle positions.
    if (state.parts.back.branch === 'J') {
      for (const [tid,x,y] of [['tank',44,33],['tank',-54,-26],['tank',-38,61],['bug',-87,-52]])
        spawnEnemy(tid,x,y,{noVar:true}).t=0.4;
      // Let the first field show a full freeze before the tutorial's heat source fires.
      const flamer = P.weapons.find(w => w.id === 'flamer');
      if (flamer) flamer.t = 1.85;
    } else if (P.weapons.some(w => baseOf(w) === 'cryo') && state.parts.back.branch === 'F') {
      const lead = spawnEnemy('tank',19,91,{noVar:true});
      lead.t = 0.4;
      lead.hp = lead.maxHp = Math.max(70, lead.maxHp);
      for (const [x,y] of [[16,151],[14,207],[99,89]]) spawnEnemy('tank',x,y,{noVar:true}).t=0.4;
    } else if (state.parts.back.branch === 'I') {
      for (const [tid,x,y] of [['tank',-49,12],['bug',-94,-18],['bug',-122,29],['tank',24,-80]])
        spawnEnemy(tid,x,y,{noVar:true}).t=0.4;
    } else if (state.parts.arms.branch === 'F' || P.weapons.some(w => baseOf(w) === 'grenadeLauncher')) {
      for (const [tid,x,y] of [['tank',59,-40],['bug',84,-43],['bug',70,-61],['tank',57,43],['bug',89,55],['bug',80,26]])
        spawnEnemy(tid,x,y,{noVar:true}).t=0.4;
    } else if (state.parts.head.branch === 'F') {
      for (const [tid,x,y] of [['bug',0,66],['tank',72,-49],['bug',0,155],['bug',0,225],['bug',0,278]])
        spawnEnemy(tid,x,y).t=0.4;
      const mines=P.weapons.find(w=>baseOf(w)==='mines');
      if (mines) placeMine(mines,0,54,0.28);
    } else if (state.parts.arms.branch === 'E') {
      spawnEnemy('bug',0,52).t=0.4;
      spawnEnemy('bug',13,103).t=0.4;
      const mines=P.weapons.find(w=>baseOf(w)==='mines');
      if (mines) placeMine(mines,-26,111,0);
    } else if (state.parts.legs.branch === 'F') {
      const charger=spawnEnemy('charger',16,51,{ai:{s:'wind',t:0.62,ang:Math.atan2(-51,-16)}});
      // Give the windup line time to appear before the trial cancels it.
      charger.t=0.4;
      P.interruptReadyAt=G.time+0.32;
      spawnEnemy('bug',-20,44);
    } else if (state.parts.legs.branch === 'G' && P.weapons.some(w => baseOf(w) === 'nanites')) {
      for (const [tid,x,y] of [['tank',38,35],['bug',-48,-26],['tank',95,72]])
        spawnEnemy(tid,x,y,{noVar:true}).t=0.4;
    } else if (state.parts.back.branch === 'H') {
      for (const [tid,x,y] of [['bug',-49,-56],['tank',43,-65],['bug',70,-18],['bug',-63,24],['tank',-13,-85]])
        spawnEnemy(tid,x,y).t=0.4;
      // In the Ambush setup the first beam follows the lure's warning and blast.
      if (state.parts.back.rank === 5 && P.weapons.length === 1 && baseOf(P.weapons[0]) === 'cryo') {
        P.weapons[0].t = DECOY_LAND_TIME + DECOY_STAGES[2].life + 0.1;
      }
    } else if (P.weapons.some(w => baseOf(w) === 'cannon')) {
      for (const [tid,x,y] of [['tank',-16,83],['tank',-9,151],['tank',2,228],['bug',-52,92],['bug',49,141]])
        spawnEnemy(tid,x,y,{noVar:true}).t=0.4;
    } else if (P.weapons.some(w => baseOf(w) === 'beltgun')) {
      // A near tank trips the slow field, with another target farther down the same lane.
      for (const [tid,x,y] of [['tank',18,59],['tank',20,121],['bug',28,151],['bug',39,166],['bug',-75,46]])
        spawnEnemy(tid,x,y).t=0.4;
    } else if (state.parts.back.branch === 'G') {
      // Start inside the smallest field so the emitter opens before ranged weapons clear the lane.
      spawnEnemy('bug',34,38);spawnEnemy('tank',-44,-36);
    } else {
      spawnEnemy('bug',154,54);spawnEnemy('bug',-132,-78);
    }
    spawnEnemy('gunner',192,-120);
    rebuildGrid();
  };
  window.addEventListener('message',receive);
  window.parent.postMessage('iskra:trial-ready','*');
}

function startBenchmarkMetrics(spec) {
  return {
    scenario: spec.id, duration: spec.duration, finished: false,
    hits: 0, damage: 0, hpLost: 0, controlTime: 0,
    openingsSeen: 0, openingsUsed: 0, kills: 0,
    activeOpenings: new WeakMap(),
  };
}

function benchmarkOpening(metrics, enemy, opening) {
  if (!opening) {
    metrics.activeOpenings.delete(enemy);
    return null;
  }
  let record = metrics.activeOpenings.get(enemy);
  if (!record) {
    record = { used: false };
    metrics.activeOpenings.set(enemy, record);
    metrics.openingsSeen++;
  }
  return record;
}

function recordBenchmarkHit(enemy, damage, opening, source) {
  const metrics = G.benchmark;
  if (metrics.finished || !(damage > 0) || enemy.T.prop || source === 'hazard' || source === 'relay') return;
  metrics.hits++;
  metrics.damage += damage;
  if (!enemy.boss) return;
  const record = benchmarkOpening(metrics, enemy, opening);
  if (record && !record.used) {
    record.used = true;
    metrics.openingsUsed++;
  }
}

function recordBenchmarkKill(enemy) {
  const metrics = G.benchmark;
  if (!metrics.finished && !enemy.T.prop && !enemy.parent) metrics.kills++;
}

function recordBenchmarkLoss(hp, damage) {
  const metrics = G.benchmark;
  const loss = Math.min(hp, damage);
  if (!metrics.finished && loss > 0) metrics.hpLost += loss;
}

function updateBenchmarkMetrics(dt) {
  const metrics = G.benchmark;
  if (!metrics || metrics.finished) return;
  for (const enemy of G.enemies) if (enemy.boss) benchmarkOpening(metrics, enemy, bossOpening(enemy));

  // Measure time with a live target affected, rather than adding enemy-seconds.
  // Knockback impulses and an enemy's own windup do not count as control.
  const avatar = odId() === 'avatar';
  const controlled = G.hacked.some(ally => ally.hp > 0 && G.time < ally.hackUntil) || G.enemies.some(enemy => {
    if (!targetable(enemy) || enemy.inv || enemy.parent) return false;
    const status = enemy.st;
    return avatar || enemy.mag || slowFieldAmount(enemy) > 0 || (status.chillT > 0 && status.chill > 0) ||
      (!enemy.boss && (G.freezeT > 0 || status.freezeT > 0 || status.stunT > 0 || decoyTarget(enemy) || hackerBait(enemy)));
  });
  if (controlled) metrics.controlTime = Math.min(metrics.duration, G.time, metrics.controlTime + dt);
}

function finishBenchmark(reason) {
  const metrics = G.benchmark;
  if (!metrics || metrics.finished) return;
  metrics.finished = true;
  G.state = 'over';
  const { scenario, duration, hits, hpLost, controlTime, openingsUsed, openingsSeen, damage, kills } = metrics;
  const seconds = reason === 'timeout' ? duration : Math.min(duration, G.time);
  window.parent.postMessage({ type: 'iskra:benchmark-finished', result: {
    scenario, reason, seconds, hits, hpLost, controlTime: Math.min(seconds, controlTime), openingsUsed, openingsSeen, damage, kills,
    ...(scenario === 'crossfire' || metrics.interceptions ? { interceptions: metrics.interceptions || 0 } : {}),
  } }, '*');
}
