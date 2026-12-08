#!/usr/bin/env python3
"""Exact T0 (first API call input tokens) per harness subagent, split by part of the request.
Split is by characters at the request's own chars/token ratio (estimate); T0 itself is exact."""
import argparse, json, glob, os, re, collections, datetime
HERE = os.path.dirname(os.path.abspath(__file__))
ap = argparse.ArgumentParser(description='Exact T0 per harness subagent, split by part of the request.')
ap.add_argument('--since', default=(datetime.date.today() - datetime.timedelta(days=30)).isoformat(), help='YYYY-MM-DD (default: 30 days ago)')
ap.add_argument('--root', default='~/.claude/projects', help='transcript root (default: ~/.claude/projects)')
ap.add_argument('--agents', default=os.path.join(HERE, '..', 'core', 'agents'), help='dir of harness agent files (default: core/agents beside the script)')
args = ap.parse_args()
ROOT = os.path.expanduser(args.root)
HARNESS = set(os.path.basename(p)[:-3] for p in glob.glob(os.path.join(os.path.expanduser(args.agents), '*.md')))
SINCE = args.since
HOME = os.path.expanduser('~')

def cls(p):
    if p.startswith(HOME + '/.claude/projects/') and p.endswith('MEMORY.md'): return 'memory index'
    if p.startswith(HOME + '/.claude/'): return 'user CLAUDE.md'
    if '/.claude/rules/packs/' in p: return 'pack rules'
    if '/.claude/rules/project/' in p: return 'project rules'
    if '/.claude/rules/' in p: return 'core rules (cls1)'
    if p.endswith('/.claude/CLAUDE.md'): return 'harness CLAUDE.md'
    return 'repo CLAUDE.md'

def split_instr(txt, parts, files):
    hs = list(re.finditer(r'Contents of (\S+?)(?: \([^)]*\))?:\n', txt))
    parts['reminder boilerplate'] += hs[0].start() if hs else len(txt)
    for i, h in enumerate(hs):
        end = hs[i+1].start() if i+1 < len(hs) else len(txt)
        parts[cls(h.group(1))] += end - h.start(); files.append((h.group(1), end - h.start()))

def split_sys(txt, parts):
    marks = [('skill listing', r'The following skills are available'), ('agent types list', r'Available agent types'),
             ('MCP server instructions', r'# MCP Server Instructions'), ('deferred tool list', r'deferred tools are now available')]
    pos = sorted([(m.start(), name) for name, rx in marks for m in [re.search(rx, txt)] if m])
    cur, curname = 0, 'environment/platform'
    for p, name in pos:
        parts[curname] += p - cur; cur, curname = p, name
    parts[curname] += len(txt) - cur

def analyse(jp):
    blobs, shapes, req, first, parts, files = {}, {}, None, None, collections.Counter(), []
    reads, later, pending, seen = [], [], {}, False
    for line in open(jp):
        try: d = json.loads(line)
        except Exception: continue
        t = d.get('type')
        if t == 'api-request-shape': shapes.setdefault(d['shapeHash'], d['shape'])
        elif t == 'api-request-blob': blobs[d['hash']] = d['message']
        elif t == 'api-request' and req is None: req = d
        elif t == 'assistant':
            m = d.get('message', {}); u = m.get('usage')
            if u and first is None: first = u.get('input_tokens',0)+u.get('cache_creation_input_tokens',0)+u.get('cache_read_input_tokens',0)
            seen = True
            for x in m.get('content') or []:
                if isinstance(x, dict) and x.get('type') == 'tool_use' and x.get('name') == 'Read':
                    fp = (x.get('input') or {}).get('file_path','')
                    if '/guides/' in fp or '/templates/' in fp: pending[x['id']] = fp
        elif t == 'user' and seen:
            c = d.get('message', {}).get('content')
            for x in c if isinstance(c, list) else []:
                if isinstance(x, dict) and x.get('type') == 'tool_result' and x.get('tool_use_id') in pending:
                    b = x.get('content'); n = len(b) if isinstance(b, str) else sum(len(y.get('text','')) for y in b or [] if isinstance(y, dict))
                    reads.append((pending.pop(x['tool_use_id']), n))
        elif t == 'attachment' and seen and (d.get('attachment') or {}).get('type') in ('instructions','nested_memory'):
            for f in d['attachment'].get('files', []): later.append((f.get('path',''), len(f.get('content',''))))
    if not (req and first and req['shapeHash'] in shapes): return None
    sh = shapes[req['shapeHash']]
    for i, s in enumerate(sh.get('system', [])):
        parts['agent body (system prompt)' if len(s['text']) > 200 else 'sdk preamble'] += len(s['text'])
    parts['tool schemas'] += len(json.dumps(sh.get('tools', [])))
    for h in req['tail']:
        m = blobs.get(h)
        if not m: continue
        for b in m['content']:
            txt = b.get('text', '') if isinstance(b, dict) else ''
            if m['role'] == 'system': split_sys(txt, parts)
            elif 'Contents of ' in txt[:2000] and txt.startswith('<system-reminder>'): split_instr(txt, parts, files)
            elif not txt.startswith('<system-reminder>'): parts['dispatch prompt'] += len(txt)
            else: parts['other reminders'] += len(txt)
    tot = sum(parts.values())
    return dict(T0=first, ratio=tot/first, parts=dict(parts), files=files, reads=reads, later=later)

rows = collections.defaultdict(list)
for mp in glob.glob(f'{ROOT}/*/*/subagents/*.meta.json'):
    try: meta = json.load(open(mp))
    except Exception: continue
    if meta.get('agentType') not in HARNESS: continue
    jp = mp[:-10] + '.jsonl'
    if not os.path.exists(jp): continue
    ts = ''
    for line in open(jp):
        m = re.search(r'"timestamp":"([^"]+)"', line)
        if m: ts = m.group(1); break
    if ts[:10] < SINCE: continue
    r = analyse(jp)
    if r: r.update(ts=ts); rows[meta['agentType']].append(r)
CATS = ['agent body (system prompt)','tool schemas','skill listing','agent types list','MCP server instructions','deferred tool list','environment/platform',
        'user CLAUDE.md','memory index','repo CLAUDE.md','harness CLAUDE.md','core rules (cls1)','pack rules','project rules','reminder boilerplate','dispatch prompt','other reminders']
SH = ['body','tools','skills','agtypes','mcp','deferred','env','userMD','memory','repoMD','harnMD','core','packs','projR','boiler','prompt','misc']
print(f'since {SINCE}. T0 = exact first-call input tokens (median run). Columns = k tokens, apportioned by chars at that request\'s ratio.')
print(f"{'agent':21}{'n':>3}{'T0':>6} |" + ''.join(f'{s:>7}' for s in SH) + f" |{'guides':>7}{'cls3':>6} c/t")
allr = []
for a in sorted(rows, key=lambda a: -sorted(r['T0'] for r in rows[a])[len(rows[a])//2]):
    vs = sorted(rows[a], key=lambda r: r['T0']); r = vs[len(vs)//2]; allr.append((a, r))
    k = lambda c: c / r['ratio'] / 1000
    print(f"{a:21}{len(vs):3}{r['T0']/1000:6.1f} |" + ''.join(f"{k(r['parts'].get(c,0)):7.1f}" for c in CATS)
          + f" |{k(sum(n for _,n in r['reads'])):7.1f}{k(sum(n for _,n in r['later'])):6.1f} {r['ratio']:.2f}")
