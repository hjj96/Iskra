'use strict';

// Landmarks near deployment. Both marked routes converge on the same beacon.
const SECTOR_ROUTES = {
  rust: {
    name: 'Маяк свалки', bypass: 'Обход пресса', shortcut: 'Под прессом',
    safeNote: 'Свободный объезд вокруг пресса', shortcutNote: 'Пересеките пресс сразу после удара',
    safe: [[0, 0], [-65, -62], [-115, -127], [-115, -269], [-64, -357], [0, -422]],
    labels: [[-106, -88], [22, -53]],
    exit: { x: 0, y: -422 }, entry: { x: 16, y: -562 },
    hazard: { x: 0, y: -188, off: 2.12 }, cache: { x: 0, y: -201 },
    structures: [],
  },
  neon: {
    name: 'Маяк проспекта', bypass: 'Широкая улица', shortcut: 'Лазерный проезд',
    safeNote: 'Широкий обход за пилонами', shortcutNote: 'Переждите включение лазера в кармане',
    safe: [[0, 0], [91, -46], [195, -110], [195, -296], [99, -375], [0, -434]],
    pockets: [[0, -157, 22], [0, -251, 22]], labels: [[110, -74], [-28, -52]],
    exit: { x: 0, y: -434 }, entry: { x: -16, y: -574 },
    hazard: { x: 0, y: -204, off: 1.83 }, cache: { x: 0, y: -233 },
    structures: [
      ['kiosk', -52, -157, 0], ['kiosk', 52, -157, 0],
      ['kiosk', -52, -251, 0], ['kiosk', 52, -251, 0],
      ['tower', 261, -152, 0], ['billboard', 264, -250, 0],
    ],
  },
  hive: {
    name: 'Маяк внешней колонии', bypass: 'Открытый гребень', shortcut: 'Гнездовой ход',
    safeNote: 'Обход кислоты и ближнего гнезда', shortcutNote: 'Пройдите после выброса и минуйте гнездо',
    safe: [[0, 0], [-92, -41], [-192, -103], [-192, -284], [-104, -365], [0, -431]],
    labels: [[-108, -66], [25, -54]],
    exit: { x: 0, y: -431 }, entry: { x: 12, y: -571 },
    hazard: { x: -28, y: -194, off: 2.93 }, cache: { x: 0, y: -208 },
    nest: { x: 57, y: -257, wakeRadius: 112 },
    structures: [
      ['spire', -121, -148, 0], ['spire', -122, -265, 0], ['pod', -256, -220, 0],
      ['arch', 6, -327, 0], ['pod', 83, -149, 0], ['spire', 124, -275, 0],
    ],
  },
  orbit: {
    name: 'Палуба связи', bypass: 'Палуба', shortcut: 'Шлюз',
    safe: [[0, 0], [-85, -42], [-205, -105], [-205, -288], [-131, -392], [0, -425]],
    exit: { x: 0, y: -425 }, entry: { x: 12, y: -566 },
    hazard: { x: 0, y: -195, off: 4 }, cache: { x: 0, y: -183 },
    structures: [
      ['crate', -101, -123, 1], ['crate', -101, -235, 1], ['console', -93, -323, 0],
      ['crate', 91, -117, 1], ['crate', 91, -236, 1], ['console', 87, -328, 0],
    ],
  },
  cryo: {
    name: 'Маяк Криобазы', bypass: 'Сервисный ход', shortcut: 'Криовыброс',
    safe: [[0, 0], [79, -45], [133, -99], [133, -250], [67, -339], [0, -392]],
    exit: { x: 0, y: -392 }, entry: { x: -12, y: -536 },
    hazard: { x: 0, y: -178, off: 3.05 }, cache: { x: 0, y: -166 },
    structures: [
      ['icewall', 59, -139, 1], ['icewall', 59, -241, 1], ['icewall', 193, -159, 1],
      ['icewall', 193, -263, 1], ['pipes', -91, -145, 1], ['tank', -104, -271, 0],
    ],
  },
  foundry: {
    name: 'Маяк плавильни', bypass: 'Сервисная галерея', shortcut: 'Индукционный мост',
    safe: [[0, 0], [-66, -46], [-148, -104], [-148, -270], [-94, -352], [0, -436]],
    labels: [[-104, -92], [19, -58]],
    exit: { x: 0, y: -436 }, entry: { x: 18, y: -576 },
    hazard: { x: 0, y: -184, off: 5 }, cache: { x: 0, y: -168 },
    structures: [
      ['pipes', -109, -176, 1], ['silo', -211, -196, 0], ['console', -54, -298, 0],
      ['crate', 116, -107, 1], ['tank', 122, -252, 0], ['reactor', 133, -368, 0],
    ],
  },
  spillway: {
    name: 'Маяк распределителя', bypass: 'Сухой настил', shortcut: 'Сбросной канал',
    shortcutNote: 'Короткий путь поперёк течения',
    safe: [[0, 0], [-96, -46], [-179, -104], [-179, -262], [-119, -362], [0, -438]],
    labels: [[-111, -85], [73, -62]],
    exit: { x: 0, y: -438 }, entry: { x: 18, y: -578 },
    hazard: { x: 0, y: -181, off: 3.52 }, cache: { x: 0, y: -174 },
    structures: [
      ['sluicebank', -142, -181, 0], ['sluicebank', 142, -181, 0],
      ['tank', 187, -97, 0], ['pipes', 143, -306, 1], ['console', -59, -317, 0],
    ],
  },
  dock: {
    name: 'Маяк сборочного дока', bypass: 'Боковая галерея', shortcut: 'Проходы I / II',
    safeNote: 'Свободный обход для тяжёлых корпусов', shortcutNote: 'Створки чередуются. Выбирайте проход со стрелкой',
    safe: [[0, 0], [-100, -70], [-194, -115], [-194, -299], [-124, -382], [0, -448]],
    shortcuts: [-DOCK_SHUTTERS.offset, DOCK_SHUTTERS.offset].map(x => [[0, 0], [x, -106], [x, -266], [0, -328], [0, -448]]),
    labels: [[-122, -67], [0, -76]],
    exit: { x: 0, y: -448 }, entry: { x: 14, y: -588 },
    hazard: { x: 0, y: -204, off: 0 }, cache: { x: 0, y: -328 },
    structures: [
      ['dockpost', -129, -204, 0], ['dockpost', 0, -204, 0], ['dockpost', 129, -204, 0],
      ['wall', -254, -204, 1], ['container', 218, -232, 1], ['console', -90, -337, 0],
    ],
  },
};

