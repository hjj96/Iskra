#!/usr/bin/env node
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const scripts = path.resolve(__dirname, '../../iskra/js');
const target = path.resolve(__dirname, '../Sources/IskraCore/ChassisCatalog.swift');
const context = vm.createContext({ ROBOT_RIG: {}, window: {} });
for (const name of [
  'data', 'mounts', 'workshop-upper', 'workshop-limbs', 'workshop-mounts',
  'workshop-weapons', 'workshop-engine', 'workshop-progression',
]) {
  vm.runInContext(fs.readFileSync(path.join(scripts, `${name}.js`), 'utf8'), context, { filename: name });
}

const data = vm.runInContext(`({
  parts: PART_ORDER.map(id => ({
    id, ...PARTS[id], models: WORKSHOP_PARTS[id], active: ACTIVE_PART_BRANCHES[id],
    baseModelStages: WORKSHOP_BASE_STAGES[id]
  })),
  variants: MODULE_VARIANTS,
  forms: FORMS,
  families: Object.entries(WORKSHOP_FORM_CATALOG).map(([id, family]) =>
    ({ id, ...family, requirements: workshopFamilyRequirements(id) })),
  robots: ROBOTS.map(robot => [robot.id, Object.fromEntries(PART_ORDER.flatMap(part => {
    const rank = part === robot.startPart ? Math.max(1, robot.startParts || 0) : robot.startParts || 0;
    return rank ? [[part, rank]] : [];
  }))]),
  mechanics: {
    radiator: RADIATOR_STAGES.map(stage => ({ ...stage, halfAngle: RADIATOR_HALF_ANGLE, settle: .16 })),
    stabilizer: STABILIZER_STAGES,
    stabilizerFast: STABILIZER_FAST_STAGES,
    stabilizerDeep: STABILIZER_DEEP_STAGES,
    stabilizerPatch: [STABILIZER_PATCH].map(({ color, ...stage }) => stage),
    hacker: HACKER_STAGES.map(stage => ({ ...stage, maxCaptureScale: HACKER_CAPTURE_MAX_SCALE, frozenCaptureScale: HACKER_FROZEN_CAPTURE_SCALE })),
    hackerCommand: [HACKER_COMMAND],
    slowField: SLOW_FIELD_STAGES.map(stage => ({ ...stage, slow: SLOW_FIELD_STRENGTH })),
    mineLayer: MINE_LAYER_STAGES.map(stage => ({ ...stage, relayDelay: MINE_LAYER_RELAY_DELAY })),
    grenade: GRENADE_STAGES.map(stage => ({ ...stage, followDelay: GRENADE_SECOND_DELAY })),
    cryoField: CRYO_FIELD_STAGES.map(stage => ({ ...stage, tick: CRYO_FIELD_TICK })),
    interrupt: INTERRUPT_STAGES.map(stage => ({ ...stage, cooldown: INTERRUPT_COOLDOWN, targetCooldown: INTERRUPT_TARGET_COOLDOWN, relayRadius: INTERRUPT_RELAY.radius, relayStun: INTERRUPT_RELAY.stun })),
    shove: SHOVE_STAGES.map(stage => ({ ...stage, cooldown: SHOVE_COOLDOWN })),
    decoy: DECOY_STAGES.map(stage => ({ ...stage, landTime: DECOY_LAND_TIME, warningTime: DECOY_WARNING_TIME, cooldown: DECOY_COOLDOWN })),
    cascade: CASCADE_STAGES.map(stage => ({ ...stage, delay: CASCADE_JUMP_DELAY, falloff: CASCADE_FALLOFF })),
  }
})`, context);

