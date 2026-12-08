import json,glob,os,re,collections,statistics
R=os.path.expanduser('~/.claude/projects')
HARNESS=set(os.path.basename(p)[:-3] for p in glob.glob(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'core', 'agents', '*.md')))
runs=[]
for mp in glob.glob(f'{R}/*/*/subagents/*.meta.json'):
    try: meta=json.load(open(mp))
    except: continue
    a=meta.get('agentType'); jp=mp[:-10]+'.jsonl'
    if not os.path.exists(jp): continue
    r=dict(agent=a, harness=a in HARNESS, jp=jp, nested=[], first=None, ts=None, cr=0, cc=0, shape=None, prompt_chars=0, total_chars=0)
    blobs={}; shapes={}; req=None
    for l in open(jp):
        try:d=json.loads(l)
        except: continue
        t=d.get('type')
        if r['ts'] is None and d.get('timestamp'): r['ts']=d['timestamp']
        if t=='attachment' and (d.get('attachment') or {}).get('type')=='nested_memory':
            at=d['attachment']; c=at.get('content'); 
            n=len(c.get('content','')) if isinstance(c,dict) else len(str(c))
            r['nested'].append((at.get('path',''),n))
        elif t=='api-request-shape': shapes.setdefault(d['shapeHash'],d['shape'])
        elif t=='api-request-blob': blobs[d['hash']]=d['message']
        elif t=='api-request' and req is None: req=d
        elif t=='assistant' and r['first'] is None:
            u=d['message'].get('usage')
            if u:
                r['cr']=u.get('cache_read_input_tokens',0); r['cc']=u.get('cache_creation_input_tokens',0)
                r['first']=u.get('input_tokens',0)+r['cr']+r['cc']
    if req and req['shapeHash'] in shapes and r['first']:
        sh=shapes[req['shapeHash']]
        r['tools_chars']=len(json.dumps(sh.get('tools',[]))); r['sys_chars']=sum(len(s['text']) for s in sh.get('system',[]))
        md=0; pc=0
        for h in req['tail']:
            m=blobs.get(h)
            for b in (m or {}).get('content',[]):
                tx=b.get('text','') if isinstance(b,dict) else ''
                md+=len(tx)
                if m['role']=='user' and not tx.startswith('<system-reminder>'): pc+=len(tx)
        r['md_chars']=md+r['sys_chars']; r['prompt_chars']=pc; r['sysblock']=sh.get('system',[{}])[-1].get('text','')[:200]
        r['msg0']=blobs.get(req['tail'][0],{}).get('content',[{}])[0].get('text','')[:50000] if req['tail'] else ''
    runs.append(r)
json.dump([{k:v for k,v in r.items() if k!='msg0'} for r in runs],open('runs.json','w'))

print('== A. class-3 (path-scoped) rule loads, harness agents')
agg=collections.defaultdict(lambda:[0,0,collections.Counter(),0])
for r in runs:
    if not r['harness']: continue
    g=agg[r['agent']]; g[0]+=1
    if r['nested']: g[1]+=1
    for p,n in r['nested']: g[2][p.split('/.claude/')[-1]]+=1; g[3]+=n
for a,(n,k,c,chars) in sorted(agg.items(), key=lambda x:-x[1][0]):
    if k: print(f'{a:22} {k}/{n} runs; avg {chars/max(k,1)/1000:.1f}k chars per loading run; {dict(c.most_common(5))}')
    else: print(f'{a:22} 0/{n}')

print('\n== B. chars/token calibration (least squares T0 = tools/rt + md/rm + c)')
import itertools
X=[(r['tools_chars'],r['md_chars'],r['first']) for r in runs if r.get('tools_chars')]
# solve 3-param linear regression via normal equations
def solve(rows):
    import math
    n=len(rows); A=[[t,m,1] for t,m,_ in rows]; y=[f for *_,f in rows]
    AtA=[[sum(A[k][i]*A[k][j] for k in range(n)) for j in range(3)] for i in range(3)]
    Aty=[sum(A[k][i]*y[k] for k in range(n)) for i in range(3)]
    # gaussian elimination
    M=[AtA[i]+[Aty[i]] for i in range(3)]
    for i in range(3):
        p=max(range(i,3),key=lambda r:abs(M[r][i])); M[i],M[p]=M[p],M[i]
        for r2 in range(3):
            if r2!=i:
                f=M[r2][i]/M[i][i]; M[r2]=[a-f*b for a,b in zip(M[r2],M[i])]
    return [M[i][3]/M[i][i] for i in range(3)]
bt,bm,c=solve(X)
res=[f-(bt*t+bm*m+c) for t,m,f in X]
print(f'n={len(X)}  tools: {1/bt:.2f} chars/token  markdown/text: {1/bm:.2f} chars/token  intercept {c:.0f} tokens  residual sd {statistics.pstdev(res):.0f}')

print('\n== C. cache on first call')
for a in ['adversarial-reviewer','research-critic','web-reader','runner','coder']:
    rs=sorted([r for r in runs if r['agent']==a and r['first']],key=lambda r:r['ts'])
    if not rs: continue
    read_frac=statistics.mean(r['cr']/r['first'] for r in rs)
    print(f'{a:22} n={len(rs)} mean cache_read share of T0: {read_frac*100:.0f}%; max {max(r["cr"] for r in rs)}')
