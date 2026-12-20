'use strict';

// The continuous shoulder cap rests on the top belt, turns over the
// bearing and stops above the moving arm. The cradle takes the same axle
// whether a payload comes from this chassis or from another assembly.
function workshopFittedShoulder(m, root, pad, roof, depth, variant, reveal) {
  const rank = m.fittedRank;
  const heavy = m.fittedFinish === 'tank';
  const hood = m.fittedFinish === 'snake';
  const spread = rank >= 4 ? (rank-3) * (heavy || hood ? .68 : .36) : 0;
  depth += spread;
  const edge = (x, y, top, bottom) => [[x,-y+.8,top],[x,y-.8,top],
    [x,y,top-.62],[x,y,bottom+.5],[x,y-.65,bottom],[x,-y+.65,bottom],
    [x,-y,bottom+.5],[x,-y,top-.62]];
  const underside = Math.max(33.7,roof-(heavy ? 2.38 : 1.42));
  const points = [
    ...edge(root,heavy ? 3.65 : depth,32.96,30.48),
    ...edge(pad-2.94,depth,roof+.87,underside),
    ...edge(pad+2.5,depth-.08,roof+.87,underside),
    // Keep the entire overhang above the rotating shoulder, including
    // the outer rim at the widest rank (joint centre 30, radius 3.55).
    ...edge(pad+3.65+spread,depth-.7,roof+(heavy ? -.65 : .22),underside)
  ];
  const section = [0,1,2,3,4,5,6,7];
  const sides = [section, section.map(i=>24+i)];
  for (const base of [0,8,16]) for (const i of section) {
    const j = (i+1)%8;
    sides.push([base+i,base+j,base+j+8,base+i+8]);
  }
  const cap = m.poly(points,sides,'armor');
  cap[18].tone = 'armorRim';
  // Keep the cast outline when fitting an edition rack. Its badge lives on
  // the exposed top ledge, clear of the bearing and the moving payload.
  if (variant)
    paintModuleRarity(m,cap[10],variant,[pad,depth-1.42,roof+.87],[1.26,0,0],[0,.38,0],reveal);
  if (heavy) {
    insetArmorPanel(m,cap[10],1);
    cap[3].tone=cap[11].tone=cap[19].tone='armorRim';
  } else {
    insetArmorPanel(m,cap[2],.80);
    insetArmorPanel(m,cap[10],.78);
    if (rank >= 4) insetArmorPanel(m,cap[18],.78);
    if (rank === 5) insetArmorPanel(m,cap[12],.8);
  }
  // Shallow bearing seats leave the empty shoulder with a continuous outline.
  for (const sign of [-1,1]) {
    const x = pad + sign * 2.35;
    m.prism([[-2.2,roof+.5],[2.2,roof+.5],[2.2,roof+1.17],
      [1.32,roof+1.92],[-1.32,roof+1.92],[-2.2,roof+1.17]],x-.62,x+.62,'x','d');
  }
}


// A shallow shell following the slope of the original shoulder armour. Its
// outside edge stops above the arm joint, leaving the upper arm free to swing.
function workshopShoulderShell(m, root, pad, roof, depth, variant, reveal) {
  const section = (x, halfDepth, bottom, top) => {
    const round = (top-bottom)*.30;
    return [[x,-halfDepth+.9,top],[x,halfDepth-.9,top],[x,halfDepth,top-round],
      [x,halfDepth,bottom+round],[x,halfDepth-.9,bottom],[x,-halfDepth+.9,bottom],
      [x,-halfDepth,bottom+round],[x,-halfDepth,top-round]];
  };
  const seat=section(root+1.8,depth,roof-1.0,roof+.7);
  const faces=[[0,1,2,3,4,5,6,7],[8,9,10,11,12,13,14,15]];
  for (let i=0;i<8;i++) {
    const j=(i+1)%8;
    faces.push([i,j,j+8,i+8]);
  }
  const stem=m.poly([...section(root,3,31.15,32.9),...seat],faces,'m');
  const cap=m.poly([...seat,...section(pad+4.25,depth-.55,roof-.68,roof+.58)],faces,'l');
  stem[1].hid=true; cap[0].hid=true;
  if (!variant) return;
  paintModuleRarity(m, cap[1], variant, [pad+4.25,0,roof-.05], [0,1.73,0], [0,0,.53], reveal);
  const top = x => lerp(roof+.7, roof+.58, (x-root-1.8)/(pad+4.25-root-1.8));
  const x = pad + 3.1;
  paintModuleRarity(m, cap[2], variant, [x,0,top(x)], [0,1.73,0], [.98,0,top(x+.98)-top(x)], reveal);
}

