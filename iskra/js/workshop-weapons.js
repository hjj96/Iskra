'use strict';

// The receiver stays seated at the origin. Moving parts and muzzle anchors are built
// in the same local frame. Positive Y points away from the mounting surface.
const WORKSHOP_WEAPON_CATALOG = {
  blaster: { name: 'Импульсный бластер', mount: 'Муфта запястья удерживает бластер по оси руки.', stages: [
    'Короткий корпус с одной светлой линзой.',
    'Удлинённую камеру прикрывает пара боковых пластин.',
    'Вдоль двух выступающих рёбер загораются полосы заряда.',
    'Крупная гранёная головка охватывает широкую линзу.' ] },
  drones: { name: 'Орбитальные дроны', mount: 'На плечевой площадке стоит открытый док.', stages: [
    'Низкие борта охватывают один компактный дрон.',
    'Площадка расширяется, передние края выступают за дрон.',
    'На высоких боковых стойках поднимается поперечина.',
    'У дока появляется вторая посадочная ступень.' ] },
  arc: { name: 'Дуговой разрядник', mount: 'На общем основании стоят две гранёные клеммы.', stages: [
    'Две короткие клеммы разделены просветом.',
    'Клеммы поднимаются выше, на основании виден изолятор.',
    'Наклонные плечи расходятся, оставляя широкий искровой зазор.',
    'Третья клемма поднимается сзади. Три вершины очерчивают корону.' ] },
  missiles: { name: 'Ракетный рой', mount: 'На оси над наплечником качается открытая балка с отдельным гнездом для каждой ракеты.', stages: [
    'Одна малая ракета на коротком открытом держателе.',
    'На расширенной балке две малые ракеты с просветом между ними.',
    'Два тяжёлых боеприпаса заметно шире и выше. Посадочные чашки увеличены под их хвосты.',
    'Три тяжёлые ракеты стоят поперёк плеча. После залпа пустые чашки по очереди подают следующий боезапас.' ] },
  flamer: { name: 'Огнемёт', mount: 'Камера огнемёта соединяется с манжетой запястья.', stages: [
    'Узкий восьмигранный раструб выходит из короткой камеры.',
    'Две створки раскрываются по бокам расширенного раструба.',
    'Створки стали выше. Над муфтой появляется обратное сопло.',
    'Внутри широкого раструба вращаются три сопла на общем диске.' ] },
  mines: { name: 'Сейсмомины', mount: 'Кассета закреплена на раме, нижний лоток отведён от корпуса.', stages: [
    'Один наклонный лоток выступает из низкой кассеты.',
    'Над лотком поднимается высокий магазин с видимым патроном.',
    'Два раздельных лотка образуют вилку под общей кассетой.',
    'Третья, центральная секция выступает вперёд между двумя боковыми.' ] },
  gravity: { name: 'Гравитон', mount: 'Чаша крепится на нижнем грудном кронштейне.', stages: [
    'Короткая воронка с глубоко посаженным тёмным горлом.',
    'Снаружи чашу частично охватывает одно толстое полукольцо.',
    'Второе полукольцо наклонено навстречу первому.',
    'Четыре расставленные лапы обоймы окружают крупное тёмное ядро.' ] },
  cryo: { name: 'Криолуч', mount: 'Линза установлена на выдвижной оправе по оси руки.', stages: [
    'Одна узкая линза в короткой оправе.',
    'При включении луча оправа выдвигается вперёд.',
    'Два расходящихся плеча держат широкую прямоугольную линзу.',
    'В общей оправе над основной линзой выдвигается вторая, более узкая.' ] },
  rail: { name: 'Рельсотрон', mount: 'Две длинные направляющие сидят на общей каретке плеча или спины.', stages: [
    'Две короткие направляющие выходят из широкой казённой части.',
    'Ступень у основания подчёркивает просвет между удлинёнными рельсами.',
    'Задний противовес и две высокие боковые щеки уравновешивают длинный ствол.',
    'На концах раздвинутых рельсов раскрываются выступающие наружу наконечники.' ] },
  saw: { name: 'Пила-диск', mount: 'Короткая вилка на запястье удерживает ступицу по оси руки.', stages: [
    'Венец с шестью зубьями держится на трёх спицах.',
    'Семизубый диск выступает за края предплечья.',
    'Венец шире, у него восемь зубьев. Вилка у основания раздвинута.',
    'Под девятизубым диском раскрываются две дополнительные опоры.' ] },
  nanites: { name: 'Нанорой', mount: 'Две капсулы сидят на общей раме груди или спины.', stages: [
    'Низкие парные капсулы сходятся над тёмным пазом.',
    'Капсулы становятся выше и расходятся при выпуске роя.',
    'Широкие створки открывают центральный канал.',
    'Откинутые створки обрамляют гранёный реактор.' ] },
  shock: { name: 'Ударная волна', mount: 'Неподвижная пятка несёт открытую вилку. Боёк ходит вниз между её направляющими.', stages: [
    'Один короткий шток и широкая скошенная ударная плита.',
    'По бокам бойка стоят два упора. Широкая плита открыта между ними.',
    'Широкая вилка держит тяжёлую двухступенчатую плиту.',
    'В Сейсмическом молоте к центральному бойку добавляются два боковых. Они срабатывают по очереди.' ] },
  magnet: { name: 'Электромагнит', mount: 'Два полюса симметрично расходятся от муфты запястья.', stages: [
    'Две короткие пластины образуют подкову.',
    'Полюса длиннее, зазор между ними шире.',
    'Плечи изгибаются наружу, между ними появляется ромбовидный просвет.',
    'Две широкие полудуги почти замыкают контур поля.' ] },
  trigon: { name: 'Лазерный треугольник', mount: 'Короткая вилка удерживает задний край рамки по оси руки. При броске вилка остаётся на запястье.', stages: [
    'Открытый треугольник с тремя светящимися углами.',
    'Рамка становится шире, увеличиваются угловые пластины.',
    'На усиленной рамке хорошо видны три выступающих излучателя.',
    'Над основной рамкой появляется вторая на собственной вилке. Они вылетают по очереди.' ] },
  beltgun: { name: 'Ленточный пулемёт', mount: 'Пулемёт заменяет кисть. Кассета остаётся с внешней стороны руки.', stages: [
    'Короткий ствол и низкая съёмная кассета.',
    'Ствол становится длиннее, боковая кассета заметно выше.',
    'Между двумя стволами остаётся открытый просвет. Стволы стреляют и откатываются по очереди.',
    'При перезарядке длинная кассета выдвигается в сторону.' ] },
  cannon: { name: 'Осадная пушка', mount: 'Пушка продолжает линию предплечья. Стык у запястья выделен тёмной манжетой.', stages: [
    'Короткий широкий ствол при выстреле отходит назад.',
    'Ствол становится длиннее, а обод на конце шире.',
    'Дульная часть расширяется ступенью и вспыхивает при выстреле.',
    'Верхние индикаторы вспыхивают в такт выстрелам.' ] },
  grenadeLauncher: { name: 'Гранатомёт', mount: 'На руке модуль продолжает линию предплечья. На плече он стоит под наклоном.', stages: [
    'Короткая камера с узкой каймой по краю.',
    'Отверстие шире, вокруг него заметен выступающий обод.',
    'Гранёная камера выдаётся вперёд. Обод выступает за корпус.',
    'Вторая камера поднята над первой. Камеры откатываются по очереди.' ] },
  deflector: { name: 'Заслон', mount: 'Пятка встаёт в крепление, а открытая вилка держит поперечную ось створки.', stages: [
    'Короткая пластина встаёт на пути обычного снаряда.',
    'Более широкая пластина поворачивается между парой направляющих.',
    'Два боковых упора расширяют фронтальный сектор.',
    'Две зеркальные створки сходятся вдоль светлой планки и возвращают импульс.' ] },
};

function workshopWeaponLevelStage(level) { return level>=7 ? 3 : level>=4 ? 2 : 1; }

function workshopWeaponStage(w) {
  if (Number.isInteger(w.workshopStage)) return clamp(w.workshopStage, 1, 4);
  if (w.evo) return 4;
  return workshopWeaponLevelStage(w.lvl);
}

function applyBeltVariantStats(w, stats) {
  if (!w.variant || w.lvl < MODULE_VARIANTS.beltgun.minRank) return stats;
  const variant = moduleVariant('beltgun', w.variant);
  switch (variant?.id) {
    case 'dense-belt':
      stats.interval *= .75;
      stats.cd *= 1.18;
      break;
    case 'long-box':
      stats.rounds += 2;
      stats.cd *= 1.25;
      break;
    case 'designation':
      stats.designationTime = 1.2;
      stats.cd += 0.3;
      break;
  }
  return stats;
}

// One low chamfered housing, with four large legible corners.
function workshopHousing(m, x, y, width, depth, z0, z1, tone) {
  const a = width / 2, b = depth / 2, k = Math.min(1, a * 0.38, b * 0.38);
  return m.prism([[x-a+k,y-b],[x+a-k,y-b],[x+a,y-b+k],[x+a,y+b-k],
    [x+a-k,y+b],[x-a+k,y+b],[x-a,y+b-k],[x-a,y-b+k]], z0, z1, 'z', tone);
}

function workshopPort(m, face, x, y, z, color, fire, radius) {
  const glow = m.glow(face, x, y, z, radius * (1 + fire * 0.48), color, 0.44 + fire * 0.5);
  if (!face) glow.auto = true;
}

function workshopBlaster(m, stage, a) {
  const needle = a.weaponId === 'needleline';
  const variant = a.blasterVariant?.id;
  const heavy = variant === 'heavy-kernel';
  const far = variant === 'far-lens';
  const quick = variant === 'quick-rectifier';
  const length = needle ? 17.2 : [0, 7.3, 9.2, 11.6, 12.9][stage];
  const width = needle ? 2.2 : [0, 1.94, 2.39, 2.8, 3.6][stage];
  // The high rear facet tapers towards a small, vertical pulse lens.
  const roof = heavy ? 3.06 : quick ? 1.44 : stage < 4 ? 2.26 : 1.82;
  const body = m.prism(workshopArmSection(width, roof, .68), -.26, 3.82, 'y', 'm');
  paintModuleRarity(m, body.s[a.side > 0 ? 2 : 6], a.blasterVariant,
    [a.side*width,1.8,0], [0,1.4,0], [0,0,roof*.45]);
  if (!needle && stage < 4) {
    const tip = far ? length - 2.9 : quick ? 4.65 : 5.34;
    m.prism([[.24,roof-.08],[.24,roof+1.44],[2.43,roof+.9],[tip,1.04],[3.5,1.02]],
      -.84, .84, 'x', 'l');
  }
  m.push();
  m.t(0, -.64 * a.fire, 0);
  if (needle) {
    for (const sign of [-1, 1]) {
      const rail = m.prism([[1.18, 3.5], [2.41, 3.5], [2.41, 13.4], [1.18, 16.9]]
        .map(([x,y]) => [sign*x,y]), -.95, .95, 'z', 'l');
      m.line(rail.t, sign*1.76, 5.2, .96, sign*1.76, 13.7, .96, a.color, .8, .74).signal = true;
    }
  }
  const span = needle ? .92 : width * .63;
  m.prism(workshopArmSection(span, 1.06, .37), 3.65, length - 1.8, 'y', 'd');
  if (stage >= 2 && !needle) {
    for (const sign of [-1, 1]) {
      const x = width * (stage === 4 || quick ? 1.14 : .94);
      const cheek = m.prism([[width*.6,3.54], [width*.9,3.54], [x,5.08], [x,length-2.51],
        [width*.62,length-1.6]].map(([u,v]) => [sign*u,v]), -1.32, 1.32, 'z', 'l');
      if (stage >= 3) m.line(cheek.t, sign*x*.84, 5.44, 1.33, sign*x*.84, length-3, 1.33, a.color, 1.04, .72).signal = true;
    }
  }
  const face = (needle ? 1.33 : stage === 4 ? width : width*.66) * (heavy ? 1.2 : far ? .82 : 1);
  const height = (needle ? 1.16 : stage === 4 ? 2.75 : 1.72) * (heavy ? 1.17 : 1);
  m.prism(workshopArmSection(face, height, Math.min(face, height)*.55), length-(far ? 3 : 2), length, 'y', 'm');
  const optic = m.prism(workshopArmSection(face*.63, height*.69, .36), length-.1, length+.045, 'y', 'r');
  workshopPort(m, optic.t, 0, length+.06, 0, a.color, a.fire, face*.68);
  m.anchor(a.slot, 0, length+.06, 0, 0, 1, 0, optic.t);
  m.pop();
}

// Bastion's wrist models start at the end of the sleeve. The local +Y line
// is already the forearm axis, including its animated bend and yaw.
function workshopBastionCannon(m, stage, a) {
  const siege = a.weaponId === 'siegeSlug';
  const length = siege ? 15.2 : [0, 8.4, 10.4, 12.1, 13.2][stage];
  const radius = [0, 3.09, 3.3, 3.48, 3.68][stage];
  const rim = siege ? 4.46 : [0, 2.35, 2.84, 3.15, 3.45][stage];
  const charge = a.cannonCharge || 0;
  m.prism(workshopArmSection(radius + .35, radius * .87, 1.08), -.26, 3.34, 'y', 'm');
  m.mark('cannonBearing' + a.slot, 0, 1.54, 0);
  if (stage === 4) {
    const cells = siege ? [0] : [-1.52, 1.52];
    for (const [i, x] of cells.entries()) {
      const z = radius * .87;
      const cell = workshopHousing(m, x, 1.55, siege ? 3.7 : 2.25, 3.35, z - .12, z + .92, 'l');
      const live = siege || i === a.cannonCell ? Math.max(charge, a.cannonFlash) : 0;
      m.mark('cannonCell' + a.slot + i, x, 1.55, z + .94);
      m.glow(cell.t, x, 1.55, z + .94, 1.7, a.color, live * .76);
    }
  }
  m.push();
  m.t(0, -a.cannonRecoil * [0, .51, .88, 1.17, 1.35][stage], 0);
  // A single broad block for the heavy evolution, two swept flanges for the pair.
  const front = length - rim;
  const aperture = siege ? 2.85 : radius * .76;
  m.barrel(radius * .78, radius * .64, 3.2, front + .15, 8, 'm', true);
  if (siege) {
    m.prism(workshopArmSection(5.62, 3.58, 1.31), front, length, 'y', 'l');
  } else {
    m.barrel(radius * 1.12, radius * 1.06, front, length, 8, 'l', true);
    if (stage === 4) for (const sign of [-1, 1]) {
      const x = 2.69 * sign;
      m.prism([[4.72,.24],[4.72,5.62],[6.4,5.62],[9.65,1.77],[9.65,.24]],
        x-1.07,x+1.07, 'x', 'm');
    }
  }
  const bore = m.barrel(aperture, aperture, length - .1, length + .04, 8, 'd');
  const tip = length + .06;
  m.glow(bore.cap1, 0, tip, 0, radius * (.74 + .44 * charge + 1.3 * a.cannonFlash),
    a.color, Math.min(1, .56 * charge + a.cannonFlash));
  m.anchor(a.slot + 'Cannon', 0, tip, 0, 0, 1, 0, bore.cap1);
  m.anchor(a.slot, 0, tip, 0, 0, 1, 0, bore.cap1);
  m.pop();
}

