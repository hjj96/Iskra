'use strict';

const WORKSHOP_LIMB_CATALOG = {
  arms: {
    A: {
      name: 'Тяжёлые орудия', mount: 'Плечевой шарнир соединён с локтем коротким звеном. При установке модуль заменяет кисть и продолжает линию предплечья.',
      stages: ['Один округлый кожух под открытым локтем.', 'Расширенное предплечье заканчивается тёмной манжетой.', 'Массивный кожух сужается у локтя. При выстреле рука отклоняется целиком.']
    },
    B: {
      name: 'Скорострельные', mount: 'Лёгкая плечевая секция держит вращающийся барабан за локоть. Манжета на торце барабана удерживает сменный модуль.',
      stages: ['Трёхлопастной барабан у запястья, с просветами между лопастями.', 'За барабаном появляется наружный магазин с широким скосом.', 'Барабан получает четыре длинных сегмента, магазин — высокую вилку подачи.']
    },
    C: {
      name: 'Многорук', mount: 'Верхняя пара держится на поперечине корпуса, нижняя на тазовой балке. У каждой руки своя плечевая ось, локоть и встроенная мини-пушка.',
      stages: ['Две лёгкие руки раскрываются за основными плечами. Всего четыре руки.', 'Ещё две лёгкие руки выходят по бокам талии. Всего шесть рук.', 'На верхних руках появляются спаренные мини-пушки с отдельными осями наведения. Шесть рук, шесть мини-пушек.']
    },
    D: {
      name: 'Захваты', mount: 'Две челюсти сходятся на свободном запястье. При установке модуля захват убирается.',
      stages: ['Две угловатые челюсти образуют V-образный просвет за запястьем.', 'Челюсти шире, внутренние зубья получают отдельные контрастные накладки.', 'Появляются выносная пята привода и парные тяги, расходящиеся к основаниям челюстей.']
    },
    E: {
      name: 'Толкатель', mount: 'Кожух привода держится на двух коротких опорах над наружным краем предплечья. Шток и рабочие пяты ходят вдоль руки.',
      stages: ['На правой руке один короткий шток выдвигает цельную поперечную пяту.', 'На обеих руках две щеки с открытым зазором опираются на общую тягу.', 'Две широкие щеки сильнее выходят вперёд. Между ними видна поперечина привода.']
    },
    F: {
      name: 'Гранатомёт', mount: 'Короткая пусковая чашка сидит на поперечной оси в отдельном пазу предплечья. Торцевая муфта остаётся доступной для сменного модуля.',
      stages: ['На левом предплечье одна наклонная чашка с тёмным устьем.', 'У чашки шире обод. Две короткие щеки люльки держат её ось.', 'Вторая чашка стоит на правой руке. При залпе пусковые чашки откатываются по очереди.']
    }
  },
  legs: {
    A: {
      name: 'Гусеницы', mount: 'Тазовый фланец опирается на поперечную балку между двумя лентами.',
      stages: ['Две длинные низкие ленты с открытыми крайними катками.', 'Боковые бронеюбки закрывают верх лент и оставляют низ свободным.', 'Поперёк носа траков выдвигается цельный таранный клин со скошенной гранью.']
    },
    B: {
      name: 'Дюзы', mount: 'Две разнесённые поворотные стойки висят на одной тазовой балке.',
      stages: ['Два самостоятельных гранёных сопла и просвет между стойками.', 'На внешней стороне каждой стойки появляется короткая поворотная дюза.', 'Стойки раскрывают боковые фазовые лопатки. Два основных сопла остаются раздельными.']
    },
    C: {
      name: 'Паучьи лапы', mount: 'Под поворотным фланцем висит низкая несущая рама. Лапы выходят из её боковин, кисти работают выше коленных осей.',
      stages: ['Три пары опор. От бедра до круглого колена идёт один широкий рычаг, ниже одна голень и короткий башмак.', 'Шесть голеней заканчиваются длинными загнутыми когтями.', 'Удлинённая рама несёт восемь лап. Передняя и задняя пары расходятся по глубине, между ними две боковые пары с коротким ходом.']
    },
    D: {
      name: 'Шагающие опоры', mount: 'Два бедренных шарнира под краями таза. Обратное колено передаёт вес на разнесённые подошвы.',
      stages: ['Открытое обратное колено и длинная стопа, направленная вперёд.', 'Кнаружи от каждого колена виден толстый наклонный амортизатор.', 'За пяткой раскрывается опорная шпора, спереди стопа разделяется на два широких пальца.']
    },
    E: {
      name: 'Монотурбина', mount: 'Единственный осевой кардан под тазом. Одна наружная юбка и одно рабочее сопло.',
      stages: ['Короткая шейка несёт один гранёный колокол с тёмным устьем.', 'На колоколе появляется широкий светлый обод. Две оси ярма держат его при наклоне.', 'Четыре реверсивные створки раскрываются при торможении и складываются вдоль обода на ходу.']
    },
    F: {
      name: 'Прерыватель', mount: 'Опоры закреплены в задней части штатных стоп. Видимая поперечная ось задаёт ход каждой пятки.',
      stages: ['На правой стопе за осью стоит один контактный башмак.', 'Две узкие пятки повторяют движения штатных стоп и работают парой.', 'Под обеими осями более широкие башмаки. При импульсе они резко опускаются и возвращаются.']
    },
    G: {
      name: 'Змеиный привод', mount: 'Поворотный воротник под тазом держит пять звеньев. Корпус наводится независимо от хвоста.',
      stages: ['Пять коробчатых звеньев повторяют путь робота.', 'Звенья получают широкие боковые пластины. Между ними видны шарниры.', 'Передние секции усилены, последняя заканчивается стреловидным килем.']
    }
  }
};


// The original frame scales the limbs by its own proportions. These captions
// describe the visible foundation even when a weapon replaces the free hand.
const WORKSHOP_LIMB_BASE = {};
const workshopLimbProfiles = {
  iskra: ['Универсальное прямое предплечье.', 'Стопа обычной ширины с прямоугольным носком.'],
  razryad: ['Тонкая рука энергетической основы.', 'Узкая стопа под тонкой стойкой.'],
  goliath: ['Широкая рука тяжёлой основы.', 'Очень широкая подошва и толстая голень.'],
  osa: ['Самое узкое плечо из шести основ.', 'Самая узкая подошва с коротким острым носком.'],
  pepel: ['У предплечья выступает низкий гранёный теплозащитный экран.', 'За подошвой выступает квадратная пята.'],
  omega: ['У предплечья острое продольное ребро.', 'Подошва сужается к скошенному носку.']
};
for (const [id, [upper, lower]] of Object.entries(workshopLimbProfiles)) {
  WORKSHOP_LIMB_BASE[id] = {
    arms: [
      upper + ' Открытый локоть, лёгкое запястье с двумя короткими зубцами.',
      upper + ' Предплечье и локоть шире. На свободном запястье стоит гранёная кисть.',
      upper + ' У боковой грани предплечья новая наклонная накладка.'
    ],
    legs: [
      lower + ' Два узких сегмента соединены компактным коленом.',
      lower + ' Укрупнены коленные оси, подошва длиннее, шире бёдра.',
      lower + ' Перед бедром выступает бронеплита, на кончике стопы виден светлый поперечный порог.'
    ]
  };
}

// Shared by the game and iOS exporters. A fork belongs to the removable
// module, so swapping a disk for a lens never swaps or moves the wrist.
function workshopWristProfile(id) {
  if (!id) return 'empty';
  return id === 'saw' || id === 'trigon' ? 'fork' : 'inline';
}

function workshopArmSection(width, depth, bevel) {
  return [
    [-width + bevel, -depth], [width - bevel, -depth], [width, -depth + bevel],
    [width, depth - bevel], [width - bevel, depth], [-width + bevel, depth],
    [-width, depth - bevel], [-width, -depth + bevel]
  ];
}

function workshopLimbPivot(m, radius, halfWidth) {
  m.push();
  m.ry(Math.PI / 2);
  m.cyl(radius, radius, -halfWidth, halfWidth, 8, 'd');
  m.pop();
}

// Cast arm shells have one rounded outside contour, like the original hero's load-bearing sleeves.
function workshopArmSleeve(m, width, depth, low, high, tone, taper = 1) {
  m.push();
  m.sc(width, depth, 1);
  const sleeve = m.cyl(1, taper, low, high, 10, tone);
  // Narrow facets of a rotating forearm belong to one continuous shell.
  if (tone === 'l') for (const face of sleeve.s) face.armPlate = true;
  m.pop();
  return sleeve;
}

