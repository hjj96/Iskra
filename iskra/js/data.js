'use strict';
/* ===== Игровые данные: модули корпуса, формы, орудия, эволюции, враги, роботы, сектора ===== */

const MAX_WEAPONS = 6;
const WEAPON_MAX_LEVEL = 12;
const OPERATIONS_WEAPON_MAX_LEVEL = 8;
const DEFLECTOR_MIN_COOLDOWN = 1.8;
const RUN_LENGTH = 1200; // 20 минут до финального босса
const ROMAN = ['0', 'I', 'II', 'III', 'IV', 'V'];
const WORKSHOP_BENCHMARKS = [
  { id: 'swarm', name: 'Плотная стая', detail: 'Четыре группы Роя заходят с разных сторон.', duration: 45, seed: 0x8c06a181, sector: 'rust' },
  { id: 'air', name: 'Воздушный налёт', detail: 'Два звена тарелок и дронов. Сбейте ведущих или выдержите заходы.', duration: 45, seed: 0x45ea961b, sector: 'orbit' },
  { id: 'target', name: 'Подвижная цель', detail: 'Прочный броневик движется по овальной траектории.', duration: 40, seed: 0x628c892f, sector: 'rust' },
  { id: 'boss', name: 'Фаза Молота', detail: 'Начните со второй фазы, уйдите от двух таранов и ответьте по приводу.', duration: 55, seed: 0x9733cdd5, sector: 'rust' },
  { id: 'crossfire', name: 'Перекрёстный огонь', detail: 'Отразите иглы стрелков спереди. Следите за вторым углом обстрела.', duration: 30, seed: 0x943de7ad, sector: 'neon' },
];
const MODULE_RARITIES = {
  standard: { name: 'Штатное', color: '#aebdcc' },
  rare: { name: 'Редкое', color: '#63bcff' },
  epic: { name: 'Эпическое', color: '#c4a0ff' },
  legendary: { name: 'Легендарное', color: '#ffd37a' },
};
const MODULE_VARIANTS = {
  cryofield: {
    name: 'Криополе', kind: 'part', part: 'back', branch: 'J', minRank: 3,
    variants: [
      { id: 'wide', rarity: 'rare', name: 'Широкий пояс', gain: 'Радиус поля на 17% больше.', cost: 'Поле действует на 14% меньше.' },
      { id: 'reserve', rarity: 'epic', name: 'Холодный резерв', gain: 'Поле действует на 35% дольше.', cost: 'Радиус на 20% меньше.' },
      { id: 'echo', rarity: 'legendary', name: 'Отголосок', gain: 'Первая заморозка даёт один дополнительный импульс холода внутри поля.', cost: 'Перезарядка поля дольше на 1,25 с.',
        unlock: { ach: 'cryoSerpent', boss: 'serpent', sector: 'cryo', text: 'Победите Змея на Криобазе' } },
    ],
  },
  interrupt: {
    name: 'Прерыватель', kind: 'part', part: 'legs', branch: 'F', minRank: 3,
    variants: [
      { id: 'long-pad', rarity: 'rare', name: 'Длинный упор', gain: 'Импульс достаёт на 18% дальше.', cost: 'Дуга импульса на 20% уже.' },
      { id: 'motor-pause', rarity: 'epic', name: 'Пауза привода', gain: 'Оглушение длится на 45% дольше.', cost: 'Перезарядка на 0,7 с дольше.' },
      { id: 'relay-pad', rarity: 'legendary', name: 'Передача сбоя', gain: 'От первой цели импульс переносится на одну соседнюю машину в радиусе 48 и оглушает её на 0,28 с.', cost: 'Перезарядка на 0,55 с дольше.' },
    ],
  },
  slowfield: {
    name: 'Замедлитель', kind: 'part', part: 'back', branch: 'G', minRank: 3,
    variants: [
      { id: 'wide-rim', rarity: 'rare', name: 'Широкий контур', gain: 'Радиус поля на 20% больше.', cost: 'Поле работает на 15% меньше.' },
      { id: 'delay-line', rarity: 'epic', name: 'Линия задержки', gain: 'Поле работает на 35% дольше.', cost: 'Перезарядка на 0,7 с дольше.' },
      { id: 'afterimage', rarity: 'legendary', name: 'Остаточная метка', gain: 'Поле даёт +10 п.п. к шансу крита по обычным наземным машинам. Метка остаётся на 0,8 с после выхода.', cost: 'Перезарядка на 0,9 с дольше.' },
    ],
  },
  rockets: {
    name: 'Ракетный рой', kind: 'weapon', weapon: 'missiles', minRank: 4,
    variants: [
      { id: 'quick', rarity: 'rare', name: 'Быстрая кассета', gain: 'Интервал между пусками в залпе вдвое короче.', cost: 'Перезарядка дольше на 18%.' },
      { id: 'fan', rarity: 'epic', name: 'Веер', gain: 'Ракеты выбирают группы в разных направлениях.', cost: 'Радиус каждого взрыва на 22% меньше.' },
      { id: 'second', rarity: 'legendary', name: 'Второй заход', gain: 'Часть ракет вылетает после первого попадания, чтобы добить группу в его зоне.', cost: 'Вторая часть залпа требует живых целей в зоне. Перезарядка дольше на 10%.',
        unlock: { ach: 'boss2', boss: 'hive', sector: 'rust', text: 'Победите Улей в Ржавых пустошах' } },
    ],
  },
  turbine: {
    name: 'Монотурбина', kind: 'part', part: 'legs', branch: 'E', minRank: 3,
    variants: [
      { id: 'thrust', rarity: 'rare', name: 'Усиленная тяга', gain: 'Обычная скорость движения на 13% выше.', cost: 'Восстановление заряда рывка длится на 25% дольше.' },
      { id: 'step', rarity: 'epic', name: 'Короткий шаг', gain: 'Время восстановления заряда рывка на 25% меньше.', cost: 'Рывок длится 0,15 с вместо 0,22 с.' },
      { id: 'reverse', rarity: 'legendary', name: 'Реверс', gain: 'В конце рывка импульс отталкивает до пяти наземных машин. Пауза между импульсами 3 с.', cost: 'Обычная скорость движения на 8% ниже.',
        unlock: { ach: 'spillwaySluice', boss: 'sluice', sector: 'spillway', text: 'Победите Полярный затвор на Криобазе' } },
    ],
  },
  hacker: {
    name: 'Хакер', kind: 'part', part: 'head', branch: 'E', minRank: 3,
    variants: [
      { id: 'reach', rarity: 'rare', name: 'Дальний перехват', gain: 'Дальность перехвата на 20% больше.', cost: 'Союзник служит на 20% меньше.' },
      { id: 'armored', rarity: 'epic', name: 'Бронированный канал', gain: 'Прочность союзника на 35% выше.', cost: 'Урон союзника на 20% ниже.' },
      { id: 'false-command', rarity: 'legendary', name: 'Ложный командир', gain: 'Перехваченная машина отвлекает до двух обычных наземных врагов на 1,5 с.', cost: 'Перехват перезаряжается на 1,2 с дольше.',
        unlock: { ach: 'neonReaper', boss: 'reaper', sector: 'neon', text: 'Победите Жнеца в Неоновом мегаполисе' } },
    ],
  },
  stabilizer: {
    name: 'Стабилизатор', kind: 'part', part: 'core', branch: 'E', minRank: 3,
    variants: [
      { id: 'fast-brace', rarity: 'rare', name: 'Быстрая опора', gain: 'Время установки опор на 25% короче.', cost: 'Опоры уменьшают входящий урон на 5 процентных пунктов слабее.' },
      { id: 'deep-brace', rarity: 'epic', name: 'Глубокая опора', gain: 'На установленных опорах течение сдвигает робота на 30% слабее.', cost: 'Установка опор длится на 25% дольше.' },
      { id: 'brace-release', rarity: 'legendary', name: 'Срыв опоры', gain: 'Рывок с установленных опор оставляет зону замедления на 1,5 с. Импульс готов раз в 5 с.', cost: 'Заряд рывка восстанавливается на 15% дольше.',
        unlock: { ach: 'foundryWarden', boss: 'warden', sector: 'foundry', text: 'Победите Стража орбитального реле на Орбитальной станции' } },
    ],
  },
  beltgun: {
    name: 'Ленточный пулемёт', kind: 'weapon', weapon: 'beltgun', minRank: 4,
    variants: [
      { id: 'dense-belt', rarity: 'rare', name: 'Плотная лента', gain: 'Интервал внутри очереди на 25% короче.', cost: 'Перезарядка на 18% дольше.' },
      { id: 'long-box', rarity: 'epic', name: 'Длинная коробка', gain: 'В очереди на два выстрела больше.', cost: 'Перезарядка на 25% дольше.' },
      { id: 'designation', rarity: 'legendary', name: 'Подсветка', gain: 'Последний выстрел очереди помечает уцелевшую цель на 1,2 с. Помеченная машина получает на 15% больше урона.', cost: 'Перезарядка на 0,3 с дольше.',
        unlock: { ach: 'hiveArachna', boss: 'arachna', sector: 'hive', text: 'Победите Паучиху в Сердце Роя' } },
    ],
  },
  spider: {
    name: 'Паучьи лапы', kind: 'part', part: 'legs', branch: 'C', minRank: 3,
    variants: [
      { id: 'grip-feet', rarity: 'rare', name: 'Опорные лапы', stats: { kbRes: 0.30, speed: -0.07 },
        gain: 'Сопротивление отбрасыванию +30 п.п.', cost: 'Бонус к обычной скорости ниже на 7 п.п.' },
      { id: 'spring-legs', rarity: 'epic', name: 'Пружинный ход', stats: { speed: 0.16, maxHp: -12 },
        gain: 'Бонус к обычной скорости выше на 16 п.п.', cost: 'Прочность −12.' },
      { id: 'double-spring', rarity: 'legendary', name: 'Двойная пружина', stats: { dashCharges: 1, dashCd: -0.18 },
        gain: '+1 заряд рывка. С МК-V это дополнительный прыжок.', cost: 'Время восстановления заряда +0,47 с до учёта протокола.' },
    ],
  },
  heavyarms: {
    name: 'Тяжёлые орудия', kind: 'part', part: 'arms', branch: 'A', minRank: 3,
    variants: [
      { id: 'braced-breech', rarity: 'rare', name: 'Силовая вилка', stats: { kb: 0.28, cdr: -0.06 },
        gain: 'Бонус к отбрасыванию выше на 28 п.п.', cost: 'Перезарядка дольше на 6% базового времени.' },
      { id: 'wide-bore', rarity: 'epic', name: 'Широкий калибр', stats: { area: 0.15, speed: -0.06 },
        gain: 'Бонус к площади выше на 15 п.п.', cost: 'Бонус к скорости движения ниже на 6 п.п.' },
      { id: 'siege-feed', rarity: 'legendary', name: 'Осадный затвор', stats: { might: 0.26, cdr: -0.10 },
        gain: 'Бонус к урону выше на 26 п.п.', cost: 'Перезарядка дольше на 10% базового времени.' },
    ],
  },
  multiarms: {
    name: 'Многорук', kind: 'part', part: 'arms', branch: 'C', minRank: 3,
    variants: [
      { id: 'long-array', rarity: 'rare', name: 'Дальний строй', gun: { range: 1.20, speed: 1.2, cd: 1.14 },
        gain: 'Дальность и скорость зарядов мини-пушек на 20% выше.', cost: 'Они перезаряжаются на 14% дольше.' },
      { id: 'rolling-array', rarity: 'epic', name: 'Бегущая очередь', gun: { cd: 0.78, damage: 0.90 },
        gain: 'Мини-пушки перезаряжаются на 22% быстрее.', cost: 'Каждый заряд наносит на 10% меньше урона.' },
      { id: 'through-array', rarity: 'legendary', name: 'Сквозной залп', gun: { pierce: 2, cd: 1.18 },
        gain: 'Каждый заряд проходит сквозь ещё две цели.', cost: 'Мини-пушки перезаряжаются на 18% дольше.' },
    ],
  },
  bastion: {
    name: 'Бастион', kind: 'part', part: 'core', branch: 'A', minRank: 3,
    variants: [
      { id: 'brace-plate', rarity: 'rare', name: 'Ребро жёсткости', stats: { maxHp: 20, speed: -0.07 },
        gain: 'Прочность +20.', cost: 'Бонус к обычной скорости ниже на 7 п.п.' },
      { id: 'shock-mount', rarity: 'epic', name: 'Плавающая броня', stats: { armor: 1, kbRes: 0.45, kb: -0.12 },
        gain: 'Броня +1. Сопротивление отбрасыванию +45 п.п.', cost: 'Бонус к отбрасыванию врагов ниже на 12 п.п.' },
      { id: 'counterplate', rarity: 'legendary', name: 'Ответная плита', stats: { maxHp: -20 }, thorns: 1.7,
        gain: 'Шипы Бастиона наносят на 70% больше урона нападающему.', cost: 'Прочность −20.' },
    ],
  },
  blaster: {
    name: 'Импульсный бластер', kind: 'weapon', weapon: 'blaster', minRank: 4,
    variants: [
      { id: 'quick-rectifier', rarity: 'rare', name: 'Быстрый выпрямитель', scales: { cd: 0.88, dmg: 0.96 },
        gain: 'Бластер готовит следующую очередь на 12% быстрее.', cost: 'Урон каждого попадания ниже на 4%.' },
      { id: 'far-lens', rarity: 'epic', name: 'Дальняя линза', scales: { speed: 1.28, life: 1.12, cd: 1.13, range: 1.20 },
        gain: 'Автоприцел достаёт на 20% дальше, заряд быстрее и дольше летит.', cost: 'Перезарядка дольше на 13%.' },
      { id: 'heavy-kernel', rarity: 'legendary', name: 'Тяжёлое ядро', scales: { dmg: 1.33, size: 1.20, speed: 0.82, cd: 1.10 },
        gain: 'Урон попадания выше на 33%, заряд крупнее на 20%.', cost: 'Заряд летит на 18% медленнее. Перезарядка дольше на 10%.' },
    ],
  },
  arc: {
    name: 'Дуговой разрядник', kind: 'weapon', weapon: 'arc', minRank: 4,
    variants: [
      { id: 'step-contacts', rarity: 'rare', name: 'Частые контакты', scales: { cd: 0.85, dmg: 0.86, big: 0.86, bigCd: 0.85 },
        gain: 'Разряды готовы на 15% быстрее.', cost: 'Прямой урон разрядов ниже на 14%.' },
      { id: 'arc-reserve', rarity: 'epic', name: 'Дуговой накопитель', scales: { cd: 1.20, dmg: 1.25, big: 1.25, bigCd: 1.20 },
        gain: 'Прямой урон разрядов выше на 25%.', cost: 'Перезарядка всех разрядов дольше на 20%.' },
      { id: 'death-cascade', rarity: 'legendary', name: 'Каскад', scales: { dmg: 0.78, big: 0.78 }, effects: { deathCascade: true },
        gain: 'Попадания метят обычные наземные машины на 2,3 с. Гибель помеченной машины запускает до трёх коротких переходов. Новая цепь готова через 1,6 с.',
        cost: 'Прямой урон разрядов ниже на 22%.' },
    ],
  },
  flamer: {
    name: 'Огнемёт', kind: 'weapon', weapon: 'flamer', minRank: 4,
    variants: [
      { id: 'nozzle-lips', rarity: 'rare', name: 'Узкое сопло', scales: { cone: 0.80, width: 0.80, dmg: 1.12 },
        gain: 'Прямое попадание наносит на 12% больше урона.', cost: 'Струя на 20% уже.' },
      { id: 'hot-reserve', rarity: 'epic', name: 'Тепловой запас', scales: { burn: 1.33, dmg: 0.84 },
        gain: 'Противник получает на 33% больше урона от горения.', cost: 'Прямой урон струи ниже на 16%.' },
      { id: 'rear-dump', rarity: 'legendary', name: 'Теплосброс', scales: { dmg: 0.84 }, effects: { heatDump: true },
        gain: 'После 245 единиц пути и остановки выпускает один жаровой веер по врагам сзади. Цели отбрасываются и загораются.',
        cost: 'Прямой урон струи ниже на 16%.' },
    ],
  },
  trigon: {
    name: 'Лазерный треугольник', kind: 'weapon', weapon: 'trigon', minRank: 4,
    variants: [
      { id: 'light-guide', rarity: 'rare', name: 'Лёгкая направляющая', scales: { speed: 1.20, dmg: 0.85 },
        gain: 'Рамка летит на 20% быстрее на вылете.', cost: 'Урон каждого попадания ниже на 15%.' },
      { id: 'wide-optics', rarity: 'epic', name: 'Широкая оптика', scales: { area: 1.44, range: 0.85 },
        gain: 'Радиус попадания рамки на 20% больше на обоих проходах.', cost: 'Дальность вылета меньше на 15%.' },
      { id: 'return-bus', rarity: 'legendary', name: 'Обратная шина', effects: { outboundScale: 0.68, returnScale: 1.35 },
        gain: 'Урон рамки на возврате выше на 35%.', cost: 'Урон на вылете и на вираже ниже на 32%.' },
    ],
  },
  grenadeLauncher: {
    name: 'Гранатомёт', kind: 'weapon', weapon: 'grenadeLauncher', minRank: 4,
    variants: [
      { id: 'light-shell', rarity: 'rare', name: 'Лёгкая гильза', scales: { flight: 0.78, blast: 0.84, focus: 0.84 },
        gain: 'Время до падения гранаты на 22% короче.', cost: 'Радиусы взрыва и точного попадания меньше на 16%.' },
      { id: 'wide-skirt', rarity: 'epic', name: 'Разлётная юбка', scales: { blast: 1.22, focus: 1.22, range: 0.80 },
        gain: 'Радиусы взрыва и точного попадания на 22% больше.', cost: 'Дальность броска меньше на 20%.' },
      { id: 'kick-ring', rarity: 'legendary', name: 'Отбойное кольцо', scales: { dmg: 0.85 }, effects: { centerPush: 180 },
        gain: 'Рядовые машины внутри половины радиуса получают усиленный толчок от центра взрыва.', cost: 'Урон каждой гранаты ниже на 15%.' },
    ],
  },
  cryo: {
    name: 'Криолуч', kind: 'weapon', weapon: 'cryo', minRank: 4,
    variants: [
      { id: 'narrow-optic', rarity: 'rare', name: 'Узкая оптика', scales: { range: 1.18, width: 0.82 },
        gain: 'Дальность луча выше на 18%.', cost: 'Луч на 18% уже.' },
      { id: 'fast-charge', rarity: 'epic', name: 'Быстрая накачка', scales: { frost: 1.25, dur: 0.78 },
        gain: 'Каждое попадание луча накапливает на 25% больше холода.', cost: 'Непрерывная подача луча короче на 22%.' },
      { id: 'frost-latch', rarity: 'legendary', name: 'Криозатвор', scales: { freeze: 1.35, dmg: 0.76 },
        gain: 'Полная заморозка держится на 35% дольше.', cost: 'Урон луча ниже на 24%.' },
    ],
  },
};

