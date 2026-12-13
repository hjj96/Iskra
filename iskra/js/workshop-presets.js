'use strict';

const WORKSHOP_READY_BUILDS = [
  {
    id: 'tank', name: 'Бастион', color: '#e9b86a', sector: 'rust',
    description: 'Тяжёлая пушка и гусеничный таран.',
    state: {
      base: 'goliath',
      parts: {
        head: {rank: 3, branch: 'A'}, core: {rank: 5, branch: 'A'}, arms: {rank: 5, branch: 'A'},
        legs: {rank: 5, branch: 'A'}, back: {rank: 2, branch: null},
      },
      slots: {armL: {id: 'cannon', stage: 3}, armR: {id: 'beltgun', stage: 2}},
    },
  },
  {
    id: 'rocket', name: 'Ракета', color: '#55bcff', sector: 'orbit',
    description: 'Монотурбина, плечевые ракеты и дроны.',
    state: {
      base: 'iskra',
      parts: {
        head: {rank: 3, branch: 'C'}, core: {rank: 2, branch: null}, arms: {rank: 3, branch: 'B'},
        legs: {rank: 4, branch: 'E'}, back: {rank: 4, branch: 'C'},
      },
      slots: {shR: {id: 'missiles', stage: 3}, shL: {id: 'drones', stage: 2}},
    },
  },
  {
    id: 'snake', name: 'Змея', color: '#95ea6f', sector: 'hive',
    camera: {yaw: -1.32, pitch: 0.52},
    description: 'Нанорой разъедает броню, пила добивает.',
    state: {
      base: 'iskra',
      parts: {
        head: {rank: 3, branch: 'B'}, core: {rank: 2, branch: null}, arms: {rank: 2, branch: null},
        legs: {rank: 4, branch: 'G'}, back: {rank: 1, branch: null},
      },
      slots: {back: {id: 'nanites', stage: 3}, armL: {id: 'saw', stage: 2}},
    },
  },
  {
    id: 'fire', name: 'Феникс', color: '#ff795e', sector: 'rust',
    description: 'Огнемёт и щит с ответным взрывом.',
    state: {
      base: 'pepel',
      parts: {
        head: {rank: 3, branch: 'A'}, core: {rank: 4, branch: 'B'}, arms: {rank: 3, branch: 'A'},
        legs: {rank: 2, branch: null}, back: {rank: 2, branch: null},
      },
      slots: {armL: {id: 'flamer', stage: 3}},
    },
  },
  {
    id: 'pulse', name: 'Импульс', color: '#bd9aff', sector: 'cryo',
    camera: {yaw: -0.22, pitch: 0.34},
    description: 'Волна оглушает Рой и подрывает мины.',
    state: {
      base: 'razryad',
      parts: {
        head: {rank: 3, branch: 'C'}, core: {rank: 4, branch: 'C'}, arms: {rank: 4, branch: 'E'},
        legs: {rank: 2, branch: null}, back: {rank: 1, branch: null},
      },
      slots: {chest: {id: 'shock', stage: 3}, back: {id: 'mines', stage: 2}},
    },
  },
  {
    id: 'speed', name: 'Стриж', color: '#ffec68', sector: 'neon',
    description: 'Срыв атак и лазерный треугольник.',
    state: {
      base: 'osa',
      parts: {
        head: {rank: 3, branch: 'A'}, core: {rank: 1, branch: null}, arms: {rank: 2, branch: null},
        legs: {rank: 4, branch: 'F'}, back: {rank: 0, branch: null},
      },
      slots: {armR: {id: 'trigon', stage: 3}, armL: {id: 'blaster', stage: 2}},
    },
  },
].map(build => ({
  ...build,
  state: {
    ...build.state,
    parts: Object.fromEntries(Object.entries(build.state.parts).map(([key, part]) => [key, {...part, finish: build.id}])),
  },
}));