const ROUTE_CACHE = 12;
const ROUTE_REACH = 34;
const ROUTE_SAFE = '#84ecfa';
const ROUTE_RISK = '#ffc777';

function routeShortcuts(spec) { return spec.shortcuts || [spec.shortcutPath || [[0, 0], [spec.exit.x, spec.exit.y]]]; }

function sectorRouteMap(spec) {
  const shortcuts = routeShortcuts(spec);
  const routePoints = [...spec.safe, ...shortcuts.flat()];
  const xs = routePoints.map(([x]) => x), ys = routePoints.map(([, y]) => y);
  const minX = Math.min(...xs), maxX = Math.max(...xs), minY = Math.min(...ys), maxY = Math.max(...ys);
  const scale = Math.min(64 / Math.max(1, maxX - minX), 70 / Math.max(1, maxY - minY));
  const xAt = x => Math.round((45 + (x - (minX + maxX) / 2) * scale) * 10) / 10;
  const yAt = y => Math.round((45 + (y - (minY + maxY) / 2) * scale) * 10) / 10;
  const points = path => path.map(([x, y]) => `${xAt(x)},${yAt(y)}`).join(' ');
  const cacheX = xAt(spec.cache.x), cacheY = yAt(spec.cache.y);
  const shelter = spec.pockets || [];
  const cacheByPocket = shelter.some(([x, y]) => Math.abs(xAt(x) - cacheX) < 10 && Math.abs(yAt(y) - cacheY) < 8);
  const cacheMarkX = cacheByPocket ? cacheX - 13 : cacheX;
  const pockets = shelter.map(([x, y]) =>
    `<rect class="route-map-pocket" x="${xAt(x) - 5}" y="${yAt(y) - 3}" width="10" height="6" rx="1"/>`).join('');
  return `<svg class="route-briefing-map" viewBox="0 0 90 90" aria-hidden="true" focusable="false">
    <polyline class="route-map-bypass" points="${points(spec.safe)}"/>
    ${shortcuts.map(path => `<polyline class="route-map-shortcut" points="${points(path)}"/>`).join('')}
    ${pockets}
    <circle class="route-map-origin" cx="${xAt(0)}" cy="${yAt(0)}" r="3"/>
    ${cacheByPocket ? `<line class="route-map-cache-stem" x1="${cacheMarkX}" y1="${cacheY}" x2="${cacheX - 5}" y2="${cacheY}"/>` : ''}
    <path class="route-map-cache" d="M ${cacheMarkX} ${cacheY - 5} l 5 5 -5 5 -5 -5 Z"/>
    <circle class="route-map-beacon" cx="${xAt(spec.exit.x)}" cy="${yAt(spec.exit.y)}" r="4"/>
  </svg>`;
}