// Installed weapons share one local interface. Its forward axis is +Y and its
// sole reaches -1.9 on Z. The carrier stays with its host during disassembly.
function workshopMounts(m, L, ly, ps, casting = null) {
  const weapons = ps.mounts || [];
  const weapon = slot => weapons.find(item => item.slot === slot);
  // Empty and loaded supports must have the same location. Their baked
  // versions can be interchanged without moving the head or another module.
  const shoulderBaseX = Math.max(ly.tw + 2.55, 15.5);
  const bastion = L.parts.core.rank >= 3 && L.parts.core.branch === 'A';
  const roof = bastion ? 36.15 : 34.85;
  const shoulderY = -1.15;
  const saved = [m.g, m.side, m.slot, m.rv, m.hostSlot];
  m.g = 'core';
  m.side = 0;
  m.slot = null;
  m.rv = undefined;

  function mount(slot, w, x, y, z, facing) {
    m.hostSlot = null;
    m.push();
    m.t(x, y, z);
    if (facing) m.rz(facing);
    m.mark('socket_' + slot, 0, 0, 0);
    if (w && !w.hidden) {
      m.slot = slot;
      m.rv = w.reveal;
      buildModule3(m, w, L.pal, ps);
      m.slot = null;
      m.rv = undefined;
    } else {
      m.anchor(slot, 0, 0, 0, 0, 1, 0);
    }
    m.pop();
  }

  for (const side of [-1, 1]) {
    const slot = side > 0 ? 'shR' : 'shL', w = weapon(slot);
    const pad = shoulderBaseX;
    const x = side * pad;
    m.hostSlot = slot;
    m.push();
    m.t(0, shoulderY, 0); m.sc(side,1,1);
    const depth = L.robot==='goliath' && L.parts.core.rank>=1 ? 4.6 : 3.9;
    // The saddle reaches both cheeks wherever the bearing is seated.
    const variant = w?.variant && !w.hidden && baseOf(w)==='missiles' && moduleVariant('rockets', w.variant);
    const fitted = m.fittedShell;
    if (casting) casting.deck(m, ly.tw, pad, roof, depth, variant, w?.reveal);
    else if (fitted) workshopFittedShoulder(m, ly.tw*.73, pad, roof, depth, variant, w?.reveal);
    else workshopShoulderShell(m, ly.tw*.73, pad, roof, depth, variant, w?.reveal);
    m.pop();
    // Native decks use a flush insert here. The original browser fork
    // keeps its two cheeks. In either case the axle leaves with the module.
    m.push();
    m.t(x, shoulderY, roof+2.62);
    m.mark('bearing_'+slot,side*3.05,0,0);
    if (!fitted && !casting) for (const sign of [-1,1]) {
      const centre=sign*2.47;
      m.prism([[-1.95,-2.45],[1.95,-2.45],[1.95,.7],[1.28,1.8],
        [0,2.14],[-1.28,1.8],[-1.95,.7]],centre-.72,centre+.72,'x',m.fittedShell ? 'd' : 'm');
    }
    if (w && !w.hidden) {
      m.hostSlot=null; m.slot=slot; m.rv=w.reveal;
      m.strut([-3.12,0,0],[3.12,0,0],2.02,2.02,8,'d');
      m.slot=null; m.rv=undefined;
    } else if (casting && !w) {
      m.hostSlot=null; m.slot=slot;
      casting.cover(m);
      m.slot=null;
    } else if (fitted && !w) {
      // Short guide between the two bearing cheeks. It leaves with the cap,
      // so the axle can occupy the same channel when a module is fitted.
      m.hostSlot=null; m.slot=slot;
      workshopHousing(m,0,0,3.44,4.62,-1.84,-1.04,'d');
      m.box(-1.19,-1.59,-1.10,1.19,1.59,-.76,'l');
      m.slot=null;
    }
    const oldAxle=m.sharedShoulderAxle;
    m.sharedShoulderAxle=!!w && baseOf(w)==='missiles';
    m.rx(m.sharedShoulderAxle ? workshopMissileRackPitch(w.anim?.rackShots,ps.t||0,w.id==='skyguard') : (w?.anim?.fire||0)*.105);
    mount(slot,w,0,0,3.82,0);
    m.sharedShoulderAxle=oldAxle;
    m.pop();
  }

  const chest = weapon('chest');
  const chestY = m.workshopChestY ?? m.coreFy ?? 5.5;
  const chestZ = m.beltHeight ?? 20.25;
  // A fixed seat survives swapping a blank cover with a loaded receiver.
  m.hostSlot=null;
  m.mark('chestSeat',0,chestY,chestZ);
  m.hostSlot='chest';
  // The keyed belt receiver sits below the power core. Its pad is part of
  // the removable slot, so a fitted device never sits on top of a blank.
  if (m.fittedShell && !chest) {
    const pad = (w,h) => [[-w+.68,-h],[w-.68,-h],[w,-h+.61],[w,h-.61],
      [w-.68,h],[-w+.68,h],[-w,h-.61],[-w,-h+.61]];
    m.push();
    m.t(0,chestY,chestZ);
    m.prism(pad(3.08,1.55),-.48,.45,'y','l');
    m.prism(pad(2.61,1.16),.43,.73,'y','d');
    m.box(-1.26,.72,-.31,1.26,.8,.31,'l');
    m.pop();
  } else {
    m.prism([[-2.85,chestZ-.85],[-2.0,chestZ-1.6],[2.0,chestZ-1.6],[2.85,chestZ-.85],
      [2.85,chestZ+1.3],[-2.85,chestZ+1.3]],chestY-.5,chestY+.55,'y','m');
    m.box(-1.62, chestY + 0.35, chestZ - 1.15, 1.62, chestY + (chest ? 2.55 : 0.72), chestZ + 1.15, 'd');
  }
  mount('chest', chest, 0, chestY + (chest ? 4.25 : 0.73), chestZ, 0);

  m.g = 'back';
  const rear = weapon('back');
  const rearId = rear ? baseOf(rear) : null;
  const left = weapon('shL'), right = weapon('shR');
  const side = right && !left ? -1 : 1;
  const centreRail = Boolean(left && right && rearId === 'rail');
  m.workshopCentreRail = centreRail;
  const carrierX = centreRail ? 0 : side * 3.0;
  const baseY = -8.4;
  // The key extends into the shallowest casting. It travels with the slot,
  // including when the body has been exchanged for a slimmer one.
  const backFace = -4.20;
  m.hostSlot='back';
  m.prism([[backFace,27.28],[baseY-.85,28.54],[baseY-1.42,32.71],[backFace,32.71]],
    carrierX-2.1,carrierX+2.1,'x','d');
  workshopHousing(m,carrierX,baseY,4.85,3.98,32.47,33.23,'l');
  if (!rear) {
    mount('back', null, carrierX, baseY, 33.3, 0);
  } else {
    // Rear bays share a short spine behind the pack. They never reach
    // around a neighbouring shoulder when a second rack is attached.
    // Only the forward rail needs a clear lane over the helmet. Its high
    // seat also clears the radar's full sweep after a head exchange.
    const rail = rearId === 'rail';
    const x = centreRail ? 0 : side * (rail ? 15.55 : 3.8);
    const y = centreRail ? -13.65 : rail ? -10.35 : -14.3;
    // The tall fork on a heavy chassis reaches 40.91. Even the underside
    // of the lowered long-rail carriage must pass over its two cheeks.
    const z = centreRail ? 54.45 : rail ? 43.85 : 36.5;
    const seat = z - 1.8;
    if (centreRail) {
      m.prism([[baseY-1.4,32.4],[y-1.93,35.9],[y-1.26,seat-.43],[y+1.26,seat-.43],
        [baseY+1.04,32.4]],-1.8,1.8,'x','m');
    } else {
      m.strut([carrierX,baseY,32.25],[x,y,seat-.48],1.61,1.32,6,'d',true);
    }
    workshopHousing(m,x,y,4.86,4.51,seat-1.08,seat+.16,'l');
    mount('back', rear, x, y, z, rail ? 0 : Math.PI);
  }
  [m.g, m.side, m.slot, m.rv, m.hostSlot] = saved;
}

