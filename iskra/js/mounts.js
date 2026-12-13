'use strict';
/* ===== Орудия на корпусе: слоты крепления и дульные срезы (сами модули — в robot3d.js) ===== */

const SLOTS = ['armR', 'armL', 'shR', 'shL', 'back', 'chest'];
const SLOT_NAME = { armR: 'правый манипулятор', armL: 'левый манипулятор', shR: 'правое плечо', shL: 'левое плечо', back: 'спинная рама', chest: 'грудной порт' };
const SLOT_PREF = {
  blaster: ['armR', 'armL'], flamer: ['armL', 'armR'], cryo: ['armR', 'armL'], saw: ['armL', 'armR'],
  missiles: ['shR', 'shL'], drones: ['shL', 'shR'], arc: ['shR', 'shL'],
  rail: ['back', 'shR', 'shL'], mines: ['back', 'chest'], gravity: ['chest', 'back'], nanites: ['chest', 'back'], shock: ['chest', 'back'],
  magnet: ['armL', 'armR'], trigon: ['armR', 'armL'], beltgun: ['armR', 'armL'],
  cannon: ['armL', 'armR'], grenadeLauncher: ['armL', 'armR', 'shL', 'shR'], deflector: ['chest', 'shL', 'shR', 'back'],
};
function baseOf(w) { return w.evo ? EVOS[w.id].from : w.id; }
function canMountWeapon(id, slot) {
  return Boolean(SLOT_PREF[id]?.includes(slot));
}
function assignSlot(id, weapons, allowFallback = false) {
  const used = new Set(weapons.map(w => w.slot));
  const preferred = SLOT_PREF[id]?.find(slot => !used.has(slot));
  return preferred || (allowFallback ? SLOTS.find(slot => !used.has(slot)) : undefined);
}
function compatibleWeaponMoves(weapon, weapons) {
  return (SLOT_PREF[baseOf(weapon)] || []).filter(slot => slot !== weapon.slot).flatMap(slot => {
    const other = weapons.find(item => item.slot === slot);
    if (other && !canMountWeapon(baseOf(other), weapon.slot)) return [];
    return [{ slot, other }];
  });
}
function slotHost(slot) {
  if (slot === 'armR') return { only: 'arms', armSide: 1 };
  if (slot === 'armL') return { only: 'arms', armSide: -1 };
  if (slot === 'back') return { only: 'back' };
  return { only: 'core' };
}
// опорные точки модели игрока на текущем шаге симуляции (одна сборка модели на шаг)
function playerPoints() {
  if (P._pts && P._ptsT === G.time && P._ptsV === P.view && P._ptsL === P.look) return P._pts;
  P._pts = robotPoints(P.look, G.time, playerOpts(), playerMesh());
  P._ptsT = G.time; P._ptsV = P.view; P._ptsL = P.look;
  return P._pts;
}
// мировая точка дульного среза модуля (для вылета снарядов)
function muzzleWorld(w, anchor) {
  if (!P || !P.look) return { x: 0, y: 0 };
  const R = playerPoints(), a = R.an[anchor] || R.an[w.slot || 'chest'];
  if (a) return { x: P.x + a.x, y: P.y + upY(a.y) };
  return { x: P.x + Math.cos(P.aim) * 12 * R.k, y: P.y + Math.sin(P.aim) * 12 * R.k - upY(6 * R.k) };
}
