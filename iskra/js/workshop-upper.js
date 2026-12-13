'use strict';

/* Верхняя сборка. Оси Mesh: X поперёк плеч, +Y вперёд, Z вверх.
   Метки задаются в локальном пространстве детали, поэтому повороты шеи и корпуса
   автоматически переносят их и в ангаре, и при разборке машины. */
const WORKSHOP_UPPER_CATALOG = {
  head: {
    A: {name:'Тактический ИИ', mount:'Цельный клиновидный корпус сидит на шейном фланце. Визор утоплен в передней грани.', stages:[
      'Низкий клин с узким окном по центру лобовой грани.',
      'Клин становится шире, вместе с ним расширяется окно.',
      'Широкое окно под высоким скосом крыши. При критическом попадании по окну проходит короткая вспышка.']},
    B: {name:'Глубокий радар', mount:'Антенна закреплена по центру крыши. Окно сканирования встроено в переднюю грань шлема.', stages:[
      'Вертикальная антенна по центру крыши. В визоре движется полоса сканирования.',
      'Т-образная антенна с широкой поперечиной. Визор вспыхивает при импульсе.',
      'Открытая приёмная рамка с двумя стойками. При притяжении кристаллов загорается всё окно сканирования.']},
    C: {name:'Красный визор', mount:'Цельное красное окно посажено в скошенный корпус. Оба излучателя стоят на одной линии.', stages:[
      'Низкий корпус с красным окном и срезанными углами.',
      'Окно становится шире, а его оправа плавно переходит в боковины.',
      'Широкое окно утоплено между двумя тонкими створками, которые расходятся при выстреле.']},
    D: {name:'Заслон', mount:'Две щёки поворачиваются на височных осях штатной головы. Между ними остаётся прямое переднее окно.', stages:[
      'По бокам штатной головы стоят две короткие броневые створки.',
      'Удлинённые створки выступают выше висков.',
      'Широкие концы высоких створок прикрывают виски. При попадании створки наклоняются к центру.']},
    E: {name:'Хакер', mount:'По краям маски на широкой нижней опоре закреплены две вертикальные оси приёмников.', stages:[
      'Две короткие щёки с просветом у маски. Между ними светится окно перехвата.',
      'На широких опорах стоят высокие приёмники.',
      'Приёмники с открытыми прорезями поворачиваются при взломе. Редкость видна по форме вставок на приёмниках.']},
    F: {name:'Каскад', mount:'Съёмная кассета сидит в коротком пазу над штатным визором. Её нижняя планка служит опорой для окон.', stages:[
      'Над визором одно широкое окно с тёмной рамкой.',
      'На общей планке стоят два окна, разнесённые узкой перемычкой.',
      'Широкое окно частично прикрыто двумя короткими створками. При постановке метки они поднимаются на осях.']},
  },
  core: {
    A: {name:'Бастион', mount:'Цельный щит опирается на тазовый фланец. Верхний пояс держит оси рук, выше стоят площадки для орудий.', stages:[
      'Почти прямоугольный щит с короткими скошенными углами.',
      'По краям щита появляются две широкие накладки.',
      'В центре литого щита увеличивается круглое гнездо ядра.']},
    B: {name:'Феникс', mount:'Овальная капсула стоит между плечевой балкой и узким опорным стволом. Грудной разъём закреплён под ядром.', stages:[
      'Над узкой талией видна округлая капсула с тёплым ядром.',
      'Капсула и тёмная оправа увеличиваются.',
      'По сторонам ядра раздвигаются две округлые створки охлаждения.']},
    C: {name:'Монтажная рама', mount:'Верхняя и нижняя перемычки связаны двумя стойками. Шея и плечи опираются на верхнюю, грудной блок входит в нижнюю.', stages:[
      'Две боковины оставляют сквозное прямоугольное окно.',
      'Слева зажим скользит между двумя открытыми направляющими.',
      'Зажимы стоят на обеих боковинах. При перестановке орудия они сдвигаются по направляющим.']},
    D: {name:'Балласт', mount:'Шейная опора и плечи стоят на узкой верхней балке. Две направляющие держат противовес на уровне таза.', stages:[
      'Под верхней балкой висит низкий груз с двумя открытыми направляющими.',
      'Массивный груз выступает по сторонам за края балок.',
      'Между втулками и грузом видны штоки. При остановке груз опускается, при ходьбе подтягивается.']},
    E: {name:'Стабилизатор', mount:'На поворотном фланце талии закреплена поперечная балка. Два упора выдвигаются в стороны из направляющих под грудью.', stages:[
      'У талии стоят два коротких упора. После остановки они расходятся и открывают направляющие.',
      'Упоры становятся шире и выше. В крайнем положении светятся метки фиксации.',
      'На внешних краях упоров появляются блоки разряда. При срабатывании они подаются наружу и коротко вспыхивают.']},
  },
  back: {
    A: {name:'Импульсные кассеты', mount:'Две короткие прямоугольные кассеты парят у краёв спины. На внешней стороне каждой видны квадратные ячейки, из которых выходят самонаводящиеся импульсы.', stages:[
      'Короткая квадратная рамка несёт одну ячейку. При залпе кассета чуть отходит назад.',
      'Под первой ячейкой встаёт вторая. Тёмная перекладина разделяет два окна.',
      'Снизу выдвигается третья ячейка, она крупнее верхних. Широкие светлые щёки охватывают её с двух сторон.']},
    B: {name:'Гало-генератор', mount:'Одно кольцо параллельно задней плите. Обод проходит за плечами, а посередине остаётся место для спинного гнезда.', stages:[
      'Малый тонкий обод равномерной толщины слегка покачивается за спиной.',
      'У более широкого обода сверху и снизу появляются две плоские накладки.',
      'Обод становится толще. Ещё две крупные накладки выступают по бокам, а при ударе вспыхивает внутренняя кромка.']},
    C: {name:'Маневровые репульсоры', mount:'Два плоских диска крепятся к задней плите короткими опорами. Рабочие поверхности смотрят в стороны, назад и вниз.', stages:[
      'Два небольших гладких диска на коротких неподвижных втулках.',
      'Диски крупнее. Две выступающие опоры кардана удерживают каждый диск при наклоне.',
      'На каждом диске два ступенчатых обода и накладки сверху и снизу. При импульсе тяги передний обод вспыхивает, а диск уходит в подвес.']},
    F: {name:'Теплосброс', mount:'Плоский теплообменник защёлкивается на салазках под спинной площадкой. Выход смотрит назад.', stages:[
      'Одна широкая горловина светится по мере накопления тепла.',
      'Кожух становится шире. Вторая горловина отделена от первой тёмной перемычкой.',
      'Две створки распахиваются в стороны на шарнирах во время сброса.']},
    G: {name:'Замедлитель', mount:'Поперечный профиль крепится к корпусу под спинной люлькой. Вертикальные оси держат пластины над кассетой генератора.', stages:[
      'Одна широкая пластина при импульсе ненадолго выдвигается по направляющей.',
      'Две пластины слегка поворачиваются на открытых осях. В просвете видна кассета.',
      'Широкие пластины поворачиваются при импульсе и открывают светящуюся кассету.']},
    H: {name:'Взрывная приманка', mount:'Под спинной люлькой стоят короткие салазки. Круглый барабан входит в паз кассеты и выходит назад по направляющей.', stages:[
      'Один съёмный барабан сидит в открытом пазу короткой кассеты.',
      'Увеличенный барабан лежит между двумя явно разнесёнными опорами.',
      'Два световых окна по сторонам барабана поднимаются на осях при выбросе приманки.']},
    I: {name:'Минный укладчик', mount:'Низкая кассета сидит на поперечной планке ниже спинной люльки. Под устьем видна ось откидной заслонки.', stages:[
      'Одна кассета выпускает мину через короткое устье.',
      'Две разнесённые кассеты открываются по очереди, между ними остаётся просвет.',
      'Два широких устья выпускают заряды по очереди. Взрыв может подорвать одну соседнюю взведённую мину.']},
    J: {name:'Криополе', mount:'Низкая люлька крепится к нижней части спины. Сопла направлены вниз, юбка раскрывается на двух боковых осях.', stages:[
      'Из компактной люльки вниз выходит одно холодное сопло.',
      'Две створки широкой юбки раскрываются при сбросе поля.',
      'Из общей люльки выходят два разнесённых сопла. Между ними видна перемычка.']},
  },
};

// Первый индекс ранга соответствует исходной детали, затем идут МК-I и МК-II.
const WORKSHOP_UPPER_BASE = {
  iskra: {
    head:['Прямоугольная голова, прямой голубой визор и короткая шейная втулка.','Восьмигранный корпус и парные боковые оси вокруг прямого визора.','У висков появляются корпуса приёмников, на крыше поднимается одиночная антенна.'],
    core:['Прямоугольный торс с круглым окном ядра.','Торс сужается книзу. Над реактором устанавливается прямоугольная нагрудная плита.','Шире плечи и оправа ядра. На нижней грани видна группа наклонных швов.'],
    back:['Плоская коробка у края спины с одной световой точкой на крышке.','Над корпусом ранца выступает один короткий патрубок.','Два вертикальных патрубка стоят по краям ранца.'],
  },
  razryad: {
    head:['Круглый купол с сужающейся макушкой и прямым передним окном.','По бокам купола появляются две круглые опоры.','Над куполом поднимаются парные наклонные разрядники.'],
    core:['Восьмигранная оболочка вокруг круглого ядра.','Верхнюю половину корпуса охватывает широкий пояс накопителя.','Оправа ядра увеличивается. Под поясом видны четыре наклонных канала.'],
    back:['Два коротких накопителя с цветными торцами стоят на общем основании.','Оба накопителя становятся выше.','Между внешними накопителями поднимается третий с приподнятым торцом.'],
  },
  goliath: {
    head:['Низкая широкая голова с горизонтальным визором.','Над визором появляется широкая прямая бронеплита.','По сторонам головы выступают крупные височные оси.'],
    core:['Широкий торс с плоским верхом и скошенными боками.','Две массивные короткие плиты накрывают плечи.','Расширяется грудная броня. На нижней грани видны три поперечных шва.'],
    back:['Низкий прямоугольный ранец с двумя поперечными прорезями.','Над ранцем выступает один короткий патрубок.','Два широких патрубка разнесены к краям.'],
  },
  osa: {
    head:['Узкая клиновидная голова с одним круглым передним датчиком.','Над клином поднимаются две наклонные антенны.','Между антеннами появляется короткий продольный плавник.'],
    core:['Узкая талия соединена с круто расходящимися плечами.','Вырастает круглая обойма ядра. Поперёк талии появляется третья полоса.','Плечи расширяются, на верхней грани проступает осевая метка.'],
    back:['В крышку узкого ранца утоплены два прямоугольных воздухозаборника.','Над обоими окнами выступают короткие сдвижные крышки.','Крышки подняты выше. Под каждой видна широкая тёмная горловина.'],
  },
  pepel: {
    head:['Прямой корпус и трапециевидная маска с двумя тёплыми прорезями и нижней решёткой.','На крыше маски появляется короткий вытяжной патрубок.','Две прямые боковые пластины закрывают виски.'],
    core:['Прямой корпус с горячей решёткой под ядром.','На груди появляется накладка. Решётка снизу становится плотнее.','Боковые грани закрывают две тёмные прямоугольные обоймы.'],
    back:['Две разведённые выхлопные трубы стоят в общем кожухе.','Над кожухом поднимаются два тёмных раструба с горячими торцами.','Между ними выступает третий, более высокий выхлоп.'],
  },
  omega: {
    head:['Шестигранный корпус с прямым визором и центральным продольным гребнем.','Вдоль боковин шлема появляются две короткие треугольные накладки.','Над исходным гребнем светится горизонтальный обод.'],
    core:['Пятигранная кираса с острым нижним концом и золотым швом.','Пятигранник расширяется, а увеличивается диаметр круглой оправы ядра.','Над увеличенным реактором добавляется верхняя горизонтальная перемычка света.'],
    back:['Малое кольцо опирается на центральную втулку и две боковые тяги.','Кольцо увеличивается. Между втулкой и ободом появляется широкий просвет.','Сам обод становится шире и выступает дальше за края спинной плиты.'],
  },
};