// Game rules still come from the web catalogue. Describe the iOS castings
// shown by the native helmet renderer in the workshop and evolution cards.
const helmet = data.parts.find(part => part.id === 'head');
helmet.baseModelStages = [
  'Шлем с короткой шеей. У каждого шасси своя форма визора.',
  'Шлем становится шире. Визор остаётся в глубине маски.',
  'Броня на висках становится шире, верхний скос поднимается.',
];
const helmetModels = {
  A: { mount: 'Цельный шлем с наклонным лбом и утопленным прицелом.', stages: [
    'Низкий клиновидный шлем. Форма маски зависит от шасси.',
    'Визор расширяется, грани шлема сильнее скошены.',
    'Высокий лоб и широкие скосы. При критическом попадании визор вспыхивает.',
  ] },
  B: { mount: 'Антенна стоит на центральной опоре. Световая метка движется внутри визора.', stages: [
    'Короткая антенна с широким основанием.',
    'На опоре появляется поперечная планка.',
    'Открытая рамка с двумя стойками. В момент импульса метка вспыхивает.',
  ] },
  C: { mount: 'Два излучателя встроены в общую линзу. При выстреле она загорается красным.', stages: [
    'Узкая световая полоса проходит через всю маску.',
    'Линза расширяется до боковых граней шлема.',
    'При выстреле две створки расходятся вверх и вниз.',
  ] },
  D: { mount: 'Две бронепластины прикрывают маску по бокам. В центре остаётся вертикальное окно.', stages: [
    'Короткие пластины прикрывают нижнюю часть маски.',
    'Скошенные края поднимаются до висков.',
    'Широкие боковые пластины выступают за край маски.',
  ] },
  E: { mount: 'Парные приёмники закреплены на висках. Во время взлома они расходятся в стороны.', stages: [
    'Два коротких приёмника по краям маски.',
    'Приёмники поднимаются над шлемом.',
    'Приёмники становятся выше и раскрываются шире. У каждой версии свой профиль.',
  ] },
  F: { mount: 'Оптические датчики встроены в наклонную часть шлема.', stages: [
    'Одно широкое окно с тёмной рамкой.',
    'На месте одного окна появляются два.',
    'Три раздельных окна занимают всю ширину панели.',
  ] },
};
for (const [id, model] of Object.entries(helmetModels)) Object.assign(helmet.models[id], model);

const core = data.parts.find(part => part.id === 'core');
core.baseModelStages = [
  'Пять широких лопаток вращаются вокруг светящейся ступицы.',
  'Шесть лопаток и более широкий обод. При запуске расходятся створки.',
  'Семь лопаток. За ротором разгорается свет.',
];
const coreModels = {
  A: { mount: 'Боковины уходят от воздухозаборника к широким плечам. При ударе корпус раскрывается.', stages: [
    'Восемь лопаток между двумя скошенными бронеплитами.',
    'Девять лопаток. Броня прикрывает турбину снизу.',
    'Десять лопаток. При ударе расходятся обе половины брони.',
  ] },
  B: { mount: 'Узкий корпус сходится к поясу. При срабатывании щита боковины раскрываются.', stages: [
    'Восемь лопаток в узком клиновидном корпусе.',
    'Девять лопаток. Края плеч отведены назад.',
    'Десять лопаток. При запуске воздухозаборники расходятся в стороны.',
  ] },
  C: { mount: 'Направляющие встроены в боковины. Поясной разъём остаётся свободным.', stages: [
    'Восемь лопаток между длинными направляющими.',
    'Девять лопаток. Слева от турбины поднимается зажим.',
    'Десять лопаток. Зажимы поднимаются по обеим направляющим.',
  ] },
  D: { mount: 'При запуске противовесы опускаются по бокам турбины.', stages: [
    'Восемь лопаток. По бокам турбины стоят два противовеса.',
    'Девять лопаток. Противовесы разнесены шире.',
    'Десять лопаток. При запуске опускаются оба противовеса.',
  ] },
  E: { mount: 'Внизу корпуса закреплены два упора. Они расходятся при остановке.', stages: [
    'Восемь лопаток. Под турбиной раскрывается пара упоров.',
    'Девять лопаток. Упоры образуют нижнюю половину обода.',
    'Десять лопаток. На остановке упоры раздвигаются и опускаются.',
  ] },
};
for (const [id, model] of Object.entries(coreModels)) Object.assign(core.models[id], model);

