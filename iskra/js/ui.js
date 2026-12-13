'use strict';
/* ===== Интерфейс: меню, ангар, мастерская, справочник, HUD, карточки улучшений ===== */

const $ = (s, r) => (r || document).querySelector(s);
const esc = s => String(s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]));
const pad2 = n => (n < 10 ? '0' : '') + n;
const MENU_SELECTS = 'select[data-build-goal], #campaign-protocol-select';
function wcode(id) { return 'ОР-' + pad2(WEAPON_ORDER.indexOf(id) + 1); }
function pips(n, max, cls) { let s = '<span class="pips ' + (cls || '') + '">'; for (let i = 0; i < max; i++) s += '<i class="' + (i < n ? 'on' : '') + '"></i>'; return s + '</span>'; }
function fmtPct(v) { return (v >= 0 ? '+' : '−') + Math.round(Math.abs(v) * 100) + '%'; }

function campaignFurthestSector() {
  return CAMPAIGN_SECTORS.reduce((latest, id) => campaignSectorUnlocked(id) ? id : latest, CAMPAIGN_SECTORS[0]);
}

function campaignGateText(id) {
  const index = CAMPAIGN_SECTORS.indexOf(id);
  if (index <= 0) return '';
  const previous = campaignSector(CAMPAIGN_SECTORS[index - 1]);
  return `Победите всех 5 боссов за одну вылазку на карте «${previous.name}».`;
}

function campaignProtocolPicker() {
  const active = campaignProtocolById(SAVE.last.campaignProtocol);
  const choices = CAMPAIGN_PROTOCOLS.map(option => ({ ...option, available: campaignProtocolUnlocked(option) }));
  const locks = choices.filter(option => !option.available);
  return `<details class="evolution-disclosure campaign-protocol"${active ? ' open' : ''}>
    <summary>Тактический протокол <b id="campaign-protocol-name">${esc(active?.name || 'Без протокола')}</b></summary>
    <div class="build-goal-picker">
      <label class="eyebrow" for="campaign-protocol-select">Один протокол на вылазку</label>
      <select id="campaign-protocol-select" aria-describedby="campaign-protocol-effect">
        <option value="">Без протокола</option>
        ${choices.map(option => `<option value="${option.id}"${active?.id === option.id ? ' selected' : ''}${option.available ? '' : ' disabled'}>${esc(option.name)}${option.available ? '' : ' · закрыт'}</option>`).join('')}
      </select>
      <div class="build-goal-meta">
        <p class="protocol-effect" id="campaign-protocol-effect" role="status">${esc(active?.effect || 'Свободный слот. У каждого прототипа свой овердрайв.')}</p>
        ${locks.length ? `<details><summary>Условия открытия</summary><ul>${locks.map(option => `<li><b>${esc(option.name)}</b> · ${esc(option.requirement)}</li>`).join('')}</ul></details>` : ''}
      </div>
    </div>
  </details>`;
}

function campaignMasteryLine(sector, robot) {
  const { sectors, robots, ready } = campaignMastery();
  const mastered = SAVE.campaign.mastery?.[sector]?.includes(robot);
  if (!sectors && !SAVE.campaign.clears[sector]) return '';
  const stage = mastered ? 'Эта карта освоена на выбранном прототипе.' : 'Первое прохождение этой карты на выбранном прототипе засчитается в освоение.';
  const reward = ready
    ? 'Калибровка наведения открыта.'
    : `Калибровка наведения · карты ${Math.min(sectors, CAMPAIGN_MASTERY_SECTORS)}/${CAMPAIGN_MASTERY_SECTORS} · прототипы ${Math.min(robots, CAMPAIGN_MASTERY_ROBOTS)}/${CAMPAIGN_MASTERY_ROBOTS}.`;
  return `<p class="campaign-mastery">${esc(stage)} <span>${esc(reward)}</span></p>`;
}

function campaignBossList(schedule, showHints = false) {
  return `<ol class="campaign-bosses">${schedule.map((row, i) => {
    const tactic = row.signature || (row.nativeLabel ? { label: row.nativeLabel, hint: row.nativeHint } : CAMPAIGN_TACTICS[row.tactic]);
    return `<li><span class="campaign-boss-order" aria-hidden="true">${i + 1}</span><b>${esc(row.name || BOSSES[row.id].name)}</b><span class="campaign-boss-time">${fmtTime(row.t)}</span>${tactic ? `<span class="campaign-boss-tactic">${esc(tactic.label)}</span>` : ''}${showHints && tactic?.hint ? `<span class="campaign-boss-hint">${esc(tactic.hint)}</span>` : ''}</li>`;
  }).join('')}</ol>`;
}

function campaignLocationHTML(sector, isCampaign) {
  const hazard = HAZ[sector.id];
  const position = CAMPAIGN_SECTORS.indexOf(sector.id) + 1;
  const unlocked = !isCampaign || campaignSectorUnlocked(sector.id);
  return `<div class="tnode codex-location" data-sector="${esc(sector.id)}" style="--map-accent:${esc(sector.pal.a)}">
    <div class="row"><span class="secdot" style="background:var(--map-accent)" aria-hidden="true"></span><div><h4 class="h2">${esc(sector.name)}</h4><div class="eyebrow">${isCampaign ? 'Карта ' + position : 'Испытания'}</div></div></div>
    <p class="lead">${esc(sector.desc)}</p>
    ${unlocked ? sectorRouteBriefing({ ...sector, unlock: null }, true) : `<p class="campaign-lock-note">${esc(campaignGateText(sector.id))}</p>`}
    ${hazard ? `<div class="rk" style="grid-template-columns:92px 1fr"><b style="color:${esc(hazard.col)}">Опасность</b><span><b style="color:var(--ink)">${esc(hazard.name)}</b> — ${esc(hazard.d)}</span></div>` : ''}
    ${isCampaign ? campaignBossList(campaignBossSchedule(sector.id), true) : ''}
  </div>`;
}

function relayRewardIcon(reward) {
  if (!reward) return '';
  return `<svg class="relay-reward-icon" aria-hidden="true" focusable="false" viewBox="0 0 16 16"><path d="${RELAY_REWARD_PATHS[reward.icon]}"/></svg>`;
}

function visibleAchievements() {
  return ACHIEVEMENTS.filter(achievement => !achievement.legacy || SAVE.ach[achievement.id]);
}

function buildGoalStatus(info) {
  if (!info) return 'Выберите ветку модуля или орудие.';
  if (info.status === 'complete') return info.trophyReady ? 'Рецепт готов · ищите золотой трофей' : 'Цель достигнута';
  if (info.status !== 'active') return info.reason || info.detail;
  const rank = info.catalyst ? PARTS[info.catalyst].name + ' · МК-' + ROMAN[info.catalystRank] + ' → МК-' + ROMAN[EVO_RANK]
    : info.kind === 'part' ? 'МК-' + ROMAN[info.rank] + ' → МК-' + ROMAN[info.targetRank]
      : 'ур. ' + info.rank + ' → ' + info.targetRank;
  const next = info.misses >= 3 ? ' · гарантия на следующем уровне' : '';
  return rank + next;
}

function buildGoalPicker(selected, context) {
  if (workshopTrialContext()) return '';
  const inRun = context === 'pause';
  const catalog = buildGoalCatalog();
  const groups = new Map();
  for (const entry of catalog) {
    const info = inRun ? buildGoalInfo(entry.key) : entry;
    const disabled = !entry.available || info?.status === 'unavailable';
    const label = disabled ? `${entry.name} · ${info?.reason || entry.detail}` : entry.name;
    if (!groups.has(entry.group)) groups.set(entry.group, []);
    groups.get(entry.group).push(`<option value="${esc(entry.key)}" ${selected === entry.key ? 'selected' : ''} ${disabled ? 'disabled' : ''}>${esc(label)}</option>`);
  }
  const id = 'build-goal-' + context;
  const choices = Array.from(groups, ([group, options]) => `<optgroup label="${esc(group)}">${options.join('')}</optgroup>`).join('');
  const info = inRun ? buildGoalInfo() : catalog.find(entry => entry.key === selected);
  const status = inRun ? buildGoalStatus(info) : info?.detail || 'Выберите ветку модуля или орудие.';
  const locked = inRun ? [] : catalog.filter(entry => !entry.available);
  return `<section class="build-goal-picker" aria-labelledby="${id}-label">
    <label id="${id}-label" class="eyebrow" for="${id}">Цель сборки</label>
    <select id="${id}" data-build-goal="${context}" aria-describedby="${id}-status ${id}-help"><option value="">Без цели</option>${choices}</select>
    <div class="build-goal-meta"><p class="build-goal-status" id="${id}-status" role="status">${esc(status)}</p>
    <p id="${id}-help">После трёх уровней без нужной карточки она появится на следующем.${!inRun || G.campaign ? ' С уровня 7 цель подсказывает недостающий катализатор. Готовое целевое орудие получит приоритет в трофее.' : ''}</p>
    ${locked.length ? `<details><summary>Условия открытия</summary><ul>${locked.map(entry => `<li><b>${esc(entry.name)}</b> · ${esc(entry.detail)}</li>`).join('')}</ul></details>` : ''}</div>
  </section>`;
}

function runBuildGoalLine(info) {
  if (!info) return '';
  return `<p class="build-goal-line" data-status="${esc(info.status)}"><span>Цель сборки</span><strong>${esc(info.name)}</strong><span>${esc(buildGoalStatus(info))}</span></p>`;
}

function weaponRepositionHTML() {
  if (!G.campaign || !hasBranch('core', 'C', 5)) return '';
  if (P.weaponRepositioned) {
    return '<p class="mount-reposition-status" id="mount-reposition-status" role="status" tabindex="-1">Перестановка использована. Крепления обновлены.</p>';
  }
  const ready = canRepositionWeapons();
  const groups = ready ? P.weapons.map(weapon => {
    const options = compatibleWeaponMoves(weapon, P.weapons);
    if (!options.length) return '';
    return `<li><b>${esc(weaponDef(weapon).name)}</b><small>${esc(SLOT_NAME[weapon.slot])}</small>
      <div class="mount-reposition-options">${options.map(({ slot, other }) => {
        const label = other ? `${SLOT_NAME[slot]} · обмен с «${weaponDef(other).name}»` : `Перенести · ${SLOT_NAME[slot]}`;
        return `<button class="btn small" type="button" data-act="moveMountedWeapon" data-from="${weapon.slot}" data-to="${slot}">${esc(label)}</button>`;
      }).join('')}</div></li>`;
  }).join('') : '';
  return `<details class="evolution-disclosure mount-reposition">
    <summary>Переставить орудие</summary>
    <div class="evolution-disclosure-body"><p>Монтажная рама МК-V даёт одну перестановку за вылазку.</p>
    ${groups ? `<ul>${groups}</ul>` : `<p>${ready ? 'Совместимых мест для перестановки пока нет.' : 'Перестановка станет доступна после монтажа.'}</p>`}</div>
  </details>`;
}

function variantRarityMark(rarity) {
  const {name, color} = MODULE_RARITIES[rarity];
  return `<span class="variant-mark" data-rarity="${esc(rarity)}" style="--grade:${esc(color)}"><i aria-hidden="true"></i>${esc(name)}</span>`;
}

function installedVariantReadout(group, id) {
  if (!group) return '';
  const variant = moduleVariant(group, id);
  return `<span class="variant-equipped">${variantRarityMark(variant?.rarity || 'standard')}${variant?.id ? `<span>${esc(variant.name)}</span>` : ''}</span>`;
}

function slotVariantMark(variant) {
  if (!variant) return '';
  const {color} = MODULE_RARITIES[variant.rarity];
  return `<span class="variant-mark slot-grade" data-rarity="${variant.rarity}" style="--grade:${color}" aria-hidden="true"><i></i></span>`;
}

function editionSource({ boss, source }) {
  return boss ? `Босс ${boss}` : source === 'cache' ? 'Полевой тайник' : source === 'elite' ? 'Элитная машина' : '';
}

function campaignEditionReserveHTML(campaign, installed) {
  if (installed) {
    return `<p class="campaign-edition-installed" role="status" tabindex="-1">${variantRarityMark(installed.variant.rarity)}
      <span>«${esc(installed.variant.name)}» установлено · ${esc(installed.spec.name)}</span></p>`;
  }
  const reserve = campaign?.reserve;
  if (!reserve) return '';
  const candidate = reserve.group && campaignVariantCandidate(reserve.group, reserve.rarity);
  const source = editionSource(reserve);
  const heading = candidate ? candidate.spec.name : 'Ожидает подходящую деталь';
  const details = variant => variant ? `<b>${esc(variant.name)}</b><p>${esc(variant.gain)}</p><p class="edition-tradeoff">${esc(variant.cost)}</p>`
    : '<b>Штатное исполнение</b>';
  return `<section class="campaign-edition-reserve" aria-labelledby="campaign-edition-heading" style="--grade:${MODULE_RARITIES[reserve.rarity].color}">
    <header><div><h3 id="campaign-edition-heading">Резерв исполнения</h3><span>${esc(heading)}${source ? ` · ${esc(source)}` : ''}</span></div>${variantRarityMark(reserve.rarity)}</header>
    ${candidate ? `<div class="edition-comparison">
      <div><h4 class="eyebrow">Установлено</h4>${details(candidate.current)}</div>
      <div><h4 class="eyebrow">Найдено</h4>${details(candidate.variant)}</div>
    </div><div class="edition-reserve-actions"><button type="button" class="btn small" data-act="installEditionReserve"
      aria-label="Установить исполнение «${esc(candidate.variant.name)}»">Установить</button>
      <button type="button" class="btn small" data-act="resume">Оставить в резерве</button></div>`
      : '<p>Когда появится совместимая деталь со штатным исполнением, находка установится автоматически.</p>'}
  </section>`;
}

function variantPreviewLink(groupId, variant, build) {
  const href = workshopVariantBlueprintHref(groupId, variant.id, build);
  return `<a class="btn small variant-preview-link" href="${esc(href)}" data-act="openRunBlueprint" target="_blank" rel="noopener" aria-label="Примерить · ${esc(variant.name)}">Примерить</a>`;
}

function variantCodexHTML() {
  const seen = SAVE.discovered.moduleVariants || {};
  let installed = 0, total = 0;
  const directory = Object.entries(MODULE_VARIANTS).map(([id, group]) => `<li><button type="button" class="evolution-link" data-act="jumpVariantGroup" data-id="${esc(id)}">${esc(group.name)}</button></li>`).join('');
  const modules = Object.entries(MODULE_VARIANTS).map(([id, group]) => {
    const rank = group.kind === 'weapon' ? `ур. ${group.minRank}` : `МК-${ROMAN[group.minRank]}`;
    const heading = `variant-codex-${id}`;
    const part = group.part || WEAPONS[group.weapon].part;
    const node = group.kind === 'part' ? evolutionBranchKey(part, group.branch) : evolutionWeaponKey(group.weapon);
    const cards = group.variants.map(variant => {
      const fitted = Boolean(seen[`${id}/${variant.id}`]);
      const unlocked = variant.unlock && legendaryVariantUnlocked(variant);
      const state = fitted ? 'installed' : 'available';
      total++;
      if (fitted) installed++;
      return `<li class="variant-codex-card" data-variant="${esc(variant.id)}" data-status="${state}" style="--variant-grade:${MODULE_RARITIES[variant.rarity].color}">
        ${variantRarityMark(variant.rarity)}
        <h5>${esc(variant.name)}</h5>
        <p>${esc(variant.gain)}</p>
        <p class="variant-codex-cost"><b>Компромисс</b> · ${esc(variant.cost)}</p>
        <footer>${fitted ? '<span class="variant-codex-state">Найдено в вылазке</span>' : ''}<span>Устанавливается с ${rank}</span>${variant.unlock ? `<span>${unlocked ? 'Трофейный чертёж открыт' : `Трофейный чертёж · ${esc(variant.unlock.text)}`}</span>` : ''}</footer>
        ${fitted || unlocked ? variantPreviewLink(id, variant, SAVE.lastRunBuild?.blueprint) : ''}
      </li>`;
    }).join('');
    return `<section aria-labelledby="${heading}" class="variant-codex-module"><header>
      <h4 id="${heading}" tabindex="-1">${esc(group.name)}</h4>${evolutionLinkHTML(part, node, 'В дереве', `Показать в дереве · ${group.name}`)}
    </header><ul>${cards}</ul></section>`;
  }).join('');
  return `<section class="variant-codex" aria-labelledby="variant-codex-title">
    <header class="variant-codex-heading">
      <div><h3 id="variant-codex-title" class="h2">Коллекция модулей</h3>
        <p>Найдено в вылазках <strong>${installed} из ${total}</strong></p></div>
      <button class="btn" data-act="openTransformationMap" type="button">Сравнить в конструкторе</button>
    </header>
    ${campaignRarityGuideHTML()}
    <details class="evolution-disclosure variant-directory" id="variant-directory">
      <summary>Найти модуль</summary><ul>${directory}</ul>
    </details>
    ${modules}
  </section>`;
}

function operationGoalsHTML(goals) {
  return `<ul class="operation-goals" role="list">${goals.map(({ label, done, text }) =>
    `<li${done ? ' class="done"' : ''}><span class="operation-goal-mark" aria-hidden="true">${done ? '✓' : '◇'}</span><span>${esc(label)}</span>${text ? `<b>${esc(text)}</b>` : done ? '<small>Готово</small>' : ''}</li>`).join('')}</ul>`;
}

function operationRecordHTML(mission, record) {
  if (!record.attempts) return '';
  const best = [`время ${fmtTime(record.bestTime)}`];
  if (mission.id === 'beacon') best.push(`цели ${record.bestProgress}/${mission.goals.length - 1}`);
  else if (mission.id === 'intercept') best.push(`тарелки ${record.bestProgress}/${INTERCEPT_RAIDS.length}`);
  else best.push(`удержание ${Math.floor(record.bestProgress)}/${DISTRIBUTOR_HOLD} с`);
  if (record.clears) best.push(`прочность при эвакуации ${fmtInt(record.bestHp)}`);
  return `<p class="operation-record"><b>Личный рекорд</b> ${best.join(' · ')}</p>`;
}

function operationHudStatus(view) {
  const { id, goals, progress, target, inZone, flowing } = view;
  if (id === 'beacon') return goals.slice(0, 2).map((goal, i) => {
    const name = i === 0 ? 'Тайник' : 'Маяк';
    return `<span${goal.done ? ' class="done"' : ''}>${name} <b>${goal.done ? '✓' : '◇'}</b></span>`;
  }).join('');
  if (id === 'intercept') return `<span${progress >= target ? ' class="done"' : ''}>Тарелки <b>${progress} / ${target}</b></span>`;
  const done = progress >= target;
  const hint = done ? 'Зона удержана' : !inZone ? 'Войдите в круг' : flowing ? 'Идёт сброс' : 'Ждите сброс';
  return `<span${done ? ' class="done"' : ''}>Удержание <b>${Math.floor(progress)} / ${target} с</b></span><span>${hint}</span>`;
}

