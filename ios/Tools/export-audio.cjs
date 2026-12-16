#!/usr/bin/env node
'use strict';

// Bundle PCM rendered by the game's original Web Audio graph. The browser is an
// authoring tool only. The native app reads the resulting data assets directly.
// Run with Node.js, Playwright and Chromium (or set ISKRA_CHROMIUM).
const fs = require('node:fs');
const path = require('node:path');
const { chromium } = require('playwright');
const levels = require('./audio-levels.cjs');

const sampleRate = 44_100;
const cues = {
  shot: ['shoot', 0.13],
  hit: ['hurt', 0.25],
  dash: ['dash', 0.27],
  land: ['clank', 0.16],
  overdrive: ['od', 1.12],
  warning: ['warn', 1.25],
  level: ['levelup', 0.57],
  victory: ['victory', 1.21],
  defeat: ['defeat', 1.23],
  gem: ['gem', 0.12],
  repair: ['heal', 0.40],
  scrap: ['coin', 0.20],
  bossBreak: ['bossDie', 1.40],
};
const music = { hangar: 1, battle: 2, boss: 3 };
const reactionCues = {
  reactionThermo: ['thermo', 0.36],
  reactionZap: ['zap', 0.16],
  reactionFlame: ['flame', 0.20],
  reactionFreeze: ['freeze', 0.22],
};
const bossCues = {
  bossWind: ['charge', 0.26],
  bossRail: ['rail', 0.34],
  bossImpact: ['thump', 0.26],
};
const weaponCues = {
  rocketLaunch: ['missile', 0.20],
  rocketGroundImpact: ['boom', 0.40],
};
const overdriveCues = {
  overdriveEnd: ['odEnd', 0.68],
};
const trigonCues = {
  trigonLaunch: ['swing', 0.20],
};
const matriarchCues = {
  matriarchLand: ['boom', 0.84, { big: true }],
};
const coreCues = {
  corePhaseBoom: ['tfBoom', 0.94],
  hiveCoreNodeBreak: ['kill', 0.10],
};
const phaseBlinkCues = {
  phaseBlink: ['blink', 0.27],
};
const assemblyCues = {
  assemblyCharge: ['tfStart', 0.79],
  formCharge: ['formUp', 1.65],
  formLock: ['formBoom', 2.35],
};
const cueGroups = [
  { argument: '--reactions-only', cues: reactionCues },
  { argument: '--boss-cues-only', cues: bossCues },
  { argument: '--weapon-cues-only', cues: weaponCues },
  { argument: '--overdrive-cues-only', cues: overdriveCues },
  { argument: '--trigon-cues-only', cues: trigonCues },
  { argument: '--matriarch-cues-only', cues: matriarchCues },
  { argument: '--core-cues-only', cues: coreCues },
  { argument: '--phase-blink-cues-only', cues: phaseBlinkCues },
  { argument: '--assembly-cues-only', cues: assemblyCues },
];
const sourcePath = path.resolve(__dirname, '../../iskra/js/audio.js');
const assets = process.env.ISKRA_AUDIO_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');