function workshopBastionBeltgun(m, stage, a) {
  const twin = stage >= 3 && a.weaponId !== 'burstBelt';
  const bursts = a.weaponId === 'burstBelt';
  const columns = twin ? [-1.76, 1.76] : [0];
  const length = [0, 9.2, 12.7, 13.6, 14.2][stage];
  const half = twin ? 3.28 : 2.38;
  const block = m.prism(workshopArmSection(half, 1.92, .64), -.26, 4.25, 'y', 'm');
  if (a.beltVariant) paintModuleRarity(m, block.s[4], a.beltVariant, [0,2,1.92], [1.32,0,0], [0,1.45,0]);
  // Only the cassette sits outboard. Its short travel never moves the tips.
  const slide = a.beltReload === undefined ? 0 : ease.outCubic(seg(a.beltReload, 0, .32)) *
    (1 - ease.inOutCubic(seg(a.beltReload, .57, 1)));
  const x = a.side * (half + .85 + slide * 1.48);
  const dense = a.beltVariant?.id === 'dense-belt';
  const long = a.beltVariant?.id === 'long-box';
  const marked = a.beltVariant?.id === 'designation';
  const top = dense ? 2.94 : marked ? 3.6 : stage === 1 ? .9 : 2.08;
  m.box(Math.min(0,x), 1.2, -.8, Math.max(0,x), 2.8, .48, 'd');
  const depth = stage === 4 ? 6.42 : 4.04;
  const cell = workshopHousing(m, x, 2, dense ? 3.04 : 2.1, long ? depth+2.35 : depth,
    bursts ? -4.18 : -1.6, top, 'l');
  m.mark('beltCassette' + a.slot, x, 2, 0);
  m.line(cell.t, x, .9, top + .02, x, 3.1, top + .02, a.color, 1.1, .8 - .55 * a.beltFeed).signal = true;
  const r = twin ? 1.29 : stage === 1 ? 1.41 : 1.78;
  for (const [i, center] of columns.entries()) {
    const shot = i ? a.beltShot1 : a.beltShot0;
    m.push();
    m.t(center, -shot * .52, 0);
    if (bursts) {
      // The short burst evolution carries a single stepped dorsal shroud.
      m.prism([[3.98,-1.27],[3.98,4.52],[7.38,4.52],[12.68,1.35],[12.68,-1.27]],
        -1.5,1.5,'x','m');
    } else {
      m.prism(workshopArmSection(r * .83, r * .78, .35), 4.08, length - 1.57, 'y', 'm');
    }
    m.prism(workshopArmSection(r, r, .52), length - 1.69, length, 'y', 'l');
    const tip = m.barrel(r * .62, r * .62, length - .1, length + .04, 6, 'd');
    m.glow(tip.cap1, 0, length + .06, 0, r * 1.38, a.color, shot * .94);
    m.anchor(a.slot + 'Belt' + i, 0, length + .06, 0, 0, 1, 0, tip.cap1);
    if (!i) m.anchor(a.slot, 0, length + .06, 0, 0, 1, 0, tip.cap1);
    m.pop();
  }
}

function workshopBeltgun(m, stage, a) {
  const bursts = a.weaponId === 'burstBelt', twins = !bursts && stage >= 3;
  const columns = twins ? (stage === 4 ? [0.06, 2.94] : [0.18, 2.60]) : [0.76];
  const length = bursts ? 8.82 : [0, 7.56, 9.10, 10.35, 11.45][stage];
  const bodyX = twins ? 1.44 : 0.78, bodyWidth = twins ? 4.64 : 3.34;
  const edge = bodyX + bodyWidth * 0.5;
  const cassetteX = bursts ? 4.45 : [0, 3.88, 4.68, 5.47, 6.08][stage];
  const cassetteY = stage === 4 ? -0.34 : 0.34;
  const cassetteWidth = [0, 2.34, 3.04, 2.82, 3.23][stage];
  const cassetteLength = [0, 3.20, 5.28, 4.75, 6.94][stage];
  const cassetteTop = [0, 0.66, 2.55, 1.42, 2.12][stage];
  const release = a.beltReload === undefined ? 0 : ease.outCubic(seg(a.beltReload, 0, 0.32)) *
    (1 - ease.inOutCubic(seg(a.beltReload, 0.57, 1)));
  const slide = [0, 1.48, 1.78, 1.94, 2.82][stage] * release;
  const brass = mixHex('#f2b66d', a.color, 0.18);
  m.push(); m.sc(a.side, 1, 1);
  // The cartridge block is seated outboard of the unchanged mounting shoe.
  const offset = a.beltRearClose ? 4.28 : twins ? 1.49 : 0.98;
  if (a.beltRearClose) m.box(-1.31, -1.25, -1.38, offset + 0.48, 1.22, -0.54, 'd');
  m.t(offset, a.slot === 'chest' ? 0.97 : 0, 0);
  const bodyY = twins ? 0.10 : 0.68, bodyDepth = twins ? 5.35 : 5.74;
  const receiver = workshopHousing(m, bodyX, bodyY, bodyWidth, bodyDepth, -1.55, 1.11, 'm');
  if (a.beltVariant) {
    // The receiver stays seated when the cassette is withdrawn or the barrels recoil.
    paintModuleRarity(m, receiver.t, a.beltVariant, [bodyX,-1.01,1.11], [twins ? 1.56 : 1.22,0,0], [0,.94,0]);
    paintModuleRarity(m, receiver.s[0], a.beltVariant, [bodyX,bodyY-bodyDepth/2,-.18], [1.02,0,0], [0,0,.68]);
  }
  for (const y of stage === 4 ? [-2.06, 1.93] : [0.18]) {
    const tip = cassetteX + (stage === 4 ? 1.20 : 0.44);
    const depth = stage === 4 ? 0.56 : 0.43;
    m.box(edge - 0.36, y - depth, -1.66, tip, y + depth, -1.15, 'd');
    m.box(tip - 0.43, y - depth - 0.10, -1.67, tip + 0.08, y + depth + 0.10, -0.87, 'l');
  }

  m.push(); m.t(slide, 0, 0);
  const cassette = workshopHousing(m, cassetteX, cassetteY, cassetteWidth, cassetteLength,
    -1.47, cassetteTop, 'l');
  if (bursts) for (let group = 0; group < 3; group++) {
    const y = cassetteY - 2.15 + group * 1.95;
    m.box(cassetteX - .65, y - .42, cassetteTop - .02, cassetteX + .91, y + .42, cassetteTop + .09, 'd');
    m.line(cassette.t, cassetteX -.48, y, cassetteTop+.11, cassetteX+.72, y, cassetteTop+.11,
      (a.beltFeed < (group + 1) / 3) ? a.color : '#45546c', .96, .72).signal = true;
  }
  m.mark('beltCassette' + a.slot, cassetteX, cassetteY, cassetteTop * 0.40);
  const windowLeft = cassetteX + (stage === 2 || stage === 4 ? -cassetteWidth * 0.31 : 0.30);
  m.box(windowLeft, cassetteY - cassetteLength * 0.36,
    cassetteTop - 0.14, cassetteX + cassetteWidth * 0.41, cassetteY + cassetteLength * 0.35,
    cassetteTop + 0.06, 'd');
  const visible = (1 - a.beltFeed) * cassetteLength * 0.53;
  if (visible > 0.06) {
    const x = windowLeft + (stage === 2 || stage === 4 ? 0.36 : 0.22);
    const first = cassetteY - cassetteLength * 0.26;
    const w = stage === 2 || stage === 4 ? 0.82 : 0.32;
    const belt = m.box(x, first, cassetteTop + 0.03, x + w, first + visible, cassetteTop + 0.11, 'm');
    belt[5].signalColor = mixHex('#594b45', brass, 0.67);
  }
  m.line(cassette.t, cassetteX - cassetteWidth * 0.26, cassetteY + cassetteLength * 0.28,
    cassetteTop + 0.01, cassetteX + cassetteWidth * 0.16, cassetteY + cassetteLength * 0.28,
    cassetteTop + 0.01, a.color, 0.95, 0.75).signal = true;
  m.pop();

  const left = edge - (stage === 1 ? 0.95 : 1.22), right = cassetteX + 0.16;
  const feedY = stage === 4 ? 1.08 : 1.30;
  const height = stage === 1 ? 0.93 : 1.34;
  const breadth = stage === 1 ? 0.40 : stage === 2 ? 0.58 : 0.61;
  m.box(left - 0.21, feedY - breadth - 0.19, height - 0.33, edge + 0.28,
    feedY + breadth + 0.19, height + 0.04, 'd');
  if (stage >= 2) for (const side of [-1, 1]) {
    const y = feedY + side * (breadth + 0.09);
    m.box(left - 0.11, y - 0.08, height - 0.18, edge + 0.59, y + 0.08, height + 0.24, 'l');
  }
  // Cartridges travel in one fixed channel so the receiver never slides with the cassette.
  const limit = lerp(right, left, clamp(release * 1.40, 0, 1));
  if (limit - left > 0.095)
    m.box(left, feedY - breadth * 0.69, height - 0.12, limit, feedY + breadth * 0.69, height + 0.06, 'd');
  const pitch = stage === 1 ? 0.62 : 0.76;
  const progress = (a.beltFeed * (stage === 4 ? 12 : 8)) % 1;
  for (let x = left - progress * pitch; x < limit; x += pitch) {
    const from = Math.max(left, x), to = Math.min(limit, x + pitch * 0.70);
    if (to - from < 0.095) continue;
    const link = m.box(from, feedY - breadth, height, to, feedY + breadth, height + 0.24, 'm');
    link[5].signalColor = mixHex('#594b45', brass, 0.69);
  }

  for (const [index, x] of columns.entries()) {
    const shot = index ? a.beltShot1 : a.beltShot0;
    const outside = bursts ? 1.02 : twins ? (stage === 4 ? 0.81 : 0.76) : 0.84;
    m.push(); m.t(x, 0, 0);
    m.barrel(outside + 0.17, outside + 0.14, 2.49, 4.50, 8, 'd');
    m.t(0, -shot * (stage === 1 ? 0.31 : 0.52), 0);
    m.barrel(outside * 0.74, outside * 0.59, 3.77, length - 0.92, 8, 'm');
    m.barrel(outside, outside * 0.87, length - 1.22, length, 8, 'l');
    const muzzle = m.barrel(outside * 0.59, outside * 0.59, length - 0.18, length + 0.035, 8, 'r');
    if (shot > 0.04) workshopPort(m, muzzle.cap1, 0, length + 0.065, 0, a.color, shot, 1.38);
    m.anchor(a.slot + 'Belt' + index, 0, length + 0.04, 0, 0, 1, 0, muzzle.cap1);
    if (index === 0) m.anchor(a.slot, 0, length + 0.04, 0, 0, 1, 0, muzzle.cap1);
    m.pop();
  }
  m.pop();
}