function bossAttackCue(e) {
  if (e.inv || e.phaseT > 0) return null;
  const a = e.ai;
  if (e.bid === 'hammer') {
    if (a.s === 'wind' || a.s === 'charge') {
      const active = a.s === 'charge';
      const pass = e.phase >= 2 ? (a.chain === 2 ? ' 1/2' : ' 2/2') : '';
      const cold = hammerIsCold(e);
      const hint = a.charge.braked ? 'Стена остановит таран' : cold
        ? 'Уходите поперёк колеи и обходите ледяной след' : G.sector.id === 'rust'
          ? 'Шагните поперёк полосы. Пресс прервёт таран' : 'Уходите поперёк полосы';
      const label = cold ? (a.chain === 1 && e.phase >= 2 ? 'ПОВТОРНЫЙ ТАРАН ЛЕДОКОЛА' : 'ЛЕДЯНАЯ КОЛЕЯ')
        : (active ? 'ТАРАН' : 'ГОТОВИТ ТАРАН');
      return { tone: active ? 'active' : 'warning', label: label + (cold ? '' : pass), hint };
    }
    if (a.s === 'slam') return { tone: 'warning', label: 'ПОДНИМАЕТ МОЛОТ', hint: 'Выйдите за метки на полу' };
    if (a.s === 'slamImpact') return { tone: 'active', label: e.phase > 1 ? 'РАЗЛОМ' : 'УДАР МОЛОТА', hint: 'Не входите в отмеченные круги' };
    if (a.s === 'summon') return { tone: 'warning', label: 'ОТКРЫВАЕТ ЛЮКИ', hint: 'Машины выйдут у шестиугольников' };
  }
  if (e.bid === 'hive') {
    if (a.s === 'unseal') return { tone: 'warning', label: 'ОТКРЫВАЕТ ЛЮКИ', hint: G.sector.id === 'orbit'
      ? 'Уходите между отмеченными выходами' : 'Приготовьтесь стрелять по Улью' };
    if (a.s === 'windd') return { tone: 'warning', label: 'ГОТОВИТ ТАРАН', hint: 'Уходите поперёк полосы' };
    if (a.s === 'dash') return { tone: 'active', label: 'ТАРАН', hint: 'Следите за залпом в конце' };
    if (a.s === 'spiralWind') return { tone: 'warning', label: 'ГОТОВИТ СПИРАЛЬ', hint: 'Держите дистанцию' };
    if (a.s === 'spiral') return { tone: 'active', label: 'СПИРАЛЬ', hint: 'Держите дистанцию' };
    if (a.s === 'volleyWind') return { tone: 'warning', label: 'ГОТОВИТ ЗАЛП', hint: 'Оставьте место для манёвра' };
    if (a.s === 'volley') return { tone: 'active', label: 'ДВОЙНОЙ ЗАЛП', hint: 'Ищите просвет между снарядами' };
  }
  if (e.bid === 'sluice' && a.s === 'sluicing' && a.flow) {
    const active = a.flow.t >= a.flow.warning;
    const pass = e.phase === 3 ? (a.second ? ' 2/2' : ' 1/2') : '';
    return { tone: active ? 'active' : 'warning', label: (a.second ? 'ОБРАТНЫЙ ПОТОК' : 'ДВОЙНОЙ ПОТОК') + pass,
      hint: a.second ? 'Смените сторону вместе с сухим проходом' : 'Держитесь в просвете между потоками или уйдите за край' };
  }
  if (e.bid === 'reaper' && a.s === 'throw' && G.campaign && G.sector.id === 'neon') {
    return { tone: 'active', label: 'КОСЫ-БУМЕРАНГИ', hint: 'Уйдите с пути кос и атакуйте после их возврата' };
  }
  if (e.bid === 'core' && G.campaign && G.sector.id === 'hive' && a.waitingForShield) {
    const remaining = e.nodes.filter(node => node.alive).length;
    if (remaining > 0) return { tone: 'active', label: 'ЩИТ РЕАКТОРА', hint: `Разбейте узлы щита · осталось ${remaining} из 4` };
  }
  if (e.bid === 'dockkeeper' && a.gates) {
    const active = a.s === 'gateClosed';
    const label = (active ? 'ЗАКРЫТО' : 'СТВОРКА') + ` ${a.gates.pass + 1}/${e.phase || 1}`;
    return { tone: active ? 'active' : 'warning', label, hint: 'Встаньте между дорожками' };
  }
  return null;
}

function achievementUnlockText(achievement) {
  const blueprints = [];
  for (const group of Object.values(MODULE_VARIANTS)) {
    for (const option of group.variants) {
      if (option.unlock?.ach === achievement.id) blueprints.push(`${group.name} «${option.name}»`);
    }
  }
  const other = achievement.unlock && !blueprints.includes(achievement.unlock) ? [achievement.unlock] : [];
  const protocols = CAMPAIGN_PROTOCOLS.filter(protocol => protocol.ach === achievement.id).map(protocol => protocol.name);
  return [...new Set([...other, ...protocols, ...blueprints.map(name => 'Легендарный чертёж · ' + name)])].join(' · ');
}

/* ===== Дерево развития: ранги, ветки, орудия и формы ===== */
const EVOLUTION_RARITIES = ['rare', 'epic', 'legendary'];
const evolutionBranchKey = (part, branch) => `branch-${part}-${branch}`;
const evolutionWeaponKey = weapon => `weapon-${weapon}`;

function evolutionLinkHTML(part, node, text, label = text) {
  return `<button type="button" class="evolution-link" data-act="inspectEvolution" data-part="${esc(part)}" data-node="${esc(node)}" aria-label="${esc(label)}">${esc(text)}</button>`;
}

function showEvolutionTarget(target, pinned) {
  target.focus({ preventScroll: true });
  target.scrollIntoView({ block: 'start' });
  const overlap = pinned.getBoundingClientRect().bottom + 8 - target.getBoundingClientRect().top;
  if (overlap > 0) target.closest('.screen').scrollTop -= overlap;
}

function evolutionDisclosureAttrs(view, node, initiallyOpen = false) {
  return `data-evolution-node="${esc(node)}"${(view?.nodes.get(node) ?? initiallyOpen) ? ' open' : ''}`;
}

function evolutionRankHTML(rank, definition, reached = false) {
  return `<li${reached ? ' class="reached"' : ''}><span class="evolution-rank">МК-${ROMAN[rank]}</span><div><b>${esc(definition.name)}</b><p>${esc(definition.d)}</p></div></li>`;
}

function campaignRarityGuideHTML(live = false, view) {
  const next = live && G.campaign ? G.campaign.kills + 1 : 0;
  const reserve = live ? G.campaign?.reserve : null;
  const dry = next === 4 && !G.campaign.drops.length && !reserve;
  const nextOdds = dry ? CAMPAIGN_DRY_FOURTH_ODDS : CAMPAIGN_RARITY_ODDS[next];
  const percent = chance => String(chance ?? 0).replace('.', ',') + '%';
  const cells = odds => EVOLUTION_RARITIES.map(grade => `<td>${percent(odds?.[grade])}</td>`).join('');
  const headers = EVOLUTION_RARITIES.map(grade => `<th scope="col" style="--grade:${MODULE_RARITIES[grade].color}">${esc(MODULE_RARITIES[grade].name)}</th>`).join('');
  const rows = CAMPAIGN_BOSS_TIMES.map((_, index) => {
    const wins = index + 1, odds = CAMPAIGN_RARITY_ODDS[wins];
    return `<tr${wins === next && !dry ? ' class="current"' : ''}><th scope="row">${wins}${wins === next && !dry ? '<small>след.</small>' : ''}</th>${cells(odds)}</tr>`;
  }).join('');
  const fields = [['cache', 'Тайник'], ['elite', 'Элита']].map(([key, title]) => `<tr><th scope="row">${title}</th>${cells(CAMPAIGN_FIELD_RARITY_ODDS[key])}</tr>`).join('');
  const gradeOdds = odds => EVOLUTION_RARITIES.filter(grade => odds[grade]).map(grade => `<span>${variantRarityMark(grade)} ${percent(odds[grade])}</span>`).join('');
  const dryLabel = 'Четвёртая победа при пустом резерве и без находок за вылазку';
  return `<details class="evolution-disclosure evolution-awards" ${evolutionDisclosureAttrs(view, 'rarity')}>
    <summary>Шансы исполнений в кампании</summary>
    ${nextOdds ? `<div class="evolution-next-odds${dry ? ' current' : ''}"><b>${dry ? dryLabel : `Следующая победа над боссом · №${next}`}</b><div>${gradeOdds(nextOdds)}</div></div>` : ''}
    <p>Боссы, элита и тайники разыгрывают исполнения. Находка сразу ставится на случайную совместимую деталь нужного ранга со штатным исполнением. Установленное исполнение можно сменить в паузе, когда для этой детали есть находка в резерве.</p>
    <p>Резерв держит одну находку. Если для него выпадает более редкое исполнение, оно занимает это место. В конце вылазки находка из резерва разбирается в лом.</p>
    <table class="evolution-odds"><thead><tr><th scope="col">Победа</th>${headers}</tr></thead><tbody>${rows}</tbody></table>
    ${dry ? '' : `<div class="evolution-next-odds"><b>${dryLabel}</b><div>${gradeOdds(CAMPAIGN_DRY_FOURTH_ODDS)}</div></div>`}
    <table class="evolution-field-odds"><caption>Дополнительные находки</caption><thead><tr><th scope="col">Источник</th>${headers}</tr></thead><tbody>${fields}</tbody></table>
  </details>`;
}

function evolutionVariantsHTML(groupId, fittedVariant) {
  const spec = MODULE_VARIANTS[groupId];
  if (!spec) return '';
  const gate = spec.kind === 'weapon' ? `ур. ${spec.minRank}` : `МК-${ROMAN[spec.minRank]}`;
  const seen = SAVE.discovered.moduleVariants || {};
  return `<div class="evolution-variants"><h5>Исполнения · с ${gate}</h5>
    <ul>${spec.variants.map(variant => {
      const state = fittedVariant === variant.id ? '<span class="evolution-state ready">Сейчас установлено</span>' : seen[`${groupId}/${variant.id}`] ? '<span class="evolution-state">Найдено в вылазке</span>' : '';
      return `<li><div class="evolution-variant-grade">${variantRarityMark(variant.rarity)}${state}</div><b>${esc(variant.name)}</b><span>${esc(variant.gain)}</span><small>${esc(variant.cost)}</small></li>`;
    }).join('')}</ul></div>`;
}

function weaponCatalystText(id, campaign = Boolean(G.campaign)) {
  return weaponEvolutionParts(id, campaign).map(part => PARTS[part].name).join(' или ') + ' МК-' + ROMAN[EVO_RANK];
}

function evolutionTrialLink(id) {
  return `<a class="btn small" href="workshop.html#evolution=${esc(id)}" target="_blank" rel="noopener" data-act="openRunBlueprint"
    aria-label="Примерить · ${esc(EVOS[id].name)}">Примерить</a>`;
}

function evolutionPathButtons(paths, selected, weapon, action) {
  return `<div class="evolution-path-choices" role="group" aria-label="Ветки · ${esc(WEAPONS[weapon].name)}">${paths.map(id => {
    const definition = EVOS[id];
    return `<button type="button" class="evolution-path-choice" data-act="${action}" data-weapon="${esc(weapon)}" data-evo="${esc(id)}" aria-pressed="${selected === id}"
      style="--path-accent:${esc(definition.color)}"><img src="${SPR.icons[id]}" width="36" height="36" alt=""><span><b>${esc(definition.name)}</b><small>${esc(definition.desc)}</small></span></button>`;
  }).join('')}</div>`;
}

function evolutionTechniquesHTML({ part, branch, weapon } = {}) {
  const links = Object.values(TECHNIQUE_LINKS).filter(link => weapon ? link.weapon === weapon : !part ||
    (link.part === part && link.branch === branch) || (link.auxiliary?.part === part && link.auxiliary?.branch === branch));
  if (!links.length) return '';
  return `<div class="evolution-links"><h4>Приёмы сборок</h4><ul>${links.map(link => {
    const node = ({ part, branch }) => evolutionLinkHTML(part, evolutionBranchKey(part, branch), PARTS[part].branches[branch].name);
    const gun = WEAPONS[link.weapon];
    return `<li><b>${esc(link.name)}</b><span>${esc(link.desc)}</span><div class="evolution-family-links">
      ${node(link)} <span aria-hidden="true">+</span> ${evolutionLinkHTML(gun.part, evolutionWeaponKey(link.weapon), gun.name)}
      ${link.auxiliary ? `<span>или</span> ${node(link.auxiliary)}` : ''}</div></li>`;
  }).join('')}</ul></div>`;
}

function evolutionWeaponProgress(fitted) {
  const base = baseOf(fitted), parts = weaponEvolutionParts(base, Boolean(G.campaign));
  const limit = weaponLevelLimit(), levels = Math.max(0, limit - fitted.lvl);
  const viable = parts.filter(part => P.parts[part].rank >= EVO_RANK || !G.banished.has('part_' + part));
  const ranks = Math.max(0, EVO_RANK - Math.max(0, ...viable.map(part => P.parts[part].rank)));
  const blocked = Boolean((levels && G.banished.has(base)) || !viable.length);
  if (fitted.evo) return { status: 'Установлена', ready: true };
  if (blocked) return { status: 'Карточка заблокирована', detail: 'Нужное улучшение исключено из выбора уровня до конца вылазки.', blocked };
  if (levels || ranks) {
    const needed = [levels ? `Ур. ${fitted.lvl}/${limit}` : '', ranks ? viable.map(part => `${PARTS[part].name} МК-${ROMAN[P.parts[part].rank]}/${ROMAN[EVO_RANK]}`).join(' или ') : ''].filter(Boolean);
    return { status: levels ? needed[0] : `Нужен МК-${ROMAN[EVO_RANK]}`, detail: `${needed.join(' · ')}. Ищите недостающие повышения уровня.`, remaining: levels + ranks };
  }
  const onlyFinal = G.campaign && G.campaign.kills >= G.schedule.length - 1 &&
    !G.items.some(item => item.kind === 'bigchest') && !G.pendingChests.some(chest => chest.big);
  return { status: 'Готово к эволюции', ready: true, remaining: 0,
    detail: onlyFinal ? 'Финальный трофей применяется автоматически. Выбор ветки доступен здесь.' : G.campaign ? 'Подберите золотой контейнер босса.' : 'Откройте контейнер элиты или босса.' };
}

function evolutionRunFocusHTML() {
  const candidates = P.weapons.filter(item => !item.evo).map(item => ({ base: baseOf(item), ...evolutionWeaponProgress(item) })).filter(item => !item.blocked);
  const next = candidates.sort((a, b) => a.remaining - b.remaining)[0];
  if (!next) return '';
  const weapon = WEAPONS[next.base];
  const multiple = weaponEvolutionIds(next.base, Boolean(G.campaign)).length > 1;
  const name = multiple ? weapon.name : EVOS[weapon.evo].name;
  return `<div class="evolution-next"><span class="eyebrow">${next.ready ? 'Готовность к эволюции' : 'Ближайшая эволюция'}</span>
    <div><p><b>${esc(name)}</b><span>${esc(next.detail)}</span></p>${evolutionLinkHTML(weapon.part, evolutionWeaponKey(next.base), 'Показать', `Показать эволюцию · ${name}`)}</div></div>`;
}

function evolutionWeaponsHTML(part, live, view) {
  const weapons = WEAPON_ORDER.filter(id => WEAPONS[id].part === part);
  const limit = live ? weaponLevelLimit() : WEAPON_MAX_LEVEL;
  return `<section class="evolution-weapons" aria-label="Эволюции орудий">
    <h4>Орудия и их эволюции</h4>
    <p>Рецепт требует уровень ${limit} у орудия и указанный модуль МК-${ROMAN[EVO_RANK]} в любой его ветке. ${!live || G.campaign ? 'Эволюцию выдаёт золотой трофей босса.' : 'Эволюцию выдаёт контейнер элиты или босса.'}</p>
    ${weapons.map(id => {
      const weapon = WEAPONS[id], fitted = live ? ownedBase(id) : null;
      const paths = weaponEvolutionIds(id, !live || Boolean(G.campaign) || workshopTrialContext());
      const multiple = paths.length > 1;
      const selected = weaponEvolutionId(id, fitted?.evo ? fitted.id : fitted?.plannedEvolution);
      const known = paths.some(path => SAVE.discovered.evolutions?.[path]);
      const progress = fitted && evolutionWeaponProgress(fitted);
      const status = progress?.status || (known ? 'Известна' : '');
      const linked = LINKS.filter(link => link.a === id || link.b === id);
      return `<details class="evolution-disclosure evolution-weapon" data-weapon="${esc(id)}" ${evolutionDisclosureAttrs(view, evolutionWeaponKey(id))}>
        <summary><span class="evolution-flow"><span><img src="${SPR.icons[id]}" alt=""><b>${esc(weapon.name)}</b></span><i aria-hidden="true">→</i><span><img src="${SPR.icons[selected]}" alt=""><b>${esc(multiple && !fitted?.evo ? 'Две ветки' : EVOS[selected].name)}</b></span></span>${status ? `<span class="evolution-state${progress?.ready ? ' ready' : progress?.blocked ? ' locked' : ''}">${status}</span>` : ''}</summary>
        <div class="evolution-disclosure-body">
          ${progress?.detail ? `<p class="evolution-progress-detail">${esc(progress.detail)}</p>` : ''}
          <p>${esc(weapon.desc)}</p>
          <p>Катализатор · ${esc(weaponCatalystText(id, !live || Boolean(G.campaign)))}</p>
          <ol class="evolution-ranks">${weapon.levels.slice(0, limit - 1).map(({ d }, i) => `<li${fitted && fitted.lvl >= i + 2 ? ' class="reached"' : ''}><span class="evolution-rank">Ур. ${i + 2}</span><p>${esc(d)}</p></li>`).join('')}</ol>
          ${multiple && G.campaign && fitted && !fitted.evo ? `<section class="evolution-paths" aria-label="План эволюции">
            <h4>План эволюции</h4>${evolutionPathButtons(paths, selected, id, 'planEvolution')}<p>План можно изменить до установки из трофея.</p></section>`
            : paths.map(path => `<p class="evolution-effect"><b>${esc(EVOS[path].name)}</b> ${esc(EVOS[path].desc)} ${!live ? evolutionTrialLink(path) : ''}</p>`).join('')}
          ${linked.length ? `<div class="evolution-links"><h5>Связки</h5><ul>${linked.map(link => {
            const other = link.a === id ? link.b : link.a;
            const partner = WEAPONS[other];
            return `<li><b>${esc(link.name)}${live && ownedBase(other) ? '<span class="evolution-state ready">В сборке</span>' : ''}</b><span>${esc(link.d)}</span>${evolutionLinkHTML(partner.part, evolutionWeaponKey(other), partner.name, `Открыть орудие · ${partner.name}`)}</li>`;
          }).join('')}</ul></div>` : ''}
          ${evolutionVariantsHTML(weaponVariantGroup(id), fitted?.variant)}
          ${evolutionTechniquesHTML({ weapon: id })}
        </div></details>`;
    }).join('')}
  </section>`;
}

function evolutionPartHTML(part, live, view) {
  const module = PARTS[part], current = live ? P.parts[part] : null;
  const activeBranch = current?.branch && module.branches[current.branch];
  const future = current && (current.rank === 5 ? 'Максимальный ранг' : G.banished.has('part_' + part) ? 'Карточка модуля заблокирована до конца вылазки' :
    `Следующий ранг МК-${ROMAN[current.rank + 1]}${current.rank === 2 ? ' открывает выбор ветки' : ''}`);
  return `<section class="evolution-module" data-part-stage="${esc(part)}" style="--tree-color:${module.color}" aria-labelledby="evolution-part-heading">
    <header class="evolution-module-head"><img src="${SPR.icons['part_' + part]}" alt=""><div><h3 id="evolution-part-heading">${esc(module.name)}</h3><span>${esc(module.role)}</span></div>${current ? `<b class="evolution-state${current.rank ? ' ready' : ''}">${current.rank ? `Сейчас МК-${ROMAN[current.rank]}` : 'Штатный модуль'}</b>` : ''}</header>
    ${current ? `<p class="evolution-progress-detail">${activeBranch ? `<b>${esc(activeBranch.name)}</b> · ` : ''}${esc(future)}.</p>` : ''}
    <ol class="evolution-ranks evolution-trunk">${module.ranks.map((rank, i) => evolutionRankHTML(i + 1, rank, Boolean(current && current.rank >= i + 1))).join('')}</ol>
    <div class="evolution-fork"><h4>${activeBranch ? 'Ветки МК-III–V' : 'МК-III · выбор ветки'}</h4><div class="evolution-branches">
      ${Object.entries(activePartBranches(part, { includeArchived: live && workshopTrialContext() })).map(([id, branch]) => {
        const unlocked = partBranchUnlocked(part, id);
        const installed = current?.branch === id;
        return `<details class="evolution-disclosure evolution-branch" data-branch="${esc(id)}" style="--branch-color:${branch.color}" ${evolutionDisclosureAttrs(view, evolutionBranchKey(part, id), installed)}>
          <summary><span><b>${esc(branch.name)}</b><small>${esc(branch.tag)}</small></span>${installed ? '<span class="evolution-state ready">Установлена</span>' : !unlocked ? '<span class="evolution-state locked">Закрыта</span>' : ''}</summary>
          <div class="evolution-disclosure-body">
            ${!unlocked ? `<p class="evolution-gate">${esc(branch.unlock.text)}</p>` : ''}
            <ol class="evolution-ranks">${branch.ranks.map((rank, i) => evolutionRankHTML(i + 3, rank, Boolean(installed && current.rank >= i + 3))).join('')}</ol>
            ${evolutionVariantsHTML(partVariantGroup(part, id), installed ? current.variant : null)}
            ${evolutionTechniquesHTML({ part, branch: id })}
          </div></details>`;
      }).join('')}
    </div></div>
    ${evolutionWeaponsHTML(part, live, view)}
  </section>`;
}

function formStatText(form) {
  const statNames = { might: 'урон', maxHp: 'прочность', speed: 'скорость', armor: 'броня', cdr: 'перезарядка' };
  return Object.entries(form.st).map(([id, value]) => `${statNames[id]} ${id === 'maxHp' || id === 'armor' ? '+' + value : fmtPct(id === 'cdr' ? -value : value)}`).join(' · ');
}