function sectorRouteBriefing(sector, detailed = false) {
  const spec = SECTOR_ROUTES[sector?.id];
  if (!spec || !sectorUnlocked(sector)) return '';
  const title = 'Маршруты · ' + sector.name;
  return `<section class="route-briefing" aria-label="${esc(title)}">
    <h3 class="eyebrow">${detailed ? 'Маршруты' : esc(title)}</h3>
    <div class="route-briefing-layout" style="--route-safe:${ROUTE_SAFE};--route-risk:${ROUTE_RISK}">
      ${sectorRouteMap(spec)}
      <ul class="route-briefing-paths" role="list">
        <li class="route-briefing-path">
          <span class="route-briefing-line" aria-hidden="true"></span>
          <div><b>${esc(spec.bypass)}</b> <span>${esc(spec.safeNote || 'Обход ловушки')}</span></div>
        </li>
        <li class="route-briefing-path risk">
          <span class="route-briefing-line" aria-hidden="true"></span>
          <div><b>${esc(spec.shortcut)}</b> <span>${esc(spec.shortcutNote || 'Короткий путь через ловушку')}</span>
            <span class="route-briefing-cache">Тайник · от ${ROUTE_CACHE} лома</span>
          </div>
        </li>
      </ul>
    </div>
    ${detailed ? `<p class="route-briefing-goal">${spec.shortcuts ? 'Все' : 'Оба'} пути ведут к точке «${esc(spec.name)}». Если остаться у маяка, первый босс высадится за ним.</p>` : ''}
  </section>`;
}

function resetSectorRoute() {
  const spec = SECTOR_ROUTES[G.sector?.id];
  if (!spec) { G.sectorRoute = null; return; }
  const H = hazDef();
  const hazard = { ...spec.hazard, kind: H.id, key: -802, ang: spec.hazard.ang ?? 0, u: 0, ph: 0, cyc: -1 };
  setHazardGeometry(hazard, H);
  const structures = spec.structures.map(([type, x, y, rot], i) =>
    makeStructure(type, x, y, rot, -810 - i, () => 0.62));
  const xs = [...spec.safe, ...routeShortcuts(spec).flat()].map(([x]) => x);
  const left = Math.min(...xs) - 90;
  const right = Math.max(...xs) + 106;
  G.sectorRoute = { spec, hazard, structures, left, right, reached: false, taken: false, nestPlaced: false, models: {} };
}

// Leave the generated sector outside the marked deployment area intact. The
// extra reach accounts for an outer firing/pull radius, not only for its origin.
function sectorRouteReserves(x, y, reach) {
  const route = G.sectorRoute;
  if (!route) return false;
  return x >= route.left - reach && x <= route.right + reach && y >= route.spec.entry.y - 57 - reach && y <= 34 + reach;
}

function routeBossEntry() {
  const route = G.sectorRoute;
  if (!route?.reached) return null;
  const { entry, exit } = route.spec;
  const fromEntry = d2(P.x, P.y, entry.x, entry.y);
  if (d2(P.x, P.y, exit.x, exit.y) > 175 ** 2 || fromEntry < 105 ** 2 || fromEntry > 255 ** 2) return null;
  return entry;
}