function workshopCannon(m, stage, a) {
  const heavy = stage === 4 && a.weaponId === 'siegeSlug';
  const axis = stage >= 3 ? 3.07 : 2.57;
  const range = heavy ? 15.18 : [0, 8.15, 10.24, 12.08, 12.72][stage];
  const railEnd = heavy ? 7.72 : [0, 3.40, 5.55, 6.30, 6.98][stage];
  const recoil = a.cannonRecoil * (heavy ? 1.85 : [0, 0.51, 0.88, 1.17, 1.35][stage]);
  const charge = a.cannonCharge ?? 0;
  const flash = a.cannonFlash;
  const collarRadius = heavy ? 2.18 : [0, 1.47, 1.64, 2.47, 1.83][stage];
  const glowColor = mixHex(a.color, '#fff1cf', Math.max(charge * 0.38, flash * 0.63));

  m.push(); m.sc(a.side, 1, 1);
  const offset = a.cannonRearClose ? 2.48 : 0;
  const feedY = a.slot === 'chest' ? 1.53 : 0;
  if (a.cannonRearClose) m.box(-1.32, -1.25, -1.41, offset + 1.53, 1.16, -0.29, 'd');
  m.t(offset, feedY, 0);
  // Sole, fixed fork and bearing. The bearing never follows the recoil shaft.
  workshopHousing(m, 1.31, -0.20, 3.87, 3.97, -1.55, -0.36, 'd');
  m.box(0.78, -0.96, -1.53, axis + 1.48, 1.26, -1.04, 'm');
  for (const side of [-1, 1]) {
    const x = axis + side * 1.34;
    m.prism([[-1.37,-1.43],[1.67,-1.43],[1.48,0.14],[0.74,0.94],[-0.75,0.94],[-1.37,0.38]],
      x - 0.28, x + 0.28, 'x', 'm');
  }
  m.push(); m.t(axis, -0.18, -0.05); m.ry(Math.PI/2);
  const bearing = m.cyl(0.71, 0.71, -1.68, 1.68, 8, 'd');
  bearing.cap0.tone = bearing.cap1.tone = 'l';
  m.mark('cannonBearing' + a.slot, 0, 0, 0);
  m.pop();

  for (const side of [-1, 1]) {
    const x = axis + side * (stage === 1 ? 1.31 : 1.61);
    const halfWidth = stage === 1 ? 0.32 : 0.50;
    const guide = m.box(x - halfWidth, 0.89, -1.63, x + halfWidth, railEnd, -1.05, stage === 1 ? 'd' : 'l');
    if (stage >= 2) {
      guide[5].signalColor = '#49687e';
      m.box(x - 0.61, railEnd - 0.71, -1.64, x + 0.61, railEnd + 0.08, -0.61, 'l');
      m.strut([x, 1.32, -1.22], [axis + side * 1.05, 0.52, -1.41], 0.58, 0.58, 5, 'd');
    }
  }

  if (heavy) {
    const chamber = workshopHousing(m, axis, -1.79, 2.72, 4.65, 0.17, 3.22, 'm');
    const top = m.box(axis - .75, -3.58, 3.13, axis + .75, -.15, 3.37, 'r');
    const live = Math.max(charge, flash);
    top[5].signalColor = mixHex('#574836', glowColor, 0.32 + live * 0.61);
    m.line(chamber.t, axis - .52, .12, 3.24, axis + .52, .12, 3.24, a.color, .8, .83).signal = true;
    for (const edge of [-1, 1]) {
      const x = axis + edge * 1.22;
      m.strut([x, -.93, 1.25], [axis + edge * .94, 1.68, -.42], .68, .69, 6, 'd');
    }
    if (live > .03) m.glow(top[5], axis, -1.84, 3.39, 1.25 + .92 * live, glowColor, .68 * live);
    m.mark('cannonCell' + a.slot + '0', axis, -1.84, 3.39);
  }
  if (stage === 4 && !heavy) for (const [index, side] of [-1, 1].entries()) {
    const x = axis + side * 1.64;
    const live = index === a.cannonCell ? Math.max(charge, flash) : 0;
    const cellColor = mixHex(a.color, index === 0 ? '#ffdca0' : '#fa8c73', 0.42);
    const windowColor = mixHex(cellColor, '#fff1cf', live * 0.62);
    const chamber = workshopHousing(m, x, -1.35, 2.14, 4.34, 0.20, 2.76, 'm');
    const lens = m.box(x - 0.77, -2.85, 2.64, x + 0.77, -0.48, 2.83, 'r');
    lens[5].signalColor = mixHex('#352b46', windowColor, 0.67 + live * 0.27);
    m.line(chamber.t, x - 0.56, -0.16, 2.78, x + 0.56, -0.16, 2.78,
      cellColor, 0.94, 0.56 + live * 0.44).signal = true;
    if (live>0.03) m.glow(lens[5], x, -1.53, 2.86, 1.48 + 1.3 * live, windowColor, live * 0.73);
    m.strut([x, 0.53, 1.36], [axis, 1.71, 0.16], 0.67, 0.58, 6, 'd');
    m.mark('cannonCell' + a.slot + index, x, -1.53, 2.85);
  }

  m.push(); m.t(axis, -recoil, 0);
  const radius = stage===1 ? 1.25 : 1.28;
  m.barrel(radius + 0.13, radius - 0.07, 1.70, range - 1.06, 10, 'm');
  m.box(-1.31, 2.25, -1.32, 1.31, 3.52, -0.49, 'l');
  if (heavy) {
    const jacket = m.barrel(1.47, 1.49, 3.48, range - 3.92, 8, 'm');
    m.box(-.61, 4.20, 1.35, .61, range - 4.68, 1.70, 'l');
    jacket.cap1.signalColor = mixHex('#69523a', a.color, .31 + .31 * charge);
    m.barrel(1.66, 1.7, range - 3.92, range - 2.93, 8, 'd');
  }
  if (stage === 3) m.barrel(1.47, 1.92, range - 3.44, range - 2.65, 8, 'm');
  if (heavy) {
    const profile = [[-2.42,-1.27],[-1.53,-2.14],[1.53,-2.14],[2.42,-1.27],
      [2.42,1.27],[1.53,2.14],[-1.53,2.14],[-2.42,1.27]];
    const collar = m.prism(profile, range - 2.92, range, 'y', 'l');
    collar.t.signalColor = mixHex('#6a533a', glowColor, 0.34 + charge * 0.30 + flash * 0.33);
  } else {
    const collar = m.barrel(collarRadius * 0.86, collarRadius, range - (stage === 3 ? 2.65 : 1.81), range, 8, 'l');
    if (stage === 3) collar.cap1.signalColor = mixHex('#594343', glowColor, 0.16 + flash * 0.52);
  }
  const boreRadius = collarRadius * 0.67;
  const bore = m.barrel(boreRadius, boreRadius, range - 0.13, range + 0.046, 8, 'r');
  if (charge>0.02 || flash>0.02) {
    m.glow(bore.cap1, 0, range + 0.06, 0, boreRadius * (1.14 + 0.5 * charge + 2.0 * flash),
      glowColor, Math.min(1, 0.56 * charge + flash));
  }
  m.anchor(a.slot + 'Cannon', 0, range + 0.06, 0, 0, 1, 0, bore.cap1);
  m.anchor(a.slot, 0, range + 0.06, 0, 0, 1, 0, bore.cap1);
  m.pop(); m.pop();
}

function workshopArcLauncher(m, stage, a) {
  const pinpoint = a.weaponId === 'pinpoint';
  const twin = stage === 4 && !pinpoint;
  const shoulder = a.slot === 'shL' || a.slot === 'shR';
  const radius = twin ? 1.81 : [0, 1.98, 2.4, 2.78, 3.08][stage];
  const length = pinpoint ? 9.16 : [0, 5.18, 5.97, 6.51, 6.78][stage];
  const total = (twin ? 2 * radius + .26 : radius) + .29;
  const rise = shoulder ? total + .3 : 0;
  if (shoulder) {
    // The saddle shares the same axial block, tilted clear of its own foot.
    workshopHousing(m, 0, .33, radius * 2, 2.95, -.22, rise + .05, 'd');
  }
  m.push();
  m.t(0, 0, rise);
  m.rx(shoulder ? .36 : 0);
  const base = m.prism(workshopArmSection(radius + .38, total, .84), -.26, 2.53, 'y', 'm');
  paintModuleRarity(m, base.s[4], a.edition, [0,1.19,total], [radius*.62,0,0], [0,.9,0]);
  const tiers = twin ? [-radius - .21, radius + .21] : [0];
  for (const [index, tier] of tiers.entries()) {
    const age = a.t - (a.grenadeShots?.[index] ?? -Infinity);
    const recoil = ease.outCubic(seg(age,0,.045)) * (1 - ease.inOutCubic(seg(age,.08,.28)));
    const flash = age >= 0 ? 1 - seg(age,0,.11) : 0;
    const ring = stage === 1 ? 1.13 : 1.82;
    m.mark('grenadeBearing' + a.slot + index, 0, 1.15, tier);
    m.push();
    m.t(0, -(pinpoint ? .88 : .63) * recoil, tier);
    m.barrel(radius * .84, radius * .82, 2.4, length - ring + .06, 8, 'm', true);
    if (pinpoint) m.barrel(radius * .98, radius * .98, 3.94, 5.26, 8, 'd');
    m.barrel(radius*.93, radius, length - ring, length, 8, 'l', true);
    const glass = m.barrel(radius*.71, radius*.71, length-.12, length+.03, 8, 'd');
    m.glow(glass.cap1, 0,length+.04,0, radius, a.color, flash);
    m.anchor(a.slot + 'Grenade' + index, 0,length+.04,0, 0,1,0, glass.cap1);
    if (!index) m.anchor(a.slot, 0,length+.04,0, 0,1,0, glass.cap1);
    m.pop();
  }
  m.pop();
}

function paintProjectionEdition(m, receiver, a, width, top) {
  const variant = a.projectionEdition;
  if (!variant) return;
  const x = width*.5*a.side;
  paintModuleRarity(m,receiver.s[a.side > 0 ? 2 : 6],variant,[x,.42,-.19],[0,1.04,0],[0,0,.65]);
  paintModuleRarity(m,receiver.t,variant,[x*.55,-1.01,top],[.64,0,0],[0,.85,0]);
}

function workshopNovaRotor(m, a, power) {
  const disk = m.barrel(3.62, 3.62, 12.28, 12.45, 8, 'd').cap1;
  for (let i = 0; i < 3; i++) {
    const turn = i * TAU / 3 - a.flameSpin;
    const sx = -Math.sin(turn), sy = Math.cos(turn);
    m.push();
    m.t(1.91*sx, 12.45, 1.91*sy);
    // These apertures are cut into a single plane. Sorting three shallow
    // caps separately would hide the far one behind its own plate.
    for (const [radius, col] of [[1.29,'#9bafc1'], [.98,'#0b1725']]) {
      const pts = Array.from({length: 8}, (_, k) => m.P(radius*Math.cos(k*TAU/8), .01, radius*Math.sin(k*TAU/8)));
      m.dec(disk, { k:'inlay', pts, col });
    }
    m.glow(disk, 0,.02,0, 1.32, a.color, .38 + power*.61);
    m.anchor(i ? a.slot+'Jet'+i : a.slot, 0,.03,0, sx,sy,0, disk);
    if (a.plume > 0) {
      const reach = 19 * a.plume * (.94 + .06*Math.sin(a.t*23));
      const jet = m.flame(0,.03,0, sx,sy,0, reach, 2.26*a.plume, '#ff702b');
      jet.under = false; jet.auto = true; jet.al = a.plume;
      const light = m.glow(null, sx*reach*.46,.03+sy*reach*.46,0, 2.9*a.plume, '#ff9a44', .46*a.plume);
      light.auto = true;
    }
    m.pop();
  }
}

function workshopFlamer(m, stage, a) {
  const forge = a.weaponId === 'forgejet';
  const rotary = stage === 4 && !forge;
  const power = Math.max(a.fire, a.plume);
  const width = [0, 3.36, 4.1, 5.32, 5.82][stage];
  const reserve = a.projectionEdition?.id === 'hot-reserve';
  const height = reserve ? 2.7 : stage <= 2 ? 1.21 : 1.74;
  const base = workshopHousing(m, 0, 1.64, width, 3.8, -height, height, 'm');
  paintModuleRarity(m, base.t, a.projectionEdition, [0,1.64,height+.01], [width*.33,0,0], [0,1.19,0]);
  const vent = a.projectionEdition?.id === 'rear-dump';
  if (stage === 3 || vent) {
    // The small return face sits above the sleeve rather than through it.
    workshopHousing(m, 0, 1.7, 2.92, 3.05, 1.48, 3.86, 'd');
    m.push();
    m.t(0, .48, 3.54);
    m.rz(Math.PI);
    m.barrel(.91, 1.13, -.75, .85, 8, 'm');
    const lip = m.barrel(.78, .81, .79, .89, 8, 'r');
    if (stage === 3) m.anchor(a.slot+'Rear', 0,.91,0, 0,1,0, lip.cap1);
    if (vent) {
      m.anchor(a.slot+'ThermalVent', 0,.91,0, 0,1,0, lip.cap1);
      m.glow(lip.cap1, 0,.91,0, 1.35, a.color, Math.max(a.thermalCharge*.55, a.thermalFlash));
    }
    m.pop();
  }
  function bell(length, radius, key, start) {
    const throat = radius * .47;
    const edge = radius * (a.projectionEdition?.id === 'nozzle-lips' ? .74 : stage < 3 ? 1.31 : 1.14);
    m.barrel(throat*.9, throat, start, length * .58, 8, 'd');
    m.barrel(throat, edge, length * .56, length, 8, 'l', true);
    const mouth = m.barrel(edge*.74, edge*.74, length-.12, length+.04, 8, 'r');
    m.glow(mouth.cap1, 0,length+.06,0, radius*(.66 + power*.32), a.color, .14 + power*.79);
    m.anchor(key, 0,length+.06,0, 0,1,0, mouth.cap1);
    if (a.plume > 0) {
      const reach = (forge ? 29 : 11 + radius*3.4) * a.plume * (.94 + .06*Math.sin(a.t*23));
      const jet = m.flame(0,length+.06,0, 0,1,0, reach, radius*(forge ? .82 : 1.15)*a.plume, '#ff702b');
      jet.under = false; jet.auto = true; jet.al = a.plume;
      const light = m.glow(null, 0,length+.06+reach*.46,0, radius*1.4*a.plume, '#ff9a44', .46*a.plume);
      light.auto = true;
    }
  }
  if (rotary) {
    // One flared shell continues the arm. Only its three recessed outlets
    // orbit the forearm axis, while the streams still sweep the arena.
    m.barrel(2.16, 2.42, 3.4, 5.84, 8, 'd');
    m.barrel(2.42, 4.39, 5.84, 10.83, 8, 'm', true);
    m.barrel(4.39, 4.39, 10.83, 12.28, 8, 'l', true);
    workshopNovaRotor(m, a, power);
    return;
  }
  const length = forge ? 13.35 : [0, 7.68, 8.86, 10.1][stage];
  const radius = forge ? 2.48 : [0, 2.68, 3.03, 3.56][stage];
  bell(length, radius, a.slot, 3.34);
  if (stage >= 2) for (const sign of [-1, 1]) {
    // The broad shutters open around the bell. Keep their hinges embedded
    // in the fixed socket while the front corners spread with the effect.
    m.push();
    m.t(sign*(width*.5 - .52), 3.05, 0);
    m.sc(sign, 1, 1);
    m.rz(-(forge ? .08 : .19) - power*(stage === 2 ? .18 : .31));
    const end = length - (stage === 2 ? 4.87 : 3.3);
    const h = stage === 2 ? .87 : 1.49;
    m.prism([[-.35,-.65], [.84,-.35], [1.32,end-1.11], [.65,end], [.06,end-.31]], -h,h, 'z', 'm');
    m.pop();
  }
}