function workshopHeavyInsert(m, rank, variant) {
  const y = rank === 5 ? 3.16 : 2.67;
  const plate = m.box(-1.65, y - .69, -6.85, 1.65, y, -3.37, 'm');
  paintModuleRarity(m, plate[3], variant, [0,y,-5.11], [1.32,0,0], [0,0,1.27]);
}

function workshopFeedDrum(m, rank, side, ps, fire) {
  const count = rank === 5 ? 4 : 3;
  const angle = ps.static ? 0.21 : (ps.t || 0) * 1.15 + fire * 1.45;
  m.cyl(2.15, 2.35, -7.8, -1.3, 8, 'd');
  for (let i = 0; i < count; i++) {
    m.push();
    m.rz(angle + i * TAU / count);
    m.t(rank === 5 ? 2.45 : 2.05, 0, 0);
    workshopArmSleeve(m,.85,rank===5?1.42:1.20,-8.1,-2.25,'l');
    m.pop();
  }
  if (rank < 4) return;
  const edge = side * (rank === 5 ? 5.15 : 4.35);
  m.prism([[-4.7, -4.85], [-4.65, -2.1], [-1.45, -0.75], [0.15, -2.35], [-0.5, -5.75]],
    Math.min(side, edge), Math.max(side, edge), 'x', 'm');
  if (rank === 5) {
    m.prism(workshopArmSection(3.8, 2.3, 0.8), -8.05, -6.45, 'z', 'm');
    m.strut([edge, -2.6, -3.1], [edge, -3.4, -6.85], 0.95, 0.7, 6, 'l');
    m.strut([side * 2.0, -2.9, -3.0], [side * 2.35, -3.1, -6.85], 0.9, 0.65, 6, 'l');
  }
}

function workshopClaws(m, rank, swing) {
  const spread = 2.85 + (rank - 3) * 0.82;
  const close = swing * 0.8;
  m.t(0, 0, -9);
  workshopLimbPivot(m, 1.8, 2.05);
  for (const jaw of [-1, 1]) {
    m.push();
    m.t(jaw * 1.2, 0, 0);
    m.ry(jaw * close);
    const width = rank >= 4 ? 1.22 : 0.86;
    const root = [jaw * 0.12, 0, -0.15];
    const kink = [jaw * spread, 0, -2.75];
    const tip = [jaw * (spread - 1.25), 0, [-5.4, -7.45, -8.55][rank - 3]];
    m.strut(root, kink, 1.25, width, 5, 'm');
    m.strut(kink, tip, width, 0.56, 5, 'l');
    if (rank >= 4) {
      const bite = [tip[0] - jaw, 0, tip[2] + 0.7];
      m.strut(tip, bite, 0.68, 0.22, 5, 'a');
    }
    m.pop();
  }
  if (rank === 5) {
    m.prism([[-4.75, -1.2], [-4.4, 1.8], [-2.0, 3.1], [-0.65, 2.15], [-0.65, -1.45]], -2.15, 2.15, 'x', 'm');
    for (const jaw of [-1, 1]) m.strut([jaw * 0.85, -4.0, 1.55], [jaw * 4.65, -1.05, -2.35], 0.97, 0.68, 5, 'l');
  }
}

function workshopShovePad(m, side, suffix, width, depth, rank, thrust) {
  const x = width - 0.57, y = Math.max(depth + 1.36, 3.48);
  const stroke = (rank === 3 ? 0.64 : rank === 4 ? 0.99 : 1.48) * thrust;
  const color = mixHex(SHOVE_COLOR, '#f4ffff', thrust * 0.68);
  m.push(); m.sc(side, 1, 1);
  // Both supports rise from the sleeve before turning over the side saddle.
  const support = [[-0.38, depth * 0.72], [0.34, depth * 0.72],
    [0.34, y - 0.46], [x + 0.28, y - 0.46], [x + 0.28, y + 0.22],
    [-0.38, y + 0.22]];
  for (const z of [-2.53, -3.51]) m.prism(support, z - 0.44, z + 0.41, 'z', 'd');
  m.t(x, y, 0);
  m.mark('shoveMount' + suffix, 0, 0, -3.35);
  m.cyl(0.71, 0.67, -4.91, -2.20, 8, 'm');
  m.cyl(0.37, 0.37, -6.42 - stroke, -4.48, 8, 'd');
  m.t(0, 0, -6.28 - stroke);

  if (rank === 3) {
    const plate = m.prism(workshopArmSection(0.97, 0.57, 0.22), -0.63, 0.32, 'z', 'l');
    plate.b.signalColor = mixHex('#263d55', color, 0.24 + thrust * 0.51);
    m.anchor('shovePad' + suffix, 0, 0, -0.65, 0, 0, -1, plate.b);
  } else {
    const rail = rank === 5 ? 1.39 : 1.08;
    const span = rank === 5 ? 1.48 : 1.19;
    const gap = rank === 5 ? 0.40 : 0.27;
    const tip = rank === 5 ? -0.72 : -0.53;
    m.box(-rail, -0.39, -0.11, rail, 0.38, 0.48, 'm');
    for (const jaw of [-1, 1]) {
      const left = Math.min(jaw * gap, jaw * span);
      const right = Math.max(jaw * gap, jaw * span);
      const plate = m.prism([[left, -0.57], [right - 0.16, -0.57], [right, -0.32],
        [right, 0.50], [left + 0.16, 0.50], [left, 0.28]], tip, 0.22, 'z', 'l');
      plate.b.signalColor = mixHex('#263d55', color, (rank === 5 ? 0.34 : 0.24) + thrust * 0.49);
      if (jaw > 0) m.anchor('shovePad' + suffix, (left + right) * 0.5, 0, tip - 0.02, 0, 0, -1, plate.b);
    }
  }
  m.pop();
}

function workshopGrenadeLauncher(m, side, suffix, sleeveDepth, rank, recoil, underside) {
  const wide = rank >= 4;
  const width = wide ? 1.50 : 1.12;
  const radius = wide ? 1.64 : 1.29;
  const mouth = wide ? -4.30 : -3.84;
  const stand = 2.10;
  const baseY = sleeveDepth + stand;
  const baseZ = -3.0;
  m.push();
  // A rotating flame head sweeps above the forearm. The same plate fits its lower rail.
  if (underside) m.sc(1, -1, 1);
  m.t(-side * 0.74, baseY, baseZ);
  // The mounting plate overlaps the sleeve and holds both ends of the short axle.
  const footing = -sleeveDepth * 0.44 - stand;
  const inner = -side * width, outer = side * (width - 0.30);
  m.prism([[footing, -1.53], [0.3, -1.08], [0.81, -0.35], [0.56, 0.73], [footing, 0.68]],
    Math.min(inner, outer), Math.max(inner, outer), 'x', 'd');
  m.mark('grenadeMount' + suffix, 0, 0, 0);
  workshopLimbPivot(m, wide ? 0.94 : 0.69, width + 0.22);
  if (wide) for (const cheek of [-1, 1]) {
    m.push(); m.t(cheek * 1.32, 0, 0);
    m.prism([[-0.58, -0.65], [0.95, -0.43], [1.01, 0.31], [0.27, 1.03], [-0.59, 0.83]],
      -0.39, 0.39, 'x', 'm');
    m.pop();
  }

  m.rx((underside ? 0.30 : 0.68) + recoil * 0.18);
  m.t(0, 0, recoil * 0.63);
  m.cyl(radius * 0.96, radius * 0.7, mouth + 0.50, 0.66, 12, 'm');
  const recess = m.cyl(radius * 0.68, radius * 0.68, mouth + 0.23, mouth + 0.66, 12, 'd').cap0;
  recess.signalColor = mixHex('#202d40', GRENADE_COLOR, 0.27 + recoil * 0.64);
  const rimRadius = radius + (wide ? 0.31 : 0.15);
  const rimWidth = wide ? 0.51 : 0.37;
  workshopFormArc(m, rimRadius, rimWidth, mouth, mouth + (wide ? 0.82 : 0.58), 'z', 0, TAU, 12, 'l');
  m.anchor('grenadePort' + suffix, 0, 0, mouth - 0.025, 0, 0, -1, recess);
  m.pop();
}