function workshopUpperLens(m, x, y, z, halfWidth, color) {
  const lens = m.box(x-halfWidth, y-0.4, z-0.68, x+halfWidth, y+0.15, z+0.68, 'd');
  m.line(lens[3], x-halfWidth+0.23,y+0.17,z, x+halfWidth-0.23,y+0.17,z, color, 1.55, 1);
  m.glow(lens[3], x, y+0.18, z, halfWidth+0.7, color, 0.78);
}

// Centres of the front optics and attachment surfaces on the six original heads
// (buildHead3/buildHeadStyled). Dimensions are in each head's own frame.
const WORKSHOP_HEAD_SEATS = {
  box:   {rank:1, y:7.0, z:39.45, width:4.4, height:1.45, temple:6.65, roof:44.5, rear:-6.05},
  dome:  {rank:1, y:6.7, z:38.0,  width:4.6, height:1.00, temple:6.20, roof:44.0, rear:-5.88},
  low:   {rank:0, y:6.3, z:36.2,  width:5.2, height:.80,  temple:7.50, roof:40.0, rear:-5.00},
  wedge: {rank:0, y:8.55,z:38.0,  width:3.8, height:1.20, temple:4.75, roof:41.5, rear:-4.50, adapter:true},
  mask:  {rank:0, y:6.4, z:40.4,  width:4.3, height:1.20, temple:5.60, roof:44.0, rear:-5.00, adapter:true},
  crest: {rank:0, y:5.6, z:39.15, width:4.4, height:1.15, temple:6.20, roof:43.5, rear:-4.85}
};

function workshopGoliathNeck(m,halfTorso,yaw) {
  // Between the close-set shoulders the low helmet turns up to 22 degrees.
  // The wider carriers progressively release that stop.
  const closeShoulders=clamp((15-halfTorso)/2,0,1);
  const turn=lerp(yaw,.39*Math.tanh(yaw/.39),closeShoulders);
  m.rz(yaw-turn); // buildRobot has already applied the requested yaw
  const angle=Math.abs(turn);
  const idleClearance=clamp((11-halfTorso)/.95,0,1);
  const turningClearance=clamp((12.3-halfTorso)/2.3,0,1);
  const mountingHeight=1.15*lerp(idleClearance,turningClearance,clamp(angle/.22,0,1));
  const narrowLift=4.8*Math.sin(angle);
  const wideLift=.65*Math.min(2*Math.abs(yaw),1);
  return mountingHeight+lerp(wideLift,narrowLift,closeShoulders);
}

function workshopSensorGlass(m,seat,width,height,color,pulse=0) {
  const y=seat.y+.035+(seat.adapter ? .42 : 0);
  const z=seat.z;
  m.prism([[-width-.52,z-height-.27],[width+.52,z-height-.27],
    [width+.52,z+height+.27],[-width-.52,z+height+.27]],y-2.03,y-.12,'y','d');
  const [glass,inner]=m.plate([[-width,z-height],[width,z-height],[width,z+height],[-width,z+height]],'y',y,'r');
  for (const face of [glass,inner]) { face.edges=[]; face.cond=[]; }
  m.line(glass,-width*.90,y,z,width*.90,y,z,mixHex(color,'#ffffff',.40+.21*pulse),1.46+.18*pulse,1).signal=true;
  if(pulse>.08) m.glow(glass,0,y,z,width*.75,color,.42*pulse);
  m.mark('headOptic',0,y,z);
  return glass;
}

function workshopHacker(m,L,ps,style,seat,rank,lift) {
  const level=rank-3;
  const flash=ps.static || ps.reducedMotion ? 0 : backFireFlash(ps.t,L.hackFiredAt,.45);
  const age=ps.t-L.hackFiredAt;
  const open=rank===5 && flash>0 ? ease.outCubic(seg(age,0,.075))*(1-ease.inOutCubic(seg(age,.16,.45))) : 0;
  const edition=moduleVariant('hacker',L.parts.head.variant);
  const accent=edition ? headProgressAccent(L.parts.head) : HEAD_PROGRESS_ACCENTS[2];
  const color=mixHex(accent,'#edfaff',.72*flash);
  const mask=seat.width*.73;
  const rear=style==='crest' ? -6.23 : seat.rear-.72;
  const receiverY=-1.24;
  // The Wasp's tall shoulder brackets sit next to the mouth of its narrow mask.
  const maskBase=style==='wedge' ? 35.25 : 34;
  m.cyl(2.4,2.4,32.6,maskBase+lift+.6,6,'d');
  m.push();m.t(0,0,lift);
  m.mark('head',0,5,39);

  // The sloped forehead meets a deep, square jaw with room for both receiver pins.
  const front=seat.y-.77, roof=seat.roof;
  m.poly([[-mask,rear,maskBase],[mask,rear,maskBase],[mask,front,maskBase],[-mask,front,maskBase],
    [-mask,rear,roof-1.05],[mask,rear,roof-1.05],[mask,front,roof-1.90],[-mask,front,roof-1.90],
    [-mask+.53,rear+.55,roof],[mask-.53,rear+.55,roof],[mask-.53,front-1.61,roof],[-mask+.53,front-1.61,roof]],
    [[0,1,2,3],[8,9,10,11],[0,1,5,4],[1,2,6,5],[2,3,7,6],[3,0,4,7],
      [4,5,9,8],[5,6,10,9],[6,7,11,10],[7,4,8,11]],'m');
  // The optical window remains clear. Edition marks belong to the receivers.
  const glass=workshopSensorGlass(m,seat,mask*.88,Math.max(.66,seat.height*.65),color,flash);
  const aperture=seat.y+.04+(seat.adapter ? .42 : 0);
  if(edition) glass.signalColor=mixHex('#24323b',color,.45+.26*flash);
  m.anchor('hackEmitter',0,aperture,seat.z,0,1,0,glass);
  m.mark('hackerShoe',0,aperture,seat.z);

  const hingeX=seat.temple*[.77,.87,.94][level];
  const hingeZ=seat.z+[.10,.38,.72][level];
  const receiverHeight=[3.1,5.4,7.8][level]+Math.max(0,seat.roof-seat.z-3.8)*.46;
  const outer=[1.43,1.88,2.32][level];
  const pin=[.91,1.10,1.30][level];
  const jaw=hingeX+.42;
  m.prism([[-jaw+.64,hingeZ-2.90],[jaw-.64,hingeZ-2.90],[jaw,hingeZ-.74],
    [jaw-.54,hingeZ+.28],[-jaw+.54,hingeZ+.28],[-jaw,hingeZ-.74]],
    receiverY-2.2,receiverY+1.79,'y','d');
  for (const side of [-1,1]) {
    m.push();m.sc(side,1,1);m.t(hingeX,receiverY,hingeZ);
    const sideName=side<0?'L':'R';
    m.mark('hackerHinge'+sideName,0,0,0);
    m.cyl(pin*1.23,pin*1.12,-1.79,-1.04,10,'d');
    m.cyl(pin,pin,-1.37,1.62,10,'m');
    m.rz(-.11-.66*open);
    const H=receiverHeight;
    let profile;
    if(level===0) {
      profile=[[-.78,-1.62],[outer-.34,-1.62],[outer,-.85],[outer,H-1.05],
        [outer-.49,H],[-.62,H],[-.92,H-.76]];
    } else if(level===1) {
      profile=[[-.79,-1.37],[outer-.42,-1.37],[outer,-.62],[outer,H-.75],
        [outer-.72,H],[-.45,H],[-.82,H-1.08]];
    } else {
      // The deep open notch is shaped into each rotating receiver rather than drawn on it.
      profile=[[-.80,-1.28],[outer-.44,-1.28],[outer,-.48],[outer,H],
        [outer-.80,H],[outer-.80,H-2.72],[.21,H-2.72],[.21,H-.40],
        [-.53,H-.40],[-.86,H-1.18]];
    }
    const faceY=.96+level*.24;
    const receiver=m.prism(profile,-1.2,faceY,'y','l');
    if (edition) paintModuleRarity(m,receiver.t,edition,
      [(outer-.64)/2,faceY,H*.29],[(outer+.64)*.39,0,0],[0,0,H*.22]);
    m.mark('hackerWing'+sideName,outer-.33,.81,H-.75);
    m.pop();
  }

  m.pop();
}

function workshopCascade(m,L,ps,style,seat,rank,lift) {
  const roofY=style==='crest' ? -5.42 : style==='wedge' ? 1.3 : .58;
  const age=ps.t-L.cascadeFiredAt;
  const flash=ps.static || ps.reducedMotion ? 0 : backFireFlash(ps.t,L.cascadeFiredAt,.42);
  const open=rank===5 && flash>0 ? ease.outCubic(seg(age,0,.074))*(1-ease.inOutCubic(seg(age,.14,.42))) : 0;
  const color=mixHex(CASCADE_COLOR,'#f2ffdb',.7*flash);
  const width=rank===3 ? 2.46 : rank===4 ? 3.15 : 3.62;
  const top=rank===5 ? 3.05 : 2.67;
  const glassY=1.48;
  m.push(); m.t(0,roofY,seat.roof+lift);
  m.mark('cascadeShoe',0,0,0);
  m.box(-1.48,-1.02,-.58,1.48,1.03,.87,'d');
  m.t(0,0,.31);
  m.prism([[-width,.72],[-width+.49,.43],[width-.49,.43],[width,.72],
    [width,top-.3],[width-.43,top],[-width+.43,top],[-width,top-.3]],-.97,1.40,'y','m');
  // The lower retaining rail stays in place while the windows light up.
  m.box(-width+.31,.92,.58,width-.31,1.49,1.04,'l');

  const centers=rank===4 ? [-1.52,1.52] : [0];
  const halfWindow=rank===3 ? 1.79 : rank===4 ? 1.03 : 2.93;
  const low=1.20, high=rank===5 ? 2.55 : 2.20;
  const light=mixHex('#253d37',color,.46+.42*flash);
  for (const x of centers) {
    const optic=m.box(x-halfWindow,1.33,low,x+halfWindow,glassY,high,'r');
    optic[3].signalColor=light;
    const center=(low+high)*.5;
    m.line(optic[3],x-halfWindow+.28,glassY+.016,center,x+halfWindow-.28,
      glassY+.016,center,color,1.24,.78+.22*flash).signal=true;
    if (flash>0) m.glow(optic[3],x,glassY+.022,center,(rank===5?3.1:2.25)+1.7*flash,color,flash*.72);
    if (x>=0) m.anchor('cascadeEmitter',x,glassY+.027,center,0,1,0,optic[3]);
  }

  if (rank===5) for (const side of [-1,1]) {
    m.push(); m.t(side*1.87,1.68,2.74);
    m.mark(side<0?'cascadeHingeL':'cascadeHingeR',0,0,0);
    m.push(); m.ry(Math.PI/2); m.cyl(.40,.40,-1.31,1.31,8,'d'); m.pop();
    // Both lids swing towards the viewer and clear the same fixed lens.
    m.rx(1.14*open);
    m.prism([[-1.32,-.12],[-1.32,-.70],[-1.08,-1.02],[1.08,-1.02],
      [1.32,-.70],[1.32,-.12]],.045,.37,'y','l');
    m.pop();
  }
  m.pop();
}

function workshopHeadWindow(m,seat,y,width,height,color,pulse) {
  const {z} = seat;
  const [glass,inner] = m.plate([[-width,z-height],[width,z-height],[width,z+height],[-width,z+height]],'y',y,'r');
  glass.signalColor = mixHex(color,'#101722',.30-.14*pulse);
  for (const face of [glass,inner]) { face.edges=[]; face.cond=[]; }
  m.mark('headOptic',0,y,z);
  if (pulse>.05) m.glow(glass,0,y,z,width*.86,color,.40*pulse);
  m.line(glass,-width*.88,y,z,width*.88,y,z,mixHex(color,'#ffffff',.26+.2*pulse),1+.2*pulse,.86+.13*pulse).signal = true;
  return glass;
}