function workshopCryoLens(m, width, height, end, a, power, suffix, color = a.color) {
  const half = width / 2, rim = height / 2;
  const casing = m.box(-half, end - 1.5, -rim, half, end, rim, 'l');
  paintModuleRarity(m, casing[5], a.edition, [0,end-.77,rim+.008], [half*.82,0,0], [0,.62,0]);
  paintModuleRarity(m, casing[a.side > 0 ? 1 : 0], a.edition,
    [a.side*(half+.008),end-.77,0], [0,.62,0], [0,0,rim*.68]);
  const glass = m.box(-half + .39, end - .09, -rim + .38, half - .39, end + .04, rim - .38, 'd')[3];
  glass.signalColor = mixHex('#366684', color, .55 + .45 * power);
  workshopPort(m, glass, 0, end + .04, 0, color, power, width * .25);
  if (suffix === 'CryoMain' || suffix === 'CryoFork0') m.anchor(a.slot, 0, end + .07, 0, 0, 1, 0, glass);
  m.anchor(a.slot + suffix, 0, end + .07, 0, 0, 1, 0, glass);
}

function workshopCryoFork(m, a) {
  const power = a.cryoActive;
  const yaw = a.cryoForkYaw || [-0.28, 0.28];
  if (a.slot === 'shL' || a.slot === 'shR') {
    // On a shoulder socket the spreader sits on the outer side of a short
    // offset bracket, where an inward turn still clears the helmet.
    const shift = a.side * 2.70;
    m.strut([0, 0.74, 0.47], [shift, 0.74, 0.86], 1.13, 1.18, 8, 'd');
    m.t(shift, 0, 0.34);
  }
  // The slot foot stays fixed. Two low cheeks carry the bridge above the wrist.
  m.box(-1.68, 0.42, -1.05, 1.68, 3.24, 1.25, 'd');
  const bridge = workshopHousing(m, 0, 2.85, 8.86, 2.44, -0.66, 0.67, 'l');
  m.box(-1.07, 1.72, 0.64, 1.07, 3.64, 1.18, 'm');
  m.anchor(a.slot + 'CryoForkAxis', 0, 2.85, 1.46, 0, 1, 0);
  for (const [index, side] of [-1, 1].entries()) {
    const color = CRYO_FORK_COLORS[index];
    m.line(bridge.t, side * 0.94, 2.82, 0.69, side * 3.04, 2.82, 0.69, color, 0.76, 0.58).signal = true;
    m.push();
    m.t(side * 3.18, 3.11, 0);
    m.cyl(1.33, 1.17, 0.44, 1.48, 8, 'd');
    m.t(0, 0, 1.46);
    m.anchor(a.slot + 'CryoForkPivot' + index, 0, 0, 0, 0, 1, 0);
    m.rz(-yaw[index]);
    const arm = workshopHousing(m, 0, 1.32, 2.76, 3.92, -0.75, 0.72, 'm');
    m.line(arm.t, 0, 0.39, 0.73, 0, 2.19, 0.73, color, 0.7, 0.56 + 0.35 * power).signal = true;
    workshopCryoLens(m, 3.25, 2.62, 4.42, a, power, 'CryoFork' + index, color);
    if (a.cryoForkPreview && power > 0.12) {
      m.line(null, 0, 4.46, 0, 0, 13.8, 0, color, 1.8, 0.44 * power);
      m.line(null, 0, 4.46, 0, 0, 12.6, 0, '#f2fbff', 0.73, 0.90 * power);
    }
    m.pop();
  }
}

function workshopCryo(m, s, a) {
  m.prism(workshopArmSection(2.32, 1.64, .64), -.26, 3.04, 'y', 'm');
  if (a.weaponId === 'cryofork') { workshopCryoFork(m, a); return; }
  if (s === 4) {
    // Both optics ride in the same frame. The stem stays inside the sliding
    // collar even at full extension. The narrow upper lens has its own stroke.
    m.prism(workshopArmSection(1.71,1.31,.43), 3.04, 7.54, 'y', 'd');
    m.push();
    m.t(0, .82*a.cryoActive, 0);
    const shoe = m.prism([[-1.95,5.83], [1.95,5.83], [4.53,9.21], [4.53,9.69],
      [-4.53,9.69], [-4.53,9.21]], -1.54,1.56, 'z', 'm');
    for (const sign of [-1, 1]) {
      m.line(shoe.t, sign*1.52,6.51,1.57, sign*3.47,9.09,1.57, a.color,1,.75).signal = true;
    }
    const frame = m.prism(workshopArmSection(4.69,2.24,.76).map(([x,z]) => [x,z+.52]),
      9.69,12.12, 'y', 'l');
    paintModuleRarity(m, frame.s[4], a.edition, [0,10.8,2.77], [2.78,0,0], [0,.82,0]);
    const pts = workshopArmSection(4.04,1.05,.34).map(([x,z]) => m.P(x,12.13,z));
    m.dec(frame.t, {k:'inlay', pts, col:'#122334'});
    m.line(frame.t, -3.48,12.14,0, 3.48,12.14,0, a.color,1.35,.86).signal = true;
    workshopPort(m, frame.t, 0,12.14,0, a.color,a.cryoActive,2.12);
    m.anchor(a.slot, 0,12.15,0, 0,1,0, frame.t);
    m.anchor(a.slot+'CryoMain', 0,12.15,0, 0,1,0, frame.t);
    const end = 12.32 + .75*a.cryoAux;
    const aux = m.prism(workshopArmSection(2.96,.46,.25).map(([x,z]) => [x,z+1.79]),
      12.12,end, 'y', 'd');
    workshopPort(m, aux.t, 0,end+.02,1.79, a.color,a.cryoAux,1.4);
    m.anchor(a.slot+'CryoAux', 0,end+.03,1.79, 0,1,0, aux.t);
    m.pop();
    return;
  }
  const length = [0, 7.7, 9.28, 10.74][s];
  const narrow = a.edition?.id === 'narrow-optic';
  const frost = a.edition?.id === 'frost-latch';
  const width = [0, 5.45, 6.62, 8.18][s] * (narrow ? .69 : frost ? 1.12 : 1);
  const extension = a.cryoActive * (s < 2 ? .18 : .82);
  // Open frame. The two leaves overlap the wrist even at full extension.
  m.push();
  m.t(0, extension, 0);
  for (const sign of [-1, 1]) {
    const outer = frost ? 1.71 : 1.39;
    const x = a.edition?.id === 'fast-charge' ? 1.68 : .92;
    m.prism([[1.88,.75],[1.88,outer],[length-2.8,outer],[length-1.38,.8],[length-1.38,.27]]
      .map(([y,z]) => [y,sign*z]), -x, x, 'x', 'm');
    if (s >= 3) {
      const cheek = m.prism([[.63, length-5.22], [1.31, length-5.22], [width*.47, length-1.42],
        [width*.28, length-1.42]].map(([u,v]) => [sign*u,v]), -.52,.52, 'z', 'm');
      m.line(cheek.t, sign*1.19,length-4.31,.53, sign*width*.34,length-1.88,.53, a.color,1,.73).signal = true;
    }
  }
  workshopCryoLens(m, width, frost ? 2.85 : s === 1 ? 1.69 : 2.12, length, a, a.cryoActive, 'CryoMain');
  m.pop();
}

const WORKSHOP_SAW_RADII = [0, 6.8, 9.3, 10.6, 12.1];
const RELAY_SAW_RADIUS = 9.5;

// One physical annular blade. Its hollow centre stays open at every viewing angle.
// Adjacent tooth sectors share vertices, with only the inner and outer contour drawn.
function workshopSawRotor(m, stage, radius, phase, relay = false) {
  const teeth = relay ? 7 : stage + 5;
  const root = radius * 0.78;
  const inside = radius * 0.54;
  const thick = radius * 0.072;
  const polar = (r, angle) => [r * Math.cos(angle), r * Math.sin(angle)];
  m.push();
  m.rz(phase);
  const ring = m.beginPrim(0, 0, 0);
  const upper = [], lower = [], innerTop = [], innerBottom = [];
  for (let tooth = 0; tooth < teeth; tooth++) {
    const angle = TAU * tooth / teeth;
    const hole = polar(inside, angle);
    innerTop.push(m.vx(...hole, thick));
    innerBottom.push(m.vx(...hole, -thick));
    for (const [offset, r] of [[0, root], [0.26, radius], [0.53, radius * 0.99]]) {
      const tip = polar(r, angle + offset * TAU / teeth);
      upper.push(m.vx(...tip, thick));
      lower.push(m.vx(...tip, -thick));
    }
  }
  for (let tooth = 0; tooth < teeth; tooth++) {
    const i = tooth * 3, next = (tooth + 1) % teeth;
    const j = next * 3;
    const middle = polar((inside + root) * 0.5, (tooth + 0.5) * TAU / teeth);
    const material = m.P(...middle, 0);
    for (const [edge, hole] of [[upper, innerTop], [lower, innerBottom]]) {
      const face = m.face([hole[tooth], edge[i], edge[i+1], edge[i+2], edge[j], hole[next]], relay ? 'a' : 'l', material);
      face.edges = [[edge[i],edge[i+1]], [edge[i+1],edge[i+2]], [edge[i+2],edge[j]], [hole[next],hole[tooth]]];
      face.cond = [];
    }
    m.face([innerTop[tooth], innerTop[next], innerBottom[next], innerBottom[tooth]], 'd', material);
    for (let k = i; k < i + 3; k++) {
      const n = (k + 1) % upper.length;
      m.face([upper[k], upper[n], lower[n], lower[k]], k === i ? 'm' : 'l', material);
    }
  }
  m.endPrim(ring);
  const spokes = stage === 4 && !relay ? 4 : 3;
  for (let i = 0; i < spokes; i++) {
    m.push();
    m.rz(i * TAU / spokes);
    m.prism([[radius*.11,-radius*.14], [radius*.49,-radius*.07], [radius*.61,radius*.09],
      [radius*.53,radius*.15], [radius*.24,radius*.08], [radius*.12,radius*.15]],
      -thick*.7, thick*.7, 'z', 'm');
    m.pop();
  }
  m.cyl(radius*.24, radius*.23, -thick*1.65, thick*1.65, 6, 'd');
  m.cyl(radius*.15, radius*.12, thick*1.58, thick*2.06, 6, 'l');
  m.pop();
}

function workshopThrowBounds(m, radius, range, sweep = range * .21) {
  const bounds=[];
  for (const x of [-radius-sweep,radius+sweep]) {
    for (const y of [-radius,range+radius]) {
      for (const z of [-radius,radius+3.4]) bounds.push(m.P(x,y,z));
    }
  }
  return bounds;
}

// The detachable edge follows a closed arc in the receiver's frame. The view
// reserves its entire flight once, so returning to the fork never pulls the camera.
function workshopPreviewThrow(m, a, radius, range, side, draw, outwardSpan, returnArc = false) {
  if (a.previewThrow===undefined) { draw(0); return; }
  const u=a.previewThrow, lift=Math.sin(Math.PI*u);
  const span=outwardSpan ?? range*.21;
  const sweep=returnArc ? Math.sin(Math.PI*seg(u,.38,1))**2*span
    : outwardSpan===undefined ? Math.sin(TAU*u)*span : lift*lift*span;
  const bounds=workshopThrowBounds(m,radius,range,span);
  (m.throwBounds ||= {})[a.slot]=bounds;
  (m.framePoints ||= []).push(...bounds);
  const first=m.prims.length;
  m.push(); m.t(side*sweep,range*lift,3.4*lift);
  draw(u);
  m.pop();
  if (u>0 && u<1) for (let i=first;i<m.prims.length;i++) m.prims[i].airborne=true;
}

const WORKSHOP_TRIGON_RADII = [0, 3.35, 4.15, 4.72, 4.94];
const WORKSHOP_TRIGON_POINTS = [[0, 1], [-Math.sqrt(3) / 2, -0.5], [Math.sqrt(3) / 2, -0.5]];

function trigonFrameColor(color = '#a5f7ea', secondary = false, longReach = false) {
  if (longReach) return mixHex(color, '#ffb65f', 0.28);
  return secondary ? mixHex(color, '#aa83ff', 0.9) : mixHex(color, '#63e5ef', 0.58);
}

function trigonFrameTones(color, secondary = false, longReach = false, editionGrade) {
  return {
    shell: '#293546', bracket: '#182439', armor: '#4c596b', contact: '#c4deed',
    nose: longReach ? '#708097' : secondary ? '#35445b' : '#586980',
    copper: '#495a70', outline: '#c6d6e8', core: mixHex(color, '#ffffff', 0.81),
  };
}

const TRIGON_FRAME_LAYOUTS = new Map();
function trigonFrameLayout(stage = 1, secondary = false, longReach = false) {
  const key = stage * 4 + Number(secondary) * 2 + Number(longReach);
  if (TRIGON_FRAME_LAYOUTS.has(key)) return TRIGON_FRAME_LAYOUTS.get(key);
  // One open triangular loop for the wrist and the flight. Its three broad
  // corner plates are legible even when the frame is only a few points wide.
  const blocks = [], traces = [];
  const block = (points, tone, depth) => blocks.push({ points, tone, depth }) - 1;
  const trace = (points, kind, block) => traces.push({ points, kind, block });
  const inner = secondary ? .67 : [0, .7, .64, .59, .54][stage];
  const depth = secondary ? .072 : .075 + .008 * stage;
  for (let i = 0; i < 3; i++) {
    const theta = Math.PI * 2 * i / 3;
    const c = Math.cos(theta), s = Math.sin(theta);
    const turn = points => points.map(([x, y]) => [x * c - y * s, x * s + y * c]);
    const edge = block(turn([[-.866, -.50], [.866, -.50], [.866 * inner, -.50 * inner], [-.866 * inner, -.50 * inner]]), 'shell', depth);
    trace(turn([[-.46, -.427], [.46, -.427]]), 'beam', edge);
    const w = secondary ? .166 : .18 + stage * .022;
    const tip = longReach && i === 0;
    const plate = block(turn([[-w, .62], [-.085, tip ? 1.18 : .996], [.085, tip ? 1.18 : .996],
      [w, .62], [0, .515]]), i ? 'armor' : 'nose', depth + .058);
    trace(turn([[-w*.57, .726], [0, .62], [w*.57, .726]]), 'signal', plate);
  }
  const layout = { blocks, traces };
  TRIGON_FRAME_LAYOUTS.set(key, layout);
  return layout;
}