function evolutionFormsHTML(live, view) {
  const ranks = live ? totalRanks() : -1;
  const next = live ? FORMS.find(form => form.at > ranks) : null;
  const eligible = live && P.form >= 2 ? workshopEligibleFamilies(P.look.parts) : [];
  const selected = live ? P.look.workshopFamily ?? eligible[0] : null;
  return `<section class="evolution-forms" aria-labelledby="evolution-forms-heading">
    <header><h3 id="evolution-forms-heading">Формы корпуса</h3><p>Форма зависит от суммы рангов пяти деталей.${live ? ` Сейчас ${ranks}/25.` : ''}</p>
    ${next ? `<p class="evolution-progress-detail">Следующая форма «${esc(next.name)}» · ${ranks}/${next.at} рангов.</p>` : ''}</header>
    <ol class="evolution-form-path">${FORMS.map((form, index) => {
      const effects = formStatText(form);
      return `<li${live && P.form === index ? ' class="reached" aria-current="step"' : ''}><span class="evolution-rank">${form.code}</span><b>${esc(form.name)}</b><span>${form.at ? `От ${form.at} рангов` : 'Старт'}</span>${effects ? `<small>${esc(effects)}</small>` : ''}</li>`;
    }).join('')}</ol>
    <section class="evolution-families" aria-label="Семейства корпуса"><h4>Семейства корпуса</h4>
      <p>На форме III сочетание двух веток МК-III открывает облик корпуса. С формы IV в паузе доступны два его варианта.</p>
      <div class="evolution-branches">${Object.entries(live && workshopTrialContext() ? WORKSHOP_FORM_CATALOG : activeFormFamilies()).map(([id, family]) => {
        const requirements = WorkshopCatalog.familyRequirements(id);
        const requirementNames = requirements.map(({ part, branch }) => PARTS[part].branches[branch].name);
        const status = eligible.includes(id) ? `<span class="evolution-state ready">${selected === id ? 'Текущее семейство' : 'Доступно в сборке'}</span>` : '';
        return `<details class="evolution-disclosure" data-family-stage="${esc(id)}" ${evolutionDisclosureAttrs(view, `family-${id}`)}><summary><b>${esc(family.name)}</b><span class="evolution-state">${esc(requirementNames.join(' + '))}</span>${status}</summary><div class="evolution-disclosure-body"><p>${esc(family.stages[0])}</p><p><b>${esc(family.pathA)}</b> · ${esc(family.stages[1])}</p><p><b>${esc(family.pathB)}</b> · ${esc(family.altStages[1])}</p><div class="evolution-family-links">${requirements.map(({ part, branch }, index) => evolutionLinkHTML(part, evolutionBranchKey(part, branch), requirementNames[index])).join('')}</div></div></details>`;
      }).join('')}</div>
    </section>
  </section>`;
}

function evolutionPanelHTML(live, view) {
  return view.part === 'forms' ? evolutionFormsHTML(live, view) : evolutionPartHTML(view.part, live, view);
}

function evoTreeHTML(live, view) {
  const entries = [...PART_ORDER, 'forms'];
  const nav = entries.map(id => {
    const part = PARTS[id];
    const label = id === 'arms' ? 'Руки' : part?.name || 'Формы';
    return `<button type="button" class="evolution-tab" data-act="inspectEvolution" data-part="${id}" aria-pressed="${id === view.part}" aria-controls="evolution-panel">
      ${part ? `<img src="${SPR.icons['part_' + id]}" alt="">` : '<span aria-hidden="true">Ω</span>'}${esc(label)}</button>`;
  }).join('');
  return `<section class="evolution-tree" data-view="${live ? 'battle' : 'codex'}" aria-labelledby="evolution-heading">
    <div class="evolution-tree-head"><h3 id="evolution-heading">Дерево развития</h3>${!live ? '<button class="btn small" data-act="openTransformationMap" type="button">Примерить в конструкторе</button>' : ''}</div>
    <div class="evolution-nav" role="group" aria-label="Раздел дерева">${nav}</div>
    ${live ? evolutionRunFocusHTML() : ''}
    ${!live || G.campaign ? campaignRarityGuideHTML(live, view) : ''}
    <div id="evolution-panel">${evolutionPanelHTML(live, view)}</div>
  </section>`;
}

/* ===== Справочник: таблица реакций и связки орудий ===== */
function comboHTML() {
  const ST = ['burn', 'chill', 'shock', 'corrode'], SN = Object.fromEntries(STATUSES.map(x => [x.id, x])), rx = (a, b) => Object.keys(REACTIONS).find(k => (REACTIONS[k].a === a && REACTIONS[k].b === b) || (REACTIONS[k].a === b && REACTIONS[k].b === a));
  const seenRx = SAVE.discovered.reactions || {}, seenL = SAVE.discovered.links || {};
  const head = '<tr><th></th>' + ST.map(s => `<th style="color:${SN[s].color}">${esc(SN[s].name)}</th>`).join('') + '</tr>';
  const rows = ST.map((a, i) => `<tr><th style="color:${SN[a].color}">${esc(SN[a].name)}</th>` + ST.map((b, j) => {
    if (i === j) return '<td class="x">—</td>';
    const k = rx(a, b), R = REACTIONS[k];
    return `<td style="--c:${R.col}" class="${seenRx[k] ? 'seen' : ''}">${esc(R.name)}</td>`;
  }).join('') + '</tr>').join('');
  const rxList = Object.keys(REACTIONS).map(k => { const R = REACTIONS[k]; return `<div class="rk" style="grid-template-columns:150px 1fr"><b style="color:${R.col}">${seenRx[k] ? '✓ ' : ''}${esc(R.name)}</b><span>${esc(R.d)}</span></div>`; }).join('');
  const links = LINKS.map(L => `<div class="lcard ${seenL[L.id] ? 'seen' : ''}" style="--c:${L.col}">
      <div class="lpair"><img src="${SPR.icons[L.a]}" alt=""><span>+</span><img src="${SPR.icons[L.b]}" alt=""></div>
      <div><div class="nm">${seenL[L.id] ? '✓ ' : ''}${esc(L.name)}</div><div class="mono lw">${esc(WEAPONS[L.a].name)} + ${esc(WEAPONS[L.b].name)}</div><div class="ds">${esc(L.d)}</div></div></div>`).join('');
  return `<p class="etree-lead">Два статуса на одной машине вызывают реакцию. Шок оставляет боссу электрическую метку для реакции. Связка орудий сохраняется после эволюции и усиливается до 8-го уровня младшего орудия в паре.</p>
    <div class="tree"><div class="tnode"><div class="h2">Таблица реакций</div><div class="rxwrap"><table class="rxgrid">${head}${rows}</table></div>${rxList}</div></div>
    <div class="h2" style="margin:18px 0 10px">Связки орудий · ${LINKS.filter(link => seenL[link.id]).length} из ${LINKS.length}</div><div class="lgrid">${links}</div>
    ${evolutionTechniquesHTML()}`;
}

function abilityTrialTarget({ focus, preset }) {
  if (focus.startsWith('slot:')) {
    const id = preset.state.slots[focus.slice(5)].id;
    return { abilityId: id, spec: WEAPONS[id], category: 'Орудие', goal: `weapon:${id}` };
  }
  const { branch } = preset.state.parts[focus], part = PARTS[focus];
  return { abilityId: `${focus}/${branch}`, spec: part.branches[branch], category: `${part.name} МК-III`, goal: `part:${focus}:${branch}` };
}

function abilityTrialActions(trial) {
  const tracked = SAVE.last.buildGoal === trial.goal;
  return `<div class="ability-trial-actions">
    <a class="btn small" href="workshop.html#trial=${esc(trial.id)}" data-act="openRunBlueprint" target="_blank" rel="noopener"
      aria-label="Примерить · ${esc(trial.title)}">Примерить</a>
    ${workshopTrialContext() ? '' : `<button class="btn small" type="button" data-act="trackCampaignBuild" data-build-goal="${esc(trial.goal)}"
      aria-pressed="${tracked}" aria-label="Цель вылазки · ${esc(trial.title)}">${tracked ? 'Отслеживается' : 'Цель вылазки'}</button>`}
  </div>`;
}

function abilityTrialsHTML(trials) {
  return `<section class="ability-section" data-ability-trials aria-labelledby="ability-trials-heading">
    <h2 class="h2" id="ability-trials-heading">Быстрые испытания</h2>
    <ul class="ability-list ability-trial-list">${trials.map(trial =>
      `<li class="ability-card" style="--ability-color:${esc(trial.spec.color)}">
        <h3>${esc(trial.title)}</h3>
        <small>${esc(trial.category)}${trial.spec.name !== trial.title ? ' · ' + esc(trial.spec.name) : ''}</small>
        ${abilityTrialActions(trial)}
      </li>`).join('')}</ul>
  </section>`;
}

function abilityCard({ id, name, desc = '', icon, color, meta, details = '', mark = '', trial }) {
  return `<li class="ability-card" data-ability="${esc(id)}"${trial ? ` data-ability-search-terms="${esc(trial.search)}"` : ''}${color ? ` style="--ability-color:${esc(color)}"` : ''}>
    <header>${icon ? `<img src="${icon}" width="28" height="28" alt="" loading="lazy">` : ''}<h3>${esc(name)}</h3>${mark}</header>
    ${desc ? `<p>${esc(desc)}</p>` : ''}${meta ? `<small>${esc(meta)}</small>` : ''}${trial ? abilityTrialActions(trial) : ''}${details}
  </li>`;
}

function abilityListHTML() {
  const trials = WORKSHOP_ABILITY_TRIALS.map(trial => ({ ...trial, ...abilityTrialTarget(trial) })).filter(trial => trial.spec);
  const trialByAbility = new Map(trials.map(trial => [trial.abilityId, trial]));
  const weapons = WEAPON_ORDER.flatMap(id => {
    const weapon = WEAPONS[id], paths = weaponEvolutionIds(id);
    const details = `<details class="ability-levels"><summary>Улучшения по уровням</summary><ol class="evolution-ranks">${weapon.levels.map(({ d }, i) =>
      `<li><span class="evolution-rank">Ур. ${i + 2}</span><p>${esc(d)}</p></li>`).join('')}</ol></details>`;
    return [abilityCard({ id, name: weapon.name, desc: weapon.desc, icon: SPR.icons[id], color: weapon.color, details, trial: trialByAbility.get(id) }),
      ...paths.map(evolution => {
        const evo = EVOS[evolution];
        const operation = evolution === weapon.evo && !weapon.campaignOnly
          ? `<small>Операции · ур. ${OPERATIONS_WEAPON_MAX_LEVEL} + ${esc(weaponCatalystText(id, false))}</small>` : '';
        return abilityCard({ id: evolution, name: evo.name, desc: evo.desc, icon: SPR.icons[evolution], color: evo.color,
          meta: `Эволюция «${weapon.name}» · Кампания, ур. ${WEAPON_MAX_LEVEL} + ${weaponCatalystText(id, true)}`,
          details: operation + evolutionTrialLink(evolution) });
      })];
  });
  const modules = PART_ORDER.flatMap(id => {
    const part = PARTS[id], icon = SPR.icons['part_' + id];
    const ranks = (list, first) => `<ol class="evolution-ranks">${list.map((rank, i) => evolutionRankHTML(first + i, rank)).join('')}</ol>`;
    return [abilityCard({ id, name: part.name, meta: part.role, icon, color: part.color, details: ranks(part.ranks, 1) }),
      ...Object.entries(activePartBranches(id)).map(([key, branch]) => abilityCard({
        id: `${id}/${key}`, name: branch.name, color: branch.color,
        meta: [part.name, branch.tag, partBranchUnlocked(id, key) ? '' : branch.unlock.text].filter(Boolean).join(' · '),
        details: ranks(branch.ranks, 3), trial: trialByAbility.get(`${id}/${key}`),
      }))];
  });
  const editions = Object.entries(MODULE_VARIANTS).flatMap(([id, group]) => group.variants.map(variant => {
    const rank = group.kind === 'weapon' ? `ур. ${group.minRank}` : `МК-${ROMAN[group.minRank]}`;
    const trophy = variant.unlock ? legendaryVariantUnlocked(variant) ? 'Трофейный чертёж открыт' : `Трофейный чертёж · ${variant.unlock.text}` : '';
    return abilityCard({ id: `${id}/${variant.id}`, name: variant.name, desc: variant.gain, mark: variantRarityMark(variant.rarity),
      color: MODULE_RARITIES[variant.rarity].color, meta: [`${group.name} · с ${rank}`, trophy].filter(Boolean).join(' · '),
      details: `<p class="ability-cost"><b>Компромисс</b> · ${esc(variant.cost)}</p>` });
  }));
  const overdrives = [
    abilityCard({ id: 'dash', name: 'Рывок', desc: 'Быстро меняет позицию и на короткое время защищает от урона. Расходует заряд.',
      meta: 'Пробел или кнопка «Рывок»' }),
    abilityCard({ id: 'overdrive', name: 'Овердрайв', desc: 'При полном заряде усиливает урон в полтора раза, вдвое ускоряет перезарядку и защищает от урона. Каждый робот добавляет свой эффект.',
      meta: 'E или кнопка «Овердрайв»' }),
    ...ROBOTS.map(robot => abilityCard({ id: robot.od.id, name: robot.od.name, desc: robot.od.d,
      color: robot.pal.a, meta: [robot.name, robotUnlocked(robot) ? '' : robot.unlock.text].filter(Boolean).join(' · '),
      details: `<p>${esc(robot.desc)}</p>` })),
  ];
  const effects = [
    ...LINKS.map(link => abilityCard({ id: link.id, name: link.name, desc: link.d, color: link.col,
      meta: `${WEAPONS[link.a].name} + ${WEAPONS[link.b].name}` })),
    ...Object.entries(TECHNIQUE_LINKS).map(([id, link]) => {
      const alternative = link.auxiliary && PARTS[link.auxiliary.part].branches[link.auxiliary.branch].name;
      const partner = WEAPONS[link.weapon].name;
      return abilityCard({ id, name: link.name, desc: link.desc, color: link.color,
        meta: `Приём · ${PARTS[link.part].branches[link.branch].name} + ${alternative ? '(' + partner + ' или ' + alternative + ')' : partner}` });
    }),
    ...Object.entries(REACTIONS).map(([id, reaction]) => abilityCard({ id, name: reaction.name, desc: reaction.d, color: reaction.col, meta: 'Реакция' })),
    ...STATUSES.map(status => abilityCard({ id: status.id, name: status.name, desc: status.d, color: status.color, meta: 'Статус' })),
  ];
  const progression = [
    ...CAMPAIGN_PROTOCOLS.map(option => abilityCard({
      id: 'protocol-' + option.id, name: option.name, desc: option.effect,
      meta: campaignProtocolUnlocked(option) ? 'Тактический протокол · открыт' : 'Тактический протокол · ' + option.requirement,
    })),
    ...FORMS.map(form => abilityCard({ id: `form-${form.code}`, name: form.name, desc: formStatText(form),
      meta: form.at ? `Форма ${form.code} · от ${form.at} рангов деталей` : `Форма ${form.code} · стартовая` })),
    ...UPGRADES.map(upgrade => abilityCard({ id: `upgrade-${upgrade.id}`, name: upgrade.name, desc: upgrade.d,
      meta: `Мастерская · ступеней ${upgrade.max}` })),
    ...FILLERS.map(option => abilityCard({ id: option.id, name: option.name, desc: option.d, icon: SPR.icons[option.id],
      color: option.color, meta: 'Карточка уровня · когда основных улучшений осталось мало' })),
  ];
  const groups = [
    ['weapons', 'Орудия и эволюции', weapons], ['modules', 'Модули и ветки', modules],
    ['editions', 'Исполнения', editions], ['overdrive', 'Рывок и овердрайв', overdrives],
    ['effects', 'Связки и реакции', effects], ['progression', 'Формы и улучшения', progression],
  ];
  return `<header class="ability-header">
    <div class="topbar"><button class="btn small" data-act="open" data-scr="title" data-autofocus>← Назад</button><h1 class="h1" id="abilities-heading">Все способности</h1></div>
    <div class="ability-toolbar">
      <input type="search" data-ability-search aria-label="Поиск по способностям" placeholder="Найти способность" autocomplete="off">
      <output class="ability-result" data-ability-result aria-live="polite">Всего ${groups.reduce((sum, [, , list]) => sum + list.length, 0)}</output>
    </div>
  </header>
  ${abilityTrialsHTML(trials)}
  <nav class="ability-nav" aria-label="Разделы способностей">${groups.map(([id, title]) =>
    `<button class="evolution-link" type="button" data-act="jumpAbilityGroup" data-id="${id}">${title}</button>`).join('')}</nav>
  <p class="lead" data-ability-empty hidden>По этому запросу ничего не найдено.</p>
  ${groups.map(([id, title, list]) => `<section class="ability-section" data-ability-group="${id}" aria-labelledby="abilities-${id}">
    <h2 class="h2" id="abilities-${id}" tabindex="-1">${title}</h2><ul class="ability-list">${list.join('')}</ul>
  </section>`).join('')}`;
}

