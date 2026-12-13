'use strict';

const CAMPAIGN_SECTORS = ['rust', 'cryo', 'neon', 'orbit', 'hive'];
const CAMPAIGN_BOSS_TIMES = [180, 360, 540, 720, 900];
const CAMPAIGN_PACING = [0.64, 0.73, 0.82, 0.9, 1];
const CAMPAIGN_RARITY_ODDS = {
  1: { rare: 12, epic: 2.5, legendary: 0.5 },
  2: { rare: 28, epic: 6, legendary: 1.5 },
  3: { rare: 34, epic: 14, legendary: 4 },
  4: { rare: 28, epic: 20, legendary: 12 },
  5: { rare: 28, epic: 22, legendary: 10 },
};
const CAMPAIGN_DRY_FOURTH_ODDS = { rare: 40, epic: 26, legendary: 14 };
const CAMPAIGN_FIELD_RARITY_ODDS = {
  cache: { rare: 0.9, epic: 0.16, legendary: 0.04 },
  elite: { rare: 1.75, epic: 0.45, legendary: 0.10 },
};

// Every sector fields five different chassis. Their extra attack complements
// the familiar attack cycle, so an earlier victory teaches a later fight.
const CAMPAIGN_BOSSES = {
  rust: [
    { id: 'hammer', name: 'Молот', tactic: 'crater', hpMul: 0.7, dmgMul: 0.85, signature: false,
      nativeLabel: 'Таран и разлом', nativeHint: 'Уходите поперёк полосы. Заманите Молота под удар пресса, чтобы прервать таран.',
      phaseNotes: ['Два тарана подряд. Пресс может прервать серию.', 'После тарана остаётся горячая колея. Разлом бьёт по трём меткам.'] },
    { id: 'dockkeeper', name: 'Сборщик лома', tactic: 'reinforcements', reinforcement: 'bug', hpMul: 0.8,
      stance: { range: 174, orbit: 0.30, speed: 0.88 },
      phaseNotes: ['Сильнее тянет гарпуном. Закрывает две створки подряд.', 'Гарпун шире. После трёх створок привод открыт.'],
      signature: {
        label: 'ГАРПУН', hint: 'Сойдите с полосы. Гарпун подтягивает к Сборщику.',
        warning: 1.24, activeTime: 0.29, recovery: 1.46, cooldown: 11.6, accent: '#e6cbff', damageScale: 0.72,
        openingLabel: 'ЛЕБЁДКА ОТКРЫТА', openingDamage: 1.29,
        plan({ boss, distance, phase, lane }) {
          const length = Math.max(125, distance + 58 - boss.r);
          return [[lane(boss, boss.r, 0, 0, length, 33 + phase * 5)]];
        },
        onHit(e, attack) {
          const gap = Math.hypot(P.x - e.x, P.y - e.y) - e.r - P.r - 14;
          attack.pullRemaining = Math.max(0, Math.min(gap, 42 + (e.phase || 1) * 10));
          if (attack.pullRemaining > 0) FX.sparks(P.x, bodyY(P), 5, attack.profile.accent, 120);
        },
        motion(e, attack, dt) {
          if (!attack.fired || !(attack.pullRemaining > 0)) return;
          const gap = Math.hypot(P.x - e.x, P.y - e.y) - e.r - P.r - 14;
          if (gap <= 0 || P.dash.t > 0 || P.od.active || P.split) { attack.pullRemaining = 0; return; }
          const distance = Math.min(gap, attack.pullRemaining, (42 + (e.phase || 1) * 10) * dt / 0.22);
          const x = P.x, y = P.y;
          campaignPullPlayer(e.x, e.y, distance);
          FX.beam(e.x, bodyY(e), P.x, bodyY(P), 1.4, 0.045, attack.profile.accent);
          attack.pullRemaining = Math.hypot(x - P.x, y - P.y) + 0.01 < distance ? 0 : attack.pullRemaining - distance;
        },
      } },
    { id: 'warden', name: 'Прожигатель', tactic: 'rail', hpMul: 0.9,
      stance: { range: 217, orbit: -0.23, speed: 0.76 },
      phaseNotes: ['Два разряда подряд. Шов остывает медленнее.', 'Три разряда веером. Горячий шов стал шире.'],
      signature: {
        label: 'РАСКАЛЁННЫЙ ШОВ', hint: 'Выйдите из полосы. Обходите шов и после вспышки.',
        warning: 1.29, recovery: 1.62, cooldown: 11.7, accent: '#ffac63', damageScale: 0.72,
        openingLabel: 'РАДИАТОР ОТКРЫТ', openingDamage: 1.26,
        plan({ boss, distance, phase, lane }) {
          const seam = lane(boss, boss.r * 0.85, 0, 0, Math.max(210, distance + 88 - boss.r), 32 + phase * 6);
          seam.field = { time: 2.45 + phase * 0.30, harm: 0.39, color: '#ff8e69' };
          return [[seam]];
        },
      } },
    { id: 'serpent', name: 'Свалочный змей', tactic: 'ring', speedMul: 0.93,
      stance: { range: 151, orbit: 0.56, speed: 0.88 },
      phaseNotes: ['Змей обходит кольцо в другую сторону.', 'Кольцо шире. Уходите дальше от кромки.'],
      signature: {
        label: 'ЗМЕИНАЯ ПЕТЛЯ', hint: 'Шагните внутрь кольца или за внешний край.',
        warning: 1.23, activeTime: 1.58, recovery: 1.49, cooldown: 11.9, accent: '#cde98a', damageScale: 0,
        suppressSegmentContact: true,
        openingLabel: 'ЖВАЛА РАЗЖАТЫ', openingDamage: 1.32,
        plan({ boss, heading, distance, phase, band }) {
          const reach = clamp(distance * 0.5, 65, phase === 3 ? 146 : 128);
          const direction = phase === 2 ? -1 : 1;
          const start = heading + Math.PI;
          for (const radius of [reach, reach * 0.83, reach * 0.68]) {
            const loop = band(boss, radius, 0, radius, phase === 3 ? 32 : 27);
            let x = boss.x, y = boss.y;
            let clear = true;
            // Test the whole locked orbit with clearance for the arc between adjacent samples.
            for (let i = 1; i <= 24; i++) {
              const a = start + direction * TAU * i / 24;
              const tx = loop.x + Math.cos(a) * radius, ty = loop.y + Math.sin(a) * radius;
              const len = Math.hypot(tx - x, ty - y);
              if (hammerWallLimit({ x, y, r: boss.r + 2 }, (tx - x) / len, (ty - y) / len, len) < len) { clear = false; break; }
              x = tx; y = ty;
            }
            if (!clear) continue;
            loop.track = { radius, start, direction };
            return [[loop]];
          }
          return [];
        },
        motion(e, attack, dt) {
          const loop = attack.shapes[0], { radius, start, direction } = loop.track;
          const progress = clamp((attack.t - attack.dur) / attack.profile.activeTime, 0, 1);
          const angle = start + direction * TAU * progress;
          const tangent = angle + direction * Math.PI / 2;
          const aim = e.ai.ang ?? tangent;
          e.ai.ang = aim + angDiff(aim, tangent) * Math.min(1, dt * 14);
          if (!attack.fired) return;
          const oldX = e.x, oldY = e.y;
          moveCampaignBoss(e, loop.x + Math.cos(angle) * radius, loop.y + Math.sin(angle) * radius);
          if (attack.contactMade || !campaignShapeContains(loop, P.x, P.y)) return;
          if (segD2(P.x, P.y, oldX, oldY, e.x, e.y) >= (loop.r - radius) ** 2) return;
          attack.contactMade = true;
          hurtPlayer(e.dmg * 0.92, e);
        },
      } },
    { id: 'hive', name: 'Ржавый улей', tactic: 'cross',
      stance: { range: 152, orbit: -0.10, speed: 0.72 },
      phaseNotes: ['Безопасная ячейка переходит на другую сторону. Спираль выпускает три луча.', 'Решётка сужает проходы. Следите за полосой тарана.'],
      signature: {
        label: 'РЕШЁТКА СОТ', hint: 'Войдите в бирюзовую ячейку, чтобы усилить ответный огонь.',
        warning: 1.32, interval: 0.86, recovery: 1.76, cooldown: 13.1, accent: '#ffd084',
        openingLabel: (e, attack) => attack.inCell ? 'СОТЫ ПЕРЕГРУЖЕНЫ' : 'КОЛЛЕКТОР ОБНАЖЁН',
        openingDamage: (e, attack) => attack.inCell ? 1.45 : 1.24,
        plan({ player, phase, lane, safe }) {
          const side = phase === 2 ? -1 : 1;
          const cell = safe(player, -55, side * 44, 19);
          const transverse = [-105, 69].map(along => lane(player, along, -124, Math.PI / 2, 248, 28 + phase * 3));
          const longitudinal = [-88, 0, 88].map(offset => lane(player, -131, offset, 0, 262, 31 + phase * 3));
          return [[...transverse, cell], [...longitudinal, cell]];
        },
        onBeat(e, attack) {
          if (attack.index !== attack.beats.length - 1) return;
          const cell = attack.shapes.at(-1);
          attack.inCell = d2(P.x, P.y, cell.x, cell.y) < cell.r ** 2;
          if (attack.inCell) FX.ering(cell.x, cell.y, 9, cell.r + 4, 0.28, '#91f5e8', 2.1);
        },
      } },
  ],
  cryo: [
    {
      id: 'serpent', name: 'Ледяной змей', tactic: 'rail', hpMul: 0.68, dmgMul: 0.85, speedMul: 0.9,
      stance: { range: 168, orbit: 0.58, speed: 0.93 },
      phaseNotes: ['Борозды держатся дольше.', 'После средней полосы треснет лёд впереди.'],
      signature: {
        label: 'ЛЕДЯНЫЕ БОРОЗДЫ', hint: 'Голубые борозды тормозят. Перед ударом уйдите в просвет у средней полосы.',
        warning: 1.26, interval: 0.79, recovery: 1.21, cooldown: 12.8, accent: '#a2e8ff',
        openingLabel: 'ТРЕЩИНА НА СПИНЕ', openingDamage: 1.26,
        plan({ player, phase, lane, circle }) {
          const rails = [-76, 76].map(side => ({
            ...lane(player, -108, side, 0, 228, 34 + phase * 2), hits: false,
            field: { time: 1.75 + phase * 0.34, slow: 0.27, color: '#78d9ff' },
          }));
          const beats = [rails, [lane(player, -110, 0, 0, 231, 42 + phase * 2)]];
          if (phase === 3) beats.push([circle(player, 68, 0, 48)]);
          return beats;
        },
      },
    },
    {
      id: 'hammer', name: 'Ледокол', tactic: 'ring', hpMul: 0.84,
      stance: { range: 86, orbit: 0, speed: 1.04 },
      phaseNotes: ['След держится дольше после заноса.', 'Колея удлинилась. Атакуйте корму, обойдя след сбоку.'],
      signature: {
        label: 'ЗАНОС ЛЕДОКОЛА', hint: 'Уйдите поперёк колеи. Обойдите ледяной след и атакуйте привод с края.',
        warning: 1.25, interval: 0.7, activeTime: 0.50, cooldown: 13.4, accent: '#9ae9ff',
        openingLabel: 'ТЯГА ОГОЛЕНА',
        cue(e, attack) {
          return attack.shapes[0].len ? attack.profile
            : { label: 'УДАР ОБ ЛЁД', hint: 'Ледокол упёрся в преграду. Отойдите от корпуса перед ударом.' };
        },
        openingDamage(e, attack) { return attack.struck ? 1.27 : 1.43; },
        recovery(e, attack) { return attack.struck ? 1.65 : 2.30; },
        plan({ boss, heading, distance, phase, lane, circle }) {
          const limit = Math.min(290, distance + 16 + phase * 17);
          const travel = hammerWallLimit(boss, Math.cos(heading), Math.sin(heading), limit);
          if (travel < 31) return [[circle(boss, 0, 0, 61)]];
          return [[{
            ...lane(boss, 0, 0, 0, travel, 77 + phase * 5), travel, origin: boss,
            field: { time: 1.00 + phase * 0.28, slow: 0.34, color: '#a5f2ff' },
          }]];
        },
        onHit(e, attack) { attack.struck = true; },
        motion(e, attack) {
          const track = attack.shapes[0];
          if (!attack.fired || !track.travel) return;
          const progress = clamp((attack.t - attack.dur) / 0.49, 0, 1);
          const travel = track.travel * progress * (2 - progress);
          moveCampaignBoss(e, track.origin.x + Math.cos(track.ang) * travel, track.origin.y + Math.sin(track.ang) * travel);
        },
      },
    },
    {
      id: 'warden', name: 'Холодный страж', tactic: 'cross', hpMul: 0.9,
      stance: { range: 164, orbit: -0.25, speed: 0.89 },
      phaseNotes: ['Вторая продувка проходит ближе к центру.', 'В конце серии Страж прожигает среднюю полосу.'],
      signature: {
        label: 'ПРОДУВКА РЕЛЕ', hint: 'Заслонка держит фронт. Уходите с полосы к флангу и стреляйте сбоку.',
        warning: 1.27, interval: 0.82, recovery: 1.34, cooldown: 12.5, accent: '#c4b8ff',
        guard: { arc: 1.02, scale: 0.54 }, openingLabel: 'РЕЛЕ РАСКРЫТО', openingDamage: 1.38,
        plan({ boss, distance, phase, lane }) {
          const length = Math.max(175, distance + 89);
          const beats = [
            [lane(boss, 16, -24, -0.10, length, 52)],
            [lane(boss, 16, phase >= 2 ? 10 : 24, 0.13, length + 8, 52 + phase * 2)],
          ];
          if (phase === 3) beats.push([lane(boss, 14, 0, 0, length + 16, 61)]);
          return beats;
        },
      },
    },
    {
      id: 'sluice', name: 'Полярный затвор', tactic: 'crater', rewardSector: 'spillway',
      stance: { range: 186, orbit: 0, speed: 0.74 },
      phaseNotes: ['Воронки расширяются.', 'Тяга воронок усилилась. Держитесь ближе к сухому островку.'],
      signature: {
        label: 'ОБРАТНЫЙ СБРОС', hint: 'Воронки тянут к краям. Переждите сброс на отмеченном сухом островке.',
        warning: 1.30, interval: 0.94, recovery: 1.57, cooldown: 13.0, accent: '#7ee9e2',
        openingLabel: 'ОТКРЫТЫ КЛАПАНЫ', openingDamage: 1.31, damageScale: 0.84,
        cue(_e, attack) {
          return attack.index === 0 ? { label: 'ОБРАТНЫЙ СБРОС', hint: 'Не подходите к воронкам по краям' }
            : { label: 'СУХОЙ ОСТРОВОК', hint: 'Перейдите на отмеченный островок до импульса' };
        },
        plan({ player, phase, circle, safe }) {
          const basins = [-72, 72].map(side => ({
            ...circle(player, 38, side, 51 + phase * 4), hits: false,
            field: { time: 2.35 + phase * 0.12, force: 26 + phase * 5, harm: 0.23, color: '#71e6db' },
          }));
          const pulse = circle(player, 32, 0, 111 + phase * 5);
          const options = [safe(player, -40, 0, 36), safe(player, -58, -20, 32), safe(player, -58, 20, 32)];
          const island = options.find(spot => !collideStructures({ ...spot }, spot.r)) ?? safe(player, 0, 0, 18);
          return [basins, [pulse, island]];
        },
      },
    },
    {
      id: 'arachna', name: 'Снежная матка', tactic: 'reinforcements', reinforcement: 'charger',
      stance: { range: 141, orbit: 0.44, speed: 1.03 },
      phaseNotes: ['В одной из кладок Таранщик. Удар Матки шире.', 'Выводок созревает быстрее. Разбейте обе кладки до удара.'],
      signature: {
        label: 'ХРУПКАЯ КЛАДКА', hint: 'Разбейте обе кладки до удара, чтобы дольше бить по брюху.',
        warning: 1.24, interval: 1.11, cooldown: 13.1, accent: '#f0b5db',
        cue(e, attack) {
          const first = attack.beats[0];
          if (first[0].kind !== 'beacon') return { label: 'УДАР МАТКИ', hint: 'Выйдите из круга перед ударом.' };
          return first.length === 2 ? attack.profile
            : { label: attack.profile.label, hint: 'Разбейте кладку до удара, чтобы дольше бить по брюху.' };
        },
        openingLabel(e, attack) { return attack.shellsBroken ? 'БРЮХО ОТКРЫТО' : 'МАТКА ЗАМЕРЛА'; },
        openingDamage(e, attack) { return attack.shellsBroken ? 1.49 : 1.22; },
        recovery(e, attack) { return attack.shellsBroken ? 2.57 : 1.30; },
        plan({ player, phase, circle, beacon }) {
          const clutch = [-1, 1].map(side => beacon(player, 32, side * 78, 'egg', {
            h: 3.2 - phase * 0.19,
            hatch: phase >= 2 && side === 1 ? { tid: 'charger', count: 1 } : { tid: 'mini', count: 2 },
          }));
          return [clutch, [circle(player, 0, 0, 49 + phase * 4)]];
        },
        onBeat(e, attack) {
          if (!attack.shapes.some(shape => shape.kind === 'beacon')) return;
          const phase = e.phase || 1;
          attack.clutch = e.campaignSupport.filter(unit => unit.tid === 'egg' && !unit.ai.cryoClutch);
          for (const egg of attack.clutch) {
            egg.ai.cryoClutch = true;
            egg.xp = 0;
            egg.t = 0.4;
            egg.scale = 1.55;
            egg.r *= egg.scale;
            egg.hp = egg.maxHp = Math.min(egg.maxHp, 70 + 13 * phase);
            egg.T = { ...egg.T, acc: '#f0b5db' };
            FX.ring(egg.x, egg.y, 4, 25, 0.38, '#f0b5db', 2);
          }
        },
        onRecover(e, attack) {
          attack.shellsBroken = attack.clutch?.length > 0 && attack.clutch.every(egg => !egg.alive && egg.ai.h > 0);
        },
      },
    },
  ],
  neon: [
    {
      id: 'dockkeeper', name: 'Крановщик магистрали', tactic: 'cross', hpMul: 0.7, dmgMul: 0.9,
      stance: { range: 154, orbit: 0.16, speed: 0.90 },
      phaseNotes: ['Боковые пути дольше под током.', 'После поперечного импульса включается средний путь.'],
      signature: {
        label: 'ДЕЖУРНЫЙ ТОК', hint: 'Боковые пути остаются под током. От поперечной полосы шагните вдоль путей.',
        warning: 1.34, interval: 0.92, recovery: 1.38, cooldown: 12.8, accent: '#ffba7d', damageScale: 0.78,
        openingLabel: 'РУБИЛЬНИК РАЗОМКНУТ', openingDamage: 1.27,
        cue(e, attack) {
          if (attack.index === 1) return { label: 'ПОПЕРЕЧНЫЙ ИМПУЛЬС', hint: 'Шагните вдоль путей.' };
          if (attack.index === 2) return { label: 'ТОК НА СРЕДНЕМ ПУТИ', hint: 'Шагните с оси в просвет между рельсами.' };
          return { label: 'БОКОВЫЕ ПУТИ ПОД ТОКОМ', hint: 'Оставайтесь между путями или снаружи.' };
        },
        plan({ player, phase, lane }) {
          const rails = [-78, 78].map(side => {
            const rail = lane(player, -135, side, 0, 270, 34 + phase * 2);
            rail.hits = false;
            rail.field = { time: 2.45 + phase * 0.32, harm: 0.38, color: '#ffc080' };
            return rail;
          });
          const beats = [rails, [lane(player, 0, -114, Math.PI / 2, 228, 50)]];
          if (phase === 3) beats.push([lane(player, -122, 0, 0, 244, 44)]);
          return beats;
        },
      },
    },
    {
      id: 'serpent', name: 'Проводник', tactic: 'rail', hpMul: 0.85,
      stance: { range: 180, orbit: -0.46, speed: 0.88 },
      phaseNotes: ['За прямым лучом следует косой. Укрытие гасит оба.', 'Два косых луча. После прямого можно вернуться к оси.'],
      signature: {
        label: 'КОРОТКОЕ ЗАМЫКАНИЕ', hint: 'Уходите поперёк луча. Стена остановит разряд и сильнее откроет уязвимость.',
        warning: 1.31, interval: 0.82, recovery: (e, attack) => attack.shorted ? 1.65 : 1.22,
        cooldown: 12.1, accent: '#cba9ff', damageScale: 0.85,
        openingLabel: (e, attack) => attack.shorted ? 'КОНТУР ЗАМКНУЛО' : 'КОНТУР РАЗРЯЖЕН',
        openingDamage: (e, attack) => attack.shorted ? 1.46 : 1.24,
        cue(e, attack) {
          return attack.index > 0 ? { label: 'КОСЫЕ РАЗРЯДЫ', hint: 'Вернитесь к оси или держите укрытие.' } : attack.profile;
        },
        plan({ boss, heading, distance, phase, lane }) {
          const fullReach = Math.max(130, distance + 112);
          const wire = turn => {
            const ang = heading + turn;
            const width = turn === 0 ? 48 : 36;
            const reach = hammerWallLimit({ x: boss.x, y: boss.y, r: width / 2 }, Math.cos(ang), Math.sin(ang), fullReach);
            const rail = lane(boss, 0, 0, turn, Math.max(0.01, reach), width);
            rail.grounded = reach < fullReach - 1;
            return rail;
          };
          const beats = [[wire(0)]];
          if (phase === 2) beats.push([wire(Math.sin(heading) >= 0 ? 0.55 : -0.55)]);
          if (phase === 3) beats.push([-0.53, 0.53].map(wire));
          return beats;
        },
        onBeat(e, attack) {
          for (const rail of attack.shapes) {
            if (!rail.grounded) continue;
            attack.shorted = true;
            const x = rail.x + Math.cos(rail.ang) * rail.len, y = rail.y + Math.sin(rail.ang) * rail.len;
            FX.sparks(x, y, 10, attack.profile.accent, 132);
          }
        },
      },
    },
    {
      id: 'arachna', name: 'Неоновая паучиха', tactic: 'crater',
      stance: phase => ({ range: phase >= 3 ? 110 : 134, orbit: 0.36, speed: 1.05 }),
      phaseNotes: ['Боковые сети шире и медленнее исчезают.', 'В точке удара тоже остаётся сеть.'],
      signature: {
        label: 'ПАУТИНА ПОД НАПРЯЖЕНИЕМ', hint: 'Выйдите из центра через свободный угол. Сети замедляют наземный ход.',
        warning: 1.29, interval: 0.94, recovery: 1.48, cooldown: 12.55, accent: '#ff9bdc', damageScale: 0.84,
        openingLabel: 'ТКАЦКИЙ УЗЕЛ ОТКРЫТ', openingDamage: 1.29,
        cue(e, attack) {
          return attack.index === 0 ? { label: 'РАСКИДЫВАЕТ СЕТИ', hint: 'Метки станут паутиной. Держите свободный угол.' }
            : { label: 'УДАР В ЦЕНТР', hint: 'Покиньте круг через свободный угол.' };
        },
        plan({ player, phase, circle }) {
          const threads = [-1, 1].map(side => {
            const web = circle(player, side * 55, side * 82, phase >= 2 ? 52 : 45);
            web.hits = false;
            return web;
          });
          const strike = circle(player, 0, 0, phase === 3 ? 59 : 54);
          return [threads, [strike]];
        },
        onBeat(e, attack) {
          if (attack.index > 0 && e.phase < 3) return;
          const life = attack.index === 0 ? (e.phase >= 2 ? 4.65 : 3.55) : 2.8;
          const webs = G.webs ||= [];
          for (const zone of attack.shapes) {
            webs.push({ x: zone.x, y: zone.y, r: zone.r, life, max: life, rot: attack.heading });
          }
        },
      },
    },
    {
      id: 'warden', name: 'Импульсный страж', tactic: 'reinforcements', reinforcement: 'gunner',
      stance: { range: 144, orbit: -0.14, speed: 1.04 },
      phaseNotes: ['Второй Стрелок выходит с другой стороны.', 'После луча Страж выпустит кольцо.'],
      signature: {
        label: 'СЕТЬ СТРЕЛКОВ', hint: 'Сбейте Стрелков до конца залпа. Реле дольше останется открытым.',
        warning: 1.35, interval: 1.10, recovery: (e, attack) => attack.signalDown ? 1.8 : 1.14,
        cooldown: 13.5, accent: '#ffe69a', damageScale: 0.73,
        openingLabel: (e, attack) => attack.signalDown ? 'СЕТЬ ОТКЛЮЧЕНА' : 'ВЕНТИЛЯЦИЯ ОТКРЫТА',
        openingDamage: (e, attack) => attack.signalDown ? 1.47 : 1.17,
        cue(e, attack) {
          if (attack.shapes[0].kind === 'beacon') return { label: 'ВЫЗЫВАЕТ СТРЕЛКОВ', hint: 'Сбейте их до конца залпа.' };
          if (attack.shapes[0].kind === 'lane') return { label: 'ПРИЦЕЛ СТРАЖА', hint: 'Уклонитесь поперёк луча.' };
          return { label: 'СБРОС СТРАЖА', hint: 'Смените дистанцию до Стража.' };
        },
        plan({ boss, player, distance, phase, beacon, band, lane }) {
          const sides = phase === 1 ? [1] : [-1, 1];
          const nodes = sides.map(side => beacon(player, 16, side * 71, 'gunner'));
          const beats = [nodes, [lane(boss, 8, 0, 0, distance + 106, 49)]];
          if (phase === 3) beats.push([band(boss, 0, 0, Math.max(boss.r + 53, distance), 18)]);
          return beats;
        },
        onRecover(e, attack) {
          attack.signalDown = (e.campaignSupport || []).every(unit => !unit.alive);
          if (attack.signalDown) FX.ering(e.x, e.y, e.r, e.r * 1.8, 0.38, '#9ffce8', 2.8);
        },
      },
    },
    {
      id: 'reaper', name: 'Жнец мегаполиса', tactic: 'ring', speedMul: 1.05,
      stance: { range: 145, orbit: 0.82, speed: 1.1 },
      phaseNotes: ['После взмаха метит место за вашей спиной.', 'Вслед за первым взмахом идёт ближний. Парировать можно первый.'],
      signature: {
        label: 'КОСА НА ПЕРЕХВАТ', hint: 'Смените дистанцию или сделайте рывок сквозь первое кольцо в момент удара.',
        warning: 1.40, interval: 0.82, recovery: (e, attack) => attack.parried ? 1.75 : 1.18,
        cooldown: 12.9, accent: '#ff937b', damageScale: 0.96,
        openingLabel: (e, attack) => attack.parried ? 'КОСА ПАРИРОВАНА' : 'ШАРНИР ОТКРЫТ',
        openingDamage: (e, attack) => attack.parried ? 1.54 : 1.24,
        cue(e, attack) {
          if (attack.index === 0) return attack.profile;
          return attack.shapes[0].kind === 'circle' ? { label: 'ОТЛОЖЕННЫЙ СРЕЗ', hint: 'Обойдите круг.' }
            : { label: 'ВНУТРЕННИЙ ВЗМАХ', hint: 'Останьтесь за ближним кольцом.' };
        },
        plan({ boss, player, distance, phase, band, circle }) {
          const radius = Math.max(boss.r + 42, distance);
          const beats = [[band(boss, 0, 0, radius, 19 + phase)]];
          if (phase === 2) beats.push([circle(player, 74, 0, 44)]);
          if (phase === 3) beats.push([band(boss, 0, 0, Math.max(boss.r + 25, radius - 64), 17)]);
          return beats;
        },
        onHit(e, attack) {
          if (attack.index === 0) attack.cutPlayer = true;
        },
        motion(e, attack) {
          if (attack.index !== 0 || attack.parried || attack.cutPlayer || Math.abs(attack.t - attack.dur) > 0.075) return;
          const rim = attack.shapes[0], dx = P.x - rim.x, dy = P.y - rim.y;
          if (P.dash.t > 0) {
            if (!campaignShapeContains(rim, P.x, P.y) || Math.abs(dx * P.dash.dx + dy * P.dash.dy) < Math.hypot(dx, dy) * 0.30) return;
          } else {
            const blink = P.split;
            if (!blink || blink.t > 0.035 || !hasBranch('legs', 'B', 5)) return;
            if (segD2(rim.x, rim.y, blink.fx, blink.fy, P.x, P.y) >= rim.r ** 2) return;
            if (Math.max(d2(blink.fx, blink.fy, rim.x, rim.y), dx * dx + dy * dy) < rim.inner ** 2) return;
          }
          attack.parried = true;
          FX.ering(P.x, P.y, 8, 43, 0.37, '#ffebad', 3);
          FX.text(P.x, P.y - 26, 'ПАРИРОВАНИЕ', '#ffebad', 12);
        },
      },
    },
  ],
  orbit: [
    { id: 'hive', name: 'Орбитальный улей', tactic: 'reinforcements', reinforcement: 'gunner', hpMul: 0.72, dmgMul: 0.9,
      stance: { range: 193, orbit: 0.27, speed: 0.9 },
      phaseNotes: ['Сбитый ведущий лишает звено строя', 'Уцелевшее звено теперь проводит два прохода'],
      signature: {
        label: 'ЗАСЛОН АНГАРОВ', hint: 'Останьтесь в проходе между полосами',
        warning: 1.38, interval: 0.81, recovery: 1.5, cooldown: 11.9, accent: '#ffc16b',
        openingLabel: 'АНГАРЫ ОТКРЫТЫ', openingDamage: 1.27,
        cue(e, attack) {
          if (attack.index === 1) return {
            label: 'ВЫЛЕТ ДРОНОВ',
            hint: G.airRaid?.leader?.alive && ['approach', 'windup'].includes(G.airRaid.state)
              ? 'Сбейте ведущую тарелку, чтобы рассеять звено' : 'Уходите между отмеченными выходами',
          };
        },
        plan({ distance, phase, lane, safe, beacon }) {
          const lanes = [-69, 69].map(side => lane('boss', 20, side, 0, distance + 106, 40));
          const launch = [beacon('boss', distance * 0.34, -84, 'wingdrone')];
          if (phase === 3) launch.push(beacon('boss', distance * 0.34, 84, 'wingdrone'));
          return [[...lanes, safe('player', 0, 0, 29)], launch];
        },
        onBeat(e, attack) {
          if (attack.index !== 0 || G.airRaid || e.orbitLaunchPhase === e.phase) return;
          const heading = attack.heading, x = e.x - Math.cos(heading) * 62, y = e.y - Math.sin(heading) * 62;
          startAirRaid({ entry: { x, y, ang: heading }, pairSize: 1, passes: e.phase === 3 ? 2 : 1, approach: 1.05 });
          e.orbitLaunchPhase = e.phase;
        },
      },
    },
    { id: 'arachna', name: 'Гравитационная матка', tactic: 'ring', hpMul: 0.87,
      stance: { range: 131, orbit: -0.37, speed: 0.96 },
      phaseNotes: ['Тяга дольше удерживает машины в колодце', 'Усиливаются тяга колодца и сжатие ядра'],
      signature: {
        label: 'КОЛОДЕЦ ТЯГОТЕНИЯ', hint: 'Поле тянет к центру. Выходите вбок',
        warning: 1.33, interval: 0.97, recovery: 1.41, cooldown: 12.2, accent: '#a6d9ff',
        openingLabel: 'ГРАВИТАЦИОННЫЙ УЗЕЛ ОТКРЫТ', openingDamage: 1.29,
        cue(e, attack) {
          if (attack.index === 1) return { label: 'СЖАТИЕ ЯДРА', hint: 'Выйдите из малого круга' };
        },
        plan({ distance, phase, circle }) {
          const along = clamp(distance * 0.53, 47, 150);
          const radius = clamp(127 + distance * 0.16, 141, 174);
          const well = circle('boss', along, 0, radius);
          well.hits = false;
          well.field = { time: phase === 1 ? 1.26 : 1.53, force: phase === 3 ? 54 : 43, color: '#91b9ff' };
          return [[well], [circle('boss', along, 0, phase === 3 ? 70 : 58)]];
        },
      },
    },
    { id: 'dockkeeper', name: 'Крановщик шлюза', tactic: 'crater', rewardSector: 'dock',
      stance: { range: 125, orbit: 0.08, speed: 0.75 },
      phaseNotes: ['Боковые панели дольше остаются закрытыми', 'Центральная створка закрывает более широкую полосу'],
      signature: {
        label: 'БОКОВЫЕ СТВОРКИ', hint: 'Держитесь центрального прохода',
        warning: 1.38, interval: 1.12, recovery: 1.52, cooldown: 12.25, accent: '#cbb4ff',
        openingLabel: 'ПРИВОД СТВОРОК ОБНАЖЁН', openingDamage: 1.31,
        cue(e, attack) {
          if (attack.index === 1) return { label: 'ЦЕНТРАЛЬНАЯ СТВОРКА', hint: 'Перейдите на свободную сторону' };
        },
        plan({ phase, lane, safe }) {
          const shutter = (side, width, time) => {
            const panel = lane('player', -104, side, 0, 220, width);
            panel.field = { time, solid: true, color: '#c8a9ff' };
            return panel;
          };
          return [
            [shutter(-68, 34, phase === 1 ? 0.65 : 0.88), shutter(68, 34, phase === 1 ? 0.65 : 0.88), safe('player', 0, 0, 28)],
            [shutter(0, phase === 3 ? 53 : 44, 1.08), safe('player', 0, -68, 24), safe('player', 0, 68, 24)],
          ];
        },
      },
    },
    { id: 'reaper', name: 'Перехватчик станции', tactic: 'rail',
      stance: { range: 182, orbit: -0.82, speed: 1.06 },
      phaseNotes: ['Разворачивается для второго прохода', 'Обратный проход заметно уходит в сторону'],
      signature: {
        label: 'ПРОЛЁТ ПЕРЕХВАТЧИКА', hint: 'Шагните поперёк курса',
        warning: 1.31, interval: 1.03, activeTime: 0.42, recovery: 1.27, cooldown: 10.85, accent: '#ffacdc',
        openingLabel: 'ТОРМОЗНЫЕ СОПЛА ОТКРЫТЫ', openingDamage: 1.3, damageScale: 0,
        cue(e, attack) {
          if (attack.index === 1) return { label: 'ОБРАТНЫЙ ПРОЛЁТ', hint: 'Уходите поперёк новой полосы' };
        },
        plan({ boss, distance, phase, lane }) {
          const course = (origin, turn, reach) => {
            const path = lane(origin, 0, 0, turn, reach, 51);
            const dx = Math.cos(path.ang), dy = Math.sin(path.ang);
            for (let d = 8; d < reach + 8; d += 8) {
              const sample = Math.min(d, reach);
              if (!collideStructures({ x: path.x + dx * sample, y: path.y + dy * sample }, boss.r + 2)) continue;
              path.len = d - 8;
              break;
            }
            return path;
          };
          const reach = clamp(distance + 89, 190, 363);
          let out = course(boss, 0, reach);
          if (out.len < 72) {
            const alternate = [-0.46, 0.46].map(turn => course(boss, turn, reach)).sort((a, b) => b.len - a.len)[0];
            if (alternate.len > out.len) out = alternate;
          }
          if (out.len < 32) return [];
          const exit = { x: out.x + Math.cos(out.ang) * out.len, y: out.y + Math.sin(out.ang) * out.len };
          if (phase === 1) return [[out]];
          const sweep = phase === 3 ? 0.41 : 0.19;
          const back = [-1, 1].map(side => course(exit, Math.PI + sweep * side, out.len - 18)).sort((a, b) => b.len - a.len)[0];
          return back.len >= 42 ? [[out], [back]] : [[out]];
        },
        motion(e, attack) {
          if (attack.t <= attack.dur || attack.recovering) return;
          const path = attack.shapes[0], dx = Math.cos(path.ang), dy = Math.sin(path.ang);
          const progress = clamp((attack.t - attack.dur) / attack.profile.activeTime, 0, 1);
          const ox = e.x, oy = e.y;
          moveCampaignBoss(e, path.x + dx * path.len * progress, path.y + dy * path.len * progress);
          const step = Math.hypot(e.x - ox, e.y - oy);
          if (step > 0.001 && attack.struckPass !== attack.index && inLine(P.x, P.y, ox, oy, path.ang, step, path.w, 0)) {
            attack.struckPass = attack.index;
            hurtPlayer(e.dmg * 0.92, e);
          }
        },
      },
    },
    { id: 'warden', name: 'Страж орбитального реле', tactic: 'cross', rewardSector: 'foundry',
      stance: { range: 153, orbit: 0.2, speed: 0.85 },
      phaseNotes: ['Энергетический разряд захватывает больший участок', 'Зарядный импульс продлевает помеху рывку'],
      signature: {
        label: 'ТРИ ПОРТА РЕЛЕ', hint: 'У каждого порта своя область и эффект',
        warning: 1.32, interval: 1.02, recovery: 1.54, cooldown: 12.1, accent: '#ffcf88',
        openingLabel: 'ГЛАВНЫЙ ПОРТ ОТКРЫТ', openingDamage: 1.33,
        cue(e, attack) {
          return [
            { label: 'ПОРТ ЭНЕРГИИ', hint: 'Выйдите из круга. Разряд снимает заряд овердрайва' },
            { label: 'ПОРТ ПРИВОДА', hint: 'Уклонитесь поперёк полосы. Разряд замедляет ход' },
            { label: 'ПОРТ ИМПУЛЬСА', hint: 'Выйдите за дугу. Разряд сбивает заряд рывка' },
          ][attack.index];
        },
        plan({ distance, phase, circle, lane, band }) {
          const side = phase === 2 ? -1 : 1;
          const outer = clamp(distance, 83, 295);
          return [
            [circle('player', 0, 0, phase >= 2 ? 56 : 49)],
            [lane('player', -104, 0, side * 0.46, 234, 48)],
            [band('boss', 0, 0, outer, phase === 3 ? 24 : 20)],
          ];
        },
        onHit(e, attack) {
          if (attack.index === 0) {
            const loss = Math.min(P.od.meter, 18);
            P.od.meter -= loss;
            if (loss >= 1) FX.text(P.x, P.y - upY(46), '−' + Math.floor(loss) + '% ОВЕРДРАЙВА', '#ffd083', 12);
          } else if (attack.index === 1) {
            P.slowT = Math.max(P.slowT || 0, 0.64);
          } else {
            if (P.dash.charges > 0) P.dash.charges--;
            P.dash.cdT = Math.max(P.dash.cdT, e.phase === 3 ? 1.42 : 1.05);
          }
        },
      },
    },
  ],
  hive: [
    { id: 'arachna', name: 'Паучиха колонии', tactic: 'cross', hpMul: 0.75, dmgMul: 0.9,
      stance: { range: 88, orbit: 0.18, speed: 1.04 },
      phaseNotes: ['Нить удерживает рядом с местом попадания. Рывок её рвёт.', 'Паучиха добавляет боковые удары. С нитью лучше сменить путь рывком.'],
      signature: {
        label: 'Ловчая нить', hint: 'Выйдите из круга. Если нить зацепилась, сорвите её рывком.',
        warning: 1.28, interval: 0.76, recovery: 1.22, cooldown: 11.6, accent: '#e4f2aa',
        damageScale: 0.80, openingLabel: 'БРЮШКО ОТКРЫТО', openingDamage: 1.34,
        cue(_e, attack) {
          if (attack.tether) return { label: 'РОБОТ НА НИТИ', hint: 'Рывок разорвёт нить.' };
          return attack.index === 0
            ? { label: 'ЛОВЧАЯ НИТЬ', hint: 'Покиньте круг, чтобы нить не зацепилась.' }
            : { label: 'УДАР ЛАП', hint: 'Держитесь вне кругов.' };
        },
        plan({ player, phase, circle }) {
          const anchor = circle(player, 0, 0, phase >= 2 ? 52 : 45);
          if (phase === 1) return [[anchor], [circle(player, 42, 0, 36)]];
          const legs = [-1, 1].map(side => circle(player, phase === 3 ? 32 : 63, 81 * side, 32));
          return [[anchor], legs];
        },
        onHit(_e, attack) {
          if (attack.index !== 0 || hasBranch('legs', 'C') || hasBranch('back', 'C')) return;
          const { x, y } = attack.shapes[0];
          attack.tether = { x, y, next: 0 };
          FX.hexRing(x, y, 4, 17, 0.58, '#e4f2aa', 1.9);
          FX.text(P.x, P.y - upY(34), 'НИТЬ · РЫВОК', '#f4ffc0', 11);
        },
        motion(_e, attack, dt) {
          const anchor = attack.tether;
          if (!anchor) return;
          if (P.dash.t > 0 || P.od.active || P.split) {
            attack.tether = null;
            FX.sparks(P.x, P.y, 6, '#e4f2aa', 117);
            return;
          }
          const gap = Math.hypot(P.x - anchor.x, P.y - anchor.y) - 53;
          if (gap > 0) campaignPullPlayer(anchor.x, anchor.y, Math.min(gap, 93 * dt));
          if (G.time >= anchor.next) {
            anchor.next = G.time + 0.10;
            FX.beam(anchor.x, anchor.y, P.x, bodyY(P), 1.8, 0.12, '#e4f2aa');
          }
        },
      },
    },
    { id: 'serpent', name: 'Пожиратель ходов', tactic: 'reinforcements', reinforcement: 'splitter', hpMul: 0.88,
      phaseNotes: ['Кислотный след. Пожиратель утягивает кристаллы из отмеченного выхода.', 'Двойной бросок. Заберите кристаллы из метки до пробоя или обойдите её.'],
      signature: {
        label: 'Выход к кристаллам', hint: 'Заберите опыт из круга и отойдите к удару.',
        warning: 1.35, interval: 1.04, recovery: 1.28, cooldown: 11.8, accent: '#edbe80',
        damageScale: 0.86, openingLabel: 'ЖВАЛА РАЗОМКНУТЫ', openingDamage: 1.31,
        cue(_e, attack) {
          return attack.index === 0
            ? { label: 'ПОДЗЕМНЫЙ ХОД', hint: 'Сойдите с отмеченной полосы.' }
            : { label: 'ВЫХОД У КРИСТАЛЛОВ', hint: 'Подберите кристаллы и выйдите из круга до удара.' };
        },
        plan({ boss, player, heading, phase, circle, lane }) {
          let richest = null;
          for (const gem of G.gems) {
            if (gem.dead || gem.mag || d2(gem.x, gem.y, player.x, player.y) > 85 ** 2) continue;
            if (!richest || gem.v > richest.v) richest = gem;
          }
          const exit = richest || player;
          const reach = Math.hypot(exit.x - boss.x, exit.y - boss.y);
          const turn = Math.atan2(exit.y - boss.y, exit.x - boss.x) - heading;
          const outlet = circle(exit, 0, 0, 49);
          outlet.siphon = true;
          const main = lane(boss, 0, 0, turn, reach + 24, 43);
          const first = [main];
          if (phase >= 3) first.push(lane(boss, 0, 0, turn + 0.43, reach * 0.83 + 20, 33));
          return [first, [outlet]];
        },
        onBeat(e, attack) {
          const outlet = attack.shapes.find(shape => shape.siphon);
          if (!outlet) return;
          let drained = 0, trails = 0;
          for (let i = G.gems.length - 1; i >= 0 && drained < 12; i--) {
            const gem = G.gems[i];
            if (gem.dead || gem.mag || d2(gem.x, gem.y, outlet.x, outlet.y) >= outlet.r ** 2) continue;
            const charge = Math.min(12 - drained, gem.v);
            drained += charge;
            if (trails++ < 3) FX.beam(gem.x, gem.y, e.x, bodyY(e), 1.4, 0.18, '#ffd79c');
            gem.v -= charge;
            if (gem.v > 0) gem.tier = gemTier(gem.v);
            else { gem.dead = true; removeAt(G.gems, i); }
          }
          if (drained > 0) {
            e.hp = Math.min(e.maxHp, e.hp + e.maxHp * 0.0075 * drained / 12);
            FX.ring(outlet.x, outlet.y, outlet.r, 6, 0.35, '#ffd79c', 2);
            FX.text(e.x, e.y - upY(38), 'КРИСТАЛЛЫ ПОГЛОЩЕНЫ', '#ffe1a0', 11);
          }
        },
      },
    },
    { id: 'hive', name: 'Матка выводка', tactic: 'ring',
      stance: { range: 175, orbit: 0.25, speed: 0.86 },
      phaseNotes: ['Второй импульс режет отступление и задевает машины Роя.', 'Второй импульс шире. Уведите в него преследующий Рой.'],
      signature: {
        label: 'Выбраковка выводка', hint: 'Заведите Рой в круг и выйдите до импульса. Матка бьёт и по своим.',
        warning: 1.40, interval: 1.02, recovery: 1.43, cooldown: 13.1, accent: '#ffc76c',
        damageScale: 0.86, openingLabel: 'СОТЫ ОТКРЫТЫ', openingDamage: 1.31,
        plan({ player, phase, circle }) {
          const beats = [[circle(player, 0, 0, phase === 1 ? 66 : 71)]];
          if (phase >= 2) beats.push([circle(player, -84, 0, phase === 3 ? 66 : 58)]);
          return beats;
        },
        onBeat(e, attack) {
          let caught = 0;
          const count = G.enemies.length;
          for (let i = 0; i < count; i++) {
            const unit = G.enemies[i];
            if (!targetable(unit) || bossy(unit) || unit.elite || unit.lt || unit.T.ai === 'nest') continue;
            if (!campaignAttackContains(attack, unit.x, unit.y)) continue;
            hitEnemy(unit, Math.max(unit.maxHp * 0.82, e.dmg * 1.5), { src: 'hazard', nocrit: true, combo: true });
            FX.sparks(unit.x, bodyY(unit), 3, '#ffd697', 91);
            if (++caught === 10) break;
          }
          if (caught) {
            const center = attack.shapes[0];
            FX.text(center.x, center.y - upY(28), 'РОЙ ПОД УДАРОМ', '#ffe6ad', 11);
          }
        },
      },
    },
    { id: 'reaper', name: 'Клинок ядра', tactic: 'crater', speedMul: 1.05,
      stance: { range: 188, orbit: 0.72, speed: 1.12 },
      phaseNotes: ['Клинок наводится с упреждением. Меняйте курс после фиксации.', 'Два разреза сходятся в зафиксированной точке. Уходите в угол.'],
      signature: {
        label: 'Рез на упреждение', hint: 'Клинок ведёт прицел вперёд по вашему курсу. Дождитесь фиксации.',
        warning: 1.18, interval: 1.04, cooldown: 11.5, accent: '#ffa6c8',
        recovery: e => e.phase >= 3 ? 1.55 : 1.32, openingLabel: 'ПРИВОДЫ КОС ОТКРЫТЫ', openingDamage: 1.37,
        cue(_e, attack) {
          return attack.index === 0
            ? { label: 'ПРИЦЕЛ КЛИНКА', hint: 'Метка движется с упреждением.' }
            : { label: 'ЛИНИЯ ЗАФИКСИРОВАНА', hint: 'Смените курс и уйдите поперёк линии.' };
        },
        plan({ player, phase, circle, lane }) {
          const sight = circle(player, 0, 0, 25);
          sight.hits = false;
          const blades = [lane(player, 0, 0, 0, 216, phase >= 2 ? 49 : 44)];
          if (phase >= 3) blades.push(lane(player, 0, 0, 0.85, 191, 39));
          return [[sight], blades];
        },
        motion(_e, attack) {
          if (attack.index !== 0 || attack.fired) return;
          const sight = attack.shapes[0];
          const speed = Math.hypot(P.vx, P.vy);
          const lead = Math.min(0.82, 88 / Math.max(1, speed));
          sight.x = P.x + P.vx * lead;
          sight.y = P.y + P.vy * lead;
          const direction = speed > 15 ? Math.atan2(P.vy, P.vx) : attack.heading;
          for (const [index, rail] of attack.beats[1].entries()) {
            rail.ang = direction + (index ? -0.75 : 0.25);
            rail.x = sight.x - Math.cos(rail.ang) * rail.len / 2;
            rail.y = sight.y - Math.sin(rail.ang) * rail.len / 2;
          }
        },
      },
    },
    { id: 'core', name: 'Ядро Роя', tactic: 'rail',
      phaseNotes: ['Плиты расходятся между циклами лучей. Это окно для удара.', 'Четыре узла держат щит и питают лучи. Сбейте все узлы, чтобы открыть реактор.'],
      signature: {
        label: 'Контуры реактора', hint: 'Уходите между лучами. Под щитом цельтесь в узлы.',
        warning: 1.34, interval: 0.82, recovery: 1.40, cooldown: 13.2, accent: '#ff98a0',
        duringShield: true, openingLabel: 'ПЛИТЫ РЕАКТОРА ОТКРЫТЫ', openingDamage: 1.32,
        cue(e) {
          if (e.ai.waitingForShield) return { label: 'ЛУЧИ УЗЛОВ', hint: 'Сбейте узел, чтобы сорвать его луч.' };
          return { label: 'Контуры реактора', hint: 'Ищите просвет. После залпа плиты раскроются.' };
        },
        plan({ boss, distance, heading, phase, shielded, nodes, lane, band }) {
          const reach = distance + 155;
          if (shielded) {
            const rays = nodes.map(node => {
              const spoke = Math.atan2(node.y - boss.y, node.x - boss.x) - heading;
              const ray = lane(node, 0, 0, spoke, Math.min(265, reach), 43);
              ray.node = node;
              return ray;
            });
            return [rays.slice(0, 2), rays.slice(2)].filter(beat => beat.length);
          }
          const rails = [lane(boss, 9, -63, 0, reach, 42), lane(boss, 9, 63, 0, reach, 42)];
          if (phase === 1) return [rails];
          const collar = band(boss, 0, 0, Math.max(boss.r + 34, distance), 16);
          if (phase === 2) return [rails, [collar]];
          return [[collar], [lane(boss, 0, 0, -0.42, reach, 46), lane(boss, 0, 0, 0.42, reach, 46)]];
        },
      },
    },
  ],
};

function campaignBossSchedule(sectorId) {
  if (!CAMPAIGN_SECTORS.includes(sectorId)) return [];
  return CAMPAIGN_BOSSES[sectorId].map((boss, index) => ({
    ...boss,
    t: CAMPAIGN_BOSS_TIMES[index],
    timeMul: CAMPAIGN_PACING[index],
    final: index === CAMPAIGN_BOSS_TIMES.length - 1,
  }));
}
