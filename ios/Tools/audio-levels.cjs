'use strict';
// Target RMS for the whole one-shot, before the player's volume setting.
// Keep unused headroom for simultaneous copies, ambient music and alerts.
// These recipes run at export time only.
const rms = Object.freeze({
  shot: .013, hit: .026, dash: .021, land: .013, overdrive: .041, warning: .043,
  level: .025, victory: .034, defeat: .028, gem: .006, repair: .018, scrap: .010,
  bossBreak: .047, bossWind: .032, bossRail: .032, bossImpact: .033,
  reactionFlame: .020, reactionZap: .017, reactionThermo: .022, reactionFreeze: .020,
  rocketLaunch: .014, rocketGroundImpact: .020, overdriveEnd: .023, trigonLaunch: .015,
  matriarchLand: .034, corePhaseBoom: .034, hiveCoreNodeBreak: .017, phaseBlink: .020,
  assemblyCharge: .024, formCharge: .026, formLock: .041,
  rotaryTap: .015, pulseNeedle: .016, plasmaVolley: .032, plasmaCrack: .020,
  voltArc: .018, voltShot: .026, rocketCrown: .017, couplingOpen: .032, couplingLock: .049, couplingPair: .034
});
function measure(values) {
  let peak=0, energy=0;
  for (const sample of values) {
    if (!Number.isFinite(sample)) throw Error('Non-finite audio sample');
    peak=Math.max(peak,Math.abs(sample)); energy+=sample*sample;
  }
  return {peak, rms:Math.sqrt(energy/values.length)};
}
exports.targets = rms;
exports.gain = function gain(values, name) {
  const meter=measure(values);
  if (!(name in rms) || meter.rms<1e-5 || meter.peak>=1) throw Error('Invalid original cue: '+name);
  return Math.min(.38/meter.peak, rms[name]/meter.rms);
};
if (require.main===module) {
  const fs=require('node:fs'),path=require('node:path');
  const dir=process.env.ISKRA_AUDIO_OUTPUT || path.resolve(__dirname,'../IskraIOS/Assets.xcassets');
  for(const [name,target] of Object.entries(rms)) {
    const key='sound-'+name, bytes=fs.readFileSync(path.join(dir,key+'.dataset',key+'.wav'));
    if(bytes.readUInt16LE(22)!==1 || bytes.readUInt32LE(24)!==44100 || bytes.readUInt16LE(34)!==16 ||
        bytes.length!==44+bytes.readUInt32LE(40)) throw Error('Invalid PCM format: '+name);
    const values=Array.from({length:(bytes.length-44)/2},(_,i)=>bytes.readInt16LE(44+2*i)/32768);
    const meter=measure(values);
    if(meter.peak>.381 || meter.rms>target*1.03 || meter.rms<target*.72)
      throw Error(name+' outside its level range: '+JSON.stringify(meter));
  }
  console.log('Verified '+Object.keys(rms).length+' PCM effects including all paired-loadout and alert cues');
}