const WORKSHOP_PRESETS = [
  {
    name: 'Редут',
    state: {
      base: 'goliath',
      parts: {
        head: {rank: 1, branch: null}, core: {rank: 5, branch: 'A'},
        arms: {rank: 4, branch: 'A'}, legs: {rank: 5, branch: 'A'}, back: {rank: 2, branch: null},
      },
      slots: {
        armL: {id: 'blaster', stage: 4}, armR: null,
        shL: null, shR: {id: 'missiles', stage: 3}, back: null, chest: null,
      },
      family: 'fort', path: 'B',
    },
  },
  {
    name: 'Веретено',
    state: {
      base: 'iskra',
      parts: {
        head: {rank: 3, branch: 'C'}, core: {rank: 3, branch: 'D'},
        arms: {rank: 1, branch: null}, legs: {rank: 3, branch: 'E'}, back: {rank: 0, branch: null},
      },
      slots: {
        armL: null, armR: {id: 'saw', stage: 2},
        shL: null, shR: null, back: null, chest: null,
      },
      family: 'flywheel', path: 'A',
    },
  },
  {
    name: 'Тенётник',
    state: {
      base: 'razryad',
      parts: {
        head: {rank: 4, branch: 'B'}, core: {rank: 3, branch: 'C'},
        arms: {rank: 2, branch: null}, legs: {rank: 5, branch: 'C'}, back: {rank: 4, branch: 'B'},
      },
      slots: {
        armL: null, armR: {id: 'magnet', stage: 1},
        shL: {id: 'drones', stage: 2}, shR: null, back: {id: 'mines', stage: 3}, chest: null,
      },
      family: 'trapper', path: 'A',
    },
  },
  {
    name: 'Сапсан',
    state: {
      base: 'omega',
      parts: {
        head: {rank: 5, branch: 'A'}, core: {rank: 4, branch: 'B'},
        arms: {rank: 4, branch: 'B'}, legs: {rank: 4, branch: 'B'}, back: {rank: 5, branch: 'C'},
      },
      slots: {
        armL: {id: 'cryo', stage: 3}, armR: null,
        shL: null, shR: {id: 'arc', stage: 4}, back: null, chest: null,
      },
      family: 'interceptor', path: 'B',
    },
  },
];

const [rampart, spindle] = WORKSHOP_PRESETS;
const breach = {
  name: 'Пролом',
  state: {
    ...rampart.state,
    slots: {...rampart.state.slots, armL: {id: 'saw', stage: 4}},
  },
};
const carouselMines = {
  name: 'Карусель с минами',
  state: {
    base: 'razryad',
    parts: {
      head: {rank: 2, branch: null}, core: {rank: 3, branch: 'C'},
      arms: {rank: 4, branch: 'C'}, legs: {rank: 4, branch: 'E'}, back: {rank: 3, branch: 'B'},
    },
    slots: {
      armL: null, armR: null, shL: null, shR: null,
      back: {id: 'mines', stage: 3}, chest: {id: 'shock', stage: 3},
    },
    family: 'carousel', path: 'A',
  },
};
const carouselGravity = {
  name: 'Карусель с воронкой',
  state: {
    ...carouselMines.state,
    slots: {
      ...carouselMines.state.slots, shL: {id: 'missiles', stage: 3}, back: null,
      chest: {id: 'gravity', stage: 3},
    },
  },
};
const swift = {
  name: 'Стриж',
  state: {
    ...spindle.state,
    slots: {...spindle.state.slots, armR: {id: 'trigon', stage: 2}},
  },
};