function workshopTrigonFrame(m, radius, color, fire = 0, stage = 1, secondary = false, longReach = false, editionGrade) {
  const { blocks, traces } = trigonFrameLayout(stage, secondary, longReach);
  const tones = trigonFrameTones(color, secondary, longReach, editionGrade);
  const frame = m.beginPrim(0, 0, 0);
  const faces = blocks.map(({points, tone, depth}) => {
    const z = depth * radius;
    const geometry = points.map(([x, y]) => [x * radius, y * radius]);
    let cx = 0, cy = 0;
    for (const [x, y] of geometry) { cx += x; cy += y; }
    const center = m.P(cx / points.length, cy / points.length, 0);
    const top = geometry.map(([x, y]) => m.vx(x, y, z));
    const bottom = geometry.map(([x, y]) => m.vx(x, y, -z));
    for (let i = 0; i < top.length; i++) {
      const next = (i + 1) % top.length;
      m.face([bottom[i], bottom[next], top[next], top[i]], 'd', center);
    }
    const caps = [m.face(bottom, 'm', center), m.face(top, 'l', center)];
    caps[0].signalColor = mixHex('#141f30', tones[tone], 0.64);
    caps[1].signalColor = tones[tone];
    return caps;
  });
  for (const { points, kind, block } of traces) for (const [index, face] of faces[block].entries()) {
    const z = (index ? 1 : -1) * (blocks[block].depth * radius + 0.009);
    for (let i = 1; i < points.length; i++) {
      const [x, y] = points[i - 1], [ex, ey] = points[i];
      const draw = (tint, width, opacity) => {
        m.line(face, x * radius, y * radius, z, ex * radius, ey * radius, z, tint, width, opacity).signal = true;
      };
      if (kind === 'seam') draw(tones.outline, 0.60, 0.72);
      else if (kind === 'contact') draw(tones.contact, 1.01, 0.95);
      else if (kind === 'signal') draw(tones.core, 0.97, 0.94);
      else {
        draw(color, 1.11, 0.68 + fire * 0.27);
        draw(tones.core, 0.52, 0.75 + fire * 0.20);
      }
    }
  }
  m.endPrim(frame);
}

function workshopTrigon(m, stage, a) {
  const longReach = stage === 4 && a.weaponId === 'longcurve';
  const twin = stage === 4 && !longReach;
  const radius = longReach ? 6.05 : WORKSHOP_TRIGON_RADII[stage];
  const tilt = longReach ? -0.67 : -0.57;
  const range = (longReach ? 31 : 22) * (a.edition?.scales?.range ?? 1);
  const active = twin && a.triangleIndex === 1 ? 1 : 0;
  const seats = [[0, 3.04 + .59 * radius, 0]];
  if (twin) seats.push([0, 2.71 + .59 * radius, 3.52]);
  const doublePreview = twin && a.previewThrow !== undefined;
  const bounds = [];
  m.push(); m.sc(a.side, 1, 1);
  const receiver = workshopHousing(m, 0, 1.15, 4.86, 2.76, -1.32, 1.34, 'm');
  paintModuleRarity(m, receiver.t, a.edition, [0,1.15,1.35], [1.71,0,0], [0,.9,0]);
  for (const [index, seat] of seats.entries()) {
    const [x, y, z] = seat;
    const color = trigonFrameColor(a.color, index === 1, longReach);
    const sweep = longReach ? 10.1 : stage === 1 ? .5 : stage === 2 ? 1.24 : index ? 2.05 : 4.60;
    const rear = -radius * .5;
    const spread = radius * .4;
    const railHeight = radius * .1;
    const dockY = y + rear * Math.cos(tilt) + railHeight * Math.sin(tilt);
    const dockZ = z + rear * Math.sin(tilt) - railHeight * Math.cos(tilt);
    for (const sign of [-1, 1]) {
      const root = [sign * (index ? 1.81 : 1.34), index ? .66 : 1.93, index ? 1 : -.15];
      m.strut(root, [sign * spread, dockY, dockZ], .72, .6, 5, 'l', true);
    }
    m.push(); m.t(x, y, z); m.rx(tilt);
    const seatKey = 'trigonSeat' + a.slot + index;
    m.mark(seatKey, 0, 0, 0);
    WORKSHOP_TRIGON_POINTS.forEach(([x, y], corner) => m.mark(seatKey + 'Tip' + corner,
      x * radius, y * radius * (longReach && !corner ? 1.18 : 1), 0));
    for (const sign of [-1, 1]) {
      workshopHousing(m, sign * spread, rear, 1.29, 1.4, -railHeight - .75, -railHeight + .12, 'd');
    }
    m.pop();
    m.anchor(a.slot + 'Triangle' + index, x, y, z, 0, 1, 0);
    if (index === active) m.anchor(a.slot, x, y, z, 0, 1, 0);
    if (index === active && a.out === 1) continue;
    m.push(); m.t(x, y, z);
    if (doublePreview) bounds.push(...workshopThrowBounds(m, radius, range, sweep));
    if (index === active) {
      workshopPreviewThrow(m, a, radius, range, 1, u => {
        const lift = Math.sin(Math.PI * u);
        // Give the primary frame clearance beneath its neighbor on both ends of the loop.
        if (twin && index === 0) m.t(0, 0, -3.4 * lift - 2.4 * Math.pow(lift, 0.41));
        if (longReach && a.slot === 'chest') m.t(0, 0, lift * 2.5);
        m.rx(tilt); m.rz(TAU * ease.inOutCubic(seg(u, 0.06, 0.94)));
        const charge = 0.85 * lift;
        workshopTrigonFrame(m, radius, color, Math.max(a.fire, charge), stage, index === 1, longReach, a.edition?.rarity);
      }, sweep, longReach);
    } else {
      m.rx(tilt);
      workshopTrigonFrame(m, radius, color, 0, stage, index === 1, longReach, a.edition?.rarity);
    }
    m.pop();
  }
  if (bounds.length) {
    // One camera frame covers both launches in order.
    (m.throwBounds ||= {})[a.slot] = bounds;
    (m.framePoints ||= []).push(...bounds);
  }
  m.pop();
}

function workshopSaw(m, s, a) {
  const relay = a.weaponId === 'relaySaw';
  const radius = relay ? RELAY_SAW_RADIUS : WORKSHOP_SAW_RADII[s];
  const tilt = -.94;
  // The disk centre follows the wrist axis at every size. Two short fingers
  // stop under the free rim; the bridge remains when the disk is in flight.
  const center = 3.92 + radius * Math.cos(tilt);
  const spread = 1.28 + s * .23;
  m.push();
  m.sc(a.side, 1, 1);
  m.prism(workshopArmSection(spread + .71, 1.54, .58), -.26, 2.28, 'y', 'm');
  for (const sign of [-1, 1]) {
    const root = [sign * spread, 1.95, -.33];
    const end = [sign * 1.08, center + Math.sin(tilt) * 1.96, -Math.cos(tilt) * 1.96];
    m.strut(root, end, .84, .71, 5, 'l', true);
  }
  m.anchor(a.slot, 0, center, 0, 0, 1, 0);
  m.t(0, center, 0);
  m.push();
  m.rx(tilt);
  m.cyl(1.86, 1.62, -2.57, -1.32, 8, 'd');
  m.cyl(1.14, 1.04, -1.48, .24, 8, 'm');
  if (s === 4) {
    for (const sign of [-1, 1]) {
      const knee = [sign * (relay ? 3.1 : 4.0), -2.5, -2.06];
      m.strut([sign * .7, -.35, -2.05], knee, 1, .84, 6, 'm');
      m.strut(knee, [sign * (relay ? 3.5 : 5.3), relay ? 1.45 : -1.1, -1.9], .9, .8, 6, 'l');
    }
  }
  m.pop();
  if (!a.out) workshopPreviewThrow(m, a, radius + 1, 26, 1, u => {
    m.rx(tilt);
    workshopSawRotor(m, s, radius, a.t * 2.8 + u * TAU * 2, relay);
  });
  m.pop();
}

function workshopMagnet(m, s, a) {
  if (a.weaponId === 'magRail') {
    // Open the two shoulders of the tier-III yoke into parallel guides.
    // The full-width slider remains captured between both inside faces.
    m.prism([[-2.65,-.26], [2.65,-.26], [5.34,3.8], [-5.34,3.8]], -1.71,1.71, 'z', 'm');
    for (const sign of [-1,1]) {
      m.push();
      m.sc(sign,1,1);
      m.prism([[2.31,3.8], [5.34,3.8], [5.34,9.78], [4.67,11.76], [2.31,11.76]],
        -1.36,1.36, 'z', 'l');
      const pole = m.prism(workshopArmSection(1.32,1.52,.46).map(([x,z]) => [x+3.49,z]),
        11.76,13.63, 'y', 'd');
      workshopPort(m, pole.t, 3.49,13.65,0, sign<0 ? '#ff5364' : '#6baaff',a.fire,1.47);
      m.pop();
    }
    const y = 5.07 + a.fire*4.11;
    const carriage = m.prism(workshopArmSection(2.31,1.17,.32), y-1.27,y+1.27, 'y', 'm');
    m.line(carriage.s[4], -1.65,y,1.18, 1.65,y,1.18, a.color,1.22,.89).signal = true;
    m.anchor(a.slot, 0,13.65,0, 0,1,0);
    return;
  }
  const gap = [0, 2.24, 2.91, 3.64, 4.12][s];
  const length = [0, 7.31, 8.44, 9.79, 10.77][s];
  const wing = s === 4 ? 2.49 : s === 3 ? 1.15 : 0;
  m.prism(workshopArmSection(gap + 1.11, 1.58, .77), -.26, 2.68, 'y', 'm');
  for (const sign of [-1, 1]) {
    const mid = gap + wing;
    m.push();
    m.sc(sign, 1, 1);
    // Keep each half convex so the depth mask sees the opening in the centre.
    if (wing) {
      const knee = (length + 2.55) * .5;
      m.prism([[gap-1.11,2.44], [gap+1.11,2.44], [mid+1.11,knee], [mid-1.11,knee]], -1.32,1.32, 'z', 'l');
      m.prism([[mid-1.11,knee], [mid+1.11,knee], [gap+1.11,length-1.33], [gap-1.11,length-1.33]], -1.32,1.32, 'z', 'l');
    } else {
      m.prism(workshopArmSection(1.03,1.31,.37).map(([x,z]) => [x+gap,z]), 2.43,length-1.32, 'y', 'l');
    }
    const pole = m.prism(workshopArmSection(1.25,1.5,.4).map(([x,z]) => [x+gap,z]), length-1.42,length, 'y', 'd');
    workshopPort(m, pole.t, gap,length+.02,0, sign<0 ? '#ff5364' : '#6baaff',a.fire,1.48);
    m.pop();
  }
  m.anchor(a.slot, 0,length+.02,0, 0,1,0);
}

const WORKSHOP_MISSILE_RACKS = [null,
  {stations:[0], radius:1.56, length:9.2},
  {stations:[-1.9,2.85], radius:1.56, length:9.2},
  {stations:[-2.45,3.55], radius:2.17, length:13.4},
  {stations:[-2.85,2.85,8.55], radius:2.17, length:13.4},
];
const WORKSHOP_INTERCEPTOR_RACK = {stations:[-2.56,2.56], radius:1.55, length:14.6};

function workshopMissileRack(w, stage = workshopWeaponStage(w)) {
  return w.id === 'skyguard' ? WORKSHOP_INTERCEPTOR_RACK : WORKSHOP_MISSILE_RACKS[stage];
}

function workshopMissilePort(slot, index) {
  return index ? slot+'Rocket'+(index+1) : slot;
}

// A single round profile serves the shoulder, the firing preview and the projectile.
// The tail sits at -length/2. The coloured nose and the two broad tail vanes read at battle scale.
function workshopRocketRound(m, radius, length, cut = -Infinity, interceptor = false) {
  const tail=-length*.5, shoulder=length*(interceptor?.25:.19), tip=length*.5;
  function band(r0,r1,z0,z1,tone) {
    if (z1<=cut) return;
    const lo=Math.max(z0,cut);
    m.cyl(lerp(r0,r1,(lo-z0)/(z1-z0)),r1,lo,z1,10,tone);
  }
  band(radius*.68,radius,tail,tail+radius*.68,'round');
  band(radius,radius,tail+radius*.67,shoulder,'round');
  band(radius,0,shoulder,tip,interceptor?'interceptorNose':'warhead');
  if (interceptor) band(radius*1.03,radius*1.03,tail+length*.27,tail+length*.33,'interceptorNose');
  m.push();m.rz(.58);
  for (const side of [-1,1]) {
    const fin=[[side*radius*.76,tail+radius*.5],[side*radius*1.48,tail+radius*.24],
      [side*radius*1.48,tail+radius*.8],[side*radius*.86,tail+length*.39]];
    const visible=[];
    for (let i=0;i<fin.length;i++) {
      const a=fin[i], b=fin[(i+1)%fin.length];
      if (a[1]>=cut) visible.push(a);
      if ((a[1]>=cut)!==(b[1]>=cut)) visible.push([lerp(a[0],b[0],(cut-a[1])/(b[1]-a[1])),cut]);
    }
    if (visible.length>=3) m.prism(visible,-.22,.22,'y','m');
  }
  m.pop();
}

function workshopMissileRackPitch(shots, time, interceptor = false) {
  let latest = -Infinity;
  for (const shot of shots || []) {
    if (shot && shot.time <= time) latest = Math.max(latest, shot.time);
  }
  const progress = clamp((time-latest)/.30, 0, 1);
  return (interceptor ? -.60 : -.33) - Math.sin(progress*Math.PI)*(1-progress)*.17;
}