function updateSectorRoute() {
  const route = G.sectorRoute;
  if (!route || G.state !== 'play') return;
  const { exit, cache, nest } = route.spec;
  if (nest && !route.nestPlaced && !G.bossesAlive && d2(P.x, P.y, nest.x, nest.y) <= nest.wakeRadius ** 2) {
    route.nestPlaced = true;
    placeNest(nest.x, nest.y, { hp: nestHp() * 0.27, cap: 4 });
  }
  if (!route.taken && d2(P.x, P.y, cache.x, cache.y) <= 20 ** 2) {
    route.taken = true;
    if (G.operation?.spec.id === 'beacon') {
      AUDIO.sfx('coin');
      if (!route.reached) UI.banner('ТАЙНИК ЗАБРАН', 'Следуйте к маяку', 'cyan');
    } else collectItem({ kind: 'scrap', v: ROUTE_CACHE });
    FX.ring(cache.x, cache.y, 8, 36, 0.36, ROUTE_RISK, 2);
  }
  if (!route.reached && d2(P.x, P.y, exit.x, exit.y) <= ROUTE_REACH ** 2) {
    route.reached = true;
    FX.ring(exit.x, exit.y, 6, 52, 0.52, ROUTE_SAFE, 2);
    if (G.operation?.spec.id === 'beacon' && !route.taken) UI.banner('МАЯК ДОСТИГНУТ', 'Точка отмечена · заберите тайник', 'cyan');
    else if (!G.operation && !G.bossesAlive && G.bossIdx === 0) UI.banner('МАЯК НА СВЯЗИ', 'Пока вы рядом, точка высадки босса отмечена на земле', 'cyan');
  }
  const op = G.operation;
  if (op?.spec.id === 'beacon' && route.reached && route.taken && !op.beaconReady) {
    op.beaconReady = true;
    UI.banner('ДОЖДИТЕСЬ ЭВАКУАЦИИ', 'Тайник забран · маяк отмечен', 'cyan');
  }
}

function unmarkedRustArena() {
  return G.sector?.id === 'rust' && !G.operation;
}

function sectorRouteObjectives() {
  const route = G.sectorRoute;
  if (!route || unmarkedRustArena()) return [];
  if (G.operation?.spec.id === 'distributor') {
    const zone = operationHoldZone();
    return zone && G.operation.hold < DISTRIBUTOR_HOLD ? [{ ...zone, name: 'Зона удержания', supply: false }] : [];
  }
  if (G.operation?.spec.id === 'intercept') {
    const raid = G.airRaid;
    if (!raid?.operationRaid || !raid.leader.alive) return [];
    const { x, y } = raid.leader;
    return [{ x, y, name: 'Ведущая тарелка ' + raid.operationRaid + '/2', supply: false }];
  }
  const { exit, cache, name } = route.spec;
  const goals = [];
  if (!route.reached && G.bossIdx === 0 && d2(P.x, P.y, exit.x, exit.y) < 700 ** 2) goals.push({ ...exit, name, supply: false });
  if (!route.taken && d2(P.x, P.y, cache.x, cache.y) < 420 ** 2)
    goals.push({ ...cache, name: G.operation ? 'Тайник операции' : 'Запас лома', supply: true });
  return goals;
}

// Deck widths and materials show the terrain under the same functional route markers.
const ROUTE_SURFACES = {
  rust: { width: 45, fill: '#291f1d', edge: '#41352f' },
  neon: { width: 64, fill: '#202338', edge: '#464766' },
  hive: { width: 47, fill: '#30223b', edge: '#503755' },
  cryo: { width: 38, fill: '#273b51', edge: '#527083' },
  orbit: { width: 54, fill: '#242e42', edge: '#4b586d' },
  foundry: { width: 36, fill: '#322d3b', edge: '#5e514a' },
  spillway: { width: 42, fill: '#142b37', edge: '#42656f' },
  dock: { width: 54, fill: '#203446', edge: '#527084' },
};