const PART_VARIANT_GROUPS = new Map(), WEAPON_VARIANT_GROUPS = new Map();
for (const [id, group] of Object.entries(MODULE_VARIANTS)) {
  if (group.kind === 'part') PART_VARIANT_GROUPS.set(group.part + ':' + group.branch, id);
  else WEAPON_VARIANT_GROUPS.set(group.weapon, id);
}
function partVariantGroup(part, branch) {
  return PART_VARIANT_GROUPS.get(part + ':' + branch) || null;
}
function weaponVariantGroup(id) {
  const base = Object.hasOwn(EVOS, id) ? EVOS[id].from : id;
  return WEAPON_VARIANT_GROUPS.get(base) || null;
}
function moduleVariant(group, id) { return MODULE_VARIANTS[group]?.variants?.find(v => v.id === id) || null; }
const CHASSIS_FINISH_COLORS = {
  tank: '#c6aa7b', rocket: '#4b88da', snake: '#76a845',
  fire: '#cc514c', pulse: '#9b78e0', speed: '#e7bd47',
};
function partVariantRecord(part, rank, branch, variant, finish) {
  const record = { rank, branch };
  const group = partVariantGroup(part, branch);
  if (moduleVariant(group, variant) && rank >= MODULE_VARIANTS[group].minRank) record.variant = variant;
  if (typeof finish === 'string' && Object.hasOwn(CHASSIS_FINISH_COLORS, finish)) record.finish = finish;
  return record;
}

const RADIATOR_STAGES = [
  { distance: 315, radius: 76, damage: 32, push: 90, targets: 6 },
  { distance: 280, radius: 90, damage: 44, push: 125, targets: 8 },
  { distance: 250, radius: 104, damage: 56, push: 165, targets: 10, burn: 4 },
];
const RADIATOR_HALF_ANGLE = Math.PI / 4;
const STABILIZER_STAGES = [
  { settle: 0.68, damageScale: 0.82, currentScale: 0.50 },
  { settle: 0.50, damageScale: 0.78, currentScale: 0.38 },
  { settle: 0.42, damageScale: 0.74, currentScale: 0.28 },
];
const STABILIZER_FAST_STAGES = STABILIZER_STAGES.map(stage => ({
  ...stage, settle: stage.settle * 0.75, damageScale: stage.damageScale + 0.05,
}));
const STABILIZER_DEEP_STAGES = STABILIZER_STAGES.map(stage => ({
  ...stage, settle: stage.settle * 1.25, currentScale: stage.currentScale * 0.70,
}));
const STABILIZER_PATCH = { radius: 56, duration: 1.5, slow: 0.25, cooldown: 5, color: '#7ee9e2' };
function stabilizerStage({ rank, variant }) {
  const stages = variant === 'fast-brace' ? STABILIZER_FAST_STAGES
    : variant === 'deep-brace' ? STABILIZER_DEEP_STAGES : STABILIZER_STAGES;
  return stages[rank - 3];
}
const HACKER_STAGES = [
  { count: 1, range: 156, captureHp: 35, captureShare: 0.15, cooldown: 5.4, life: 6.1, scale: 1, hp: 30, strike: 7 },
  { count: 2, range: 174, captureHp: 52, captureShare: 0.18, cooldown: 4.2, life: 8.65, scale: 1.18, hp: 46, strike: 8 },
  { count: 3, range: 188, captureHp: 70, captureShare: 0.22, cooldown: 3.6, life: 11.2, scale: 1.34, hp: 66, strike: 9, blastRadius: 64, blastDamage: 20, blastLead: 0.55 },
];
const HACKER_COMMAND = { radius: 70, duration: 1.5, maxTargets: 2, delay: 1.2 };
const HACKER_CAPTURE_MAX_SCALE = 1.6;
const HACKER_FROZEN_CAPTURE_SCALE = 1.30;
const SLOW_FIELD_COLOR = '#c49cff';
const SLOW_FIELD_STRENGTH = 0.25;
const SLOW_FIELD_STAGES = [
  { radius: 66, life: 1.35, cooldown: 5.4 },
  { radius: 82, life: 1.7, cooldown: 5.2 },
  { radius: 96, life: 2, cooldown: 5, crit: 0.10, armTime: 0.22 },
];
const INTERRUPT_COLOR = '#ffd394';
const MINE_LAYER_COLOR = '#e5bd80';
const MINE_TOTAL_LIMIT = 30;
const MINE_LAYER_RELAY_DELAY = 0.18;
const MINE_LAYER_STAGES = [
  { distance: 150, arm: 0.50, cap: 4, trigger: 22, radius: 38, damage: 19, life: 23 },
  { distance: 130, arm: 0.46, cap: 5, trigger: 23, radius: 42, damage: 24, life: 26 },
  { distance: 115, arm: 0.42, cap: 6, trigger: 24, radius: 46, damage: 30, life: 28, relay: 132 },
];
const GRENADE_COLOR = '#ffe09a';
const GRENADE_SECOND_DELAY = 0.29;
const GRENADE_STAGES = [
  { range: 250, radius: 46, damage: 24, flight: 0.62, cooldown: 4.4 },
  { range: 270, radius: 56, damage: 31, flight: 0.62, cooldown: 4.2 },
  { range: 280, radius: 56, damage: 34, flight: 0.62, cooldown: 4.2, follow: true },
];
const CRYO_AUX_START = 0.42;
const CRYO_AUX_TIME = 0.34;
const CRYO_FORK_COLORS = ['#7df1ff', '#a8bdff'];
function cryoAuxPose(age) {
  const end = CRYO_AUX_START + CRYO_AUX_TIME;
  return ease.outCubic(seg(age, CRYO_AUX_START - 0.12, CRYO_AUX_START)) *
    (1 - ease.inOutCubic(seg(age, end, end + 0.13)));
}
const CRYO_FIELD_COLOR = '#95e8ff';
const CRYO_FIELD_TICK = 0.20;
const CRYO_FIELD_STAGES = [
  { radius: 66, life: 2.60, cooldown: 6.8, frost: 13, slow: 0.28, freeze: 1.25 },
  { radius: 80, life: 2.90, cooldown: 6.4, frost: 14, slow: 0.34, freeze: 1.40 },
  { radius: 86, life: 3.20, cooldown: 6.2, frost: 16, slow: 0.39, freeze: 1.55 },
];
const INTERRUPT_COOLDOWN = 2.7;
const INTERRUPT_TARGET_COOLDOWN = 3;
const INTERRUPT_RELAY = { radius: 48, stun: 0.28 };
const INTERRUPT_STAGES = [
  { radius: 58, half: 0.75, count: 1, stun: 0.32 },
  { radius: 72, half: 1, count: 3, stun: 0.45 },
  { radius: 76, half: 1.075, count: 3, stun: 0.5, dashRadius: 90, dashHalf: 1.2 },
];
const SHOVE_COLOR = '#baf4fc';
const SHOVE_COOLDOWN = 3;
const SHOVE_STAGES = [
  { radius: 68, half: 0.58, count: 3, impulse: 290 },
  { radius: 82, half: 0.78, count: 4, impulse: 405 },
  { radius: 86, half: 0.85, count: 4, impulse: 455, transfer: 210, transferWindow: 0.34 },
];
const DECOY_COLOR = '#f1afcc';
const DECOY_LAND_TIME = 0.20;
const DECOY_WARNING_TIME = 0.55;
const DECOY_COOLDOWN = 7.8;
const DECOY_STAGES = [
  { count: 4, radius: 125, body: 10, hp: 24, life: 2, blast: 60, damage: 18 },
  { count: 6, radius: 142, body: 12, hp: 42, life: 2.3, blast: 69, damage: 24 },
  { count: 8, radius: 158, body: 14, hp: 60, life: 2.5, blast: 78, damage: 30 },
];
const CASCADE_COLOR = '#cce98b';
const CASCADE_JUMP_DELAY = 0.10;
const CASCADE_FALLOFF = 0.60;
const CASCADE_STAGES = [
  { marks: 1, maxTargets: 2, depth: 1, range: 176, jump: 100, life: 3.6, cooldown: 5.4, damage: 32 },
  { marks: 2, maxTargets: 5, depth: 2, range: 196, jump: 110, life: 4.2, cooldown: 5.4, damage: 36 },
  { marks: 2, maxTargets: 5, depth: 2, range: 220, jump: 120, life: 4.6, cooldown: 5.2, damage: 40, blast: 64, blastDamage: 12 },
];
/* ---------- Модули корпуса (трансформация) ---------- */
// Ранги 1–2 общие, на 3-м ранге модуль ветвится. Ранги 3–5 развивают выбранную ветку.
const PART_ORDER = ['core', 'legs', 'arms', 'head', 'back'];
const PARTS = {
  core: {
    name: 'Ядро', code: 'ЯД', color: '#ff5d73', role: 'Живучесть',
    ranks: [
      { name: 'Укреплённый каркас', d: '+20 прочности, +1 броня', st: { maxHp: 20, armor: 1 } },
      { name: 'Термоядерная ячейка', d: '+20 прочности, регенерация +0,5/с', st: { maxHp: 20, regen: 0.5 } },
    ],
    branches: {
      A: { name: 'Бастион', tag: 'Тяжёлая броня', color: '#ffb43d', ranks: [
        { name: 'Бастион', d: '+30 прочности, +2 брони. Шипы: обидчик получает урон', st: { maxHp: 30, armor: 2 } },
        { name: 'Зеркальная броня', d: '+30 прочности, +1 броня. Шипы ×2, 12% шанс поглотить удар', st: { maxHp: 30, armor: 1 } },
        { name: 'Цитадель', d: '+50 прочности, +2 брони. При получении урона даёт ударную волну не чаще раза в 0,8 с', st: { maxHp: 50, armor: 2 } },
      ] },
      B: { name: 'Феникс', tag: 'Энергоядро', color: '#ff6a2b', ranks: [
        { name: 'Реактор «Феникс»', d: 'Регенерация +1/с. Энергощит поглощает удар (перезарядка 12 с)', st: { regen: 1, maxHp: 10 } },
        { name: 'Сверхновая', d: 'Регенерация +0,5/с. Щит восстанавливается за 8 с, при пробое — взрыв', st: { regen: 0.5, maxHp: 10 } },
        { name: 'Вечный двигатель', d: 'Регенерация +1/с. Раз за забег — воскрешение с огненным взрывом', st: { regen: 1, maxHp: 20 } },
      ] },
    },
  },
  legs: {
    name: 'Шасси', code: 'ШС', color: '#5dff9b', role: 'Мобильность',
    ranks: [
      { name: 'Сервоприводы', d: 'Скорость +10%', st: { speed: 0.1 } },
      { name: 'Амортизаторы', d: 'Скорость +6%, перезарядка рывка −20%', st: { speed: 0.06, dashCd: 0.2 } },
    ],
    branches: {
      A: { name: 'Гусеницы', tag: 'Давление', color: '#ffd23f', ranks: [
        { name: 'Гусеничная база', d: 'Давите врагов на ходу. Отбрасывание по вам −80%, +15 прочности', st: { kbRes: 0.8, maxHp: 15 } },
        { name: 'Бронеюбка', d: 'Урон давления ×2, броня +1', st: { armor: 1 } },
        { name: 'Таран', d: 'Рывок становится таранным ударом: урон и оглушение по пути', st: { speed: 0.05 } },
      ] },
      B: { name: 'Дюзы', tag: 'Реактивный ход', color: '#3fe0ff', ranks: [
        { name: 'Реактивные дюзы', d: 'Скорость +12%, 2 заряда рывка, за рывком тянется пламя', st: { speed: 0.12, dashCharges: 1 } },
        { name: 'Форсаж', d: 'Скорость +8%, перезарядка рывка −20%, пламя жарче', st: { speed: 0.08, dashCd: 0.2 } },
        { name: 'Фазовый скачок', d: 'Рывок — телепорт со взрывами в начале и конце. 3 заряда', st: { speed: 0.05, dashCharges: 1 } },
      ] },
      C: { name: 'Паучьи лапы', tag: 'Арахнид', color: '#c6ff3d', ranks: [
        { name: 'Паучьи лапы', d: 'Шесть лап: паутина, лёд и кислота не замедляют. Скорость +8%, +10 прочности', st: { speed: 0.08, maxHp: 10 } },
        { name: 'Жала', d: 'Концы лап жалят ближайших врагов: урон и коррозия до трёх целей каждые 0,5 с', st: { speed: 0.04 } },
        { name: 'Прыжок паука', d: 'Рывок — прыжок по дуге: при приземлении ударная волна и паутина, вязнущий в ней Рой замедлен', st: { speed: 0.04, dashCharges: 1 } },
      ] },
    },
  },
  arms: {
    name: 'Манипуляторы', code: 'МН', color: '#ffb43d', role: 'Огневая мощь',
    ranks: [
      { name: 'Усиленные приводы', d: 'Урон +10%', st: { might: 0.1 } },
      { name: 'Стабилизаторы', d: 'Урон +8%, скорость снарядов +15%', st: { might: 0.08, projSpd: 0.15 } },
    ],
    branches: {
      A: { name: 'Тяжёлые орудия', tag: 'Калибр', color: '#ff8a3d', ranks: [
        { name: 'Тяжёлые орудия', d: 'Урон +18%, площадь +12%, отбрасывание +50%', st: { might: 0.18, area: 0.12, kb: 0.5 } },
        { name: 'Двойной калибр', d: 'Урон +15%, площадь +12%', st: { might: 0.15, area: 0.12 } },
        { name: 'Осадный режим', d: 'Урон +20%. После 0,7 с без движения итоговый урон дополнительно выше на 35%', st: { might: 0.2 } },
      ] },
      B: { name: 'Скорострельные', tag: 'Темп', color: '#ffe66b', ranks: [
        { name: 'Гатлинги', d: 'Перезарядка −10%. +1 заряд у орудий с изменяемым размером залпа', st: { cdr: 0.1, amount: 1 } },
        { name: 'Ленточная подача', d: 'Перезарядка −8%, скорость снарядов +15%', st: { cdr: 0.08, projSpd: 0.15 } },
        { name: 'Шквал', d: 'Перезарядка −8%. Ещё +1 заряд у орудий с изменяемым размером залпа', st: { cdr: 0.08, amount: 1 } },
      ] },
      C: { name: 'Многорук', tag: 'Мини-пушки', color: '#46e3ff', ranks: [
        { name: 'Многорук', d: 'Две лёгкие руки за плечами сами наводят мини-пушки. Всего четыре руки. Урон +6%', st: { might: 0.06 } },
        { name: 'Гидра', d: 'Ещё две руки с мини-пушками выходят у талии. Всего шесть рук. Перезарядка −5%', st: { cdr: 0.05 } },
        { name: 'Сторукий', d: 'На верхних кистях спаренные мини-пушки. Шесть стволов бьют чаще и пробивают насквозь', st: { might: 0.08 } },
      ] },
    },
  },
  head: {
    name: 'Сенсоры', code: 'СН', color: '#b38bff', role: 'Точность и добыча',
    ranks: [
      { name: 'Оптика', d: 'Радиус сбора +30%', st: { magnet: 0.3 } },
      { name: 'Анализатор', d: 'Шанс крита +5%, опыт +8%', st: { crit: 0.05, growth: 0.08 } },
    ],
    branches: {
      A: { name: 'Тактический ИИ', tag: 'Криты', color: '#ff4d5e', ranks: [
        { name: 'Тактический ИИ', d: 'Шанс крита +10%, критический урон +40%', st: { crit: 0.1, critDmg: 0.4 } },
        { name: 'Целеуказатель', d: 'Крит +8%. Криты помечают цель: +15% урона по ней', st: { crit: 0.08 } },
        { name: 'Предиктор', d: 'Шанс крита +7 п.п., множитель крита +0,60. Итоговый урон крита выше ещё на 15%. Криты бьют цепной молнией', st: { crit: 0.07, critDmg: 0.6 } },
      ] },
      B: { name: 'Глубокий радар', tag: 'Ресурсы', color: '#5dff9b', ranks: [
        { name: 'Глубокий радар', d: 'Радиус сбора +50%, опыт +12%, удача +15%', st: { magnet: 0.5, growth: 0.12, luck: 0.15 } },
        { name: 'Сканер поля', d: 'Опыт +10%, удача +15%. Каждые 40 с — импульс, стягивающий кристаллы', st: { growth: 0.1, luck: 0.15 } },
        { name: 'Всевидящее око', d: 'Опыт +15%, лом +50%. Контейнеры дают доп. награду', st: { growth: 0.15, greed: 0.5, luck: 0.1 } },
      ] },
    },
  },
  back: {
    name: 'Генератор', code: 'ГН', color: '#3fe0ff', role: 'Энергия',
    ranks: [
      { name: 'Охладитель', d: 'Перезарядка −8%', st: { cdr: 0.08 } },
      { name: 'Конденсатор', d: 'Длительность +15%, заряд овердрайва +15%', st: { duration: 0.15, odRate: 0.15 } },
    ],
    branches: {
      A: { name: 'Импульсные кассеты', tag: 'Залп', color: '#ff4f9a', ranks: [
        { name: 'Импульсные кассеты', d: 'Две кассеты выпускают по одному самонаводящемуся заряду. Перезарядка −8%', st: { cdr: 0.08 } },
        { name: 'Двойная ячейка', d: 'В каждой кассете по две ячейки, в залпе четыре заряда. Перезарядка −6%', st: { cdr: 0.06 } },
        { name: 'Батарея залпа', d: 'Три ячейки на каждом борту дают шесть усиленных зарядов. Перезарядка −6%, заряд овердрайва +30%', st: { cdr: 0.06, odRate: 0.3 } },
      ] },
      B: { name: 'Гало-генератор', tag: 'Аура', color: '#9dffcf', ranks: [
        { name: 'Гало-генератор', d: 'Длительность +15%, площадь +10%. Жгучее кольцо вокруг корпуса', st: { duration: 0.15, area: 0.1 } },
        { name: 'Гироскоп', d: 'Длительность +10%, овердрайв длится на 3 с дольше, кольцо мощнее', st: { duration: 0.1, odDur: 3 } },
        { name: 'Сингулярность', d: 'Площадь +15%. Запуск овердрайва рождает гравитационный взрыв', st: { area: 0.15 } },
      ] },
      C: { name: 'Маневровые репульсоры', tag: 'Полёт', color: '#ffd36b', ranks: [
        { name: 'Маневровые репульсоры', d: 'Парение защищает от кислоты, огня и паутины на полу. Скорость +10%', st: { speed: 0.1 } },
        { name: 'Вектор тяги', d: 'При рывке диски меняют наклон. Удар повреждает и отбрасывает врагов на пути', st: { dashCd: 0.15 } },
        { name: 'Импульс тяги', d: 'Диски выпускают волну, которая ранит и отбрасывает Рой. Заряд занимает 2,5 с на ходу или 5 с в покое', st: { speed: 0.05, area: 0.1 } },
      ] },
      F: { name: 'Теплосброс', tag: 'Против окружения', color: '#ffad57',
        unlock: { ach: 'foundryWarden', text: 'Победите Стража орбитального реле на Орбитальной станции' }, ranks: [
          { name: 'Сброс тепла', d: 'Заряжается от пройденного пути. При остановке выпускает веер назад, если там есть цель', st: {} },
          { name: 'Двойной канал', d: 'Набирает заряд быстрее. Веер длиннее и сильнее отбрасывает Рой', st: {} },
          { name: 'Раскрытие створок', d: 'Веер достигает дальше и поджигает цели. По замороженным машинам срабатывает Термошок', st: {} },
        ] },
      G: { name: 'Замедлитель', tag: 'Контроль прохода', color: SLOW_FIELD_COLOR, ranks: [
        { name: 'Тормозное поле', d: 'Рядом с наземным Роем оставляет под роботом поле на 1,35 с. Скорость врагов внутри −25%, у боссов −12,5%', st: {} },
        { name: 'Две пластины', d: 'Радиус поля больше, длительность 1,7 с. Перезарядка 5,2 с', st: {} },
        { name: 'Поле озлобления', d: 'Поле держится 2 с. После раскрытия шанс критического попадания по отмеченным машинам выше на 10 п.п.', st: {} },
      ] },
      H: { name: 'Взрывная приманка', tag: 'Отвлечение', color: DECOY_COLOR, ranks: [
        { name: 'Одна кассета', d: 'Рядом с группой Роя сбрасывает приманку на 2 с. Отвлекает до четырёх наземных машин и взрывается после сигнала', st: {} },
        { name: 'Широкая опора', d: 'Прочность приманки 42. Она отвлекает до шести машин и действует до 2,3 с', st: {} },
        { name: 'Двойной сигнал', d: 'Приманка прочнее. Последний сигнал обновляет цели, до восьми машин. Увеличенный взрыв', st: {} },
      ] },
    },
  },
};
// Migrate retired back modules without losing their rank in saved blueprints.
function currentPartBranch(part, branch) {
  return part === 'back' && (branch === 'D' || branch === 'E') ? 'B' : branch;
}
function partRankDef(part, rank, branch) {
  const P = PARTS[part];
  if (rank <= 0) return null;
  if (rank <= 2) return P.ranks[rank - 1];
  return P.branches[currentPartBranch(part, branch)].ranks[rank - 3];
}