const UI = {
  modal: null, screen: null, previews: [], hud: {}, sig: '', lastSec: -1, toastQ: [], toastT: 0, sel: { robot: 'iskra', sector: 'rust' },
  luChoices: null, banishMode: false, codexTab: 'weapons', pauseTab: 'build', confirmReset: false, confirmQuit: false, chestRes: null, chestTimer: null, hintT: 0,
  codexEvolution: { part: PART_ORDER[0], nodes: new Map() }, battleEvolution: { part: PART_ORDER[0], nodes: new Map() },

  init() {
    this.root = $('#ui');
    this.root.addEventListener('click', e => {
      const b = e.target.closest('[data-act]');
      if (!b || b.disabled) return;
      AUDIO.init();
      const fn = this.act[b.dataset.act];
      if (fn) { AUDIO.sfx('ui'); fn.call(this, b, e); }
    });
    this.root.addEventListener('input', e => {
      const t = e.target;
      if (t.dataset.set) this.setVal(t.dataset.set, parseFloat(t.value));
      if (t.matches('[data-ability-search]')) this.filterAbilities(t);
    });
    this.root.addEventListener('change', e => {
      if (e.target.matches('select[data-build-goal]')) this.pickBuildGoal(e.target);
      if (e.target.id === 'campaign-protocol-select') this.pickCampaignProtocol(e.target);
    });
    this.buildHud();
    const L = SAVE.last || {};
    this.sel.robot = L.robot || 'iskra';
    this.sel.sector = campaignFurthestSector();
    if (!ROBOTS.find(r => r.id === this.sel.robot && robotUnlocked(r))) this.sel.robot = 'iskra';
  },

  /* ---------- общие ---------- */
  rememberEvolution() {
    const tree = this.root.querySelector('.evolution-tree');
    if (!tree) return;
    const view = tree.dataset.view === 'battle' ? this.battleEvolution : this.codexEvolution;
    for (const detail of tree.querySelectorAll('details[data-evolution-node]')) view.nodes.set(detail.dataset.evolutionNode, detail.open);
  },
  filterAbilities(input) {
    const normalize = s => s.toLocaleLowerCase('ru').replace(/ё/g, 'е');
    const query = normalize(input.value).trim().split(/\s+/).filter(Boolean);
    let count = 0;
    for (const group of this.root.querySelectorAll('[data-ability-group]')) {
      let matches = 0;
      const title = normalize(group.firstElementChild.textContent);
      for (const card of group.querySelectorAll('[data-ability]')) {
        const content = `${title} ${normalize(card.textContent + ' ' + (card.dataset.abilitySearchTerms || ''))}`;
        const visible = query.every(word => content.includes(word));
        card.hidden = !visible;
        if (visible) matches++;
      }
      group.hidden = matches === 0;
      this.root.querySelector(`[data-act="jumpAbilityGroup"][data-id="${group.dataset.abilityGroup}"]`).hidden = group.hidden;
      count += matches;
    }
    this.root.querySelector('[data-ability-result]').textContent = `${query.length ? 'Найдено' : 'Всего'} ${count}`;
    this.root.querySelector('[data-ability-trials]').hidden = query.length > 0;
    this.root.querySelector('[data-ability-empty]').hidden = count > 0;
  },
  open(id) {
    this.rememberEvolution();
    this.previews = [];
    this.screen = id;
    this.modal = null;
    this.root.innerHTML = this.render[id].call(this);
    this.afterRender(id);
    this.focusFirst();
  },
  openModal(id, html) {
    this.rememberEvolution();
    this.modal = id;
    this.previews = [];
    this.root.innerHTML = html;
    this.afterRender(id);
    this.focusFirst();
  },
  closeModal() { this.rememberEvolution(); this.modal = null; this.root.innerHTML = ''; this.previews = []; },
  afterRender(id) {
    for (const cv of this.root.querySelectorAll('canvas[data-robot]')) {
      const r = ROBOTS.find(x => x.id === cv.dataset.robot);
      this.previews.push({ cv, look: makeLook(r, startPartsFor(r), 0, 0), anim: true, zoom: 1.05 });
    }
  },
  focusables() {
    const scope = this.root;
    return Array.from(scope.querySelectorAll(`button:not([disabled]), input, ${MENU_SELECTS}, a.btn[href], summary`)).filter(b => b.offsetParent !== null);
  },
  focusFirst() {
    if (INPUT.touchSeen) return;
    const f = this.root.querySelector('[data-autofocus]') || this.root.querySelector('.btn.primary') || this.focusables()[0];
    if (f) setTimeout(() => {
      if (!f.isConnected || this.root.contains(document.activeElement)) return;
      f.focus({ preventScroll: true });
    }, 30);
  },
  nav(dir) {
    const list = this.focusables();
    if (!list.length) return;
    let i = list.indexOf(document.activeElement);
    if (i < 0) { list[0].focus(); return; }
    if (list[i].matches(MENU_SELECTS) && (dir === 'left' || dir === 'right')) {
      this.cycleMenuSelect(list[i], dir === 'right' ? 1 : -1);
      return;
    }
    const cur = list[i].getBoundingClientRect(), cx = cur.left + cur.width / 2, cy = cur.top + cur.height / 2;
    let best = null, bd = 1e9;
    for (const el of list) {
      if (el === list[i]) continue;
      const r = el.getBoundingClientRect(), x = r.left + r.width / 2, y = r.top + r.height / 2, dx = x - cx, dy = y - cy;
      const ok = dir === 'left' ? dx < -4 : dir === 'right' ? dx > 4 : dir === 'up' ? dy < -4 : dy > 4;
      if (!ok) continue;
      const d = (dir === 'left' || dir === 'right') ? Math.abs(dx) + Math.abs(dy) * 2.5 : Math.abs(dy) + Math.abs(dx) * 2.5;
      if (d < bd) { bd = d; best = el; }
    }
    if (!best) best = list[(i + (dir === 'up' || dir === 'left' ? -1 : 1) + list.length) % list.length];
    best.focus();
    AUDIO.sfx('card');
  },
  activate() {
    const a = document.activeElement;
    if (!a || !this.root.contains(a)) return;
    if (a.matches(MENU_SELECTS)) this.cycleMenuSelect(a, 1);
    else a.click();
  },
  back() {
    if (this.modal === 'pause') return this.act.resume.call(this);
    if (this.modal === 'operation-result') return this.act.toOperations.call(this);
    if (this.modal === 'over' && G.campaign) return this.act.toHangar.call(this);
    if (this.modal === 'branch') return this.act.branchBack.call(this);
    if (this.modal) return;
    if (this.screen === 'operations') return this.open(this.operationsBack || 'title');
    if (this.screen && this.screen !== 'title' && G.state !== 'play') this.open('title');
  },
  key(e) {
    const k = e.code;
    if (G.state === 'play' && !this.modal) return false;
    if (e.target?.matches?.(MENU_SELECTS)) return false;
    if (e.target?.matches?.('[data-ability-search]') && (k !== 'Escape' || e.target.value)) return false;
    if (k === 'ArrowUp' || k === 'ArrowDown' || k === 'ArrowLeft' || k === 'ArrowRight') { this.nav(k.replace('Arrow', '').toLowerCase()); return true; }
    if (k === 'Escape' || k === 'KeyP') {
      if (this.modal === 'branch' || this.modal === 'operation-result') { this.back(); return true; }
      if (this.modal === 'pause') { this.act.resume.call(this); return true; }
      if (!this.modal && G.state !== 'play') { this.back(); return true; }
      return false;
    }
    if (this.modal === 'levelup') {
      const n = parseInt(k.replace('Digit', '').replace('Numpad', ''), 10);
      if (n >= 1 && n <= 4) { const b = this.root.querySelector('.card[data-i="' + (n - 1) + '"]'); if (b) b.click(); return true; }
      if (k === 'KeyR') { const b = this.root.querySelector('[data-act="reroll"]'); if (b && !b.disabled) b.click(); return true; }
      if (k === 'KeyB') { const b = this.root.querySelector('[data-act="banish"]'); if (b && !b.disabled) b.click(); return true; }
    }
    if (this.modal === 'branch') {
      if (k === 'Digit1' || k === 'KeyA') { const b = this.root.querySelector('.bcard[data-b="A"]'); if (b) b.click(); return true; }
      const index = Number(k.replace(/^(Digit|Numpad)/, '')) - 1;
      const button = this.root.querySelectorAll('.bcard')[index];
      if (button) { if (!button.disabled) button.click(); return true; }
    }
    if (this.modal === 'chest' && (k === 'Space' || k === 'Enter') && this.chestTimer) { this.revealChest(); return true; }
    return false;
  },
  touchMode(on) { document.body.classList.toggle('touch', on); const t = $('#touchbtns'); if (t) t.hidden = !on; },

  /* ---------- экраны меню ---------- */
  render: {
    title() {
      const achievements = visibleAchievements(), ach = achievements.filter(a => SAVE.ach[a.id]).length;
      const evo = discoveredEvolutionCount();
      const bought = UPGRADES.reduce((s, u) => s + (SAVE.upg[u.id] || 0), 0), maxU = UPGRADES.reduce((s, u) => s + u.max, 0);
      const r = ROBOTS[MENU.robotIdx % ROBOTS.length];
      return `<section class="screen menu" id="scr-title"><div class="title-grid"><div class="title-block">
        <h1 class="logo"><span class="pre">ПРОТОКОЛ</span><span class="name">ИСКРА</span></h1>
        <p class="lead">Пять карт Роя. Выберите стартового робота и собирайте его в бою. Победите пять боссов одной вылазкой, чтобы открыть следующую карту.</p>
        <div class="menu-list">
          ${workshopTrialContext() ? '' : '<button class="btn primary" data-act="open" data-scr="hangar" data-autofocus>В бой <span class="n">кампания</span></button>'}
          ${workshopTrialContext() ? '' : '<button class="btn" data-act="openOperations">Операции <span class="n">6–8 мин</span></button>'}
          <button class="btn" data-act="open" data-scr="abilities">Все способности</button>
          <a class="btn" href="workshop.html">Открыть конструктор <span class="n">испытания</span></a>
          <button class="btn" data-act="open" data-scr="workshop">Мастерская <span class="n">${bought}/${maxU}</span></button>
          <button class="btn" data-act="open" data-scr="codex">Справочник <span class="n">эволюций ${evo}/${Object.keys(EVOS).length}</span></button>
          <button class="btn" data-act="open" data-scr="ach">Достижения <span class="n">${ach}/${achievements.length}</span></button>
          <button class="btn" data-act="open" data-scr="settings">Настройки <span class="n">звук · графика</span></button>
        </div>
        <div class="row"><span class="scrap"><i></i>${fmtInt(SAVE.scrap)} лома</span></div>
        <div class="stampbox" aria-label="Паспорт изделия">
          <div>Изделие<b>${esc(r.name)}</b></div><div>Лит.<b>О${MENU.robotIdx % ROBOTS.length + 1}</b></div><div>Масса<b>${r.mass} кг</b></div><div>Масштаб<b>1:10</b></div>
          <div>Разраб.<b>КБ «Рассвет»</b></div><div>Т. контр.<b>ОТК</b></div><div>Лист<b>${MENU.robotIdx % ROBOTS.length + 1}</b></div><div>Листов<b>${ROBOTS.length}</b></div>
        </div>
      </div></div></section>`;
    },
    hangar() {
      if (!workshopTrialContext()) syncCampaignUnlocks();
      const robot = ROBOTS.find(item => item.id === this.sel.robot && robotUnlocked(item)) || ROBOTS[0];
      const sector = campaignSector(campaignSectorUnlocked(this.sel.sector) ? this.sel.sector : campaignFurthestSector());
      this.sel.robot = robot.id;
      this.sel.sector = sector.id;
      const schedule = campaignBossSchedule(sector.id);
      const maps = CAMPAIGN_SECTORS.map((id, index) => {
        const map = campaignSector(id);
        const unlocked = campaignSectorUnlocked(id), best = campaignBest(id);
        return `<li><button class="campaign-map${id === sector.id ? ' sel' : ''}" data-act="pickSector" data-id="${esc(id)}"
          aria-pressed="${id === sector.id}" ${id === sector.id ? 'data-autofocus' : ''} ${unlocked ? '' : `disabled title="${esc(campaignGateText(id))}"`}
          style="--map-accent:${esc(map.pal.a)};--map-ground:${esc(map.pal.ground2)}">
          <span class="campaign-map-order" aria-label="Карта ${index + 1}">${index + 1}</span>
          <b>${esc(map.name)}</b>
          <span class="campaign-map-status">${best}/5${unlocked ? best === 5 ? ' · Пройдена' : '' : ' · Закрыта'}</span>
        </button></li>`;
      }).join('');
      const lockedMap = CAMPAIGN_SECTORS.find(id => !campaignSectorUnlocked(id));
      const clearedMaps = CAMPAIGN_SECTORS.filter(id => campaignBest(id) >= 5).length;
      const robots = ROBOTS.map(item => {
        const unlocked = robotUnlocked(item);
        return `<button class="rcard${item.id === robot.id ? ' sel' : ''}${unlocked ? '' : ' locked'}" data-act="pickRobot" data-id="${esc(item.id)}"
          aria-label="${esc(item.name)}" aria-pressed="${item.id === robot.id}" ${unlocked ? '' : `disabled aria-describedby="lock-${esc(item.id)}"`}>
          <canvas width="250" height="200" data-robot="${esc(item.id)}" aria-hidden="true"></canvas>
          ${unlocked ? '' : `<span class="lock" id="lock-${esc(item.id)}">${esc(item.unlock.text)}</span>`}
          <span class="meta"><span class="nm">${esc(item.name)}</span><span class="rl">${esc(item.role)}</span></span>
        </button>`;
      }).join('');
      const weapon = robot.weapon && WEAPONS[robot.weapon];
      const foeNames = campaignSectorEnemies(sector.id).map(id => ENEMIES[id]?.name).filter(Boolean);
      const route = sectorRouteBriefing({ ...sector, unlock: null });
      const lastRun = workshopTrialContext() ? null : SAVE.lastRunBuild;
      const lastBlueprintLink = lastRun?.blueprint?.parts && lastRun.blueprint.slots
        ? `<a class="btn small" href="${esc(workshopBlueprintHref(workshopNormalize(lastRun.blueprint), lastRun.sector))}" data-act="openRunBlueprint" target="_blank" rel="noopener">Робот из последней вылазки</a>` : '';
      return `<section class="screen menu solid" id="scr-hangar"><div class="wrap campaign-wrap">
        <div class="topbar campaign-topbar"><button class="btn small" data-act="open" data-scr="title">← Назад</button><h2 class="h1">Кампания</h2><span class="spacer"></span><span class="campaign-total">Пройдено ${clearedMaps}/${CAMPAIGN_SECTORS.length} карт</span></div>
        <section class="campaign-route" aria-label="Карты кампании">
          <ol class="campaign-track">${maps}</ol>
          <p class="campaign-record-note">Счёт на карте — лучший за одну вылазку.</p>
          ${lockedMap ? `<p class="campaign-lock-note">${esc(campaignGateText(lockedMap))}</p>` : ''}
        </section>
        <section class="campaign-brief" style="--map-accent:${esc(sector.pal.a)};--map-ground:${esc(sector.pal.ground2)}" aria-labelledby="campaign-sector-title">
          <div class="campaign-sector-info">
            <h3 class="h2" id="campaign-sector-title">${esc(sector.name)}</h3>
            <p class="campaign-sector-desc">${esc(sector.desc)}</p>
            ${foeNames.length ? `<p class="campaign-foes"><b>Враги</b><span>${esc(foeNames.join(' · '))}</span></p>` : ''}
            ${route ? `<details class="campaign-route-detail"><summary>Маршруты и тайник</summary>${route}</details>` : ''}
          </div>
          <div class="campaign-boss-sheet"><h4 class="eyebrow">Пять боссов</h4>${campaignBossList(schedule)}</div>
        </section>
        <section class="campaign-robot-select" aria-labelledby="campaign-robot-heading">
          <h3 class="h2" id="campaign-robot-heading">Стартовый робот</h3>
          <p class="lead">Сборка складывается из улучшений по ходу боя.</p>
          <div class="hangar-grid">
            <div class="robots">${robots}</div>
            <div class="campaign-launch-panel">
              <div><h4 class="h2">${esc(robot.name)} <span>· ${esc(robot.role)}</span></h4><p class="lead">${esc(robot.desc)}</p></div>
              <div class="row campaign-starter">${weapon ? `<img src="${SPR.icons[robot.weapon]}" width="40" height="40" alt="">` : ''}<span><span class="eyebrow">Стартовое орудие</span><b>${weapon ? esc(weapon.name) : 'Случайное'}</b></span></div>
              <p class="campaign-innate"><b>Овердрайв · ${esc(robot.od.name)}</b><span>${esc(robot.od.d)}</span></p>
              ${campaignProtocolPicker()}
              ${campaignMasteryLine(sector.id, robot.id)}
              <details class="evolution-disclosure" ${this.sel.buildGoal ? 'open' : ''}><summary>Цель сборки</summary>${buildGoalPicker(this.sel.buildGoal, 'hangar')}</details>
              <button class="btn primary campaign-launch" data-act="launch">В бой · ${esc(robot.name)} ▸</button>
            </div>
          </div>
        </section>
        <div class="row"><a class="btn small" href="workshop.html">Открыть конструктор</a>${lastBlueprintLink}</div>
      </div></section>`;
    },
    operations() {
      const cards = OPERATION_MISSIONS.map(mission => {
        const { id, name, summary, duration } = mission;
        const sector = SECTORS.find(s => s.id === mission.sector);
        const ready = operationUnlocked(mission), record = operationRecord(id);
        const unlock = !SAVE.ach.first ? 'Завершите первую обычную вылазку' : sector.unlock?.text;
        const titleId = 'operation-title-' + id;
        return `<article class="operation-card${ready ? '' : ' locked'}" data-operation="${id}" aria-labelledby="${titleId}">
          <div class="operation-card-field"><span>${esc(sector.name)}</span><b>${duration / 60} мин</b></div>
          <h3 class="h2" id="${titleId}">${esc(name)}</h3>
          <p>${esc(summary)}</p>
          ${operationRecordHTML(mission, record)}
          <div class="operation-card-foot"><span class="operation-reward">${record.clears ? 'Награда получена' : `${OPERATION_REWARD} лома за первое выполнение`}</span>
            ${ready ? `<button class="btn primary" data-act="launchOperation" data-id="${id}" aria-label="Запустить «${esc(name)}»">Запустить</button>` : `<span class="operation-gate" id="operation-gate-${id}">${esc(unlock || 'Закрыто')}</span><button class="btn" type="button" data-act="launchOperation" data-id="${id}" aria-describedby="operation-gate-${id}" disabled>Закрыто</button>`}</div>
        </article>`;
      }).join('');
      return `<section class="screen menu solid" id="scr-operations" aria-labelledby="operations-title"><div class="wrap">
        <div class="topbar"><button class="btn small" data-act="backFromOperations" data-autofocus>← Назад</button><h2 class="h1" id="operations-title">Операции</h2></div>
        <p class="lead">Короткие задания на стандартной «Искре». Опыт ×${String(OPERATION_XP).replace('.', ',')}. У каждой операции свой рекорд.</p>
        <div class="operations-grid">${cards}</div>
      </div></section>`;
    },
    workshop() {
      const cards = UPGRADES.map(u => {
        const r = SAVE.upg[u.id] || 0, cost = upgradeCost(u, r), max = r >= u.max;
        return `<div class="ucard"><div class="row" style="justify-content:space-between"><span class="nm">${esc(u.name)}</span>${pips(r, u.max)}</div>
          <span class="ds">${esc(u.d)} за ранг</span>
          <button class="btn small ${max ? '' : 'gold'}" data-act="buy" data-id="${u.id}" ${max || SAVE.scrap < cost ? 'disabled' : ''}>${max ? 'Максимум' : 'Купить · ' + fmtInt(cost)}</button></div>`;
      }).join('');
      const spent = UPGRADES.reduce((s, u) => { let t = 0; for (let i = 0; i < (SAVE.upg[u.id] || 0); i++) t += upgradeCost(u, i); return s + t; }, 0);
      return `<section class="screen menu solid" id="scr-workshop"><div class="wrap">
        <div class="topbar"><button class="btn small" data-act="open" data-scr="title">← Назад</button><div><div class="eyebrow">Мастерская</div><h2 class="h1">Постоянные улучшения</h2></div><span class="spacer"></span><span class="scrap"><i></i>${fmtInt(SAVE.scrap)}</span></div>
        <p class="lead">Лом из забегов превращается в постоянные улучшения всех роботов. Цена растёт с каждым рангом.</p>
        <div class="upgrades">${cards}</div>
        <div class="row">${this.confirmReset ? `<div class="confirm"><span>Вернуть ${fmtInt(spent)} лома и сбросить все улучшения?</span><div class="row"><button class="btn small warn" data-act="refund">Да, вернуть</button><button class="btn small" data-act="refundNo">Отмена</button></div></div>` : `<button class="btn small" data-act="refundAsk" ${spent ? '' : 'disabled'}>Вернуть весь лом</button>`}</div>
      </div></section>`;
    },
    abilities() {
      return `<section class="screen menu solid" id="scr-abilities" aria-labelledby="abilities-heading"><div class="wrap ability-wrap">
        ${abilityListHTML()}
      </div></section>`;
    },
    codex() {
      const tabs = [['weapons', 'Орудия'], ['tree', 'Эволюции'], ['combo', 'Связки'], ['parts', 'Модули'], ['enemies', 'Враги'], ['world', 'Локации'], ['mech', 'Механики']];
      const collectionVisible = !workshopTrialContext();
      if (collectionVisible) tabs.splice(4, 0, ['variants', 'Исполнения']);
      const selectedTab = !collectionVisible && this.codexTab === 'variants' ? 'parts' : this.codexTab;
      let body = '';
      if (selectedTab === 'weapons') {
        body = '<div class="clist">' + WEAPON_ORDER.map(id => {
          const w = WEAPONS[id], paths = weaponEvolutionIds(id), known = paths.some(path => SAVE.discovered.evolutions[path]);
          return `<div class="crow"><img src="${SPR.icons[id]}" alt=""><div><div class="nm">${esc(w.name)} <span class="mono" style="font-size:11px;color:var(--dim)">${wcode(id)}</span></div><div class="ds">${esc(w.desc)}</div></div>
            <div class="evo"><img src="${SPR.icons[w.evo]}" alt="" style="${known ? '' : 'filter:brightness(0) opacity(.5)'}"><div><div class="nm" style="font-size:14px">${paths.map(path => esc(EVOS[path].name)).join(' / ')}</div><div class="req">ур. ${WEAPON_MAX_LEVEL} + ${esc(weaponCatalystText(id, true))}</div>${known && paths.length === 1 ? `<div class="ds">${esc(EVOS[paths[0]].desc)}</div>` : ''}${evolutionLinkHTML(w.part, evolutionWeaponKey(id), 'Показать развитие', `Показать развитие · ${w.name}`)}</div></div></div>`;
        }).join('') + '</div>';
      } else if (selectedTab === 'parts') {
        body = `<div class="evolution-index">${PART_ORDER.map(id => {
          const part = PARTS[id];
          return `<article class="tnode"><header class="evolution-module-head"><img src="${SPR.icons['part_' + id]}" alt=""><div><h3>${esc(part.name)}</h3><span>${esc(part.role)}</span></div></header>
            <p>${Object.values(activePartBranches(id)).map(branch => esc(branch.name)).join(' · ')}</p>
            <button type="button" class="btn small" data-act="inspectEvolution" data-part="${id}">Смотреть ранги и ветки</button></article>`;
        }).join('')}<article class="tnode"><h3 class="h2">Формы корпуса</h3><p>Пять форм и семейства для сочетаний веток.</p><button type="button" class="btn small" data-act="inspectEvolution" data-part="forms">Смотреть формы</button></article></div>`;
      } else if (selectedTab === 'variants') {
        body = variantCodexHTML();
      } else if (selectedTab === 'enemies') {
        body = '<div class="clist">' + ENEMY_CODEX.map(id => {
          const T = ENEMIES[id], known = SAVE.discovered.enemies[id];
          return `<div class="crow"><canvas width="104" height="104" data-enemy="${id}" style="${known ? '' : 'filter:brightness(0) opacity(.5)'}"></canvas><div><div class="nm">${known ? esc(T.name) : '???'}</div><div class="ds">${known ? esc(T.d) : 'Ещё не встречен'}</div></div><div class="ds mono" style="font-size:11px">${known ? 'прочность ' + T.hp + ' · скорость ' + T.spd : ''}</div></div>`;
        }).join('') + Object.keys(VARIANTS).map((v, k) => {
          // цветные варианты: цвет рёбер — поведение
          const V = VARIANTS[v], known = (SAVE.discovered.variants || {})[v], tid = VAR_TYPES[[1, 0, 1, 3, 4][k] || 0];
          return `<div class="crow"><canvas width="104" height="104" data-enemy="${tid}~${v}" style="${known ? '' : 'filter:brightness(0) opacity(.5)'}"></canvas><div><div class="nm" style="color:${known ? V.col : 'inherit'}">${known ? esc(V.name) + ' вариант' : '???'}</div><div class="ds">${known ? esc(V.d) : 'Цветной вариант машины Роя — ещё не встречен'}</div></div><div class="ds mono" style="font-size:11px">${known ? 'любые обычные машины · опыт ×1,6' : ''}</div></div>`;
        }).join('') + Object.keys(BOSSES).map(id => {
          const B = BOSSES[id], known = SAVE.discovered.enemies['boss_' + id];
          return `<div class="crow"><canvas width="104" height="104" data-boss="${id}" style="${known ? '' : 'filter:brightness(0) opacity(.5)'}"></canvas><div><div class="nm" style="color:${known ? B.color : 'inherit'}">${known ? esc(B.name) : '???'}</div><div class="ds">${known ? esc(B.title) + '. ' + esc(B.d) : 'Босс сектора'}</div></div><div class="ds mono" style="font-size:11px">${CAMPAIGN_SECTORS.flatMap((sector, i) => campaignBossSchedule(sector).filter(b => b.id === id).map(b => `Карта ${i + 1} · ${fmtTime(b.t)}`)).join('<br>')}</div></div>`;
        }).join('') + '</div>';
      } else if (selectedTab === 'tree') {
        body = evoTreeHTML(false, this.codexEvolution);
      } else if (selectedTab === 'combo') {
        body = comboHTML();
      } else if (selectedTab === 'world') {
        const campaignMaps = CAMPAIGN_SECTORS.map(id => campaignLocationHTML(campaignSector(id), true)).join('');
        const extraArenas = SECTORS.filter(sc => !CAMPAIGN_SECTORS.includes(sc.id)).map(sc => campaignLocationHTML(sc, false)).join('');
        body = `<section aria-labelledby="codex-campaign-maps"><h3 id="codex-campaign-maps" class="h2">Карты кампании</h3><div class="tree">${campaignMaps}</div></section>
          <section aria-labelledby="codex-extra-arenas"><h3 id="codex-extra-arenas" class="h2">Дополнительные полигоны конструктора</h3><div class="tree">${extraArenas}</div></section>
          <div class="tnode"><div class="h2">Ретрансляторы Роя</div>
            <p class="lead">Рой ставит мачту вне боя с боссом. Значок показывает награду заранее. Удерживайте круг ${String(RELAY.cap).replace('.', ',')} с, пока подходят машины. Захват притянет кристаллы опыта вокруг мачты.</p>
            <ul class="relay-reward-guide">${Object.values(RELAY_REW).map(reward => `<li style="--relay-color:${esc(reward.color)}">${relayRewardIcon(reward)}<div><b>${esc(reward.name)}</b><span>${esc(reward.d)}</span></div></li>`).join('')}</ul></div>`;
      } else {
        body = `<div class="tree">
          <div class="tnode"><div class="h2">Статусы</div>${STATUSES.map(s => `<div class="rk"><b style="color:${s.color}">${esc(s.name)}</b><span>${esc(s.d)}</span></div>`).join('')}</div>
          <div class="tnode"><div class="h2">Реакции</div>${COMBOS.map(s => `<div class="rk" style="grid-template-columns:150px 1fr"><b style="color:${s.col}">${esc(s.name)}</b><span>${esc(s.d)}</span></div>`).join('')}<span class="ds" style="font-size:12px;color:var(--dim)">Таблица реакций и связки орудий — во вкладке «Связки».</span></div>
          <div class="tnode"><div class="h2">Советы</div>${TIPS.map(t => `<span class="ds" style="font-size:13px;color:var(--sub)">— ${esc(t)}</span>`).join('')}</div>
          <div class="tnode"><div class="h2">Расписание кампании</div>${CAMPAIGN_SECTORS.map((id, i) => `<div class="rk"><b>Карта ${i + 1}</b><span>${campaignBossSchedule(id).map(b => fmtTime(b.t) + ' ' + esc(b.name || BOSSES[b.id].name)).join(' · ')}</span></div>`).join('')}<span class="ds">Время обозначает самое раннее появление. Следующий босс выходит после победы над предыдущим.</span></div>
        </div>`;
      }
      return `<section class="screen menu solid" id="scr-codex"><div class="wrap">
        <div class="topbar"><button class="btn small" data-act="open" data-scr="title">← Назад</button><div><div class="eyebrow">Справочник</div><h2 class="h1">Техническая документация</h2></div></div>
        <div class="tabs" role="group" aria-label="Разделы справочника">${tabs.map(([id, label]) => `<button class="tab ${selectedTab === id ? 'on' : ''}" data-act="tab" data-id="${id}" aria-pressed="${selectedTab === id}">${label}</button>`).join('')}</div>
        ${body}</div></section>`;
    },
    ach() {
      const achievements = visibleAchievements();
      return `<section class="screen menu solid" id="scr-ach"><div class="wrap">
        <div class="topbar"><button class="btn small" data-act="open" data-scr="title">← Назад</button><div><div class="eyebrow">Достижения</div><h2 class="h1">${achievements.filter(a => SAVE.ach[a.id]).length} из ${achievements.length}</h2></div></div>
        <div class="ach-list">${achievements.map(a => `<div class="ach ${SAVE.ach[a.id] ? 'on' : ''}"><span class="nm">${SAVE.ach[a.id] ? '✓ ' : ''}${esc(a.name)}</span><span class="ds">${esc(a.d)}</span><span class="rw">${esc([a.r ? '+' + a.r + ' лома' : '', achievementUnlockText(a)].filter(Boolean).join(' · '))}</span></div>`).join('')}</div>
      </div></section>`;
    },
    settings() {
      const S = SAVE.settings;
      return `<section class="screen menu solid" id="scr-settings"><div class="wrap">
        <div class="topbar"><button class="btn small" data-act="${G.state === 'pause' ? 'backToPause' : 'open'}" data-scr="title">← Назад</button><div><div class="eyebrow">Настройки</div><h2 class="h1">Конфигурация</h2></div></div>
        <div class="set-list">
          <div class="set-row"><label for="set-music">Музыка</label><input id="set-music" type="range" min="0" max="1" step="0.05" value="${S.music}" data-set="music"></div>
          <div class="set-row"><label for="set-sfx">Эффекты</label><input id="set-sfx" type="range" min="0" max="1" step="0.05" value="${S.sfx}" data-set="sfx"></div>
          <div class="set-row"><span>Цифры урона</span><button class="btn small" data-act="toggle" data-k="dmg">${S.dmg ? 'Вкл' : 'Выкл'}</button></div>
          <div class="set-row"><span id="game-motion-label">Движение и вспышки</span><span class="seg" role="group" aria-labelledby="game-motion-label">${[['system','Как в системе'], ['reduce','Меньше'], ['full','Обычные']].map(([id,name]) => `<button class="${S.motion === id ? 'on' : ''}" aria-pressed="${S.motion === id}" data-act="motion" data-mode="${id}">${name}</button>`).join('')}</span></div>
          <div class="set-row"><span>Тряска экрана</span><button class="btn small" data-act="toggle" data-k="shake" ${reduceGameMotion() ? 'disabled' : ''}>${S.shake && !reduceGameMotion() ? 'Вкл' : 'Выкл'}</button></div>
          <div class="set-row"><span>Камера</span><span class="seg">${[['front', 'Во весь рост'], ['top', 'Сверху']].map(v => `<button class="${(S.view || 'front') === v[0] ? 'on' : ''}" data-act="view" data-v="${v[0]}">${v[1]}</button>`).join('')}</span></div>
          <div class="set-row"><span>Проекция пола (наклон)</span><button class="btn small" data-act="proj">${S.proj !== false ? 'Вкл' : 'Выкл'}</button></div>
          <div class="set-row"><span>Детализация графики</span><span class="seg">${[['auto', 'Авто'], ['high', 'Высокая'], ['low', 'Низкая']].map(q => `<button class="${S.quality === q[0] ? 'on' : ''}" data-act="quality" data-q="${q[0]}">${q[1]}</button>`).join('')}</span></div>
          <div class="set-row"><span>Полный экран</span><button class="btn small" data-act="fullscreen">Переключить</button></div>
          <div class="sheet"><div class="in"><div class="eyebrow" style="margin-bottom:8px">Управление</div><div class="keys">
            <kbd>WASD / стрелки</kbd><span>движение (или зажмите мышь / ведите пальцем)</span>
            <kbd>Пробел</kbd><span>рывок с неуязвимостью</span>
            <kbd>E / Shift</kbd><span>овердрайв, когда шкала заполнена</span>
            <kbd>Esc / P</kbd><span>пауза</span>
            <kbd>1–4</kbd><span>выбор карточки при повышении уровня</span>
            <kbd>Геймпад</kbd><span>стик — движение, A — рывок, X/RT — овердрайв, Start — пауза</span>
          </div></div></div>
          ${G.operation ? '' : this.confirmReset ? `<div class="confirm"><span>Стереть весь прогресс: лом, улучшения, достижения и открытия?</span><div class="row"><button class="btn small warn" data-act="wipe">Стереть</button><button class="btn small" data-act="refundNo">Отмена</button></div></div>` : `<div class="row"><button class="btn small warn" data-act="refundAsk">Сбросить прогресс</button></div>`}
        </div></div></section>`;
    },
  },

  act: {
    noop() { AUDIO.sfx('hurt'); },
    open(b) {
      this.confirmReset = false;
      if (b.dataset.scr === 'hangar') this.sel.sector = null;
      this.open(b.dataset.scr);
    },
    openOperations() {
      if (workshopTrialContext() || G.state !== 'menu') return;
      this.operationsBack = this.screen === 'hangar' ? 'hangar' : 'title';
      this.open('operations');
    },
    backFromOperations() { this.back(); },
    launchOperation(b) { if (this.screen === 'operations' && G.state === 'menu') startOperation(b.dataset.id); },
    retryOperation(b) { if (this.modal === 'operation-result') startOperation(b.dataset.id); },
    toOperations() { if (this.modal === 'operation-result') this.exitToMenu('operations'); },
    pickRobot(b) {
      if (this.screen !== 'hangar' || !ROBOTS.some(robot => robot.id === b.dataset.id && robotUnlocked(robot))) return;
      const scrollTop = b.closest('.screen').scrollTop;
      this.sel.robot = b.dataset.id;
      this.open('hangar');
      const hangar = $('#scr-hangar', this.root);
      hangar.scrollTop = scrollTop;
      $('.rcard.sel', hangar)?.focus({ preventScroll: true });
    },
    pickSector(b) {
      if (this.screen !== 'hangar' || !campaignSectorUnlocked(b.dataset.id)) return;
      const scrollTop = b.closest('.screen').scrollTop;
      this.sel.sector = b.dataset.id;
      this.open('hangar');
      const hangar = $('#scr-hangar', this.root);
      hangar.scrollTop = scrollTop;
      $('.campaign-map.sel', hangar)?.focus({ preventScroll: true });
    },
    launch() {
      if (this.screen === 'hangar' && G.state === 'menu') startCampaignRun(this.sel.robot, this.sel.sector);
    },
    buy(b) {
      const u = UPGRADES.find(x => x.id === b.dataset.id), r = SAVE.upg[u.id] || 0, cost = upgradeCost(u, r);
      if (r >= u.max || SAVE.scrap < cost) return;
      SAVE.scrap -= cost; SAVE.upg[u.id] = r + 1; persist();
      AUDIO.sfx('coin');
      this.open('workshop');
    },
    refundAsk() { this.confirmReset = true; this.open(this.screen); },
    refundNo() { this.confirmReset = false; this.open(this.screen); },
    refund() {
      let back = 0;
      for (const u of UPGRADES) { for (let i = 0; i < (SAVE.upg[u.id] || 0); i++) back += upgradeCost(u, i); }
      SAVE.scrap += back; SAVE.upg = {}; persist(); this.confirmReset = false; this.open('workshop');
    },
    wipe() {
      const settings = SAVE.settings;
      SAVE = defaultSave();
      SAVE.settings = settings;
      this.sel = { robot: SAVE.last.robot, sector: campaignFurthestSector() };
      persist({ mergeCampaign: false });
      this.confirmReset = false;
      this.open('title');
    },
    jumpAbilityGroup(b) {
      const heading = document.getElementById(`abilities-${b.dataset.id}`);
      if (!heading) return;
      const screen = heading.closest('.screen');
      const header = screen.querySelector('.ability-header');
      heading.focus({ preventScroll: true });
      screen.scrollTop += heading.getBoundingClientRect().top - header.getBoundingClientRect().bottom - 10;
    },
    trackCampaignBuild(b) {
      if (this.screen !== 'abilities' || workshopTrialContext()) return;
      const key = normalizeBuildGoal(b.dataset.buildGoal, true);
      if (!key) return;
      this.sel.buildGoal = SAVE.last.buildGoal = SAVE.last.buildGoal === key ? '' : key;
      persist();
      for (const button of this.root.querySelectorAll('[data-act="trackCampaignBuild"]')) {
        const selected = button.dataset.buildGoal === this.sel.buildGoal;
        button.setAttribute('aria-pressed', String(selected));
        button.textContent = selected ? 'Отслеживается' : 'Цель вылазки';
      }
    },
    tab(b) {
      this.codexTab = b.dataset.id;
      this.open('codex');
      this.root.querySelector('[data-act="tab"][aria-pressed="true"]')?.focus({ preventScroll: true });
    },
    inspectEvolution(b) {
      const { part, node } = b.dataset;
      const paused = this.modal === 'pause';
      if ((!paused && this.screen !== 'codex') || (!PART_ORDER.includes(part) && part !== 'forms')) return;
      const view = paused ? this.battleEvolution : this.codexEvolution;
      this.rememberEvolution();
      const panel = this.root.querySelector('#evolution-panel');
      const changed = view.part !== part;
      view.part = part;
      if (node) view.nodes.set(node, true);
      if (!panel && paused) { this.pauseTab = 'tree'; this.pause(true); }
      else if (!panel) { this.codexTab = 'tree'; this.open('codex'); }
      else if (changed) panel.innerHTML = evolutionPanelHTML(paused, view);
      const tabs = Array.from(this.root.querySelectorAll('.evolution-tab'));
      for (const tab of tabs) tab.setAttribute('aria-pressed', tab.dataset.part === part);
      const detail = node && Array.from(this.root.querySelectorAll('#evolution-panel details')).find(item => item.dataset.evolutionNode === node);
      if (detail) detail.open = true;
      const target = detail?.querySelector('summary') || tabs.find(tab => tab.dataset.part === part);
      if (detail) showEvolutionTarget(target, this.root.querySelector('.evolution-nav'));
      else {
        target?.focus({ preventScroll: true });
        if (!panel) target?.scrollIntoView({ block: 'nearest' });
      }
    },
    jumpVariantGroup(b) {
      const directory = b.closest('.variant-directory');
      const heading = document.getElementById('variant-codex-' + b.dataset.id);
      if (!directory || !heading) return;
      directory.open = false;
      showEvolutionTarget(heading, directory);
    },
    openTransformationMap() {
      if (document.querySelector('meta[name="iskra-embedded-hangar"]')) window.parent.postMessage('iskra:return-map', '*');
      else location.href = 'workshop.html#map';
    },
    openRunBlueprint(link, event) {
      if (event && window.parent !== window && document.querySelector('meta[name="iskra-embedded-hangar"]')) {
        event.preventDefault();
        window.parent.postMessage({ type: 'iskra:open-run-blueprint', hash: link.hash }, '*');
      }
    },
    toggle(b) { const k = b.dataset.k; SAVE.settings[k] = !SAVE.settings[k]; FX.dmgNumbers = SAVE.settings.dmg; persist(); this.reopenSettings(); },
    motion(b) {
      SAVE.settings.motion = b.dataset.mode;
      syncGameMotion();
      persist();
      this.reopenSettings();
      this.root.querySelector('[data-act="motion"][aria-pressed="true"]')?.focus({ preventScroll: true });
    },
    quality(b) {
      SAVE.settings.quality = b.dataset.q;
      RENDER.autoLow = false; RENDER.slowFrames = 0;
      persist(); resize(); this.reopenSettings();
    },
    proj() { SAVE.settings.proj = SAVE.settings.proj === false; syncViewBounds(); persist(); this.reopenSettings(); },
    view(b) { SAVE.settings.view = b.dataset.v; if (P) { P.view = b.dataset.v; RENDER.ghostKey = ''; } syncViewBounds(); persist(); this.reopenSettings(); },
    fullscreen() {
      const d = document;
      try {
        if (d.fullscreenElement) d.exitFullscreen().catch(() => {});
        else if (d.documentElement.requestFullscreen) d.documentElement.requestFullscreen().catch(() => {});
      } catch (e) { /* недоступно */ }
    },
    backToPause() { this.pause(true); },
    ptab(b) {
      this.pauseTab = b.dataset.id;
      this.pause(true);
      this.root.querySelector('[data-act="ptab"][aria-pressed="true"]')?.focus({ preventScroll: true });
    },
    moveMountedWeapon(button) {
      if (this.modal !== 'pause' || !repositionWeapon(button.dataset.from, button.dataset.to)) return;
      const scrollTop = button.closest('.screen').scrollTop;
      this.pause(true);
      this.root.querySelector('#scr-pause').scrollTop = scrollTop;
      this.root.querySelector('#mount-reposition-status')?.focus({ preventScroll: true });
    },
    formProfile(b) {
      if (G.state !== 'pause' || P.look.form < 3) return;
      P.look.workshopPath = b.dataset.profile === 'B' ? 'B' : 'A';
      P._mesh = null; P._pts = null; RENDER.ghostKey = '';
      this.pause(true);
    },
    formFamily(b) {
      if (G.state !== 'pause' || P.look.form < 2 || !workshopEligibleFamilies(P.look.parts).includes(b.dataset.family)) return;
      P.look.workshopFamily = b.dataset.family; P.look.workshopPath = 'A';
      P._mesh = null; P._pts = null; RENDER.ghostKey = '';
      this.pause(true);
    },
    // игровые
    pick(b) {
      const i = parseInt(b.dataset.i, 10), ch = this.luChoices[i];
      if (this.banishMode) {
        const key = ch.kind === 'part' ? 'part_' + ch.id : ch.id;
        if (ch.kind !== 'filler') G.banished.add(key);
        G.banishes--; this.banishMode = false;
        this.showLevelUp(rollChoices());
        return;
      }
      if (ch.kind === 'part' && P.parts[ch.id].rank === 2) { this.showBranch(ch); return; }
      this.chooseUpgrade(ch);
    },
    reroll() { if (G.rerolls <= 0) return; G.rerolls--; this.banishMode = false; this.showLevelUp(rollChoices()); },
    banish() { if (G.banishes <= 0) return; this.banishMode = !this.banishMode; for (const c of this.root.querySelectorAll('.card')) c.classList.toggle('banish-mode', this.banishMode); const b = this.root.querySelector('[data-act="banish"]'); if (b) b.textContent = this.banishMode ? 'Выберите карточку…' : 'Блокировка · ' + G.banishes; },
    skip() { G.scrapRun += 10; this.resumePlay(); },
    branch(b) {
      if (!partBranchUnlocked(this.branchCh.id, b.dataset.b)) return;
      this.chooseUpgrade(this.branchCh, b.dataset.b);
    },
    branchBack() { this.showLevelUp(this.luChoices, true); },
    planEvolution(button) {
      if (!G.campaign || G.state !== 'pause' || this.modal !== 'pause') return;
      const { weapon, evo } = button.dataset;
      const fitted = ownedBase(weapon);
      if (!fitted || fitted.evo || !weaponEvolutionIds(weapon).includes(evo)) return;
      fitted.plannedEvolution = evo;
      this.markEvolutionChoice(button);
    },
    pickTrophyEvolution(button) {
      if (G.state !== 'chest' || this.modal !== 'chest' || this.chestTimer || !this.chestRes) return;
      const { weapon, evo } = button.dataset;
      const reward = this.chestRes.rewards.find(item => item.kind === 'evo' && item.id === weapon);
      if (!reward?.paths?.includes(evo)) return;
      reward.evo = evo;
      this.markEvolutionChoice(button);
    },
    take() {
      if (this.chestTimer) { this.revealChest(); return; }
      if (!this.chestRes) return;
      const res = this.chestRes;
      this.chestRes = null;
      applyChestRewards(res);
      this.resumePlay();
    },
    resume() { this.resumePlay(); },
    installEditionReserve() {
      if (this.modal !== 'pause') return;
      const installed = installCampaignReserve();
      if (!installed) return;
      this.pause(true, installed);
      this.root.querySelector('.campaign-edition-installed')?.focus({ preventScroll: true });
    },
    pauseSettings() { this.open('settings'); this.modal = 'settings'; },
    quitAsk() { this.confirmQuit = true; this.pause(true); },
    quitNo() { this.confirmQuit = false; this.pause(true); },
    quit() { this.confirmQuit = false; this.closeModal(); G.state = 'play'; endRun(false, true); },
    again() {
      if (G.campaign) return startCampaignRun(G.robot.id, G.sector.id);
      this.closeModal();
      startRun(G.robot.id, G.sector.id, G.threat, P.protocol?.id, P.od.mode, { buildGoal: G.buildGoal });
    },
    toHangar() {
      this.sel.sector = G.campaign ? G.sector.id : campaignFurthestSector();
      this.exitToMenu('hangar');
    },
    nextCampaign(b) {
      const id = b.dataset.id;
      if (this.modal !== 'over' || G.campaign?.next !== id || !campaignSectorUnlocked(id)) return;
      this.sel.sector = id;
      this.exitToMenu('hangar');
      const robot = this.root.querySelector('.rcard.sel');
      if (INPUT.touchSeen) this.root.querySelector('#campaign-robot-heading')?.scrollIntoView();
      else robot?.focus();
    },
    reviewReward(b) {
      const { id, kind } = b.dataset;
      if (kind === 'blueprint') {
        const blueprint = MODULE_VARIANTS[id]?.variants?.find(item => item.unlock);
        if (!blueprint || !legendaryVariantUnlocked(blueprint) || workshopTrialContext()) return;
        this.codexTab = 'variants';
        this.exitToMenu('codex');
        const heading = document.getElementById('variant-codex-' + id);
        heading?.scrollIntoView({ block: 'center' });
        heading?.focus({ preventScroll: true });
        return;
      }
    },
    toMenu() { this.closeModal(); this.exitToMenu('title'); },
    endless() { this.closeModal(); continueEndless(); },
    finish() { this.closeModal(); G.state = 'play'; endRun(true); },
  },
  markEvolutionChoice(button) {
    for (const choice of button.parentElement.querySelectorAll('button')) {
      choice.setAttribute('aria-pressed', String(choice === button));
    }
  },
  reopenSettings() { if (G.state === 'pause') { this.open('settings'); this.modal = 'settings'; } else this.open('settings'); },
  setVal(k, v) { SAVE.settings[k] = v; AUDIO.setVol(k, v); persist(); },
  cycleMenuSelect(select, direction) {
    const { options } = select;
    let next = select.selectedIndex;
    do {
      next = (next + direction + options.length) % options.length;
    } while (options[next].disabled);
    select.selectedIndex = next;
    select.dispatchEvent(new Event('change', { bubbles: true }));
  },
  pickBuildGoal(select) {
    const inRun = select.dataset.buildGoal === 'pause';
    if (workshopTrialContext() || (inRun ? this.modal !== 'pause' || G.operation : this.screen !== 'hangar')) return;
    const key = inRun ? setBuildGoal(select.value) : normalizeBuildGoal(select.value, true);
    select.value = key;
    this.sel.buildGoal = SAVE.last.buildGoal = key;
    persist();
    const info = inRun ? buildGoalInfo() : buildGoalCatalog().find(entry => entry.key === key);
    const status = this.root.querySelector('#' + select.id + '-status');
    if (status) status.textContent = inRun ? buildGoalStatus(info) : info?.detail || 'Выберите ветку модуля или орудие.';
  },
  pickCampaignProtocol(select) {
    if (this.screen !== 'hangar' || G.state !== 'menu' || workshopTrialContext()) return;
    const option = campaignProtocolById(select.value);
    select.value = option?.id || '';
    persistCampaignSetup({ campaignProtocol: select.value });
    $('#campaign-protocol-name', this.root).textContent = option?.name || 'Без протокола';
    $('#campaign-protocol-effect', this.root).textContent = option?.effect || 'Свободный слот. У каждого прототипа свой овердрайв.';
  },
  exitToMenu(scr) {
    G.state = 'menu'; FX.clear(); G.tf.clear();
    G.operation = null;
    G.campaign = null;
    this.clearTransformCards();
    $('#hud').hidden = true;
    AUDIO.music(1, 0); AUDIO.muffle(false);
    menuInit();
    this.open(scr || 'title');
  },
  resumePlay() {
    this.closeModal();
    this.banishMode = false;
    G.state = 'play';
    AUDIO.muffle(false);
    G.tf.startNext();
    if (G.pendingWin && !G.tf.busy) { G.pendingWin = false; winRun(); }
  },

  /* ---------- повышение уровня ---------- */
  chooseUpgrade(ch, branch) {
    AUDIO.sfx('pick');
    applyChoice(ch, branch);
    this.resumePlay();
  },
  choiceInfo(ch) {
    if (ch.kind === 'wnew' || ch.kind === 'wup') {
      const def = WEAPONS[ch.id], w = P.weapons.find(x => x.id === ch.id), cur = w ? w.lvl : 0;
      const mount = ch.kind === 'wnew' && G.campaign ? SLOT_NAME[assignSlot(ch.id, P.weapons)] : '';
      const ready = weaponEvolutionParts(ch.id, Boolean(G.campaign)).some(part => P.parts[part].rank >= EVO_RANK);
      const maxLevel = weaponLevelLimit();
      const p = def.base, lk = linksFor(ch.id), done = lk.find(l => l.have);
      const cooldown = w?.p.cd ?? p.cd * P.stats.cdMul;
      const displayCooldown = ch.id === 'deflector' ? Math.max(DEFLECTOR_MIN_COOLDOWN, cooldown) : cooldown;
      let link = null;
      if (done) link = { col: done.L.col, txt: (ch.kind === 'wnew' ? 'СВЯЗКА «' + done.L.name + '» · пара: ' : 'Связка «' + done.L.name + '» усилится · пара: ') + WEAPONS[done.other].name.toLowerCase(), on: true };
      else if (lk.length) link = { col: lk[0].L.col, txt: 'Пара для связки: ' + lk.map(l => WEAPONS[l.other].name.toLowerCase()).join(' или '), on: false };
      return {
        link, mount,
        cls: ch.kind === 'wnew' ? 'k-new' : 'k-w', left: 'Орудие · ' + wcode(ch.id), tag: ch.kind === 'wnew' ? 'Новое' : 'Ур. ' + cur + ' → ' + (cur + 1),
        name: def.name, img: SPR.icons[ch.id], lv: pips(cur + 1, maxLevel), lvTxt: 'ур. ' + (cur + 1) + '/' + maxLevel,
        fx: ch.kind === 'wnew' ? def.desc : def.levels[cur - 1].d,
        note: `${weaponEvolutionIds(ch.id, Boolean(G.campaign)).length > 1 ? 'Две ветки' : '«' + EVOS[def.evo].name + '»'} · ур. ${maxLevel} + ${weaponCatalystText(ch.id)}${ready ? ' ✓' : ''}`,
        dim: (ch.id === 'deflector' ? 'перехват спереди' : 'урон ' + Math.round(w ? w.p.dmg : p.dmg * P.stats.might)) +
          (p.cd ? ' · перезарядка ' + displayCooldown.toFixed(2).replace('.', ',') + ' с' : ''),
      };
    }
    if (ch.kind === 'part') {
      const pr = P.parts[ch.id], nr = pr.rank + 1, def = PARTS[ch.id];
      const total = totalRanks() + 1, nf = formFor(total);
      const evos = unlockedWeapons().filter(id => weaponEvolutionParts(id, Boolean(G.campaign)).includes(ch.id)).map(id => WEAPONS[id].name.toLowerCase());
      if (nr === 3) {
        return { cls: 'k-part', left: 'Модуль · ' + def.code, tag: 'Развилка', name: def.name + ' МК-III', part: ch.id, look: null,
          lv: pips(nr, 5, 'mag'), lvTxt: 'МК-' + ROMAN[nr] + '/V',
          fx: 'Выберите ветку: ' + Object.keys(activePartBranches(ch.id, { includeArchived: workshopTrialContext() })).filter(b => partBranchUnlocked(ch.id, b)).map(b => '«' + def.branches[b].name + '»').join(', ').replace(/, ([^,]*)$/, ' или $1'),
          note: nf > P.form ? '→ Форма ' + FORMS[nf].code + ': ' + FORMS[nf].name : 'Нужен для эволюций: ' + evos.join(', '), dim: def.role.toLowerCase() };
      }
      const rd = partRankDef(ch.id, nr, pr.branch);
      const L = cloneLook(P.look); L.parts[ch.id] = partVariantRecord(ch.id, nr, pr.branch, pr.variant, pr.finish);
      return { cls: 'k-part', left: 'Модуль · ' + def.code, tag: 'Трансформация', name: def.name + ' МК-' + ROMAN[nr] + ' · ' + rd.name, part: ch.id, look: L,
        lv: pips(nr, 5, 'mag'), lvTxt: 'МК-' + ROMAN[nr] + '/V', fx: rd.d,
        note: nf > P.form ? '→ Форма ' + FORMS[nf].code + ': ' + FORMS[nf].name : 'Нужен для эволюций: ' + evos.join(', '), dim: def.role.toLowerCase() };
    }
    const f = FILLERS.find(x => x.id === ch.id);
    return { cls: 'k-fill', left: 'Система', tag: 'Сверхразгон', name: f.name, img: SPR.icons[f.id], lv: '', lvTxt: '', fx: f.d, note: 'Все орудия и модули на пределе', dim: '' };
  },
  showLevelUp(choices, keepState) {
    this.luChoices = choices;
    G.state = 'levelup';
    const level = P.level - G.pendingLevels;
    const goal = buildGoalInfo();
    const cards = choices.map((ch, i) => {
      const I = this.choiceInfo(ch);
      const target = buildGoalMatchesChoice(ch);
      const fig = I.part ? `<canvas width="240" height="240" data-part="${I.part}" data-i="${i}"></canvas>` : `<img src="${I.img}" alt="">`;
      return `<button class="card ${I.cls}" data-act="pick" data-i="${i}" ${target ? 'data-goal-step' : ''}>
        <span class="strip"><span>${esc(I.left)}</span><span class="tag">${esc(I.tag)}</span></span>
        <span class="num kbd-only">${i + 1}</span>
        <span class="fig">${fig}${I.dim ? `<span class="dimx">${esc(I.dim)}</span>` : ''}</span>
        <span class="body"><span class="nm">${esc(I.name)}</span>${I.mount ? `<span class="weapon-mount-label">${esc(I.mount)}</span>` : ''}${target ? `<span class="build-goal-step">${goal?.guaranteed ? 'Цель · гарантированное предложение' : 'Шаг к цели'}</span>` : ''}${I.lv ? `<span class="lvline">${I.lv}<span>${I.lvTxt}</span></span>` : ''}<span class="fx">${esc(I.fx)}</span><span class="note">${esc(I.note)}</span>${I.link ? `<span class="lnk ${I.link.on ? 'on' : ''}" style="--c:${I.link.col}">${esc(I.link.txt)}</span>` : ''}</span>
      </button>`;
    }).join('');
    const html = `<section class="screen overlay" id="scr-levelup"><div class="lu-wrap">
      <div class="lu-head"><span class="eyebrow">Уровень ${level}</span><h2 class="h1">Повышение уровня</h2><span class="mono" style="color:var(--sub);font-size:12px">Форма ${FORMS[P.form].code} · рангов модулей ${totalRanks()}/25</span></div>
      ${runBuildGoalLine(goal)}
      <div class="cards" style="--n:${choices.length}">${cards}</div>
      <div class="lu-actions">
        <button class="btn small" data-act="reroll" ${G.rerolls > 0 ? '' : 'disabled'}>Пересчёт · ${G.rerolls} <span class="k kbd-only">R</span></button>
        <button class="btn small warn" data-act="banish" ${G.banishes > 0 ? '' : 'disabled'}>Блокировка · ${G.banishes} <span class="k kbd-only">B</span></button>
        <button class="btn small" data-act="skip">Пропуск · +10 лома</button>
      </div></div></section>`;
    this.openModal('levelup', html);
    for (const cv of this.root.querySelectorAll('canvas[data-part]')) {
      const I = this.choiceInfo(choices[parseInt(cv.dataset.i, 10)]);
      const L = I.look || P.look;
      drawRobotPreview(cv, L, G.time, { highlight: cv.dataset.part, zoom: 1.05 });
    }
  },
  showBranch(ch) {
    this.branchCh = ch;
    const id = ch.id, def = PARTS[id];
    const keys = Object.keys(activePartBranches(id, { includeArchived: workshopTrialContext() }));
    const goal = buildGoalInfo();
    const cards = keys.map((b, i) => {
      const B = def.branches[b];
      const ready = partBranchUnlocked(id, b);
      const target = ready && goal?.status === 'active' && goal.key === `part:${id}:${b}`;
      return `<button class="bcard" data-act="branch" data-b="${b}" ${ready ? '' : 'disabled'} ${target ? 'data-goal-step' : ''}>
        <canvas width="320" height="240" data-bprev="${b}"></canvas>
        <span class="body"><span class="tg" style="color:${B.color}">${esc(B.tag)}${ready ? ` <span class="kbd-only">· ${i + 1}</span>` : ''}</span><span class="nm">${esc(B.name)}</span>
        ${target ? '<span class="build-goal-step">Цель сборки</span>' : ''}
        ${ready ? '' : `<span class="protocol-requirement">${esc(B.unlock.text)}</span>`}
        <ol>${B.ranks.map((r, k) => `<li><span>МК-${ROMAN[k + 3]}</span><b>${esc(r.name)}.</b> ${esc(r.d)}</li>`).join('')}</ol></span></button>`;
    }).join('');
    const html = `<section class="screen overlay" id="scr-branch"><div class="lu-wrap" style="max-width:${keys.length > 2 ? 1180 : 900}px">
      <div class="lu-head"><span class="eyebrow">Развилка трансформации</span><h2 class="h1">${esc(def.name)}: выберите ветку</h2></div>
      ${runBuildGoalLine(goal)}
      <div class="branch-cards">${cards}</div>
      <div class="lu-actions"><button class="btn small" data-act="branchBack">← К карточкам</button></div></div></section>`;
    this.openModal('branch', html);
    for (const cv of this.root.querySelectorAll('canvas[data-bprev]')) {
      const L = cloneLook(P.look); L.parts[id] = partVariantRecord(id, 3, cv.dataset.bprev, undefined, L.parts[id].finish);
      const moving = id === 'legs' && cv.dataset.bprev === 'C' ? 1 : 0;
      this.previews.push({ cv, look: L, anim: true, moving, highlight: id, zoom: 0.92 });
    }
  },

  /* ---------- контейнер ---------- */
  showChest(res) {
    this.chestRes = res;
    const hasBranches = res.rewards.some(reward => reward.paths?.length > 1);
    const html = `<section class="screen overlay" id="scr-chest"><div class="chest-wrap${hasBranches ? ' chest-branches' : ''}">
      <div class="eyebrow">${res.big ? 'Трофейный контейнер босса' : 'Контейнер снабжения'}</div>
      <div class="hexbox ${res.big ? 'gold' : ''}" id="hexbox"><div class="hx"></div><div class="hx2"></div></div>
      <div class="hexstream" id="hexstream"></div>
      <h2 class="h1" id="chest-title">Дешифровка…</h2>
      <div class="rewards" id="rewards"></div>
      <button class="btn primary" data-act="take" data-autofocus>Пропустить</button></div></section>`;
    this.openModal('chest', html);
    const hs = $('#hexstream');
    let n = 0;
    const tick = () => {
      if (!hs.isConnected) return;
      let s = ''; for (let i = 0; i < 96; i++) s += '0123456789ABCDEF'[(Math.random() * 16) | 0] + (i % 2 ? ' ' : '');
      hs.textContent = s; n++;
      if (n < 18 && this.chestTimer) this.chestTimer = setTimeout(tick, 60); else this.revealChest();
    };
    this.chestTimer = setTimeout(tick, 60);
  },
  revealChest() {
    if (!this.chestRes) return;
    clearTimeout(this.chestTimer); this.chestTimer = null;
    const res = this.chestRes;
    this.root.querySelector('.chest-branches')?.classList.add('revealed');
    const hb = $('#hexbox'); if (hb) hb.classList.add('open');
    const t = $('#chest-title'); if (t) t.textContent = res.rewards.some(r => r.kind === 'evo') ? 'Эволюция!' : 'Получено';
    AUDIO.sfx('reveal');
    const rows = res.rewards.map((r, i) => {
      if (r.kind === 'evo' && r.paths?.length > 1) {
        return `<section class="reward evo reward-paths" style="animation-delay:${i * 0.08}s">
          <h3 class="nm">${esc(WEAPONS[r.id].name)} · выберите ветку</h3>${evolutionPathButtons(r.paths, r.evo, r.id, 'pickTrophyEvolution')}</section>`;
      }
      let img, nm, ds, cls = '';
      if (r.kind === 'evo') { img = SPR.icons[r.evo]; nm = 'Эволюция: ' + EVOS[r.evo].name; ds = EVOS[r.evo].desc; cls = 'evo'; }
      else if (r.kind === 'wup') { const w = P.weapons.find(x => x.id === r.id); img = SPR.icons[r.id]; nm = WEAPONS[r.id].name; ds = 'Уровень повышен'; }
      else {
        img = SPR.icons['part_' + r.id];
        const d = r.rank ? partRankDef(r.id, r.rank, r.branch) : null;
        nm = PARTS[r.id].name + (r.rank ? ' МК-' + ROMAN[r.rank] : '');
        ds = d ? d.name + ': ' + d.d : 'Трансформация модуля';
      }
      return `<div class="reward ${cls}" style="animation-delay:${i * 0.08}s"><img src="${img}" alt=""><div><div class="nm">${esc(nm)}</div><div class="ds">${esc(ds)}</div></div></div>`;
    }).join('') + `<div class="reward" style="animation-delay:${res.rewards.length * 0.08}s"><img src="${SPR.items.scrap.cv.toDataURL()}" alt=""><div><div class="nm">+${res.scrap} лома</div><div class="ds">Зачислено в итог забега</div></div></div>`;
    const rw = $('#rewards'); if (rw) rw.innerHTML = rows;
    const take = this.root.querySelector('[data-act="take"]');
    if (take) {
      take.textContent = 'Забрать';
      const selectedPath = rw?.querySelector('[aria-pressed="true"]');
      (selectedPath || take).focus({ preventScroll: Boolean(selectedPath) });
    }
  },

  /* ---------- пауза и итоги ---------- */
  pause(force, installedEdition) {
    if (!force && G.state !== 'play') return;
    if (G.tf.blocking && !force) return;
    this.rememberEvolution();
    INPUT.clearHeld();
    G.state = 'pause';
    AUDIO.muffle(true);
    const items = P.weapons.map(w => {
      const base = baseOf(w), def = weaponDef(w), group = weaponVariantGroup(base);
      const hits = base === 'deflector'
        ? 'перехвачено ' + fmtInt(w.deflections || 0) + (w.evo ? ' · урон ' + fmtNum(G.dmgBy[w.id] || 0) : '')
        : 'урон ' + fmtNum(G.dmgBy[w.id] || 0);
      return `<div class="bitem"><img src="${SPR.icons[w.id]}" alt=""><div><b>${esc(def.name)}</b>
        <div class="m">${w.evo ? 'эволюция' : 'ур. ' + w.lvl + '/' + weaponLevelLimit()} · ${hits}</div>
        <div class="m">${esc(SLOT_NAME[w.slot])}</div>
        ${installedVariantReadout(group, w.variant)}</div></div>`;
    }).join('');
    const parts = PART_ORDER.map(id => {
      const part = P.parts[id], def = part.rank ? partRankDef(id, part.rank, part.branch) : null;
      const group = partVariantGroup(id, part.branch);
      return `<div class="bitem"><img src="${SPR.icons['part_' + id]}" alt=""><div><b>${esc(PARTS[id].name)} МК-${ROMAN[part.rank]}</b>
        <div class="m">${def ? esc(def.name) : 'базовый'}${part.branch ? ' · ' + esc(PARTS[id].branches[part.branch].name) : ''}</div>
        ${installedVariantReadout(group, part.variant)}</div></div>`;
    }).join('');
    const S = P.stats;
    const links = LINKS.map(L => {
      const a = !!ownedBase(L.a), b = !!ownedBase(L.b);
      if (!a && !b) return '';
      const on = a && b, miss = a ? L.b : L.a;
      return `<div class="bitem lnkitem ${on ? 'on' : ''}" style="--c:${L.col}"><span class="pair"><img src="${SPR.icons[L.a]}" alt=""><img src="${SPR.icons[L.b]}" alt=""></span><div><b>${esc(L.name)}</b><div class="m">${on ? 'активна · ' + Math.round(linkK(L.id) * 100) + '% · урон ' + fmtNum(G.dmgBy['link_' + L.id] || 0) : 'нужно: ' + esc(WEAPONS[miss].name.toLowerCase())}</div></div></div>`;
    }).join('');
    const eligible = P.look.form >= 2 ? workshopEligibleFamilies(P.look.parts) : [];
    const selected = P.look.workshopFamily === undefined ? eligible[0] : P.look.workshopFamily;
    const family = P.look.form >= 2 && WORKSHOP_FORM_CATALOG[selected];
    const alternatives = eligible.filter(id => id !== selected);
    const switchFamily = alternatives.map(id => `<button class="btn small" data-act="formFamily" data-family="${esc(id)}">${esc(WORKSHOP_FORM_CATALOG[id].name)}</button>`).join('');
    const paths = family && P.look.form >= 3 ? ['A','B'].map(path => `<button class="btn small" data-act="formProfile" data-profile="${path}" aria-pressed="${(P.look.workshopPath || 'A') === path}" ${(P.look.workshopPath || 'A') === path ? 'disabled' : ''}>${esc(family['path'+path])}</button>`).join('') : '';
    const formDetail = family || switchFamily ? `<div class="eyebrow">Глобальная форма${family ? ' · '+esc(family.name) : ''}</div><div class="row">${paths}${switchFamily}</div>` : '';
    const protocol = P.protocol;
    const repairStatus = protocol?.id === 'repair' ? `<span class="protocol-status">${P.repairUsed ? 'Ремонт израсходован' : 'Ремонт готов'}</span>` : '';
    const protocolDetail = protocol ? `<div class="protocol-readout"><div class="eyebrow">Протокол вылазки</div><b>${esc(protocol.name)}</b><span>${esc(protocol.effect)}</span>${repairStatus}</div>` : '';
    const shieldDetail = P.od.mode === CORE_SHIELD.id ? `<div class="protocol-readout"><div class="eyebrow">Овердрайв</div><b>${esc(CORE_SHIELD.name)}</b><span>${esc(CORE_SHIELD.effect)}</span></div>` : '';
    const operation = operationProgress();
    const missionDetail = operation ? `<section class="operation-progress" aria-label="Цели операции"><div class="operation-progress-head"><b>«${esc(operation.spec.name)}»</b><span>До эвакуации ${fmtTime(Math.ceil(operation.remaining))}</span></div>${operationGoalsHTML(operation.goals)}</section>` : '';
    const campaign = G.campaign;
    const nextBoss = campaign ? G.schedule[campaign.kills] : null;
    const campaignDetail = campaign ? `<section class="campaign-pause" aria-label="Цель карты"><b>Побеждено ${campaign.kills}/${G.schedule.length} боссов</b>${nextBoss ? `<span>${campaign.active ? 'В бою' : 'Следующий босс'} · ${esc(nextBoss.name || BOSSES[nextBoss.id].name)}${campaign.active ? '' : ' · ' + fmtTime(Math.ceil(Math.max(nextBoss.t, campaign.nextAt || 0)))}</span>` : ''}</section>` : '';
    const quitTitle = operation ? 'Завершить операцию' : G.benchmark ? 'Завершить попытку' : 'Завершить забег';
    const quitPrompt = operation || G.benchmark ? `${quitTitle} досрочно?` : 'Завершить забег? Лом сохранится.';
    const html = `<section class="screen overlay" id="scr-pause"><div class="pause-wrap">
      <div class="topbar"><div><div class="eyebrow">${esc(G.sector.name)} · ${fmtTime(G.time)}</div><h2 class="h1">Пауза</h2></div></div>
      ${missionDetail || campaignDetail}
      ${campaignEditionReserveHTML(campaign, installedEdition)}
      ${missionDetail || workshopTrialContext() ? '' : `<details class="evolution-disclosure"><summary>${G.buildGoal ? 'Цель сборки · ' + esc(buildGoalInfo()?.name || '') : 'Выбрать цель сборки'}</summary>${buildGoalPicker(G.buildGoal, 'pause')}</details>`}
      <div class="tabs" role="group" aria-label="Разделы паузы">${[['build', 'Сборка'], ['tree', 'Дерево эволюций']].map(t => `<button class="tab ${this.pauseTab === t[0] ? 'on' : ''}" data-act="ptab" data-id="${t[0]}" aria-pressed="${this.pauseTab === t[0]}">${t[1]}</button>`).join('')}</div>
      ${this.pauseTab === 'tree' ? evoTreeHTML(true, this.battleEvolution) : `<div class="two"><div class="sheet"><div class="in" style="display:flex;flex-direction:column;gap:10px"><div class="eyebrow">Орудия</div><div class="buildlist">${items}</div>${weaponRepositionHTML()}${links ? `<div class="eyebrow">Связки орудий</div><div class="buildlist">${links}</div>` : ''}<div class="eyebrow">Модули · форма ${FORMS[P.form].code} «${esc(FORMS[P.form].name)}»</div><div class="buildlist">${parts}</div>${formDetail}</div></div>
      <div class="sheet"><div class="in"><div class="eyebrow" style="margin-bottom:8px">Характеристики</div><div class="statlist">
        <span>Прочность</span><b>${Math.round(P.hp)}/${S.maxHp}</b><span>Броня</span><b>${S.armor}</b><span>Регенерация</span><b>${S.regen.toFixed(1)}/с</b>
        <span>Урон</span><b>${fmtPct(S.might - 1)}</b><span>Перезарядка</span><b>−${Math.round((1 - S.cdMul) * 100)}%</b><span>Площадь</span><b>${fmtPct(S.area - 1)}</b>
        <span>Снаряды</span><b>+${S.amount}</b><span>Крит</span><b>${Math.round(S.crit * 100)}% ×${S.critDmg.toFixed(1)}</b><span>Скорость</span><b>${Math.round(S.speed)}</b>
        <span>Опыт</span><b>${fmtPct(S.growth - 1)}</b><span>Удача</span><b>${fmtPct(S.luck - 1)}</b><span>Воскрешения</span><b>${P.revives}</b>
      </div>${protocolDetail}${shieldDetail}</div></div></div>`}
      <div class="row">
        <button class="btn primary" data-act="resume" data-autofocus>Продолжить</button>
        <button class="btn" data-act="pauseSettings">Настройки</button>
        ${this.confirmQuit ? `<span class="confirm" style="flex-direction:row;align-items:center;flex-wrap:wrap"><span>${quitPrompt}</span><button class="btn small warn" data-act="quit">Завершить</button><button class="btn small" data-act="quitNo">Отмена</button></span>` : `<button class="btn warn" data-act="quitAsk">${quitTitle}</button>`}
      </div></div></section>`;
    this.openModal('pause', html);
  },
  showOperationResult(result) {
    $('#hud').hidden = true;
    this.clearToasts();
    const { spec, outcome, goals, elapsed, level, kills, hp, reward, record } = result;
    const labels = {
      complete: 'Операция выполнена', requirements: 'Операция не выполнена', defeat: 'Прототип выведен из строя',
      withdrawn: 'Операция прервана', escaped: 'Ведущая тарелка ушла',
    };
    const win = outcome === 'complete';
    const rewardText = reward ? `+${fmtInt(reward)} лома за первое выполнение` : record.clears ? 'Награда за первое выполнение получена ранее' : `Награда за выполнение · ${OPERATION_REWARD} лома`;
    const stats = [['Время', fmtTime(elapsed)], ['Уровень', level], ['Уничтожено', fmtInt(kills)], ['Прочность', fmtInt(Math.max(0, hp))]];
    const html = `<section class="screen overlay" id="scr-operation-result" aria-labelledby="operation-result-title"><div class="over-wrap">
      <div class="eyebrow">Операция «${esc(spec.name)}»</div>
      <h2 class="over-title ${win ? 'win' : 'lose'}" id="operation-result-title">${labels[outcome]}</h2>
      <section class="operation-progress" aria-label="Прогресс операции">${operationGoalsHTML(goals)}<p class="operation-reward">${rewardText}</p>${operationRecordHTML(spec, record)}</section>
      <div class="kpis">${stats.map(([label, value]) => `<div class="kpi"><div class="l">${label}</div><div class="v">${value}</div></div>`).join('')}</div>
      <div class="row"><button class="btn primary" data-act="retryOperation" data-id="${spec.id}" data-autofocus>Повторить</button><button class="btn" data-act="toOperations">К операциям</button></div>
    </div></section>`;
    this.openModal('operation-result', html);
  },
  showVictory() {
    this.clearToasts();
    const html = `<section class="screen overlay" id="scr-victory"><div class="over-wrap" style="text-align:center;align-items:center">
      <div class="eyebrow">Ядро Роя уничтожено</div><h2 class="over-title win">Протокол завершён</h2>
      <p class="lead">Сектор «${esc(G.sector.name)}» зачищен${G.threat ? ' на угрозе ' + G.threat : ''}. Открыт следующий уровень угрозы. Можно продолжить бой в бесконечном режиме: Рой будет крепнуть каждую минуту, а лом продолжит копиться.</p>
      <div class="row" style="justify-content:center"><button class="btn primary" data-act="endless" data-autofocus>Бесконечный режим</button><button class="btn gold" data-act="finish">Завершить забег</button></div></div></section>`;
    this.openModal('victory', html);
  },
  showGameOver(r) {
    $('#hud').hidden = true;
    this.clearToasts();
    const total = Object.values(r.dmgBy).reduce((a, b) => a + b, 0) || 1;
    const names = { head: ['Красный визор', 'part_head'], hack: ['Союзники Хакера', 'part_head'], cascade: ['Каскад', 'part_head'], decoy: ['Взрывная приманка', 'part_back'], mineLayer: ['Минный укладчик', 'part_back'], grenade: ['Гранатомёт', 'part_arms'], mg: ['Мини-пушки многорука', 'part_arms'], burn: ['Горение', null], combo: ['Комбинации', null], crit: ['Цепные криты', null], legs: ['Шасси', 'part_legs'], core: ['Ядро', 'part_core'], back: ['Генератор', 'part_back'], tf: ['Трансформации', null], emp: ['ЭМИ-бомбы', null], od: ['Овердрайв', null], hazard: ['Ловушки сектора', null], relay: ['Орбитальный удар', null] };
    for (const id in REACTIONS) names['rx_' + id] = ['Реакция: ' + REACTIONS[id].name, null];
    for (const L of LINKS) names['link_' + L.id] = ['Связка: ' + L.name, 'link:' + L.a];
    const rows = Object.entries(r.dmgBy).sort((a, b) => b[1] - a[1]).slice(0, 8).map(([k, v]) => {
      const d = WEAPONS[k] || EVOS[k];
      const nm = d ? d.name : (names[k] ? names[k][0] : k);
      const ic = d ? SPR.icons[k] : names[k] && names[k][1] ? SPR.icons[names[k][1].replace('link:', '')] : null;
      return `<div class="dmgrow">${ic ? `<img src="${ic}" alt="">` : '<span></span>'}<div><div>${esc(nm)}</div><div class="bar"><i style="width:${(v / total * 100).toFixed(1)}%"></i></div></div><span class="v">${fmtNum(v)}</span></div>`;
    }).join('');
    const ach = r.ach.map(id => {
      const a = ACHIEVEMENTS.find(x => x.id === id);
      if (!a) return '';
      const rewards = [a.r ? '+' + a.r + ' лома' : '', achievementUnlockText(a)].filter(Boolean);
      return `<div>✓ <b>${esc(a.name)}</b>${rewards.length ? ' · ' + esc(rewards.join(' · ')) : ''}</div>`;
    }).join('');
    const rewards = [];
    if (!workshopTrialContext()) {
      for (const [id, group] of Object.entries(MODULE_VARIANTS)) {
        const option = group.variants.find(item => item.unlock && r.ach.includes(item.unlock.ach));
        if (option) rewards.push({
          id, name: option.name, effect: group.name + ' · ' + option.gain, variant: option,
        });
      }
    }
    const newRewards = rewards.length ? `<section class="protocol-readout run-rewards" aria-label="Трофеи боссов">
      <div class="eyebrow">Трофеи боссов</div>
      ${rewards.map((item, i) => `<div class="row">
        <div><span class="run-trophy-grade">${variantRarityMark('legendary')}</span><b>${esc(item.name)}</b><div>${esc(item.effect)}</div></div>
        <span class="run-trophy-actions">${variantPreviewLink(item.id, item.variant, r.blueprint)}
        <button class="btn small ${!r.campaign && i === 0 ? 'primary' : ''}" data-act="reviewReward" data-kind="blueprint" data-id="${esc(item.id)}" ${!r.campaign && i === 0 ? 'data-autofocus' : ''}
          aria-label="Смотреть чертёж · ${esc(item.name)}">Смотреть чертёж</button></span>
      </div>`).join('')}
    </section>` : '';
    const newVariants = (r.campaign?.drops || r.newVariants || []).map(({group, id, boss, source}) => {
      const option = moduleVariant(group, id);
      if (!option) return '';
      const location = editionSource({ boss, source });
      return `<li>${variantRarityMark(option.rarity)}<span>${esc(MODULE_VARIANTS[group].name)} · <b>${esc(option.name)}</b>${location ? ` · ${location}` : ''}</span></li>`;
    }).filter(Boolean);
    const reserve = r.campaign?.reserve;
    if (reserve) {
      const variant = MODULE_VARIANTS[reserve.group]?.variants.find(v => v.rarity === reserve.rarity);
      newVariants.push(`<li>${variantRarityMark(reserve.rarity)}<span>${variant ? `«${esc(variant.name)}» · ` : ''}Разобрано из резерва · <b>+${fmtInt(r.campaign.reserveScrap)} лома</b></span></li>`);
    }
    const discoveries = newVariants.length ? `<section class="run-discoveries" aria-labelledby="run-discoveries-title">
      <h3 id="run-discoveries-title" class="eyebrow">${r.campaign ? 'Найденные исполнения' : 'Впервые установлены'}</h3><ul>${newVariants.join('')}</ul></section>` : '';
    const finalLoot = r.campaign?.finalLoot;
    const finalRewards = finalLoot ? `<section class="run-discoveries" aria-labelledby="run-final-loot-title">
      <h3 id="run-final-loot-title" class="eyebrow">Трофей последнего босса</h3><ul>
        ${finalLoot.rewards.map(reward => {
          const name = reward.kind === 'evo' ? EVOS[reward.evo].name : reward.kind === 'wup'
            ? WEAPONS[reward.id].name + ' · новый уровень' : PARTS[reward.id].name + ' МК-' + ROMAN[reward.rank];
          return `<li>${esc(name)}</li>`;
        }).join('')}
        <li>+${fmtInt(finalLoot.scrap)} лома</li></ul></section>` : '';
    const blueprint = r.blueprint;
    const build = blueprint ? `<section class="run-build" aria-labelledby="run-build-title">
      <div class="run-build__portrait"><canvas data-run-build-preview aria-hidden="true"></canvas></div>
      <div class="run-build__detail"><h3 id="run-build-title">Робот из вылазки</h3>
        <p>${esc(FORMS[r.form].name)} · орудия ${Object.values(blueprint.slots).filter(Boolean).length}/${MAX_WEAPONS}</p>
        <p>Откройте сборку, чтобы сохранить чертёж или испытать её снова.</p></div>
      <a class="btn run-build__link" href="${esc(workshopBlueprintHref(blueprint, G.sector.id))}" data-act="openRunBlueprint" target="_blank" rel="noopener">Открыть в конструкторе</a>
    </section>` : '';
    const shield = P.od.mode === CORE_SHIELD.id ?
      `<div class="protocol-readout"><b>${esc(CORE_SHIELD.name)}</b><span>Активаций за вылазку · ${P.od.count}</span></div>` : '';
    const campaign = r.campaign;
    const nextSector = campaign?.next ? campaignSector(campaign.next) : null;
    const bossTotal = campaign ? campaignBossSchedule(campaign.sector).length : 0;
    const mastery = campaign?.mastery;
    const result = campaign?.cleared ? (nextSector ? 'Карта пройдена' : 'Кампания завершена') : r.victory ? 'Протокол завершён' : r.withdrew ? 'Вылазка завершена' : 'Искра погасла';
    const resultStyle = r.victory ? 'win' : r.withdrew ? '' : 'lose';
    const campaignResult = campaign ? `<section class="campaign-result" aria-label="Итог карты">
      <div class="campaign-result-head"><b>Побеждено ${campaign.kills}/${bossTotal} боссов</b><progress value="${campaign.kills}" max="${bossTotal}" aria-label="Побеждённые боссы"></progress></div>
      <p>${nextSector ? `${campaign.unlocked ? 'Открыта карта' : 'Следующая карта'} · ${esc(nextSector.name)}` : campaign.cleared ? 'Вы прошли все карты Роя.' : 'Победите всех пяти боссов за одну вылазку.'}</p>
      ${mastery ? `<p class="campaign-mastery">Карта освоена на ${esc(G.robot.name)}.${mastery.unlocked ? '<span>Открыта «Калибровка наведения».</span>' : ''}</p>` : ''}
      <div class="row">${nextSector ? `<button class="btn primary" data-act="nextCampaign" data-id="${esc(nextSector.id)}" data-autofocus>Следующая карта ▸</button>` : ''}
        <button class="btn ${nextSector ? '' : 'primary'}" data-act="again" ${nextSector ? '' : 'data-autofocus'}>Повторить вылазку</button><button class="btn" data-act="toHangar">К картам</button>
      </div></section>` : '';
    const html = `<section class="screen overlay" id="scr-over"><div class="over-wrap">
      <div><div class="eyebrow">${esc(G.sector.name)} · ${esc(G.robot.name)}${G.threat ? ' · угроза ' + G.threat : ''}</div>
      <h2 class="over-title ${resultStyle}">${result}</h2>${G.endless && r.victory ? '<div class="eyebrow" style="margin-top:6px">Бесконечный режим завершён</div>' : ''}${r.rec ? '<div class="eyebrow" style="color:var(--gold);margin-top:6px">Новый рекорд сектора</div>' : ''}</div>
      ${campaignResult}
      <div class="kpis"><div class="kpi"><div class="l">Время</div><div class="v">${fmtTime(r.time)}</div></div><div class="kpi"><div class="l">Уровень</div><div class="v">${r.level}</div></div><div class="kpi"><div class="l">Уничтожено</div><div class="v">${fmtInt(r.kills)}</div></div><div class="kpi"><div class="l">Форма</div><div class="v">${FORMS[r.form].code}</div></div></div>
      ${build}
      ${newRewards}
      ${discoveries}
      ${finalRewards}
      <div class="two"><div class="sheet"><div class="in"><div class="eyebrow" style="margin-bottom:8px">Урон по источникам</div><div class="dmgtable">${rows || '<span class="lead">Нет данных</span>'}</div></div></div>
      <div class="sheet"><div class="in" style="display:flex;flex-direction:column;gap:10px"><div class="eyebrow">Добыча</div><div class="loot"><div>Собрано в бою: <b>${fmtInt(r.scrapRun)}</b></div><div>Бонус за забег: <b>${fmtInt(r.bonus)}</b></div><div>Итого лома: <b>${fmtInt(r.total)}</b> · на счету ${fmtInt(SAVE.scrap)}</div></div>${shield}${ach ? `<div class="eyebrow">Достижения</div><div class="loot">${ach}</div>` : ''}</div></div></div>
      ${!campaign ? `<div class="row"><button class="btn ${newRewards ? '' : 'primary'}" data-act="again" ${newRewards ? '' : 'data-autofocus'}>Ещё раз</button><button class="btn" data-act="toHangar">В ангар</button><button class="btn" data-act="toMenu">В меню</button></div>` : ''}
    </div></section>`;
    this.openModal('over', html);
    if (blueprint) workshopDraw(this.root.querySelector('[data-run-build-preview]'), blueprint, { static: true });
  },

  /* ---------- HUD ---------- */
  buildHud() {
    const hud = $('#hud');
    hud.innerHTML = `<div class="top">
        <div class="xpbar"><i id="h-xp"></i></div>
        <div class="hudrow">
          <div class="slots"><div class="slotrow" id="h-weap"></div><div class="slotrow" id="h-parts"></div></div>
          <span class="lvl">УР <b id="h-lvl">1</b></span>
          <div class="stats-r"><span class="chip k" id="h-kills">0</span><span class="chip s" id="h-scrap">0</span><button class="iconbtn pausebtn" data-hud="pause" aria-label="Пауза"><svg width="16" height="16" viewBox="0 0 16 16"><rect x="3" y="2" width="3.5" height="12" fill="#e8f2ff"/><rect x="9.5" y="2" width="3.5" height="12" fill="#e8f2ff"/></svg></button></div>
        </div>
      </div>
      <div class="timer" id="h-time" role="timer">00:00</div>
      <div class="campaign-hud" id="h-campaign" role="status" hidden></div>
      <div class="alertchip" id="h-alert" hidden><span>ТРЕВОГА РОЯ</span><b id="h-alertlv">II</b><span class="pips" id="h-alertpips"></span></div>
      <div class="bossbar" id="h-boss" hidden><span class="nm" id="h-bossname"></span><div class="bar"><i id="h-bossbar"></i><em style="left:33.3%"></em><em style="left:66.6%"></em></div><span class="bosscue" id="h-bosscue" hidden></span></div>
      <div class="buffchip" id="h-buff" hidden><span>ЭНЕРГОСЕТЬ</span><b>+25%</b><span id="h-bufft">30</span></div>
      <div id="h-operation" class="operation-hud" role="group" aria-label="Цели операции" hidden></div>
      <div class="objs" id="h-objs"></div>
      <div class="hpwrap" id="h-hpwrap"><div class="hplbl"><span>ПРОЧНОСТЬ</span><span id="h-hptxt">100</span></div><div class="hpbar"><i id="h-hp"></i></div></div>
      <div class="bottom"><div class="odwrap" id="h-odwrap"><div class="odlbl"><span><span id="h-odname">ОВЕРДРАЙВ</span> <span class="kbd-only">[E]</span></span><span id="h-odpct">0%</span></div><div class="odbar"><i id="h-od"></i></div><div class="dashreadout"><span>РЫВОК</span><div class="dashpips" id="h-dash"></div></div></div></div>
      <div class="touchbtns" id="touchbtns" hidden>
        <button class="tbtn" id="t-dash" aria-label="Рывок" aria-describedby="t-dash-count"><span class="dash-button-label">РЫВОК<span id="t-dash-count"></span></span></button>
        <button class="tbtn od" id="t-od" aria-label="Овердрайв"><svg viewBox="0 0 100 100"><circle cx="50" cy="50" r="47" fill="none" stroke="rgba(255,79,154,.25)" stroke-width="5"/><circle id="t-odring" cx="50" cy="50" r="47" fill="none" stroke="#ff4f9a" stroke-width="5" stroke-dasharray="295.3" stroke-dashoffset="295.3"/></svg><span id="t-odname">ОВЕРДРАЙВ</span></button>
      </div>
      <div class="hint" id="h-hint"></div>`;
    const H = this.hud;
    for (const id of ['h-xp', 'h-lvl', 'h-kills', 'h-scrap', 'h-time', 'h-campaign', 'h-boss', 'h-bossname', 'h-bossbar', 'h-bosscue', 'h-alert', 'h-alertlv', 'h-alertpips', 'h-buff', 'h-bufft', 'h-operation', 'h-od', 'h-odpct', 'h-odwrap', 'h-dash', 'h-weap', 'h-parts', 'h-hint', 't-od', 't-odring', 't-dash', 'h-objs', 'h-hp', 'h-hptxt', 'h-hpwrap']) H[id] = document.getElementById(id);
    H['h-odname'] = document.getElementById('h-odname');
    H['t-odname'] = document.getElementById('t-odname');
    H['t-dash-count'] = document.getElementById('t-dash-count');
    hud.addEventListener('click', e => { const b = e.target.closest('[data-hud]'); if (b && b.dataset.hud === 'pause') this.pause(); });
    const hold = (el, name) => {
      el.addEventListener('pointerdown', e => { e.preventDefault(); e.stopPropagation(); AUDIO.init(); INPUT.press(name); el.classList.add('down'); });
      el.addEventListener('pointerup', () => el.classList.remove('down'));
      el.addEventListener('pointercancel', () => el.classList.remove('down'));
    };
    hold(H['t-dash'], 'dash'); hold(H['t-od'], 'od');
  },
  onRunStart() {
    this.hpSig = ''; this.dashSig = ''; this.objT = 0;
    this.confirmQuit = false;
    this.clearTransformCards();
    $('#banner').classList.remove('show');
    $('#bosswarn').classList.remove('show');
    this.closeModal(); this.screen = null;
    const starter = P.weapons[0] && WEAPONS[baseOf(P.weapons[0])];
    this.battleEvolution = { part: starter?.part || PART_ORDER[0], nodes: new Map() };
    $('#hud').hidden = false;
    this.sig = ''; this.lastSec = -1;
    this.touchMode(INPUT.touchSeen || matchMedia('(pointer: coarse)').matches);
    const H = this.hud;
    const operation = operationProgress();
    H['h-operation'].hidden = !operation;
    this.operationHud = operation ? operationHudStatus(operation) : '';
    H['h-operation'].innerHTML = this.operationHud;
    this.updateRunTimer(0);
    this.updateCampaignHud();
    const shield = P.od.mode === CORE_SHIELD.id;
    const overdriveName = shield ? CORE_SHIELD.name : 'Овердрайв';
    H['h-odname'].textContent = H['t-odname'].textContent = overdriveName.toUpperCase();
    H['h-odwrap'].classList.toggle('core-shield', shield);
    H['t-od'].classList.toggle('core-shield', shield);
    H['t-od'].setAttribute('aria-label', overdriveName);
    H['h-hint'].textContent = INPUT.touchSeen || matchMedia('(pointer: coarse)').matches ? 'Ведите пальцем по экрану — движение. Орудия стреляют сами.' : 'WASD — движение · Пробел — рывок · E — овердрайв · орудия стреляют сами';
    H['h-hint'].style.opacity = 1;
    this.hintT = 9;
  },
  updateRunTimer(sec) {
    const operation = G.operation;
    const limit = operation?.spec.duration ?? G.benchmark?.spec.duration;
    const time = fmtTime(limit === undefined ? sec : Math.max(0, limit - sec));
    const context = operation ? 'До эвакуации ' : G.benchmark ? 'До конца испытания ' : 'Время вылазки ';
    this.hud['h-time'].textContent = time;
    this.hud['h-time'].setAttribute('aria-label', context + time);
  },
  updateCampaignHud() {
    const counter = this.hud['h-campaign'];
    const campaign = G.campaign;
    const text = campaign ? `Боссы ${campaign.kills}/${G.schedule.length}` : '';
    if (counter.hidden === Boolean(campaign)) counter.hidden = !campaign;
    if (counter.textContent !== text) counter.textContent = text;
  },
  frame(dt) {
    if (G.state === 'menu' || !P) return;
    const H = this.hud;
    if (!H['h-xp']) return;
    this.updateCampaignHud();
    H['h-xp'].style.transform = 'scaleX(' + clamp(P.xp / P.xpNext, 0, 1).toFixed(4) + ')';
    const sec = Math.floor(G.time);
    if (sec !== this.lastSec) {
      this.lastSec = sec;
      this.updateRunTimer(sec);
      H['h-lvl'].textContent = P.level;
      H['h-xp'].parentElement.hidden = H['h-lvl'].parentElement.hidden = Boolean(G.benchmark);
      H['h-kills'].textContent = '☠ ' + fmtNum(G.kills);
      H['h-scrap'].hidden = Boolean(G.benchmark || G.operation);
      H['h-scrap'].textContent = '⚙ ' + fmtNum(G.scrapRun);
    }
    const boss = G.enemies.find(e => e.boss && e.alive);
    const bs = G.surgeT > 0 ? Math.ceil(G.surgeT) : 0;
    if (this.buffSig !== bs) { this.buffSig = bs; H['h-buff'].hidden = !bs; if (bs) H['h-bufft'].textContent = bs + ' с'; }
    const al = G.alertLvl || 1;
    if (this.alertSig !== al + (boss ? 'b' : '')) {
      this.alertSig = al + (boss ? 'b' : '');
      H['h-alert'].hidden = al < 2 || !!boss;
      H['h-alertlv'].textContent = ROMAN[al];
      H['h-alertpips'].innerHTML = [1, 2, 3, 4, 5].map(i => `<i class="${i <= al ? 'on' : ''}"></i>`).join('');
      H['h-alert'].dataset.lv = al;
    }
    if (boss) {
      H['h-boss'].hidden = false;
      const opening = bossOpening(boss);
      const attack = campaignBossCue(boss) || bossAttackCue(boss);
      const cue = opening ? 'opening' : attack?.tone || '';
      const phase = boss.intro > 0 ? 'ВЫСАДКА' : boss.phaseT > 0 ? 'СМЕНА ФАЗЫ' : boss.phase > 1 ? 'ФАЗА ' + ROMAN[boss.phase] : '';
      const status = [boss.name, phase, opening?.label || attack?.label, boss.enraged ? 'ЯРОСТЬ' : '', boss.dmgRes ? 'ЩИТ' : ''].filter(Boolean).join(' · ');
      if (H['h-boss'].dataset.cue !== cue) H['h-boss'].dataset.cue = cue;
      if (H['h-bossname'].textContent !== status) H['h-bossname'].textContent = status;
      const showsCounter = opening && (boss.campaignAttack?.recovering || boss.ai.openingLabel || boss.bid === 'hammer' || boss.bid === 'hive' || boss.bid === 'sluice' || boss.bid === 'dockkeeper');
      const hint = showsCounter ? `Атакуйте · +${Math.round((opening.damage - 1) * 100)}% урона` : attack?.hint || '';
      const detail = H['h-bosscue'];
      const hideDetail = !hint;
      if (detail.hidden !== hideDetail) detail.hidden = hideDetail;
      if (detail.textContent !== hint) detail.textContent = hint;
      H['h-bossbar'].style.transform = 'scaleX(' + clamp(boss.hp / boss.maxHp, 0, 1).toFixed(4) + ')';
    } else H['h-boss'].hidden = true;
    const targetCharge = P.od.active ? 100 : overdriveCharge();
    const odq = clamp(P.od.meter / targetCharge, 0, 1), full = odq >= 1 && !P.od.active;
    H['h-od'].style.transform = 'scaleX(' + odq.toFixed(3) + ')';
    H['h-odpct'].textContent = P.od.active ? 'АКТИВЕН' : full ? 'ГОТОВ' : Math.floor(P.od.meter) + '%';
    H['h-odwrap'].classList.toggle('full', full);
    H['t-od'].classList.toggle('full', full);
    H['t-odring'].setAttribute('stroke-dashoffset', (295.3 * (1 - odq)).toFixed(1));
    // слоты
    const evos = eligibleEvos().map(e => e.w.id);
    const sig = P.weapons.map(w => `${w.id}/${w.lvl}/${w.variant || ''}`).join() + '|' +
      PART_ORDER.map(k => {
        const {rank, branch, variant} = P.parts[k];
        return `${rank}/${branch || ''}/${variant || ''}`;
      }).join() + '|' + evos.join();
    if (sig !== this.sig) {
      this.sig = sig;
      let ws = '';
      for (let i = 0; i < MAX_WEAPONS; i++) {
        const w = P.weapons[i];
        if (!w) { ws += '<div class="slot"></div>'; continue; }
        const variant = moduleVariant(weaponVariantGroup(w.id), w.variant);
        const label = [weaponDef(w).name, variant?.name].filter(Boolean).join(' · ');
        ws += `<div class="slot wslot ${w.evo ? 'evo' : ''} ${evos.includes(w.id) ? 'ready' : ''}" title="${esc(label)}"><img src="${SPR.icons[w.id]}" alt=""><i class="cd"></i>${slotVariantMark(variant)}<span class="lv">${w.evo ? '★' : w.lvl}</span></div>`;
      }
      H['h-weap'].innerHTML = ws;
      H['h-parts'].innerHTML = PART_ORDER.map(k => {
        const pr = P.parts[k];
        const variant = moduleVariant(partVariantGroup(k, pr.branch), pr.variant);
        const branch = PARTS[k].branches[pr.branch];
        const label = [branch?.name || PARTS[k].name, variant?.name].filter(Boolean).join(' · ');
        return `<div class="slot part" title="${esc(label)}"><img src="${SPR.icons['part_' + k]}" alt="" style="opacity:${pr.rank ? 1 : 0.35}">${branch ? `<span class="br" style="color:${branch.color}">${pr.branch}</span>` : ''}${slotVariantMark(variant)}<span class="lv">${pr.rank ? ROMAN[pr.rank] : ''}</span></div>`;
      }).join('');
    }
    const dashSig = P.dash.charges + '/' + P.dash.max;
    if (this.dashSig !== dashSig) {
      this.dashSig = dashSig;
      let dp = ''; for (let i = 0; i < P.dash.max; i++) dp += `<i class="${i < P.dash.charges ? 'on' : ''}"></i>`;
      H['h-dash'].innerHTML = dp;
      H['h-dash'].setAttribute('aria-label', 'Заряды рывка: ' + dashSig);
      H['t-dash-count'].textContent = dashSig;
      H['t-dash'].classList.toggle('ready', P.dash.charges > 0);
    }
    // прочность: полоса темнеет от бирюзовой к красной
    const hq = clamp(P.hp / P.stats.maxHp, 0, 1);
    H['h-hp'].style.transform = 'scaleX(' + hq.toFixed(3) + ')';
    H['h-hpwrap'].dataset.lv = hq < 0.3 ? 'low' : hq < 0.6 ? 'mid' : 'ok';
    const hpi = Math.ceil(P.hp);
    if (this.hpSig !== hpi + '/' + P.stats.maxHp) { this.hpSig = hpi + '/' + P.stats.maxHp; H['h-hptxt'].textContent = hpi + ' / ' + Math.round(P.stats.maxHp); }
    // перезарядка орудий: секторная тень на иконке убывает по часовой
    const cds = H['h-weap'].children;
    for (let i = 0; i < P.weapons.length && i < cds.length; i++) {
      const w = P.weapons[i], el = cds[i];
      if (w.t > (w._hl || 0) + 0.02) w._cm = w.t;
      w._hl = w.t;
      const f = w._cm > 0.25 ? clamp(w.t / w._cm, 0, 1) : 0;
      if (Math.abs((el._f || 0) - f) > 0.01) { el._f = f; el.style.setProperty('--cd', f.toFixed(3)); }
    }
    // цели: гнёзда, ретранслятор, ближайший босс — расстояние и стрелка направления (5 раз в секунду)
    this.objT = (this.objT || 0) - dt;
    if (this.objT <= 0) {
      this.objT = 0.2;
      H['h-objs'].innerHTML = objectivesHTML();
      if (G.operation) {
        const status = operationHudStatus(operationProgress());
        if (this.operationHud !== status) {
          this.operationHud = status;
          H['h-operation'].innerHTML = status;
        }
      }
    }
    if (this.hintT > 0) { this.hintT -= dt; if (this.hintT <= 0) H['h-hint'].style.opacity = 0; }
    if (this.toastT > 0) { this.toastT -= dt; if (this.toastT <= 0) this.nextToast(); }
  },
  drawPreviews(t) {
    const quiet = reduceGameMotion();
    for (const p of this.previews) {
      if (!p.cv.isConnected) continue;
      const freeze = quiet && Boolean(p.moving);
      drawRobotPreview(p.cv, p.look, freeze ? 0 : t, {
        anim: p.anim && !freeze, highlight: p.highlight, zoom: p.zoom, moving: freeze ? 0 : p.moving ?? 0,
      });
    }
    for (const cv of this.root.querySelectorAll('canvas[data-enemy], canvas[data-boss]')) {
      if (cv.dataset.done) continue;
      cv.dataset.done = 1;
      if (cv.dataset.enemy) drawEnemyPreview(cv, cv.dataset.enemy); else drawBossPreview(cv, cv.dataset.boss);
    }
  },

  /* ---------- баннеры ---------- */
  banner(t, s, col) {
    const b = $('#banner');
    b.innerHTML = `<span class="t c-${col || 'cyan'}">${esc(t)}</span>${s ? `<span class="s">${esc(s)}</span>` : ''}`;
    b.classList.remove('show'); void b.offsetWidth; b.classList.add('show');
  },
  tfBanner(part, rank, branch, def) {
    const b = $('#tfcard');
    const br = branch && rank >= 3 ? ' · ' + PARTS[part].branches[branch].name : '';
    b.innerHTML = `<div class="sheet"><div class="in"><span class="code">${PARTS[part].code} · ${esc(PARTS[part].name.toUpperCase())} МК-${ROMAN[rank]}${esc(br.toUpperCase())}</span><span class="nm">${esc(def.name)}</span><span class="ds">${esc(def.d)}</span><span class="stamp">ОТК<small>ПРИНЯТО</small></span></div></div>`;
    b.classList.remove('show'); void b.offsetWidth; b.classList.add('show');
  },
  mountCard(w) {
    const b = $('#tfcard'), d = weaponDef(w);
    b.innerHTML = `<div class="sheet"><div class="in"><span class="code">МОНТАЖ · ${wcode(baseOf(w))} → ${esc(SLOT_NAME[w.slot].toUpperCase())}</span><span class="nm">${esc(d.name)}</span><span class="ds">${esc(d.desc)}</span><span class="stamp">ОТК<small>ПРИНЯТО</small></span></div></div>`;
    b.classList.remove('show'); void b.offsetWidth; b.classList.add('show');
  },
  assemblyStep(label, index, count) {
    if (index === 1) this.clearTransformCards();
    const b = $('#tfcard');
    b.classList.add('montage');
    b.innerHTML = `<div class="sheet"><div class="in" role="status"><span class="code">МОНТАЖ ИЗ КОНТЕЙНЕРА · ${index}/${count}</span><span class="nm">${esc(label)}</span></div></div>`;
  },
  variantDrop(module, variant) {
    this.clearTransformCards();
    const card = $('#tfcard');
    const { color } = MODULE_RARITIES[variant.rarity];
    card.classList.add('montage');
    card.innerHTML = `<div class="sheet" style="border-color:${color}"><div class="in" role="status">
      <span class="code">${variantRarityMark(variant.rarity)} · ${esc(module)}</span>
      <span class="nm">${esc(variant.name)}</span><span class="ds">${esc(variant.gain)}</span>
    </div></div>`;
  },
  clearAssemblyCard() {
    const b = $('#tfcard');
    if (!b.classList.contains('montage')) return;
    b.classList.remove('montage');
    b.replaceChildren();
  },
  clearTransformCards() {
    for (const id of ['tfcard', 'formcard', 'evocard']) {
      const card = document.getElementById(id);
      card.classList.remove('show', 'montage');
      card.replaceChildren();
    }
  },
  formCard(f) {
    const b = $('#formcard');
    b.innerHTML = `<div class="box"><span class="ey">ФОРМА ${FORMS[f].code}</span><span class="ttl">${esc(FORMS[f].name.toUpperCase())}</span><span class="ds">${esc(FORMS[f].d || '')}</span></div>`;
    b.classList.remove('show'); void b.offsetWidth; b.classList.add('show');
  },
  evolveCard(wid, evo) {
    const b = $('#evocard');
    b.innerHTML = `<span class="ey">ЭВОЛЮЦИЯ ОРУДИЯ</span><span class="icons"><img src="${SPR.icons[wid]}" alt=""><span class="arr">▸▸</span><img src="${SPR.icons[evo]}" alt=""></span><span class="ttl">${esc(EVOS[evo].name)}</span><span class="ds">${esc(EVOS[evo].desc)}</span>`;
    b.classList.remove('show'); void b.offsetWidth; b.classList.add('show');
  },
  bossWarn(B) {
    const b = $('#bosswarn');
    b.innerHTML = `<div class="box"><span class="ey">⚠ ВНИМАНИЕ · КРУПНАЯ ЦЕЛЬ</span><span class="ttl">${esc(B.name)}</span><span class="ds">${esc(B.title)} · ${esc(B.d)}</span></div>`;
    b.classList.remove('show'); void b.offsetWidth; b.classList.add('show');
  },
  toast(a) { this.toastQ.push(a); if (this.toastT <= 0) this.nextToast(); },
  clearToasts() {
    this.toastQ.length = 0;
    this.toastT = 0;
    this.nextToast();
  },
  nextToast() {
    const a = this.toastQ.shift();
    const b = $('#toast');
    if (!a) { b.classList.remove('show'); b.replaceChildren(); return; }
    const unlock = achievementUnlockText(a);
    b.innerHTML = `<div class="sheet"><div class="in"><div><div class="ey">ДОСТИЖЕНИЕ${a.r ? ' · +' + a.r + ' ЛОМА' : ''}</div><div class="nm">${esc(a.name)}</div><div class="ds">${esc(a.d)}${unlock ? ' · ' + esc(unlock) : ''}</div></div></div></div>`;
    b.classList.remove('show'); void b.offsetWidth; b.classList.add('show');
    this.toastT = 3.5;
    AUDIO.sfx('reveal');
  },
};