function renderAudio({ source, cues, music, extraCues, extraCueSeed, sampleRate, levels }) {
  // Add a small authoring bridge at the closure boundary. All synthesis,
  // instrumentation, harmony, filters, and mix gains remain the web source's.
  const end = /  return \{ init, sfx, setVol, vol, music, muffle, suspend, get ready\(\) \{[^\n]*\} \};\n\}\)\(\);\s*$/;
  if (!end.test(source)) throw new Error('The audio source closure has changed');
  const bridge = `
    return {
      init,
      renderCue(name, options) {
        if (!Object.hasOwn(S, name)) throw new Error('Unknown web sound ' + name);
        S[name](options);
        connectInputs();
      },
      loopFrames(track, sampleRate) {
        return Math.round(64 * 60 / BPM[track] / 4 * sampleRate);
      },
      renderMusic(track, cycle, seed) {
        mode = track;
        sector = 0;
        for (let pass = 0; pass < 3; pass++) {
          resetRandom(seed);
          for (let step = 0; step < 64; step++) playStep(step, (pass + step / 64) * cycle);
        }
        connectInputs();
      },
    };
  })();`;
  const instrumented = source.replace(end, bridge)
    .replace(/\bg\.connect\((bus \|\| sfxBus|musBus)\);/g, 'queueInput(g, $1);');
  const factory = new Function('window', 'Math', 'rand', 'setInterval', 'resetRandom', 'queueInput', 'connectInputs',
    `${instrumented}\nreturn AUDIO;`);
  const score = factory(undefined, Math);

  function graph(context, seed) {
    let state = seed;
    const inputs = new Map();
    function random() {
      state = (state + 0x6D2B79F5) | 0;
      let x = Math.imul(state ^ state >>> 15, 1 | state);
      x ^= x + Math.imul(x ^ x >>> 7, 61 | x);
      return ((x ^ x >>> 14) >>> 0) / 4294967296;
    }
    const math = Object.create(Math);
    Object.defineProperty(math, 'random', { value: random });
    function ProvidedContext() { return context; }
    function queueInput(node, bus) {
      if (!inputs.has(bus)) inputs.set(bus, []);
      inputs.get(bus).push(node);
    }
    function connectInputs() {
      for (const [bus, nodes] of inputs) {
        // Chromium tracks a bus's inputs in an unordered set. At PCM16
        // precision, different addition orders can change a least-significant
        // bit. Deterministic two-input sums retain each voice's original gain.
        let level = nodes;
        while (level.length > 1) {
          const next = [];
          for (let index = 0; index < level.length; index += 2) {
            if (index + 1 === level.length) {
              next.push(level[index]);
            } else {
              const pair = context.createGain();
              level[index].connect(pair);
              level[index + 1].connect(pair);
              next.push(pair);
            }
          }
          level = next;
        }
        level[0].connect(bus);
      }
      inputs.clear();
    }
    const audio = factory({ AudioContext: ProvidedContext }, math, (min, max) => min + random() * (max - min),
      () => 1, newSeed => { state = newSeed; }, queueInput, connectInputs);
    audio.init();
    return audio;
  }

  function encoded(samples) {
    const bytes = new Uint8Array(samples.length * 2);
    const view = new DataView(bytes.buffer);
    let peak = 0;
    for (let i = 0; i < samples.length; i++) {
      const sample = samples[i];
      if (!Number.isFinite(sample)) throw new Error('Non-finite audio sample');
      peak = Math.max(peak, Math.abs(sample));
      view.setInt16(i * 2, Math.round(Math.max(-1, Math.min(1, sample)) * 32767), true);
    }
    if (peak < 1 / 4096 || peak >= 1) throw new Error(`Unexpected audio peak ${peak}`);
    let binary = '';
    for (let start = 0; start < bytes.length; start += 32768) {
      binary += String.fromCharCode(...bytes.subarray(start, start + 32768));
    }
    return btoa(binary);
  }

  return (async () => {
    const renders = {};
    async function renderCues(recipes, cueSeed) {
      for (const [cue, [recipe, seconds, options]] of Object.entries(recipes)) {
        const frames = Math.round(seconds * sampleRate);
        const context = new OfflineAudioContext(1, frames, sampleRate);
        graph(context, cueSeed++).renderCue(recipe, options);
        const samples = (await context.startRendering()).getChannelData(0);
        // Apply export gain before conversion to PCM16 so quiet web
        // samples never magnify quantization noise. Music is unchanged.
        let sum = 0, peak = 0;
        for (const value of samples) { sum += value * value; peak = Math.max(peak, Math.abs(value)); }
        const target = levels[cue];
        if (!target || peak >= 1 || peak < 1 / 4096) throw Error('Invalid source level for ' + cue);
        const gain = Math.min(0.38 / peak, target / Math.sqrt(sum / samples.length));
        for (let i=0; i<samples.length; i++) samples[i] *= gain;
        renders[`sound-${cue}`] = encoded(samples);
      }
      return cueSeed;
    }
    let seed = await renderCues(cues, 0x1548a7);
    for (const [name, track] of Object.entries(music)) {
      // Query the actual BPM in the source rather than keeping a second table.
      const frames = score.loopFrames(track, sampleRate);
      const context = new OfflineAudioContext(1, frames * 3, sampleRate);
      graph(context, seed).renderMusic(track, frames / sampleRate, seed++);
      const samples = (await context.startRendering()).getChannelData(0);
      const loop = samples.slice(frames, frames * 2);
      // Keep every sample in the second pass. At its start, briefly interpolate
      // from the matching point in the third pass so filter tails wrap naturally.
      const edge = Math.round(0.008 * sampleRate);
      for (let i = 0; i < edge; i++) {
        const t = i / edge;
        const mix = t * t * (3 - 2 * t);
        loop[i] = samples[frames * 2 + i] * (1 - mix) + loop[i] * mix;
      }
      renders[`music-${name}`] = encoded(loop);
    }
    await renderCues(extraCues, extraCueSeed);
    return renders;
  })();
}