// Edition shapes travel with the shared pivot. Keep them outside the cups so
// the same rounds can disappear, reload and leave through the same sockets.
function workshopRackProfile(m, variant, first, end, radius, length, shots, time) {
  const left = first - radius * 1.18, right = end + radius * 1.18;
  const top = length * .53, edge = radius * 1.23;
  // Use the same impulse as the cradle. The jaws open on the outer side,
  // while the two ledges advance independently for alternating stations.
  const impulse = Array.from(shots, shot => {
    const age = shot ? time - shot.time : -1;
    return age <= 0 || age >= .3 ? 0 : Math.sin(Math.PI*age/.3);
  });
  const travel = Math.max(0, ...impulse);
  if (variant === 'quick') {
    // A single swept cassette, broad at the axle and low at the leading edge.
    const nose = edge + 3.42 + 1.58 * travel;
    m.prism([[-1.88,.16],[nose,.16],[nose,1.45],[.42,top],[-1.88,top]],
      right-.22,right+1.22,'x','m');
    m.prism([[left,1.92],[right,1.92],[right,nose],[right-1.72,nose],[left,edge+.26]],
      .21,1.53,'z','l');
  } else if (variant === 'fan') {
    // Splayed fins, with the short inboard fin kept clear of the helmet.
    for (const sign of [-1,1]) {
      const outward = sign === 1;
      const reach = outward ? 4.12 : 1.93;
      m.push();
      m.t(outward ? right : left,0,.24);
      m.sc(sign,1,1);
      m.ry(travel * (outward ? .31 : .085));
      m.prism([[-.17,0],[1.14,0],[reach+1.16,top-.24],[reach,top+1.11],[.14,2.49]],
        -1.02,1.02,'y','l');
      m.pop();
    }
  } else if (variant === 'second') {
    // Two offset ledges on a deep end plate, one step per wave.
    m.prism([[-1.95,.28],[edge+.58,.28],[edge+.58,top-.61],[1.37,top+.72],[-1.95,top+.72]],
      right-.12,right+1.24,'x','m');
    const mid = (left+right)*.5;
    const steps = [[mid,right+4.62,.31,1.86],[mid+.81,right+3.52,top-1.72,edge-.12]];
    for (const [i,[x0,x1,z,y]] of steps.entries()) {
      m.push();
      m.t(1.48*Math.max(impulse[i] || 0, impulse[i+2] || 0),0,0);
      m.prism([[x0,z],[x1-.57,z],[x1,z+.57],[x1,z+1.68],[x0,z+1.68]],y,edge+1.06,'y','l');
      m.pop();
    }
  }
}

function workshopMissiles(m, s, a) {
  const interceptor = a.weaponId === 'skyguard';
  const {stations,radius,length} = interceptor ? WORKSHOP_INTERCEPTOR_RACK : WORKSHOP_MISSILE_RACKS[s];
  const shots=a.rackShots || [];
  const first=stations[0], end=stations[stations.length-1];
  m.push();
  m.sc(a.side,1,1);
  // The common foot reaches into the shoulder saddle. The cradle pivots as a unit.
  if (!m.sharedShoulderAxle) m.strut([-2,0,1.26],[2,0,1.26],1.32,1.32,10,'d');
  m.t(0,0,1.26);
  if (!m.sharedShoulderAxle) m.rx(workshopMissileRackPitch(shots,a.t,interceptor));
  const base = workshopHousing(m, (first + end) / 2, 0, end - first + radius * 2.48, 4.55, -.58, .78, 'm');
  base.t.signalColor = '#566c76';
  if (a.edition) workshopRackProfile(m, a.edition.id, first, end, radius, length, shots, a.t);
  if (interceptor) {
    const eye = workshopHousing(m,0,.76,1.66,1.74,.71,2.28,'l');
    eye.s[4].signalColor = mixHex('#203749', a.color, .72 + .28 * a.fire);
    m.line(base.t,-1.85,1.36,.79,1.85,1.36,.79,a.color,0.95,.72).signal = true;
  }
  for (const [i,x] of stations.entries()) {
    m.push();m.t(x,interceptor&&i?-.92:0,.66);
    if (interceptor) m.ry(x<0 ? -.10 : .10);
    // The bright lip surrounds an inset socket. It stays visible after the round leaves.
    m.cyl(radius * 1.05, radius * 1.17, 0, 1.24, 8, 'd');
    m.cyl(radius * 1.17, radius * 1.15, 1.22, 1.72, 8, 'l');
    m.cyl(radius * .91, radius * .91, 1.68, 1.76, 8, 'd');
    const center=1.02+length/2;
    m.anchor(workshopMissilePort(a.slot,i),0,0,center,0,0,1);
    const shot=shots[i], age=shot && a.t>=shot.time ? a.t-shot.time : Infinity;
    const reload=shot?.reload || .38;
    // The replacement rises through the cup only after the departing round clears it.
    const q=clamp((age/reload-.24)/.76,0,1);
    if (q>0) {
      const lift=q*q*(3-2*q);
      const z=lerp(1.72-length*.5,center,lift);
      m.push();m.t(0,0,z);workshopRocketRound(m,radius,length,1.64-z,interceptor);m.pop();
    }
    if (a.previewMissiles && age>=0 && age<.32) {
      const flight=age/.32;
      const start=m.prims.length;
      m.push();m.t(0,0,center+flight*(20+17*flight));
      const vanish=1-flight**3;m.sc(vanish,vanish,vanish);
      workshopRocketRound(m,radius,length,-Infinity,interceptor);m.pop();
      for (let j=start;j<m.prims.length;j++) m.prims[j].airborne=true;
    }
    if (a.previewMissiles) {
      if (!m.framePoints) m.framePoints=[];
      m.framePoints.push(m.P(0,0,1.02+length),m.P(-radius,0,center),m.P(radius,0,center));
    }
    m.pop();
  }
  m.pop();
}

// Fixed bays determine the camera bounds. Once a payload leaves, its faces are
// still depth-sorted with the robot, but its journey cannot move the camera.
function workshopBayLoad(m,a,offset,seat,mouth,radius,draw,flight) {
  const age=a.payloadTime===undefined ? Infinity : (a.payloadTime+2.3-offset)%2.3;
  const refill=ease.inOutCubic(clamp((age-1.02)/.42,0,1));
  if(refill>0) {
    m.push();m.t(seat[0],seat[1]-(1-refill)*1.6,seat[2]-(1-refill)*.65);
    m.sc(refill,refill,refill);draw(radius,0);m.pop();
  }
  if(a.payloadTime===undefined) return;
  (m.framePoints ||= []).push(m.P(seat[0]-radius,seat[1],seat[2]),m.P(seat[0]+radius,seat[1],seat[2]+radius));
  if(age>=1.45) return;
  const first=m.prims.length;
  const advance=clamp(age/.19,0,1), travel=Math.max(0,age-.19);
  m.push();m.t(...seat.map((n,i)=>lerp(n,mouth[i],advance*advance)));
  flight(travel);
  draw(radius,clamp(travel/.22,0,1));
  m.pop();
  const opacity=1-ease.inOutCubic(clamp((age-1.12)/.33,0,1));
  for(let i=first;i<m.prims.length;i++) {
    const p=m.prims[i];p.airborne=true;
    if(opacity<1) for(let j=p.f0;j<p.f1;j++) m.F[j].al=opacity;
  }
}

function workshopDrones(m, s, a) {
  if (a.weaponId === 'wingpair') { workshopWingpair(m,a); return; }
  const width = [0,2.38,3.04,3.57,3.79][s];
  workshopHousing(m,0,.16,width*2+.92,6.72,-1.82,-.48,'m');
  function dock(width, height, key) {
    for(const sign of [-1,1]) {
      const x=sign*width;
      const tip=s===1?3.12:4.82;
      m.prism([[-2.7,-.71],[tip,-.71],[tip,.36],[.48,1.06],[-1.40,height],[-2.7,height]],
        x-.51,x+.51,'x','l');
    }
    const beam=m.box(-width,-2.65,height-.84,width,-1.65,height+.13,'m');
    workshopPort(m,beam[3],0,-1.63,height-.35,a.color,.18+.18*Math.sin(a.t*3),1.05);
    const mouth=[0,3.47,.31], second=key!==a.slot;
    m.anchor(key,...mouth,0,1,0,beam[3]);
    workshopBayLoad(m,a,second?.56:.19,[0,1.22,.31],mouth,width-.62,(radius,open)=>{
      // Match the flattened six-sided combat drone and the raised sensor on the evolved one.
      const r=radius*(1+.85*open), n=s===4?8:6;
      m.cyl(r*.31,r,-r*.30,0,n,'m');
      const shell=m.cyl(r,r*.39,0,r*.38,n,'l');
      shell.cap1.optic=true;
      shell.cap1.signalColor=ISKRA_STEEL.e;
      if(s===4) {
        m.cyl(r*.10,r*.31,r*.38,r*.63,4,'a');
        m.cyl(r*.31,.03,r*.63,r*.93,4,'a');
      } else m.glow(shell.s[1],0,r*.80,r*.12,.72,'#ffffff',.9);
    },time=>{
      const theta=time*2.66, radius=15.0;
      m.t(a.side*radius*(1-Math.cos(theta)),radius*Math.sin(theta),Math.min(time*15,4.2)+.65*Math.sin(theta*2));
      m.rz(-a.side*theta);m.ry(a.side*Math.sin(theta)*.24);
    });
  }
  if(s===4) {
    m.push(); m.t(-a.side*1.96,.28,0); dock(2.30,2.4,a.slot); m.pop();
    workshopHousing(m,a.side*2.56,-.39,3.8,5.55,-.56,1.93,'d');
    m.push(); m.t(a.side*2.56,-.39,2.44); dock(1.82,2.7,a.slot+'Upper'); m.pop();
  } else dock(width,[0,1.72,2.51,4.42][s],a.slot);
}

function escortDroneMesh(m, color) {
  m.prism([[-1.95,-3.3],[1.95,-3.3],[1.73,2.4],[0,4.55],[-1.73,2.4]],0,1.96,'z','m');
  for (const side of [-1, 1]) {
    const wing = m.prism([[1.25*side,2.3],[4.05*side,-.45],[4.43*side,-2.62],[1.25*side,-2.23]],.29,.83,'z','l');
    m.line(wing.t,1.68*side,1.34,.85,3.98*side,-1.01,.85,color,1.15,.84).signal=true;
    m.strut([1.62*side,-2.55,.56],[1.62*side,.42,.67],.68,.74,6,'d');
  }
  const visor = m.prism([[-.59,.48],[.59,.48],[.55,2.62],[0,3.46],[-.55,2.62]],1.83,2.16,'z','a');
  visor.t.signalColor=color;
}


function workshopWingpair(m,a) {
  // Both bays share one backstop and one deck. The outer rails leave room
  // for the full wingspan, including when both escorts are still docked.
  workshopHousing(m,0,0,10.64,6.82,-1.69,.13,'m');
  m.box(-4.99,-2.74,.13,4.99,-2.16,2.24,'m');
  for(const x of [-4.94,0,4.94]) {
    const half=x===0?.31:.38;
    m.prism([[-2.16,.13],[2.99,.13],[2.99,.88],[-2.16,2.24]],
      x-half,x+half,'x','l');
  }
  const deck=1.48;
  for(const [index,side] of [-1,1].entries()) {
    const x=side*2.47;
    const rail=workshopHousing(m,x,.39,4.10,5.08,.13,deck,'d');
    m.line(rail.s[4],x-1.11,2.95,.94,x+1.11,2.95,.94,ISKRA_STEEL.e,1.24,.82).signal=true;
    const mouth=[x,3.01,deck+.15], seat=[x,.13,deck];
    m.anchor(a.slot+'Escort'+index,...mouth,0,1,.08,rail.s[4]);
    if (index===0) m.anchor(a.slot,...mouth,0,1,.08,rail.s[4]);
    if (!a.escortsActive) workshopBayLoad(m,a,.22+index*.17,seat,mouth,.45,(scale)=>{
      m.push(); m.sc(scale,scale,scale); escortDroneMesh(m,ISKRA_STEEL.e); m.pop();
    },time=>{
      const eased=ease.outCubic(seg(time,0,.68));
      m.t(side * 13 * eased,16 * eased,2.4 * eased);
      m.rz(-side*.25*eased);
    });
  }
}

function workshopCircuitbreaker(m, a) {
  const receiver=workshopHousing(m,0,0,6.48,5.97,-1.87,.55,'m');
  paintProjectionEdition(m,receiver,a,6.48,.55);
  // A matched pair of closing contacts. Each muzzle travels with its own
  // upright, sharing the same gap and symmetrical motion at every phase.
  const gap=3.63-1.51*a.fire;
  for(const [index, side] of [-1,1].entries()) {
    const x=side*gap;
    m.strut([side*1.76,0,.01],[x,0,4.78],1.28,1.07,6,'m',true);
    m.push(); m.t(x,0,5.24);
    m.barrel(1.48,1.48,-1.37,1.39,6,'l',true);
    const head=m.barrel(1.15,.98,1.39,2.33,6,'d',true);
    workshopPort(m,head.cap1,0,2.36,0,a.color,a.fire,1.24);
    m.anchor(a.slot+'Breaker'+index,0,2.36,0,0,1,0,head.cap1);
    if(index===1) m.anchor(a.slot,0,2.36,0,0,1,0,head.cap1);
    m.pop();
  }
}

function workshopArc(m,s,a) {
  if (a.weaponId === 'circuitbreaker') { workshopCircuitbreaker(m, a); return; }
  const receiver=workshopHousing(m,0,0,5.55,6.2,-1.8,.22,'m');
  paintProjectionEdition(m,receiver,a,5.55,.22);
  if(s>=2) m.cyl(2.34,1.84,.12,1.45,8,'d');
  const ends=[];
  for(let i=0;i<(s===4?3:2);i++) {
    const sign=i===0?-1:1;
    const x=i===2?0:sign*[0,1.74,2.46,3.8,4.14][s];
    const y=i===2?-1.75:.85;
    const height=i===2?7.46:[0,3.38,4.62,5.67,5.92][s];
    const reach=height-.35*a.fire;
    m.strut([x*.36,y*.57,-.19],[x,y,reach-.67],1.13,.91,6,'m',true);
    m.push(); m.t(x,y,reach); const cap=m.cyl(1.23,1.08,-1.03,.1,6,'l',true);
    workshopPort(m,cap.cap1,0,0,.15,a.color,a.fire,1.24); m.pop();
    ends.push([x,y,reach+.1]);
  }
  const mid=[.37,.85,ends[0][2]+.98*a.fire];
  for(const end of ends) m.line(null,...end,...mid,a.color,1.23,.9*a.fire).auto=true;
  const tip=ends[1]; m.anchor(a.slot,...tip,0,1,.1);
}

