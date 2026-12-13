'use strict';

const AIR_RAID = {
  intro: 1.25, regroup: 1.45, windup: 1.65, strike: .36, scatter: .80, retreat: 4,
  separation: 82, leadWidth: 44, wingWidth: 26, passes: 2,
};

function setAirRaidPhase(raid, state, duration) {
  raid.state = state;
  raid.duration = raid.remaining = duration;
  raid.t = 0;
}

function startAirRaid(event = {}) {
  if (G.airRaid) return;
  const entry = event.entry;
  const ang = entry?.ang ?? ((gameRandom() < .5 ? 0 : Math.PI) + gameRand(-.34, .34));
  const dx = Math.cos(ang), dy = Math.sin(ang);
  const distance = Math.min(380, VIEW.hw + 55);
  const x = entry?.x ?? P.x - dx * distance, y = entry?.y ?? P.y - dy * distance;
  const leader = spawnEnemy('saucer', x, y);
  leader.ang = ang;
  const raid = { leader, drones: [], lanes: [], ang, passes: 0, maxPasses: event.passes ?? AIR_RAID.passes, hit: false };
  if (event.operationRaid) {
    raid.operationRaid = event.operationRaid;
    raid.regroupDuration = event.regroup;
    leader.hp = leader.maxHp = event.leaderHp;
  }
  leader.airGroup = raid;
  const tailSlots = event.pairSize === 1 ? [18] : [18, 41];
  for (const side of [-1, 1]) for (const tail of tailSlots) {
    const span = side * AIR_RAID.separation;
    const drone = spawnEnemy('wingdrone', x - dy * span - dx * tail, y + dx * span - dy * tail);
    Object.assign(drone, { airGroup: raid, airSide: side, airTail: tail, ang });
    raid.drones.push(drone);
  }
  G.airRaid = raid;
  setAirRaidPhase(raid, 'approach', event.approach ?? AIR_RAID.intro);
  if (raid.operationRaid) UI.banner('ПЕРЕХВАТ · ' + raid.operationRaid + '/2', 'Сбейте ведущую тарелку до её ухода', 'red');
  else UI.banner('НАЛЁТ РОЯ', 'Тарелка ведёт звено · держитесь между полосами', 'red');
  AUDIO.sfx('warn');
}

function clearAirRaidLanes(raid) {
  raid.lanes.length = 0;
  raid.leader.airLane = null;
  for (const drone of raid.drones) drone.airLane = null;
}

function airRaidPilotReady(e) {
  return e.alive && !(e.st.freezeT > 0 || e.st.stunT > 0 || e.mag);
}

function lockAirRaidLanes(raid) {
  const leader = raid.leader;
  const x = P.x - leader.x, y = P.y - leader.y, range = Math.hypot(x, y);
  if (range > 18) raid.ang = Math.atan2(y, x);
  const dx = Math.cos(raid.ang), dy = Math.sin(raid.ang);
  const len = clamp(range + 290, 430, 680);
  raid.hit = false;
  for (const side of [0, -1, 1]) {
    const pilots = side ? raid.drones.filter(e => e.airSide === side && airRaidPilotReady(e)) : [leader];
    if (!pilots.length) continue;
    const offset = side * AIR_RAID.separation;
    const lane = { x: leader.x - dy * offset, y: leader.y + dx * offset, ang: raid.ang,
      len, w: side ? AIR_RAID.wingWidth : AIR_RAID.leadWidth, pilots };
    raid.lanes.push(lane);
    for (const pilot of pilots) pilot.airLane = lane;
  }
  setAirRaidPhase(raid, 'windup', AIR_RAID.windup);
  AUDIO.sfx('charge');
}

function airRaidCovers(lane, x, y) {
  const dx = Math.cos(lane.ang), dy = Math.sin(lane.ang);
  const px = x - lane.x, py = y - lane.y;
  const forward = px * dx + py * dy;
  return forward >= 0 && forward <= lane.len && Math.abs(py * dx - px * dy) <= lane.w / 2;
}

function checkAirRaidStrike(raid) {
  if (raid.hit || G.state !== 'play') return;
  for (const lane of raid.lanes) {
    const source = lane.pilots.find(airRaidPilotReady);
    if (!source || !airRaidCovers(lane, P.x, P.y)) continue;
    raid.hit = true;
    hurtPlayer(source.dmg, source);
    return;
  }
}

