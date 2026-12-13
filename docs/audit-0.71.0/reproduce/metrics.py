from collections import Counter
import json,statistics as st,os
def load(a):return json.load(open(a+'.json'))['runs']
def summarize(r):
    print(len(r),Counter(x['outcome'] for x in r),'level',min(x['finalLevel'] for x in r),st.median(x['finalLevel'] for x in r),max(x['finalLevel'] for x in r))
    for k in ['endedAt','firstBreak','firstUpgradeAt','firstBranchAt','goalReachedAt','firstEvolutionAt','finalHealthRatio']:
        v=[x[k] for x in r if k in x];print(k,len(v),[round(i,2) for i in [min(v),st.median(v),max(v)]] if v else '-')
    print('seen family',Counter(x.get('family') for x in r), 'lowHp runs',sum(min(s['healthRatio'] for s in x['samples'])<0.25 for x in r),'links',Counter(len(x['links']) for x in r), Counter(s for x in r for s in x['links']))
    print('same weapon sets',len(set(tuple(sorted(w.split(':')[0] for w in x['weapons'])) for x in r)),Counter(len(x['weapons']) for x in r))
    print('branch sets',Counter(tuple(sorted(w.rsplit(':',1)[0] for w in x['branches'])) for x in r).most_common(10))
    print('history',Counter(tuple(x['killedIDs']) for x in r))
    print('time, stock, mixed',sum(len(x['samples']) for x in r),sum(x['stock'] for x in r),sum(x['mixed'] for x in r))
    print('editions',Counter(e['rarity'] for x in r for e in x['editions'] if e['installed']),sum(any(e['installed'] for e in x['editions']) for x in r))
    for p in set(x['prototype'] for x in r):
        q=[x for x in r if x['prototype']==p]
        print(p,q[0].get('goal'),sum('goalReachedAt'in x for x in q),sum('firstEvolutionAt' in x for x in q),st.median(x['finalLevel'] for x in q),sum(bool(x['links']) for x in q),st.median(x['endedAt'] for x in q))
if __name__=='__main__':
    for a in ('quick','camp','targeted','frames'):
        if not os.path.getsize(a+'.json'):continue
        print(a);summarize(load(a))
