#!/usr/bin/env node
'use strict';

// Transcribe the v34 web armory into native Swift data at authoring time.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const scripts = path.resolve(__dirname, '../../iskra/js');
const target = path.resolve(__dirname, '../Sources/IskraCore/ArmoryCatalog.swift');
const context = vm.createContext({});

for (const name of ['data.js', 'mounts.js', 'workshop-limbs.js', 'workshop-weapons.js']) {
  vm.runInContext(fs.readFileSync(path.join(scripts, name), 'utf8'), context, { filename: name });
}

const source = vm.runInContext(`({
  weapons: WEAPON_ORDER.map(id => ({
    id, ...WEAPONS[id],
    mount: WORKSHOP_WEAPON_CATALOG[id].mount,
    stages: WORKSHOP_WEAPON_CATALOG[id].stages,
    mounts: SLOT_PREF[id],
    wrist: SLOT_PREF[id].includes('armL') ? workshopWristProfile(id) : workshopWristProfile(null),
    evolutions: weaponEvolutionIds(id),
    catalysts: weaponEvolutionParts(id, true),
    operationCatalyst: weaponEvolutionParts(id, false)[0],
    variantGroup: weaponVariantGroup(id),
    edition: MODULE_VARIANTS[weaponVariantGroup(id)]
  })),
  evolutions: EVOS,
  slots: SLOTS.map(id => [id, SLOT_NAME[id]]),
  catalysts: PART_ORDER.map(id => [id, PARTS[id]]),
  rarities: MODULE_RARITIES,
  maxLevel: WEAPON_MAX_LEVEL,
  operationMaxLevel: OPERATIONS_WEAPON_MAX_LEVEL,
  catalystRank: EVO_RANK,
  stageTwoLevel: Array.from({ length: WEAPON_MAX_LEVEL }, (_, n) => n + 1).find(n => workshopWeaponLevelStage(n) === 2),
  stageThreeLevel: Array.from({ length: WEAPON_MAX_LEVEL }, (_, n) => n + 1).find(n => workshopWeaponLevelStage(n) === 3)
})`, context);

require('./native-armory.cjs').nativeCatalog(source);

const engine = fs.readFileSync(path.join(scripts, 'workshop-engine.js'), 'utf8');
const preview = engine.match(/const WORKSHOP_WEAPON_LEVELS = (\[\d+(?:,\s*\d+)*\]);/);
assert(preview, 'Missing workshop preview levels');
assert.equal(source.weapons.length, 18);
assert.equal(Object.keys(source.evolutions).length, 35);
assert(source.stageTwoLevel && source.stageThreeLevel, 'Missing workshop stage thresholds');

const quote = value => JSON.stringify(value);
const optional = value => value == null ? 'nil' : quote(value);
const groups = (array, count) => array.flatMap((_, index) => index % count === 0 ? [array.slice(index, index + count)] : []);
const cases = array => groups(array, 5).map(group => `    case ${group.join(', ')}`).join('\n');
const refs = array => `[${array.map(value => `.${value}`).join(', ')}]`;
const list = (array, margin) => array.length ? `[\n${array.map(value => `${margin}    ${value},`).join('\n')}\n${margin}]` : '[]';
const dict = (record, type) => {
  const entries = Object.entries(record);
  for (const [key, value] of entries) assert.equal(typeof value, type, `Invalid ${key}`);
  return entries.length ? `[${entries.map(([key, value]) => `${quote(key)}: ${value}`).join(', ')}]` : '[:]';
};

function stats(record = {}) {
  const numeric = {}, flags = {};
  for (const [key, value] of Object.entries(record)) {
    assert(typeof value === 'number' || typeof value === 'boolean', `Invalid stat ${key}`);
    (typeof value === 'number' ? numeric : flags)[key] = value;
  }
  const boolean = Object.keys(flags).length ? `, flags: ${dict(flags, 'boolean')}` : '';
  return `.init(${dict(numeric, 'number')}${boolean})`;
}

