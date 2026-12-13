from pathlib import Path
import numpy as np
from PIL import Image
import os,json,itertools
a=Path(os.environ['G'])/'ios/IskraIOS/Assets.xcassets'
parts='blaster drones arc missiles flamer mines gravity cryo rail saw nanites shock magnet trigon beltgun cannon grenadeLauncher deflector'.split()
names='Импульсный бластер|Орбитальные дроны|Дуговой разрядник|Ракетный рой|Огнемёт|Сейсмомины|Гравитон|Криолуч|Рельсотрон|Пила-диск|Нанорой|Ударная волна|Электромагнит|Лазерный треугольник|Ленточный пулемёт|Осадная пушка|Гранатомёт|Заслон'.split('|')
def files(part):return sorted((v for v in a.glob('armory-icon-'+part+'-*.imageset/*.png') if 'edition' not in v.name),key=lambda p:p.stem)
def mask(path):
    img=Image.open(path).convert('RGBA')
    arr=np.array(img)[:,:,3]
    assert arr.shape[0]==arr.shape[1],arr.shape
    return arr>=128
def iou(m,n):return (m&n).sum()/(m|n).sum()
if __name__=='__main__':
    entries={p:[mask(x) for x in files(p)] for p in parts}
    print('shape',entries['arc'][0].shape)
    for k,v in entries.items():
        print(k,'1:2 2:3 3:A A:B',*[round(iou(a,b),3) for a,b in zip(v,v[1:])])
    print('different families')
    out=sorted([(round(iou(v[i],w[i]),3),p,q,i+1) for (p,v),(q,w) in itertools.combinations(entries.items(),2) for i in range(min(len(v),len(w)))],reverse=True)
    print(out[:14])
