#!/usr/bin/env node
'use strict';

const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');

const web = path.resolve(__dirname, '../../iskra');
const assets = process.env.ISKRA_SHOULDER_ROOTS_OUTPUT || path.resolve(__dirname, '../IskraIOS/Assets.xcassets');

function renderShoulderRoots() {
  const pitch = VIEW_PITCH.front;
  const round = value => Math.round(value * 1e6) / 1e6;
  const roots = {};
  const donorCores = [0, 1, 2].map(rank => ({ rank })).concat(
    Object.keys(activePartBranches('core')).flatMap(branch => [3, 4, 5].map(rank => ({ rank, branch }))));

  for (const robot of ROBOTS) {
    const stock = startPartsFor(robot);
    const donor = robot.id === 'iskra' || robot.id === 'osa';
    for (const core of donor ? donorCores : [stock.core]) {
      const look = makeLook(robot, { ...stock, core }, 0, 0);
      const scale = robotK(look, 'front');
      for (let heading = 0; heading < 8; heading++) {
        const yaw = -heading * Math.PI / 4;
        const mesh = buildRobot(look, robotPose(look, 0.19, { static: true, aim: yaw, hd: yaw, mounts: [] }));
        // The first cap of each fixed shoulder cylinder is seated inside the
        // torso. Its location is independent of the width of the moving arm.
        const couplings = mesh.prims.filter(piece => piece.g === 'arms' && piece.side === 0);
        if (couplings.length !== 2) throw new Error(`Missing stock shoulder carriers for ${robot.id}`);
        const id = `${donor ? 'chassis' : 'roster'}-part-${robot.id}-core-${core.rank}${core.branch || ''}-${heading}`;
        for (const [index, slot] of ['armL', 'armR'].entries()) {
          const cap = mesh.F[couplings[index].f0];
          const [x, y, z] = cap.v.reduce((center, vertex) => center.map((sum, axis) =>
            sum + mesh.V[vertex][axis] / cap.v.length), [0, 0, 0]);
          roots[`${id}#${slot}`] = [round(x * scale), round((y * Math.sin(pitch) + z * Math.cos(pitch)) * scale)];
        }
      }
    }
  }
  return roots;
}

async function run() {
  const scripts = [...fs.readFileSync(path.join(web, 'index.html'), 'utf8').matchAll(/<script src="([^\"]+\.js)"><\/script>/g)]
    .map(match => match[1]).filter(script => script !== 'js/main.js');
  const browser = await chromium.launch({ executablePath: process.env.ISKRA_CHROMIUM });
  try {
    const page = await browser.newPage();
    await page.route('**/*', route => route.abort());
    for (const script of scripts) await page.addScriptTag({ path: path.join(web, script) });
    const roots = await page.evaluate(renderShoulderRoots);
    const name = 'ChassisShoulderRoots';
    const directory = path.join(assets, `${name}.dataset`), filename = `${name}.json`;
    fs.mkdirSync(directory, { recursive: true });
    fs.writeFileSync(path.join(directory, 'Contents.json'), `${JSON.stringify({ data: [{ filename, idiom: 'universal' }],
      info: { author: 'xcode', version: 1 } }, null, 2)}\n`);
    fs.writeFileSync(path.join(directory, filename), `{\n${Object.keys(roots).sort().map(key =>
      `  ${JSON.stringify(key)}: ${JSON.stringify(roots[key])}`).join(',\n')}\n}\n`);
    console.log(`Exported ${Object.keys(roots).length} authored shoulder roots`);
  } finally {
    await browser.close();
  }
}

run().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