function workshopLongrail(m, a) {
  workshopHousing(m,0,-.22,5.95,6.25,-2.14,1.29,'m');
  workshopHousing(m,0,-3.15,5.16,4.23,-1.47,1.21,'d');
  m.strut([0,-1.72,-1.61],[0,13.12,-1.61],1.02,.68,6,'d');
  const length = 22.35, charge=a.railCharge || 0;
  m.push(); m.t(0,-a.fire*.80,0);
  for(const sign of [-1,1]) {
    const x=sign*1.78;
    m.prism([[x-sign*.63,1.52],[x+sign*.71,3.49],[x+sign*.73,19.84],[x+sign*.33,length],[x-sign*.38,length-.5]],
      -.82,.85,'z','l');
    m.line(null,x-sign*.39,4.78,.87,x-sign*.36,length-1.45,.87,a.color, .8,.43 + .52*charge).auto = true;
    m.strut([x,3.85,-.52],[x,14.61,-1.51],.58,.57,6,'m');
    m.push(); m.t(-sign*.32*charge,0,0);
    m.box(x-.80,17.30,-.90,x+.80,18.48,1.09,'m');
    m.pop();
  }
  m.glow(null,0,length+.06,0,1.85,a.color,.95*Math.max(charge,a.fire)).auto=true;
  m.anchor(a.slot,0,length+.06,0,0,1,0);
  m.pop();
}

function workshopRail(m,s,a) {
  if (a.weaponId === 'longrail') { workshopLongrail(m, a); return; }
  const length=[0,9.85,13.4,16.9,19.5][s], gap=s===4?2.45:1.96;
  workshopHousing(m,0,-.2,6.34,6.2,-1.89,1.21,'m');
  if(s>=2) {
    workshopHousing(m,0,2.2,5.84,4.42,-1.26,.04,'d');
  }
  if(s>=3) {
    workshopHousing(m,0,-3.58,5.85,3.26,-1.45,1.1,'d');
    for(const sign of [-1,1]) {
      const x=sign*2.49;
      m.prism([[-3.18,.74],[3.25,.74],[1.94,2.18],[-2.25,2.18]],x-.68,x+.68,'x','l');
    }
  }
  m.push(); m.t(0,-a.fire*.95,0);
  for(const sign of [-1,1]) {
    m.push(); m.sc(sign,1,1);
    m.prism([[gap-.88,1.78],[gap+.88,1.78],[gap+.88,length-.76],
      [gap+.18,length],[gap-.88,length]],-.82,.92,'z','l');
    if(s===4) {
      // Broad, split lance tips leave the centreline visibly open.
      m.prism([[gap+.61,length-7.35],[gap+3.46,length-4.21],[gap+2.82,length-.91],[gap+.61,length]],
        -1.98,2.28,'z','m');
    }
    m.pop();
  }
  m.glow(null,0,length-.15,0,a.charge?2.6:1.8,a.color,a.charge ? .8 : a.fire * .8).auto=true;
  m.anchor(a.slot,0,length,0,0,1,0); m.pop();
}

function workshopMines(m,s,a) {
  if (a.weaponId === 'trailmine') { workshopRouteMines(m,a); return; }
  const rows=s>=3 ? s-1 : 1, spacing=3.12;
  const width=rows===1?5.9:rows*spacing+1.3;
  workshopHousing(m,0,-.4,width,5.7,-1.25,1.65,'m');
  if(s>=2) {
    workshopHousing(m,0,-.9,4.4,4.65,1.4,3.75,'l');
    m.push(); m.t(0,-1,3.6); m.cyl(1.35,1.21,0,.74,8,'d'); m.pop();
  }
  for(let i=0;i<rows;i++) {
    const x=(i-(rows-1)/2)*spacing, front=s===4&&i===1?7.1:5.65;
    const half=rows===1?2.15:1.26;
    m.prism([[.55,-.85],[front,-3],[front+.28,-2.12],[1.35,.27]],x-half,x+half,'x','l');
    const tray=m.box(x-half*.79,1.02,-.65,x+half*.79,2.66,.68,'r');
    const middle=Math.floor(rows/2), key=i===middle?a.slot:a.slot+'Mine'+(i+1);
    const mouth=[x,front+.50,-1.90], seat=[x,3.25,-.33];
    if(i===middle) workshopPort(m,tray[3],x,2.69,-.21,a.color,a.fire,1.05);
    m.anchor(key,...mouth,0,1,-.46,tray[3]);
    workshopBayLoad(m,a,.2+((i-middle+rows)%rows)*.19,seat,mouth,rows===1?1.88:1.15,(radius,open)=>{
      const r=radius*(1+.32*open);
      m.cyl(r*.90,r,0,r*.30,6,'d');
      const band=m.cyl(r*1.02,r*1.02,r*.13,r*.25,6,'a');
      for(const f of band.s) f.signalColor=a.color;
      const cap=m.cyl(r*.55,r*.31,r*.30,r*.66,6,'l');cap.cap1.signalColor=a.color;
      if(open>.02) for(let j=0;j<3;j++) {
        const angle=j*TAU/3+.5, dx=Math.cos(angle)*r,dy=Math.sin(angle)*r;
        m.strut([dx*.77,dy*.77,r*.24],[dx*(.82+.95*open),dy*(.82+.95*open),0],r*.15,r*.11,5,'m');
      }
    },time=>{
      const u=clamp(time/.58,0,1), slide=12*(1-(1-u)**2);
      const z=m.P(0,slide,0)[2], vertical=m.P(0,0,1)[2]-m.P(0,0,0)[2];
      const drop=(z-.55)/vertical, bounce=u===1?1.75*Math.max(0,Math.sin(Math.PI*clamp((time-.58)/.23,0,1))):0;
      m.t(0,slide,-drop*u*u+bounce);m.rx(-.31*Math.sin(Math.PI*u));
    });
  }
}

function routeMineMesh(m, color, deployed = 1) {
  workshopHousing(m,0,0,8.35,7.36,0,1.3,'d');
  const shell=workshopHousing(m,0,0,7.9,6.8,.72,2.4,'m');
  const fuse=workshopHousing(m,0,0,2.8,2.8,2.18,3.28,'l');
  fuse.t.signalColor=color;
  for (const [x,y] of [[-1,-1],[-1,1],[1,-1],[1,1]]) {
    const toe = m.strut([x * 3.13,y * 2.67,.59],[x * (3.64 + 2.30 * deployed),y * (3.15 + 1.67 * deployed),.44],.65,.43,4,'l');
    toe.cap1.signalColor=color;
  }
  m.line(shell.t,-2.62,1.74,2.42,-.75,1.74,2.42,color,1.3,.85).signal=true;
  m.line(shell.t,.75,1.74,2.42,2.62,1.74,2.42,color,1.3,.85).signal=true;
}


function workshopRouteMines(m,a) {
  workshopHousing(m,0,-.90,6.05,5.90,-1.36,3.18,'m');
  const top=workshopHousing(m,0,-1.14,5.20,4.24,2.6,4.34,'l');
  m.line(top.s[4],-1.62,1.02,3.45,1.62,1.02,3.45,a.color,1.32,.82).signal=true;
  for (const side of [-1,1]) {
    const edge=side*2.27;
    m.strut([edge,1.08,-.42],[edge,5.61,-2.14],.55,.61,4,'l');
  }
  const tray=m.prism([[.88,-1.13],[5.92,-2.94],[6.04,-2.41],[1.08,-.40]],-2.44,2.44,'x','d');
  const mouth=[0,5.91,-2.05], seat=[0,3.29,-1.06];
  m.anchor(a.slot,...mouth,0,1,-.38,tray.t);
  workshopBayLoad(m,a,.23,seat,mouth,.56,(scale,open)=>{
    m.push(); m.sc(scale,scale,scale); routeMineMesh(m,a.color,open); m.pop();
  },time=>{
    const u=clamp(time/.59,0,1), slide=14*ease.outQuad(u);
    const z=m.P(0,slide,0)[2], vertical=m.P(0,0,1)[2]-m.P(0,0,0)[2];
    const drop=(z-.55)/vertical;
    m.t(0,slide,-drop*u*u);
    m.rx(-.29*Math.sin(Math.PI*u));
  });
}

function workshopGravity(m,s,a) {
  if (a.weaponId === 'anchorwell') { workshopGravityAnchor(m,a); return; }
  workshopHousing(m,0,0,5.45,4.1,-2,1.65,'d');
  const radius=[0,2.48,2.87,3.14,3.52][s];
  m.barrel(radius*.7,radius,-1.2,1.89,8,'m');
  const throat=m.barrel(radius*.77,radius*.77,1.83,1.99,8,'r');
  workshopPort(m,throat.cap1,0,2.01,0,a.color,a.fire,1.5);
  workshopFormArc(m,radius,.82,1.8,2.65,'y',Math.PI/8,Math.PI/8+TAU,8,'l');
  if(s===4) {
    for(let i=0;i<4;i++) {
      m.push(); m.ry(i*Math.PI/2+Math.PI/4);
      m.prism([[1.4,-1.32],[4.83,-.4],[5.31,1.18],[3.61,1.38]],-.92,.92,'z','m');
      m.prism([[3.62,.68],[5.31,1.14],[4.34,3.73+.8*a.fire],[3.62,3.22]],-1.02,1.02,'z','l');
      m.pop();
    }
  } else for(let i=0;i<s-1;i++) {
    m.push(); m.t(0,.59,0); m.ry(i*Math.PI); m.rz(.19+a.fire*.19);
    m.strut([1.62,0,0],[4.03,0,0],.88,.8,6,'d',true);
    workshopFormArc(m,4.68,1.18,-.71,.78,'y',.44,Math.PI-.44,4,'l');
    m.pop();
  }
  m.anchor(a.slot,0,2.66,0,0,1,0);
}

function gravityAnchorMesh(m,color) {
  m.cyl(3.20,3.20,0,.91,6,'d',true);
  for (let i=0;i<3;i++) {
    const angle=i*TAU/3, dx=Math.cos(angle), dy=Math.sin(angle);
    m.strut([dx*1.65,dy*1.65,2.35],[dx*4.62,dy*4.62,.35],.65,.60,5,'l',true);
  }
  const top=m.cyl(2.42,1.35,.76,3.66,6,'l',true);
  top.cap1.signalColor=color;
  m.cyl(.78,.21,3.52,4.35,4,'a',true);
}


function workshopGravityAnchor(m,a) {
  workshopHousing(m,0,-.8,5.93,3.8,-1.81,1.44,'m');
  const throat=m.barrel(2.42,3.13,.37,1.62,8,'d');
  workshopPort(m,throat.cap1,0,1.64,0,a.color,a.fire,1.44);
  const open = a.payloadTime === undefined ? a.fire : clamp(1 - Math.abs((a.payloadTime+2.3-.26)%2.3-.27)/.34,0,1);
  // The split collar rides on two radial slides outside the launch bore.
  for(const side of [-1,1]) {
    m.push(); m.sc(side,1,1);
    m.box(2.41,-.73,-.84,4.14+open,.69,.84,'d');
    m.t(open,0,0);
    workshopFormArc(m,4.87,1.25,-.06,2.46,'y',.38,Math.PI-.38,4,'l');
    m.pop();
  }
  const mouth=[0,3.25,0];
  m.anchor(a.slot,...mouth,0,1,0,throat.cap1);
  if (!a.anchorDeployed) workshopBayLoad(m,a,.26,[0,1.62,0],mouth,3.12,(radius)=>{
    // Folded anchor: leave the central bore visible through the annular load.
    workshopFormArc(m,radius,1.08,0,1.6,'y',Math.PI/8,Math.PI/8+TAU,8,'m');
  },time=>{
    const u=clamp(time/.54,0,1);
    m.t(0,15*u,5.3*Math.sin(u*Math.PI)-u*u*1.76);
    m.rx(u*Math.PI/2);
  });
}

function workshopNanites(m,s,a) {
  if (a.weaponId === 'repairSwarm') {
    workshopHousing(m,0,-.55,9.12,3.86,-1.69,1.08,'m');
    const end=3.88+.41*a.fire;
    for(const side of [-1,1]) {
      m.push(); m.t(side*2.99,0,0);
      m.prism(workshopArmSection(1.68,2.32,.62),.09,3.32,'y','l');
      const cap=m.prism(workshopArmSection(1.26,1.84,.46),3.32,3.6,'y','d');
      m.line(cap.t,0,3.62,-1.16,0,3.62,1.16,ISKRA_STEEL.e,1.32,.68+.31*a.fire).signal=true;
      m.pop();
    }
    const service=m.prism(workshopArmSection(.93,1.48,.39),1.38,end,'y','m');
    m.line(service.t,0,end+.02,-.88,0,end+.02,.88,ISKRA_STEEL.e,1.74,.94).signal=true;
    workshopPort(m,service.t,0,end+.04,0,ISKRA_STEEL.e,a.fire,.83);
    m.anchor(a.slot,0,end+.06,0,0,1,0,service.t);
    return;
  }
  const width=[0,5.68,6.82,8.35,9.21][s], height=[0,1.34,1.86,2.1,2.32][s];
  const gap=[0,.18,.38,.72,1.69][s], reach=[0,1.73,2.18,2.54,2.98][s];
  workshopHousing(m,0,-.52,width,3.98,-1.69,1.08,'m');
  const half=(width/2-gap)/2;
  for(const sign of [-1,1]) {
    m.push();
    m.t(sign*(gap+half),.7,0);
    m.rz(-sign*((s===4?.23:0)+(s===1?0:.26*a.fire)));
    m.prism(workshopArmSection(half,height,.58),-.51,reach,'y','l');
    const rim=m.prism(workshopArmSection(half*.73,height*.78,.42),reach-.17,reach+.17,'y','d');
    m.line(rim.t,0,reach+.19,-height*.51,0,reach+.19,height*.51,a.color,1.32,.7+.3*a.fire).signal=true;
    m.pop();
  }
  if(s===4) {
    m.barrel(1.38,1.94,1.31,2.74,6,'m',true);
    const core=m.barrel(1.94,.97,2.74,4.59,6,'l',true);
    workshopPort(m,core.cap1,0,4.62,0,a.color,a.fire,1.15);
  }
  m.anchor(a.slot,0,s===4?4.62:reach+.89,0,0,1,0);
}