function workshopTacticalHead(m,seat,level,pulse,color) {
  // Clear the high shoulder line on the Goliath carrier. Keep the low
  // mounting face and one uninterrupted window like the stock Iskra head.
  const heavy=seat===WORKSHOP_HEAD_SEATS.low;
  if (heavy) seat={...seat, z:38.55, height:1.55, roof:43.1};
  const lensY=seat.y+.035, front=lensY-.052;
  const rear=Math.max(-6.40,seat.rear-[.36,.70,1.00][level]);
  const width=Math.min(7.02,seat.width*[1.12,1.38,1.64][level]);
  const jaw=Math.max(34.15,seat.z-4.20), brow=seat.z+1.36;
  const crown=Math.max(brow+2.42,seat.roof+[.30,.90,1.60][level]);
  const jawWidth=width*(heavy ? .93 : [.74,.69,.65][level]);
  const roofWidth=width*(heavy ? .94 : [.78,.74,.70][level]);
  const roofFront=front-(heavy ? .65 : [2.38,2.72,3.10][level]);
  // One casting keeps the front and cheeks connected. The lens lies on the machined face.
  const shell=m.poly([
    [-jawWidth,rear+2.1,jaw],[jawWidth,rear+2.1,jaw],[jawWidth,front,jaw],[-jawWidth,front,jaw],
    [-width,rear,brow],[width,rear,brow],[width,front,brow],[-width,front,brow],
    [-roofWidth,rear+1.72,crown],[roofWidth,rear+1.72,crown],[roofWidth,roofFront,crown],[-roofWidth,roofFront,crown],
  ],[[0,1,2,3],[8,9,10,11],[0,1,5,4],[1,2,6,5],[2,3,7,6],[3,0,4,7],
    [4,5,9,8],[5,6,10,9],[6,7,11,10],[7,4,8,11]],'m');
  if (!heavy) shell[8].tone='l';

  const aperture=seat.width*(heavy ? [.84,.96,1.1] : [.73,.82,.92])[level];
  const bezel=aperture+.46, top=seat.z+seat.height*.66+.18, low=seat.z-seat.height*.66-.16;
  const recess=m.plate([[-bezel,top],[bezel,top],[bezel,low+.30],
    [bezel-.32,low],[-bezel+.32,low],[-bezel,low+.30]],'y',front+.026,'d');
  for (const face of recess) { face.edges=[]; face.cond=[]; }
  const lens=workshopHeadWindow(m,seat,lensY,aperture,seat.height*.52,heavy ? ISKRA_STEEL.e : color,pulse);
  if (level===2 && pulse>.04) {
    const scan=aperture*(.60-1.20*pulse);
    m.line(lens,scan-aperture*.14,lensY+.014,seat.z,scan+aperture*.14,lensY+.014,seat.z,
      '#efffff',1.25,pulse*.86).signal=true;
  }
}

function workshopLaserHead(m,seat,level,pulse) {
  const surface = seat.y + (seat.adapter || level>0 ? .42 : 0);
  const y = surface+.035, {z} = seat;
  const emitterOffset = (seat.width+level*.60)*(.75+level*.075)*.7;
  const aperture = seat.height*[.69,.75,.81][level];
  const opticWidth = Math.min([4.75,5.36,5.86][level],Math.sqrt(10.24**2-surface**2)-.24,
    seat.width*[.89,1.12,1.32][level]);
  const lip = opticWidth+[.42,.46,.54][level];
  const rear = [-3.55,-4.0,-4.45][level];
  const brow = Math.max(2.14,seat.height+[.88,1.00,1.14][level]);
  const underside = Math.max(35.65,z-brow);
  const profile = (width,depth,bottom,top,bevel) => [
    [-width+bevel,depth,bottom],[width-bevel,depth,bottom],[width,depth,bottom+bevel],
    [width,depth,top-bevel],[width-bevel,depth,top],[-width+bevel,depth,top],
    [-width,depth,top-bevel],[-width,depth,bottom+bevel],
  ];
  const atFace = profile(lip,surface,Math.max(34.88,z-aperture-.48),z+aperture+.52,.30);
  const middleY = Math.min(4.65,surface-1.56);
  const atShoulder = profile(lip+.53,middleY,underside,z+brow,.77);
  const atRear = profile(lip*[.76,.68,.59][level],rear,underside+.21,z+brow-.31,.58);
  const sides = atFace.length;
  const faces = [atRear.map((_,i)=>i),atFace.map((_,i)=>i+2*sides)];
  for (let i=0;i<sides;i++) {
    const next = (i+1)%sides;
    faces.push([i,next,next+sides,i+sides],[i+sides,next+sides,next+2*sides,i+2*sides]);
  }
  const shell = m.poly([...atRear,...atShoulder,...atFace],faces,'m');
  shell[1].tone = 'd';
  m.prism([[-2.53,34.06],[2.53,34.06],[2.91,underside+.24],[-2.91,underside+.24]],rear+.90,middleY-.20,'y','d');

  const cut = Math.min(.38,aperture*.55);
  const [glass,inner] = m.plate([
    [-opticWidth+cut,z-aperture],[opticWidth-cut,z-aperture],[opticWidth,z-aperture+cut],
    [opticWidth,z+aperture-cut],[opticWidth-cut,z+aperture],[-opticWidth+cut,z+aperture],
    [-opticWidth,z+aperture-cut],[-opticWidth,z-aperture+cut],
  ],'y',y,'r');
  glass.signalColor = mixHex('#a21f35','#ff4862',.63+.32*pulse);
  for (const face of [glass,inner]) { face.edges=[]; face.cond=[]; }
  const light = mixHex('#ff6278','#fff0f2',.20+.57*pulse);
  m.line(glass,-opticWidth+cut*.75,y,z,opticWidth-cut*.75,y,z,light,1.06+.20*pulse,.91+.09*pulse).signal = true;
  if (pulse>.06) m.glow(glass,0,y,z,opticWidth*.80,'#ff425d',pulse*.34);
  m.mark('headOptic',0,y,z);
  // The emitter ports keep the same coordinates on the fixed window.
  for (const side of [-1,1]) m.anchor(side<0?'eyeL':'eyeR',side*emitterOffset,y,z,0,1,0,glass);

  if (level===2) for (const side of [-1,1]) {
    const clearance = Math.max(0,z-aperture-34.90);
    const travel = Math.min(.49,clearance*.63)*pulse;
    const innerEdge = z+side*(aperture+.07+travel);
    const outerEdge = innerEdge+side*.36;
    const width = lip-.33;
    m.prism([[-width,innerEdge],[width,innerEdge],[width-.30,outerEdge],[-width+.30,outerEdge]],
      surface-.60,surface+.015,'y','d');
    m.mark(side>0?'visorShutterTop':'visorShutterBottom',0,surface+.015,innerEdge);
  }
}

function workshopRadarAntenna(m,roof,y,width,level) {
  const top = roof+[4.40,5.25,6.40][level];
  const base = roof-.24;
  const halfDepth = [.72,.73,.83][level];
  const stem = [1.08,.82,1.03][level];
  const wing = width*[.12,.62,.75][level];
  let shape;
  if (level===0) {
    shape = [[-stem,base],[stem,base],[stem,top-.56],
      [stem-.32,top],[-stem+.32,top],[-stem,top-.56]];
  } else if (level===1) {
    const bar = top-1.42;
    shape = [[-stem,base],[stem,base],[stem,bar],[wing-.39,bar],[wing,bar+.39],
      [wing,top-.39],[wing-.39,top],[-wing+.39,top],[-wing,top-.39],
      [-wing,bar+.39],[-wing+.39,bar],[-stem,bar]];
  } else {
    const bar = roof+1.62, opening = roof+3.06, inner = wing*.57;
    shape = [[-stem,base],[stem,base],[stem,bar],[wing-.40,bar],[wing,bar+.40],
      [wing,top-.46],[wing-.46,top],[inner,top],[inner,opening],
      [-inner,opening],[-inner,top],[-wing+.46,top],[-wing,top-.46],
      [-wing,bar+.40],[-wing+.40,bar],[-stem,bar]];
  }
  const mount = m.beginPrim(0,y,(base+top)*.5);
  const near = shape.map(([x,z])=>m.vx(x,y+halfDepth,z));
  const far = shape.map(([x,z])=>m.vx(x,y-halfDepth,z));
  // Convex patches share their boundary vertices. A triangle fan over
  // the entire fork would fill the opening when seen from above.
  const sections = level === 0 ? [[0,1,2,3,4,5]] : level === 1 ?
    [[0,1,2,11],[2,3,4,5,6,7,8,9,10,11]] :
    [[0,1,2,15],[2,3,4,13,14,15],[4,8,9,13],[4,5,6,7,8],[9,10,11,12,13]];
  for (const section of sections) {
    m.face(section.map(i=>near[i]),'l',mount.c);
    m.face(section.map(i=>far[i]),'l',mount.c);
  }
  // Orient each side from its own inside point, including the edges of the cutout.
  for (let i=0;i<shape.length;i++) {
    const next = (i+1)%shape.length;
    const [x0,z0] = shape[i], [x1,z1] = shape[next];
    const inside = m.P((x0+x1)*.5-(z1-z0),y,(z0+z1)*.5+(x1-x0));
    m.face([near[i],near[next],far[next],far[i]],'m',inside);
  }
  m.endPrim(mount,`radar-antenna-${level}`);
}

function workshopRadarHead(m,L,ps,style,seat,rank,lift) {
  const level = rank-3;
  const quiet = ps.static || ps.reducedMotion;
  const sweep = quiet ? 0 : Math.sin(ps.t*1.45);
  const pulse = quiet || level===0 ? 0 : backFireFlash(ps.t,L.radarFiredAt,.45);
  const color = headProgressAccent(L.parts.head);
  const base = style==='wedge' ? 35.20 : 34;
  const width = seat.temple*[.89,.94,.99][level];
  const front = Math.min(seat.y-.63,6.45);
  const back = seat.rear+.40;
  const roof = Math.max(seat.roof-[.17,.69,1.15][level],base+5.23);
  const bevel = style==='wedge' ? .80 : 1.14;
  const outline = [[-width+bevel,back],[width-bevel,back],[width,back+bevel],
    [width,front-bevel],[width-bevel,front],[-width+bevel,front],[-width,front-bevel],[-width,back+bevel]];
  const sides = outline.length;
  const faces = [outline.map((_,i)=>i),outline.map((_,i)=>i+sides)];
  for (let i=0;i<sides;i++) {
    const next = (i+1)%sides;
    faces.push([i,next,next+sides,i+sides]);
  }
  m.cyl(2.4,2.4,32.6,base+lift+.6,6,'d');
  m.push(); m.t(0,0,lift);
  m.mark('head',0,5,39);
  const taper = .76;
  const shell = m.poly([...outline.map(([x,y])=>[x*taper,front+(y-front)*taper,base]),
    ...outline.map(([x,y])=>[x,y,roof])],faces,'m');
  m.push();
  m.t(0,(front+back)*.5,roof);
  m.rz(sweep*[.12,.28,.40][level]);
  workshopRadarAntenna(m,0,0,width,level);
  m.pop();

  // Draw the inset on the front face itself, with no separate raised bezel.
  const visor = shell[2 + 4];
  const height = [.67,.80,.94][level];
  const z = clamp(seat.z,base+height+.48,roof-height-.47);
  const available = (width-bevel)*lerp(taper,1,(z-height-base)/(roof-base));
  const half = Math.min(available-.20,seat.width*[.75,.87,.98][level]);
  const points = [[-half,z-height],[half,z-height],[half,z+height],[-half,z+height]]
    .map(([x,h])=>m.P(x,front,h));
  m.dec(visor,{k:'inlay',pts:points,col:mixHex('#15313c',color,.24+.56*pulse)});
  const span = half*(.51+.43*pulse);
  const scanX = sweep*(half-span)*.90;
  m.line(visor,scanX-span,front,z,scanX+span,front,z,
    mixHex(color,'#ffffff',.42+.37*pulse),1.46+.43*pulse,.95).signal = true;
  if (pulse>.3) m.glow(visor,0,front,z,half*.81,color,pulse*.48);
  m.mark('headOptic',0,front,z);
  m.pop();
}