function pcmWave(pcm) {
  const header = Buffer.alloc(44);
  header.write('RIFF', 0);
  header.writeUInt32LE(36 + pcm.length, 4);
  header.write('WAVEfmt ', 8);
  header.writeUInt32LE(16, 16);
  header.writeUInt16LE(1, 20);
  header.writeUInt16LE(1, 22);
  header.writeUInt32LE(sampleRate, 24);
  header.writeUInt32LE(sampleRate * 2, 28);
  header.writeUInt16LE(2, 32);
  header.writeUInt16LE(16, 34);
  header.write('data', 36);
  header.writeUInt32LE(pcm.length, 40);
  return Buffer.concat([header, pcm]);
}

async function run() {
  const source = fs.readFileSync(sourcePath, 'utf8');
  const groupIndex = cueGroups.findIndex(({ argument }) => process.argv.includes(argument));
  const selectedGroup = cueGroups[groupIndex];
  const selectedCues = selectedGroup ? {} : cues;
  const selectedMusic = selectedGroup ? {} : music;
  const extraCues = selectedGroup?.cues ?? Object.assign({}, ...cueGroups.map(group => group.cues));
  const earlierGroups = selectedGroup ? cueGroups.slice(0, groupIndex) : [];
  const extraCueSeed = 0x2257c1 + earlierGroups.reduce((count, group) => count + Object.keys(group.cues).length, 0);
  const browser = await chromium.launch({ executablePath: process.env.ISKRA_CHROMIUM,
    args: ['--disable-background-networking'] });
  let results;
  try {
    const tab = await browser.newPage({ offline: true });
    results = await tab.evaluate(renderAudio, { source, cues: selectedCues, music: selectedMusic, extraCues, extraCueSeed, sampleRate, levels: levels.targets });
  } finally {
    await browser.close();
  }
  const names = [...Object.keys({ ...selectedCues, ...extraCues }).map(cue => `sound-${cue}`),
    ...Object.keys(selectedMusic).map(track => `music-${track}`)];
  if (Object.keys(results).length !== names.length || names.some(name => !results[name])) {
    throw new Error('Missing audio assets; no files were emitted');
  }
  for (const name of names) {
    const directory = path.join(assets, `${name}.dataset`);
    const filename = `${name}.wav`;
    fs.mkdirSync(directory, { recursive: true });
    fs.writeFileSync(path.join(directory, filename), pcmWave(Buffer.from(results[name], 'base64')));
    fs.writeFileSync(path.join(directory, 'Contents.json'), `${JSON.stringify({
      data: [{ filename, idiom: 'universal' }], info: { author: 'xcode', version: 1 },
    }, null, 2)}\n`);
  }
  console.log(`Exported ${Object.keys(selectedCues).length + Object.keys(extraCues).length} web sound cues and ${Object.keys(selectedMusic).length} music loops`);
}

run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
