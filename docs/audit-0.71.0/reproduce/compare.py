from pathlib import Path
import re, json, os, collections
ios=Path(os.environ['G'])/'ios'
art=ios/'IskraIOS/Assets.xcassets'
variants=re.findall('id: "([a-zA-Z0-9-]+)", rarity:',(ios/'Sources/IskraCore/ArmoryCatalog.swift').read_text())
models={x.name.removesuffix('.dataset'):x/'LiveMixedHeroMesh.json' for x in art.glob('LiveMixedHeroMesh-*.dataset')}
def geometry(m):
    return [([m['idle']['vertices'][i] for i in f['indices']],m['materials'][f['material']]) for f in m['faces']]
out=collections.Counter()
for name,place in models.items():
    if not name.startswith(('LiveMixedHeroMesh-tool-','LiveMixedHeroMesh-mount-')):continue
    for v in variants:
        if not name.endswith('-'+v):continue
        parent=name.removesuffix('-'+v)
        if parent not in models:continue
        p=json.loads(place.read_text())['model']
        q=json.loads(models[parent].read_text())['model']
        out['all']+=1
        if geometry(p)==geometry(q):out['idle']+=1
        if p==q:out['model']+=1
print(out)