// An exporter may supply a casting. The kinematics, slot ownership, and
// wrist basis are shared even when the mesh around the links is different.
function workshopArms(m, L, ly, ps, casting = null) {
  const { rank, branch, variant: variantId } = L.parts.arms;
  const family = rank >= 3 ? branch : null;
  const heavy = family === 'A';
  const variant = variantId && (heavy || family==='C') ? moduleVariant(heavy?'heavyarms':'multiarms',variantId) : null;
  const sockets = ps.mounts || [];
  const scale = styleOf(L).arms;
  const shoveAge = ps.t - L.shoveFiredAt;
  const thrust = family === 'E' && !ps.static && shoveAge >= 0 && shoveAge < 0.38
    ? ease.outCubic(seg(shoveAge, 0, 0.063)) * (1 - ease.inOutCubic(seg(shoveAge, 0.12, 0.38))) : 0;
  const legacyGrenade = family === 'F' && !sockets.some(w => baseOf(w) === 'grenadeLauncher');
  const grenadeAge = ps.t - L.grenadeFiredAt;
  const grenadeRecoil = legacyGrenade && !ps.static && grenadeAge >= 0 && grenadeAge < 0.27
    ? ease.outCubic(seg(grenadeAge, 0, 0.046)) * (1 - ease.inOutCubic(seg(grenadeAge, 0.09, 0.27))) : 0;
  const width = casting?.width ?? (heavy ? [3.35, 4.13, 5.1][rank - 3] :
    family === 'B' ? 3.0 : family === 'D' ? 2.55 : [1.9, 2.3, 2.65][Math.min(rank, 2)] * scale);
  const upperWidth = casting?.upperWidth ?? (heavy ? 2.75 : [1.8, 2.1, 2.38][Math.min(rank, 2)] * scale);
  const depth = casting?.depth ?? 1.72 * scale;
  // Reserve lateral clearance for the folded forearm; the axle begins inside
  // the torso and reaches into the shoulder pivot for every chassis width.
  const shoulderOffset = casting?.offset ?? Math.max(2.25, upperWidth + 0.5, width * 0.82 + 0.52);
  m.mark('arms', ly.tw + shoulderOffset, 0, 23);

  for (const side of [-1, 1]) {
    const suffix = side > 0 ? 'R' : 'L';
    const slot = 'arm' + suffix;
    const installed = sockets.find(weapon => weapon.slot === slot);
    const visible = installed && !installed.hidden ? installed : null;
    const occupied = workshopWristProfile(installed && baseOf(installed)) !== 'empty';
    // Hidden modules still own the socket during assembly and in split-layer art.
    const aiming = occupied && ps.armed !== false;
    const fire = visible?.anim?.fire || 0;
    const walk = ps.static ? 0 : Math.sin((ps.wp || 0) + (side > 0 ? Math.PI : 0)) * 0.31 * (ps.mv || 0);
    const siege = heavy && rank === 5 && ps.siege;
    // On the spider carriage free forearms hang in front of the chest.
    // Its leg ring can then turn independently beneath both wrists.
    const spider = ly.spider;
    const aimingPitch = casting?.aimPitch ?? (heavy ? .98 : 1.24);
    const pitch = aiming ? aimingPitch - fire * 0.12 : occupied ? .55 + walk * .2 :
      spider ? 0.42 + walk * 0.36 : 0.13 + walk;
    const yaw = aiming ? -side * (siege ? 0.17 : 0.05) : 0;
    // The carrier belongs to the torso-facing half of a joint. The arm turns
    // about its physical centre, even in the frame where a weapon is revealed.
    m.side = 0;
    m.armSeatSide = side;
    m.push();
    m.t(side * (ly.tw - 1.25), 0, 30);
    m.mark('armSeat' + suffix, 0, 0, 0);
    m.ry(side * Math.PI / 2);
    if (casting) casting.axle(m);
    else if (heavy) {
      const bearing = shoulderOffset + 1.25;
      const collarEnd = bearing - 2.82;
      m.cyl(2.70, 2.79, 0, collarEnd, 10, 'm');
      const flange = m.cyl(2.82, 2.82, collarEnd - .38, collarEnd + .22, 10, 'l');
      flange.cap1.signalColor = '#79898e';
      m.cyl(1.47, 1.47, collarEnd - .18, bearing + .16, 8, 'd');
    } else {
      m.cyl(2.12, 2.25, 0, shoulderOffset + 1.3, 8, 'd');
    }
    m.pop();
    m.armSeatSide = 0;
    m.side = side;
    m.push();
    m.t(side * (ly.tw + shoulderOffset), 0, 30);
    m.mark('j' + suffix, 0, 0, 0);
    m.push();m.rz(yaw);m.rx(pitch);
    if (casting) casting.shoulder(m);
    else if (heavy) workshopLimbPivot(m,3.55,2.50);
    else workshopLimbPivot(m, 2.65 * Math.sqrt(scale), Math.max(1.82, upperWidth + .08));
    m.pop();
    m.rz(yaw);
    m.rx(pitch);
    // Recess both sleeve ends behind the disks throughout the swing.
    if (casting) casting.upper(m);
    else workshopArmSleeve(m, heavy ? 2.44 : upperWidth, heavy ? 2.05 : 1.6 * scale,
      heavy ? -6.95 : -7.9, -1.45, L.parts.arms.finish ? 'armor' : 'm', heavy ? .86 : .92);
    m.strut([0, 0, heavy?-6.75:-7.45], [0, 0, -9.65], 1.28, 1.36, 6, 'd');
    m.t(0, 0, -9);
    m.mark('e' + suffix, 0, 0, 0);
    if (casting) casting.elbow(m);
    else if (heavy) workshopLimbPivot(m,2.62,2.83);
    else workshopLimbPivot(m, 1.85 + Math.min(rank, 2) * 0.13, Math.max(1.85, upperWidth + .08));
    // The long claw tips need a little more lift above the spider's outside knees.
    const restingElbow = occupied ? .79 - walk * .14 : spider ? (family==='D'?1.22:1.04)-walk*.14 : (casting?.elbowBend ?? .32)-walk*.28;
    // Keep a level line from elbow to tip above the track guard.
    m.rx(aiming ? Math.PI / 2 - aimingPitch : restingElbow);
    if (casting) casting.forearm(m, side, variant, ps, fire);
    else if (heavy) {
      // One tapered casting replaces the separate cuff, piston and cover.
      // Its narrow end meets the moving joint and the wrist stays at -9.
      workshopArmSleeve(m,width,rank===5 ? 3.23 : 2.72,-8.03,-1.96,'m',.74);
      if (variant) workshopHeavyInsert(m, rank, variant);
    } else if (family === 'B') workshopFeedDrum(m, rank, side, ps, fire);
    else {
      workshopArmSleeve(m,width,family==='D'?2.0:1.72*scale,-7.8,-1.55,'l',.88);
      if (!family && L.robot === 'pepel') {
        const x1 = side * (width - 0.22), x2 = side * (width + 0.8);
        m.prism([[-2.25, -2.45], [1.2, -1.55], [1.85, -3.4], [-0.4, -5.25], [-2.45, -4.25]],
          Math.min(x1, x2), Math.max(x1, x2), 'x', 'd');
      }
      if (!family && L.robot === 'omega') {
        m.prism([[-1.1, -1.4], [-1.35, -2.8], [0, -7.65], [1.35, -2.8], [1.1, -1.4]],
          1.25, 2.45, 'y', 'm');
      }
      if (rank === 2) {
        const edge = side * (width + 1);
        m.prism([[-1.6, -2.0], [1.6, -2.8], [0.6, -7.1], [-1.2, -6.0]],
          Math.min(side * (width - 0.25), edge), Math.max(side * (width - 0.25), edge), 'x', 'm');
      }
    }
    if (!occupied && !casting) {
      m.strut([0, 0, -7.45], [0, 0, -9], 1.25, 1.35, 6, 'd');
      if (heavy) m.prism(workshopArmSection(2.47, 1.69, .62), -8.97, -7.56, 'z', 'm');
    }
    m.mark('wr' + suffix, 0, 0, -9);

    const dockZ = occupied ? -10.85 : -9;
    m.hostSlot = slot;
    m.mark('dock' + suffix, 0, 0, dockZ);
    m.mark('socket_' + slot, 0, 0, dockZ);
    // After the -π/2 rotation below, local +Y runs down the forearm and
    // local +Z is the wrist's +Y. Preserve both axes in every motion sample.
    m.mark('wristAcross' + suffix, 1, 0, dockZ);
    m.mark('wristUp' + suffix, 0, 1, dockZ);
    if (casting) casting.hand(m, occupied, dockZ, ps);
    else if (occupied) {
      const joint = heavy ? workshopArmSection(2.86, 2.19, .75)
        : workshopArmSection(Math.min(width, 2.06), 1.53, .48);
      m.prism(joint, dockZ - .12, -7.58, 'z', 'd');
    } else if (family === 'D') {
      m.push();
      workshopClaws(m, rank, Math.min(1, (ps.kick || 0) * 2.8));
      m.pop();
    } else {
      if (rank === 0) {
        for (const tooth of [-1, 1]) m.strut([tooth * 0.65, 0, -8.55], [tooth * 1.0, 0, -10.8], 0.7, 0.3, 5, 'd');
      } else {
        const palm = heavy ? 1.8 : 1.45 * scale;
        m.box(-palm,-1.25,-10.7,palm,1.25,-8.7,'m');
      }
    }
    m.hostSlot = null;
    if (family === 'E' && (rank >= 4 || side > 0)) {
      if (casting) casting.shove(m, side, suffix, rank);
      else workshopShovePad(m, side, suffix, width, depth, rank, thrust);
    }
    if (legacyGrenade && (rank === 5 || side < 0))
      workshopGrenadeLauncher(m, side, suffix, depth, rank, L.grenadeSide === side ? grenadeRecoil : 0,
        installed && baseOf(installed) === 'flamer');
    if (visible) {
      m.push();
      m.t(0, 0, dockZ);
      m.rx(-Math.PI / 2);
      m.slot = slot;
      m.rv = visible.reveal;
      const start=m.F.length;
      buildModule3(m, visible, heavy ? ISKRA_STEEL : L.pal, ps);
      // Use steel for the small brass inserts on unmodified arm modules.
      // Keep the original poses, flash intensity and rarity editions.
      if (heavy && !visible.variant && ['cannon','beltgun','trigon'].includes(visible.id)) {
        for (let i=start;i<m.F.length;i++) {
          const face=m.F[i];
          face.signalColor=null;
          for (const mark of face.dec || []) {
            if (mark.k==='glow' || mark.k==='line') mark.col=ISKRA_STEEL.e;
          }
        }
      }
      m.slot = null;
      m.rv = undefined;
      m.pop();
    } else {
      m.anchor(slot, 0, 0, dockZ, 0, 0, -1);
    }
    m.pop();
  }
  m.side = 0;
  if (family === 'C') workshopAuxArms(m,ly,ps,rank,variant,casting);
}

