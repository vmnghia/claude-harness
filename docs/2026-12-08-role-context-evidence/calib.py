import json,glob,os,re,statistics
ROOT=os.path.expanduser('~/.claude/projects')
ratios=[]
for jp in glob.glob(f'{ROOT}/*/*/subagents/agent-*.jsonl'):
    calls=[]  # sequence of (usage_total, output_tokens, assistant msg id)
    seq=[]
    for l in open(jp):
        try:d=json.loads(l)
        except: continue
        if d.get('type')=='assistant':
            m=d['message'];u=m.get('usage') or {}
            tot=u.get('input_tokens',0)+u.get('cache_creation_input_tokens',0)+u.get('cache_read_input_tokens',0)
            seq.append(('A',m.get('id'),tot,u.get('output_tokens',0),m.get('content') or []))
        elif d.get('type')=='user':
            c=d['message'].get('content')
            if isinstance(c,list): seq.append(('U',None,0,0,c))
    # merge assistant entries with same id (streamed blocks)
    i=0
    while i<len(seq):
        if seq[i][0]=='A':
            j=i; blocks=[]; 
            while j<len(seq) and seq[j][0]=='A' and seq[j][1]==seq[i][1]: blocks+=seq[j][4]; j+=1
            res=[];k=j
            while k<len(seq) and seq[k][0]=='U': res+=seq[k][4]; k+=1
            if k<len(seq) and seq[k][0]=='A':
                reads=[b for b in blocks if isinstance(b,dict) and b.get('type')=='tool_use']
                if len(reads)==1 and reads[0].get('name')=='Read' and '/guides/' in reads[0]['input'].get('file_path',''):
                    rs=[r for r in res if isinstance(r,dict) and r.get('type')=='tool_result']
                    if len(rs)==1 and isinstance(rs[0].get('content'),str):
                        n=len(rs[0]['content']); dt=seq[k][2]-seq[i][2]-seq[i][3]
                        if dt>500: ratios.append(n/dt)
            i=k
        else: i+=1
print(len(ratios), 'median chars/token for guide reads:', round(statistics.median(ratios),2) if ratios else None, 'p10/p90', [round(x,2) for x in statistics.quantiles(ratios,n=10)[::8]] if len(ratios)>10 else '')