// The stage order follows the native form thresholds 9, 15, 22. The alternate
// geometry starts at the second threshold, so either path has the same origin.
const WORKSHOP_FORM_CATALOG = {
  flywheel: {
    name: 'Маховик', pathA: 'Удар вдоль курса', pathB: 'Обратная тяга',
    stages: ['Под талией появляется широкий восьмигранный обод.', 'По сторонам обода опускаются два противовеса.', 'Противовесы удлиняются, под обод выходит нижний боёк.'],
    altStages: ['Под талией появляется широкий восьмигранный обод.', 'От обода наклоняются две задние створки.', 'Крупные створки раскрываются за спиной, между ними выходит центральное ребро.'],
  },
  carousel: {
    name: 'Карусель', pathA: 'Охотник на орбите', pathB: 'Внешний караул',
    stages: ['Две боковые консоли расходятся веером от поясного шарнира.', 'На концах консолей открываются вилки, направленные вперёд.', 'Веер становится шире, в вилках появляются поворотные диски.'],
    altStages: ['Две боковые консоли расходятся веером от поясного шарнира.', 'Вилки на внешних концах отворачиваются к корме.', 'Широкий задний веер получает два раздельных поворотных диска.'],
  },
  fort: {
    name: 'Подвижный форт', pathA: 'Подвижный щит', pathB: 'Орудийный двор',
    stages: ['Ниже грудного порта висит широкий скошенный щит.', 'К центральному щиту пристыковываются боковые створки.', 'Из нижних углов выходят две тяжёлые опорные пяты.'],
    altStages: ['Ниже грудного порта висит широкий скошенный щит.', 'Центр раскрывается, щиты разъезжаются на борта.', 'Боковые щиты опускают широкие пяты по краям открытого прохода.'],
  },
  trapper: {
    name: 'Ткач', pathA: 'Узел ловушки', pathB: 'Путевая нить',
    stages: ['За тазом висит короткая лебёдка с двумя боковыми щеками.', 'У барабана появляются две расходящиеся направляющие.', 'Оба конца направляющих размыкаются в якорные вилки.'],
    altStages: ['За тазом висит короткая лебёдка с двумя боковыми щеками.', 'Один длинный короб уводит нить прямо назад.', 'На конце длинного короба раскрывается вилка путевого якоря.'],
  },
  forge: {
    name: 'Литейщик', pathA: 'Литейная праща', pathB: 'Горячая клеть',
    stages: ['За боковинами корпуса поднимаются два клиновидных теплоотвода.', 'Каждая панель выдвигается выше и открывает второй клин.', 'Спаренные клинья расходятся наружу, между ними видны горячие вставки.'],
    altStages: ['За боковинами корпуса поднимаются два клиновидных теплоотвода.', 'Верхние губки наклоняются внутрь над теплоотводами.', 'Встречные губки образуют высокую клеть с открытым центром.'],
  },
  lighthouse: {
    name: 'Маяк', pathA: 'Сторожевой пост', pathB: 'Поисковая колонна',
    stages: ['Из крепления на спине поднимается одиночная антенна с широкой шляпкой.', 'Под шляпкой раскрывается горизонтальная перекладина.', 'На краях перекладины поднимаются два отдельных излучателя.'],
    altStages: ['Из крепления на спине поднимается одиночная антенна с широкой шляпкой.', 'Антенна наклоняется вперёд, перекладина вытягивается по курсу.', 'Два конца продольной антенны получают отдельные головки.'],
  },
  mirror: {
    name: 'Зеркальный купол', pathA: 'Ответное кольцо', pathB: 'Коридор щита',
    stages: ['На двух спинных тягах появляется широкая незамкнутая дуга.', 'Дуга увеличивается и оставляет узкий верхний проём.', 'Верхние скобы сходятся. Для центрального рельсотрона остаётся проход.'],
    altStages: ['На двух спинных тягах появляется широкая незамкнутая дуга.', 'Половины расходятся за плечами, сверху и снизу видны разрывы.', 'Две крупные половины откидываются назад на раздельных стойках.'],
  },
  lancet: {
    name: 'Ланцет', pathA: 'Сквозная линия', pathB: 'Дуэльный упор',
    stages: ['Из нижних углов груди выходят короткие боковые упоры.', 'Парные упоры выдвигают вперёд длинные прямые направляющие.', 'На концах направляющих раскрываются две гранёные головки.'],
    altStages: ['Из нижних углов груди выходят короткие боковые упоры.', 'Направляющие расходятся по диагонали от корпуса.', 'Вынесенные в стороны направляющие заканчиваются крупными головками.'],
  },
  interceptor: {
    name: 'Перехватчик', pathA: 'Обратный заход', pathB: 'Сопровождение',
    stages: ['Под задним краем корпуса появляется низкое гнездо регулятора тяги.', 'В центре гнезда выдвигается круглый тормозной диск.', 'Диск становится шире и качается на оси. Под ним виден тёмный буртик.'],
    altStages: ['Под задним краем корпуса появляется низкое гнездо регулятора тяги.', 'Из гнезда выходят два коротких боковых ползуна.', 'Ползуны разнесены шире. На каждом виден круглый торец бокового корректора.'],
  },
  heron: {
    name: 'Цапля', pathA: 'Длинный шаг', pathB: 'Высокий насест',
    stages: ['По бокам таза появляются два внешних складных подкоса.', 'Подкосы удлиняются назад и опускают широкий наконечник.', 'На законцовках раскрываются длинные плоские опоры.'],
    altStages: ['По бокам таза появляются два внешних складных подкоса.', 'Подкосы выпрямляются вниз с обеих сторон.', 'Под выпрямленными тягами раскрываются широкие башмаки.'],
  },
  shuttle: {
    name: 'Челнок', pathA: 'Поперечная очередь', pathB: 'Обратная подача',
    stages: ['На общей поперечной оси за поясом появляются два барабана.', 'Из барабанов в стороны выходят подающие короба.', 'Оба короба удлиняются и раскрывают внешние лотки.'],
    altStages: ['На общей поперечной оси за поясом появляются два барабана.', 'Подающие короба смотрят от барабанов назад.', 'С кормы за барабанами раскрываются два длинных лотка.'],
  },
};