function workshopAuxArms(m, ly, ps, rank, variant, casting) {
  // Both arm pairs have one fixed root. Upper and lower links keep their
  // lengths as the shoulder and elbow swing. Wrist aim is independent.
  const levels = casting?.levels(ly.tw) ?? [
    { root: [ly.tw*.70,-3.4,30.6], shoulder: [ly.tw+2.0,-7.9,33.2],
      upper: [6.8,-.52,.40], lower: [6.15,.54,-.22] },
    { root: [3.65,1.2,16.86], shoulder: [ly.tw+1.12,3.45,20.0],
      upper: [6.65,.27,-.30], lower: [5.9,.85,.23] },
  ];
  const pairCount = rank === 3 ? 1 : 2;
  const deploy = ps.auxDeploy;
  const oldRank = deploy?.fromRank ?? rank;
  const progress = deploy?.progress ?? 1;
  const upperWrists = [];
  const joint = (point, radius, length, color) => {
    m.push(); m.t(...point);
    m.cyl(radius, radius, -length, length, 8, 'd');
    const cap = m.cyl(radius*.73, radius*.73, length-.12, length+.21, 8, 'l');
    if (color) cap.cap1.signalColor = color;
    m.pop();
  };
  const extend = (start, length, yaw, tilt) => [
    start[0]+length*Math.cos(yaw)*Math.cos(tilt),
    start[1]+length*Math.sin(yaw)*Math.cos(tilt),
    start[2]+length*Math.sin(tilt)
  ];
  for (let row=0; row<pairCount; row++) {
    const {root, shoulder, upper, lower}=levels[row];
    const opening = oldRank < 3 + row ? progress : 1;
    for (const side of [-1,1]) {
      m.side = side;
      const index=row*2+Number(side<0), aim=side*(ps.mg?.[index]??side*(.67+row*.27));
      const fire=ps.mgF?.[index] || 0;
      const step=ps.static?0:Math.sin(ps.wp+side*.8+row*2.3)*.10*ps.mv;
      const turn=Math.sin(aim)*.15;
      let yaw = upper[1] + turn * .6, tilt = upper[2] + step;
      let bearing = lower[1] + turn, pitch = lower[2] - step * .6 + .16 * fire;
      if (opening < 1) {
        yaw = lerp(row ? 1.13 : -1.38, yaw, opening);
        tilt = lerp(-.37, tilt, opening);
        bearing = lerp(row ? -1.32 : 1.15, bearing, opening);
        pitch = lerp(-.52, pitch, opening);
      }
      const elbow=extend(shoulder,upper[0],yaw,tilt);
      const wrist=extend(elbow,lower[0],bearing,pitch);

      m.push(); m.sc(side,1,1);
      const first = m.prims.length;
      m.strut(root,shoulder,1.8,1.45,8,'d');
      m.mark('auxShoulder'+index,...shoulder);
      m.mark('auxElbow'+index,...elbow);
      m.mark('auxWrist'+index,...wrist);
      if (casting) {
        casting.extra(m, {shoulder, elbow, wrist, yaw, tilt, bearing, pitch, upper, lower, variant});
      } else {
        m.strut(shoulder,elbow,1.58,1.11,8,'m');
        m.strut(elbow,wrist,1.03,1.41,8,'l');
        // One broad light face on each articulated forearm separates it from
        // the ordinary hand, as well as from the shoulder launcher above it.
        m.push(); m.t(...elbow); m.rz(bearing); m.ry(-pitch);
        const x=lower[0]*.52;
        const plate = m.prism([[x-2.22,-.76],[x-1.70,-1.49],[x+1.70,-1.49],[x+2.22,-.76],
          [x+2.22,.76],[x+1.70,1.49],[x-1.70,1.49],[x-2.22,.76]], .51, 1.55, 'z', 'm');
        const led = mixHex(row ? '#82c5cd' : '#b5cee0', '#e3fbff', fire * .58);
        plate.t.signalColor = row ? '#648b89' : '#8ca6b7';
        plate.s[1].signalColor = plate.s[5].signalColor = row ? '#396360' : '#567384';
        m.line(plate.s[5], x - 1.67, 1.50, .99, x + 1.67, 1.50, .99, led, 1.16, .86).signal = true;
        m.line(plate.s[1], x - 1.67, -1.50, .99, x + 1.67, -1.50, .99, led, 1.16, .86).signal = true;
        if (variant) {
          paintModuleRarity(m,plate.t,variant,[x,0,1.55],[1.55,0,0],[0,.91,0]);
          paintModuleRarity(m,plate.s[5],variant,[x,1.49,.99],[1.42,0,0],[0,0,.32]);
        }
        m.pop();
        joint(shoulder,2.06,1.0,'#42617b');
        joint(elbow,1.72,.80,'#53738c');
        joint(wrist,1.48,.8);
      }
      workshopAuxGun(m,ps,index,side,wrist,false);
      tagAuxAssembly(m, first, opening, index);
      m.pop();
      if (rank===5 && row===0) upperWrists.push({index,side,wrist});
    }
  }
  // A second barrel on each upper hand has its own bearing and fire pose.
  // The shoulder, elbow and wrist remain a single articulated arm.
  if (rank===5) for (const {index,side,wrist} of upperWrists) {
    m.side=side;
    const opening = oldRank < 5 ? progress : 1;
    m.push(); m.sc(side,1,1);
    const first = m.prims.length;
    const port=[wrist[0]+lerp(.6,2.7,opening),wrist[1]-.46*opening,wrist[2]+.67*opening];
    m.strut(wrist,port,1.14,1.10,8,'m');
    workshopAuxGun(m,ps,index+4,side,port,true);
    tagAuxAssembly(m, first, opening, index, true);
    m.pop();
  }
  m.side = 0;
}

function tagAuxAssembly(m, first, opening, index, secondary = false) {
  for (let i = first; i < m.prims.length; i++) {
    const piece = m.prims[i];
    piece.auxArm = true;
    // The first link between the chassis and this pivot remains fixed.
    if (i !== first || secondary) piece.auxPivot = index;
    if (opening < .22) for (let j = piece.f0; j < piece.f1; j++) m.F[j].al = opening / .22;
  }
}

function workshopAuxGun(m,ps,index,side,point,secondary) {
  const aim=side*(ps.mg?.[index] ?? side*(secondary ? 1.58 : .67+Math.floor(index/2)*.27));
  const fire=ps.mgF?.[index] || 0;
  const recoil = .68 * fire * fire;
  m.push(); m.t(...point); m.rz(-aim);
  m.prism(workshopArmSection(1.48,1.22,.44), -.46, 1.63, 'y', 'm');
  const muzzle=(secondary?4.65:5.35)-recoil;
  m.barrel(1.17,1.02,1.49-recoil,muzzle-.67,8,'l');
  m.barrel(1.21,1.18,muzzle-.69,muzzle,8,'m');
  const bore=m.barrel(.61,.61,muzzle-.04,muzzle+.014,8,'d');
  m.anchor('mg'+index,0,muzzle+.04,0,0,1,0,bore.cap1);
  if (fire>.08) m.glow(bore.cap1,0,muzzle+.04,0,1.25+fire*1.50,'#eaf6ff',fire).auto=true;
  m.pop();
}