const arms = data.parts.find(part => part.id === 'arms');
arms.baseModelStages = [
  'Два шарнира и короткая кисть. Орудие занимает её место на оси предплечья.',
  'Броня становится шире. У каждого шасси свой профиль предплечья.',
  'Локоть крупнее, наружные грани выступают дальше. Разъём остаётся по центру.',
];
const armModels = {
  A: { mount: 'Усиленное плечо и широкий локоть держат тяжёлое предплечье.', stages: [
    'Гранёный кожух расширяется к запястью.',
    'Широкий скос начинается у локтя и сужается перед кистью.',
    'Между скосами появляется широкая плоская секция брони.',
  ] },
  B: { mount: 'Вокруг предплечья вращается барабан. Орудие закреплено на его оси.', stages: [
    'Три секции вращаются под локтем.',
    'Снаружи появляется неподвижный магазин.',
    'Четыре секции и длинный магазин доходят до запястья.',
  ] },
  C: { mount: 'Дополнительные руки раскрываются за основными. У каждой свой плечевой шарнир и локоть.', stages: [
    'За плечами поднимается вторая пара рук. Всего четыре руки.',
    'Третья пара раскрывается на уровне пояса. Всего шесть рук.',
    'На каждой верхней руке теперь две мини-пушки.',
  ] },
  E: { mount: 'Привод встроен в предплечье. При ударе площадка выдвигается вдоль руки.', stages: [
    'На правой руке появляется короткий толкатель.',
    'Площадки становятся шире и работают на обеих руках.',
    'Две широкие площадки с центральной прорезью выдвигаются дальше.',
  ] },
};
for (const [id, model] of Object.entries(armModels)) Object.assign(arms.models[id], model);

assert.equal(data.parts.length, 5);
assert.equal(data.parts.flatMap(part => part.active).length, 20);
assert.equal(data.forms.length, 5);
assert.equal(data.families.length, 11);

const quote = value => JSON.stringify(value);
const optional = value => value == null ? 'nil' : quote(value);
const list = (items, margin) => items.length
  ? `[\n${items.map(value => `${margin}    ${value},`).join('\n')}\n${margin}]`
  : '[]';
const branchCase = id => `.${id.toLowerCase()}`;

function dictionary(items, key) {
  return items.length ? `[${items.map(([id, value]) => `${key(id)}: ${value}`).join(', ')}]` : '[:]';
}

function stats(data = {}) {
  for (const [id, value] of Object.entries(data)) assert.equal(typeof value, 'number', `Invalid additive stat ${id}`);
  return `.init(${dictionary(Object.entries(data), key => `.${key}`)})`;
}

function tuning(data) {
  const entries = Object.entries(data);
  assert(entries.every(([, value]) => typeof value === 'number' || typeof value === 'boolean'));
  const numbers = dictionary(entries.filter(([, value]) => typeof value === 'number'), quote);
  const flags = entries.filter(([, value]) => typeof value === 'boolean');
  return `.init(${numbers}${flags.length ? `, flags: ${dictionary(flags, quote)}` : ''})`;
}

function unlock(requirement) {
  if (!requirement) return 'nil';
  const { ach, boss, sector, text } = requirement;
  return `.init(achievement: ${quote(ach)}, boss: ${optional(boss)}, sector: ${optional(sector)}, detail: ${quote(text)})`;
}

function edition(value) {
  const { id, name, rarity, gain, cost, unlock: requirement, stats: mods, ...effects } = value;
  const parameters = Object.fromEntries(Object.entries(effects).flatMap(([key, value]) =>
    typeof value === 'object' ? Object.entries(value).map(([nested, number]) => [`${key}.${nested}`, number]) : [[key, value]]));
  return `.init(\n                    id: ${quote(id)}, name: ${quote(name)}, rarity: .${rarity},\n                    gain: ${quote(gain)},\n                    cost: ${quote(cost)},\n                    unlock: ${unlock(requirement)}, stats: ${stats(mods)}, tuning: ${tuning(parameters)}\n                )`;
}

function rank({ name, d, st }, index) {
  return `.init(rank: ${index}, name: ${quote(name)}, summary: ${quote(d)}, stats: ${stats(st)})`;
}