function airRaidPilotDown(e) {
  const raid = e.airGroup;
  e.airLane = null;
  if (e === raid.leader) {
    if (raid.operationRaid) operationRaidEnded(raid, false);
    clearAirRaidLanes(raid);
    dropItem(e.x, e.y, 'scrap', 5);
    if (raid.drones.some(drone => drone.alive)) {
      setAirRaidPhase(raid, 'scatter', AIR_RAID.scatter);
      UI.banner('СТРОЙ РАССЫПАЛСЯ', 'Наводчик сбит', 'cyan');
      AUDIO.sfx('clank');
    } else finishAirRaid(raid, false);
  } else {
    raid.lanes = raid.lanes.filter(lane => lane.pilots.some(pilot => pilot.alive));
  }
}

function finishAirRaid(raid, retreat) {
  if (raid.operationRaid && retreat && raid.leader.alive) operationRaidEnded(raid, true);
  for (const drone of raid.drones) {
    drone.airGroup = null;
    if (retreat) drone.alive = false;
  }
  raid.leader.airGroup = null;
  if (retreat) raid.leader.alive = false;
  G.airRaid = null;
}

function updateAirRaid(dt) {
  const raid = G.airRaid;
  if (!raid || G.freezeT > 0 || G.state !== 'play') return;
  if (raid.state === 'windup' && !airRaidPilotReady(raid.leader)) return;
  raid.t += dt;
  raid.remaining = raid.duration - raid.t;
  if (raid.state === 'strike' && raid.remaining > 0) checkAirRaidStrike(raid);
  if (raid.state === 'retreat' && !G.benchmark && ![raid.leader, ...raid.drones].some(e => e.alive && onScreen(e, 70))) {
    finishAirRaid(raid, true);
    return;
  }
  if (raid.remaining > 0) return;

  switch (raid.state) {
    case 'approach':
      if (airRaidPilotReady(raid.leader)) lockAirRaidLanes(raid);
      break;
    case 'windup':
      // Remove lanes whose last shooter was disabled during the warning.
      raid.lanes = raid.lanes.filter(lane => lane.pilots.some(airRaidPilotReady));
      raid.passes++;
      setAirRaidPhase(raid, 'strike', AIR_RAID.strike);
      AUDIO.sfx('zap');
      checkAirRaidStrike(raid);
      break;
    case 'strike':
      clearAirRaidLanes(raid);
        if (raid.passes < raid.maxPasses) {
        raid.ang += Math.PI;
        setAirRaidPhase(raid, 'approach', raid.regroupDuration ?? AIR_RAID.regroup);
      } else setAirRaidPhase(raid, 'retreat', AIR_RAID.retreat);
      break;
    case 'scatter': finishAirRaid(raid, false); break;
    case 'retreat': finishAirRaid(raid, true); break;
  }
}

function airRaidPilot(e, dt) {
  const raid = e.airGroup;
  if (!raid) {
    AI.ranged(e, dt);
    return;
  }
  const dx = Math.cos(raid.ang), dy = Math.sin(raid.ang);
  const side = e.airSide || 0, tail = e.airTail || 0;
  if (raid.state === 'strike' || raid.state === 'retreat') {
    const speed = raid.state === 'strike' ? 550 : 370;
    e.vx = dx * speed;
    e.vy = dy * speed;
    return;
  }
  if (raid.state === 'scatter') {
    e.vx = -dy * side * 135 - dx * tail;
    e.vy = dx * side * 135 - dy * tail;
    e.ai.cd = 0.55 + tail * 0.02;
    return;
  }
  const span = side * AIR_RAID.separation;
  let x, y;
  if (raid.state === 'windup') {
    const lane = raid.lanes[0];
    if (!lane) { e.vx = 0; e.vy = 0; return; }
    x = lane.x - dy * span - dx * tail;
    y = lane.y + dx * span - dy * tail;
  } else {
    const distance = 120 + tail;
    x = P.x - dx * distance - dy * span;
    y = P.y - dy * distance + dx * span;
  }
  const dxTo = x - e.x, dyTo = y - e.y;
  const gain = Math.min(6, (e === raid.leader ? 224 : 260) / Math.max(1, Math.hypot(dxTo, dyTo)));
  e.vx = dxTo * gain;
  e.vy = dyTo * gain;
}