function workshopLegs(m, L, ly, ps) {
  const { rank, branch } = L.parts.legs;
  m.mark('legs', 0, 2, 8);
  m.mark('pelvis', 0, 0, 14.8);
  m.cyl(4.7,5.15,12.35,15.2,10,'m');
  const family = rank >= 3 ? branch : null;
  if (family === 'A') workshopTracks(m, L, ly, ps, rank);
  else if (family === 'B') workshopJets(m, L, ly, ps, rank);
  else if (family === 'C') workshopSpider(m, L, ly, ps, rank);
  else if (family === 'D') workshopWalker(m, L, ly, ps, rank);
  else if (family === 'E') workshopTurbine(m, L, ps, rank);
  else if (family === 'G') workshopSnake(m, L, ps, rank);
  else workshopBaseLegs(m, L, ly, ps, Math.min(rank, 2), family === 'F' ? rank : 0);
  m.side = 0;
}

const SNAKE_LINK_LENGTHS = [5.4, 6.2, 6.4, 6.2, 5.5];
const SNAKE_JOINT_HEIGHTS = [9.6, 4.45, 3.8, 3.55, 3.5, 4.05];
const SNAKE_PREVIEW_BEND = [-0.13, -0.42, -0.76, -0.91, -0.54];
const SNAKE_REST_BEND = [-0.68, -1.02, -1.40, -1.52, -1.14];

function workshopSnakeJoints(pose) {
  const trail = pose.snakeTail;
  const points = trail?.points || [];
  const joints = [[0, 0, SNAKE_JOINT_HEIGHTS[0]]];
  let pathIndex = points.length - 1, pathX = 0, pathY = 0, travelled = 0;
  const restDirection = trail?.heading ?? Math.PI;
  let tangent = restDirection, heading = tangent;
  for (const [index, length] of SNAKE_LINK_LENGTHS.entries()) {
    const [x, y] = joints[index];
    let remaining = length;
    // Sample the travelled polyline at the spacing of the hinges. The unused
    // length keeps a resting curve until the route reaches those hinges.
    while (pathIndex >= 0 && remaining > 1e-4) {
      const {x: nextX, y: nextY} = points[pathIndex];
      const dx = nextX - pathX, dy = nextY - pathY, distance = Math.hypot(dx, dy);
      if (distance > 1e-4) tangent = Math.atan2(dx, dy);
      if (distance > remaining) {
        pathX += dx * remaining / distance;
        pathY += dy * remaining / distance;
        remaining = 0;
      } else {
        pathX = nextX;
        pathY = nextY;
        remaining -= distance;
        pathIndex--;
      }
    }
    travelled += length - remaining;
    const restHeading = restDirection + angDiff(restDirection, tangent) * clamp(travelled / 11.6, 0, 1);
    const extension = restHeading + SNAKE_REST_BEND[index] * (remaining / length);
    pathX += Math.sin(extension) * remaining;
    pathY += Math.cos(extension) * remaining;
    if (trail) {
      const target = Math.atan2(pathX - x, pathY - y);
      heading = index ? heading + clamp(angDiff(heading, target), -0.93, 0.93) : target;
    } else {
      heading = Math.PI + SNAKE_PREVIEW_BEND[index] + Math.sin(pose.t * 6 - index * 0.95) * pose.mv * 0.21;
    }
    joints.push([x + Math.sin(heading) * length, y + Math.cos(heading) * length, SNAKE_JOINT_HEIGHTS[index + 1]]);
  }
  return joints;
}

function workshopSnake(m, L, pose, rank) {
  const joints = workshopSnakeJoints(pose);
  const color = ISKRA_STEEL.e;
  const width = (rank >= 4 ? 3.9 : 3.25) * Math.sqrt(styleOf(L).legs);
  m.cyl(3.2, 4.5, 9.0, 13.15, 10, 'd');
  m.cyl(4.0, 4.0, 10.1, 11.55, 10, 'l');
  m.mark('snakeSocket', 0, 0, 12.35);
  for (const [index, length] of SNAKE_LINK_LENGTHS.entries()) {
    const [x, y, z] = joints[index];
    const [nextX, nextY, nextZ] = joints[index + 1];
    const dx = nextX - x, dy = nextY - y, dz = nextZ - z;
    const linkLength = Math.hypot(length, dz);
    const last = index === SNAKE_LINK_LENGTHS.length - 1;
    const w = width * (1 - 0.117 * index) * (last && rank === 5 ? 1.24 : 1);
    m.push();
    m.t(x, y, z);
    m.mark('snakeJoint' + index, 0, 0, 0);
    m.cyl(w * 0.58, w * 0.58, -1.38, 1.08, 8, 'd');
    m.rz(Math.atan2(-dx, dy));
    m.rx(Math.atan2(dz, length));
    m.barrel(w * 0.38, w * 0.33, 0, linkLength, 6, 'd');
    const tip = last ? (rank === 5 ? 0.2 : 0.56) : 0.68;
    const armor = m.prism([
      [-w * 0.64, 0.8], [w * 0.64, 0.8], [w, 1.72], [w * 0.83, linkLength - 1.85],
      [w * tip, linkLength - 0.58], [-w * tip, linkLength - 0.58], [-w * 0.83, linkLength - 1.85], [-w, 1.72]
    ], -1.34, rank === 5 && index < 2 ? 1.75 : 1.28, 'z', 'm');
    armor.t.tone = index % 2 === 0 ? 'armorRim' : 'armor';
    if (rank >= 4) armor.s[2].tone = armor.s[6].tone = 'l';
    if (last) {
      const signal = armor.s[4];
      m.line(signal, -w * tip, linkLength - 0.57, 0.55, w * tip, linkLength - 0.57, 0.55, color, 1.15, 0.85).signal = true;
      m.mark('snakeTip', 0, linkLength, 0);
    }
    m.pop();
  }
}

function workshopBaseLegs(m, L, ly, ps, rank, interruptRank = 0) {
  const ls = styleOf(L).legs;
  const thigh = [2.2, 2.6, 2.8][rank] * ls;
  const shin = [1.9, 2.3, 2.5][rank] * ls;
  const footLength = [7.5, 9, 10.5][rank] * Math.sqrt(ls);
  const footWidth = [2.3, 2.7, 3][rank] * ls;
  const age = ps.t - L.interruptFiredAt;
  const strike = interruptRank && !ps.static && age >= 0 && age < 0.42
    ? ease.outCubic(seg(age, 0, 0.068)) * (1 - ease.inOutCubic(seg(age, 0.112, 0.42))) : 0;
  m.box(-6.45, -3.55, 12.45, 6.45, 3.55, 15.3, 'd');
  for (const side of [-1, 1]) {
    const suffix = side > 0 ? 'R' : 'L';
    const phase = (ps.wp || 0) + (side > 0 ? 0 : Math.PI);
    const move = ps.mv || 0;
    const bend = ly.repulsorFlight ? 0.24 : Math.sin(phase) * 0.55 * move;
    const kneeBend = ly.repulsorFlight ? 0.85 : 0.08 + Math.max(0, -Math.cos(phase)) * 0.75 * move;
    m.side = side;
    m.push();
    m.t(side * 5.2, 0, 14.5);
    m.mark('hip' + suffix, 0, 0, 0);
    m.rx(bend);
    const greaves = rank === 2 && !!L.parts.legs.finish;
    m.cyl(thigh, thigh * 0.92, -6.2, 0, 6, greaves ? 'armor' : 'm');
    if (greaves) {
      const span = thigh + .35;
      const guard = m.prism([[-span,-1.1],[span,-1.1],[span,-4.75],[span-.95,-5.9],
        [-span+.95,-5.9],[-span,-4.75]], thigh-.4, thigh+.75, 'y', 'armor');
      insetArmorPanel(m, guard.t, .76);
    } else if (rank === 2) {
      m.box(-thigh - 0.35, thigh - 0.4, -5.9, thigh + 0.35, thigh + 0.75, -1.1, 'l');
    }
    m.t(0, 0, -6.6);
    m.mark('knee' + suffix, 0, 0, 0);
    workshopLimbPivot(m, rank ? 2.25 : 1.65, Math.min(2.05, thigh));
    m.rx(-kneeBend);
    m.cyl(shin, shin * 0.85, -6.2, -0.65, 6, 'l');
    m.t(0, 0, -6.2);
    m.mark('ankle' + suffix, 0, 0, 0);
    m.rx(kneeBend - bend);
    if (L.robot === 'omega' || L.robot === 'osa') {
      const nose = footLength - 2.6;
      const tip = footWidth * (L.robot === 'osa' ? 0.46 : 0.66);
      m.prism([[-footWidth, -2.6], [footWidth, -2.6], [footWidth, nose - 2.55], [tip, nose],
        [-tip, nose], [-footWidth, nose - 2.55]], -1.8, 0.15, 'z', 'd');
    } else {
      m.box(-footWidth, -2.6, -1.8, footWidth, footLength - 2.6, 0.1, 'd');
      if (L.robot === 'pepel') m.box(-footWidth * 0.75, -3.65, -1.65, footWidth * 0.75, -1.95, 0.55, 'm');
    }
    if (rank === 2) {
      const threshold = (L.robot === 'omega' || L.robot === 'osa') ? footWidth * 0.57 : footWidth - 0.3;
      m.box(-threshold, footLength - 3.3, -1.3, threshold, footLength - 2.4, 0.25, 'l');
    }
    if (interruptRank >= 4 || (interruptRank === 3 && side > 0))
      workshopInterruptPad(m, L, suffix, footWidth, interruptRank, strike);
    m.pop();
  }
}