function drawRouteRail(c, points, color, dashed, surface) {
  c.beginPath();
  c.moveTo(...points[0]);
  for (let i = 1; i < points.length; i++) c.lineTo(...points[i]);
  c.lineJoin = 'round';
  c.lineCap = 'round';
  if (surface) {
    c.lineWidth = surface.width + 3; c.strokeStyle = rgba(surface.edge, 0.72); c.stroke();
    c.lineWidth = surface.width; c.strokeStyle = rgba(surface.fill, 0.88); c.stroke();
  }
  c.lineWidth = dashed ? 26 : 28; c.strokeStyle = rgba(color, 0.08); c.stroke();
  c.lineWidth = 2.5;
  c.strokeStyle = rgba(color, 0.82);
  if (dashed) c.setLineDash([9, 10]);
  c.stroke(); c.setLineDash([]);

  // Facing marks let the two routes remain distinct on a monochrome display.
  for (let i = 1; i < points.length; i++) {
    const [x, y] = points[i - 1], [endX, endY] = points[i];
    const length = Math.hypot(endX - x, endY - y);
    const dx = (endX - x) / length, dy = (endY - y) / length;
    c.beginPath();
    for (let off = 34; off < length - 12; off += 52) {
      const px = x + dx * off, py = y + dy * off;
      c.moveTo(px - dx * 8 - dy * 7, py - dy * 8 + dx * 7);
      c.lineTo(px, py);
      c.lineTo(px - dx * 8 + dy * 7, py - dy * 8 - dx * 7);
    }
    c.stroke();
  }
}

function drawRouteLabel(c, x, y, label, color) {
  if (!onScreen({ x, y }, 50)) return;
  c.save();
  uprightAt(c, x, y, clamp(VIEW.dpr / RENDER.z, 0.8, 1.6));
  c.font = '700 11px "JetBrains Mono", monospace';
  c.textAlign = 'center';
  c.textBaseline = 'middle';
  const width = c.measureText(label).width + 14;
  c.fillStyle = 'rgba(4,8,18,0.92)'; c.fillRect(-width / 2, -9, width, 18);
  c.fillStyle = color; c.fillText(label, 0, 0.5);
  c.restore();
}

function drawRoutePocket(c, x, y, radius) {
  const w = radius, h = radius * 0.75, corner = radius * 0.32;
  c.fillStyle = rgba(ROUTE_SAFE, 0.14);
  c.fillRect(x - w, y - h, w * 2, h * 2);
  c.strokeStyle = rgba(ROUTE_SAFE, 0.8);
  c.lineWidth = 2.1;
  c.beginPath();
  for (const dx of [-1, 1]) for (const dy of [-1, 1]) {
    c.moveTo(x + dx * (w - corner), y + dy * h);
    c.lineTo(x + dx * w, y + dy * h);
    c.lineTo(x + dx * w, y + dy * (h - corner));
  }
  c.stroke();
}

function markedBossEntry() {
  return !G.operation && !G.bossesAlive && G.bossIdx === 0 ? routeBossEntry() : null;
}

function drawRouteBeaconGround(c, route) {
  const { x, y } = route.spec.exit;
  c.fillStyle = rgba(ROUTE_SAFE, route.reached ? 0.12 : 0.05);
  c.beginPath(); c.arc(x, y, ROUTE_REACH, 0, TAU); c.fill();
  c.strokeStyle = rgba(ROUTE_SAFE, route.reached ? 0.6 : 0.83);
  c.lineWidth = 2;
  c.beginPath();
  for (let i = 0; i < 4; i++) {
    const a = i * Math.PI / 2 + Math.PI / 8;
    c.moveTo(x + Math.cos(a) * ROUTE_REACH, y + Math.sin(a) * ROUTE_REACH);
    c.arc(x, y, ROUTE_REACH, a, a + Math.PI / 4);
  }
  c.stroke();
  if (!route.reached && !reduceGameMotion()) {
    const p = (G.time % 2.8) / 2.8, radius = lerp(20, ROUTE_REACH, p);
    c.strokeStyle = rgba(ROUTE_SAFE, Math.sin(p * Math.PI) * 0.46);
    c.lineWidth = 1.5;
    c.beginPath(); c.arc(x, y, radius, 0, TAU); c.stroke();
  }
  const entry = markedBossEntry();
  if (entry) drawRoutePocket(c, entry.x, entry.y, 36);
}