function workshopHead(m,L,ly,ps) {
  const {rank,branch}=L.parts.head;
  const style=styleOf(L).head;
  const lift=style==='low' ? workshopGoliathNeck(m,ly.tw,ps.headYaw||0) : 0;
  const headPose=lift ? {...ps,neckLift:lift} : ps;
  m.mark('neck',0,0,33.8);
  if (rank<3 || !WORKSHOP_UPPER_CATALOG.head[branch]) {
    WORKSHOP_NATIVE.head(m,L,ly,headPose);
    return;
  }

  const seat=WORKSHOP_HEAD_SEATS[style];
  if (branch==='B') {
    workshopRadarHead(m,L,ps,style,seat,rank,lift);
    return;
  }
  if (branch==='E') {
    workshopHacker(m,L,ps,style,seat,rank,lift);
    return;
  }
  if (branch==='A' || branch==='C') {
    if (branch==='A') m.cyl(2.4,2.3,32.6,Math.max(34.15,seat.z-4.20)+lift+.32,8,'d');
    else m.cyl(2.4,2.4,32.6,34.6+lift,6,'d');
    m.mark('head',0,5,39+lift);
    m.push(); m.t(0,0,lift);
    const quiet = ps.static || ps.reducedMotion;
    if (branch==='A') {
      const pulse = quiet ? 0 : backFireFlash(ps.t,L.tacticalFiredAt,.25);
      workshopTacticalHead(m,seat,rank-3,pulse,headProgressAccent(L.parts.head));
    } else {
      const pulse = quiet ? 0 : backFireFlash(ps.t,L.visorFiredAt,.23);
      workshopLaserHead(m,seat,rank-3,pulse);
    }
    m.pop();
    return;
  }

  const carrier={...L,parts:{...L.parts,head:{rank:seat.rank,branch:null}}};
  const firstFace=m.F.length;
  WORKSHOP_NATIVE.head(m,carrier,ly,headPose);
  if (branch==='F') {
    // Keep the stock optic crisp so the roof receiver is readable above it.
    for (let i=firstFace;i<m.F.length;i++) {
      for (const mark of m.F[i].dec || []) if (mark.k==='glow') mark.al*=.30;
    }
    workshopCascade(m,L,ps,style,seat,rank,lift);
    return;
  }
  // Replace the light on the native optic. Keep the painted grille on the mask.
  for (let i=firstFace;i<m.F.length;i++) {
    const face=m.F[i];
    if (face.dec?.some(mark=>mark.k==='glow')) {
      face.dec=face.dec.filter(mark=>mark.k==='line' && mark.col===L.pal.ls);
      if (!seat.adapter) {
        const receiver=m.prims[face.pi];
        for (let j=receiver.f0;j<receiver.f1;j++) m.F[j].tone='d';
      }
    }
  }
  m.push();m.t(0,0,lift);
  const level=rank-3;
  const pulse=ps.static || ps.reducedMotion ? 0 : ps.hurt || 0;
  const surface=seat.y+(seat.adapter ? .42 : 0);
  if (seat.adapter) m.box(-seat.width,seat.y-(style==='wedge'?1.45:.45),seat.z-seat.height,
    seat.width,surface,seat.z+seat.height,'d');
  workshopHeadWindow(m,seat,surface+.035,seat.width*(.75+level*.075),seat.height*(.58+level*.08),
    headProgressAccent(L.parts.head),pulse);
  const height=4.8+level*1.4, low=style==='low';
  for (const side of [-1,1]) {
    m.push();m.t(side*seat.temple,-.8,seat.z+(low ? 1.90 : -.25));
    m.strut([-1.15,0,0],[1.15,0,0],1.17,1.17,8,'d');
    m.ry(side*((low ? -.11 : .12+level*.045)-pulse*.39));
    const panel=[[-.88,-1.0],[-.88,height-.65],[-.27,height],
      [1.05+(rank===5?.55:0),height],[1.05,.5],[.60,-1.0]];
    m.prism(panel.map(([x,z])=>[side*x,z]),-1.7,1.5,'y','l');
    m.pop();
  }
  m.pop();
}

function workshopStabilizer(m,L,ly,ps,rank,faceY) {
  const w=ly.tw;
  const set=clamp(L.stabilizerSet ?? 0,0,1);
  const flash=rank===5 && !ps.static ? backFireFlash(ps.t,L.stabilizerFiredAt,.4) : 0;
  const top=rank===3 ? 19.15 : 19.55;
  const root=rank===3 ? 4.35 : 4.75;
  const travel=rank===3 ? 2.45 : 3.1;
  const width=rank===3 ? 1.6 : 1.9;
  const x=root+travel*set;
  const color=mixHex('#3f6778',L.pal.a,.32+.68*set);
  const padFace=faceY+.46;

  // The fixed chest reaches the neck and both shoulder bearings. The lower
  // beam stands on the waist flange and carries the chest socket at its centre.
  const chest=m.prism([[-w*.42,20.55],[w*.42,20.55],[w,31.28],[w,32.9],
    [-w,32.9],[-w,31.28]],-5.55,faceY,'y','m');
  if (L.parts.core.variant) {
    const variant=moduleVariant('stabilizer',L.parts.core.variant);
    // The shoulder bearings stay readable when the brace pads move or the chest socket is occupied.
    for (const side of [-1,1]) {
      paintModuleRarity(m,chest.t,variant,[side*w*.50,faceY,28.28],[w*.146,0,0],[0,0,.76]);
      paintModuleRarity(m,chest.s[3],variant,[side*w*.70,faceY-1.6,32.9],[w*.16,0,0],[0,1.27,0]);
    }
  }
  m.box(-w*.86,-4.55,28.95,w*.86,3.8,31.80,'d');
  m.box(-4.25,-5.55,16.55,4.25,5.42,22.0,'d');
  m.box(-2.8,3.4,19.0,2.8,faceY,21.5,'m');
  workshopUpperLens(m,0,faceY,26.35,2.95,L.pal.a);

  for (const side of [-1,1]) {
    m.push(); m.sc(side,1,1);
    // Each guide stays attached at both ends as its pad travels.
    m.mark(side<0?'stabilizerGuideL':'stabilizerGuideR',3.55,2.5,18.35);
    m.box(2.95,4.85,17.5,x+.12,5.67,19.03,'d');
    m.t(x,0,0);
    const pad=m.prism([[-width,16.95],[width-.45,16.95],[width,17.5],
      [width,top-.42],[width-.42,top],[-width,top]],5.03,padFace,'y','l');
    pad.t.signalColor=mixHex('#12253a',color,.15+.34*set);
    m.line(pad.t,-width+.35,padFace+.02,18.20,width-.35,padFace+.02,18.20,color,1.6,.58+set*.42).signal=true;
    m.mark(side<0?'stabilizerPadL':'stabilizerPadR',0,padFace,18.20);
    if (rank===5) {
      const edge=width+.59*set+.34*flash;
      m.box(width-.8,5.05,17.35,edge+.30,5.70,18.92,'d');
      const emitterY=padFace+.19;
      const emitter=m.box(edge-.68,4.94,16.85,edge+.94,emitterY,19.40,'m');
      const signal=mixHex(color,'#edfbff',flash*.9);
      emitter[3].signalColor=mixHex('#233b52',signal,.25+.61*flash);
      if (flash > 0) m.glow(emitter[3],edge+.12,emitterY+.02,18.22,2.9+flash*1.8,signal,flash);
      m.mark(side<0?'stabilizerPulseL':'stabilizerPulseR',edge+.15,emitterY,18.22);
    }
    m.pop();
  }
  return chest.t;
}

// These are the ranks that retain a ready build's silhouette. At a fork,
// other choices still use that branch's native casting and edition inserts.
const WORKSHOP_SHELL_BRANCH = {
  tank: 'A', rocket: 'C', snake: 'B', fire: 'B', pulse: 'C', speed: 'E',
};
function workshopShell(part) {
  const branch = WORKSHOP_SHELL_BRANCH[part.finish];
  if (!branch || part.variant) return null;
  if (part.rank < 3) return !part.branch && ['rocket','snake','speed'].includes(part.finish) ? part.finish : null;
  return part.branch === branch ? part.finish : null;
}

function workshopShellStages() {
  const result = [];
  for (const [finish, family] of Object.entries(WORKSHOP_SHELL_BRANCH)) {
    for (let rank = 0; rank <= 5; rank++) {
      const part = { finish, rank, branch: rank < 3 ? null : family };
      if (workshopShell(part)) result.push(part);
    }
  }
  return result;
}


function workshopShellPanel(m, face, points) {
  face.armorPanel = m.dec(face, { k: 'armorPanel', pts: points.map(point => m.P(...point)) });
}

// Cut both paint and steel along the same fold. The forward face remains
// flat for the chest seat, the two outside faces turn toward the shoulders.
function workshopFold(points, cut, sign) {
  const clipped = [];
  for (let i = 0; i < points.length; i++) {
    const a = points[i], b = points[(i + 1) % points.length];
    const da = (a[0] - cut) * sign, db = (b[0] - cut) * sign;
    if (da >= 0) clipped.push(a);
    if (da * db < 0) clipped.push([cut, lerp(a[1], b[1], da / (da - db))]);
  }
  return clipped;
}

// The back, rolled rim and chest share one indexed mesh. Only the horizontal
// edges crossing the centre line need additional vertices at the two folds.
function workshopCasting(m, section, rear, front, bevel = 1.15, fold = null) {
  const count = section.length;
  const midX = section.reduce((sum, p) => sum + p[0], 0) / count;
  const midZ = section.reduce((sum, p) => sum + p[1], 0) / count;
  const ring = Array.from({length: count}, (_, i) => i);
  const pts = [rear, front - bevel].flatMap(y => section.map(([x, z]) => [x, y, z]));
  const surface = section.map(([x, z]) => [lerp(x, midX, .07), lerp(z, midZ, .1)]);
  const project = ([x,z]) => [x, front - (fold ? Math.max(0, Math.abs(x)-fold.x)*fold.slope : 0), z];
  function vertex(p) {
    const [x,y,z] = project(p);
    for (let i = 2*count; i < pts.length; i++) {
      if (Math.abs(pts[i][0]-x)<1e-6 && Math.abs(pts[i][2]-z)<1e-6) return i;
    }
    return pts.push([x,y,z])-1;
  }
  const rim = surface.map(vertex);
  const faces = [ring];
  for (const i of ring) {
    const j = (i+1)%count;
    faces.push([i,j,j+count,i+count]);
  }
  const frontIndex = faces.length;
  if (fold) {
    const left = workshopFold(surface, -fold.x, -1), right = workshopFold(surface, fold.x, 1);
    const middle = workshopFold(workshopFold(surface, -fold.x, 1), fold.x, -1);
    faces.push(middle.map(vertex), left.map(vertex), right.map(vertex));
  } else {
    faces.push(rim);
  }
  const bevelIndex = faces.length;
  for (const i of ring) {
    const j = (i+1)%count, a = surface[i], b = surface[j];
    const edge = [rim[i]];
    if (fold) {
      const dir = Math.sign(b[0]-a[0]);
      for (const cut of [-dir*fold.x,dir*fold.x]) {
        if ((a[0]-cut)*(b[0]-cut) < 0) edge.push(vertex([cut,lerp(a[1],b[1],(cut-a[0])/(b[0]-a[0]))]));
      }
    }
    edge.push(rim[j]);
    faces.push([count+j,count+i,...edge]);
  }
  const built = m.poly(pts,faces,'armor');
  for (const f of built.slice(bevelIndex)) f.tone = 'armorRim';
  return { b:built[0], t:built[frontIndex], s:built.slice(1,frontIndex),
    bevels:built.slice(bevelIndex), wings:built.slice(frontIndex+1,bevelIndex), project };
}