function workshopInterruptPad(m, L, suffix, footWidth, rank, strike) {
  const rear = L.robot === 'pepel' ? -3.65 : -2.6;
  const width = footWidth * (rank === 3 ? 0.74 : rank === 4 ? 0.62 : 0.84);
  const length = rank === 5 ? 2.83 : rank === 4 ? 2.45 : 2.28;
  const sole = rank === 5 ? -1.67 : -1.33;
  const rearTop = rank === 5 ? 0.26 : 0.10;
  const rearBottom = rank === 5 ? -0.98 : -0.70;
  const turn = (rank === 5 ? 0.24 : rank === 4 ? 0.13 : 0.09) * strike;
  const color = mixHex(INTERRUPT_COLOR, '#fff4d9', strike * 0.78);
  m.push();
  // The two cheeks grip the edges of the foot, leaving the moving ankle open.
  const cheek = [[rear + 0.40, -1.25], [rear + 0.40, 0.02], [rear - 0.73, 0.28],
    [rear - 1.1, 0.08], [rear - 1.1, -0.85], [rear + 0.14, -1.46]];
  const inner = footWidth * 0.66, outer = footWidth * 0.91;
  m.prism(cheek, -outer, -inner, 'x', 'd');
  m.prism(cheek, inner, outer, 'x', 'd');
  m.t(0, rear - 1.37, 0.52);
  m.mark('interruptHinge' + suffix, 0, 0, 0);
  m.push(); m.ry(Math.PI / 2);
  const pin = m.cyl(0.65, 0.65, -width - 0.31, width + 0.31, 8, 'd');
  pin.cap0.tone = pin.cap1.tone = 'm';
  m.pop();
  m.rx(turn);
  const shoe = m.prism([[0.16, -0.72], [0.05, 0.46], [-length + 0.49, 0.46],
    [-length, rearTop], [-length, rearBottom], [-length + 0.45, sole], [-0.26, sole]],
    -width, width, 'x', 'l');
  const contact = shoe.s[3];
  contact.signalColor = mixHex('#394257', color, (rank === 5 ? 0.38 : 0.24) + strike * 0.50);
  const variant = moduleVariant('interrupt', L.parts.legs.variant);
  if (variant) {
    const side = suffix === 'R' ? 1 : -1;
    paintModuleRarity(m, shoe.s[1], variant, [0, -length + 0.96, 0.46], [width * 0.68, 0, 0], [0, 0.3, 0]);
    paintModuleRarity(m, side > 0 ? shoe.t : shoe.b, variant,
      [side * width, -length + 0.88, -0.04], [0, 0.49, 0], [0, 0, 0.24]);
  }
  m.line(contact, -width * 0.72, -length - 0.02, -0.28, width * 0.72,
    -length - 0.02, -0.28, color, 1.35, 0.63 + strike * 0.37).signal = true;
  m.anchor('interruptPad' + suffix, 0, -length * 0.59, sole - 0.01, 0, 0, -1, shoe.s[5]);
  if (strike > 0) m.glow(contact, 0, -length - 0.04, -0.28, 2.35 + strike, color, strike * 0.72);
  m.pop();
}

function workshopTracks(m, L, ly, ps, rank, tread = null) {
  const half = 15.5 + (rank - 3) * 0.75;
  const tw = ly.tw;
  const bastion = rank === 5 && L.parts.legs.finish === 'tank';
  const trackX = tw - (bastion ? 2.36 : .5);
  if (bastion) {
    // A recessed bridge joins the two track pods below the waist. The
    // opening between the noses stays visible from the battle camera.
    m.prism([[-8,6.1],[9,6.1],[9,8.35],[5.3,13.55],[-5.3,13.55],[-8,9.3]],
      -trackX+3.3,trackX-3.3,'x','armor');
  } else {
    m.box(-tw + 2.55, -6.2, 8.3, tw - 2.55, 6.2, 13.4, 'd');
  }
  for (const side of [-1, 1]) {
    m.side = side;
    const x = side * trackX;
    // Terminate the belt at the underside of the guard. Two overlapping
    // roofs would exchange depth when the rear turns toward the camera.
    const belt = m.prism(bastion ? [
      [-half+1.8,0],[half-2.1,0],[half,2.75],[half,5.06],
      [half-3.8,6.6],[-half+1.25,6.6],[-half,4.35],[-half,2.75]
    ] : [
      [-half + 1.8, 0], [half - 2.1, 0], [half, 2.75], [half - 1.7, 8],
      [half - 4.4, 9.6], [-half + 4, 9.6], [-half, 6.1], [-half, 2.75]
    ], x - 3.65, x + 3.65, 'x', 'r');
    if (bastion) belt.s[3].hid = belt.s[4].hid = true;
    const face = side > 0 ? belt.t : belt.b;
    const rim = x + side * 3.7;
    const phase = (((ps.dist || 0) * 0.36) % 5 + 5) % 5;
    for (let y = -half + 2.5 + phase; y < half - 2; y += 5) {
      m.line(face, rim, y, 1, rim, y + 0.4, 3.15, bastion ? ISKRA_STEEL.ls : L.pal.ls, 0.7, bastion ? .37 : .7);
    }
    for (const y of [-half + 5.2, half - 5.7]) {
      if (bastion) {
        // Keep both recessed hubs on the belt face at oblique headings.
        for (const [radius, col] of [[2.32, '#8695a3'], [1.54, '#293746']]) {
          const pts = Array.from({length: 8}, (_, i) => {
            const angle = (i + .5) * TAU / 8;
            return m.P(rim, y + radius * Math.cos(angle), 3.68 + radius * Math.sin(angle));
          });
          m.dec(face, { k: 'inlay', pts, col });
        }
        continue;
      }
      m.push();
      m.t(rim, y, 4.35);
      m.ry(side * Math.PI / 2);
      m.cyl(3.05, 2.7, -0.35, 0.72, 8, 'm');
      m.pop();
    }
    if (bastion) {
      // The leading slope and the top of each guard share one real edge.
      const end=half+.9, ridge=half-3.8, heel=-half+1.25;
      const edge=(y,top,base)=>[[x-4.72,y,base],[x+4.72,y,base],
        [x+4.72,y,top-1.42],[x+3.34,y,top],[x-3.34,y,top],[x-4.72,y,top-1.42]];
      const sections=[...edge(heel,8.6,6.6),...edge(heel+3.4,10.75,6.6),
        ...edge(ridge,10.75,6.6),...edge(end,6.7,4.7)];
      const faces=[[0,1,2,3,4,5],[18,19,20,21,22,23]];
      for (const offset of [0,6,12]) for (let i=0;i<6;i++) {
        const a=offset+i, b=offset+(i+1)%6;
        faces.push([a,b,b+6,a+6]);
      }
      const guard=m.poly(sections,faces,'armor');
      for (const j of [4,6,10,12,16,18]) guard[j].tone='armorRim';
      if (tread) tread(m,guard[11],x,heel+3.4,ridge);
    } else if (rank >= 4) {
      const inner = x + side * 2.95, outer = x + side * 4.25;
      m.prism([[-half + 1, 6.8], [half - 1.6, 6.8], [half - 3.3, 10.7], [-half + 2.3, 10.7]],
        Math.min(inner, outer), Math.max(inner, outer), 'x', 'l');
    }
    m.mark('track'+(side > 0?'R':'L'), x, 0, 5.15);
  }
  m.side = 0;
  if (!bastion && rank === 5) {
    m.prism([[half - 0.7, 0.65], [half + 6.2, 0.65], [half + 3.9, 6.95], [half - 2.5, 10.2]],
      -tw - 3.25, tw + 3.25, 'x', 'l');
  }
}