function branch(part, [id, definition]) {
  const { name, tag, color, unlock: requirement, ranks } = definition;
  // The articulated tail is selectable in the iOS workshop. Keep it
  // out of the random campaign pool when regenerating from web data.
  const workshopOnly = part.id === 'legs' && id === 'G';
  const availability = workshopOnly ? 'true, isWorkshopOnly: true' : String(part.active.includes(id));
  const model = part.models[id];
  const groupPair = Object.entries(data.variants).find(([, group]) => group.part === part.id && group.branch === id);
  const [group, editions] = groupPair || [];
  assert.equal(ranks.length, 3, `${part.id}${id} must have three advanced ranks`);
  assert.equal(model.stages.length, 3, `${part.id}${id} must have three model stages`);
  return `.init(\n            id: ${branchCase(id)}, name: ${quote(name)}, tag: ${quote(tag)}, colorHex: ${quote(color)},\n            isActive: ${availability}, unlock: ${unlock(requirement)},\n            mountDescription: ${quote(model.mount)},\n            modelStages: ${list(model.stages.map(quote), '            ')},\n            ranks: ${list(ranks.map((value, i) => rank(value, i + 3)), '            ')},\n            variantGroup: ${optional(group)}, variantMinimumRank: ${editions?.minRank ?? 'nil'},\n            variants: ${list((editions?.variants || []).map(edition), '            ')}\n        )`;
}

function part(value) {
  const { id, role, code, baseModelStages, ranks, branches } = value;
  assert.equal(ranks.length, 2, `${id} must have two generic ranks`);
  // Append the iOS workshop option after the campaign/archived branches
  // so existing selector indices stay stable.
  const entries = Object.entries(branches);
  if (id === 'legs') entries.sort(([a], [b]) => Number(a === 'G') - Number(b === 'G'));
  return `    private static let ${id} = ChassisPartDefinition(\n        role: ${quote(role)}, code: ${quote(code)},\n        baseModelStages: ${list(baseModelStages.map(quote), '        ')},\n        ranks: ${list(ranks.map((value, i) => rank(value, i + 1)), '        ')},\n        branches: ${list(entries.map(entry => branch(value, entry)), '        ')}\n    )`;
}

function family(value) {
  const { id, name, pathA, pathB, stages, altStages, requirements } = value;
  // The retired halo stays readable in old blueprints. Live runs use the
  // slow-field emitter as the second anchor of the spider thread.
  const live = id === 'trapper' ? requirements.map(item =>
    item.part === 'back' ? { ...item, branch: 'G' } : item) : requirements;
  const checks = live.map(({ part, branch, rank }) => `.init(part: .${part}, branch: ${branchCase(branch)}, rank: ${rank})`);
  assert.equal(stages.length, 3);
  assert.equal(altStages.length, 3);
  return `    private static let ${id} = ChassisFamilyDefinition(\n        name: ${quote(name)}, pathA: ${quote(pathA)}, pathB: ${quote(pathB)},\n        stages: ${list(stages.map(quote), '        ')},\n        alternateStages: ${list(altStages.map(quote), '        ')},\n        requirements: [${checks.join(', ')}]\n    )`;
}

const forms = data.forms.map(({ name, code, at, scale, d, st }) =>
  `.init(name: ${quote(name)}, code: ${quote(code)}, threshold: ${at}, scale: ${scale}, summary: ${optional(d)}, stats: ${stats(st)})`);
const lookup = records => records.map(({ id }) => `        case .${id}: ${id}`).join('\n');
const starts = data.robots.map(([id, ranks]) =>
  `        case .${id}: ${dictionary(Object.entries(ranks), part => `.${part}`)}`).join('\n');

const swift = `// Generated by ios/Tools/export-chassis.cjs from the v34 workshop and run definitions.

enum ChassisCatalog {
    static func part(_ part: ChassisPart) -> ChassisPartDefinition {
        switch part {
${lookup(data.parts)}
        }
    }

    static func family(_ family: ChassisFamily) -> ChassisFamilyDefinition {
        switch family {
${lookup(data.families)}
        }
    }

    static func startingRanks(_ robot: RobotID) -> [ChassisPart: Int] {
        switch robot {
${starts}
        }
    }

    static let forms: [ChassisFormDefinition] = ${list(forms, '    ')}

${data.parts.map(part).join('\n\n')}

${data.families.map(family).join('\n\n')}

${Object.entries(data.mechanics).map(([id, stages]) => `    static let ${id}: [WeaponStats] = ${list(stages.map(tuning), '    ')}`).join('\n\n')}
}
`;

if (process.argv.includes('--check')) {
  assert.equal(fs.readFileSync(target, 'utf8'), swift, 'Native chassis catalog diverges from its v34 source');
} else {
  fs.writeFileSync(target, swift);
}