function workshopFittedCore(m, L, ly, ps, finish) {
  const {rank,branch} = L.parts.core, w = ly.tw;
  const stockDepth = { oct: 5.45, wide: 6.4, slim: 4.6, grill: 5.6, sleek: 5.5 };
  const depth = rank < 3 ? stockDepth[styleOf(L).core] ?? 5.5 :
    { A:6.2, B:5.2, C:5.55, E:5.55 }[branch];
  const rear = styleOf(L).core === 'slim' && rank < 3 ? -4.6 : -5.55;
  const accent = ISKRA_STEEL.a;
  const heat = Math.min(1,(L.od||0) + (ps.kick||0)*2);
  m.fittedShell = true;
  m.fittedRank = rank;
  m.fittedFinish = finish;
  m.coreFy = m.workshopChestY = depth;
  m.mark('core',0,depth,24.5);

  // The head and the waist rotate independently in their recessed flanges.
  m.cyl(3.35,3.04,32.52,33.66,10,'d');
  const ridge = finish==='tank' ? 4.85 : finish==='fire' ? (rank===5 ? 7.72 : 5.15) : 3.35;
  const bevel = 2.92;
  const fold = { x:ridge, slope:(rank>=4 ? 2.25 : 1.48)/(w-ridge) };
  function shell(profile) {
    const body = workshopCasting(m, profile, rear, depth, bevel, fold);
    m.coreFront = body.t;
    if (finish==='tank') return body;
    for (let i=0; i<profile.length; i++) {
      const [x,z]=profile[i], [ex,ez]=profile[(i+1)%profile.length];
      if (x*ex <= 0 || Math.abs(z-ez)<5) continue;
      const low=Math.min(z,ez)+.65, high=Math.min(28.6,Math.max(z,ez)-.45);
      if (high-low < 3) continue;
      const pt=(y,h)=>[lerp(x,ex,(h-z)/(ez-z)),y,h];
      workshopShellPanel(m,body.s[i],[pt(rear+1,low),pt(depth-bevel-.68,low),
        pt(depth-bevel-.68,high),pt(rear+1,high)]);
    }
    return body;
  }
  function cheeks(body,contour) {
    for (const sign of [-1,1]) {
      const flat = workshopFold(contour,ridge,-1);
      const side = workshopFold(contour,ridge,1);
      const project = ([x,z]) => body.project([x*sign,z]);
      if (flat.length >= 3) workshopShellPanel(m,body.t,flat.map(project));
      if (side.length >= 3) workshopShellPanel(m,body.wings[sign<0 ? 0 : 1],side.map(project));
      workshopShellPanel(m,body.b,contour.map(([x,z])=>[x*.91*sign,rear,25+(z-25)*.86]));
    }
  }
  function recess(face,coords,col='#0c1520') {
    m.dec(face,{k:'inlay',col,pts:coords.map(([x,z])=>m.P(x,depth,z))});
  }
  function light(face,x,z,half,radius,vertical=false) {
    const dx=vertical?0:half, dz=vertical?half:0;
    m.glow(face,x,depth,z,radius*(1+.18*heat),accent,.78);
    m.line(face,x-dx,depth,z-dz,x+dx,depth,z+dz,mixHex(accent,'#ffffff',.62),1.46,1).signal=true;
  }

  if (rank<3) {
    const snake=finish==='snake', swift=finish==='speed';
    const waist=rank===0?w*.75:snake?4.6:swift?3.92:w*.56;
    const rise=rank===0?20.7:swift?28.48:snake?26.4:23.36;
    const body=shell([[-waist,16.55],[waist,16.55],[w,rise],[w,31],
      [w-1.8,32.95],[-w+1.8,32.95],[-w,31],[-w,rise]]);
    if (rank===0) {
      cheeks(body,[[w*.66,22],[w*.82,23],[w*.82,29.9],[w*.66,29.9]]);
      light(body.t,0,26,1.9,3);
    } else if (snake) {
      const inner=rank===1?4.6:3.55;
      cheeks(body,[[inner,29],[w-2.95,30.65],[w-1.52,29.55],[w-1.52,26.9],
        [4,19.65],[2.5,21.8],[inner,24.1]]);
      recess(body.t,[[0,30.35],[2.72,27.15],[0,23.1],[-2.72,27.15]]);
      recess(body.t,[[0,29.04],[.9,27.15],[0,24.5],[-.9,27.15]],ISKRA_STEEL.e);
      m.glow(body.t,0,depth,27,rank===1?2.45:3.6,accent,.87);
    } else if (swift) {
      cheeks(body,[[1.65,26.4],[w-3,30.5],[w-1.6,30.5],[w-1.6,28.96],
        [3.76,20.72],[1.65,23.75]]);
      light(body.t,0,28.25,rank===2?2.45:1.55,3.12);
      if(rank===2)light(body.t,0,25.9,.97,2.1);
    } else {
      const inner=rank===2?3.1:w*.51;
      cheeks(body,[[inner,30.7],[w-2.72,30.7],[w-1.62,29.6],[w-1.62,24],
        [w*.5,19.05],[inner,rank===2?19.05:23]]);
      recess(body.t,[[0,30.5],[2,28.5],[2,22.3],[-2,22.3],[-2,28.5]]);
      light(body.t,0,26.1,rank===2?2.45:1.3,4.2,true);
    }
    return;
  }
  if (branch==='A') {
    // The widening shoulders sit on an increasingly tapered breastplate.
    // Leave the belt clear even at maximum rank.
    const stage=rank-3, waist=w*(.71-.11*stage), rise=21.5+stage*1.82;
    const body=shell([[-waist,16.7],[waist,16.7],[w,rise],[w,30.8],
      [w-2.1,32.95],[-w+2.1,32.95],[-w,30.8],[-w,rise]]);
    for (const wing of body.wings) wing.tone='armorRim';
    const radius=2.84+stage*.51;
    m.push(); m.t(0,depth,26.9); m.rx(-Math.PI/2);
    const socket=m.cyl(radius+.45,radius,-.24,.84,10,'d');
    m.glow(socket.cap1,0,0,.84,radius*1.82,accent,.54+.15*heat);
    m.glow(socket.cap1,0,0,.84,radius*.98,'#ffffff',.98);
    m.pop();
    return;
  }
  if (branch==='B') {
    const snake=finish==='snake';
    const waist=snake?5.3-(rank-3)*.65:5.42;
    const bend=snake? .74+(rank-3)*.045 : .79;
    const body=shell([[-waist,16.65],[waist,16.65],[w*bend,21.8],[w,27.6],
      [w,31],[w-1.98,32.95],[-w+1.98,32.95],[-w,31],[-w,27.6],[-w*bend,21.8]]);
    const radius=snake?[2.12,2.65,3.19][rank-3]:[3.5,4.45,5.25][rank-3];
    if (snake) {
      const collar = rank===3 ? 5.2 : rank===4 ? 3.9 : 1.26;
      cheeks(body,[[collar,30.87],[w-2.95,30.87],[w-1.48,29.52],
        [w-1.48,27.92],[w*(bend-.105),22.59],[waist-.3,19.09],
        [rank===5 ? 1.2 : 2.83,rank===5 ? 19.09 : 21.3],[radius+1.15,26.98]]);
    } else cheeks(body,[[radius*.72,30.82],[w-2.98,30.82],[w-1.65,29.48],[w-1.65,27.98],
      [w*(bend-.105),22.6],[waist-.47,18.95],[radius*.76,21.6],[radius+.62,24.14],[radius+.62,28.5]]);
    if(snake) {
      recess(body.t,[[0,30.36],[radius,27.21],[0,25.27-radius],[-radius,27.21]]);
      recess(body.t,[[0,29.66],[1.24,27.05],[0,23.65],[-1.24,27.05]],ISKRA_STEEL.e);
      m.glow(body.t,0,depth,26.9,radius*1.35,accent,.86);
    } else {
      recess(body.t,Array.from({length:8},(_,i)=>{
        const angle=TAU*(i+.5)/8;
        return [radius*Math.cos(angle),25.9+radius*Math.sin(angle)];
      }));
      // Each upgrade uncovers one more cooling slit. Their ends withdraw
      // into the same flat recess under load, with no second shell.
      for (const row of [[0],[-.5,.5],[-1,0,1]][rank-3]) {
        const half=radius*(.68-.12*Math.abs(row)+.12*heat);
        const z=25.9+row*2.35;
        m.line(body.t,-half,depth,z,half,depth,z,
          row===0?ISKRA_STEEL.e:accent,1.43,.97).signal=true;
      }
      m.glow(body.t,0,depth,25.9,radius*1.35,accent,.64+heat*.26);
      if (rank===5) for (const sign of [-1,1]) {
        recess(body.t,[[sign*6.11,27.8],[sign*6.11,24.02],[sign*7.42,25.26],
          [sign*7.42,29.11]]);
        light(body.t,sign*6.75,26.52,1.04,1.85,true);
      }
    }
    return;
  }

  if (branch==='C') {
    // The shoulder bridge and lower brace span a real opening. Both rails
    // terminate on these planes. There are no separate plates on the front.
    const rocket=finish==='rocket';
    const low=20.58, high=29.38, inner=rocket?3.85:[5.58,5.08,4.72][rank-3];
    const top=workshopCasting(m,[[-w,high],[w,high],[w,31.25],
      [w-1.82,32.95],[-w+1.82,32.95],[-w,31.25]],rear,depth,.73);
    const bottom=workshopCasting(m,[[-w*.57,16.55],[w*.57,16.55],
      [w*.86,19.65],[w*.86,low],[-w*.86,low],[-w*.86,19.65]],rear,depth,.73);
    m.coreFront=top.t;
    // The rocket series retains the vertical power spine of the early ranks.
    // The pulse series leaves light and scenery visible through the frame.
    if (rocket) {
      const spine=m.prism([[-inner,low],[inner,low],[inner,high],[-inner,high]],
        rear,depth-1.18,'y','d');
      const powerY=depth-1.18;
      const span=[1.54,2.39,3.22][rank-3];
      const guide=[[0,high-.48],[span,high-span-.48],[span,low+.55],
        [-span,low+.55],[-span,high-span-.48]];
      workshopShellPanel(m,spine.t,guide.map(([x,z])=>[x,powerY,z]));
      m.line(spine.t,0,powerY,22.26,0,powerY,27.36,'#d7faff',1.72,1).signal=true;
      m.glow(spine.t,0,powerY,25,4.35,accent,.75);
    }
    light(top.t,0,31.18,rank-1.28,3.66);
    if(rank===5)light(bottom.t,0,18.86,1.65,2.86);
    for(const sign of [-1,1]) {
      const rail=workshopCasting(m,[[inner,low],[w*.86,low],[w,24.72],[w,high],
        [inner,high]].map(([x,z])=>[x*sign,z]),rear,depth,.73);
      const gate=inner+(rank===3? .8:1.75);
      const ps=[[gate,low+1.15],[w*.86-.78,low+1.15],[w-.98,24.8],
        [w-.98,high-1.08],[gate,high-1.08]];
      workshopShellPanel(m,rail.t,ps.map(([x,z])=>[x*sign,depth,z]));
      workshopShellPanel(m,rail.b,ps.map(([x,z])=>[x*sign,rear,z]));
      if(rank>=4){
        const x=sign*(inner+1);
        light(rail.t,x,24.96,rank===4?1.58:2.86,2.04,true);
      }
      m.mark(sign<0?'mountRailL':'mountRailR',sign*(inner+w)*.5,depth,25);
    }
    return;
  }
  if(branch==='E') {
    const waist=rank===3?5.25:4.66, bend=[26.2,27.45,29.1][rank-3];
    const body=shell([[-waist,16.7],[waist,16.7],[w,bend],[w,31.17],
      [w-1.7,32.95],[-w+1.7,32.95],[-w,31.17],[-w,bend]]);
    const point=rank===5?1.28:rank===4?2.45:3.65;
    cheeks(body,[[point,rank===5?24.36:26.15],[w-3,30.77],[w-1.38,30.77],[w-1.38,bend+.2],
      [rank===3?5.95:3.7,rank===3?22.18:19.8],[point,rank===5?19.8:23.9]]);
    recess(body.t,[[-2.8,30],[2.8,30],[2.8,28.28],[0,25.82],[-2.8,28.28]]);
    light(body.t,0,28.72,1.64,3.17);
    if (rank>=4) {
      const span=rank===5?3.05:2.12;
      for(const s of [-1,1]) {
        m.line(body.t,0,depth,25.68,s*span,depth,27.83,accent,1.35,1).signal=true;
      }
    }
    for(const sign of [-1,1])m.mark(sign<0?'stabilizerPadL':'stabilizerPadR',
      sign*waist,depth,20.54);
  }
}