function workshopJets(m, L, ly, ps, rank) {
  const color = rank === 5 ? '#af9eff' : L.pal.a;
  const move = ps.mv || 0;
  const flame = Math.min(5.2 + move * 2.1, (m.lift || 4.5) + 0.75);
  m.box(-6.85, -3.55, 12.2, 6.85, 3.55, 15.6, 'd');
  for (const side of [-1, 1]) {
    m.side = side;
    m.push();
    m.t(side * 5.6, 0, 14.5);
    m.mark('hip'+(side > 0?'R':'L'), 0, 0, 0);
    m.rx(-0.23 * move);
    m.cyl(2.8, 2.55, -9.5, -0.2, 8, 'm');
    const nozzle = m.cyl(3.85, 2.65, -13.55, -9.25, 8, 'd');
    m.glow(nozzle.cap0, 0, 0, -13.6, 2.25, color, 0.72);
    m.flame(0, 0, -13.6, 0, 0, -1, flame, 2.45, color);
    m.mark('jet'+(side > 0?'R':'L'), 0, 0, -13.55);
    if (rank >= 4) {
      m.push();
      m.t(side * 2.28, -0.35, -3.85);
      m.ry(-side * (rank === 5 ? 0.77 : 0.94));
      const vernier = m.cyl(1.85, 1.28, -4.35, 0.65, 6, 'l');
      m.glow(vernier.cap0, 0, 0, -4.37, 1.45, color, 0.65);
      m.pop();
    }
    if (rank === 5) {
      const outer = side * 4.05, inner = side * 1.65;
      m.prism([[-2.05, -4.45], [-5.3, -7.0], [-6.6, -12.7], [-2.4, -10.65], [-1.5, -7.1]],
        Math.min(inner, outer), Math.max(inner, outer), 'x', 'l');
    }
    m.pop();
  }
}

const SPIDER_SIX_ROWS = [[7.0, 0.79], [0, 0.03], [-6.8, -0.74]];
const SPIDER_EIGHT_ROWS = [[8.9, 0.87], [3.05, 0.34], [-2.9, -0.30], [-8.7, -0.84]];
const SPIDER_STEP = 32, SPIDER_STANCE = 0.57;

function spiderStep(ps, group) {
  const gait = ps.spiderMotion;
  const weight = ps.static ? 0 : (gait?.weight ?? ps.mv);
  const travel = gait?.travel ?? ps.wp * ps.walkSign * SPIDER_STEP / TAU;
  const turn = travel / SPIDER_STEP + group * 0.5;
  const phase = turn - Math.floor(turn);
  const swing = clamp((phase - SPIDER_STANCE) / (1 - SPIDER_STANCE), 0, 1);
  // The support foot moves back at the rate the body advances. It returns
  // forward in one raised arc while the other group carries the chassis.
  const lead = (swing > 0
    ? (ease.inOutCubic(swing) - 0.5) * SPIDER_STANCE
    : SPIDER_STANCE * 0.5 - phase) * SPIDER_STEP * weight;
  const lift = 7.3 * Math.sin(Math.PI * swing) ** 2 * weight;
  return { x: lead * (gait?.x ?? 0), y: lead * (gait?.y ?? ps.walkSign), lift };
}

function spiderKnee(hip, ankle, rise = 2.5) {
  // Follow the foot with a bent two-link joint while preserving the original
  // lengths of the upper arm and shin. Clamp extreme reaches at floor level.
  const upper = Math.hypot(10.8, rise), lower = Math.hypot(10.85, rise+6.3);
  const dx = ankle[0] - hip[0], dy = ankle[1] - hip[1], dz = ankle[2] - hip[2];
  const h = Math.hypot(dx, dy), nx = dx / h, ny = dy / h;
  const reach = Math.min(h, Math.sqrt((upper + lower - 0.24) ** 2 - dz * dz));
  ankle[0] = hip[0] + nx * reach;
  ankle[1] = hip[1] + ny * reach;
  const distance = Math.hypot(reach, dz);
  const along = (upper * upper - lower * lower + distance * distance) / (2 * distance);
  const raised = Math.sqrt(Math.max(0, upper * upper - along * along));
  const horizontal = (along * reach - raised * dz) / distance;
  return [hip[0] + nx * horizontal, hip[1] + ny * horizontal, hip[2] + (along * dz + raised * reach) / distance];
}

function workshopSpider(m, L, ly, ps, rank, profile = null) {
  const firstChassis = m.prims.length;
  const eight = rank === 5;
  const upgrading = ps.spiderStage?.fromRank;
  const stage = ps.spiderStage?.progress ?? 1;
  const stretch = upgrading === 4 ? stage : 1;
  const rows = eight ? SPIDER_EIGHT_ROWS : SPIDER_SIX_ROWS;
  const hipX = ly.tw * 0.46;
  const rear = eight ? lerp(9.55, 11.5, stretch) : 9.55;
  const front = eight ? lerp(9.4, 11.25, stretch) : 9.4;
  // Continuous centre spindle joins the low chassis to the torso's yaw bearing.
  m.cyl(3.8, 3.25, 7.6, 13.7, 8, 'd');
  const chassis = m.prism([
    [-hipX + 0.9, front], [hipX - 0.9, front], [hipX + 1, front - 1.8], [hipX + 1, -rear + 2],
    [hipX - 1.25, -rear], [-hipX + 1.25, -rear], [-hipX - 1, -rear + 2], [-hipX - 1, front - 1.8]
  ], 6.3, 9.0, 'z', 'm');
  const variant = moduleVariant('spider', L.parts.legs.variant);
  if (variant) {
    paintModuleRarity(m, chassis.s[0], variant, [0, front, 7.7], [1.75, 0, 0], [0, 0, 0.81]);
    paintModuleRarity(m, chassis.s[2], variant, [hipX + 1, 0, 7.7], [0, 1.75, 0], [0, 0, 0.81]);
    paintModuleRarity(m, chassis.s[6], variant, [-hipX - 1, 0, 7.7], [0, 1.75, 0], [0, 0, 0.81]);
    paintModuleRarity(m, chassis.t, variant, [0, front - 1.8, 9.0], [1.75, 0, 0], [0, 0.81, 0]);
  }
  m.mark('legs', 0, front - 1, 8.1);

  const reach = ly.repulsorFlight ? 17.8 : 21.65;
  const toeLength = rank === 3 ? 1.95 : upgrading === 3 ? lerp(1.95, 3.65, stage) : 3.65;
  const liftedFrame = ly.repulsorFlight ? 0 : m.lift;
  for (let row = 0; row < rows.length; row++) {
    let [depth, angle] = rows[row];
    const newPair = upgrading === 4 && row === 2;
    if (upgrading === 4 && !newPair) {
      const previous = SPIDER_SIX_ROWS[row === 3 ? 2 : row];
      depth = lerp(previous[0], depth, stretch);
      angle = lerp(previous[1], angle, stretch);
    }
    for (const side of [-1, 1]) {
      const dx = side * Math.cos(angle), dy = Math.sin(angle);
      const fold = newPair ? 1 - stage : ps.spiderFold || 0;
      const step = ly.repulsorFlight ? { x: 0, y: -1.5, lift: 3.1 } : spiderStep(ps, (row + Number(side < 0)) % 2);
      const extension = lerp(reach, 11.2, fold), stance = 1 - fold;
      const floor = step.lift * stance + 2.6 * fold - liftedFrame;
      const hip = [side * hipX, depth, 7.9];
      const ankle = [hip[0] + dx * extension + step.x * stance, depth + dy * extension + step.y * stance, floor + 1.6];
      const high = Math.abs(depth) > 5.5;
      const knee = spiderKnee(hip, ankle, high ? profile?.rise : profile?.innerRise);
      const girth = profile?.girth ?? 1;
      const toe = [ankle[0] + dx * toeLength, ankle[1] + dy * toeLength, floor + 0.14];
      const label = (side > 0 ? 'R' : 'L') + (row + 1);

      m.side = side;
      const first = m.prims.length;
      m.mark('hip' + label, ...hip);
      m.mark('knee' + label, ...knee);
      m.mark('ankle' + label, ...toe);
      if (profile?.castLeg) {
        profile.castLeg(m, {hip,knee,ankle,high,rank});
      } else {
        // The dark knuckle carries both links. Their sleeves stop short of its axis.
        const hipSleeveStart = knee.map((n,i)=>lerp(hip[i],n,.11));
        const hipSleeveEnd = knee.map((n,i)=>lerp(n,hip[i],.10));
        const shinSleeveStart = knee.map((n,i)=>lerp(n,ankle[i],.10));
        m.strut(hip,hipSleeveStart,1.93,1.9,8,'d');
        m.strut(hipSleeveStart,hipSleeveEnd,1.78*girth,1.42*girth,8,'m');
        m.push();
        m.t(...knee);
        m.rz(Math.atan2(ankle[1] - hip[1], ankle[0] - hip[0]));
        m.rx(Math.PI / 2);
        m.cyl(1.73*girth,1.73*girth,-1.80*girth,1.80*girth,8,'d');
        m.pop();
        m.strut(shinSleeveStart,ankle,1.68*girth,.70*girth,8,'l');
      }
      if (rank === 3) {
        m.strut(ankle, toe, 1.13, 0.56, 5, 'd');
      } else {
        m.push();
        m.t(...ankle);
        m.rz(Math.atan2(dy,dx)-Math.PI/2);
        const stinger = m.prism([[-.75,-.35],[0,.68],[1.8,.55],[toeLength,-1.46],[1.45,-.80],[-.25,-.80]],
          -.69,.69,'x','d');
        for (const [face, x] of [[stinger.b,-.70],[stinger.t,.70]]) {
          m.line(face,x,lerp(1, toeLength,.45),-.855,x,lerp(1,toeLength,.91),-1.361,ISKRA_STEEL.ls,1.22,.84).signal=true;
        }
        m.pop();
      }
      if (newPair && stage < 0.28) {
        for (let i = first; i < m.prims.length; i++) {
          const piece = m.prims[i];
          for (let j = piece.f0; j < piece.f1; j++) m.F[j].al = stage / 0.28;
        }
      }
    }
  }
  for (let i = firstChassis; i < m.prims.length; i++) m.prims[i].spiderChassis = true;
}