function workshopMirrored(m, draw) {
  for (const side of [-1, 1]) {
    m.push();
    m.sc(side, 1, 1);
    draw(side);
    m.pop();
  }
}

// A few large polygonal sections build a hollow ring. Unlike a glowing line,
// both its thickness and the hole survive at battle scale.
function workshopFormArc(m, radius, width, bottom, top, axis, start, end, count, tone) {
  const point = (angle, r) => [Math.sin(angle) * r, -Math.cos(angle) * r];
  for (let i = 0; i < count; i++) {
    const a = start + (end - start) * i / count;
    const b = start + (end - start) * (i + 1) / count;
    m.prism([point(a, radius), point(b, radius), point(b, radius - width), point(a, radius - width)],
      bottom, top, axis, tone);
  }
}

function workshopFlywheel(m, ly, stage, reverse, pose) {
  const radius = Math.min(12, ly.tw * 0.86);
  m.push();
  m.t(0, 0, 16);
  workshopFormArc(m, radius, 3.1, -1.85, 0.6, 'z', 0, Math.PI * 2, 8, 'l');
  m.strut([-radius + 1.2, 0, -0.6], [radius - 1.2, 0, -0.6], 1.15, 1.15, 6, 'd');
  if (stage >= 2) workshopMirrored(m, () => {
    const extension = stage === 3 ? 3.0 + pose : 0;
    // Both hinges are on the rear quarter of the rim, clear of the gimbal's sweep.
    m.t(radius - 1.6, -5.2, -0.7);
    if (reverse) {
      m.rx(-0.72);
      m.prism([[-2, 0], [2, 0], [3.1, -6 - extension], [-1.7, -7 - extension]], -2.8, 2.8, 'y', 'm');
    } else {
      m.prism([[-1.7, 0], [2, 0], [3.05, -6.2 - extension], [-1.7, -5.0 - extension]], -3.1, 3.1, 'y', 'm');
    }
  });
  if (stage === 3) {
    if (reverse) m.prism([[-1.65, -2], [1.65, -2], [0.85, -14], [-0.85, -14]], -2.1, 0.6, 'z', 'l');
    else {
      m.t(0, radius - 2.05, -0.7);
      m.cyl(1.95, 2.25, -7.3 - pose, -1, 6, 'm');
      m.cyl(2.45, 2.0, -8.3 - pose, -6.8 - pose, 6, 'l');
    }
  }
  m.pop();
}