// Profile of a guided charge, seen along its flight path in battle and in the workshop.
const PULSE_BOLT_OUTLINE = [[-4.5,-1.7],[2.2,-1.7],[4.5,-.85],[4.5,.85],[2.2,1.7],[-4.5,1.7]];

const FORMS = [
  { name: 'Прототип', code: 'I', at: 0, scale: 1.0, st: {} },
  { name: 'Боевая единица', code: 'II', at: 4, scale: 1.07, st: { might: 0.05, maxHp: 10 }, d: 'Урон +5%, прочность +10' },
  { name: 'Штурмовик', code: 'III', at: 9, scale: 1.14, st: { might: 0.1, maxHp: 25, speed: 0.04 }, d: 'Урон +10%, прочность +25, скорость +4%' },
  { name: 'Колосс', code: 'IV', at: 15, scale: 1.22, st: { might: 0.18, maxHp: 45, armor: 1, speed: 0.04 }, d: 'Урон +18%, прочность +45, броня +1' },
  { name: 'Ω-Аватар', code: 'Ω', at: 22, scale: 1.3, st: { might: 0.3, maxHp: 70, armor: 2, cdr: 0.06, speed: 0.06 }, d: 'Урон +30%, прочность +70, броня +2, перезарядка −6%' },
];

/* ---------- Орудия ---------- */
const WEAPONS = {
  blaster: {
    name: 'Импульсный бластер', color: '#46e3ff', part: 'arms', evo: 'annihilator',
    desc: 'Очередь энергетических импульсов по ближайшим целям.',
    base: { dmg: 10, cd: 0.95, amount: 1, range: 560, speed: 470, pierce: 1, size: 5, life: 1.3 },
    levels: [
      { d: '+1 импульс в очереди', amount: 1 },
      { d: 'Урон +5', dmg: 5 },
      { d: '+1 импульс, пробивание +1', amount: 1, pierce: 1 },
      { d: 'Урон +5, перезарядка −0,1 с', dmg: 5, cd: -0.1 },
      { d: '+1 импульс в очереди', amount: 1 },
      { d: 'Пробивание +1, урон +6', pierce: 1, dmg: 6 },
      { d: 'Урон +8, перезарядка −0,15 с', dmg: 8, cd: -0.15 },
    ],
  },
  drones: {
    name: 'Орбитальные дроны', color: '#7dffb0', part: 'back', evo: 'halo',
    desc: 'Боевые дроны кружат вокруг корпуса и таранят врагов.',
    base: { dmg: 9, amount: 2, orbit: 64, rot: 2.6, icd: 0.45, size: 8, kb: 70, area: 1 },
    levels: [
      { d: '+1 дрон', amount: 1 },
      { d: 'Урон +5', dmg: 5 },
      { d: '+1 дрон, орбита шире', amount: 1, area: 0.12 },
      { d: 'Скорость вращения +30%', rot: 0.8 },
      { d: '+1 дрон', amount: 1 },
      { d: 'Урон +6', dmg: 6 },
      { d: '+1 дрон, орбита шире', amount: 1, area: 0.15 },
    ],
  },
  arc: {
    name: 'Дуговой разрядник', color: '#c9a6ff', part: 'head', evo: 'stormdome',
    desc: 'Разряд перескакивает между врагами. Может оглушить.',
    base: { dmg: 13, cd: 1.15, chains: 3, range: 115, amount: 1, stun: 0.12, reach: 380 },
    levels: [
      { d: '+2 перескока', chains: 2 },
      { d: 'Урон +5', dmg: 5 },
      { d: '+1 разряд', amount: 1 },
      { d: 'Перезарядка −0,15 с', cd: -0.15 },
      { d: '+2 перескока, дальность +25', chains: 2, range: 25 },
      { d: 'Урон +6', dmg: 6 },
      { d: '+1 разряд, шанс оглушения +15%', amount: 1, stun: 0.15 },
    ],
  },
  missiles: {
    name: 'Ракетный рой', color: '#ff9a3d', part: 'head', evo: 'carpet',
    desc: 'Самонаводящиеся ракеты со взрывом по площади.',
    base: { dmg: 16, cd: 2.1, amount: 2, area: 1, blast: 42, speed: 240, turn: 4.2, life: 3.2 },
    levels: [
      { d: '+1 ракета', amount: 1 },
      { d: 'Радиус взрыва +20%', area: 0.2 },
      { d: 'Урон +6', dmg: 6 },
      { d: '+1 ракета', amount: 1 },
      { d: 'Перезарядка −0,3 с', cd: -0.3 },
      { d: 'Радиус +20%, урон +6', area: 0.2, dmg: 6 },
      { d: '+2 ракеты', amount: 2 },
    ],
  },
  flamer: {
    name: 'Огнемёт', color: '#ff6a2b', part: 'back', evo: 'supernova',
    desc: 'Струя плазменного огня. Поджигает всё на пути.',
    base: { dmg: 4, cd: 2.6, dur: 1.2, cone: 0.6, range: 1, burn: 3, amount: 1, rate: 38, area: 1 },
    levels: [
      { d: 'Дальность +20%', range: 0.2 },
      { d: 'Урон +2, горение +2', dmg: 2, burn: 2 },
      { d: 'Длительность струи +0,4 с', dur: 0.4 },
      { d: 'Конус шире, площадь +20%', cone: 0.25, area: 0.2 },
      { d: 'Перезарядка −0,4 с', cd: -0.4 },
      { d: 'Урон +2, горение +3', dmg: 2, burn: 3 },
      { d: 'Второе сопло — назад', amount: 1 },
    ],
  },
  mines: {
    name: 'Сейсмомины', color: '#ffe066', part: 'legs', evo: 'cluster',
    desc: 'Мины остаются позади и взрываются при приближении врага.',
    base: { dmg: 28, cd: 1.6, amount: 1, blast: 55, area: 1, max: 6, arm: 0.5, trig: 30, life: 12, stun: 0 },
    levels: [
      { d: 'Лимит мин +2', max: 2 },
      { d: 'Урон +8', dmg: 8 },
      { d: 'Радиус взрыва +20%', area: 0.2 },
      { d: 'Перезарядка −0,3 с', cd: -0.3 },
      { d: '+1 мина за раз', amount: 1 },
      { d: 'Урон +10', dmg: 10 },
      { d: 'Радиус +20%, взрыв оглушает', area: 0.2, stun: 0.5 },
    ],
  },
  gravity: {
    name: 'Гравитон', color: '#a77bff', part: 'core', evo: 'horizon',
    desc: 'Сингулярность стягивает врагов в точку и перемалывает.',
    base: { dmg: 5, cd: 4.6, dur: 2.5, radius: 95, area: 1, pull: 140, amount: 1, collapse: 0, tick: 0.25 },
    levels: [
      { d: 'Площадь +20%', area: 0.2 },
      { d: 'Урон +3', dmg: 3 },
      { d: 'Длительность +1 с', dur: 1 },
      { d: '+1 сингулярность', amount: 1 },
      { d: 'Площадь +20%, притяжение сильнее', area: 0.2, pull: 40 },
      { d: 'Урон +4', dmg: 4 },
      { d: 'Схлопывание: взрыв 60 урона', collapse: 60 },
    ],
  },
  cryo: {
    name: 'Криолуч', color: '#8fe8ff', part: 'arms', evo: 'zero',
    desc: 'Непрерывный луч накапливает холод вдоль линии. У каждого прохода одна полная заморозка на цель.',
    base: { dmg: 3, cd: 3.2, dur: 1.8, range: 300, width: 9, slow: 0.35, frost: 11, freeze: 1.5 },
    levels: [
      { d: 'Урон +1,5', dmg: 1.5 },
      { d: 'Длительность луча +0,6 с', dur: 0.6 },
      { d: 'Дальность +60, накопление холода +1', range: 60, frost: 1 },
      { d: 'Замедление сильнее на 5 п.п.', slow: 0.05 },
      { d: 'Урон +2', dmg: 2 },
      { d: 'Широкая линза, накопление холода +2, перезарядка −0,6 с', width: 10, frost: 2, cd: -0.6 },
      { d: 'Заморозка длится на 0,7 с дольше', freeze: 0.7 },
    ],
  },
  rail: {
    name: 'Рельсотрон', color: '#eaf6ff', part: 'back', evo: 'lance',
    desc: 'Мгновенный сверхзвуковой выстрел, пробивающий всё насквозь.',
    base: { dmg: 55, cd: 3.0, width: 12, length: 950, amount: 1, kb: 90, stun: 0 },
    levels: [
      { d: 'Урон +20', dmg: 20 },
      { d: 'Перезарядка −0,4 с', cd: -0.4 },
      { d: '+1 выстрел', amount: 1 },
      { d: 'Ширина луча +50%', width: 6 },
      { d: 'Урон +25', dmg: 25 },
      { d: 'Перезарядка −0,4 с', cd: -0.4 },
      { d: '+1 выстрел, попадание оглушает', amount: 1, stun: 0.5 },
    ],
  },
  saw: {
    name: 'Пила-диск', color: '#ffcf8a', part: 'legs', evo: 'sawmill',
    desc: 'Диск рикошетит от врага к врагу.',
    base: { dmg: 14, cd: 1.8, bounces: 3, speed: 360, size: 10, amount: 1, area: 1, corrode: 0 },
    levels: [
      { d: '+2 рикошета', bounces: 2 },
      { d: 'Урон +5', dmg: 5 },
      { d: '+1 диск', amount: 1 },
      { d: 'Размер +20%', area: 0.2 },
      { d: '+2 рикошета, скорость +20%', bounces: 2, speed: 70 },
      { d: 'Урон +6', dmg: 6 },
      { d: '+1 диск, порезы вызывают коррозию', amount: 1, corrode: 0.15 },
    ],
  },
  trigon: {
    name: 'Лазерный треугольник', color: '#a5f7ea', part: 'legs', evo: 'triad',
    desc: 'Световая рамка бьёт на вылете и на обратной дуге. Двигайтесь, чтобы провести её обратно через другую группу.',
    base: { dmg: 16, cd: 2.2, range: 190, speed: 335, area: 1 },
    levels: [
      { d: 'Урон +4', dmg: 4 },
      { d: 'Скорость рамки +35', speed: 35 },
      { d: 'Рамка крупнее, разворот шире, дальность +24', range: 24 },
      { d: 'Урон +7, перезарядка −0,15 с', dmg: 7, cd: -0.15 },
      { d: 'Скорость рамки +35', speed: 35 },
      { d: 'Широкий разворот, рамка крупнее, дальность +20', range: 20 },
      { d: 'Урон +7, перезарядка −0,1 с', dmg: 7, cd: -0.1 },
    ],
  },
  beltgun: {
    name: 'Ленточный пулемёт', color: '#ffc684', part: 'arms', evo: 'crossbelt',
    desc: 'Ведёт очередь в узком секторе. При смене кассеты огонь прерывается, затем орудие выбирает новое направление.',
    base: { dmg: 6, cd: 1.60, rounds: 4, interval: 0.085, range: 240, speed: 760 },
    levels: [
      { d: 'Урон +1', dmg: 1 },
      { d: 'Скорость трассеров +36', speed: 36 },
      { d: 'Шесть выстрелов, урон +1 и дальность +18. Смена ленты быстрее на 0,15 с', rounds: 2, dmg: 1, range: 18, cd: -0.15, interval: -0.005 },
      { d: 'Урон +1', dmg: 1 },
      { d: 'Скорость трассеров +36', speed: 36 },
      { d: 'Два ствола и восемь выстрелов, урон +1 и дальность +16. Смена ленты быстрее на 0,15 с', rounds: 2, dmg: 1, range: 16, cd: -0.15, interval: -0.005 },
      { d: 'Урон +1', dmg: 1 },
    ],
  },
  cannon: {
    name: 'Осадная пушка', color: '#ff9a72', part: 'arms', evo: 'twinchamber',
    desc: 'После короткой наводки выпускает тяжёлый снаряд. С уровня 4 пробивает две цели, с уровня 7 взрывается при первом попадании.',
    base: { dmg: 56, cd: 2.85, range: 280, speed: 460, windup: 0.20, pierce: 1, blast: 0, blastDmg: 0 },
    levels: [
      { d: 'Урон +8', dmg: 8 },
      { d: 'Скорость снаряда +20', speed: 20 },
      { d: 'Пробивает две цели, урон +6, дальность +20', dmg: 6, range: 20, cd: -0.20, windup: 0.02, pierce: 1 },
      { d: 'Урон +10', dmg: 10 },
      { d: 'Скорость снаряда +24', speed: 24 },
      { d: 'Взрыв при первом попадании, урон +8 и дальность +22', dmg: 8, range: 22, cd: -0.15, windup: 0.02, blast: 38, blastDmg: 30 },
      { d: 'Урон +8', dmg: 8 },
    ],
  },
  grenadeLauncher: {
    name: 'Гранатомёт', color: GRENADE_COLOR, part: 'arms', evo: 'barrage', campaignOnly: true,
    desc: 'Забрасывает заряд в скопление наземных врагов. Заряд перелетает через ближние цели и взрывается в отмеченной точке через 0,62 с.',
    base: { dmg: 27, cd: 4.25, range: 242, blast: 43, flight: 0.62 },
    levels: [
      { d: 'Урон +4', dmg: 4 },
      { d: 'Дальность броска +10', range: 10 },
      { d: 'Широкая камера: радиус взрыва +8, урон +3', blast: 8, dmg: 3 },
      { d: 'Перезарядка −0,15 с', cd: -0.15 },
      { d: 'Дальность броска +12', range: 12 },
      { d: 'Усиленное устье: радиус взрыва +8, урон +5', blast: 8, dmg: 5 },
      { d: 'Урон +5', dmg: 5 },
    ],
  },
  magnet: {
    name: 'Электромагнит', color: '#ff5a6e', part: 'arms', evo: 'magstorm',
    desc: 'Хватает ближайших врагов, раскручивает и швыряет их в толпу. Заодно стягивает кристаллы.',
    base: { dmg: 22, cd: 3.2, amount: 2, range: 170, speed: 560, slam: 26, blast: 0, area: 1 },
    levels: [
      { d: '+1 захват', amount: 1 },
      { d: 'Урон +8', dmg: 8 },
      { d: 'Радиус захвата +25%', range: 42 },
      { d: '+1 захват', amount: 1 },
      { d: 'Перезарядка −0,5 с', cd: -0.5 },
      { d: 'Урон +10, падение взрывается', dmg: 10, blast: 46 },
      { d: '+2 захвата', amount: 2 },
    ],
  },
  nanites: {
    name: 'Нанорой', color: '#8dff6a', part: 'core', evo: 'goo',
    desc: 'Облако нанитов вокруг корпуса разъедает броню врагов.',
    base: { dmg: 4, tick: 0.36, radius: 55, area: 1, corrode: 0.12, leech: 0 },
    levels: [
      { d: 'Радиус +20%', area: 0.2 },
      { d: 'Урон +2', dmg: 2 },
      { d: 'Частота атак +20%', tick: -0.06 },
      { d: 'Радиус +20%', area: 0.2 },
      { d: 'Урон +2, коррозия сильнее', dmg: 2, corrode: 0.08 },
      { d: 'Радиус +20%', area: 0.2 },
      { d: 'Наниты чинят корпус за счёт врагов', leech: 0.3 },
    ],
  },
  shock: {
    name: 'Ударная волна', color: '#ffa07a', part: 'legs', evo: 'seismic',
    desc: 'Боёк выпускает кольцо по земле. Волна ранит и отбрасывает машины, до которых дошла.',
    base: { dmg: 12, cd: 2.4, radius: 110, area: 1, kb: 280, amount: 1, stun: 0 },
    levels: [
      { d: 'Радиус +20%', area: 0.2 },
      { d: 'Урон +6', dmg: 6 },
      { d: '+1 кольцо', amount: 1 },
      { d: 'Перезарядка −0,3 с', cd: -0.3 },
      { d: 'Радиус +20%', area: 0.2 },
      { d: 'Урон +8', dmg: 8 },
      { d: 'Кольца оглушают', stun: 0.4 },
    ],
  },
  deflector: {
    name: 'Заслон', color: '#91d9ff', part: 'core', evo: 'returnshield', campaignOnly: true,
    desc: 'Хлопает створкой и гасит одну обычную иглу или ледяной заряд спереди. Створка затем перезаряжается.',
    base: { cd: 5, guardReach: 13, guardHalf: .87 },
    levels: [
      { d: 'Перезарядка −0,3 с', cd: -.3 },
      { d: 'Дальность перехвата +2', guardReach: 2 },
      { d: 'Две направляющие расширяют сектор на 23°, дальность +2', guardHalf: .20, guardReach: 2 },
      { d: 'Перезарядка −0,3 с, дальность +1', cd: -.3, guardReach: 1 },
      { d: 'Дальность перехвата +2', guardReach: 2 },
      { d: 'Боковые упоры расширяют сектор ещё на 25°, перезарядка −0,5 с', guardHalf: .22, cd: -.5 },
      { d: 'Перезарядка −0,35 с', cd: -.35 },
    ],
  },
};
const WEAPON_ORDER = ['blaster', 'drones', 'arc', 'missiles', 'flamer', 'mines', 'gravity', 'cryo', 'rail', 'saw', 'nanites', 'shock', 'magnet', 'trigon', 'beltgun', 'cannon', 'grenadeLauncher', 'deflector'];
const RETIRED_WEAPON_BASES = { blade: 'saw', bladestorm: 'saw', glaive: 'trigon', bladedance: 'trigon' };
function legacyWeaponBase(id) {
  return Object.hasOwn(RETIRED_WEAPON_BASES, id) ? RETIRED_WEAPON_BASES[id] : id;
}

