#!/usr/bin/env python3
"""Per run: which share of each markdown/doc file's distinct long lines appeared in a tool result (so: was read, not only named)."""
import json, glob, os, subprocess, collections, sys
R=sys.argv[1] # the ROOT of the runs
def files(c):
    g=['git','-c','safe.directory=*','--git-dir=%s/%s.git'%(R,c)]
    names=subprocess.check_output(g+['ls-tree','-r','--name-only','HEAD'],text=True).split('\n')
    keep=[n for n in names if n.endswith('.md') or n=='tests/claims.txt']
    return {n:subprocess.check_output(g+['show','HEAD:'+n],text=True,errors='replace') for n in keep}
F={c:files(c) for c in 'ABC'}
rows={}
for r in sorted(glob.glob(R+'/runs/*')):
    m=dict(l.strip().split('=',1) for l in open(r+'/meta'))
    seen=[]
    for l in open(r+'/transcript.jsonl'):
        e=json.loads(l)
        if e['type']!='user' or isinstance(e['message']['content'],str): continue
        for c in e['message']['content']:
            if c.get('type')=='tool_result':
                x=c['content']; seen.append(x if isinstance(x,str) else '\n'.join(b.get('text','') for b in x if isinstance(b,dict)))
    s='\n'.join(seen)
    cnt=collections.Counter(l.strip()[:110] for f in F[m['cond']].values() for l in set(f.split('\n')))
    d={}
    for n,t in F[m['cond']].items():
        ls=[l.strip()[:110] for l in t.split('\n')]; ls=[l for l in dict.fromkeys(ls) if len(l)>=30 and cnt[l]==1]
        if not ls: continue
        k=sum(l in s for l in ls)
        if k: d[n]=(k,len(ls))
    rows[os.path.basename(r)]=(m,d)
for i,(m,d) in sorted(rows.items(),key=lambda x:(x[1][0]['task'],x[1][0]['cond'],x[1][0]['rep'])):
    print('t%s %s%s %s '%(m['task'],m['cond'],m['rep'],i),', '.join('%s %d%%(%d/%d)'%(n,100*k/t,k,t) for n,(k,t) in sorted(d.items(),key=lambda x:-x[1][0]/x[1][1])))
ever=collections.defaultdict(set)
for i,(m,d) in rows.items():
    for n in d: ever[n].add(i)
print('\nNEVER SHOWN (any run that had it):')
for n in sorted(set().union(*F.values())):
    if n not in ever: print('  ',n,'in',''.join(c for c in 'ABC' if n in F[c]),len(next(F[c][n] for c in 'ABC' if n in F[c]).encode()),'B')