function workshopWalker(m, L, ly, ps, rank) {
  m.box(-6.95, -3.65, 12.25, 6.95, 3.65, 15.75, 'd');
  for (const side of [-1, 1]) {
    m.side = side;
    const name = side > 0?'R':'L';
    const phase = (ps.wp || 0) + (side > 0 ? 0 : Math.PI);
    const move = ps.mv || 0;
    const levitate = ly.repulsorFlight ? 3.25 : 0;
    const step = ly.repulsorFlight ? -2.0 : Math.sin(phase) * 4.0 * move;
    const lift = levitate + Math.max(0, Math.cos(phase)) * 2.3 * move;
    const hip = [side * 5.5, 0.4, 14.55];
    const knee = [side * 6.65, -4.6 + step * 0.34, 8.8 + lift * 0.36];
    const ankle = [side * 6.65, 2.2 + step, 2.05 + lift];
    m.mark('hip'+name, ...hip);
    m.mark('knee'+name, ...knee);
    m.mark('ankle'+name, ...ankle);
    m.strut(hip, knee, 2.0, 1.65, 6, 'm');
    m.strut(knee, ankle, 1.65, 1.25, 6, 'l');
    m.push();
    m.t(...knee);
    workshopLimbPivot(m, 2.15, 1.8);
    m.pop();
    if (rank >= 4) {
      const lower = [ankle[0] + side * 1.20, ankle[1] - 0.4, ankle[2] + 1.45];
      const upper = [knee[0] + side * 1.20, knee[1] + 0.45, knee[2] + 1.3];
      const middle = upper.map((v, i) => v * 0.46 + lower[i] * 0.54);
      m.strut(upper, middle, 1.37, 1.1, 6, 'm');
      m.strut(middle, lower, 0.69, 0.68, 6, 'd');
    }
    m.push();
    m.t(ankle[0], ankle[1], lift);
    if (rank === 5) {
      m.box(-2.95, -2.0, 0.35, 2.95, 2.1, 2.45, 'd');
      m.prism([[-1.3, 1.8], [-4.25, 2.9], [-7.1, 0.35], [-4.65, 0.13], [-1.4, 0.85]], -1.55, 1.55, 'x', 'l');
      for (const toe of [-1, 1]) {
        const x = toe * 2.3;
        m.prism([[0, 0], [7.65, 0], [7.15, 1.25], [1.05, 2.05], [-0.6, 1.2]], x - 1.55, x + 1.55, 'x', 'l');
      }
    } else {
      m.prism([[-2.65, 0], [7.3, 0], [6.5, 1.55], [-1.2, 2.55], [-2.65, 1.45]], -2.75, 2.75, 'x', 'd');
    }
    m.pop();
  }
}

function workshopTurbine(m, L, ps, rank, outlet = null) {
  const move = clamp(ps.mv || 0, 0, 1);
  const wideRim = rank >= 4;
  const variant = L.parts.legs.variant && moduleVariant('turbine', L.parts.legs.variant);
  // The yoke is attached to the pelvis. Its pins share the nozzle's tilt axis.
  const collar = m.cyl(3.05, 3.15, 10.25, 14.15, 8, 'd');
  m.cyl(3.67, 3.50, 12.74, 13.55, 8, 'm');
  if (variant && !wideRim) {
    const z = 11.76, halfHeight = .49;
    const slope = .1 / 3.9 * Math.cos(Math.PI / 8);
    const radius = 3.05 * Math.cos(Math.PI / 8) + (z - 10.25) * slope;
    for (const i of [1,3,5,7]) {
      const a = (i + .5) * Math.PI / 4, x = Math.cos(a), y = Math.sin(a);
      paintModuleRarity(m, collar.s[i], variant, [x*radius,y*radius,z], [-y*1.03,x*1.03,0],
        [x*halfHeight*slope,y*halfHeight*slope,halfHeight]);
    }
  }
  if (wideRim) {
    const yoke = m.box(-7.15, -2.05, 11.65, 7.15, 2.05, 13.3, 'm');
    for (const side of [-1, 1]) {
      if (variant) {
        paintModuleRarity(m, yoke[5], variant, [side*5.69,0,13.3], [1.32,0,0], [0,1.55,0]);
        paintModuleRarity(m, yoke[2], variant, [side*5.69,-2.05,12.48], [1.32,0,0], [0,0,.62]);
        paintModuleRarity(m, yoke[3], variant, [side*5.69,2.05,12.48], [1.32,0,0], [0,0,.62]);
      }
      m.strut([side * 6.25, 0, 12.65], [side * 6.25, 0, 8.7], 1.37, 1.16, 6, 'l');
      m.push();
      m.t(side * 5.75, 0, 9.2);
      workshopLimbPivot(m, 1.78, 1.58);
      m.pop();
    }
  }
  m.push();
  m.t(0, 0, 9.2);
  m.mark('gimbal', 0, 0, 0);
  m.rx(-0.20 * move);
  if (outlet) {
    outlet(m, rank, move, variant);
    m.pop();
    return;
  }
  const lip = wideRim ? -7.45 : -7.05;
  m.cyl(wideRim ? 6.55 : 6.1, 4.35, -5.3, 2.0, 8, 'm', true);
  const lowRadius = wideRim ? 7.35 : 6.45, highRadius = wideRim ? 6.55 : 6.05;
  const rimTop = wideRim ? -4.85 : -5.2;
  const rim = m.cyl(lowRadius, highRadius, lip, rimTop, 8, wideRim ? 'l' : 'd');
  if (variant) {
    const z = (rimTop + lip) / 2, height = (rimTop - lip) * .32;
    const radius = (lowRadius + highRadius) * Math.cos(Math.PI / 8) / 2;
    const slope = (highRadius - lowRadius) * Math.cos(Math.PI / 8) / (rimTop - lip);
    for (const i of [0,2,4,6]) {
      const a = (i + .5) * Math.PI / 4, x = Math.cos(a), y = Math.sin(a);
      paintModuleRarity(m,rim.s[i],variant,[x*radius,y*radius,z],[-y*1.65,x*1.65,0],
        [x*height*slope,y*height*slope,height]);
    }
  }
  const mouth = lip - 0.1;
  const throat = m.cyl(4.35, 4.5, mouth, lip + 0.45, 8, 'r');
  m.mark('jet', 0, 0, mouth);
  m.glow(throat.cap0, 0, 0, mouth - 0.02, 3.15, L.pal.a, 0.65);
  m.flame(0, 0, mouth - 0.01, 0, 0, -1, 4.7 + move * 2.9, 2.45, L.pal.a);
  if (rank === 5) {
    const brake = 1 - move;
    for (let petal = 0; petal < 4; petal++) {
      m.push();
      m.rz(Math.PI / 4 + petal * Math.PI / 2);
      m.t(5.65, 0, -4.25);
      m.barrel(1.1, 1.1, -1.8, 1.8, 8, 'd');
      m.ry(-0.67 * brake);
      const petalPlate = m.prism([[-.25, .50], [1.18, .72], [1.68, -.55], [1.99, -3.62],
        [1.06, -4.15], [.35, -3.72]], -1.85, 1.85, 'y', 'm');
      petalPlate.t.tone = petalPlate.b.tone = 'l';
      m.pop();
    }
  }
  m.pop();
}