// Campaign levels 9–12 tune the job of the installed weapon before its next form.
const WEAPON_ADVANCED_LEVELS = {
  blaster: [
    { d: 'Дальность автоприцела +40', range: 40 }, { d: 'Скорость импульса +36', speed: 36 },
    { d: 'Перезарядка −0,06 с', cd: -0.06 }, { d: 'Урон +5, пробивание +1', dmg: 5, pierce: 1 },
  ],
  drones: [
    { d: 'Радиус орбиты +5', orbit: 5 }, { d: 'Скорость вращения +0,34', rot: 0.34 },
    { d: 'Сила отбрасывания +18', kb: 18 }, { d: 'Урон +3, пауза между попаданиями по цели −0,04 с', dmg: 3, icd: -0.04 },
  ],
  arc: [
    { d: 'Дальность поиска первой цели +35', reach: 35 }, { d: 'Дальность перескока +15', range: 15 },
    { d: 'Перезарядка −0,09 с', cd: -0.09 }, { d: 'Урон +4 и ещё один перескок', dmg: 4, chains: 1 },
  ],
  missiles: [
    { d: 'Скорость ракеты +20', speed: 20 }, { d: 'Взрыв достаёт на 4 дальше', blast: 4 },
    { d: 'Перезарядка −0,12 с', cd: -0.12 }, { d: 'Урон +4, ракеты круче поворачивают', dmg: 4, turn: 0.45 },
  ],
  flamer: [
    { d: 'Струя летит дальше', range: 0.08 }, { d: 'Конус шире на 0,08 рад', cone: 0.08 },
    { d: 'Длительность струи +0,2 с', dur: 0.2 }, { d: 'Горение +2, перезарядка −0,12 с', burn: 2, cd: -0.12 },
  ],
  mines: [
    { d: 'Мина взводится на 0,08 с быстрее', arm: -0.08 }, { d: 'Обнаружение целей на 3 дальше', trig: 3 },
    { d: 'Время на земле +2 с', life: 2 }, { d: 'Урон +7, лимит мин +1', dmg: 7, max: 1 },
  ],
  gravity: [
    { d: 'Сила притяжения +18', pull: 18 }, { d: 'Поле держится на 0,3 с дольше', dur: 0.3 },
    { d: 'Перезарядка −0,24 с', cd: -0.24 }, { d: 'Урон при схлопывании +20', collapse: 20 },
  ],
  cryo: [
    { d: 'Луч шире на 4', width: 4 }, { d: 'Луч действует на 0,2 с дольше', dur: 0.2 },
    { d: 'Накопление холода +1', frost: 1 }, { d: 'Заморозка +0,2 с, дальность +24', freeze: 0.2, range: 24 },
  ],
  rail: [
    { d: 'Выстрел длиннее на 45', length: 45 }, { d: 'Ширина линии +2', width: 2 },
    { d: 'Отбрасывание +25', kb: 25 }, { d: 'Урон +12, перезарядка −0,09 с', dmg: 12, cd: -0.09 },
  ],
  saw: [
    { d: 'Скорость диска +22', speed: 22 }, { d: 'Размер +8% от базового', area: 0.08 },
    { d: 'Коррозия сильнее на 3 п.п.', corrode: 0.03 }, { d: 'Урон +4 и ещё один рикошет', dmg: 4, bounces: 1 },
  ],
  nanites: [
    { d: 'Радиус поля +4', radius: 4 }, { d: 'Коррозия сильнее на 3 п.п.', corrode: 0.03 },
    { d: 'Учёт попаданий на 0,02 с чаще', tick: -0.02 }, { d: 'Урон +1, ремонт от каждого контакта +0,10', dmg: 1, leech: 0.10 },
  ],
  shock: [
    { d: 'Радиус кольца +7', radius: 7 }, { d: 'Отбрасывание +38', kb: 38 },
    { d: 'Оглушение +0,08 с', stun: 0.08 }, { d: 'Урон +5, перезарядка −0,12 с', dmg: 5, cd: -0.12 },
  ],
  magnet: [
    { d: 'Дальность захвата +12', range: 12 }, { d: 'Бросок быстрее на 36', speed: 36 },
    { d: 'Радиус взрыва при падении +5', blast: 5 }, { d: 'Урон при ударе о землю +7, перезарядка −0,14 с', slam: 7, cd: -0.14 },
  ],
  trigon: [
    { d: 'Дальность вылета +12', range: 12 }, { d: 'Скорость рамки +25', speed: 25 },
    { d: 'Площадь рамки +8% от базовой', area: 0.08 }, { d: 'Урон +5, перезарядка −0,10 с', dmg: 5, cd: -0.10 },
  ],
  beltgun: [
    { d: 'Дальность очереди +12', range: 12 }, { d: 'Скорость зарядов +28', speed: 28 },
    { d: 'Пауза между выстрелами −0,004 с', interval: -0.004 }, { d: 'Урон +2, смена ленты быстрее на 0,08 с', dmg: 2, cd: -0.08 },
  ],
  cannon: [
    { d: 'Дальность наводки +15', range: 15 }, { d: 'Скорость снаряда +28', speed: 28 },
    { d: 'Взрыв шире на 4', blast: 4 }, { d: 'Урон взрыва +8, наводка быстрее на 0,025 с', blastDmg: 8, windup: -0.025 },
  ],
  grenadeLauncher: [
    { d: 'Перезарядка −0,15 с', cd: -0.15 }, { d: 'Дальность броска +14', range: 14 },
    { d: 'Радиус взрыва +4', blast: 4 }, { d: 'Урон +5', dmg: 5 },
  ],
  deflector: [
    { d: 'Дальность перехвата +2', guardReach: 2 }, { d: 'Сектор шире на 7°', guardHalf: .06 },
    { d: 'Перезарядка −0,2 с', cd: -.2 }, { d: 'Перезарядка −0,15 с', cd: -.15 },
  ],
};
for (const id of WEAPON_ORDER) WEAPONS[id].levels.push(...WEAPON_ADVANCED_LEVELS[id]);

