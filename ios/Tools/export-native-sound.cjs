#!/usr/bin/env node
'use strict';
// Short synthetic cues. Offline, deterministic, mono PCM16. Peak and decay
// leave room for several devices while boss and alarm sounds are playing.
const path = require('node:path');
const fs = require('node:fs');
const levels = require('./audio-levels.cjs');
const out = process.env.ISKRA_AUDIO_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');
const rate = 44100, tau = Math.PI * 2;
const checking = process.argv.includes('--check');
function write(file, data) {
  if (checking) {
    if (!fs.readFileSync(file).equals(Buffer.from(data))) throw Error('Stale sound: ' + file);
  } else {
    fs.mkdirSync(path.dirname(file), {recursive:true});
    fs.writeFileSync(file, data);
  }
}
function bake(name, duration, level, recipe) {
  const count = Math.floor(rate*duration);
  const buffer = Buffer.alloc(44+2*count);
  buffer.write('RIFF');
  buffer.writeUInt32LE(36+2*count,4);
  buffer.write('WAVEfmt ',8);
  buffer.writeUInt32LE(16,16);
  buffer.writeUInt16LE(1,20); buffer.writeUInt16LE(1,22);
  buffer.writeUInt32LE(rate,24); buffer.writeUInt32LE(rate*2,28);
  buffer.writeUInt16LE(2,32); buffer.writeUInt16LE(16,34);
  buffer.write('data',36); buffer.writeUInt32LE(2*count,40);
  const samples = new Float32Array(count);
  let seed = 16413, low = 0, upper = 0, energy = 0;
  for(let i=0;i<count;i++){
    const t=i/rate;
    seed = (Math.imul(seed,1664525)+1013904223)>>>0;
    const random = seed/2147483648-1;
    low += .027*(random-low);
    upper += .47*(random-upper);
    const value = recipe(t,low*3,upper-low);
    const envelope = Math.min(1, i/24, (count-1-i)/500);
    const sample = Math.tanh(value) * envelope * level;
    energy += sample*sample;
    samples[i]=sample;
  }
  if (energy/count < .00004 || energy/count > .03) throw Error('Unexpected energy '+name);
  const gain = levels.gain(samples, name);
  for (let i=0; i<count; i++) buffer.writeInt16LE(Math.round(samples[i]*gain*32767),44+2*i);
  const key = 'sound-'+name, file=key+'.wav', folder=path.join(out,key+'.dataset');
  write(path.join(folder, file),buffer);
  write(path.join(folder,'Contents.json'), JSON.stringify({data:[{filename:file,idiom:'universal'}],
    info:{author:'xcode',version:1}},null,2)+'\n');
}
function sweep(t, hz, start, bend, decay) {
  if(t<0)return 0;
  return Math.sin(tau*(hz*t+(start-hz)*bend*(1-Math.exp(-t/bend))))*Math.exp(-t/decay);
}
function tick(t, tone, h, body=1) {
  if(t<0)return 0;
  return .72*h*Math.exp(-t/.014) + body*sweep(t,tone,4*tone,.006,.029)
    + .36*sweep(t,tone*4.18,tone*7,.002,.013);
}
bake('rotaryTap',.115,.35,(t,l,h)=>
  .89*tick(t,141,h)+.38*tick(t-.019,312,h,.52)+.8*l*Math.exp(-t/.042));
bake('voltShot',.255,.36,(t,l,h)=>
  sweep(t,186,1740,.037,.071)+.37*sweep(t+.001,322,2340,.028,.064)
  +.25*sweep(t-.051,313,795,.033,.076)+.66*h*Math.exp(-t/.038));
bake('voltArc',.156,.22,(t,l,h)=>{
  const crack = .54+.46*Math.sin(t*704+Math.sin(238*t)*3.2);
  return crack*(1.72*h+.56*sweep(t,1350,3350,.015,.083))*Math.exp(-t/.052);
});
bake('couplingOpen',.372,.32,(t,l,h)=>
  tick(t,228,h)+.66*tick(t-.064,340,h)+.21*Math.sin(tau*t*(205+476*t))*Math.sin(Math.PI*t/.372)
  +.42*(l+h)*Math.sin(Math.PI*t/.372)**3);
bake('couplingLock',.326,.46,(t,l,h)=>
  .65*tick(t,423,h)+tick(t-.028,135,h)+.7*sweep(t-.034,89,181,.007,.072)
  +.18*sweep(t-.044,1174,1372,.008,.072)+.18*sweep(t-.097,1568,1674,.006,.068));
// Two short relay clicks and a rising fifth behind the second one.
bake('couplingPair',.32,.29,(t,l,h)=>
  .36*tick(t,253,h)+.25*tick(t-.086,390,h)
  +.44*sweep(t,522.5,474,.013,.081)+.44*sweep(t-.082,784,748,.011,.094)
  +.10*sweep(t-.093,1568,1640,.004,.064));
bake('rocketCrown',.47,.19,(t,l,h)=>{
  let v=0;
  for(let i=0;i<8;i++){
    const x=t-.060-i*.036-.012*Math.sin(i*9.52);
    if(x>=0) v+=.72*sweep(x,590+i*102,1720+i*83,.011,.029)+1.2*h*Math.exp(-x/.009);
  }
  return v*.76;
});
bake('pulseNeedle',.172,.25,(t,l,h)=>
  .89*sweep(t,604,2470,.009,.049)+.29*sweep(t-.009,850,1556,.019,.036)
  +.36*tick(t,343,h,.47)+.25*h*Math.exp(-t/.031));
bake('plasmaVolley',.327,.36,(t,l,h)=>
  sweep(t,119,637,.026,.109)+.37*sweep(t,239,1245,.031,.083)
  +.46*sweep(t-.025,153,307,.039,.096)+.59*l*Math.exp(-t/.055)
  +.38*h*Math.exp(-t/.019));
bake('plasmaCrack',.196,.29,(t,l,h)=>
  .68*sweep(t,157,560,.011,.056)+.59*sweep(t-.018,102,340,.026,.063)
  +.65*l*Math.exp(-t/.041)+.81*h*Math.exp(-t/.029)
  +.24*sweep(t-.038,816,1495,.008,.036));
console.log('Verified ten native sound cues');