const thermal = {
  name: 'Холодный контур',
  state: {
    base: 'iskra',
    parts: {
      head: {rank: 2, branch: null}, core: {rank: 3, branch: 'B'},
      arms: {rank: 3, branch: 'B'}, legs: {rank: 3, branch: 'B'}, back: {rank: 5, branch: 'F'},
    },
    slots: {
      armL: null, armR: {id: 'cryo', stage: 2}, shL: {id: 'missiles', stage: 1},
      shR: null, back: null, chest: null,
    },
    family: 'shuttle', path: 'A',
  },
};
const footing = {
  name: 'Шлюзовая опора',
  state: {
    base: 'goliath',
    parts: {
      head: {rank: 2, branch: null}, core: {rank: 5, branch: 'E'},
      arms: {rank: 3, branch: 'B'}, legs: {rank: 3, branch: 'A'}, back: {rank: 2, branch: null},
    },
    slots: {
      armR: {id: 'blaster', stage: 2}, shL: {id: 'missiles', stage: 2},
    },
    family: null, path: 'A',
  },
};
const intercept = {
  name: 'Перехват',
  state: {
    base: 'iskra',
    parts: {
      head: {rank: 5, branch: 'E'}, core: {rank: 2, branch: null},
      arms: {rank: 2, branch: null}, legs: {rank: 3, branch: 'D'}, back: {rank: 1, branch: null},
    },
    slots: {armR: {id: 'blaster', stage: 1}},
    family: null, path: 'A',
  },
};
const contour = {
  name: 'Контур',
  state: {
    base: 'iskra',
    parts: {
      head: {rank: 3, branch: 'E'}, core: {rank: 2, branch: null},
      arms: {rank: 2, branch: null}, legs: {rank: 3, branch: 'B'}, back: {rank: 5, branch: 'G'},
    },
    slots: {armR: {id: 'blaster', stage: 1}, armL: {id: 'cryo', stage: 2}},
    family: null, path: 'A',
  },
};
const interruption = {
  name: 'Срыв атаки',
  state: {
    base: 'iskra',
    parts: {
      head: {rank: 1, branch: null}, core: {rank: 2, branch: null},
      arms: {rank: 2, branch: null}, legs: {rank: 5, branch: 'F'}, back: {rank: 2, branch: null},
    },
    slots: {armR: {id: 'blaster', stage: 1}},
    family: null, path: 'A',
  },
};
const clearance = {
  name: 'Расчистка',
  state: {
    base: 'iskra',
    parts: {
      head: {rank: 1, branch: null}, core: {rank: 2, branch: null},
      arms: {rank: 5, branch: 'E'}, legs: {rank: 2, branch: null}, back: {rank: 2, branch: null},
    },
    slots: {back: {id: 'mines', stage: 2}},
    family: null, path: 'A',
  },
};
const ambush = {
  name: 'Засада',
  state: {
    base: 'iskra',
    parts: {
      head: {rank: 2, branch: null}, core: {rank: 1, branch: null},
      arms: {rank: 2, branch: null}, legs: {rank: 3, branch: 'B'}, back: {rank: 5, branch: 'H'},
    },
    slots: {armR: {id: 'cryo', stage: 1}},
    family: null, path: 'A',
  },
};
const cascadeTrial = {
  name: 'Цепная реакция',
  state: {
    base: 'iskra',
    parts: {
      head: {rank: 5, branch: 'F'}, core: {rank: 2, branch: null},
      arms: {rank: 2, branch: null}, legs: {rank: 2, branch: null}, back: {rank: 3, branch: 'H'},
    },
    slots: {back: {id: 'mines', stage: 1}},
    family: null, path: 'A',
  },
};
const returnRun = {
  name: 'Обратный ход',
  state: {
    base: 'iskra',
    parts: {
      head: {rank: 2, branch: null}, core: {rank: 2, branch: null},
      arms: {rank: 2, branch: null}, legs: {rank: 4, branch: 'E'}, back: {rank: 1, branch: null},
    },
    slots: {armR: {id: 'trigon', stage: 4}},
    family: null, path: 'A',
  },
};
const beltChange = {
  name: 'Смена ленты',
  state: {
    base: 'iskra',
    parts: {
      head: {rank: 1, branch: null}, core: {rank: 1, branch: null},
      arms: {rank: 3, branch: 'C'}, legs: {rank: 0, branch: null}, back: {rank: 3, branch: 'G'},
    },
    slots: {armR: {id: 'beltgun', stage: 4}},
    family: null, path: 'A',
  },
};
const barrelRecoil = {
  name: 'Откат ствола',
  state: {
    base: 'goliath',
    parts: {
      head: {rank: 1, branch: null}, core: {rank: 3, branch: 'E'},
      arms: {rank: 3, branch: 'A'}, legs: {rank: 1, branch: null}, back: {rank: 0, branch: null},
    },
    slots: {armL: {id: 'cannon', stage: 4}},
    family: null, path: 'A',
  },
};
const mineTrail = {
  name: 'Минный след',
  state: {
    base: 'osa',
    parts: {
      head: {rank: 0, branch: null}, core: {rank: 1, branch: null},
      arms: {rank: 4, branch: 'E'}, legs: {rank: 4, branch: 'B'}, back: {rank: 5, branch: 'I'},
    },
    slots: {},
    family: null, path: 'A',
  },
};
const lobbedFire = {
  name: 'Навесной огонь',
  state: {
    base: 'iskra',
    parts: {
      head: {rank: 1, branch: null}, core: {rank: 2, branch: null},
      arms: {rank: 2, branch: null}, legs: {rank: 1, branch: null}, back: {rank: 1, branch: null},
    },
    slots: {armR: {id: 'grenadeLauncher', stage: 4}},
    family: null, path: 'A',
  },
};
const coldBeam = {
  name: 'Холодный луч',
  state: {
    base: 'iskra',
    parts: {
      head: {rank: 1, branch: null}, core: {rank: 1, branch: null},
      arms: {rank: 3, branch: 'A'}, legs: {rank: 0, branch: null}, back: {rank: 3, branch: 'F'},
    },
    slots: {armR: {id: 'cryo', stage: 4}},
    family: null, path: 'A',
  },
};
const frostLine = {
  name: 'Ледяной рубеж',
  state: {
    base: 'iskra',
    parts: {
      head: {rank: 1, branch: null}, core: {rank: 1, branch: null},
      arms: {rank: 1, branch: null}, legs: {rank: 0, branch: null}, back: {rank: 5, branch: 'J'},
    },
    slots: {armL: {id: 'flamer', stage: 1}},
    family: null, path: 'A',
  },
};
const seismicHammer = {
  name: 'Сейсмический молот',
  state: {
    base: 'goliath',
    parts: { core: {rank: 1, branch: null}, legs: {rank: 3, branch: 'A'} },
    slots: {chest: {id: 'shock', stage: 4}},
    family: null, path: 'A',
  },
};
WORKSHOP_PRESETS.push(breach, carouselMines, carouselGravity, swift, thermal, footing, intercept, contour, interruption, clearance, ambush, cascadeTrial, returnRun, beltChange, barrelRecoil, mineTrail, lobbedFire, coldBeam, frostLine, seismicHammer);