const EVOS = {
  annihilator: { from: 'blaster', name: 'Аннигилятор', color: '#bff6ff', desc: 'Залпы тяжёлых плазменных сфер: бесконечное пробивание и микровзрывы.', base: { dmg: 26, cd: 0.55, amount: 3, range: 640, speed: 560, size: 10, life: 1.6, blast: 30 } },
  needleline: { from: 'blaster', name: 'Пробойная линия', color: '#86f4ff',
    desc: 'Ведёт выбранную цель точной очередью из пяти быстрых импульсов. Каждый пробивает до четырёх машин в линии. После гибели цели доводит очередь по тому же направлению.',
    model: 'Открытые продольные направляющие удерживают одну длинную иглу. Узкий световой канал открыт до устья.',
    base: { dmg: 28, cd: 0.95, amount: 5, interval: 0.10, range: 570, speed: 995, pierce: 4, size: 3.1, life: 0.83 } },
  halo: { from: 'drones', name: 'Гало-рой', color: '#9dffcf', desc: 'Двенадцать дронов на двух встречных орбитах. Каждый стреляет лазером.', base: { dmg: 16, amount: 12, orbit: 72, orbit2: 125, rot: 2.8, icd: 0.35, size: 9, laser: 10, lcd: 1.2, area: 1 } },
  wingpair: {
    from: 'drones', name: 'Ведомые', color: '#85eedc',
    desc: 'Два дрона держатся по сторонам робота и парным залпом стреляют в одну цель. Перехватывают дальние цели, пока робот меняет позицию.',
    model: 'На открытом доке сидят два плоских дрона со стреловидными крыльями. Пусковые дорожки и излучатели видны раздельно.',
    base: { dmg: 37, cd: 1.24, range: 490, speed: 610 },
  },
  stormdome: { from: 'arc', name: 'Грозовой купол', color: '#e2d4ff', desc: 'Молнии бьют с неба по всему экрану и прыгают по врагам. Каждые 3 с — удар грома.', base: { dmg: 22, cd: 0.35, chains: 5, range: 130, stun: 0.3, big: 80, bigCd: 3, area: 1 } },
  circuitbreaker: { from: 'arc', name: 'Срыв дуги', color: '#e8b6ff',
    desc: 'Два ближних разряда с приоритетом по Рогачам, готовящим таран. Срывает подготовку и оглушает обычную наземную цель до 0,68 с. Повторный срыв одной цели доступен через 2,4 с.',
    model: 'Между двумя низкими затворами открыт широкий зазор. При выстреле затворы сводятся и каждый выпускает свою дугу.',
    base: { dmg: 31, cd: 1.08, reach: 166, stun: 0.68, recovery: 2.4 } },
  carpet: { from: 'missiles', name: 'Ковровая бомбардировка', color: '#ffb35c', desc: 'Три направляющие по очереди выпускают залп по целям на экране. Взрывы оставляют пламя.', base: { dmg: 18, cd: 1.6, amount: 10, blast: 52, speed: 300, turn: 6, life: 3, fire: 4, area: 1 } },
  skyguard: { from: 'missiles', name: 'Перехватчик налёта', color: '#8de8eb',
    desc: 'Быстрые ракеты берут на прицел ведущую тарелку, затем остальные летающие цели. Прямое попадание в воздухе наносит в 3,3 раза больше урона. По земле остаётся короткий залп с малой областью взрыва.',
    model: 'На открытой вилке две длинные ракеты с бирюзовыми носами. Держатели расходятся вверх, между ними виден глаз прицела.',
    base: { dmg: 31, cd: 2.45, amount: 2, blast: 22, speed: 675, turn: 12, life: 2.35, range: 540, groundRange: 330, airMul: 3.3, area: 1 } },
  supernova: { from: 'flamer', name: 'Дыхание сверхновой', color: '#ffd36b', desc: 'Три вращающихся потока плазмы. Горящие враги взрываются при смерти.', base: { dmg: 6, amount: 3, rate: 60, burn: 10, spin: 2.2, range: 1.25, cone: 0.25, burst: 20, area: 1 } },
  forgejet: { from: 'flamer', name: 'Факельный резак', color: '#ffac62',
    desc: 'Держит одну узкую струю по направлению сопла 1,4 с. Струя поворачивает вместе с корпусом и поджигает все машины в коридоре. Между проходами сопло остывает.',
    model: 'Вместо вращающейся головки установлен один длинный раструб. По бокам расходятся короткие тепловые створки, два задних подвода остаются на опоре.',
    base: { dmg: 20, cd: 1.24, dur: 1.4, range: 247, width: 27, tick: 0.15, burn: 18, area: 1 } },
  cluster: { from: 'mines', name: 'Кластерное поле', color: '#fff08a', desc: 'Мины сыплются на ходу, каждый взрыв разбрасывает суббоеприпасы.', base: { dmg: 34, cd: 0.4, amount: 1, blast: 60, max: 30, arm: 0.3, trig: 32, life: 14, bomblets: 5, area: 1, stun: 0.3 } },
  trailmine: {
    from: 'mines', name: 'Минный рубеж', color: '#f6d693',
    desc: 'Каждые 122 единицы обычного хода кассета ставит позади тяжёлую контактную мину. До восьми мин держат оставленный маршрут, каждая взводится за 0,48 с.',
    model: 'Глубокая кассета подаёт тяжёлую квадратную мину через один открытый лоток. Четыре опоры раскладываются у земли.',
    base: { dmg: 86, distance: 122, blast: 66, max: 8, arm: .48, trig: 29, life: 30, area: 1, stun: .48 },
  },
  horizon: { from: 'gravity', name: 'Горизонт событий', color: '#c08bff', desc: 'Блуждающая чёрная дыра стирает ослабших врагов и взрывается каждые 6 с.', base: { dmg: 12, radius: 140, pull: 190, exec: 0.15, burst: 150, cycle: 6, tick: 0.25, area: 1 } },
  anchorwell: {
    from: 'gravity', name: 'Гравиякорь', color: '#aeafff',
    desc: 'Якорь закрепляется на земле рядом с противником и 4,8 с тянет наземные машины в одну точку. Рой дольше держится в зоне, чтобы его накрыли другие орудия.',
    model: 'Две наружные скобы держат один гранёный якорь в открытой колодке. При спуске скобы расходятся, и якорь уходит вперёд.',
    base: { dmg: 13, cd: 6.1, range: 374, dur: 4.8, radius: 146, pull: 340, tick: .34, area: 1 },
  },
  zero: { from: 'cryo', name: 'Абсолютный ноль', color: '#d8f7ff', desc: 'К главному лучу ненадолго подключается боковая оптика. Замороженные враги получают +50% урона и раскалываются на осколки.', base: { dmg: 7, cd: 1.2, dur: 3.2, range: 390, width: 22, slow: 0.5, frost: 16, freeze: 2.5, shards: 6 } },
  cryofork: { from: 'cryo', name: 'Криовилка', color: '#7df1ff',
    desc: 'Два излучателя держат разные подходы на протяжении всего прохода и быстрее набирают холод. Дальность и урон по одной цели ниже. Каждую машину можно заморозить раз за проход.',
    model: 'На открытой поперечине стоят две поворотные линзы. Между ними виден просвет, а у каждого излучателя своя ось и световой канал.',
    base: { dmg: 5.1, cd: 1.6, dur: 2.35, range: 338, width: 24, slow: 0.44, frost: 27, freeze: 2.65 } },
  lance: { from: 'rail', name: 'Орбитальное копьё', color: '#ffffff', desc: 'Рельсовый выстрел плюс удары с орбиты по скоплениям врагов.', base: { dmg: 160, cd: 2.2, amount: 3, radius: 70, rail: 90, width: 16, length: 1000, area: 1 } },
  longrail: { from: 'rail', name: 'Прямая наводка', color: '#b9edff',
    desc: 'Ведёт цель во время короткой зарядки и выпускает один дальний выстрел насквозь. Приоритет у ведущей тарелки и целей, отмеченных Ледоколом.',
    model: 'Одна длинная пара рельсов вытянута над открытой опорой. Две световые полосы сходятся к узкому пазу перед выстрелом.',
    base: { dmg: 226, cd: 2.44, windup: 0.32, reach: 930, width: 10, length: 1060, kb: 105 } },
  sawmill: { from: 'saw', name: 'Пилорама', color: '#ffdcaa', desc: 'Огромные пилы рикошетят от краёв экрана и режут всё на пути.', base: { dmg: 24, cd: 7, amount: 4, dur: 6, speed: 420, size: 18, icd: 0.3, area: 1 } },
  relaySaw: { from: 'saw', name: 'Зубчатая эстафета', color: '#ffe49a',
    desc: 'До двух компактных дисков прыгают от машины к машине и разгоняются при попадании. После последней цели диск возвращается в направляющие.',
    model: 'Один высокий зубчатый диск стоит между двумя броневыми направляющими. На диске три широкие спицы и латунный венец.',
    base: { dmg: 29, cd: 3.65, amount: 2, speed: 470, size: 11, bounces: 4, seek: 285, area: 1 } },
  goo: { from: 'nanites', name: 'Серая слизь', color: '#c9ffb8', desc: 'Огромное облако нанитов. Каждая смерть внутри порождает новое облако.', base: { dmg: 9, tick: 0.25, radius: 105, corrode: 0.25, leech: 0.5, cloud: 40, area: 1 } },
  repairSwarm: { from: 'nanites', name: 'Ремонтный контур', color: '#9bf3bb',
    desc: 'Узкое кольцо коррозии чинит корпус за счёт до трёх обычных машин за импульс. Лечение срабатывает после нанесения урона. До 6,6 прочности в секунду.',
    model: 'По бокам узкого реактора открываются три короткие щели. Зелёные секции показывают работу обратной подачи.',
    base: { dmg: 7, tick: 0.34, radius: 76, corrode: 0.22, repair: 0.75, area: 1 } },
  triad: { from: 'trigon', name: 'Двойной контур', color: '#a6ffd8', desc: 'Усиленная рамка сохраняет обратный рез. После её посадки вторая рамка подрезает с другой стороны и наносит половину урона первой.', base: { dmg: 48, cd: 2.6, range: 258, speed: 470, area: 1.08 } },
  longcurve: { from: 'trigon', name: 'Дальний контур', color: '#ffcf88',
    desc: 'Одна рамка летит на 40% дальше, чем у «Двойного контура». На широкой обратной дуге урон ×1,65. Перезарядка 3,15 с.',
    model: 'Одна крупная рамка на широкой вилке. Броневой нос и два медных стабилизатора очерчивают открытый проём.',
    base: { dmg: 52, cd: 3.15, range: 362, speed: 450, area: 1.08, returnMultiplier: 1.65 } },
  crossbelt: { from: 'beltgun', name: 'Перекрёстная лента', color: '#ffce8c', desc: 'Одиннадцать выстрелов из двух стволов по очереди. У шести выстрелов в середине очереди разброс заметно ниже.', base: { dmg: 11, cd: 1.50, rounds: 11, interval: 0.07, range: 286, speed: 850 } },
  burstBelt: { from: 'beltgun', name: 'Отсечка', color: '#ffe889',
    desc: 'Три короткие очереди по три патрона. После каждой ствол может взять другой сектор. Заряды сильнее отбрасывают, дальность меньше.',
    model: 'Один ствол с широкой дульной скобой. Три окна на верхней кассете показывают подачу, сама кассета выдвигается на перезарядке.',
    base: { dmg: 10, cd: 1.47, rounds: 9, interval: 0.06, pause: 0.20, range: 250, speed: 765 } },
  twinchamber: { from: 'cannon', name: 'Двойная камора', color: '#ffad89', desc: 'Вторая камора добавляет выстрел через то же устье с 60% урона. Она готовится 4,5 с между дополнительными выстрелами.', base: { dmg: 104, cd: 2.55, range: 335, speed: 535, windup: 0.24, pierce: 2, blast: 38, blastDmg: 30 } },
  siegeSlug: {
    from: 'cannon', name: 'Сверхкалибр', color: '#ffe2a6',
    desc: 'Один тяжёлый выстрел после 0,52 с наводки. Открытый привод босса в приоритете. Светлая риска фиксирует линию перед выстрелом. Снаряд останавливается на первой цели, осколки расходятся близко.',
    model: 'Одна продольная золотистая камера и длинный ствол с широкой скошенной головкой. Перед выстрелом камера светится, затем ствол резко откатывается внутри неподвижной вилки.',
    base: { dmg: 198, cd: 3.55, range: 390, speed: 690, windup: 0.52, lockTime: 0.14, pierce: 1, blast: 23, blastDmg: 12 },
  },
  barrage: { from: 'grenadeLauncher', name: 'Двухтактный залп', color: GRENADE_COLOR, desc: 'Через 0,29 с вторая камера накрывает соседний подход. Дополнительный заряд наносит 60% урона в 70% радиуса первого взрыва.', base: { dmg: 53, cd: 3.9, range: 285, blast: 64, flight: 0.62, follow: true } },
  pinpoint: {
    from: 'grenadeLauncher', name: 'Фугасный прицел', color: '#ffc0a0',
    desc: 'Ведёт сильную наземную цель с упреждением. Один тяжёлый заряд бьёт в отмеченную точку через 0,68 с. Полный урон в центре, 42% по краю узкого взрыва.',
    model: 'Одна высокая камера держится на двух стойках. Два широких пояска охватывают устье над открытым шарниром.',
    base: { dmg: 112, cd: 4.0, range: 308, blast: 38, focus: 16, outerDamage: 0.42, flight: 0.68 },
  },
  magstorm: { from: 'magnet', name: 'Магнитная буря', color: '#ff9aa6', desc: 'Вихрь затягивает врагов на орбиту вокруг корпуса — они таранят остальных — и каждые 3 с вышвыривает их во все стороны.', base: { dmg: 34, amount: 10, range: 240, orbit: 74, rot: 3.6, cycle: 3, speed: 620, area: 1 } },
  magRail: { from: 'magnet', name: 'Линейный выброс', color: '#ffba9c',
    desc: 'Притягивает одну обычную наземную машину и швыряет её по прямой. В момент захвата фиксирует направление движения, в покое — текущий прицел.',
    model: 'Две плоские направляющие выходят по сторонам открытого жёлоба. При выбросе короткая поперечная каретка идёт вперёд.',
    base: { dmg: 71, cd: 2.85, range: 202, amount: 1, speed: 775, slam: 44, area: 1 } },
  seismic: { from: 'shock', name: 'Сейсмический молот', color: '#ffb59a', desc: 'Сначала по земле расходятся шесть раскалённых разломов. Затем бойки по очереди выпускают три оглушающих кольца.', base: { dmg: 30, cd: 1.8, radius: 220, amount: 3, kb: 320, stun: 0.6, fissures: 6, fdmg: 40, area: 1 } },
  faultline: {
    from: 'shock', name: 'Линия разлома', color: '#ffca95',
    desc: 'Один длинный боёк после короткого замаха пробивает широкий проход к наземной цели. Разлом оглушает и отбрасывает машины вдоль линии удара.',
    model: 'Длинная клиновидная плита висит между двумя видимыми поршнями. Боёк поднимается перед ударом и с силой опускается по направляющим.',
    base: { dmg: 82, cd: 2.0, range: 338, width: 61, windup: .24, travel: .31, kb: 360, stun: .7, area: 1 },
  },
  returnshield: {
    from: 'deflector', name: 'Зеркальный заслон', color: '#ffe0a2',
    desc: 'Одна перехваченная игла или ледяной заряд превращается в импульс и летит обратно к стрелку. Створки перехватывают спереди, затем перезаряжаются.',
    model: 'Две гранёные створки стоят на поперечной оси. Светлая планка вспыхивает, створки сходятся и отдают заряд обратно.',
    base: { dmg: 34, cd: 3.15, guardReach: 25, guardHalf: 1.47, speed: 440 },
  },
};
const WEAPON_EVOLUTIONS = new Map(WEAPON_ORDER.map(id => [id, [WEAPONS[id].evo]]));
for (const [id, definition] of Object.entries(EVOS)) {
  const paths = WEAPON_EVOLUTIONS.get(definition.from);
  if (!paths.includes(id)) paths.push(id);
}
function weaponEvolutionIds(id, branches = true) {
  const paths = WEAPON_EVOLUTIONS.get(id) || [];
  return branches ? paths : paths.slice(0, 1);
}
function weaponEvolutionId(id, requested) {
  const paths = weaponEvolutionIds(id);
  return paths.includes(requested) ? requested : paths[0];
}
const EVO_RANK = 3; // какой ранг модуля нужен для эволюции
const CAMPAIGN_EXTRA_CATALYST = { grenadeLauncher: 'legs', trigon: 'head', cryo: 'back' };
function weaponEvolutionParts(id, campaign) {
  const primary = WEAPONS[id].part;
  const alternative = campaign && CAMPAIGN_EXTRA_CATALYST[id];
  return alternative ? [primary, alternative] : [primary];
}
const BELT_RECOIL_DECAY = 15;
const BELT_MIN_RELOAD = 0.72;
const CANNON_FOLLOW_DELAY = 0.30;
const CANNON_EXTRA_INTERVAL = 4.50;
const CANNON_FLASH_DURATION = 0.10;

function cannonShotPose(anim, age, heavy = false) {
  const stroke = 1 - seg(age, 0, heavy ? 0.48 : 0.38);
  anim.cannonRecoil = stroke * stroke;
  anim.cannonFlash = 1 - seg(age, 0, CANNON_FLASH_DURATION);
}

function weaponDef(w) { return w.evo ? EVOS[w.id] : WEAPONS[w.id]; }
function weaponLevelStats(w) {
  const def = weaponDef(w);
  const stats = { ...def.base };
  if (!w.evo) {
    for (let i = 0; i < w.lvl - 1; i++) {
      const level = def.levels[i];
      for (const key in level) if (key !== 'd') stats[key] = (stats[key] || 0) + level[key];
    }
  }
  const group = w.variant && weaponVariantGroup(w.id);
  const variant = group && w.lvl >= MODULE_VARIANTS[group].minRank && moduleVariant(group, w.variant);
  if (variant?.scales) for (const [key, scale] of Object.entries(variant.scales)) {
    if (stats[key] !== undefined) stats[key] *= scale;
  }
  if (variant?.effects) Object.assign(stats, variant.effects);
  return stats;
}

/* ---------- Враги ---------- */
// цветные варианты Роя: цвет рёбер машины — её поведение
const VARIANTS = {
  ice: { name: 'Ледяной', col: '#4fc3ff', d: 'Плюётся ледяными сгустками: попадание на 1,6 с замедляет робота.' },
  acid: { name: 'Кислотный', col: '#7dff3a', d: 'Погибая, оставляет лужу кислоты — она жжёт робота.' },
  shield: { name: 'Щитовой', col: '#ffd23f', d: 'Под энергощитом: сначала пробейте щит, потом корпус.' },
  blink: { name: 'Фазовый', col: '#b56bff', d: 'Прыгает сквозь пространство и за два-три скачка оказывается рядом.' },
  volatile: { name: 'Взрывной', col: '#fff1c8', d: 'Через полсекунды после гибели взрывается — задевает и робота, и своих.' },
};
const VAR_TYPES = ['bug', 'tank', 'mini', 'charger', 'gunner', 'splitter', 'spitter'];
const VAR_W = { rust: { volatile: 3, shield: 3, ice: 1.5, acid: 1, blink: 1 }, neon: { blink: 3, ice: 3, shield: 1.5, volatile: 1, acid: 1 }, hive: { acid: 3, volatile: 2.5, blink: 1.5, shield: 1, ice: 1 },
  cryo: { ice: 3.5, shield: 2.5, volatile: 1.5, blink: 1, acid: 0.5 }, orbit: { blink: 3, volatile: 2.5, shield: 2, ice: 1, acid: 1 },
  dock: { shield: 4, volatile: 2, ice: 1, acid: 1, blink: 1 } };