function workshopCore(m,L,ly,ps) {
  const {rank,branch} = L.parts.core, w = ly.tw;
  m.mark('waist',0,0,15.15);
  m.cyl(4.05,4.45,14.6,17.25,10,'d');
  const finish = workshopShell(L.parts.core);
  if (finish) {
    workshopFittedCore(m,L,ly,ps,finish);
    return;
  }
  if (rank < 3 || !WORKSHOP_UPPER_CATALOG.core[branch]) {
    WORKSHOP_NATIVE.core(m,L,ly,ps);
    m.workshopChestY = m.coreFy;
    return;
  }

  let front, chestY=5.55, faceY=5.55;
  if (branch === 'A') {
    faceY=6.2; chestY=6.2;
    const compactness=ly.compactness ?? Number(ly.compactBastion);
    const edge=w*(1-.025*compactness), waist=w*(.78-.04*compactness);
    const variant = moduleVariant('bastion', L.parts.core.variant);
    // Both shoulder seats land on the square upper belt of the casting.
    const shield = m.prism([[-waist,16.7],[waist,16.7],[edge,19.65],[edge,30.85],
      [edge-1.6,32.85],[-edge+1.6,32.85],[-edge,30.85],[-edge,19.65]],-5.55,faceY,'y','m');
    front = shield.t;
    for (const side of [-1, 1]) {
      const plate = rank >= 4 ? m.prism([[w*.54,18.75],[w*.75,18.75],[w*.87,21.32],[w*.87,30.15],
        [w*.67,30.15],[w*.54,28.10]].map(([x,z])=>[side*x,z]),faceY-.24,faceY+.82,'y','l').t : front;
      if (!variant) continue;
      const y = faceY + (rank >= 4 ? .82 : 0);
      paintModuleRarity(m, plate, variant, [side * w * .71,y,24.6], [w * .13,0,0], [0,0,2.1]);
      paintModuleRarity(m, shield.s[side > 0 ? 2 : 6], variant, [side * edge,-1.7,25.25], [0,1.3,0], [0,0,1.65]);
    }
    const radius=rank===5?4.25:3.05;
    m.push(); m.t(0,faceY-.12,26.7);
    const port=m.barrel(radius*1.05,radius,0,rank===5?1.55:1.05,12,'d');
    const faceDepth=rank===5?1.57:1.07;
    m.glow(port.cap1,0,faceDepth,0,radius*.95,L.pal.a,.90);
    m.glow(port.cap1,0,faceDepth,0,radius*.34,'#ecf9ff',.88);
    m.pop();
  } else if (branch === 'B') {
    faceY=5.2; chestY=5.2;
    const stage=rank-3, centre=25.36;
    const halfWidth=w*[.66,.745,.79][stage], halfHeight=[6.65,7.23,7.48][stage];
    m.box(-w*.91,-5.55,28.94,w*.91,3.7,32.88,'d');
    m.prism([[-3.65,16.65],[3.65,16.65],[4.3,25.24],[-4.3,25.24]],-5.48,faceY,'y','d');
    const profile=Array.from({length:14},(_,index)=>{
      const angle=(index+.5)*TAU/14;
      return [halfWidth*Math.cos(angle),centre+halfHeight*Math.sin(angle)];
    });
    front=m.prism(profile,-4.86,faceY,'y','m').t;
    m.push(); m.t(0,faceY-.28,centre);
    const radius=[3.78,4.71,5.42][stage];
    const cell=m.barrel(radius+.42,radius,0,1.45,14,'d');
    const heat = Math.min(1,(L.od||0)+(ps.kick||0)*2);
    m.glow(cell.cap1,0,1.48,0,radius*(1.04+heat*.12),'#ff905a',.92);
    m.glow(cell.cap1,0,1.48,0,radius*(.34+heat*.20),'#fff1ce',.94);
    if (rank===5) for (const side of [-1,1]) {
      const spread=ps.static?0:Math.min(.34,(ps.kick||0)*1.6);
      m.push(); m.t(side*(halfWidth-.88),-.3,0); m.sc(side,1,1);
      m.cyl(.7,.7,-3.65,3.65,8,'d');
      m.rz(-.12-spread);
      m.prism([[-.7,-3.45],[1.35,-3.0],[2.25,-1.62],[2.25,1.62],
        [1.35,3.0],[-.7,3.45]],-.38,.94,'y','l');
      m.pop();
    }
    m.pop();
  } else if (branch === 'C') {
    // The central rectangle is literally empty. Attach both sockets to crossmembers.
    const crossmember = m.box(-w*.86,-5.55,16.4,w*.86,faceY,20.53,'m');
    const bridge=m.box(-w,-5.55,29.38,w,faceY,32.95,'l');
    front=bridge[3];
    const edge = mixHex(L.pal.ln, '#aec7db', .57);
    // Two straight rails frame the open cavity without drawing across it.
    m.line(bridge[3], -w*.81,faceY+.01,29.81,w*.81,faceY+.01,29.81,edge,1.28,.8).signal=true;
    m.line(crossmember[3], -w*.73,faceY+.01,19.65,-3.06,faceY+.01,19.65,edge,1.28,.8).signal=true;
    m.line(crossmember[3], 3.06,faceY+.01,19.65,w*.73,faceY+.01,19.65,edge,1.28,.8).signal=true;
    const shiftAge = ps.t - (L.mountShiftAt ?? -1);
    const shift = !ps.static && shiftAge >= 0 && shiftAge <= .58 ? Math.sin(Math.PI * shiftAge / .58) : 0;
    for (const side of [-1,1]) {
      const x=side*(w*.76);
      m.box(x-1.41,-5.5,19.25,x+1.41,4.7,30.8,'m');
      if ((side===-1 && rank>=4) || (side===1 && rank===5)) {
        m.box(x-1.23,4.35,19.05,x+1.23,5.2,32.3,'d');
        for (const edge of [-.85,.85]) {
          m.box(x+edge-.30,4.95,19.26,x+edge+.30,6.28,32.04,'l');
        }
        for (const end of [19.25,31.38]) m.box(x-1.26,4.9,end,x+1.26,6.38,end+.68,'m');
        const height=24.85+(ps.static?0:.58*Math.sin(ps.t*1.8+side)) + shift * side * 3.05;
        const latch = m.box(x-1.32,5.07,height-1.31,x+1.32,7.18,height+1.31,'m');
        m.line(latch[3],x-.76,7.205,height+.52,x+.76,7.205,height+.52,L.pal.a,shift>.04?1.34:1.05,.72 + shift*.26).signal=true;
        m.mark(side<0?'mountRailL':'mountRailR',x,6.28,height);
      }
    }
    workshopUpperLens(m,0,faceY,31.22,2.3,L.pal.a);
  } else if (branch === 'D') {
    front=m.prism([[-w*.67,26.45],[w*.67,26.45],[w,29.2],
      [w,32.8],[-w,32.8],[-w,29.2]],-5.55,faceY,'y','m').t;
    const drop=rank===5 ? (1.2-(ps.mv||0)*1.2) : 0;
    const weightHalf=w*[.72,.92,1.015][rank-3];
    for (const side of [-1,1]) {
      const x=side*w*.52;
      m.strut([x,0,27.1],[x,0,20.65-drop],1.03,1.03,8,'l');
      m.push(); m.t(x,0,0);
      m.cyl(rank===5?1.77:1.55,rank===5?1.77:1.55,23.67,27.4,8,'d');
      m.pop();
    }
    const bottom=(rank===3?17.15:16.55)-drop;
    const roof=21.76-drop;
    const weightY = rank===3?4.28:4.89;
    const ballast = m.prism([[-weightHalf+1.15,bottom],[weightHalf-1.15,bottom],[weightHalf,bottom+1.3],
      [weightHalf,roof-.75],[weightHalf-.85,roof],[-weightHalf+.85,roof],[-weightHalf,roof-.75],
      [-weightHalf,bottom+1.3]],rank===3?-4.6:-5.22,weightY,'y','l');
    m.line(ballast.t,-weightHalf*.77,weightY+.01,bottom+1.08,weightHalf*.77,weightY+.01,bottom+1.08,
      mixHex(L.pal.ln,'#b3a68e',.60),1.48,.9).signal=true;
    // A fixed breast lug lets the counterweight move independently behind it.
    m.box(-1.6,3.45,19.55,1.6,faceY+0.2,26.85,'d');
    chestY=faceY+0.2;
    workshopUpperLens(m,0,faceY,29,2.6,L.pal.a);
  } else {
    front=workshopStabilizer(m,L,ly,ps,rank,faceY);
  }
  // Common shoulder bearing points stay in the top beam for every variant.
  for(const side of [-1,1]) {
    m.strut([side*(w*0.73),0,30],[side*(w+0.1),0,30],2.6,2.35,8,'d');
  }
  m.coreFront=front;
  m.coreFy=faceY;
  m.workshopChestY=chestY;
  m.mark('core',0,faceY,24.5);
}


function workshopBaseBack(m,L,rank,ps) {
  const kind=styleOf(L).pack, color=L.pal.a;
  m.mark('back',0,-9.8,27);
  if(kind==='ring') {
    const radius=[7.3,9.7,12.0][rank];
    m.push();m.t(0,-8.2,27);m.barrel(4.5,4.5,-2.5,5.25,12,'d');m.pop();
    for(const s of [-1,1])
      m.strut([s*2.4,-9.1,26.6],[s*(radius-1.4),-11.7,26.6],1.2,1.05,8,'d');
    buildHaloRim3(m,radius,rank===2?2.35:1.65,-11.65,27,.82,'m');
    return;
  }
  const width={box:7.5,coil:6.3,block:9,fins:4.6,stacks:7.0}[kind]||7;
  const rear=kind==='block'?-11.6:-9.85;
  if (kind==='block' && L.parts.back.finish==='tank' && rank===2) {
    // Two recessed cells sit below the shoulder line. The rail alongside
    // the pack remains reserved for the removable rear module.
    m.prism([[-width,31.8],[width,31.8],[width,23.1],[width-2,21],
      [-width+2,21],[-width,23.1]],rear,-2.9,'y','armor');
    for (const sign of [-1,1]) {
      m.push();m.t(sign*4.38,rear+.86,0);
      m.cyl(3.55,3.55,23.4,33,8,'m');m.pop();
    }
    return;
  }
  const panel=m.box(-width,rear,21,width,-2.9,32,'d');
  if(kind==='box'||kind==='block') {
    if(kind==='box') m.glow(panel[2],0,rear-.04,26.5,2.65,color,.56);
    else for(const z of [24.2,28.4]) m.line(panel[2],-6.3,rear-.03,z,6.3,rear-.03,z,L.pal.ls,1.18,.8);
    if(rank===1) {
      m.push();m.t(0,rear+1.45,0);m.cyl(2.55,2.25,31.5,34.8,8,'m');m.pop();
    }
    if(rank===2) for(const s of [-1,1]) {
      m.push();m.t(s*(width-2.7),rear+.65,25);m.cyl(2.75,2.45,0,10.8,8,'m',true);m.pop();
    }
    return;
  }
  if(kind==='coil'||kind==='stacks') {
    const n=rank+1;
    for(let i=0;i<n;i++) {
      const x=(i-(n-1)/2)*(n===3?5.1:7.4), coil=kind==='coil';
      const h=(coil?7.2:8.1)+rank*.8+(n===3&&i===1?1.65:0);
      const setback=coil && n===3 && i===1 ? 1.1 : 0;
      m.push();m.t(x,rear+.25-setback,25);
      if(!coil) {m.rx(.1);m.ry(Math.sign(x)*.14);}
      m.cyl(coil?2.05:1.98,coil?2.05:2.25,0,h-2.05,8,'m',true);
      const cap=m.cyl(2.38,coil?2.38:2.15,h-2.05,h+.15,8,coil?'l':'d');
      m.glow(cap.cap1,0,0,h+.18,2.3,color,
        ps.static?.64:.65+.12*Math.sin(ps.t*3+i));m.pop();
    }
    return;
  }
  buildOsaIntakes3(m,rank,rear);
}