const shockPulseInterval = evolved => evolved ? .20 : .22;
const SHOCK_HEAD_ORDER = [0, -1, 1];

function workshopShock(m, stage, a) {
  if (a.weaponId === 'faultline') { workshopFaultline(m,a); return; }
  const y = 2.65, wide = stage >= 3, triple = stage === 4;
  const width = [0, 3.1, 3.7, 4.9, 5.25][stage];
  workshopHousing(m, 0, -.7, 5.3, 4.4, -1.55, 1.03, 'd');
  workshopHousing(m, 0, y, width * 2, 1.77, -.22, .89, 'm');
  for (const side of [-1, 1]) {
    m.push(); m.sc(side,1,1);
    const guide = width - .65;
    m.prism([[.88,-1.13],[2.25,-1.13],[width,y-.38],[guide,y+.55],[guide-.88,y+.15]],
      -.46,1.21,'z','l');
    if (stage >= 2) m.prism([[guide-.83,.78],[width+.24,1.84],[width+.24,y+.86],[guide-.83,y+.86]],
      -.51,wide ? 1.95 : 1.54,'z','m');
    m.pop();
  }
  const chargingSide = SHOCK_HEAD_ORDER[a.shockNext % 3], strikingSide = SHOCK_HEAD_ORDER[a.shockIndex % 3];
  let centerZ = -2.91;
  for (const side of triple ? SHOCK_HEAD_ORDER : [0]) {
    const x = side * 3.55;
    const compress = !triple || side === chargingSide ? a.shockLead : 0;
    const hit = !triple || side === strikingSide ? a.fire : 0;
    const travel = (wide ? 2.55 : 1.86) * hit ** .72 - 1.02 * compress * (1 - hit);
    const bottom = -2.91 - travel;
    const faceWidth = triple ? (side ? 2.56 : 3.86) : width * 1.78;
    const depth = side ? 2.95 : wide ? 4.45 : 3.35;
    const rim = workshopHousing(m, x, y, faceWidth, depth, bottom, bottom + .9, 'l');
    const neck = side ? .55 : wide ? 1.06 : .80;
    m.push(); m.t(x, y, 0);
    m.cyl(neck, neck * .84, bottom + .45, .73, 6, 'm');
    m.cyl(neck * 1.35, neck * 1.34, -.49, .98, 6, 'd');
    m.pop();
    if (wide) workshopHousing(m, x, y, faceWidth * .66, depth * .73, bottom + .83, bottom + 1.37, 'd');
    const signal = y + depth * .5, light = .70 + .30 * Math.max(compress, hit);
    m.line(rim.s[4], x - faceWidth * .26, signal, bottom + .46, x + faceWidth * .26, signal, bottom + .46,
      hit > .36 ? '#fff1d2' : a.color, 1.53, light).signal = true;
    m.line(rim.t, x - faceWidth * .27, signal - .31, bottom + .93, x + faceWidth * .27, signal - .31, bottom + .93,
      a.color, 1.47, light).signal = true;
    if (!side) centerZ = bottom;
  }
  m.anchor(a.slot, 0, y, centerZ, 0, 0, -1);
}

function workshopFaultline(m,a) {
  // A single, broad shoe runs vertically on two parallel pistons. Its top
  // stays below the sleeves throughout the windup and the full downstroke.
  const y=2.76, bottom=-3.13+.97*a.shockLead-2.44*a.fire;
  workshopHousing(m,0,-.72,5.64,4.57,-1.55,1.03,'d');
  workshopHousing(m,0,y,8.78,2.42,-.19,1.03,'m');
  for(const side of [-1,1]) {
    m.push(); m.sc(side,1,1);
    m.prism([[.89,-1.13],[2.33,-1.13],[4.12,1.95],[2.21,1.95]],-.32,1.34,'z','l');
    m.t(3.04,y,0);
    m.cyl(.71,.71,bottom+1.03,-.57,6,'m',true);
    m.cyl(1.12,1.12,-.79,1.57,6,'d',true);
    m.pop();
  }
  const pad=m.prism([[-3.72,1.62],[3.72,1.62],[4.26,2.17],[4.26,3.95],
    [2.41,6.04],[-2.41,6.04],[-4.26,3.95],[-4.26,2.17]],bottom,bottom+1.03,'z','l');
  m.line(pad.s[4],-1.86,6.06,bottom+.54,1.86,6.06,bottom+.54,ISKRA_STEEL.e,
    1.67,.66+.30*Math.max(a.shockLead,a.fire)).signal=true;
  m.anchor(a.slot,0,5.74,bottom,0,0,-1,pad.b);
}

function workshopDeflector(m, stage, a) {
  const evolved = stage === 4, width = [0, 4.65, 5.7, 7.08, 7.5][stage];
  const age = a.deflectorAge;
  const catchPose = age===10 ? a.fire : ease.outCubic(seg(age, 0, .075)) * (1 - ease.inOutCubic(seg(age, .24, .52)));
  const flash = 1 - seg(age, .07, .27), ready = a.deflectorReady;
  const light = Math.max(ready ? .74 : .34, flash);
  const centre = 3.18, pivotZ = .8;
  const base = workshopHousing(m, 0, .66, 3.8, 3.9, -.68, .68, 'm');
  m.line(base.t, -.67, .1, .7, .67, .1, .7, a.color, 1.65, light).signal = true;
  const supports = stage >= 2 ? 2 : 1.52;
  for (const side of [-1, 1]) {
    const x = side * supports;
    m.prism([[.55,-.55],[2.3,-.55],[centre+.5,.4],[centre+.5,1.36],[centre-.64,1.36],[.55,.48]],
      x-.58,x+.58,'x','d');
  }
  m.strut([-supports - .43, centre, pivotZ], [supports + .43, centre, pivotZ], .6, .6, 8, 'm');

  m.push();
  m.t(0, centre, pivotZ);
  m.rx(lerp(.57, -.22, catchPose));
  const height = [0, 2.67, 3.25, 3.7, 4.17][stage];
  const half = width / 2;
  if (evolved) {
    for (const side of [-1, 1]) {
      m.push();
      m.sc(side, 1, 1);
      m.rz(-.13 * (1 - catchPose));
      const plate = m.prism([[.23,.12],[half - .82,.12],[half,.84],[half,height-.7],
        [half - .53,height],[.23,height]], .12, .75, 'y', 'l');
      plate.t.signalColor = mixHex('#747276', a.color, .3);
      m.line(plate.t, .48, .77, height - .59, half - .57, .77, height - .59, a.color, 1.85, light).signal = true;
      m.pop();
    }
    m.box(-.25, .02, .25, .25, .67, height - .48, 'd');
  } else {
    const plate = m.prism([[-half + .61,.02],[half - .61,.02],[half,.68],[half,height-.49],
      [half - .47,height],[-half + .47,height],[-half,height-.49],[-half,.68]], .15, .78, 'y', 'l');
    if (stage === 3) for (const side of [-1, 1]) {
      m.push(); m.sc(side,1,1);
      const x = half - .4;
      m.prism([[x-.58,.54],[x+.58,.54],[x+.58,height-.34],[x+.22,height+.33],[x-.58,height+.33]],
        .44,1.05,'y','d');
      m.pop();
    }
    m.line(plate.t, -half * .61, .8, height - .53, half * .61, .8, height - .53, a.color, 1.57, light).signal = true;
  }
  m.anchor(a.slot + 'ShieldFace', 0, .8, height * .64, 0, 1, 0);
  m.anchor(a.slot, 0, .8, height * .64, 0, 1, 0);
  m.pop();

  if (a.deflectorPreview && age >= -.31 && age <= .32) {
    const incoming = age < 0;
    const distance = incoming ? .9 + (-age) * 32 : .9 + age * 29;
    if (incoming || evolved) {
      const y = centre + distance;
      const color = incoming ? '#ff8ac6' : a.color;
      m.line(null, 0, y, 2.6, 0, y + 2.2, 2.6, color, 1.65, .9).signal = true;
    }
  }
}

const WORKSHOP_WEAPON_BUILDERS = {
  blaster:workshopBlaster, drones:workshopDrones, arc:workshopArc,
  missiles:workshopMissiles, flamer:workshopFlamer, mines:workshopMines, gravity:workshopGravity,
  cryo:workshopCryo, rail:workshopRail, saw:workshopSaw, nanites:workshopNanites,
  shock:workshopShock, magnet:workshopMagnet, trigon:workshopTrigon,
  beltgun:workshopBeltgun, cannon:workshopCannon, grenadeLauncher:workshopArcLauncher, deflector:workshopDeflector
};

function workshopWeapon(m, w, pal, ps) {
  const id=baseOf(w), make=WORKSHOP_WEAPON_BUILDERS[id];
  if(!make) return;
  const stage=workshopWeaponStage(w);
  const weaponId=stage===4 ? weaponEvolutionId(id, w.id) : id;
  const definition=stage===4 ? EVOS[weaponId] : WEAPONS[id];
  const anim=w.anim || {};
  const rearOrdnance=(id==='beltgun'||id==='cannon') && w.slot==='back';
  const left=rearOrdnance && ps.mounts?.some(weapon=>weapon.slot==='shL');
  const right=rearOrdnance && ps.mounts?.some(weapon=>weapon.slot==='shR');
  const editionGroup = w.variant && weaponVariantGroup(id);
  const pose={
    fire:clamp(anim.fire||0,0,1), out:anim.out||0,
    plume:anim.plume||0, previewFlame:anim.previewFlame, flameSpin:w.st?.a||0,
    projectionEdition:stage>=2 && (id==='arc' || id==='flamer') ? moduleVariant(id,w.variant) : null,
    thermalCharge:anim.thermalCharge||0, thermalFlash:1-seg((ps.t||0)-(anim.thermalFlashAt??-1),0,.42),
    rackShots:anim.rackShots, previewMissiles:anim.previewMissiles, previewThrow:anim.previewThrow,
    triangleIndex:anim.triangleIndex,
    cryoActive:clamp(anim.cryoActive||0,0,1), cryoAux:clamp(anim.cryoAux||0,0,1),
    cryoForkYaw:anim.cryoForkYaw, cryoForkPreview:anim.cryoForkPreview,
    edition:editionGroup && w.lvl>=MODULE_VARIANTS[editionGroup].minRank ? moduleVariant(editionGroup,w.variant) : null,
    blasterVariant: id === 'blaster' && stage >= 2 ? moduleVariant('blaster', w.variant) : null,
    beltShot0:clamp(anim.beltShot0||0,0,1), beltShot1:clamp(anim.beltShot1||0,0,1),
    beltFeed:clamp(anim.beltFeed||0,0,1), beltReload:anim.beltReload,
    beltVariant:id==='beltgun' && stage>=2 ? moduleVariant('beltgun',w.variant) : null,
    beltRearClose:id==='beltgun' && rearOrdnance && !(left && right),
    cannonRearClose:id==='cannon' && rearOrdnance && !(left && right),
    cannonCharge:anim.cannonCharge===undefined ? undefined : clamp(anim.cannonCharge,0,1),
    cannonRecoil:clamp(anim.cannonRecoil||0,0,1), cannonFlash:clamp(anim.cannonFlash||0,0,1),
    cannonCell:anim.cannonCell===1 ? 1 : 0, grenadeShots:anim.grenadeShots,
    deflectorAge:anim.deflectorAt===undefined ? 10 : (ps.t||0)-anim.deflectorAt,
    deflectorReady:w.t<=0 || anim.deflectorPreview, deflectorPreview:anim.deflectorPreview,
    shockLead:anim.shockLead || 0, shockIndex:anim.shockIndex || 0, shockNext:anim.shockNext || 0,
    payloadTime:anim.payloadTime, charge:w.st&&w.st.charge>0, escortsActive:Boolean(w.st?.escorts),
    anchorDeployed:(w.st?.anchorUntil || 0) > (ps.t || 0),
    railCharge:weaponId==='longrail' && w.st?.charge>0 ? 1-seg(w.st.charge,0,definition.base.windup) : 0,
    side:w.slot==='armL'||w.slot==='shL'||right&&!left?-1:1,
    slot:w.slot, weaponId, color:definition.color||pal.a, t:ps.t||0
  };
  if (w.slot === 'armL' || w.slot === 'armR') {
    // The wrist collar is already part of the arm. Every removable model
    // starts here, with +Y along the forearm, including detached icon renders.
    const wrist = id === 'cannon' ? workshopBastionCannon : id === 'beltgun' ? workshopBastionBeltgun : make;
    m.push();
    wrist(m, stage, pose);
    m.pop();
    return;
  }
  m.push();
  // This foot overlaps the host socket and remains fixed during the local actions.
  const foot = workshopHousing(m,0,-.45,3.8,3.65,-1.9,.75,'d');
  if (id==='missiles' && w.variant && !m.sharedShoulderAxle) {
    const variant = moduleVariant('rockets', w.variant);
    // The rack pivots above this foot. These faces move only with the host.
    paintModuleRarity(m, foot.s[4], variant, [0,1.375,-.57], [1.11,0,0], [0,0,.98]);
    paintModuleRarity(m, foot.s[0], variant, [0,-2.275,-.57], [1.11,0,0], [0,0,.98]);
    const side = pose.side;
    paintModuleRarity(m, foot.s[side>0 ? 2 : 6], variant, [1.9*side,-.45,-.57], [0,1.09,0], [0,0,.98]);
  }
  make(m,stage,pose);
  m.pop();
}