function workshopCarousel(m, ly, stage, reverse, pose) {
  const spread = 3.9 + 2.5 * stage;
  workshopMirrored(m, () => {
    m.t(ly.tw * 0.62, -4.85, 19.0);
    m.cyl(2.9, 2.75, -1.75, 1.4, 8, 'd');
    m.rz(reverse ? -0.5 : 0.1 + pose * 0.06);
    m.strut([0, 0, 0], [spread + 2, -5.3, 0.8], 1.64, 1.13, 6, 'm');
    m.t(spread + 2, -5.3, 0.8);
    if (stage >= 2) {
      if (reverse) m.rz(Math.PI);
      for (const edge of [-1, 1])
        m.strut([0, 0, 0], [edge * 2.65, 4.85, 0.6], 0.92, 1.02, 5, 'l');
      if (stage === 3) {
        m.t(0, 4.5, 0.4);
        m.cyl(2.45, 2.1, -1.0, 0.9, 8, 'd');
      }
    } else m.cyl(1.85, 1.65, -1, 1.1, 6, 'l');
  });
}

function workshopFort(m, ly, stage, reverse, pose, stabilizer) {
  const w = ly.tw * 0.74;
  if (!reverse) m.prism([[-w, 16.65], [-w + 2, 11.5], [0, 10], [w - 2, 11.5], [w, 16.65]],
    6.9, 8.75, 'y', 'l');
  workshopMirrored(m, () => {
    const outer = [w * 0.76, 7.5, 15.4];
    if (stabilizer) {
      // Reach the centre of the waist, then turn out in front of the guide.
      const elbow = [1.66, 7.8, 15.55];
      m.strut([1.55, 4.25, 17.7], elbow, 0.88, 0.92, 6, 'd');
      m.strut(elbow, [outer[0], 7.75, 15.55], 1.05, 1.20, 6, 'd');
    } else {
      m.strut([w * 0.64, 3.9, 17.45], outer, 1.62, 1.6, 6, 'd');
    }
    if (stage < 2) return;
    m.push();
    m.t(w * 0.72, 7.05, 15.25);
    m.rz(reverse ? -0.92 : -0.34);
    m.prism([[-0.8, 1.6], [7.5, 1.6], [8.7, -3.5], [1.7, -5.1], [-0.8, -3.2]],
      -0.8, 1.3, 'y', 'm');
    if (stage === 3) {
      const down = 5.3 + pose;
      m.strut([6, 0, -2.6], [7.6, -0.5, -down], 1.45, 1.65, 6, 'd');
      m.box(4.7, -2.8, -down - 1, 10.1, 2.8, -down + 0.25, 'l');
    }
    m.pop();
  });
}