function workshopRadiator(m,L,ly,ps,rank,frame,seatY) {
  const stage = rank - 3;
  const halfWidth = [4.25, 5.15, 5.55][stage];
  const outletY = -9.75;
  // Leave the mirror's diagonal stays above the exchanger when freely previewed together.
  const low = L.form >= 2 && L.workshopFamily === 'mirror';
  const z = low ? 19.35 : 24;
  const flash = ps.static ? 0 : backFireFlash(ps.t,L.radiatorFiredAt,.5);
  const age = ps.t - L.radiatorFiredAt;
  const open = flash > 0 ? ease.inOutCubic(seg(age,0,.095)) *
    (1-ease.inOutCubic(seg(age,.27,.50))) : 0;
  const charge = clamp(L.radiatorCharge || 0,0,1);
  const color = mixHex(mixHex('#294454','#ff904d',.38+.49*charge),'#fff0bb',.81*flash);
  function tag(from, id) {
    for (let i=from; i<m.prims.length; i++) m.prims[i].backPiece=id;
  }

  m.mark('back',0,outletY,z);
  m.mark('radiatorMount',0,-7.0,z);
  const rail = m.prims.length;
  // On an open frame, two ties reach the uprights, above the lower trim.
  if (frame && !low) for (const side of [-1,1])
    m.strut([side*ly.tw*.76,-5.15,23.94],[side*2.85,-6.75,z-.12],.68,.85,8,'d');
  // The ballast's hanging weight moves independently of the rail.
  if (low && L.parts.core.rank>=3 && L.parts.core.branch==='D')
    m.strut([0,-5.35,25.15],[0,-6.74,z+.12],.88,.96,8,'d');
  m.prism([[-3.8,z-.84],[-3.3,z-1.5],[3.3,z-1.5],[3.8,z-.84],
    [3.8,z+.84],[3.3,z+1.5],[-3.3,z+1.5],[-3.8,z+.84]],
    -7.52,frame && !low ? -6.2 : seatY,'y','l');
  tag(rail,'radiatorMount');

  m.push(); m.t(0,0,z);
  m.mark('radiatorBody',0,-8.3,0);
  const body = m.prims.length;
  // Build open vents from real rails rather than painting stripes over one depth-sorted face.
  const inside = halfWidth-.86;
  for (const side of [-1,1])
    m.prism([[inside,-1.68],[halfWidth-.70,-1.68],[halfWidth,-.88],[halfWidth,.88],
      [halfWidth-.70,1.68],[inside,1.68]].map(([x,y])=>[side*x,y]),-9.60,-7.24,'y','m');
  m.box(-inside,-9.60,1.12,inside,-7.24,1.68,'m');
  m.box(-inside,-9.60,-1.68,inside,-7.24,-1.12,'m');
  for (const height of stage ? [-.74,.74] : [0]) {
    const depth = stage ? .36 : .76;
    const vent = m.box(-inside-.08,outletY,height-depth,inside+.08,-8.62,height+depth,'r');
    vent[2].signalColor=color;
    if (height >= 0)
      m.anchor('radiatorVent',0,outletY,0,0,-1,0,vent[2]);
  }
  if (stage) m.box(-inside,-9.62,-.2,inside,-8.4,.2,'d');
  tag(body,'radiatorBody');

  if (stage===2) for (const side of [-1,1]) {
    const id = side>0 ? 'radiatorDoorR' : 'radiatorDoorL';
    m.push(); m.t(side*5.17,outletY-.12,0); m.sc(side,1,1);
    m.mark(id,0,0,0);
    const door = m.prims.length;
    m.cyl(.47,.47,-1.26,1.26,8,'d');
    m.rz(open*1.04);
    m.prism([[-2.88,-.76],[-2.45,-1.28],[.27,-1.28],[.27,1.28],[-2.45,1.28],[-2.88,.76]],
      -.53,.34,'y','l');
    tag(door,id);
    m.pop();
  }
  m.pop();
}

function workshopSlowField(m,L,ly,ps,rank,frame,seatY) {
  const low=L.form>=2 && L.workshopFamily==='mirror';
  const z=low ? 19.35 : 24.08;
  const age=ps.t-L.slowFieldFiredAt;
  const flash=ps.static ? 0 : backFireFlash(ps.t,L.slowFieldFiredAt,.62);
  const open=flash>0 ? ease.outCubic(seg(age,0,.105))*(1-ease.inOutCubic(seg(age,.22,.62))) : 0;
  const color=mixHex(SLOW_FIELD_COLOR,'#f3e6ff',flash*.77);
  const half=rank===3 ? 2.72 : rank===4 ? 3.08 : 3.48;
  const rear=-9.35;
  const variant=moduleVariant('slowfield', L.parts.back.variant);
  function tag(from,id) {
    for (let i=from;i<m.prims.length;i++) m.prims[i].backPiece=id;
  }

  m.mark('back',0,rear,z);
  m.mark('slowFieldMount',0,-7.35,z);
  const mount=m.prims.length;
  // The crossmember sits below the weapon carrier. On an open torso the
  // guides start on its posts, leaving the rectangle in the middle open.
  if (frame && !low) for (const side of [-1,1])
    m.strut([side*ly.tw*.76,-5.12,23.94],[side*2.42,-7.16,z+.18],.62,.73,8,'d');
  // The mirror has its own diagonal stays, leaving the lower beam free.
  if (low && L.parts.core.rank>=3 && L.parts.core.branch==='D')
    m.strut([0,-5.35,25.15],[0,-6.74,z+.12],.88,.96,8,'d');
  m.box(-3.0,-7.66,z-1.18,3.0,frame && !low?-6.27:seatY,z+1.33,'d');
  tag(mount,'slowFieldMount');

  m.push(); m.t(0,0,z);
  m.mark('slowFieldCase',0,-8.42,0);
  const body=m.prims.length;
  m.prism([[-half,-.73],[-half+.48,-1.24],[half-.48,-1.24],[half,-.73],
    [half,.82],[half-.48,1.26],[-half+.48,1.26],[-half,.82]],-9.11,-7.23,'y','m');
  const lens=m.box(-half+.42,rear,-.65,half-.42,-8.83,.67,'r');
  lens[2].signalColor=mixHex('#302449',color,.27+.65*flash);
  if (flash>0 && rank>3) m.glow(lens[2],0,rear-.03,0,3.45+2.35*flash,color,flash*.92);
  if (rank>3) m.anchor('slowFieldEmitter',0,rear-.04,0,0,-1,0,lens[2]);
  tag(body,'slowFieldCase');

  if (rank===3) {
    const cover=m.prims.length;
    const slide=.35*open;
    // The guide extends with the plate. Its front end stays in the receiver.
    m.barrel(.71,.71,-9.89-slide,-8.91,8,'d');
    m.t(0,-slide,0);
    const panel=m.prism([[-3.34,.83],[-2.8,1.48],[2.8,1.48],[3.34,.83],
      [2.63,-1.25],[-2.63,-1.25]],-10.33,-9.61,'y','l');
    if (variant) {
      paintModuleRarity(m,panel.b,variant,[0,-10.33,.81],[1.68,0,0],[0,0,.25]);
      paintModuleRarity(m,panel.s[1],variant,[0,-9.97,1.48],[1.68,0,0],[0,.24,0]);
    }
    m.line(panel.b,-1.73,-10.35,.14,1.73,-10.35,.14,color,1.39,.57+.43*flash).signal=true;
    if (flash>0) m.glow(panel.b,0,-10.36,.14,3.15+flash*1.7,color,flash*.84);
    m.anchor('slowFieldEmitter',0,-10.35,.14,0,-1,0,panel.b);
    tag(cover,'slowFieldPlate');
  } else {
    for (const side of [-1,1]) {
      const id=side<0?'slowFieldLeafL':'slowFieldLeafR';
      const hinge=rank===4?3.65:4.28;
      const width=rank===4?2.48:3.34;
      const top=rank===4?1.32:1.72;
      const leaf=m.prims.length;
      m.push(); m.sc(side,1,1);
      m.box(half-.38,-9.23,-.66,hinge+.11,-7.96,.76,'d');
      m.t(hinge,-9.54,0);
      m.mark(id,0,0,0);
      m.cyl(.52,.52,-1.47,top+.06,8,'d');
      // The outer pins remain fixed as the inner edges turn away from the lens.
      m.rz(.06+(rank===4?.24:.90)*open);
      const plate=m.prism([[-width,-.80],[-width+.41,-1.23],[-.24,-1.23],
        [.25,-.73],[.25,top-.49],[-.19,top],[-width+.34,top]],-.56,.14,'y','l');
      if (variant && side > 0) {
        paintModuleRarity(m,plate.b,variant,[-width*.51,-.56,top-.48],[width*.31,0,0],[0,0,.24]);
        paintModuleRarity(m,plate.s[5],variant,[-width*.51,-.21,top],[width*.31,0,0],[0,.22,0]);
      }
      m.line(plate.b,-width+.47,-.58,.22,-.59,-.58,.22,color,1.2,.62+.38*flash).signal=true;
      m.pop();
      tag(leaf,id);
    }
  }
  m.pop();
}

function workshopDecoy(m,L,ly,ps,rank,frame,seatY) {
  const low=L.form>=2 && L.workshopFamily==='mirror';
  const z=low ? 19.35 : 24.02;
  const age=ps.t-L.decoyFiredAt;
  const flash=ps.static ? 0 : backFireFlash(ps.t,L.decoyFiredAt,.52);
  const open=flash>0 ? ease.outCubic(seg(age,0,.095)) * (1-ease.inOutCubic(seg(age,.17,.52))) : 0;
  const color=mixHex(DECOY_COLOR,'#fff1f8',.55*flash);
  const half=rank===3 ? 2.79 : rank===4 ? 3.55 : 3.88;
  const radius=rank===3 ? .96 : rank===4 ? 1.24 : 1.29;
  const slide=(rank===3 ? .36 : rank===4 ? .58 : .78)*open;
  function tag(start,id) {
    for (let i=start;i<m.prims.length;i++) m.prims[i].backPiece=id;
  }

  m.mark('back',0,-10.1,z);
  m.mark('decoyMount',0,-7.18,z);
  const mount=m.prims.length;
  if (frame && !low) for (const side of [-1,1])
    m.strut([side*ly.tw*.76,-5.12,23.94],[side*2.4,-7.16,z+.13],.62,.72,8,'d');
  if (low && L.parts.core.rank>=3 && L.parts.core.branch==='D')
    m.strut([0,-5.35,25.15],[0,-6.74,z+.12],.88,.96,8,'d');
  m.box(-2.76,-7.68,z-1.19,2.76,frame && !low?-6.26:seatY,z+.92,'d');
  tag(mount,'decoyMount');

  m.push(); m.t(0,0,z);
  m.mark('decoyCase',0,-8.24,0);
  const body=m.prims.length;
  // A shallow U-shaped cradle leaves the channel around the drum visible.
  m.box(-half,-9.82,-1.62,half,-7.27,-1.34,'d');
  m.box(-half,-8.12,-1.46,half,-7.24,1.12,'m');
  for (const side of [-1,1]) {
    const x=rank===3 ? 1.72 : 2.06;
    m.push(); m.sc(side,1,1);
    m.prism([[x-.32,-1.33],[half,-1.33],[half,.82],[half-.42,1.26],[x-.32,1.26]],
      rank===5?-9.42:-9.73,-7.58,'y','m');
    if (rank>=4) m.box(x-.44,-10.15,-1.17,x+.33,-8.06,rank===5?-.89:-.54,'l');
    m.pop();
  }
  tag(body,'decoyCase');

  const drum=m.prims.length;
  m.barrel(.49,.53,-9.36-slide,-7.82,8,'d');
  m.t(0,-slide,0);
  m.mark('decoyDrum',0,-9.47,0);
  m.barrel(radius,radius*.96,-10.06,-8.89,10,'m');
  const cap=m.barrel(radius*.87,radius,-10.36,-10.02,10,'l');
  cap.cap0.signalColor=mixHex('#49314c',color,.22+.58*flash);
  m.line(cap.cap0,-radius*.59,-10.38,0,radius*.59,-10.38,0,color,1.26,.67+.33*flash).signal=true;
  if (flash>0) m.glow(cap.cap0,0,-10.39,0,2.44+1.39*flash,color,flash*.72);
  m.anchor('decoyOutlet',0,-10.39,0,0,-1,0,cap.cap0);
  tag(drum,'decoyDrum');
  m.pop();

  if (rank===5) for (const side of [-1,1]) {
    const id=side<0?'decoyLeafL':'decoyLeafR';
    const leaf=m.prims.length;
    m.push(); m.t(side*2.69,-9.63,z+1.05);
    m.mark(id,0,0,0);
    m.push(); m.ry(Math.PI/2); m.cyl(.43,.43,-1.14,1.14,8,'d'); m.pop();
    // Short shutters tilt outward instead of widening the silhouette.
    m.rx(-.86*open);
    m.prism([[-.92,-.05],[-.92,-1.61],[-.66,-1.85],[.67,-1.85],[.92,-1.62],[.92,-.05]],
      -.52,.15,'y','l');
    const window=m.box(-.69,-.58,-1.53,.69,-.43,-.52,'r');
    window[2].signalColor=mixHex('#433049',color,.49+.37*flash);
    if (flash>0) m.glow(window[2],0,-.60,-1.03,2.35+flash,color,flash*.64);
    m.pop();
    tag(leaf,id);
  }
}