const ENEMIES = {
  bug: { name: 'Клещ', r: 9, hp: 6, spd: 72, dmg: 6, xp: 1, ai: 'chase', acc: '#ffd23f', d: 'Базовая единица Роя. Берёт числом.' },
  tank: { name: 'Броневик', r: 15, hp: 40, spd: 44, dmg: 11, xp: 4, ai: 'chase', armor: 0.3, kbRes: 0.6, acc: '#ff8a3d', d: 'Толстый панцирь гасит 30% урона.' },
  kami: { name: 'Искровик', r: 8, hp: 4, spd: 128, dmg: 16, xp: 1, ai: 'kami', acc: '#ff3b3b', d: 'Дрон-камикадзе. Взрывается рядом с целью — держите дистанцию.' },
  gunner: { name: 'Стрелок', r: 12, hp: 18, spd: 58, dmg: 7, xp: 3, ai: 'ranged', acc: '#ff5fd2', d: 'Держится на расстоянии. Перед выстрелом видна линия прицела. Сделайте шаг в сторону.' },
  charger: { name: 'Рогач', r: 13, hp: 30, spd: 52, dmg: 14, xp: 3, ai: 'charger', acc: '#ffb43d', kbRes: 0.4, d: 'Замирает, целится и бросается вперёд.' },
  splitter: { name: 'Делитель', r: 14, hp: 26, spd: 56, dmg: 9, xp: 2, ai: 'chase', split: 'mini', acc: '#8dff6a', d: 'При гибели распадается на три осколка.' },
  mini: { name: 'Осколок', r: 7, hp: 6, spd: 98, dmg: 5, xp: 1, ai: 'chase', acc: '#8dff6a', d: 'Быстрый обломок Делителя.' },
  shielder: { name: 'Щитоносец', r: 14, hp: 36, spd: 46, dmg: 9, xp: 4, ai: 'shielder', acc: '#a77bff', d: 'Прикрывает соседей щитом: −50% урона по ним.' },
  medic: { name: 'Ремонтник', r: 11, hp: 24, spd: 62, dmg: 6, xp: 4, ai: 'medic', acc: '#5dff9b', d: 'Чинит соседей. Уничтожайте первым.' },
  blinker: { name: 'Фантом', r: 10, hp: 20, spd: 64, dmg: 9, xp: 3, ai: 'blinker', acc: '#ff4fd8', d: 'Телепортируется рядом с вами.' },
  eater: { name: 'Пожиратель', r: 12, hp: 50, spd: 84, dmg: 8, xp: 5, ai: 'eater', acc: '#b38bff', d: 'Поедает кристаллы опыта и растёт. При гибели отдаёт всё с процентами.' },
  spitter: { name: 'Плевун', r: 12, hp: 26, spd: 50, dmg: 6, xp: 3, ai: 'spitter', acc: '#c6ff3d', d: 'Заранее отмечает место, куда упадёт кислота. Выйдите за пунктир и обходите лужу.' },
  saucer: { name: 'Тарелка-наводчик', r: 22, hp: 104, spd: 125, dmg: 15, xp: 13, ai: 'airRaid', airborne: true, kbRes: 0.72, acc: '#ffd080', d: 'Ведёт звено в налёт. Уходите в просвет между полосами или сбейте ведущего до удара, чтобы сорвать заход.' },
  wingdrone: { name: 'Микродрон', r: 8.6, hp: 16, spd: 130, dmg: 7, xp: 2, ai: 'airRaid', airborne: true, acc: '#ff9968', d: 'Держится парами по краям строя тарелки. Потеряв ведущего, выходит из строя и стреляет одиночными снарядами.' },
  nest: { name: 'Гнездо Роя', r: 26, hp: 1, spd: 0, dmg: 0, xp: 0, ai: 'nest', acc: '#ff3b5c', kbRes: 1, d: 'Раскрывает лепестки и выпускает машины, пока цело. Через 45 с созревает и начинает выпускать элиту. Оставляет опыт, лом и иногда синий контейнер снабжения.' },
  egg: { name: 'Кладка', r: 9, hp: 22, spd: 0, dmg: 0, xp: 1, ai: 'egg', acc: '#c6ff3d', kbRes: 1, d: 'Кладка Паучихи. Разбейте, пока не вылупился выводок.' },
  prop: { name: 'Контейнер снабжения', r: 13, hp: 6, spd: 0, dmg: 0, xp: 0, ai: 'none', prop: true, acc: '#ffb43d', d: 'Разбейте — внутри ремкомплекты и полезные устройства.' },
};
const ENEMY_CODEX = ['bug', 'tank', 'kami', 'gunner', 'charger', 'splitter', 'shielder', 'medic', 'blinker', 'eater', 'spitter', 'saucer', 'wingdrone'];

const HAMMER_CHARGE = { duration: 0.62, speed: 540, enragedSpeed: 1.15 };
const HAMMER_RECOVERY = { time: 1.65, damage: 1.35 };
const HIVE_HATCH = { unseal: 0.42, seal: 0.32, first: 0.14, interval: 0.18, radius: 31, mouth: 6.8 };
const DOCKKEEPER_ATTACK = { halfDepth: 78, warnings: [1.15, 1.10, 1.05], closed: 0.62 };
// t — желаемая длительность боя (с): запас прочности босса подстраивается под мощь игрока
const BOSSES = {
  hammer: { name: 'МОЛОТ', title: 'Штурмовой шагатель', r: 34, hp: 3000, spd: 58, dmg: 18, color: '#ff8a3d', t: 55, opening: { ...HAMMER_RECOVERY, state: 'recover', label: 'ПРИВОД ОТКРЫТ' }, d: 'Уходите поперёк полосы тарана. Удар пресса или столкновение со стеной прервут таран. Пока привод открыт, Молот получает на 35% больше урона.' },
  hive: { name: 'УЛЕЙ', title: 'Матка Роя', r: 42, hp: 6500, spd: 34, dmg: 16, color: '#ffd23f', t: 65,
    opening: { state: 'launch', time: 1.36, damage: 1.35, label: 'ЛЮКИ ОТКРЫТЫ' },
    d: 'Уклоняйтесь от колец и спиралей. Когда открываются соты с микродронами, Улей останавливается и получает на 35% больше урона.' },
  serpent: { name: 'ЗМЕЙ', title: 'Сегментный пожиратель', r: 24, hp: 10000, spd: 125, dmg: 20, color: '#8dff6a', segs: 16, t: 75,
    opening: { state: 'jawOpen', time: 1.10, damage: 1.30, label: 'ЖВАЛА РАЗОМКНУТЫ' },
    d: 'Уйдите с полосы броска. После последнего броска жвала расходятся и Змей получает на 30% больше урона. Сегменты продолжают стрелять.' },
  reaper: { name: 'ЖНЕЦ', title: 'Клинковый призрак', r: 28, hp: 4200, spd: 92, dmg: 17, color: '#ff4fd8', t: 60,
    opening: { state: 'brake', time: 1.10, damage: 1.30, label: 'ПРИВОД КОС ОТКРЫТ' },
    d: 'Проходит рывком сквозь поле и бросает косы. После вихря останавливается, открывает привод и получает на 30% больше урона.' },
  arachna: { name: 'ПАУЧИХА', title: 'Матка-шагатель', r: 40, hp: 8000, spd: 60, dmg: 18, color: '#c6ff3d', t: 70,
    opening: { state: 'grounded', time: 1.25, damage: 1.35, label: 'БРЮШКО ОТКРЫТО' },
    d: 'Уходите из кругов приземления. Последний прыжок в серии раскрывает створки брюшка и увеличивает входящий урон на 35%.' },
  warden: { name: 'СТРАЖ РЕЛЕ', title: 'Охрана литейной', r: 36, hp: 5100, spd: 56, dmg: 18, color: '#ffad57', t: 65,
    opening: { state: 'vent', time: 1.35, damage: 1.30, label: 'СТВОРКИ ОТКРЫТЫ' },
    d: 'Уходите поперёк отмеченных полос. После последнего разряда створки расходятся, и Страж получает на 30% больше урона.' },
  sluice: { name: 'ЗАТВОР', title: 'Гидравлический сторож', r: 38, hp: 5600, spd: 52, dmg: 18, color: '#7ee9e2', t: 69,
    opening: { state: 'unlatched', time: 1.55, damage: 1.30, label: 'ПРИВОД ОТКРЫТ' },
    d: 'Уйдите в проход между полосами или обойдите их. После сброса воды привод открывается на 1,55 секунды.' },
  dockkeeper: { name: 'КРАНОВЩИК', title: 'Хранитель дока', r: 38, hp: 6300, spd: 54, dmg: 18, color: '#d2adff', t: 68,
    opening: { state: 'driveOpen', time: 1.65, damage: 1.30, label: 'ПРИВОД ОТКРЫТ' },
    d: 'Створки перекрывают дорожки по очереди. Уходите в просвет между ними. После последней створки привод открыт 1,65 секунды и получает на 30% больше урона.' },
  core: { name: 'ЯДРО РОЯ', title: 'Источник', r: 56, hp: 26000, spd: 26, dmg: 24, color: '#ff3d5a', t: 140,
    opening: { state: 'vent', time: 1.30, shieldTime: 1.65, damage: 1.30, label: 'РЕАКТОР ОТКРЫТ' },
    d: 'Плиты расходятся после выпуска Искровиков, остановки лазеров и падения последнего узла щита. Открытый реактор получает на 30% больше урона.' },
};
// что меняется в бою на второй и третьей фазе
const BOSS_PHASE_TXT = {
  hammer: ['Двойной таран · удар расходится по двум меткам', 'Таран оставляет опасный след · три метки удара'],
  hive: ['Три луча спирали · из люков выходят пять микродронов', 'Таран по отмеченной полосе · из люков выходят шесть микродронов'],
  serpent: ['Броски оставляют кислоту, стреляет вдвое больше сегментов', 'Двойной бросок · жвала открываются после второго'],
  reaper: ['Косы-бумеранги возвращаются дважды', 'Призрачные двойники повторяют рывки · отвечайте после вихря'],
  arachna: ['Паутина гуще, кладки вылупляются быстрее', 'Три прыжка подряд · брюшко открывается после последнего'],
  warden: ['Два разряда подряд', 'Три разряда веером · отвечайте после последнего'],
  sluice: ['Проход уже, течение дольше', 'Два сброса подряд · отвечайте после второго'],
  dockkeeper: ['Две створки подряд · просвет между ними открыт', 'Три створки подряд · отвечайте после третьей'],
  core: ['Лазеры · после остановки плиты расходятся', 'Сбейте четыре щитовых узла, чтобы открыть реактор'],
};
// у каждого сектора своя тройка боссов; финал — всегда Ядро
const BOSS_LINEUP = {
  rust: ['hammer', 'hive', 'serpent'], neon: ['reaper', 'serpent', 'arachna'],
  hive: ['arachna', 'reaper', 'hive'], cryo: ['serpent', 'arachna', 'hammer'],
  orbit: ['reaper', 'hive', 'serpent'], foundry: ['warden', 'reaper', 'hammer'],
  spillway: ['sluice', 'arachna', 'warden'],
  dock: ['dockkeeper', 'warden', 'hammer'],
};
function bossSchedule(sid) {
  const L = BOSS_LINEUP[sid] || BOSS_LINEUP.rust;
  return [{ t: 300, id: L[0] }, { t: 600, id: L[1] }, { t: 900, id: L[2] }, { t: 1200, id: 'core', final: true }];
}
const BOSS_SCHEDULE = bossSchedule('rust');
// лейтенанты Роя — мини-боссы между большими боссами
const LIEUTENANT_TIMES = [150, 450, 750, 1050];

// Волны по минутам: скорость появления (в секунду), лимит живых, состав
const WAVES = [
  { rate: 1.5, cap: 40, pool: { bug: 10 } },
  { rate: 2.6, cap: 70, pool: { bug: 8, tank: 2 } },
  { rate: 3.8, cap: 100, pool: { bug: 7, tank: 2, kami: 3 } },
  { rate: 5, cap: 130, pool: { bug: 6, tank: 3, kami: 2, splitter: 2 } },
  { rate: 5.6, cap: 150, pool: { bug: 5, tank: 3, kami: 2, splitter: 2, gunner: 2 } },
  { rate: 5, cap: 140, pool: { bug: 6, tank: 3, gunner: 2, kami: 2 } },
  { rate: 7.5, cap: 190, pool: { bug: 4, tank: 3, charger: 3, gunner: 2, splitter: 2 } },
  { rate: 10, cap: 240, pool: { bug: 4, tank: 3, charger: 2, gunner: 2, shielder: 2, kami: 2 } },
  { rate: 11.5, cap: 270, pool: { bug: 4, tank: 3, charger: 2, gunner: 2, shielder: 2, medic: 2, splitter: 2 } },
  { rate: 13.5, cap: 300, pool: { bug: 5, tank: 4, charger: 2, gunner: 3, shielder: 2, medic: 2, kami: 3 } },
  { rate: 11, cap: 270, pool: { bug: 4, tank: 4, gunner: 2, kami: 3 } },
  { rate: 16, cap: 340, pool: { bug: 3, tank: 4, charger: 2, blinker: 3, gunner: 2, shielder: 2, medic: 1 } },
  { rate: 18, cap: 370, pool: { bug: 3, tank: 4, eater: 2, blinker: 3, gunner: 2, splitter: 3, medic: 1 } },
  { rate: 20, cap: 400, pool: { tank: 4, eater: 2, blinker: 2, spitter: 3, charger: 3, shielder: 2, kami: 3 } },
  { rate: 22, cap: 430, pool: { bug: 3, tank: 4, spitter: 3, blinker: 3, gunner: 3, medic: 2, splitter: 2 } },
  { rate: 18, cap: 400, pool: { bug: 4, tank: 4, kami: 4, gunner: 2 } },
  { rate: 26, cap: 460, pool: { tank: 5, charger: 3, spitter: 3, blinker: 3, shielder: 3, medic: 2, eater: 1 } },
  { rate: 29, cap: 480, pool: { tank: 5, charger: 3, gunner: 3, spitter: 3, splitter: 3, kami: 3, shielder: 2 } },
  { rate: 32, cap: 500, pool: { tank: 5, charger: 3, blinker: 3, spitter: 3, eater: 2, medic: 2, shielder: 3 } },
  { rate: 36, cap: 520, pool: { tank: 6, charger: 3, gunner: 3, blinker: 3, spitter: 3, kami: 4, splitter: 2 } },
];
// Early waves teach the movement each arena asks for. Later minutes reuse the
// original pacing and give sector roles more weight where those roles occur.
const SECTOR_WAVES = {
  neon: WAVES.map((wave, minute) => {
    if (minute === 1) return { ...wave, pool: { bug: 8, tank: 2, gunner: 1 } };
    if (minute === 2) return { ...wave, pool: { bug: 9, tank: 2, gunner: 1 } };
    if (minute === 3) return { ...wave, pool: { bug: 7, tank: 3, splitter: 2, gunner: 1 } };
    return wave;
  }),
  hive: WAVES.map((wave, minute) => {
    if (minute === 2) return { ...wave, pool: { bug: 9, tank: 2, splitter: 1 } };
    if (minute === 3) return { ...wave, pool: { bug: 7, tank: 3, splitter: 3 } };
    return wave;
  }),
  orbit: WAVES.map((wave, minute) => {
    if (minute === 1) return { ...wave, pool: { bug: 8, tank: 2, gunner: 1 } };
    if (minute === 2) return { ...wave, pool: { bug: 8, tank: 2, gunner: 2 } };
    if (minute < 3) return wave;
    return { ...wave, pool: { ...wave.pool, gunner: (wave.pool.gunner || 0) + 2 } };
  }),
  cryo: WAVES.map((wave, minute) => {
    if (minute === 1) return { ...wave, pool: { bug: 9, tank: 2, kami: 1 } };
    if (minute === 2) return { ...wave, pool: { bug: 7, tank: 2, kami: 2, charger: 1 } };
    if (minute < 3) return wave;
    return { ...wave, pool: { ...wave.pool, charger: (wave.pool.charger || 0) + 2 } };
  }),
  foundry: WAVES.map((wave, minute) => {
    if (minute === 0) return wave;
    if (minute === 1) return { ...wave, pool: { ...wave.pool, charger: 1 } };
    if (minute === 2) return { ...wave, pool: { bug: 9, tank: 2, charger: 2 } };
    if (minute === 3) return { ...wave, pool: { bug: 8, tank: 3, splitter: 2, charger: 1 } };
    if (minute < 6) return { ...wave, pool: { ...wave.pool, charger: 1, shielder: 1 } };
    return { ...wave, pool: { ...wave.pool, tank: (wave.pool.tank || 0) + 1, shielder: (wave.pool.shielder || 0) + 1 } };
  }),
  spillway: WAVES.map((wave, minute) => {
    if (minute < 2) return wave;
    if (minute === 2) return { ...wave, pool: { bug: 9, tank: 2, gunner: 2 } };
    if (minute === 3) return { ...wave, pool: { bug: 7, tank: 3, splitter: 2, gunner: 2 } };
    return { ...wave, pool: { ...wave.pool, splitter: (wave.pool.splitter || 0) + 1 } };
  }),
  dock: WAVES.map((wave, minute) => {
    if (minute === 0) return wave;
    if (minute === 1) return { ...wave, pool: { bug: 9, tank: 2 } };
    if (minute === 2) return { ...wave, pool: { bug: 8, tank: 2, charger: 1, shielder: 1 } };
    return { ...wave, pool: { ...wave.pool, tank: (wave.pool.tank || 0) + 2, shielder: (wave.pool.shielder || 0) + 1 } };
  }),
};
const CAMPAIGN_WAVE_PROFILES = {
  rust: {
    featured: ['tank', 'kami'],
    intro: [{ bug: 8, tank: 2 }, { bug: 8, tank: 2, kami: 2 }],
    pools: [
      { bug: 6, tank: 4, kami: 3 },
      { bug: 5, tank: 5, kami: 4, shielder: 1 },
      { bug: 4, tank: 5, kami: 4, charger: 2 },
      { bug: 4, tank: 5, kami: 5, charger: 2, shielder: 2 },
    ],
  },
  cryo: {
    featured: ['charger', 'shielder'],
    intro: [{ bug: 10, charger: 1 }, { bug: 8, tank: 1, charger: 2 }],
    pools: [
      { bug: 7, tank: 2, charger: 4 },
      { bug: 6, tank: 2, charger: 5, shielder: 2 },
      { bug: 4, tank: 3, charger: 6, shielder: 3 },
      { bug: 4, tank: 3, charger: 6, shielder: 4, medic: 1 },
    ],
  },
  neon: {
    featured: ['gunner', 'blinker'],
    intro: [{ bug: 10, gunner: 1 }, { bug: 8, tank: 1, gunner: 2 }],
    pools: [
      { bug: 7, tank: 1, gunner: 4, blinker: 1 },
      { bug: 5, gunner: 5, blinker: 4, medic: 1 },
      { bug: 4, gunner: 6, blinker: 4, medic: 2 },
      { bug: 3, gunner: 6, blinker: 5, medic: 2, shielder: 2 },
    ],
  },
  orbit: {
    featured: ['saucer', 'wingdrone'],
    intro: [{ bug: 9, tank: 2 }, { bug: 9, tank: 2, shielder: 1 }],
    pools: [
      { bug: 7, tank: 2, shielder: 2, wingdrone: 2 },
      { bug: 5, tank: 3, shielder: 2, wingdrone: 4, gunner: 1 },
      { bug: 4, tank: 3, shielder: 3, wingdrone: 5, gunner: 1 },
      { bug: 4, tank: 3, shielder: 3, wingdrone: 6, gunner: 2 },
    ],
  },
  hive: {
    featured: ['splitter', 'spitter', 'eater'],
    intro: [{ bug: 10, splitter: 1 }, { bug: 9, splitter: 2, spitter: 1 }],
    pools: [
      { bug: 8, splitter: 3, spitter: 2 },
      { bug: 6, splitter: 4, spitter: 3, eater: 2 },
      { bug: 5, splitter: 5, spitter: 3, eater: 3 },
      { bug: 4, splitter: 5, spitter: 4, eater: 4, mini: 1 },
    ],
  },
};