// список целей в HUD: стрелка показывает направление от робота, рядом — расстояние или время
function objectivesHTML() {
  const out = [];
  const arrow = (x, y) => { const a = Math.atan2((y - P.y) * RENDER.k, x - P.x) * 180 / Math.PI; return `<i class="ar" style="transform:rotate(${a.toFixed(0)}deg)">➤</i>`; };
  const dist = (x, y) => Math.round(Math.hypot(x - P.x, y - P.y) / 10) + ' м';
  for (const e of G.enemies) if (e.alive && e.tid === 'nest') out.push({ d: d2(e.x, e.y, P.x, P.y), h: `<div class="obj nest${e.ai.mature ? ' mat' : ''}">${arrow(e.x, e.y)}<b>${e.ai.mature ? 'Гнездо · зрелое' : 'Гнездо Роя'}</b><span>${dist(e.x, e.y)}</span></div>` });
  out.sort((a, b) => a.d - b.d);
  for (const { x, y, name, supply } of sectorRouteObjectives())
    out.unshift({ h: `<div class="obj${supply ? ' relay' : ''}">${arrow(x, y)}<b>${esc(name)}</b><span>${dist(x, y)}</span></div>` });
  const R = G.relay;
  if (R && (R.st === 'idle' || R.st === 'cap')) {
    const reward = relayReward(R), seconds = Math.max(0, Math.ceil(RELAY.life - R.t));
    const status = R.st === 'cap' ? `${Math.round(R.prog * 100)}%` : `${dist(R.x, R.y)} · ${seconds} с`;
    const label = `Ретранслятор · ${reward ? `${reward.name} · ${reward.d}` : 'Захватите точку для получения награды.'}`;
    out.unshift({ h: `<div class="obj relay relay-preview" style="--c:${esc(reward?.color || '#ffd36b')}" title="${esc(label)}">${arrow(R.x, R.y)}${relayRewardIcon(reward)}<b>${reward ? esc(reward.short) : 'Ретранслятор'}</b><span>${status}</span></div>` });
  }
  const SCH = G.schedule || BOSS_SCHEDULE, nb = SCH[G.bossIdx];
  if (nb && !G.bossesAlive && nb.t - G.time < 60 && nb.t - G.time > 0) out.unshift({ h: `<div class="obj boss"><i class="ar">⚠</i><b>${esc(BOSSES[nb.id].name)}</b><span>через ${Math.ceil(nb.t - G.time)} с</span></div>` });
  return out.slice(0, 4).map(o => o.h).join('');
}