function workshopTrapper(m, stage, reverse) {
  // Seat the winch on the lower crossmember, with its guides beneath the floating halo.
  const y = -10.4, z = 18;
  m.strut([0, -5.15, 18.7], [0, y, z], 2.05, 2.0, 6, 'd');
  m.push();
  m.t(0, y, z);
  m.ry(Math.PI / 2);
  m.cyl(2.4, 2.4, -3.8, 3.8, 8, 'd');
  for (const x of [-3.7, 3.7]) m.cyl(3.8, 3.8, x - 0.7, x + 0.7, 8, 'l');
  m.pop();
  if (stage < 2) return;
  const directions = reverse ? [0] : [-1, 1];
  for (const side of directions) {
    const end = [side * 8.6, y - (reverse ? 13 : 6.4), z - 2.7];
    m.strut([side * 3, y, z], end, reverse ? 1.8 : 1.26, 1.14, 5, 'm');
    if (stage === 3) for (const tine of [-1, 1]) {
      m.strut(end, [end[0] + tine * 2.4, end[1] - 3.8, end[2] - 1.45], 0.95, 0.68, 5, 'l');
    }
  }
}

function workshopForge(m, ly, stage, reverse, pose) {
  workshopMirrored(m, () => {
    m.t(ly.tw * 0.57, -7, 29);
    m.strut([0, 2.5, -2], [0, -4.35, 1.4], 2.1, 1.9, 6, 'd');
    m.t(0, -4.15, 0);
    m.prism([[-1.6, 0], [1.55, -1.0], [4.1, 10 + stage], [0.9, 8.1 + stage]], -1.3, 1.7, 'y', 'm');
    if (stage >= 2) {
      const high = 12.5 + (stage === 3 ? 4 + pose : 0);
      const offset = reverse ? -4.1 : 5.8;
      m.prism([[0.5, 4], [2.4, 3.75], [offset + 1.8, high], [offset - 1.5, high + 2.0]],
        -3.2, -1.1, 'y', 'l');
      if (stage === 3) {
        const base = [1.8, -1.5, 5.5];
        const end = [offset, -2.1, high - 0.8];
        m.strut(base, end, 0.85, 0.85, 5, 'a');
      }
    }
  });
}

function workshopLighthouse(m, stage, reverse, pose) {
  m.strut([0, -7.6, 27.5], [0, -15.8, 34], 1.86, 1.55, 6, 'd');
  m.push();
  m.t(0, -15.8, 34);
  if (reverse) m.rx(-0.49);
  const height = 12.3 + (stage === 3 ? 2.1 + pose : 0);
  m.cyl(1.5, 1.07, -0.65, height, 6, 'm');
  m.cyl(3.05, 2.0, height - 0.26, height + 1.6, 8, 'l');
  if (stage >= 2) {
    if (reverse) m.rz(Math.PI / 2);
    m.box(-7.1, -0.95, height - 2.0, 7.1, 0.95, height - 0.4, 'm');
    if (stage === 3) for (const side of [-1, 1]) {
      m.strut([side * 6.2, 0, height - 1.25], [side * 7.15, 0, height + 4.75], 1.03, 1.28, 6, 'l');
    }
  }
  m.pop();
}