const CAMPAIGN_WAVES = Object.fromEntries(Object.entries(CAMPAIGN_WAVE_PROFILES).map(([id, profile]) => [id, WAVES.map((wave, minute) => {
  if (minute === 0) return wave;
  const pool = minute < 3 ? profile.intro[minute - 1] : profile.pools[Math.min(3, Math.floor(minute / 3) - 1)];
  return { ...wave, pool };
})]));

function campaignWave(id, minute, baseWave) {
  const waves = CAMPAIGN_WAVES[id];
  if (!waves) return baseWave;
  return waves[minute] || { ...baseWave, pool: waves.at(-1).pool };
}

function campaignSectorEnemies(id) { return CAMPAIGN_WAVE_PROFILES[id]?.featured || []; }

const ENDLESS_POOL = { tank: 6, charger: 3, gunner: 3, blinker: 3, spitter: 3, kami: 4, splitter: 3, shielder: 3, medic: 2, eater: 2, bug: 2 };
const ELITE_TIMES = [95, 175, 250, 345, 420, 500, 560, 650, 730, 800, 860, 950, 1020, 1080, 1140];
// свойства элиты: каждое меняет и облик машины, и её поведение
const ELITE_AFFIX = {
  armored: { name: 'Бронированный', d: 'Бронеплиты гасят 45% урона, пока их не сбить' },
  overclock: { name: 'Разогнанный', d: 'Быстрее на 55%, тянет за собой раскалённый след' },
  brood: { name: 'Матка', d: 'Раз в 5 секунд выпускает выводок' },
  volatile: { name: 'Нестабильный', d: 'После гибели взрывается — отойдите' },
};
const ELITE_ARMOR_AT = 0.55; // броня держится, пока прочность выше этой доли
// Keep offsets and first attacks in sync with CampaignWaves.openingFormations in IskraCore.
const CAMPAIGN_OPENING_FORMATIONS = [
  { t: 66, sector: 'rust', members: [['tank', 0, 124], ['tank', -51, 138], ['tank', 51, 138]] },
  { t: 74, sector: 'cryo', members: [['shielder', -94, 97], ['charger', -135, 105, 0.8], ['charger', -55, 102, 2.45]] },
  { t: 82, sector: 'neon', members: [['gunner', -94, 212, 1.15], ['gunner', 94, 212, 1.55], ['blinker', 223, -73, 1.8]] },
  { t: 91, sector: 'hive', members: [['spitter', 112, 201, 1.35], ['eater', -177, 42], ['splitter', -45, 193], ['splitter', 8, 217]] },
];
const EVENTS = [
  ...CAMPAIGN_OPENING_FORMATIONS.map(formation => ({ ...formation, kind: 'formation', campaignOnly: true })),
  { t: 104, kind: 'airRaid', sector: 'orbit', pairSize: 1, passes: 1, campaignOnly: true },
  { t: 140, kind: 'airRaid', sector: 'orbit', pairSize: 1, passes: 1, campaignOnly: false },
  { t: 160, kind: 'airRaid', sector: 'rust' },
  { t: 215, kind: 'ring' }, { t: 395, kind: 'rush' },
  { t: 415, kind: 'airRaid', sector: 'orbit' },
  { t: 515, kind: 'ring' }, { t: 690, kind: 'rush' },
  { t: 780, kind: 'airRaid', sector: 'orbit' },
  { t: 815, kind: 'ring' }, { t: 990, kind: 'rush' }, { t: 1110, kind: 'ring' }, { t: 1160, kind: 'rush' },
];

/* ---------- Роботы ---------- */
const ROBOTS = [
  { id: 'iskra', name: 'ИСКРА-7', role: 'Универсал', weapon: 'blaster', mass: 412,
    desc: 'Сбалансированный боевой прототип. Быстрее учится: +10% опыта.',
    st: { growth: 0.1 }, pal: { m: '#9aa8bb', a: '#3fe0ff', e: '#a8f8ff' }, build: 1, startPart: 'head',
    od: { id: 'boost', name: 'Форсаж', d: 'чистый овердрайв: длится на 2 с дольше' } },
  { id: 'razryad', name: 'РАЗРЯД', role: 'Энергетик', weapon: 'arc', mass: 356,
    desc: 'Перезарядка −10%, урон молний +15%. Хрупкий корпус: −20 прочности.',
    st: { cdr: 0.1, maxHp: -20, arcDmg: 0.15 }, pal: { m: '#8e96c8', a: '#b38bff', e: '#efe4ff' }, build: 0.95, startPart: 'back',
    od: { id: 'storm', name: 'Гроза', d: 'каждые 0,25 с молния с неба бьёт машину на экране и перескакивает дальше' },
    unlock: { ach: 'form3', text: 'Достигните Формы III' } },
  { id: 'goliath', name: 'ГОЛИАФ', role: 'Танк', weapon: 'shock', mass: 780,
    desc: 'Прочность +50, броня +2. Медленнее на 12%.',
    st: { maxHp: 50, armor: 2, speed: -0.12 }, pal: { m: '#a59a88', a: '#ffb43d', e: '#ffe5ad' }, build: 1.12, startPart: 'core',
    od: { id: 'quake', name: 'Землетрясение', d: 'каждые 0,7 с удар по земле: стена-кольцо оглушает и отбрасывает Рой' },
    unlock: { ach: 'survive10', text: 'Продержитесь 10 минут' } },
  { id: 'osa', name: 'ОСА', role: 'Разведчик', weapon: 'drones', mass: 288,
    desc: 'Скорость +18%, радиус сбора +30%. Прочность −20.',
    st: { speed: 0.18, magnet: 0.3, maxHp: -20 }, pal: { m: '#d2bd57', a: '#ffef5c', e: '#ff6b6b', md: '#3a3320' }, build: 0.9, startPart: 'legs',
    od: { id: 'swarm', name: 'Осиный рой', d: 'восемь боевых дронов облетают корпус и таранят машины' },
    unlock: { ach: 'boss1', text: 'Уничтожьте «Молота»' } },
  { id: 'pepel', name: 'ПЕПЕЛ', role: 'Поджигатель', weapon: 'flamer', mass: 455,
    desc: 'Площадь +15%, урон горения +50%.',
    st: { area: 0.15, burn: 0.5 }, pal: { m: '#7f726d', a: '#ff6a2b', e: '#ffd6a8' }, build: 1, startPart: 'arms',
    od: { id: 'firestorm', name: 'Огненный смерч', d: 'вокруг корпуса кружит кольцо огня и поджигает всё на пути' },
    unlock: { ach: 'evolve1', text: 'Эволюционируйте любое орудие' } },
  { id: 'omega', name: 'ОМЕГА', role: 'Совершенство', weapon: null, mass: 500,
    desc: 'Все модули стартуют с МК-I. Случайное орудие. +10% урона и опыта.',
    st: { might: 0.1, growth: 0.1 }, pal: { m: '#e4e8f4', a: '#ff4f9a', e: '#ffffff' }, build: 1.02, startParts: 1,
    od: { id: 'avatar', name: 'Аватар', d: 'время для Роя замедляется вдвое' },
    unlock: { ach: 'win', text: 'Уничтожьте Ядро Роя' } },
];

/* ---------- Сектора ---------- */
const SECTORS = [
  { id: 'rust', name: 'Ржавые пустоши', code: 'С-1', hp: 1, spd: 1, rate: 1, dmg: 1, scrap: 1,
    desc: 'Окраины. Свалки, ржавчина и первые колонии Роя.',
    pal: { ground: '#060c18', ground2: '#091428', grid: '#0d203b', gridMajor: '#173a63', cross: '#2f6aa8', note: '#2b5f96', deco: '#1d4f84', deco2: '#2a6aa8', a: '#ff8a3d',
      enemy: '#ff3d55', enemyD: '#2a0610', enemyL: '#ff9aa8', eye: '#ffd23f', fog: '#03060d' } },
  { id: 'neon', name: 'Неоновый мегаполис', code: 'С-2', hp: 1.8, spd: 1.06, rate: 1.15, dmg: 1.2, scrap: 1.6,
    desc: 'Мёртвый город, где Рой захватил рекламные экраны.',
    pal: { ground: '#0a0716', ground2: '#100b24', grid: '#1a1238', gridMajor: '#2b1e5c', cross: '#7458e0', note: '#6a52c8', deco: '#3c2c80', deco2: '#9a3fd0', a: '#ff3fa4',
      enemy: '#ff3fd2', enemyD: '#24082a', enemyL: '#ffa6ee', eye: '#46e3ff', fog: '#040209' },
    unlock: { ach: 'boss2', text: 'Уничтожьте «Улей» в Ржавых пустошах' } },
  { id: 'hive', name: 'Сердце Роя', code: 'С-3', hp: 2.7, spd: 1.12, rate: 1.3, dmg: 1.45, scrap: 2.4,
    desc: 'Живой металл. Здесь Рой рождается.',
    pal: { ground: '#10040a', ground2: '#170610', grid: '#2a0a18', gridMajor: '#47122b', cross: '#b0304a', note: '#9a2a44', deco: '#5e1a33', deco2: '#a8273f', a: '#ff3d5a',
      enemy: '#ff7a2a', enemyD: '#2a0c04', enemyL: '#ffc08a', eye: '#ffe14d', fog: '#060104' },
    unlock: { ach: 'neon3', text: 'Уничтожьте «Змея» в Неоновом мегаполисе' } },
  { id: 'cryo', name: 'Криобаза', code: 'С-4', hp: 2.2, spd: 1.04, rate: 1.2, dmg: 1.3, scrap: 2,
    desc: 'Заброшенная полярная станция: лёд, торосы и холодные реакторы. Рой замёрз — но не весь.',
    pal: { ground: '#04101a', ground2: '#06182a', grid: '#0b2a40', gridMajor: '#14466a', cross: '#4fb6e8', note: '#3f8fbd', deco: '#1a5a80', deco2: '#3aa0d0', a: '#8fe8ff',
      enemy: '#ff2e4d', enemyD: '#2a0610', enemyL: '#ffa0b0', eye: '#8fe8ff', fog: '#020810' },
    unlock: { ach: 'survive5', text: 'Продержитесь 5 минут' } },
  { id: 'orbit', name: 'Орбитальная станция', code: 'С-5', hp: 3, spd: 1.14, rate: 1.35, dmg: 1.5, scrap: 2.8,
    desc: 'Станция на орбите: палубы, шлюзы и пустота за бортом. Рой пришёл с кометой.',
    pal: { ground: '#05060c', ground2: '#0a0c16', grid: '#161a2c', gridMajor: '#262e4c', cross: '#8a96ff', note: '#5f6ad0', deco: '#2a3060', deco2: '#6a74e0', a: '#ffd36b',
      enemy: '#ff3d7a', enemyD: '#2a0614', enemyL: '#ffa0c0', eye: '#7dffcf', fog: '#020208' },
    unlock: { ach: 'boss1', text: 'Уничтожьте «Молота»' } },
  { id: 'foundry', name: 'Индукционная литейная', code: 'С-6', hp: 2.6, spd: 1.08, rate: 1.26, dmg: 1.35, scrap: 2.5,
    desc: 'Открытые площадки и индукционные плиты. Победа над Стражем Реле открывает генератор «Теплосброс».',
    pal: { ground: '#100d0a', ground2: '#1b1711', grid: '#292318', gridMajor: '#443625', cross: '#ac8054', note: '#967157', deco: '#59482f', deco2: '#3f685b', a: '#83ebcb',
      enemy: '#ff784b', enemyD: '#2a1109', enemyL: '#ffb48d', eye: '#fff0b0', fog: '#0a0705' },
    unlock: { ach: 'win', text: 'Уничтожьте Ядро Роя' } },
  { id: 'spillway', name: 'Затопленный распределитель', code: 'С-7', hp: 2.8, spd: 1.05, rate: 1.27, dmg: 1.42, scrap: 2.65,
    desc: 'Затворы гонят воду поперёк проходов. Победа над Затвором открывает ядро «Стабилизатор».',
    pal: { ground: '#071317', ground2: '#0b2025', grid: '#112c31', gridMajor: '#1e444a', cross: '#5babb1', note: '#518794', deco: '#23525a', deco2: '#436c60', a: '#7ee9e2',
      enemy: '#ff795a', enemyD: '#2a110c', enemyL: '#ffbcae', eye: '#ffe0a1', fog: '#050c10' },
    unlock: { ach: 'foundryWarden', text: 'Победите Стража орбитального реле на Орбитальной станции' } },
  { id: 'dock', name: 'Сборочный док', code: 'С-8', hp: 2.95, spd: 1.07, rate: 1.28, dmg: 1.40, scrap: 2.8,
    desc: 'Створки перекрывают короткие проходы по очереди. Боковая галерея ведёт к маяку.',
    pal: { ground: '#0a1019', ground2: '#111f2b', grid: '#182b3a', gridMajor: '#2c495b', cross: '#7398ac', note: '#52778c', deco: '#29475d', deco2: '#557989', a: '#ffc777',
      enemy: '#ff805b', enemyD: '#33100b', enemyL: '#ffd0ac', eye: '#ffd168', fog: '#06090f' },
    unlock: { ach: 'spillwaySluice', text: 'Победите Полярный затвор на Криобазе' } },
];

/* ---------- Палитры кампании ---------- */
const CAMPAIGN_SECTOR_STYLES = {
  rust: {
    desc: 'Янтарные дворы свалки. Броневики держат удар, Искровики взрываются вблизи.',
    pal: { ground: '#23170f', ground2: '#382417', grid: '#3a291d', gridMajor: '#65442a', cross: '#a66b3c', note: '#b57b4b', deco: '#79502e', deco2: '#a96f3d', a: '#ffc16f', fog: '#130b07', enemyPanel: '#c58858' },
  },
  cryo: {
    desc: 'Ледяные проходы между криовыбросами. Рогачи разгоняются под прикрытием щитов.',
    pal: { ground: '#0b2630', ground2: '#173c48', grid: '#20414a', gridMajor: '#35616b', cross: '#64a6b0', note: '#75a9b0', deco: '#4b828a', deco2: '#76b4bb', a: '#8ee9f2', fog: '#06141a', enemyPanel: '#c3e3da' },
  },
  neon: {
    desc: 'Фиолетовые улицы с лазерными заграждениями. Стрелки держат дистанцию, Фантомы прыгают вплотную.',
    pal: { ground: '#1b102d', ground2: '#311b48', grid: '#342248', gridMajor: '#5c3871', cross: '#9e63b8', note: '#ab73bc', deco: '#73488a', deco2: '#bd5d93', a: '#ed8bdf', fog: '#10091a', enemyPanel: '#a284d8' },
  },
  orbit: {
    desc: 'Серебристые палубы над тёмной орбитой. Тарелки ведут звенья микродронов в налёт.',
    pal: { ground: '#111929', ground2: '#1e2b43', grid: '#293249', gridMajor: '#414f69', cross: '#7d8fba', note: '#939fbc', deco: '#697892', deco2: '#97a5bc', a: '#c3cfff', fog: '#090e18', enemyPanel: '#c1cde0' },
  },
  hive: {
    desc: 'Алые соты и кислотные выбросы. Делители рассыпаются на осколки, Пожиратели охотятся за опытом.',
    pal: { ground: '#290d14', ground2: '#411621', grid: '#4b2330', gridMajor: '#733241', cross: '#ac5761', note: '#cc6b71', deco: '#a44a56', deco2: '#d06265', a: '#ff8b95', fog: '#17070a', enemyPanel: '#c16c78' },
  },
};

