'use strict';

// Preserve v34 blueprint and inventory keys. An imported frame becomes a
// Volt with the same socket, grade and investment. No new asset is fetched.
const shoulderGuns = ['blaster', 'beltgun', 'flamer', 'trigon', 'cryo', 'magnet', 'cannon'];

function nativeCatalog(source) {
  const seatNames = { armR: 'правая рука', armL: 'левая рука', back: 'спина', chest: 'грудь' };
  source.slots = source.slots.map(([key, name]) => [key, seatNames[key] || name]);
  const entry = id => source.weapons.find(item => item.id === id);
  for (const id of shoulderGuns) {
    const item = entry(id);
    item.mounts = [...item.mounts, ...item.mounts.map(side => 'sh' + side.at(-1))];
  }
  const volt = entry('trigon');
  Object.assign(volt, {
    wrist: 'inline', name: 'Бластер «Вольт»', color: '#81dcff',
    desc: 'Заряд прыгает молнией на соседнюю цель. С ростом модуля цепь становится длиннее.',
    mount: 'Два изолятора удерживают светящийся сердечник на оси крепления.',
    stages: [
      'Короткая катушка. Разряд прыгает ещё на одну цель.',
      'За катушкой раскрываются две обкладки. Два скачка молнии.',
      'Защитный кожух удлиняется. Цепь до трёх скачков.',
      'Три излучателя накрывают сектор веером зарядов.'
    ],
  });
  const descriptions = {
    3: 'Скорость заряда +35', 4: 'Ещё один скачок молнии, дальность +24',
    6: 'Скорость заряда +35', 7: 'Ещё один скачок молнии, дальность +20',
    9: 'Дальность выстрела +12', 10: 'Скорость заряда +25', 11: 'Радиус скачка +4%',
  };
  volt.levels.forEach((v, i) => { if (descriptions[i+2]) v.d = descriptions[i+2]; });
  Object.assign(volt.edition.variants[0], { gain: 'Заряд летит на 20% быстрее.' });
  Object.assign(volt.edition.variants[1], { gain: 'Молния прыгает на 20% дальше.', cost: 'Дальность выстрела меньше на 15%.' });
  Object.assign(volt.edition.variants[2], {
    name: 'Обратная шина', gain: 'Урон скачков молнии выше на 35%.', cost: 'Прямое попадание слабее на 32%.'
  });
  Object.assign(source.evolutions.triad, {
    name: 'Шторм', color: '#92eaff', desc: 'Три заряда веером. Каждый проводит молнию ещё на две цели.',
    model: 'Три отдельные линзы над одной муфтой расходятся веером.'
  });
  Object.assign(source.evolutions.longcurve, {
    name: 'Шаровая молния', color: '#afa5ff',
    desc: 'Медленный шар проходит сквозь четыре цели. От каждого попадания расходятся три разряда.',
    model: 'Открытые полюса удерживают светящийся шар между двумя обручами.'
  });
  const rotary = entry('beltgun');
  Object.assign(rotary, {
    name: 'Миниган', desc: 'Барабан раскручивается по ходу очереди. Между очередями выбирает новую цель.',
    mount: 'Кассета снаружи, вращающийся блок стволов по центру руки или над плечевым шарниром.',
    stages: [
      'Три коротких ствола вокруг оси.',
      'Барабан с передним кольцом и четыре ствола.',
      'Пять стволов и усиленная кассета. Восемь выстрелов за очередь.',
      'Шесть стволов. В середине очереди разброс уменьшается.'
    ]
  });
  rotary.levels[5].d = 'Пять стволов и восемь выстрелов, урон +1 и дальность +16. Смена ленты быстрее на 0,15 с';
  Object.assign(source.evolutions.crossbelt, {
    name: 'Ураган', desc: 'Одиннадцать выстрелов из вращающегося блока. В середине очереди разброс заметно ниже.',
    model: 'За двойной обоймой видны шесть стволов.'
  });
  Object.assign(source.evolutions.burstBelt, { model: 'Три крупных ствола под высокой броневой дугой.' });
  entry('cannon').mount = 'Крупная манжета удерживает пушку на оси предплечья или над шарниром плеча.';
  entry('cryo').mount = 'Сдвижная оправа встаёт в муфту на руке или в седло на плече.';
  entry('magnet').mount = 'Полюса расходятся симметрично от муфты на руке или над плечом.';
  entry('blaster').mount = 'Импульсная линза стоит по оси руки или на поворотной опоре плеча.';
  entry('flamer').mount = 'Камера огнемёта соединяется с муфтой руки или с опорой плеча.';
}
module.exports = { nativeCatalog, shoulderGuns };