function workshopMirror(m, stage, reverse, pose) {
  const radius = 12.5 + stage * 1.35;
  const split = reverse ? 3.4 + (stage === 3 ? 1.7 : 0) : 0;
  workshopMirrored(m, () => {
    m.push();
    m.t(split, -14.5, 33.6);
    if (reverse && stage === 3) m.rx(-0.30 - pose * 0.04);
    const start = reverse ? 0.34 : 0;
    const crown = Math.PI - (m.workshopCentreRail ? 0.42 : 0);
    const end = reverse ? 2.7 : stage === 3 ? crown : stage === 2 ? 2.82 : 2.22;
    workshopFormArc(m, radius, 1.8, -1.05, 0.95, 'y', start, end, 4, 'l');
    m.pop();
    m.strut([4.4, -6.45, 24], [split + Math.sin(0.63) * (radius - 0.85), -14.4,
      33.6 - Math.cos(0.63) * (radius - 0.85)], 1.35, 1.05, 6, 'd');
  });
}

function workshopLancet(m, ly, stage, reverse, pose) {
  workshopMirrored(m, () => {
    // The flared guides pass underneath the heavy wrists.
    const offset = ly.tw * 0.72, z = reverse ? 19.1 : 21.45;
    m.strut([Math.min(2.35, ly.tw * 0.24), 3.75, 18.75], [offset, 4.35, z - 0.55], 0.95, 0.78, 6, 'd');
    m.t(offset, 4.05, z);
    m.rz(reverse ? -0.58 : -0.1);
    const length = 4.5 + (stage - 1) * 3.8;
    m.prism([[-1.45, 0], [1.75, -0.54], [1.58, length - 1.3], [0, length], [-1.45, length - 1.4]],
      -1.65, 0.72, 'z', 'm');
    if (stage >= 2) m.box(-0.6, 1.1, 0.52, 0.6, length - 1.2, 1.18, 'l');
    if (stage === 3) {
      m.t(0, length - 1.2 + pose * 0.4, 0);
      m.barrel(1.75, 1.23, -0.8, 1.9, 6, 'l');
    }
  });
}

function workshopInterceptor(m,stage,reverse,ps) {
  m.push();m.t(0,-4.4,19.1);
  m.prism([[-4.0,1.9],[4.0,1.9],[4.0,-1.9],[3.2,-2.6],[-3.2,-2.6],[-4.0,-1.9]],-4.0,.6,'y','m');
  if(stage>=2 && reverse) {
    const reach=stage===2?4.8:7.3;
    workshopMirrored(m,()=>{
      m.box(2.5,-3.65,-1.30,reach,-1.2,1.30,'d');
      m.box(reach-.9,-4.65,-1.74,reach+1.0,-2.15,1.74,'l');
      if(stage===3) {
        m.t(reach,-4.6,0);
        const pad=m.barrel(1.14,1.45,-.68,.14,10,'m');
        pad.cap0.tone='a';
      }
    });
  } else if(stage>=2) {
    const turn=ps.static?0:.11*Math.sin(ps.t*2.3)+.1*(ps.mv||0);
    m.t(0,-4.0,0);m.rx(turn);
    const r=stage===2?2.35:3.55;
    m.barrel(r*.71,r*.64,-1.72,.36,12,'d');
    const brake=m.barrel(r,r*.92,-2.15,-1.3,12,'l');
    brake.cap0.tone='a';
  }
  m.pop();
}

function workshopHeron(m, ly, stage, reverse, pose) {
  workshopMirrored(m, () => {
    const x = ly.tw * 0.67;
    const knee = [x + 3.2, -8.45, 14.5];
    const shoe = [x + (reverse ? 3.1 : 5.15), reverse ? -9.2 : -10.7 - stage * 2.85,
      reverse ? 1.3 + pose * 0.45 : 11.6 - stage * 1.55];
    m.strut([x - 1.2, -4.35, 18.4], knee, 1.65, 1.4, 6, 'd');
    m.strut(knee, shoe, 1.32, 1.0, 5, 'm');
    if (stage >= 2) {
      m.push();
      m.t(...shoe);
      m.cyl(1.65, 1.6, -0.8, 0.9, 6, 'l');
      if (stage === 3) m.prism([[-1.7, 1.0], [1.7, 1.0], [2.3, -4.6], [-1.2, -5.6]],
        -1.25, -0.3, 'z', 'l');
      m.pop();
    }
  });
}