function weapon(id) {
  const definition = source.weapons.find(item => item.id === id);
  const { name, color, desc, mount, stages, mounts, catalysts, campaignOnly, operationCatalyst, evolutions, base, levels, variantGroup, edition } = definition;
  assert.equal(levels.length, source.maxLevel - 1, `${id} must have one upgrade per level`);
  assert.equal(stages.length, 4, `${id} must have four workshop models`);
  assert(mounts.length && evolutions.length, `${id} must have mounts and an evolution`);
  const changes = levels.map(({ d, ...values }, index) => `.init(level: ${index + 2}, summary: ${quote(d)}, changes: ${dict(values, 'number')})`);
  const variants = (edition?.variants || []).map(({ id, name, rarity, gain, cost, unlock, scales, effects }) => {
    const requirement = unlock
      ? `.init(achievement: ${quote(unlock.ach)}, boss: ${optional(unlock.boss)}, sector: ${optional(unlock.sector)}, detail: ${quote(unlock.text)})`
      : 'nil';
    return `.init(\n                id: ${quote(id)}, rarity: .${rarity}, name: ${quote(name)},\n                gain: ${quote(gain)},\n                cost: ${quote(cost)},\n                unlock: ${requirement},\n                scales: ${dict(scales || {}, 'number')}, effects: ${stats(effects)}\n            )`;
  });
  return `    static let ${id} = WeaponDefinition(
        name: ${quote(name)}, colorHex: ${quote(color)},
        summary: ${quote(desc)},
        mountDescription: ${quote(mount)},
        stages: ${list(stages.map(quote), '        ')},
        mounts: ${refs(mounts)}, campaignOnly: ${Boolean(campaignOnly)},
        catalysts: ${refs(catalysts)}, operationCatalyst: .${operationCatalyst}, evolutions: ${refs(evolutions)},
        baseStats: ${stats(base)},
        levels: ${list(changes, '        ')},
        variantGroup: ${optional(variantGroup)}, variantMinimumLevel: ${edition?.minRank ?? 'nil'},
        variants: ${list(variants, '        ')}
    )`;
}

function evolution(id) {
  const { from, name, color, desc, model, base } = source.evolutions[id];
  return `    static let ${id} = WeaponEvolutionDefinition(
        weapon: .${from === 'trigon' ? 'volt' : from}, name: ${quote(name)}, colorHex: ${quote(color)},
        summary: ${quote(desc)},
        modelDescription: ${optional(model)},
        stats: ${stats(base)}
    )`;
}

function labels(name, entries, color = false) {
  const displayName = entries.map(([id, value]) => `        case .${id}: ${quote(color ? value.name : value)}`).join('\n');
  const colorHex = entries.map(([id, value]) => `        case .${id}: ${quote(value.color)}`).join('\n');
  return `public enum ${name}: String, Codable, Hashable, CaseIterable, Identifiable, Sendable {
${cases(entries.map(([id]) => id))}

    public var id: Self { self }

    public var displayName: String {
        switch self {
${displayName}
        }
    }${color ? `

    public var colorHex: String {
        switch self {
${colorHex}
        }
    }` : ''}
}`;
}

function definitions(name, type, ids) {
  const lookup = ids.map(id => `        case .${id === 'trigon' ? 'volt' : id}: ArmoryCatalog.${id}`).join('\n');
  return `public enum ${name}: String, Codable, Hashable, CaseIterable, Identifiable, Sendable {
${cases(ids.map(id => id === 'trigon' ? 'volt = "trigon"' : id))}

    public var id: Self { self }

    public var definition: ${type} {
        switch self {
${lookup}
        }
    }
}`;
}

const weapons = source.weapons.map(({ id }) => id);
const wristProfiles = ['empty', 'inline', 'fork'];
const wristCases = wristProfiles.map(profile => {
  const ids = source.weapons.filter(item => item.wrist === profile).map(item => '.' + (item.id === 'trigon' ? 'volt' : item.id));
  assert(ids.length, 'Missing wrist profile ' + profile);
  return `        case ${ids.join(', ')}: return .${profile}`;
}).join('\n');
const evolutions = Object.keys(source.evolutions);
const swift = `// Generated by ios/Tools/export-catalog.cjs from the v34 armory and native-armory.cjs.

${labels('MountSlot', source.slots)}

${labels('WeaponCatalyst', source.catalysts, true)}

${labels('WeaponRarity', Object.entries(source.rarities), true)}

${definitions('WeaponID', 'WeaponDefinition', weapons)}

public enum WristProfile: String, Sendable {
    case empty, inline, fork

    // The fork belongs to the removable module. It shares the straight sleeve.
    public var armLayerSuffix: String { self == .empty ? "" : "-inline" }
}

public extension WeaponID {
    var wristProfile: WristProfile {
        switch self {
${wristCases}
        }
    }
}

${definitions('EvolutionID', 'WeaponEvolutionDefinition', evolutions)}

enum ArmoryCatalog {
    static let campaignLevelLimit = ${source.maxLevel}
    static let operationLevelLimit = ${source.operationMaxLevel}
    static let catalystRank = ${source.catalystRank}
    static let stageTwoLevel = ${source.stageTwoLevel}
    static let stageThreeLevel = ${source.stageThreeLevel}
    static let workshopPreviewLevels = ${JSON.stringify(JSON.parse(preview[1])).replaceAll(',', ', ')}

${weapons.map(weapon).join('\n\n')}

${evolutions.map(evolution).join('\n\n')}
}
`;

if (process.argv.includes('--check')) {
  assert.equal(fs.readFileSync(target, 'utf8'), swift, 'Native armory catalog diverges from its v34 source');
} else {
  fs.writeFileSync(target, swift);
}