function campaignSector(sectorOrId) {
  const sector = typeof sectorOrId === 'string' ? SECTORS.find(item => item.id === sectorOrId) : sectorOrId;
  const style = CAMPAIGN_SECTOR_STYLES[sector?.id];
  return style ? { ...sector, desc: style.desc, pal: { ...sector.pal, ...style.pal } } : sector;
}

/* ---------- Мастерская (постоянные улучшения) ---------- */
const UPGRADES = [
  { id: 'hp', name: 'Бронепластины', d: '+10 прочности', max: 5, base: 40, st: { maxHp: 10 } },
  { id: 'might', name: 'Калибровка орудий', d: '+5% урона', max: 5, base: 60, st: { might: 0.05 } },
  { id: 'armor', name: 'Композитная броня', d: '+1 броня', max: 3, base: 120, st: { armor: 1 } },
  { id: 'regen', name: 'Ремонтные наниты', d: '+0,2 регенерации/с', max: 3, base: 90, st: { regen: 0.2 } },
  { id: 'speed', name: 'Смазка приводов', d: '+4% скорости', max: 3, base: 70, st: { speed: 0.04 } },
  { id: 'cdr', name: 'Система охлаждения', d: '−3% перезарядки', max: 3, base: 120, st: { cdr: 0.03 } },
  { id: 'area', name: 'Фокусирующие линзы', d: '+5% площади атак', max: 3, base: 80, st: { area: 0.05 } },
  { id: 'dur', name: 'Стабилизатор полей', d: '+5% длительности', max: 3, base: 70, st: { duration: 0.05 } },
  { id: 'magnet', name: 'Магнитный контур', d: '+15% радиуса сбора', max: 3, base: 40, st: { magnet: 0.15 } },
  { id: 'growth', name: 'Нейросеть', d: '+5% опыта', max: 5, base: 70, st: { growth: 0.05 } },
  { id: 'luck', name: 'Вероятностный модуль', d: '+8% удачи', max: 3, base: 80, st: { luck: 0.08 } },
  { id: 'greed', name: 'Сборщик лома', d: '+10% лома', max: 5, base: 50, st: { greed: 0.1 } },
  { id: 'crit', name: 'Прицельный контур', d: '+2% шанс крита', max: 3, base: 90, st: { crit: 0.02 } },
  { id: 'od', name: 'Предзарядка', d: 'Старт с +25% овердрайва, заряд +5%', max: 2, base: 150, st: { odStart: 25, odRate: 0.05 } },
  { id: 'reroll', name: 'Перераспределитель', d: '+1 пересчёт за забег', max: 5, base: 60, st: { reroll: 1 } },
  { id: 'banish', name: 'Блокиратор', d: '+1 блокировка за забег', max: 3, base: 80, st: { banish: 1 } },
  { id: 'revive', name: 'Резервная копия', d: '+1 воскрешение', max: 2, base: 600, st: { revive: 1 } },
];
const upgradeCost = (u, r) => Math.round(u.base * (1 + r) * (1 + 0.4 * r));

const EXPEDITION_PROTOCOLS = [
  {
    id: 'reserve', name: 'Резервный привод', ach: 'boss1', boss: 'hammer', sector: null,
    effect: '+1 заряд рывка. Восстановление каждого заряда на 20% дольше.',
    stats: { dashCharges: 1 }, dashRecovery: 1.2,
    requirement: 'Победите Молота в Ржавых пустошах.',
  },
  {
    id: 'repair', name: 'Аварийный ремонт', ach: 'boss2', boss: 'hive', sector: 'rust',
    effect: 'Если после попадания осталось до 30% прочности, восстанавливает 25%. Один раз за забег.',
    repairAt: 0.30, repairFraction: 0.25, campaignStats: { maxHp: -10 },
    campaignEffect: 'Один раз восстанавливает 25% прочности, когда после удара остаётся до 30%. Максимальная прочность −10.',
    requirement: 'Победите Ржавый улей в Ржавых пустошах.',
  },
  {
    id: 'dock-drive', name: 'Ходовой привод', ach: 'dockKeeper', boss: 'dockkeeper', sector: 'dock',
    effect: 'Базовая скорость +18 ед/с. Броня −2 ед.',
    stats: { speed: 0.12, armor: -2 },
    requirement: 'Победите Крановщика шлюза на Орбитальной станции.',
  },
];

const CORE_SHIELD = {
  id: 'core-shield', name: 'Щит Ядра', charge: 70, duration: 3.2, radius: 115, push: 480,
  color: '#7ee6fa',
  effect: 'От 70% заряда. Мгновенно гасит ближайшие снаряды, отталкивает Рой и защищает корпус 3,2 с.',
};

const CAMPAIGN_MASTERY_SECTORS = 2;
const CAMPAIGN_MASTERY_ROBOTS = 2;
const CAMPAIGN_PROTOCOLS = [
  ...EXPEDITION_PROTOCOLS.map(protocol => ({
    ...protocol,
    effect: protocol.campaignEffect || protocol.effect,
    stats: protocol.campaignStats || protocol.stats,
  })),
  {
    id: CORE_SHIELD.id, name: CORE_SHIELD.name, ach: 'win', pulse: 0.42,
    effect: 'При запуске овердрайва гасит ближайшие снаряды и отталкивает Рой. Овердрайв короче на 2 с.',
    stats: { odDur: -2 }, requirement: 'Победите Ядро в Сердце Роя.',
  },
  {
    id: 'calibration', name: 'Калибровка наведения', mastery: true,
    effect: 'Скорость снарядов +20%. Перезарядка дольше на 7% базового времени.',
    stats: { projSpd: 0.2, cdr: -0.07 },
    requirement: 'Пройдите две разные карты на двух разных прототипах.',
  },
];

/* ---------- Достижения ---------- */
const ACHIEVEMENTS = [
  { id: 'first', name: 'Пробуждение', d: 'Завершите первый забег', r: 65 },
  { id: 'survive5', name: 'Боевое крещение', d: 'Продержитесь 5 минут', r: 80 },
  { id: 'survive10', name: 'Ветеран', d: 'Продержитесь 10 минут', r: 150, unlock: 'ГОЛИАФ' },
  { id: 'boss1', name: 'Молотобоец', d: 'Уничтожьте «Молота»', r: 120, unlock: 'ОСА' },
  { id: 'boss2', name: 'Разоритель ульев', d: 'Победите Ржавый улей в Ржавых пустошах', r: 200 },
  { id: 'boss3', name: 'Змееборец', d: 'Уничтожьте «Змея»', r: 300 },
  { id: 'cryoSerpent', name: 'Эхо Криобазы', d: 'Победите Ледяного змея на Криобазе', r: 0, unlock: 'Криополе «Отголосок»' },
  { id: 'win', name: 'Протокол завершён', d: 'Уничтожьте Ядро Роя', r: 600, unlock: 'ОМЕГА' },
  { id: 'foundryWarden', name: 'Реле отключено', d: 'Победите Стража орбитального реле на Орбитальной станции', r: 220, unlock: 'Теплосброс и Затопленный распределитель' },
  { id: 'spillwaySluice', name: 'Вода сброшена', d: 'Победите Полярный затвор на Криобазе', r: 260, unlock: 'Стабилизатор и Сборочный док' },
  { id: 'dockKeeper', name: 'Док открыт', d: 'Победите Крановщика шлюза на Орбитальной станции', r: 0, unlock: 'Ходовой привод' },
  { id: 'neon3', name: 'Неоновая охота', d: 'Победите Проводника в Неоновом мегаполисе', r: 400 },
  { id: 'neonReaper', name: 'Чужой приказ', d: 'Победите Жнеца мегаполиса', r: 0 },
  { id: 'hiveArachna', name: 'Отмеченная добыча', d: 'Победите Паучиху колонии в Сердце Роя', r: 0 },
  { id: 'winHive', name: 'Сердце тьмы', d: 'Победите в Сердце Роя', r: 1000 },
  { id: 'evolve1', name: 'Эволюция', d: 'Эволюционируйте любое орудие', r: 120, unlock: 'ПЕПЕЛ' },
  { id: 'evolve5', name: 'Коллекционер', d: 'Откройте 5 разных эволюций', r: 400 },
  { id: 'evolveAll', name: 'Полный арсенал', d: `Откройте все ${Object.keys(EVOS).length} эволюций`, r: 1500 },
  { id: 'form3', name: 'Штурмовик', d: 'Достигните Формы III', r: 100, unlock: 'РАЗРЯД' },
  { id: 'formO', name: 'Омега-точка', d: 'Достигните Ω-формы', r: 500 },
  { id: 'branches', name: 'Конструктор', d: 'Установите 10 разных веток модулей', r: 400 },
  { id: 'kills1k', name: 'Истребитель', d: '1000 уничтожений за забег', r: 150 },
  { id: 'kills10k', name: 'Мясорубка', d: '10 000 уничтожений за всё время', r: 300 },
  { id: 'lvl50', name: 'Сверхразум', d: 'Достигните 50 уровня', r: 250 },
  { id: 'od10', name: 'Перегрев', d: '10 овердрайвов за один забег', r: 150 },
  { id: 'threat5', name: 'Угроза V', d: 'Победите на угрозе 5 или выше', r: 800, legacy: true },
  { id: 'endless30', name: 'Бессмертный', d: 'Продержитесь 30 минут', r: 1000, legacy: true },
  { id: 'relay3', name: 'Связист', d: 'Захватите 3 ретранслятора Роя за забег', r: 150 },
  { id: 'rx4', name: 'Химик', d: 'Вызовите 4 разные реакции за один забег', r: 150 },
  { id: 'link3', name: 'Оркестр', d: 'Соберите 3 связки орудий в одном забеге', r: 250 },
];

/* ---------- Заполнители, когда всё прокачано ---------- */
const FILLERS = [
  { id: 'f_heal', name: 'Полевой ремонт', d: 'Восстановить 35% прочности', color: '#5dff9b' },
  { id: 'f_scrap', name: 'Утилизация', d: '+30 лома', color: '#ffb43d' },
  { id: 'f_might', name: 'Сверхразгон: урон', d: 'Урон +4% (накапливается)', color: '#ff8a3d', st: { might: 0.04 } },
  { id: 'f_cdr', name: 'Сверхразгон: такт', d: 'Перезарядка −2% (накапливается)', color: '#3fe0ff', st: { cdr: 0.02 } },
  { id: 'f_hp', name: 'Сверхразгон: корпус', d: 'Прочность +12 (накапливается)', color: '#ff5d73', st: { maxHp: 12 } },
  { id: 'f_area', name: 'Сверхразгон: поле', d: 'Площадь +3% (накапливается)', color: '#b38bff', st: { area: 0.03 } },
];

const STATUSES = [
  { id: 'burn', name: 'Горение', color: '#ff7a2e', d: 'Урон каждые 0,5 с. Источники: огнемёт и пламя дюз.' },
  { id: 'chill', name: 'Холод', color: '#8fe8ff', d: 'Замедляет. Накопленный холод замораживает цель.' },
  { id: 'shock', name: 'Шок', color: '#c9a6ff', d: 'Оглушает обычную цель. Боссу оставляет короткую электрическую метку для реакции.' },
  { id: 'corrode', name: 'Коррозия', color: '#8dff6a', d: 'Цель получает больше урона от всех источников.' },
];
/* ---------- Комбинации ----------
   Реакции: два статуса на одной машине дают усиленный эффект (работают и на боссах — без оглушения).
   Связки: два орудия на одном корпусе меняют поведение друг друга; эволюции связку сохраняют. */
const REACTIONS = {
  thermo: { name: 'Термошок', a: 'burn', b: 'chill', col: '#ffd36b', d: 'Подожгите замороженную машину (боссу хватит холода) — взрыв льда и пламени: огромный урон по цели и осколки вокруг.' },
  plasma: { name: 'Плазменный пробой', a: 'burn', b: 'shock', col: '#ff9a5a', d: 'Шок по горящей машине: пламя прыгает по молниям на четыре соседние и поджигает их.' },
  thermite: { name: 'Термит', a: 'burn', b: 'corrode', col: '#ffe08a', d: 'Огонь по разъеденной броне: термитная вспышка и лужа расплава, которая жжёт и разъедает.' },
  super: { name: 'Сверхпроводник', a: 'chill', b: 'shock', col: '#9ff0ff', d: 'Шок по охлаждённой машине: ледяная молния бежит по пяти целям и быстро их замораживает.' },
  brittle: { name: 'Хрупкость', a: 'chill', b: 'corrode', col: '#c8ffd8', d: 'Разъеденная машина замерзает и раскалывается: тяжёлый урон и ледяные осколки вокруг.' },
  short: { name: 'Короткое замыкание', a: 'shock', b: 'corrode', col: '#c9a6ff', d: 'Шок по разъеденной машине: электрический взрыв по площади.' },
};
const COMBOS = Object.values(REACTIONS);
const LINKS = [
  { id: 'meteor', a: 'magnet', b: 'flamer', name: 'Метеоры', col: '#ff7a2e', d: 'Брошенные электромагнитом машины пылают на лету и взрываются огненным шаром.' },
  { id: 'focus', a: 'gravity', b: 'missiles', name: 'Фокус', col: '#b78bff', d: 'Ракеты сворачивают в сингулярность. В её поле урон взрыва ×1,65–2 по мере развития пары, радиус ×1,4. У Перехватчика налёта связка действует на наземный залп.' },
  { id: 'icebreak', a: 'rail', b: 'cryo', name: 'Ледокол', col: '#bff6ff', d: 'Рельса бьёт холодом и ищет охлаждённых. Урон растёт до ×2,5 по охлаждённой цели и до ×4 по замороженной. При попадании в замороженную цель разлетаются осколки льда.' },
  { id: 'support', a: 'blaster', b: 'drones', name: 'Огневая поддержка', col: '#7dffb0', d: 'Дроны повторяют каждый выстрел бластера по той же цели.' },
  { id: 'detonator', a: 'shock', b: 'mines', name: 'Детонатор', col: '#ffe066', d: 'Ударная волна подрывает мины, которых коснулась, — взрыв в полтора раза мощнее.' },
  { id: 'rustsaw', a: 'saw', b: 'nanites', name: 'Ржавые пилы', col: '#b8ff6a', d: 'Удар пилы выпускает облачко нанитов; разъеденные машины пила режет на 60% сильнее.' },
];

const TECHNIQUE_LINKS = {
  returnCut: {
    name: 'Обратный рез', color: '#a6ffd8', part: 'back', branch: 'G', weapon: 'trigon', bonus: 0.35,
    desc: 'Обратный пролёт рамки наносит на 35% больше урона обычным машинам в тормозном поле. Проведите рамку через зону на возврате.',
  },
  grenadeInterrupt: {
    name: 'Сбитый строй', color: '#ffe09a', part: 'legs', branch: 'F', weapon: 'grenadeLauncher', bonus: 0.25, window: 1.15,
    desc: 'Взрыв гранатомёта наносит на 25% больше урона машине в течение 1,15 с после оглушения Прерывателем.',
  },
  frozenCapture: {
    name: 'Холодный перехват', color: '#95e8ff', part: 'head', branch: 'E', weapon: 'cryo', auxiliary: { part: 'back', branch: 'J' },
    desc: 'Полная заморозка поднимает порог захвата Хакера на 30%. Замораживайте лучом или Криополем, чтобы успеть перехватить более крепкую машину.',
  },
};

const TIPS = [
  'Модули корпуса — это и есть трансформация. На МК-III каждый модуль ветвится — выбирайте под свою сборку.',
  `В кампании орудие ${WEAPON_MAX_LEVEL}-го уровня с подходящим модулем МК-III эволюционирует из золотого контейнера босса.`,
  'Овердрайв копится от уничтожений. Полная шкала — нажмите E или кнопку справа.',
  'Рывок (пробел) даёт неуязвимость на долю секунды. Им можно пролететь сквозь толпу.',
  'Пожиратели едят кристаллы опыта. Убейте его — и он вернёт всё с процентами.',
  'Ремонтники и щитоносцы делают толпу живучей. Убирайте их первыми.',
  'Реакции: два статуса на одной машине дают усиленный эффект — огонь + холод, шок + коррозия и ещё четыре пары.',
  'Связки: некоторые пары орудий меняют поведение друг друга. Карточка с меткой «СВЯЗКА» достроит пару.',
  'Контейнеры снабжения на карте прячут ремкомплекты, магниты и ЭМИ-бомбы.',
  'Каждые 4, 9, 15 и 22 ранга модулей робот достигает новой формы — и становится сильнее.',
];