function workshopMineLayer(m,L,ly,ps,rank,frame,seatY) {
  const family=L.form>=2 ? L.workshopFamily : null;
  const low=family==='mirror';
  const high=family==='trapper' || family==='shuttle';
  const z=low ? 19.40 : family==='interceptor' ? 23.92 : high ? 23.49 : 22.64;
  const age=ps.t-L.mineLayerFiredAt;
  const flash=ps.static ? 0 : backFireFlash(ps.t,L.mineLayerFiredAt,.52);
  const open=flash>0 ? ease.outCubic(seg(age,0,.072)) * (1-ease.inOutCubic(seg(age,.145,.52))) : 0;
  const half=rank===3 ? 2.53 : rank===4 ? 1.71 : 2.23;
  const span=rank===4 ? 2.36 : 2.71;
  const selected=L.mineLayerSide || 0;
  function tag(start,id) {
    for (let i=start;i<m.prims.length;i++) m.prims[i].backPiece=id;
  }

  m.mark('back',0,-9.72,z);
  m.mark('mineLayerMount',0,-7.22,z);
  const mount=m.prims.length;
  if (frame && !low) for (const side of [-1,1])
    m.strut([side*ly.tw*.76,-5.13,23.92],[side*2.51,-7.08,z+.16],.58,.71,8,'d');
  // The Ballast's counterweight is movable. Take its load on the fixed spine.
  if (L.parts.core.rank>=3 && L.parts.core.branch==='D')
    m.strut([0,-5.31,25.30],[0,-6.99,z+.07],.76,.84,8,'d');
  const support=rank===3 ? 1.89 : span+half-.51;
  m.box(-support,-7.88,z-1.11,support,frame && !low?-6.31:seatY,z+.87,'d');
  tag(mount,'mineLayerMount');

  for (const side of rank===3 ? [0] : [-1,1]) {
    const suffix=side===0?'':side<0?'L':'R';
    const x=side*span;
    const armed=selected===0 || side===0 || side===selected;
    const swing=armed ? open : 0;
    const glint=armed ? flash : 0;
    const color=mixHex(MINE_LAYER_COLOR,'#fff2d1',glint*.67);
    const mouth=half-.58;
    m.push(); m.t(x,0,z);
    m.mark('mineLayerCase'+suffix,0,-8.39,0);
    const casing=m.prims.length;
    // Leave an actual rectangular opening between the upper lip and the two cheeks.
    m.box(-half,-9.45,.84,half,-7.43,1.34,'m');
    m.box(-half,-9.28,-1.41,half,-7.49,-1.02,'d');
    for (const edge of [-1,1]) {
      m.push(); m.sc(edge,1,1);
      m.prism([[mouth,-1.28],[half-.25,-1.28],[half,-.98],
        [half,1.02],[half-.26,1.31],[mouth,1.31]],-9.42,-7.38,'y','m');
      m.pop();
    }
    const throat=m.box(-mouth-.06,-8.88,-1.05,mouth+.06,-7.49,.91,'r');
    throat[2].signalColor=mixHex('#182334',color,.13+.75*glint);
    if (glint>0) m.glow(throat[2],0,-8.90,-.12,2.91+glint*1.66,color,glint*.82);
    m.mark('mineLayerDrop'+suffix,0,-9.64,-.39);
    m.anchor('mineLayerDrop'+suffix,0,-9.64,-.39,0,-.86,-.51,throat[2]);
    tag(casing,'mineLayerCase');

    const hatch=m.prims.length;
    m.push(); m.t(0,-9.53,-.89);
    m.mark('mineLayerHatch'+suffix,0,0,0);
    m.push(); m.ry(Math.PI/2);
    const hinge=m.cyl(.36,.36,-half+.09,half-.09,8,'d');
    hinge.cap0.tone=hinge.cap1.tone='l';
    m.pop();
    m.rx((rank===3?1.00:rank===4?1.09:1.18)*swing);
    const width=mouth-.08;
    const door=m.prism([[-width,.12],[-width,1.24],[-width+.26,1.49],
      [width-.26,1.49],[width,1.24],[width,.12]],-.33,.15,'y','l');
    door.b.signalColor=mixHex('#26394f',color,.26+.29*glint);
    door.t.signalColor=mixHex('#344b62',color,.35+.45*glint);
    m.line(door.b,-width*.74,-.344,1.17,width*.74,-.344,1.17,color,1.45,.60+.40*glint).signal=true;
    m.line(door.t,-width*.74,.167,1.13,width*.74,.167,1.13,color,1.45,.60+.40*glint).signal=true;
    m.pop();
    tag(hatch,'mineLayerHatch'+suffix);
    m.pop();
  }
  if (rank>3) m.mark('mineLayerDrop',0,-9.64,z-.39);
}

function workshopCryoField(m,L,ly,ps,rank,frame,seatY) {
  const family=L.form>=2 ? L.workshopFamily : null;
  const low=family==='mirror';
  const interceptor=family==='interceptor';
  // On the octagonal core, the cradle seats under the accumulator ring and beyond the brake.
  const accumulator=styleOf(L).core==='oct' && L.parts.core.rank>0 && L.parts.core.rank<3;
  const interceptorHeight=accumulator ? 24.70 : 25.46;
  const z=low ? 19.43 : interceptor ? interceptorHeight
    : family==='trapper' ? 24.70 : family==='shuttle' ? 25.04 : 23.03;
  const gap=interceptor ? (accumulator ? 2.91 : .90) : 0;
  const age=ps.t-L.cryoFieldFiredAt;
  const flash=ps.static ? 0 : backFireFlash(ps.t,L.cryoFieldFiredAt,.66);
  const open=flash>0 ? ease.outCubic(seg(age,0,.09)) * (1-ease.inOutCubic(seg(age,.22,.61))) : 0;
  const half=[1.82,2.60,3.21][rank-3];
  const color=mixHex(CRYO_FIELD_COLOR,'#e7fbff',.69*flash);
  const variant=moduleVariant('cryofield', L.parts.back.variant);
  function tag(from,id) {
    for (let i=from;i<m.prims.length;i++) m.prims[i].backPiece=id;
  }

  m.mark('back',0,-9.26-gap,z);
  m.mark('cryoFieldMount',0,-7.08-gap*.5,z);
  const mount=m.prims.length;
  // Carry the cassette from the rigid crossmember, including the open frame and ballast cores.
  if (frame && !low) for (const side of [-1,1])
    m.strut([side*ly.tw*.76,-5.13,23.92],[side*(half-.36),-7.06,z+.15],.54,.66,8,'d');
  if (L.parts.core.rank>=3 && L.parts.core.branch==='D')
    m.strut([0,-5.31,25.3],[0,-6.97,z+.08],.67,.80,8,'d');
  m.box(-half+.22,-7.83-gap,z-1.04,half-.22,frame && !low ? -6.31 : seatY,z+.78,'d');
  tag(mount,'cryoFieldMount');

  m.push(); m.t(0,-gap,z);
  m.mark('cryoFieldCase',0,-8.32,0);
  const body=m.prims.length;
  const casing=m.prism([[-half,-.60],[-half+.36,-1.10],[half-.36,-1.10],[half,-.60],
    [half,.77],[half-.42,1.22],[-half+.42,1.22],[-half,.77]],-9.28,-7.33,'y','m');
  // The flange and both side cheeks share the finish. The light strip and
  // working nozzles still indicate frost rather than module grade.
  if (variant) {
    paintModuleRarity(m,casing.s[5],variant,[0,-8.32,1.22],[half-.56,0,0],[0,.82,0]);
    paintModuleRarity(m,casing.b,variant,[0,-9.28,-.43],[half-.56,0,0],[0,0,.32]);
    for (const side of [-1,1]) paintModuleRarity(m,casing.s[side > 0 ? 3 : 7],variant,
      [side*half,-8.37,.11],[0,.67,0],[0,0,.40]);
  }
  const indicators=rank===5 ? [[-half+.43,-.52],[.52,half-.43]] : [[-half+.56,half-.56]];
  for (const [left,right] of indicators)
    m.line(casing.b,left,-9.30,.61,right,-9.30,.61,color,1.36,.64+.34*flash).signal=true;
  tag(body,'cryoFieldCase');

  const nozzles=rank===5 ? [[-1.47,1.12,'cryoFieldPort','cryoFieldNozzle'],[1.48,1.10,'cryoFieldAux','cryoFieldAux']]
    : [[0,rank===3?1.13:1.43,'cryoFieldPort','cryoFieldNozzle']];
  for (const [x,radius,port,id] of nozzles) {
    const start=m.prims.length;
    m.push(); m.t(x,-8.89,-.68); m.rx(-.54);
    m.mark(id,0,0,-.61);
    m.cyl(radius*.70,radius*.79,-.92,.42,8,'d');
    m.cyl(radius*.94,radius*.70,-1.60,-.91,8,'m');
    const rim=m.cyl(radius,radius*.94,-1.94,-1.55,8,'l');
    const mouth=m.cyl(radius*.65,radius*.67,-1.965,-1.94,8,'r');
    rim.cap0.signalColor=mixHex('#354c63',color,.16+.51*flash);
    mouth.cap0.signalColor=mixHex('#17283c',color,.25+.70*flash);
    const ring=m.ring(0,0,-1.978,radius*.76,'z',color,1.2,.63+.33*flash);
    ring.signal=true;
    if (flash>0) {
      const bloom=rank===5 ? 1.48+.68*flash : 1.68+1.20*flash;
      m.glow(mouth.cap0,0,0,-1.991,bloom,color,flash*.81);
    }
    m.mark(port,0,0,-1.99);
    m.anchor(port,0,0,-1.99,0,0,-1,mouth.cap0);
    m.pop();
    tag(start,id);
  }

  if (rank>3) for (const side of [-1,1]) {
    const id=side<0?'cryoFieldSkirtL':'cryoFieldSkirtR';
    const skirt=m.prims.length;
    m.push(); m.sc(side,1,1); m.t(half-.31,-9.46,-.69);
    m.mark(id,0,0,0);
    m.box(-.47,-.19,-.31,.08,.83,.32,'d');
    m.push(); m.rx(Math.PI/2);
    m.cyl(.36,.36,-.38,.41,8,'l');
    m.pop();
    // Hinge axes stay at the cradle while the two skirt cheeks tilt outwards.
    m.ry(-.64*open);
    const panel=m.prism([[.07,.14],[.56,.17],[1.01,-.37],[.83,-1.57],[.53,-1.82],
      [.12,-1.63]],-.31,.23,'y','l');
    panel.b.signalColor=mixHex('#3b536a',color,.19+.37*flash);
    m.line(panel.b,.36,-.326,-1.51,.73,-.326,-1.24,color,1.15,.62+.36*flash).signal=true;
    m.pop();
    tag(skirt,id);
  }
  m.pop();
}

function workshopBack(m,L,ly,ps) {
  const {rank,branch}=L.parts.back;
  const frame=L.parts.core.rank>=3 && L.parts.core.branch==='C';
  const seatY=L.parts.core.rank<3 && styleOf(L).core==='slim' ? -4.40 : -5.05;
  if(rank<3 || !WORKSHOP_UPPER_CATALOG.back[branch]) {
    // The utility pack uses the rail opposite the reserved rear weapon carrier.
    const armed=(ps.mounts||[]).filter(w=>!w.hidden);
    const side=armed.some(w=>w.slot==='shR') && !armed.some(w=>w.slot==='shL') ? 1 : -1;
    const rail=side*(frame?ly.tw*.48:7.25);
    m.mark('packSocket',rail,seatY,25);
    m.push();m.t(rail,0,0);
    if(frame) m.sc(0.54,1,1);
    // Scale the early pack about its mounting face, keeping the back of the torso flush.
    m.t(0,seatY,24.25);m.sc(.71,.72,.80);m.t(0,2.9,-27);
    workshopBaseBack(m,L,Math.min(rank,2),ps);
    m.pop();
    return;
  }

  if (branch==='F') {
    workshopRadiator(m,L,ly,ps,rank,frame,seatY);
    return;
  }
  if (branch==='G') {
    workshopSlowField(m,L,ly,ps,rank,frame,seatY);
    return;
  }
  if (branch==='H') {
    workshopDecoy(m,L,ly,ps,rank,frame,seatY);
    return;
  }
  if (branch==='I') {
    workshopMineLayer(m,L,ly,ps,rank,frame,seatY);
    return;
  }
  if (branch==='J') {
    workshopCryoField(m,L,ly,ps,rank,frame,seatY);
    return;
  }
  m.mark('back',0,branch==='C' ? seatY-5.50 : -18,28);
  if(branch==='A') {
    buildPulseBanks3(m,L,ps,rank);
  } else if(branch==='B') {
    buildHalo3(m,L,ps,rank);
  } else if(branch==='C') {
    buildManeuverRepulsors3(m,L,ly,ps,rank,seatY);
  }
}