function drawSectorRouteGround(c) {
  const route = G.sectorRoute;
  if (!route || !onScreen(route.spec.hazard, 510)) return;
  const { spec } = route;
  const guided = !unmarkedRustArena();
  c.save();
  if (guided) {
    drawRouteRail(c, spec.safe, ROUTE_SAFE, false, ROUTE_SURFACES[G.sector.id]);
    for (const path of routeShortcuts(spec)) drawRouteRail(c, path, ROUTE_RISK, true);
    for (const [x, y, radius = 23] of spec.pockets || []) drawRoutePocket(c, x, y, radius);
  }
  if (guided || route.reached) drawRouteBeaconGround(c, route);
  if (guided && !route.taken) {
    c.strokeStyle = rgba(ROUTE_RISK, 0.72); c.lineWidth = 1.6;
    c.beginPath(); c.arc(spec.cache.x, spec.cache.y, 20, 0, TAU); c.stroke();
    if (route.hazard.kind === 'press') {
      c.beginPath();
      c.moveTo(spec.cache.x + 20, spec.cache.y);
      c.lineTo(spec.cache.x + 62, spec.cache.y);
      c.stroke();
    }
  }
  c.restore();
}

function sectorRouteDrawables(vis, view) {
  const route = G.sectorRoute;
  if (!route) return;
  const { spec } = route;
  const markers = [{ ...spec.exit, type: route.reached ? 'linked' : 'beacon', color: ROUTE_SAFE }];
  if (!route.taken) markers.push({ ...spec.cache, type: 'cache', color: ROUTE_RISK });
  for (const marker of markers) {
    if (!onScreen(marker, 80)) continue;
    // Cache the fixed models. Existing depth sorting places signs behind the robot.
    let mesh = route.models[marker.type];
    if (!mesh) {
      mesh = route.models[marker.type] = new Mesh(); mesh.zc = 0;
      if (marker.type === 'cache') {
        mesh.box(-8.5, -6, 0, 8.5, 6, 7.5, 'm');
        mesh.box(-8.5, -6, 7.5, 8.5, 6, 10, 'a');
        mesh.box(-2, -6.5, 3, 2, -5.5, 8.5, 'l');
      } else {
        const linked = marker.type === 'linked';
        mesh.cyl(17, 15, 0, 4, 8, 'd');
        mesh.box(-9, -7, 4, 9, 7, 12, 'm');
        mesh.box(-4, -4, 12, 4, 4, 32, 'm');
        mesh.box(-5, -5, 28, 5, 5, 33, 'd');
        mesh.cyl(9, 12, 33, 38, 6, 'l');
        mesh.cyl(12, 12, 38, 42, 6, linked ? 'a' : 'l');
        mesh.cyl(12, 8, 42, 46, 6, 'd');
        mesh.cyl(4.5, 4, 46, 48, 6, 'a');
      }
    }
    vis.push({ y: marker.y, dz: (c, z, e0, f0) =>
      drawMeshAt(c, mesh, hazPal(marker.color), marker.x, marker.y, z, e0, f0, view) });
  }
}

function drawSectorRouteLabels(c) {
  const route = G.sectorRoute;
  if (!route || unmarkedRustArena()) return;
  if (G.operation) {
    const zone = operationHoldZone();
    if (zone) {
      if (G.operation.hold < DISTRIBUTOR_HOLD)
        drawRouteLabel(c, zone.x, zone.y - zone.r - 18, 'ТОЧКА УДЕРЖАНИЯ', ROUTE_SAFE);
      return;
    }
    if (G.operation.spec.id === 'intercept') return;
  }
  const { spec } = route;
  drawRouteLabel(c, spec.exit.x + 71, spec.exit.y + 10, route.reached ? 'МАЯК НА СВЯЗИ' : 'МАЯК', ROUTE_SAFE);
  const entry = markedBossEntry();
  if (entry) drawRouteLabel(c, entry.x, entry.y - 28, 'ВЫСАДКА БОССА', ROUTE_SAFE);
  if (!route.taken) {
    const underPress = route.hazard.kind === 'press';
    drawRouteLabel(c, spec.cache.x + (underPress ? 95 : 0), spec.cache.y + (underPress ? 0 : -27),
      G.operation ? 'ТАЙНИК ОПЕРАЦИИ' : 'ЗАПАС ЛОМА', ROUTE_RISK);
  }
  const [bypassLabel, shortcutLabel] = spec.labels || [[spec.safe[1][0], -55], [19, -62]];
  drawRouteLabel(c, ...bypassLabel, spec.bypass.toUpperCase(), ROUTE_SAFE);
  drawRouteLabel(c, ...shortcutLabel, spec.shortcut.toUpperCase(), ROUTE_RISK);
}