function workshopShuttle(m, ly, stage, reverse, halo) {
  // The crossbar sets the guides' clearance from the halo independently of the breastplate.
  const x = ly.nominalHalfWidth * 0.85, y = -8.5, z = halo && reverse ? 19 : 20;
  m.strut([0, -3.35, z + 0.65], [0, y, z], 1.81, 1.63, 6, 'd');
  m.strut([-x, y, z], [x, y, z], 1.43, 1.43, 6, 'd');
  workshopMirrored(m, () => {
    m.push();
    m.t(x, y, z);
    m.barrel(2.85, 2.85, -3.7, 0.7, 8, 'm');
    m.barrel(3.12, 3.12, -3.95, -2.85, 8, 'l');
    if (stage >= 2) {
      if (reverse) m.rz(-Math.PI / 2);
      const end = stage === 3 ? 9 : 5.3;
      m.box(1.25, -2.85, -1.1, end, -0.5, 0.95, 'm');
      if (stage === 3) m.prism([[end - 1.0, -2.85], [end + 3.15, -4.35], [end + 3.15, 0.75], [end - 1.0, -0.35]],
        -1.22, 0.4, 'z', 'l');
    }
    m.pop();
  });
}

function workshopTrim(m, L, ly, ps) {
  const form = L.form || 0;
  if (form < 1) return;
  const core = L.parts.core;
  const frame = core.rank >= 3 && core.branch === 'C';
  const face = m.coreFront;
  const y = (m.coreFy ?? 5.5) + 0.12;
  if (face && !m.fittedShell) {
    // On the open frame both ends stay on its upper crossmember.
    const endZ = frame ? 30.35 : 28.6;
    for (const side of [-1, 1])
      m.line(face, side * (ly.tw - 2.2), y, 31.75, side * ly.tw * 0.64, y, endZ, L.pal.a, 0.85, 0.64);
  }
  if (form < 2) return;
  const stage = form - 1, family = L.workshopFamily;
  const reverse = stage >= 2 && L.workshopPath === 'B';
  const extension = (L.od || 0) * (ps.static ? 0.8 : 0.55 + 0.45 * Math.sin((ps.t || 0) * 3));
  m.mark('form', 0, -7, 23);
  switch (family) {
    case 'flywheel': workshopFlywheel(m, ly, stage, reverse, extension); break;
    case 'carousel': workshopCarousel(m, ly, stage, reverse, extension); break;
    case 'fort': workshopFort(m, ly, stage, reverse, extension, core.rank >= 3 && core.branch === 'E'); break;
    case 'trapper': workshopTrapper(m, stage, reverse); break;
    case 'forge': workshopForge(m, ly, stage, reverse, extension); break;
    case 'lighthouse': workshopLighthouse(m, stage, reverse, extension); break;
    case 'mirror': workshopMirror(m, stage, reverse, extension); break;
    case 'lancet': workshopLancet(m, ly, stage, reverse, extension); break;
    case 'interceptor': workshopInterceptor(m, stage, reverse, ps); break;
    case 'heron': workshopHeron(m, ly, stage, reverse, extension); break;
    case 'shuttle': workshopShuttle(m, ly, stage, reverse, L.parts.back.rank >= 3 && L.parts.back.branch === 'B'); break;
    default:
      // Keep the side returns in the lower belt of the fitted casting, clear
      // of the arm swing and the independent waist pivot.
      if (m.fittedShell) {
        if (m.fittedFinish === 'tank') {
          // A single armoured collar stays inside the tapered waist. The
          // standard outboard braces would end in the air behind the shell.
          const radius = 4.65 + stage * .36;
          m.cyl(radius-.44,radius,15.46,16.98,10,'armorRim');
          break;
        }
        workshopMirrored(m, () => {
          const x = ly.tw * (core.branch === 'A' ? .61 : core.branch === 'C' ? .55 : .4);
          m.prism([[x-2.8,18.3],[x+1.1,19.65],[x+.57,16.75],[x-1.1,15.4]],
            -2.35,3.32,'y','d');
          if (stage >= 2) m.strut([x-.4,-2.3,18.8],[x+2.35,-5.7,16.35],1.2,1.14,6,'l');
          if (stage === 3) m.prism([[x+.98,17.42],[x+3.2,16.42],[x+4.2,14.4],[x+1.89,14.86]],
            -6.68,-5.05,'y','a');
        });
        break;
      }
      // Native form progression without a chosen family. Use the sides of
      // the waist so the central chest socket and the frame opening stay free.
      workshopMirrored(m, () => {
        const x = ly.tw * 0.72;
        m.prism([[x - 2.7, 19.4], [x + 1.2, 20.8], [x + 1.35, 16.8], [x - 0.7, 14.7]],
          -2.1, 4.85, 'y', 'm');
        if (stage >= 2) m.strut([x - 0.4, -2.3, 18.8], [x + 3.6, -6.3, 15.4], 1.4, 1.14, 6, 'l');
        if (stage === 3) m.prism([[x + 1.85, 16.5], [x + 5.45, 16.1], [x + 6.6, 12.6], [x + 2.5, 13.5]],
          -7.25, -5.45, 'y', 'a');
      });
  }
}
