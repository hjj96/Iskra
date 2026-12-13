'use strict';

(() => {
  const catalog = window.WorkshopCatalog;
  const renderer = window.WorkshopRender;
  const byId = id => document.getElementById(id);
  if (!catalog || !renderer) {
    byId('status').textContent = 'Не удалось загрузить каталог моделей. Откройте конструктор ещё раз.';
    return;
  }

  const zones = {
    head: ['Голова', 'Г', 'Шейный фланец входит в верхнюю плиту корпуса.'],
    core: ['Корпус', 'К', 'Тазовый фланец снизу, шея сверху и две боковые оси для плеч.'],
    arms: ['Руки', 'Р', 'Две оси выходят из боковин. Локоть соединяет плечо с предплечьем.'],
    legs: ['Ходовая', 'Х', 'Опора крепится к нижнему фланцу корпуса.'],
    back: ['Спина', 'С', 'Ранец садится на направляющие задней плиты.']
  };
  const hardpoints = {
    armL: ['Левая рука', 'Л', 'Модуль заменяет кисть. Диск и треугольник держатся на короткой вилке по оси руки.'],
    armR: ['Правая рука', 'П', 'Модуль заменяет кисть. Диск и треугольник держатся на короткой вилке по оси руки.'],
    shL: ['Левое плечо', 'Л', 'Держатель на оси левого наплечника несёт сменный блок.'],
    shR: ['Правое плечо', 'П', 'Держатель на оси правого наплечника несёт сменный блок.'],
    back: ['Спина', 'С', 'Выносная люлька принимает блок на задней плите.'],
    chest: ['Грудь', 'Г', 'Передний кронштейн расположен под реактором.']
  };
  const numerals = ['0', 'I', 'II', 'III', 'IV', 'V'];
  const rarityMarks = {standard:'○',rare:'▰',epic:'Ⅱ',legendary:'П'};
  const actions = {idle:'Покой',walk:'Ход',fire:'Огонь',transform:'Сборка'};
  const readyCamera = {yaw: -0.46, pitch: 0.39};
  const collectionKey = 'iskra.workshop.collection.v1';
  const draftKey = 'iskra.workshop.draft.v1';
  const shareKey = 'build';
  const clone = obj => JSON.parse(JSON.stringify(obj));
  const keys = obj => Object.keys(obj);
  const pickOne = values => values[Math.floor(Math.random() * values.length)];
  const benchmarks = typeof WORKSHOP_BENCHMARKS === 'undefined' ? [] : WORKSHOP_BENCHMARKS;
  const benchmarkSides = {a:'A', b:'B'};
  const benchmarkBuilds = {a:null, b:null};
  const benchmarkNumber = new Intl.NumberFormat('ru-RU', {maximumFractionDigits:1});
  let benchmarkRun = null;
  let state = catalog.normalize(catalog.newState());
  let runPreview = null;
  let tab = location.hash === '#map' ? 'map' : 'parts', part = 'arms', slot = 'armR';
  const mapRoutes = typeof WORKSHOP_ROUTE_EXAMPLES==='undefined' ? [] : WORKSHOP_ROUTE_EXAMPLES;
  const mapLayers = {bases:'Основы',parts:'Детали',weapons:'Орудия',families:'Семейства'};
  if (mapRoutes.length) mapLayers.routes='Маршруты';
  let mapLayer = 'bases', mapWeapon = 'blaster', mapWeaponSlot = null, mapFamily = null, mapRouteFocus = null, mapPrevious = null;
  let yaw = -0.52, pitch = 0.42, action = 'idle', combatSize = false, focused = false;
  let focusTarget = null, cameraTurn = null;
  let dirty = true, lastDraw = -Infinity, animationStart = performance.now(), noticeTimer = 0;
  const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)');
  let modelVisible = true;

  function storageGet(key, fallback) {
    try {
      const raw = localStorage.getItem(key);
      return raw ? JSON.parse(raw) : fallback;
    } catch { return fallback; }
  }

  function storageSet(key, value) {
    try {
      localStorage.setItem(key, JSON.stringify(value));
      return true;
    } catch { return false; }
  }

  function notice(message) {
    byId('status').textContent = message;
    clearTimeout(noticeTimer);
    noticeTimer = setTimeout(() => { byId('status').textContent = ''; }, 3800);
  }

  function parseBuild(raw) {
    if (typeof raw !== 'string' || raw.length > 24000) throw new Error('Неподходящий размер чертежа.');
    const input = raw.trim();
    let data;
    if (input.startsWith('{')) {
      data = JSON.parse(input);
    } else {
      const fragment = input.includes('#') ? input.slice(input.indexOf('#') + 1) : input;
      const token = new URLSearchParams(fragment).get(shareKey) || fragment;
      data = JSON.parse(new TextDecoder().decode(Uint8Array.from(atob(token.replace(/-/g, '+').replace(/_/g, '/')), char => char.charCodeAt(0))));
    }
    if (!data || !catalog.bases.some(base => base.id === data.base) || !data.parts || !data.slots) {
      throw new Error('В чертеже отсутствуют основа или узлы.');
    }
    return catalog.normalize(data);
  }

  function applyHash(fragment) {
    const params = new URLSearchParams(fragment.slice(1));
    const evolution = params.get('evolution');
    const trial = workshopEvolutionTrial(evolution) || WORKSHOP_ABILITY_TRIALS.find(item => item.id === params.get('trial'));
    if (!trial && !params.has(shareKey)) return false;
    try {
      state = params.has(shareKey) ? parseBuild(fragment) : catalog.normalize(trial.preset.state);
      const source = params.get('source'), groupId = params.get('group'), variantId = params.get('variant');
      const variant = source === 'variant' && moduleVariant(groupId, variantId);
      runPreview = source === 'run' || variant || trial ? {
        sector: catalog.sectors.find(item => item.id === (params.get('sector') || trial?.scene?.sector)),
        previousSector: runPreview?.previousSector || byId('trial-sector').value,
        variant: variant ? { group:groupId, id:variantId } : null,
        trial, evolution: trial?.scene ? evolution : null,
      } : null;
      if (trial) {
        if (trial.focus.startsWith('slot:')) { tab = 'slots'; slot = trial.focus.slice(5); }
        else { tab = 'parts'; part = trial.focus; }
      } else if (variant) {
        const group = MODULE_VARIANTS[groupId];
        if (group.kind === 'part') { tab = 'parts'; part = group.part; }
        else {
          const fitted = Object.keys(state.slots).find(key=>state.slots[key]?.id===group.weapon);
          if (fitted) { tab = 'slots'; slot = fitted; }
        }
      }
      return true;
    }
    catch { notice('Не удалось прочитать чертёж по ссылке.'); return false; }
  }

  function openDraft() {
    const draft = storageGet(draftKey, null);
    if (draft) {
      try { return parseBuild(JSON.stringify(draft)); }
      catch { /* The catalog provides a complete default build. */ }
    }
    return catalog.normalize(catalog.newState());
  }

  function setBuildHash(fragment) {
    try { history.replaceState(null, '', location.href.split('#')[0] + fragment); }
    catch { /* Offline file URLs can be read-only. */ }
  }

  function selectRunSector() {
    if (runPreview?.sector) byId('trial-sector').value = runPreview.sector.id;
  }

  if (!applyHash(location.hash)) state = openDraft();

  function button(label, pressed, callback, options = {}) {
    const item = document.createElement('button');
    item.type = 'button';
    item.textContent = label;
    if (typeof pressed === 'boolean') item.setAttribute('aria-pressed', String(pressed));
    if (options.title) item.title = options.title;
    if (options.name) item.setAttribute('aria-label', options.name);
    if (options.className) item.className = options.className;
    if (options.id) item.id = options.id;
    item.disabled = !!options.disabled;
    item.addEventListener('click', callback);
    return item;
  }

  function node(tag, cls, value) {
    const item = document.createElement(tag);
    if (cls) item.className = cls;
    if (value != null) item.textContent = value;
    return item;
  }

  function option(value, label) {
    const item = document.createElement('option');
    item.value = value;
    item.textContent = label;
    return item;
  }

  function selectField(id, title, choices, selected, onChange) {
    const field = node('div', 'field');
    const label = node('label', '', title);
    label.htmlFor = id;
    const select = node('select');
    select.id = id;
    choices.forEach(([value, text]) => select.append(option(value, text)));
    select.value = selected ?? '';
    select.addEventListener('change', () => onChange(select.value));
    field.append(label, select);
    return field;
  }

  function steps(title, choices, current, onSelect) {
    const field = node('div', 'field');
    const name = node('span', 'field-label', title);
    const group = node('div', 'rank-steps');
    group.setAttribute('role', 'group');
    group.setAttribute('aria-label', title);
    choices.forEach(([value, label]) => group.append(button(label, value === current, () => onSelect(value), {id:'step-' + value, name:title+' '+label})));
    field.append(name, group);
    return field;
  }

  function entry(heading, value) {
    const box = node('div', 'entry');
    box.append(node('small', '', heading), node('p', '', value));
    return box;
  }

  function variantPicker(id, groupId, selected, onChange, setup) {
    const group=MODULE_VARIANTS[groupId];
    const variants=group.variants.filter(item=>item.rarity!=='standard');
    const choices=[['',rarityMarks.standard+' '+MODULE_RARITIES.standard.name],...variants.map(item=>[
      item.id,rarityMarks[item.rarity]+' '+item.name+' · '+MODULE_RARITIES[item.rarity].name
    ])];
    const picker=selectField(id,'Вариант модуля',choices,selected,onChange);
    picker.classList.add('variant-picker');
    const select=picker.querySelector('select');
    select.setAttribute(group.kind==='weapon' ? 'data-weapon-variant' : 'data-part-variant',groupId);
    select.setAttribute('aria-describedby',id+'-summary');
    for (const [index, item] of variants.entries()) {
      select.options[index+1].style.color=MODULE_RARITIES[item.rarity].color;
    }
    const active=moduleVariant(groupId,selected);
    const tier=active?.rarity || 'standard';
    const rarity=MODULE_RARITIES[tier];
    picker.style.setProperty('--variant-color',rarity.color);
    const summary=node('div','variant-summary');
    summary.id=id+'-summary';
    const badge=node('p','variant-rarity');
    badge.dataset.rarity=tier;
    const mark=node('span','variant-shape');
    mark.setAttribute('aria-hidden','true');
    badge.append(mark,document.createTextNode(rarity.name));
    summary.append(badge);
    if (active && tier!=='standard') {
      const effect=node('dl','variant-effects');
      for (const [label,text] of [['Плюс',active.gain],['Компромисс',active.cost],['В забеге',active.unlock?.text]]) {
        if (text) effect.append(node('dt','',label),node('dd','',text));
      }
      summary.append(effect);
    }
    summary.append(node('p','variant-trial',setup || 'В мастерской все варианты доступны для примерки.'));
    picker.append(summary);
    return picker;
  }

  function commit(next, undoState = null) {
    const previous=state;
    const oldBack=state.parts.back;
    const oldTarget=selectedNode();
    const oldWeapon=oldTarget?.startsWith('slot:') && state.slots[oldTarget.slice(5)];
    state = catalog.normalize(next);
    mapPrevious=undoState;
    if(action==='transform') {
      const changedBack=selectedNode()==='back' && (oldBack.rank!==state.parts.back.rank || oldBack.branch!==state.parts.back.branch);
      const target=selectedNode();
      const newWeapon=target?.startsWith('slot:') && state.slots[target.slice(5)];
      const changedWeapon=newWeapon && (oldTarget!==target || oldWeapon?.id!==newWeapon.id || oldWeapon?.stage!==newWeapon.stage || oldWeapon?.evolution!==newWeapon.evolution);
      const before=previous.parts[target], after=state.parts[target];
      const changedSeated=seatedAssemblyTarget(target) && (oldTarget!==target || previous.base!==state.base ||
        before.rank!==after.rank || before.branch!==after.branch || before.variant!==after.variant);
      if(changedBack || changedWeapon || changedSeated) animationStart=performance.now();
    }
    if (runPreview) {
      if (runPreview.evolution) {
        const item = state.slots[runPreview.trial.focus.slice(5)];
        const evo = item?.stage === 4 ? weaponEvolutionId(item.id,item.evolution) : null;
        const trial = workshopEvolutionTrial(evo);
        if (trial?.focus === runPreview.trial.focus && EVOS[evo].from === EVOS[runPreview.evolution].from) {
          runPreview.evolution = evo;
          runPreview.trial = trial;
        }
      }
      const hash = workshopRunBlueprintHash(state, runPreview.sector?.id, runPreview.variant);
      const route = runPreview.evolution ? '&evolution=' + encodeURIComponent(runPreview.evolution)
        : runPreview.trial ? '&trial=' + runPreview.trial.id : '';
      setBuildHash(hash + route);
    } else {
      storageSet(draftKey, state);
      if (new URLSearchParams(location.hash.slice(1)).has(shareKey)) setBuildHash('');
    }
    refresh();
  }

  function edit(fn) {
    const next = clone(state);
    fn(next);
    commit(next);
  }

  function totalRanks() { return Object.values(state.parts).reduce((sum, item) => sum + item.rank, 0); }
  function selectedNode() {
    if(tab==='parts' || (tab==='map' && mapLayer==='parts')) return part;
    if(tab==='slots') return 'slot:'+slot;
    if(tab==='map' && mapLayer==='weapons') return 'slot:'+selectedMapSlot();
    if(tab==='map' && mapLayer==='routes') return mapRouteFocus;
    return null;
  }
  function branchFor(key, current) { return current.branch || keys(catalog.activeBranches(key))[0]; }
  function findBase() { return catalog.bases.find(base => base.id === state.base) || catalog.bases[0]; }

  function setPart(next, key, rank, branch) {
    const old=next.parts[key];
    next.parts[key]=partVariantRecord(key, rank, branch, branch===old.branch ? old.variant : undefined, old.finish);
  }

  function setRank(key, rank, next) {
    setPart(next,key,rank,rank>=3 ? branchFor(key,next.parts[key]) : null);
  }

  function zoneButton(id, glyph, name, kind, rank, active, choose) {
    const row = button('', active, choose, {className:'zone-row',id:'zone-'+id});
    row.append(node('span','zone-glyph',glyph), node('span','zone-title',name), node('span','zone-value',kind), node('span','rank-code',rank));
    return row;
  }

  function fitWeapon(next, target, id, stage) {
    if (id) {
      const current=Object.values(next.slots).find(item=>item?.id===id);
      for (const other of keys(next.slots)) {
        if (other!==target && next.slots[other]?.id===id) next.slots[other]=null;
      }
      const desiredStage = stage || current?.stage || 1;
      next.slots[target]={...current,id,stage:desiredStage};
      if (current?.stage !== desiredStage) delete next.slots[target].level;
    } else next.slots[target]=null;
  }

  function slotWeaponName(item) {
    return item.stage === 4 ? catalog.weaponEvolution(item.id,item.evolution).name : catalog.weapons[item.id].name;
  }

  function moduleDetail(title, target) {
    const detail = node('div', 'detail');
    const heading = node('div', 'module-detail-head');
    heading.append(node('h2', '', title));
    const exercise = workshopModuleExercise(state, target);
    if (exercise) {
      heading.append(button('Испытать модуль', null, () => launchModuleExercise(exercise), {
        id:'test-module', name:`Испытать модуль «${exercise.name}»`,
        title:exercise.scene?.name, className:'launch module-trial',
      }));
    }
    detail.append(heading);
    return detail;
  }

  function paintParts(panel) {
    const list = node('div','zone-list');
    Object.entries(zones).forEach(([key, [name, glyph]]) => {
      const item = state.parts[key];
      const family = catalog.parts[key][item.branch];
      list.append(zoneButton(key,glyph,name,family?.name || 'Базовая конструкция','МК-'+numerals[item.rank],key===part,() => {
        part=key; refresh();
      }));
    });
    const current = state.parts[part];
    const families = catalog.parts[part];
    const family = families[current.branch];
    const detail = moduleDetail(zones[part][0], part);
    const fields = node('div','fields');
    const active = catalog.activeBranches(part);
    const choices = [['','Базовая конструкция'], ...Object.entries(active).map(([code,item])=>[code,item.name])];
    if (family && !active[current.branch]) choices.push([current.branch,family.name+' · архив']);
    fields.append(selectField('branch','Направление',choices,current.branch,code => edit(next => {
      setPart(next,part,code ? Math.max(3,current.rank) : Math.min(2,current.rank),code || null);
    })));
    fields.append(steps('Ранг детали',numerals.map((label,i)=>[i,label]),current.rank,rank => edit(next=>setRank(part,rank,next))));
    const variantGroup=partVariantGroup(part,current.branch);
    if (variantGroup && current.rank>=MODULE_VARIANTS[variantGroup].minRank) {
      fields.append(variantPicker('part-variant',variantGroup,current.variant,id=>edit(next=>{
        next.parts[part].variant=id;
      })));
    }
    const source = WORKSHOP_READY_BUILDS.find(build => build.id === current.finish);
    const buildChoices = [['', source ? `Деталь «${source.name}»` : 'Выбрать деталь'],
      ...WORKSHOP_READY_BUILDS.map(build => [build.id, build.name])];
    const buildField = selectField('ready-part', 'Из сборки', buildChoices, '', id => {
      const build = WORKSHOP_READY_BUILDS.find(item => item.id === id);
      if (!build) return;
      edit(next => { next.parts[part] = {...build.state.parts[part]}; });
      notice(`Установлена деталь «${zones[part][0]}» из сборки «${build.name}».`);
    });
    buildField.querySelector('option').disabled = true;
    fields.append(buildField);
    detail.append(fields);
    const initialStages = catalog.baseStagesFor ? catalog.baseStagesFor(state.base,part) : catalog.baseStages[part];
    const stageText = current.rank < 3 ? initialStages[current.rank] : family?.stages[current.rank-3];
    if (stageText) detail.append(entry('МК-'+numerals[current.rank],stageText));
    let effect = catalog.partEffect(part,current.rank,current.branch);
    if (part === 'head' && current.branch === 'B' && current.rank === 5) {
      effect += ' Импульс МК-IV продолжает притягивать кристаллы раз в 40 с.';
    }
    if (effect) detail.append(entry('В бою',effect));
    const placementLabel=part==='back' && family ? 'Положение' : 'Посадка';
    detail.append(entry(placementLabel,family?.mount || zones[part][2]));
    panel.append(list,detail);
  }

  function paintSlots(panel) {
    const list = node('div','zone-list');
    Object.entries(hardpoints).forEach(([key,[name,glyph]]) => {
      const equipped=state.slots[key];
      list.append(zoneButton(key,glyph,name,equipped ? slotWeaponName(equipped) : 'Свободно',equipped ? numerals[equipped.stage] : '—',slot===key,()=>{slot=key;refresh();}));
    });
    const equipped=state.slots[slot];
    const weapon=equipped && catalog.weapons[equipped.id];
    const detail=moduleDetail(hardpoints[slot][0], 'slot:'+slot);
    const fields=node('div','fields');
    const choices=[['','Свободно'],...catalog.allowed[slot].map(key=>{
      const fitted=Object.keys(state.slots).find(id=>id!==slot && state.slots[id]?.id===key);
      const suffix=fitted ? ' · перенести ('+hardpoints[fitted][0].toLowerCase()+')' : '';
      return [key,catalog.weapons[key].name+suffix];
    })];
    if (equipped?.fieldMount) choices.push([equipped.id,weapon.name+' · боевое крепление']);
    fields.append(selectField('weapon','Орудие',choices,equipped?.id,id => edit(next=>fitWeapon(next,slot,id))));
    if (weapon) fields.append(steps('Ступень орудия',[1,2,3,4].map(i=>[i,numerals[i]]),equipped.stage,stage => edit(next=>fitWeapon(next,slot,equipped.id,stage))));
    const paths = weaponEvolutionIds(equipped?.id), evolution = equipped?.stage === 4 && catalog.weaponEvolution(equipped.id,equipped.evolution);
    if (evolution && paths.length > 1) {
      fields.append(selectField('weapon-evolution','Ветка эволюции',paths.map(id => [id,EVOS[id].name]),evolution.id,
        id => edit(next => { next.slots[slot].evolution = id; })));
    }
    if (equipped?.stage === 3) {
      const levels = Array.from({length: WEAPON_MAX_LEVEL}, (_, index) => index + 1)
        .filter(level => workshopWeaponLevelStage(level) === equipped.stage);
      const currentLevel = equipped.level ?? WORKSHOP_WEAPON_LEVELS[equipped.stage - 1];
      fields.append(selectField('weapon-level','Уровень для испытания',levels.map(level => [String(level), String(level)]),
        String(currentLevel), value => edit(next => { next.slots[slot].level = Number(value); })));
    }
    const variantGroup=weaponVariantGroup(equipped?.id);
    if (variantGroup && equipped.stage>=catalog.weaponVariantStage(equipped.id)) {
      fields.append(variantPicker('weapon-variant',variantGroup,equipped.variant,id=>edit(next=>{
        next.slots[slot].variant=id;
      })));
    }
    detail.append(fields);
    if (weapon) {
      const level = equipped.level ?? WORKSHOP_WEAPON_LEVELS[equipped.stage-1];
      const label = evolution ? 'IV · ' + evolution.name + (equipped.level ? ' · с ур. '+equipped.level : '')
        : 'Ступень '+numerals[equipped.stage]+' · уровень '+level;
      detail.append(entry(label,evolution?.model || weapon.stages[equipped.stage-1]));
      if (evolution || equipped.id === 'trigon') detail.append(entry('В бою',evolution?.desc || WEAPONS.trigon.desc));
    }
    const mount = equipped?.fieldMount ? 'Дополнительная площадка, занятая в вылазке.' : weapon?.mount;
    detail.append(entry('Посадка',hardpoints[slot][2]+(mount ? ' '+mount : '')));
    panel.append(list,detail);
  }

  function setTotal(next, desired, minimums={}) {
    let total=Object.values(next.parts).reduce((sum,item)=>sum+item.rank,0);
    while (total!==desired) {
      const add=total<desired;
      const available=keys(next.parts).filter(key=>add ? next.parts[key].rank<5 : next.parts[key].rank>(minimums[key] || 0));
      const delta=add ? 1 : -1;
      const key=available.sort((a,b)=>delta*(next.parts[a].rank-next.parts[b].rank))[0];
      if (!key) return;
      setRank(key,next.parts[key].rank+delta,next);
      total+=delta;
    }
  }

  function paintForms(panel) {
    const total=totalRanks();
    const family=catalog.forms[state.family];
    const section=node('div');
    section.append(node('h2','','Глобальная форма'));
    const choices=[['','Форма основы'],...familyChoices()];
    const fields=node('div','fields');
    fields.append(selectField('family','Семейство',choices,state.family,id => edit(next=>{
      next.family=id || null;
      if (id && total<9) setTotal(next,9);
    })));
    const formStage=total>=22 ? 22 : total>=15 ? 15 : total>=9 ? 9 : 0;
    fields.append(steps('Сумма рангов деталей · '+total,[[0,'0'],[9,'9'],[15,'15'],[22,'22']],formStage,wanted=>edit(next=>setTotal(next,wanted))));
    if (family && total>=15) {
      const a=family.pathA || 'Профиль A';
      const b=family.pathB || 'Профиль B';
      fields.append(selectField('path','Облик формы',[['A',String(a)],['B',String(b)]],state.path||'A',id=>edit(next=>{next.path=id;})));
    }
    section.append(fields,node('p','hint','Кнопка порога распределяет выбранную сумму по пяти деталям.'));
    if (family) {
      const active=Object.hasOwn(catalog.activeForms(),state.family);
      section.append(entry(active ? 'Сочетание в кампании' : 'Сочетание архивных деталей',catalog.familyParts(state.family).join(' + ')+' · обе детали от МК-III.'));
      section.append(node('p','hint','Профили меняют облик. Боевые бонусы формы начисляются за сумму рангов.'));
      const list=node('ul','stage-list');
      (state.path==='B' && family.altStages ? family.altStages : family.stages).forEach((text,i)=>{
        const line=node('li');line.append(node('b','',[9,15,22][i]),node('span','',text));list.append(line);
      });
      section.append(list);
    } else {
      section.append(entry('Форма основы','Облик зависит от суммы рангов. Семейство добавляет собственные крупные детали на порогах 9, 15 и 22.'));
    }
    panel.append(section);
  }

  function changeFromMap(change) {
    const next=clone(state);
    change(next);
    if (JSON.stringify(next)!==JSON.stringify(state)) commit(next,state);
  }

  function undoMapChange(event) {
    if (!mapPrevious) return;
    commit(mapPrevious);
    byId(event.currentTarget.id==='map-viewer-undo' ? 'scale' : 'map-layer-'+mapLayer).focus({preventScroll:true});
  }

  function mapChoice(id,label,description,active,choose) {
    const choice=button('',active,choose,{id,className:'map-choice'});
    choice.append(node('strong','',label),node('span','',description));
    return choice;
  }

  function paintMapBases(panel) {
    const grid=node('div','map-bases');
    for (const base of catalog.bases) {
      grid.append(mapChoice('map-base-'+base.id,base.name,base.role,state.base===base.id,()=>{
        changeFromMap(next=>{next.base=base.id;});
      }));
    }
    panel.append(grid);
  }

  function mapPartStages(key,branch,ranks) {
    const current=state.parts[part];
    const group=node('div','map-steps');
    group.setAttribute('role','group');
    group.setAttribute('aria-label',branch ? catalog.parts[part][branch].name : 'Базовые ранги');
    for (const rank of ranks) {
      group.append(button('МК-'+numerals[rank],current.rank===rank && current.branch===branch,()=>{
        changeFromMap(next=>setPart(next,part,rank,branch));
      },{id:'map-part-'+key+'-'+rank,name:group.getAttribute('aria-label')+' МК-'+numerals[rank]}));
    }
    return group;
  }

  function mapPartDescription(section,item,stages) {
    const effect=catalog.partEffect(part,item.rank,item.branch);
    section.append(node('p','map-note',stages[item.branch ? item.rank-3 : item.rank]));
    if (effect) section.append(node('p','map-effect',effect));
  }

  function paintMapParts(panel) {
    const current=state.parts[part];
    panel.append(selectField('map-zone','Часть корпуса',Object.entries(zones).map(([id,[name]])=>[id,name]),part,id=>{
      part=id;
      refresh();
    }));
    const base=node('section','map-card');
    base.append(node('h3','','Базовая конструкция'),mapPartStages('base',null,[0,1,2]));
    if (!current.branch) mapPartDescription(base,current,catalog.baseStagesFor(state.base,part));
    panel.append(base);
    const active=catalog.activeBranches(part);
    function branchCard(branch,family) {
      const card=node('section','map-card map-branch');
      card.append(node('h3','',family.name),mapPartStages(branch,branch,[3,4,5]));
      const fitted=current.branch===branch;
      if (fitted) {
        mapPartDescription(card,current,family.stages);
        card.append(node('p','map-note',family.mount));
      }
      const variantGroup=partVariantGroup(part,branch);
      if (variantGroup) {
        const minimum=MODULE_VARIANTS[variantGroup].minRank;
        const setup=fitted ? null : 'Выберите вариант, чтобы примерить эту деталь сразу на МК-'+numerals[minimum]+'.';
        card.append(variantPicker('map-part-variant-'+part+'-'+branch,variantGroup,fitted ? current.variant : null,id=>{
          changeFromMap(next=>{
            setPart(next,part,fitted ? Math.max(minimum,current.rank) : minimum,branch);
            next.parts[part].variant=id;
          });
        },setup));
      }
      const connected=keys(catalog.forms).filter(id=>catalog.familyRequirements(id).some(requirement=>requirement.part===part && requirement.branch===branch));
      if (connected.length) {
        const paths=node('div','map-links');
        paths.append(node('span','','Семейства'));
        for (const id of connected) {
          paths.append(button(catalog.forms[id].name,null,()=>{
            mapFamily=id;
            mapLayer='families';
            refresh();
            byId('map-family').focus({preventScroll:true});
          }));
        }
        card.append(paths);
      }
      return card;
    }
    for (const [branch,family] of Object.entries(active)) panel.append(branchCard(branch,family));
    const archived=Object.entries(catalog.parts[part]).filter(([branch])=>!Object.hasOwn(active,branch));
    if (archived.length) {
      const archive=node('details','map-card');
      archive.open=archived.some(([branch])=>branch===current.branch);
      archive.append(node('summary','','Архив деталей · '+archived.length),
        node('p','map-note','Доступны в конструкторе, испытаниях и старых чертежах.'));
      for (const [branch,family] of archived) archive.append(branchCard(branch,family));
      panel.append(archive);
    }
  }

  function mapWeaponSlots() {
    return keys(hardpoints).filter(id=>catalog.allowed[id].includes(mapWeapon) || state.slots[id]?.id===mapWeapon);
  }

  function selectedMapSlot() {
    const slots=mapWeaponSlots();
    if (slots.includes(mapWeaponSlot)) return mapWeaponSlot;
    return slots.find(id=>state.slots[id]?.id===mapWeapon) || slots.find(id=>!state.slots[id]) || slots[0];
  }

  function paintMapWeapons(panel) {
    panel.append(selectField('map-weapon','Орудие',Object.entries(catalog.weapons).map(([id,value])=>[id,value.name]),mapWeapon,id=>{
      mapWeapon=id;
      mapWeaponSlot=null;
      refresh();
    }));
    const target=selectedMapSlot();
    const slots=mapWeaponSlots();
    const occupied=state.slots[target];
    panel.append(selectField('map-slot','Совместимая площадка',slots.map(id=>{
      const item=state.slots[id];
      const equipment = item ? ' · '+catalog.weapons[item.id].name : ' · свободно';
      return [id,hardpoints[id][0]+equipment+(item?.id===mapWeapon && item.fieldMount ? ' · боевое крепление' : '')];
    }),target,id=>{
      mapWeaponSlot=id;
      refresh();
    }));
    if (occupied && occupied.id!==mapWeapon) panel.append(node('p','map-note','Примерка заменит орудие «'+catalog.weapons[occupied.id].name+'» на этой площадке.'));

    const weapon=catalog.weapons[mapWeapon];
    const evolution=catalog.weaponEvolution(mapWeapon);
    const [primary]=evolution.parts;
    const rank='МК-'+numerals[evolution.rank];
    const catalysts=evolution.parts.map(key=>zones[key][0]+' '+rank).join(' или ');
    const needsCatalyst=parts=>!evolution.parts.some(key=>parts[key].rank>=evolution.rank);
    panel.append(node('p','map-note','В кампании нужны уровень '+evolution.level+', '+catalysts+' и золотой контейнер босса.'));
    panel.append(node('p','map-note',weapon.mount));
    const variantGroup=weaponVariantGroup(mapWeapon);
    if (variantGroup) {
      const minimum=catalog.weaponVariantStage(mapWeapon);
      const fitted=Object.values(state.slots).find(item=>item?.id===mapWeapon);
      const ready=occupied===fitted && fitted?.stage>=minimum;
      const setup=ready ? null : 'Выберите вариант, чтобы примерить орудие на этой площадке со ступени '+numerals[minimum]+'.';
      panel.append(variantPicker('map-weapon-variant',variantGroup,ready ? fitted.variant : null,id=>{
        changeFromMap(next=>{
          fitWeapon(next,target,mapWeapon,Math.max(minimum,fitted?.stage || 0));
          next.slots[target].variant=id;
        });
      },setup));
    }
    const stages=node('div','map-ladder');
    for (let i=1;i<=weapon.stages.length;i++) {
      const active=occupied?.id===mapWeapon && occupied.stage===i;
      const level=(active ? occupied.level : null) ?? WORKSHOP_WEAPON_LEVELS[i-1];
      if (i<4) {
        stages.append(mapChoice('map-weapon-stage-'+i,numerals[i]+' · уровень '+level,weapon.stages[i-1],active,
          ()=>changeFromMap(next=>fitWeapon(next,target,mapWeapon,i))));
        continue;
      }
      const selected=active ? weaponEvolutionId(mapWeapon,occupied.evolution) : null;
      const extra=needsCatalyst(state.parts) ? ' Для примерки повысит ранг детали «'+zones[primary][0]+'» до '+rank+'.' : '';
      for (const [index,id] of weaponEvolutionIds(mapWeapon).entries()) {
        const path=EVOS[id], chosen=selected===id, origin=chosen && occupied.level ? ' · с ур. '+occupied.level : '';
        const key='map-weapon-stage-4'+(index ? '-'+id : '');
        stages.append(mapChoice(key,'IV · '+path.name+origin,(path.model || weapon.stages[3])+' '+path.desc+extra,chosen,()=>{
          changeFromMap(next=>{
            fitWeapon(next,target,mapWeapon,4);
            next.slots[target].evolution=id;
            if (needsCatalyst(next.parts)) setRank(primary,evolution.rank,next);
          });
        }));
      }
    }
    panel.append(stages);
  }

  function familyChoices() {
    const active=catalog.activeForms();
    return [...Object.entries(active).map(([id,family])=>[id,family.name]),
      ...Object.entries(catalog.forms).filter(([id])=>!Object.hasOwn(active,id)).map(([id,family])=>[id,family.name+' · архив'])];
  }

  function paintMapFamilies(panel) {
    const id=mapFamily || state.family || keys(catalog.activeForms())[0];
    panel.append(selectField('map-family','Семейство',familyChoices(),id,key=>{
      mapFamily=key;
      refresh();
    }));
    const family=catalog.forms[id];
    const requirements=catalog.familyRequirements(id);
    const total=totalRanks();
    const currentStage=total>=22 ? 22 : total>=15 ? 15 : total>=9 ? 9 : 0;
    const hasParts=requirements.every(req=>state.parts[req.part].branch===req.branch && state.parts[req.part].rank>=req.rank);
    panel.append(node('p','map-note',requirements.map(req=>zones[req.part][0]+' · '+catalog.parts[req.part][req.branch].name+' МК-'+numerals[req.rank]).join(' + ')));
    panel.append(node('p','map-note','Выбор стадии установит обе детали и распределит ранги до выбранного порога.'));
    panel.append(node('p','map-note','Профили меняют облик. Боевые бонусы формы начисляются за сумму рангов.'));
    function choose(stages,stageIndex,path) {
      const sum=[9,15,22][stageIndex];
      const active=state.family===id && hasParts && currentStage===sum && (stageIndex===0 || state.path===path);
      return mapChoice('map-family-'+path+'-'+sum,sum+' рангов',stages[stageIndex],active,()=>{
        changeFromMap(next=>{
          const minimums={};
          for (const req of requirements) {
            setPart(next,req.part,Math.max(req.rank,next.parts[req.part].rank),req.branch);
            minimums[req.part]=req.rank;
          }
          next.family=id;
          next.path=path;
          setTotal(next,sum,minimums);
        });
      });
    }
    const ladder=node('div','map-ladder');
    ladder.append(choose(family.stages,0,'A'));
    for (const [path,title,stages] of [['A',family.pathA,family.stages],['B',family.pathB,family.altStages]]) {
      const row=node('section','map-profile');
      row.append(node('h3','',title),choose(stages,1,path),choose(stages,2,path));
      ladder.append(row);
    }
    panel.append(ladder);
  }

  function paintMapRoutes(panel) {
    for (const [routeIndex,route] of mapRoutes.entries()) {
      const group=node('section','map-card');
      group.append(node('h3','',route.name),node('p','map-note',route.lesson));
      const variants=node('div','map-ladder');
      for (const [variantIndex,variant] of route.variants.entries()) {
        const preview=catalog.normalize(variant.state);
        const active=JSON.stringify(state)===JSON.stringify(preview);
        variants.append(mapChoice('map-route-'+routeIndex+'-'+variantIndex,variant.name,variant.tip,active,()=>{
          mapRouteFocus=variant.focus || null;
          changeFromMap(next=>Object.assign(next,preview));
          updateCameraControls();
        }));
      }
      group.append(variants);
      panel.append(group);
    }
  }

  const mapSections={
    bases:paintMapBases,parts:paintMapParts,weapons:paintMapWeapons,
    families:paintMapFamilies,routes:paintMapRoutes
  };

  function paintMap(panel) {
    const header=node('div','map-heading');
    header.append(node('h2','','Карта трансформаций'));
    if (mapPrevious) header.append(button('Отменить',null,undoMapChange,{id:'map-undo',name:'Отменить последнее изменение карты'}));
    const layers=node('div','map-layers');
    layers.setAttribute('role','group');
    layers.setAttribute('aria-label','Разделы карты');
    for (const [id,name] of Object.entries(mapLayers)) {
      layers.append(button(name,mapLayer===id,()=>{mapLayer=id;refresh();},{id:'map-layer-'+id}));
    }
    const chart=node('div','map-chart');
    mapSections[mapLayer](chart);
    panel.append(header,layers,chart);
  }

  function seatedAssemblyTarget(part) {
    return state.parts[part]?.rank > 0 && (part==='core' || part==='legs' && ['C','E'].includes(state.parts.legs.branch));
  }

  function updateCameraControls() {
    const selected = selectedNode();
    const backView=selected==='back' && BACK_STAGE_VIEWS[state.parts.back.branch];
    const backAssembly=action==='transform' && backView;
    const interruptView=selected==='legs' && state.parts.legs.branch==='F';
    const interruptAssembly=action==='transform' && interruptView;
    const weaponAssembly=action==='transform' && selected?.startsWith('slot:') && state.slots[selected.slice(5)];
    const seatedAssembly=action==='transform' && seatedAssemblyTarget(selected);
    const target = backAssembly ? 'assembly:'+state.parts.back.branch :
      focused && backView ? 'back:'+state.parts.back.branch :
      interruptView && (focused || interruptAssembly) ? 'legs:interrupt' : focused || weaponAssembly || seatedAssembly ? selected : null;
    if (target !== focusTarget) {
      if(backAssembly || weaponAssembly || interruptAssembly || seatedAssembly) animationStart=performance.now();
      focusTarget = target;
      cameraTurn = null;
      if (target) {
        const angles = {
          'slot:shR':[-.56,.38], 'slot:shL':[.56,.38],
          'slot:armR':[-.85,.35], 'slot:armL':[.85,.35],
          'slot:back':[2.66,.53], 'slot:chest':[-.37,.36],
          'legs:interrupt':[2.62,.48],
          back:[2.68,.58], head:[0,0], core:[-.45,.38], legs:[-.65,.46], arms:[-.72,.37]
        };
        const [endYaw,endPitch] = backView || angles[target];
        if (reducedMotion.matches) {
          yaw=endYaw; pitch=endPitch;
        } else {
          cameraTurn={start:performance.now(),yaw,pitch,delta:Math.atan2(Math.sin(endYaw-yaw),Math.cos(endYaw-yaw)),endPitch};
        }
      }
    }
    byId('tilt').setAttribute('aria-pressed',String(pitch>=0.9));
    const focusButton=byId('focus');
    focusButton.setAttribute('aria-pressed',String(focused));
    focusButton.title=focused ? 'Вернуться к общему виду' :
      selected==='head' ? 'Посмотреть голову анфас' : 'Приблизить выбранный узел';
    focusButton.disabled=!selected || combatSize;
    byId('scale').setAttribute('aria-pressed',String(combatSize));
    dirty=true;
  }

  function refresh() {
    const active=document.activeElement?.id;
    byId('run-preview').hidden = !runPreview;
    const edition = runPreview?.variant && moduleVariant(runPreview.variant.group, runPreview.variant.id);
    const trial = runPreview?.trial;
    byId('run-preview-title').textContent = trial ? trial.title : edition ? 'Примерка исполнения' : 'Сборка из вылазки';
    byId('run-preview-sector').textContent = [trial?.scene?.name, trial?.tip || edition?.name, !trial && runPreview?.sector?.name].filter(Boolean).join(' · ');
    byId('base').value=state.base;
    document.querySelectorAll('[data-tab]').forEach(b=>b.setAttribute('aria-pressed',String(b.dataset.tab===tab)));
    const panel=byId('inspector-content');
    panel.replaceChildren();
    if (tab==='parts') paintParts(panel);
    if (tab==='slots') paintSlots(panel);
    if (tab==='forms') { focused=false;paintForms(panel); }
    if (tab==='map') {
      if (!selectedNode()) focused=false;
      paintMap(panel);
    }
    const total=totalRanks();
    const stageName=total>=22?'Ω-Аватар':total>=15?'Колосс':total>=9?'Штурмовик':total>=4?'Боевая единица':'Прототип';
    byId('form-label').textContent=(total>=9 && catalog.forms[state.family] ? catalog.forms[state.family].name+' · ' : '')+stageName;
    byId('slot-count').textContent='Орудия '+Object.values(state.slots).filter(Boolean).length+' / '+keys(hardpoints).length;
    byId('map-viewer-undo').hidden=tab!=='map' || !mapPrevious;
    updateCameraControls();
    if (active && active!=='model') {
      const previous=byId(active);
      if (previous && previous!==document.activeElement) previous.focus({preventScroll:true});
    }
  }

  function randomize() {
    const next=catalog.newState();
    next.base=pickOne(catalog.bases).id;
    for (const key of keys(zones)) {
      const rank=1+Math.floor(Math.random()*5);
      next.parts[key]={rank,branch:rank>=3 ? pickOne(keys(catalog.activeBranches(key))) : null};
    }
    const used=new Set();
    const slots=keys(hardpoints);
    for (let i=slots.length-1;i>0;i--) {
      const j=Math.floor(Math.random()*(i+1));
      [slots[i],slots[j]]=[slots[j],slots[i]];
    }
    for (const key of slots) {
      const options=catalog.allowed[key].filter(id=>!used.has(id));
      if (options.length && (Math.random()<0.68 || used.size===0)) {
        const id=pickOne(options); used.add(id);
        next.slots[key]={id,stage:1+Math.floor(Math.random()*4)};
      } else next.slots[key]=null;
    }
    const sum=Object.values(next.parts).reduce((n,p)=>n+p.rank,0);
    const families=catalog.eligibleFamilies(next.parts,{includeArchived:false});
    next.family=sum>=9 && families.length && Math.random()<0.7 ? pickOne(families) : null;
    next.path=pickOne(['A','B']);
    commit(next);
    notice('Новая комбинация собрана.');
  }

  function showDialog(heading, readyPicker = false) {
    const d=byId('dialog');
    d.classList.toggle('ready-build-picker', readyPicker);
    byId('dialog-title').textContent=heading;
    const content=byId('dialog-content');content.replaceChildren();
    if (!d.open) d.showModal();
    return content;
  }

  function savedBuilds() {
    const value=storageGet(collectionKey,[]);
    return Array.isArray(value) ? value.filter(item=>item && typeof item.name==='string' && item.state?.parts && item.state?.slots) : [];
  }

  function benchmarkScenario() {
    return benchmarks.find(spec => spec.id === byId('benchmark-scenario').value);
  }

  function benchmarkBuildDetails(build) {
    const details = node('details', 'benchmark-loadout');
    details.append(node('summary', '', 'Состав сборки'));
    const list = node('ul');
    for (const [partId, item] of Object.entries(build.parts)) {
      if (!item.rank) continue;
      const branch = catalog.parts[partId]?.[item.branch];
      const variant = moduleVariant(partVariantGroup(partId, item.branch), item.variant);
      const label = branch?.name || zones[partId]?.[0];
      list.append(node('li', '', `${label} МК-${numerals[item.rank]}${variant ? ' · ' + variant.name : ''}`));
    }
    for (const item of Object.values(build.slots).filter(Boolean)) {
      const evolution = item.stage === 4;
      const label = slotWeaponName(item);
      const variant = moduleVariant(weaponVariantGroup(item.id), item.variant);
      const level = workshopSlotLevel(item.stage, item.level);
      list.append(node('li', '', `${label} · ур. ${level}${variant ? ' · ' + variant.name : ''}`));
    }
    details.append(list);
    return details;
  }

  function paintBenchmarkResults(spec) {
    const panel = byId('benchmark-results');
    const values = keys(benchmarkSides).map(side => benchmarkBuilds[side]?.results.get(spec.id));
    panel.replaceChildren();
    if (!values.some(Boolean)) return;
    const heading = node('h3', '', 'Результаты испытания');
    heading.id = 'benchmark-result-title';
    heading.tabIndex = -1;

    const format = value => benchmarkNumber.format(value);
    const outcome = {complete:'Цель выполнена', timeout:'Время вышло', defeat:'Робот выбыл'};
    const rows = [
      ['Исход', result => outcome[result.reason]],
      ['Время боя', result => format(result.seconds) + ' с'],
      ['Попадания', result => format(result.hits)],
      ['Урон по целям', result => format(result.damage)],
      ['Потеря прочности', result => format(result.hpLost)],
      ['Время контроля', result => format(result.controlTime) + ' с'],
      ['Уничтожено', result => format(result.kills)],
    ];
    if (spec.id === 'boss') rows.push(['Окна босса', result => `${result.openingsUsed} из ${result.openingsSeen}`]);
    if (spec.id === 'crossfire') rows.push(['Снарядов перехвачено', result => format(result.interceptions || 0)]);

    const table = node('table', 'benchmark-table');
    table.setAttribute('aria-labelledby', heading.id);
    const header = table.createTHead().insertRow();
    for (const label of ['Показатель', 'Сборка A', 'Сборка B']) {
      const cell = node('th', '', label);
      cell.scope = 'col';
      header.append(cell);
    }
    const body = table.createTBody();
    for (const [label, read] of rows) {
      const row = body.insertRow();
      const key = node('th', '', label);
      key.scope = 'row';
      row.append(key);
      for (const result of values) row.insertCell().textContent = result ? read(result) : '—';
    }
    const help = node('details', 'benchmark-loadout');
    help.append(node('summary', '', 'Как считаются показатели'), node('p', 'benchmark-note',
      'Попадания включают периодический урон. Урон и потеря прочности считаются по снятым очкам. Время контроля идёт, пока хотя бы одна цель ограничена в движении или атаке.'));
    if (spec.id === 'boss') help.append(node('p', 'benchmark-note', 'В строке «Окна босса» указано, в скольких из открывшихся окон удалось нанести урон.'));
    panel.append(heading, table, help);
  }

  function paintBenchmark() {
    const spec = benchmarkScenario();
    if (!spec) return;
    const active = document.activeElement?.id;
    byId('benchmark-description').textContent = `${spec.detail} До ${spec.duration} с.`;
    const list = byId('benchmark-builds');
    list.replaceChildren();
    for (const [side, letter] of Object.entries(benchmarkSides)) {
      const fitted = benchmarkBuilds[side];
      const card = node('section', 'benchmark-build');
      card.dataset.side = side;
      const heading = node('h3', '', `Сборка ${letter}`);
      heading.id = `benchmark-heading-${side}`;
      card.setAttribute('aria-labelledby', heading.id);
      card.append(heading);
      if (fitted) {
        const base = catalog.bases.find(item => item.id === fitted.build.base);
        const ranks = Object.values(fitted.build.parts).reduce((sum, item) => sum + item.rank, 0);
        const weapons = Object.values(fitted.build.slots).filter(Boolean).length;
        card.append(node('strong', 'benchmark-build-name', fitted.name), node('p', 'benchmark-note',
          `${fitted.name === base.name ? '' : base.name + ' · '}Ранги ${ranks} · Орудия ${weapons}`), benchmarkBuildDetails(fitted.build));
      } else {
        card.append(node('p', 'benchmark-note', 'Выберите сборку'));
      }
      const controls = node('div', 'benchmark-actions');
      controls.append(
        button('Взять текущую', null, () => assignBenchmarkBuild(side, state, findBase().name),
          {id:`benchmark-capture-${side}`, name:`Взять текущую сборку для ${letter}`}),
        button('Из библиотеки', null, () => showBenchmarkLibrary(side),
          {id:`benchmark-library-${side}`, name:`Выбрать сборку ${letter} из библиотеки`}),
        button(fitted?.results.has(spec.id) ? 'Повторить' : 'Запустить', null, () => launchBenchmark(side),
          {id:`benchmark-run-${side}`, name:`Испытать сборку ${letter}`, className:'launch', disabled:!fitted})
      );
      card.append(controls);
      list.append(card);
    }
    paintBenchmarkResults(spec);
    const previous = active && byId(active);
    if (previous && !previous.disabled) previous.focus({preventScroll:true});
  }

  function assignBenchmarkBuild(side, input, name) {
    const build = catalog.normalize(input);
    const signature = JSON.stringify(build);
    const old = benchmarkBuilds[side];
    const results = old?.signature === signature ? old.results : new Map();
    benchmarkBuilds[side] = {build, name, signature, results};
    byId('benchmark-status').textContent = `Сборка ${benchmarkSides[side]} готова к испытанию.`;
    paintBenchmark();
  }

  function showBenchmarkLibrary(side) {
    const content = showDialog(`Чертёж для сборки ${benchmarkSides[side]}`);
    const groups = [['Готовые сборки', WORKSHOP_READY_BUILDS], ['Другие чертежи', WORKSHOP_PRESETS], ['Сохранённые', savedBuilds()]];
    for (const [label, builds] of groups) {
      if (!builds.length) continue;
      const list = node('div', 'benchmark-library-list');
      list.setAttribute('role', 'group');
      list.setAttribute('aria-label', label);
      for (const item of builds) list.append(button(item.name, null, () => {
        try {
          const build = parseBuild(JSON.stringify(item.state));
          byId('dialog').close();
          assignBenchmarkBuild(side, build, item.name);
          byId(`benchmark-run-${side}`).focus();
        } catch { notice('Не удалось открыть этот чертёж.'); }
      }));
      content.append(node('h3', '', label), list);
    }
    if (!content.children.length) content.append(node('p', 'hint', 'В библиотеке пока нет чертежей.'));
    content.querySelector('button')?.focus();
  }

  function launchBenchmark(side) {
    const spec = benchmarkScenario();
    const fitted = benchmarkBuilds[side];
    if (benchmarkRun || !spec || !fitted) return;
    const letter = benchmarkSides[side];
    const launch = {result:null};
    benchmarkRun = launch;
    const status = byId('benchmark-status');
    status.textContent = '';
    const accept = result => {
      if (benchmarkRun !== launch || result?.scenario !== spec.id) return;
      if (!['complete', 'timeout', 'defeat'].includes(result.reason)) return;
      fitted.results.set(spec.id, result);
      launch.result = result;
    };
    try {
      const battle = renderer.testInGame(clone(fitted.build), spec.sector, {id:spec.id, onResult:accept});
      if (!battle) throw new Error('Benchmark unavailable');
      battle.addEventListener('close', () => queueMicrotask(() => {
        if (benchmarkRun !== launch) return;
        benchmarkRun = null;
        status.textContent = launch.result ? `Результат сборки ${letter} готов.` : fitted.results.has(spec.id)
          ? `Прогон ${letter} прерван. Предыдущий результат доступен.` : `Прогон ${letter} прерван.`;
        paintBenchmark();
        byId(launch.result ? 'benchmark-result-title' : `benchmark-run-${side}`)?.focus();
      }), {once:true});
    } catch {
      benchmarkRun = null;
      status.textContent = 'Не удалось запустить испытание.';
    }
  }

  function showSave() {
    const content=showDialog('Сохранить сборку');
    const form=node('form','dialog-form'), input=node('input');
    const label=node('label','','Название чертежа');
    label.htmlFor='save-name';input.id='save-name';input.maxLength=64;input.required=true;input.value=findBase().name+' · '+(catalog.forms[state.family]?.name || 'сборка');
    const save=node('button','primary','Сохранить на устройстве');save.type='submit';
    form.append(label,input,save);
    form.addEventListener('submit',e=>{
      e.preventDefault();
      const name=input.value.trim();
      if (!name) { input.focus();return; }
      const saved=savedBuilds();
      saved.unshift({id:Date.now().toString(36)+Math.random().toString(36).slice(2,8),name,state:clone(state)});
      if (storageSet(collectionKey,saved)) { byId('dialog').close();notice('Чертёж сохранён в сборках.'); }
      else { form.append(node('p','hint','Не удалось сохранить на устройстве. Скопируйте чертёж в разделе «Сборки».')); }
    });
    content.append(form);input.focus();input.select();
  }

  function exportText() {
    const token=workshopBlueprintCode(state);
    if (location.protocol==='http:' || location.protocol==='https:') return location.href.split('#')[0]+'#'+shareKey+'='+token;
    return shareKey+'='+token;
  }

  function showLibrary() {
    const content=showDialog('Библиотека сборок');
    content.append(button('Готовые сборки', null, showReadyBuilds));
    const group=node('div','preset-list');
    content.append(node('h3','','Другие чертежи'),group);
    for (const preset of WORKSHOP_PRESETS) {
      group.append(button(preset.name,null,()=>{
        commit(clone(preset.state));
        byId('dialog').close();
        notice('Открыта сборка «'+preset.name+'».');
      }));
    }
    content.append(node('h3','','Сохранённые'));
    const list=node('div','saves');
    const builds=savedBuilds();
    if (!builds.length) list.append(node('p','hint','Здесь появятся сохранённые на этом устройстве чертежи.'));
    builds.forEach(item=>{
      const row=node('div','save-item');
      const load=button(item.name,null,()=>{
        try { commit(parseBuild(JSON.stringify(item.state)));byId('dialog').close();notice('Открыт чертёж «'+item.name+'».'); }
        catch { notice('Не удалось открыть этот чертёж.'); }
      });
      const remove=button('×',null,()=>{
        if (remove.dataset.armed!=='yes') {
          remove.dataset.armed='yes';remove.textContent='Удалить';remove.setAttribute('aria-label','Подтвердить удаление '+item.name);return;
        }
        if (storageSet(collectionKey,savedBuilds().filter(s=>s.id!==item.id))) showLibrary();
        else notice('Не удалось удалить чертёж.');
      },{name:'Удалить '+item.name});
      row.append(load,remove);list.append(row);
    });
    content.append(list);
    const transfer=node('div','dialog-form');
    transfer.append(node('h3','','Обмен чертежами'));
    const form=node('form','dialog-form');
    const label=node('label','','Ссылка или код сборки');label.htmlFor='share-code';
    const area=node('textarea');area.id='share-code';area.value=exportText();area.spellcheck=false;
    const buttons=node('div','dialog-buttons');
    const copy=button('Скопировать текущую сборку',null,async()=>{
      area.value=exportText();
      try {
        await navigator.clipboard.writeText(area.value);
        notice('Чертёж скопирован.');
      } catch {
        area.focus();area.select();
        try { if (document.execCommand('copy')) { notice('Чертёж скопирован.');return; } } catch { /* Browser supports manual copy. */ }
        notice('Код выделен. Скопируйте его через меню устройства.');
      }
    });
    const apply=node('button','primary','Открыть вставленный чертёж');apply.type='submit';
    buttons.append(copy,apply);form.append(label,area,buttons);
    form.addEventListener('submit',e=>{
      e.preventDefault();
      try { commit(parseBuild(area.value));byId('dialog').close();notice('Чертёж открыт.'); }
      catch { area.setCustomValidity('Вставьте ссылку или полный код сборки.');area.reportValidity(); }
    });
    area.addEventListener('input',()=>area.setCustomValidity(''));
    transfer.append(form);content.append(transfer);
  }

  function selectReadyBuild(build) {
    if (runPreview?.previousSector) byId('trial-sector').value = runPreview.previousSector;
    runPreview = null;
    tab = 'parts';
    part = 'core';
    focused = false;
    cameraTurn = null;
    ({yaw, pitch} = build.camera || readyCamera);
    commit(clone(build.state));
    byId('dialog').close();
    notice(`Сборка «${build.name}» установлена.`);
  }

  function showReadyBuilds() {
    const content = showDialog('Готовые сборки', true);
    const grid = node('div', 'ready-build-grid');
    const previews = [];
    for (const build of WORKSHOP_READY_BUILDS) {
      const card = node('article', 'ready-build-card');
      card.dataset.build = build.id;
      card.style.setProperty('--build-color', build.color);
      const preview = node('canvas', 'ready-build-preview');
      preview.setAttribute('aria-hidden', 'true');
      const details = node('div', 'ready-build-details');
      details.append(node('h3', '', build.name), node('p', '', build.description));
      const controls = node('div', 'ready-build-actions');
      controls.append(
        button('Выбрать', null, () => selectReadyBuild(build), {name: `Выбрать сборку «${build.name}»`}),
        button('Испытать', null, () => launchBattle(build.state, build.sector), {name: `Испытать сборку «${build.name}»`, className: 'ready-build-fight'}),
      );
      card.append(preview, details, controls);
      grid.append(card);
      previews.push([preview, build]);
    }
    content.append(grid);
    requestAnimationFrame(() => {
      if (!grid.isConnected || !byId('dialog').open) return;
      for (const [preview, build] of previews) {
        renderer.draw(preview, build.state, {...(build.camera || readyCamera), action: 'idle', t: 0, static: true});
      }
    });
  }

  const canvas=byId('model');
  let pointer=null;
  function nudgeCamera(dx,dy) {
    cameraTurn=null;
    yaw=(yaw+dx)%(Math.PI*2);
    pitch=Math.max(0,Math.min(1.36,pitch+dy));
    updateCameraControls();
  }
  canvas.addEventListener('pointerdown',e=>{
    if (pointer || (e.pointerType==='mouse' && e.button!==0)) return;
    pointer={id:e.pointerId,x:e.clientX,y:e.clientY};
    canvas.setPointerCapture(e.pointerId);canvas.classList.add('dragging');
  });
  canvas.addEventListener('pointermove',e=>{
    if (pointer?.id!==e.pointerId) return;
    nudgeCamera((e.clientX-pointer.x)*0.013,(e.clientY-pointer.y)*0.009);
    pointer.x=e.clientX;pointer.y=e.clientY;
  });
  canvas.addEventListener('lostpointercapture',()=>{pointer=null;canvas.classList.remove('dragging');});
  canvas.addEventListener('keydown',e=>{
    const shifts={ArrowLeft:[-0.16,0],ArrowRight:[0.16,0],ArrowUp:[0,0.12],ArrowDown:[0,-0.12]};
    if (!shifts[e.key]) return;
    e.preventDefault();nudgeCamera(...shifts[e.key]);
  });
  byId('turn-left').addEventListener('click',()=>nudgeCamera(-Math.PI/8,0));
  byId('turn-right').addEventListener('click',()=>nudgeCamera(Math.PI/8,0));
  byId('tilt').addEventListener('click',()=>{cameraTurn=null;pitch=pitch>=0.9?0.42:1.12;updateCameraControls();});
  byId('focus').addEventListener('click',()=>{focused=!focused;updateCameraControls();});
  byId('scale').addEventListener('click',()=>{combatSize=!combatSize;if (combatSize) focused=false;updateCameraControls();});
  byId('map-viewer-undo').addEventListener('click',undoMapChange);
  byId('run-preview-close').addEventListener('click',()=>{
    byId('trial-sector').value = runPreview?.previousSector || catalog.sectors[0].id;
    runPreview = null;
    state = openDraft();
    mapPrevious = null;
    setBuildHash('');
    refresh();
    byId('base').focus({preventScroll:true});
  });
  async function launchBattle(build, sector, benchmark = null, moduleTrial) {
    try { await renderer.testInGame(clone(build), sector, benchmark, moduleTrial); }
    catch { notice('Не удалось открыть боевое испытание.'); }
  }

  function launchModuleExercise(exercise) {
    const {build, name, scene, target} = exercise;
    const benchmark = scene ? {
      id:scene.id, fromBlueprint:true,
      onResult:result=>{
        const value = n => benchmarkNumber.format(n);
        const summary = scene.id === 'crossfire'
          ? `Потеря прочности ${value(result.hpLost)}${result.interceptions ? ' · Перехвачено '+value(result.interceptions) : ''}`
          : `Урон ${value(result.damage)} · Попадания ${value(result.hits)}`;
        notice(`${name} · ${summary}`);
      },
    } : null;
    launchBattle(build, scene?.sector || byId('trial-sector').value, benchmark, {name,target});
  }

  function launchTrial() {
    if (!runPreview) storageSet(draftKey,state);
    const sector = byId('trial-sector').value, trial = runPreview?.trial, scene = trial?.scene;
    const benchmark = scene?.sector === sector ? {
      id: scene.id, fromBlueprint: true,
      onResult: result => notice(trial.title + ' · ' + (scene.id === 'crossfire'
        ? `Перехвачено ${benchmarkNumber.format(result.interceptions || 0)} · потеря прочности ${benchmarkNumber.format(result.hpLost)}`
        : `Урон ${benchmarkNumber.format(result.damage)} · попаданий ${benchmarkNumber.format(result.hits)}`)),
    } : null;
    launchBattle(state, sector, benchmark);
  }
  byId('test').addEventListener('click', launchTrial);
  const compareButton = byId('compare-builds');
  const benchmarkDialog = byId('benchmark-dialog');
  const sceneControl = byId('benchmark-scenario');
  for (const spec of benchmarks) sceneControl.append(option(spec.id, spec.name));
  compareButton.hidden = !benchmarks.length;
  compareButton.addEventListener('click', () => {
    paintBenchmark();
    benchmarkDialog.showModal();
    byId('benchmark-title').focus();
  });
  byId('benchmark-close').addEventListener('click', () => benchmarkDialog.close());
  sceneControl.addEventListener('change', () => {
    byId('benchmark-status').textContent = '';
    paintBenchmark();
  });
  byId('random').addEventListener('click',randomize);
  byId('ready-builds').addEventListener('click',showReadyBuilds);
  byId('library').addEventListener('click',showLibrary);
  byId('save').addEventListener('click',showSave);
  byId('close-dialog').addEventListener('click',()=>byId('dialog').close());
  byId('dialog').addEventListener('click',e=>{if(e.target===byId('dialog')){const b=e.target.getBoundingClientRect();if(e.clientX<b.left || e.clientX>b.right || e.clientY<b.top || e.clientY>b.bottom) e.target.close();}});
  for (const b of catalog.bases) byId('base').append(option(b.id,b.name));
  for (const sector of catalog.sectors) byId('trial-sector').append(option(sector.id,sector.name));
  selectRunSector();
  byId('base').addEventListener('change',e=>edit(next=>{next.base=e.target.value;}));
  byId('tabs').addEventListener('click',e=>{
    const target=e.target.closest('[data-tab]');
    if (!target) return;
    tab=target.dataset.tab;refresh();
  });
  for (const [id,name] of Object.entries(actions)) {
    byId('actions').append(button(name,id===action,()=>{
      action=id;animationStart=performance.now();
      updateCameraControls();
      for (const b of byId('actions').children) b.setAttribute('aria-pressed',String(b.id==='pose-'+id));
      dirty=true;
    },{id:'pose-'+id}));
  }
  window.addEventListener('hashchange',()=>{
    if (!applyHash(location.hash)) return;
    mapPrevious = null;
    if (runPreview) selectRunSector();
    else storageSet(draftKey,state);
    refresh();
  });
  window.addEventListener('iskra:open-run-blueprint',event=>{
    if (!applyHash(event.detail) || !runPreview) return;
    mapPrevious = null;
    setBuildHash(event.detail);
    selectRunSector();
    refresh();
    byId('base').focus({preventScroll:true});
  });
  window.addEventListener('iskra:open-map',()=>{
    tab='map';
    focused=false;
    refresh();
  });
  window.addEventListener('resize',()=>{dirty=true;});
  if ('ResizeObserver' in window) new ResizeObserver(()=>{dirty=true;}).observe(canvas);
  if ('IntersectionObserver' in window) new IntersectionObserver(([entry])=>{
    modelVisible=entry.isIntersecting;
    if (modelVisible) dirty=true;
  }).observe(canvas);
  reducedMotion.addEventListener('change',()=>{dirty=true;});
  document.addEventListener('visibilitychange',()=>{dirty=true;});

  function frame(now) {
    if (cameraTurn) {
      const u=Math.max(0,Math.min(1,(now-cameraTurn.start)/240)), eased=u*u*(3-2*u);
      yaw=cameraTurn.yaw+cameraTurn.delta*eased;
      pitch=cameraTurn.pitch+(cameraTurn.endPitch-cameraTurn.pitch)*eased;
      if (u>=1) { cameraTurn=null; updateCameraControls(); }
      dirty=true;
    }
    const target=selectedNode();
    const quietAssembly=reducedMotion.matches && action==='transform' && seatedAssemblyTarget(target);
    const shouldAnimate = action==='idle'
      ? !reducedMotion.matches && now-lastDraw>=50
      : now-lastDraw>=32 && (!quietAssembly || lastDraw<animationStart+820);
    if (modelVisible && !document.hidden && !byId('dialog').open && !benchmarkDialog.open && !byId('workshop-battle') && (dirty || shouldAnimate)) {
      renderer.draw(canvas,state,{
        yaw,pitch,t:action==='idle' && reducedMotion.matches ? 0 : (now-animationStart)/1000,view:pitch>=0.9?'top':'front',
        mode:combatSize?'combat':'studio',highlight:focused?target:null,
        zoom:focused?1.7:1,focus:focused?target:null,action,transformPart:target,reducedMotion:reducedMotion.matches
      });
      dirty=false;lastDraw=now;
    }
    requestAnimationFrame(frame);
  }

  refresh();
  requestAnimationFrame(frame);
})();