const WORKSHOP_ABILITY_TRIALS = [
  { id: 'hack', title: 'Взлом', preset: intercept, focus: 'head', search: 'взлом захват перехват хакер',
    tip: 'Подойдите к наземной машине с низкой прочностью. Союзник получит мятную шкалу и вступит в бой.' },
  { id: 'stun', title: 'Оглушение', preset: interruption, focus: 'legs', search: 'оглушение срыв атаки прерывание',
    tip: 'Останьтесь лицом к Рогачу. Когда он готовит таран, удар шасси сорвёт разгон.' },
  { id: 'slow', title: 'Замедление', preset: contour, focus: 'back', search: 'замедление замедлитель тормозное поле',
    tip: 'Подпустите машину и отойдите. Тормозное поле останется на полу, а противник внутри замедлится.' },
  { id: 'grenade', title: 'Гранатомёт', preset: lobbedFire, focus: 'slot:armR', search: 'гранатомёт гранаты навесной огонь',
    tip: 'Смотрите на ромб на полу. Заряд летит по дуге, а «Двухтактный залп» добавляет второй взрыв в соседнем проходе.' },
  { id: 'boomerang', title: 'Лазерный бумеранг', preset: returnRun, focus: 'slot:armR', search: 'бумеранг лазерный треугольник обратный ход возвращение',
    tip: 'После броска сместитесь вбок. Треугольник возвращается к руке и может поразить врагов на обратной дуге.' },
  { id: 'guard', title: 'Перехват снарядов', focus: 'slot:chest', search: 'щит заслон створа иглы отражение перехват снарядов',
    scene: WORKSHOP_BENCHMARKS.find(item => item.id === 'crossfire'),
    preset: { state: { base: 'iskra', parts: {}, slots: { chest: { id: 'deflector', stage: 3, level: 7 } } } },
    tip: 'Останьтесь лицом к стрелку. Передняя створка погасит обычный снаряд и начнёт перезарядку.' },
];

// Each pair uses the same frame, part ranks and weapon stages so players can
// compare what the weapons do with the same movement and body upgrades.
const WORKSHOP_ROUTE_EXAMPLES = [
  {
    name: 'Тяжёлые руки и ракеты',
    lesson: 'После ракетного залпа пробейте край группы гусеничным тараном.',
    variants: [
      {...rampart, focus: 'slot:shR', tip: 'Держитесь на расстоянии, пока ракеты и пробивающие сферы бластера разбирают плотную группу.'},
      {...breach, focus: 'slot:shR', tip: 'После залпа сместитесь вдоль края группы. Диски пилорамы рикошетят от краёв экрана и возвращаются в бой.'},
    ],
  },
  {
    name: 'Многорук и контроль толпы',
    lesson: 'Соберите врагов с одной стороны и сместитесь по дуге. Четыре мини-пушки продолжат стрелять на ходу.',
    variants: [
      {...carouselMines, focus: 'arms', tip: 'Отступите за поставленные мины и дождитесь «Детонатора». Ударная волна подрывает мины, которых касается.'},
      {...carouselGravity, focus: 'arms', tip: 'Обойдите воронку сбоку. «Фокус» направляет ракеты в сингулярность и усиливает взрыв.'},
    ],
  },
  {
    name: 'Монотурбина и оружие на ходу',
    lesson: 'Двигайтесь поперёк потока врагов во время броска, чтобы изменить путь возвращающегося оружия.',
    variants: [
      {...spindle, focus: 'legs', tip: 'После броска пилы сместитесь вдоль края толпы. Диск возвращается к руке и задевает машины на обратном пути.'},
      {...swift, focus: 'legs', tip: 'Пока рамка летит вперёд, сместитесь на другую сторону группы. На возврате треугольник направится к руке.'},
    ],
  },
];
