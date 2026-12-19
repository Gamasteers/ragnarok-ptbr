#!/usr/bin/env python3
"""Translation memory workflow.
  tm.py new <file> [<file>...]      -> lists strings not yet in TM (global numbering), saves pending.json
  tm.py add <arr.json>              -> adds translations for pending list to TM
  tm.py build <file> [...]          -> injects TM into overlay for files
"""
import sys,json,os
sys.path.insert(0,os.path.dirname(__file__)); import npcstr
N='/home/claude/br/new/'; OUT='/home/claude/ragnarok-ptbr/overlay/'
TMF='/home/claude/ptbr/tm.json'; PEND='/home/claude/ptbr/pending.json'
tm=json.load(open(TMF,encoding='utf-8')) if os.path.exists(TMF) else {}
def strs(f):
    s=[];seen=set()
    for l in open(N+f,encoding='latin-1').read().split('\n'):
        for _,_,t in npcstr.scan(l):
            if t not in seen: seen.add(t);s.append(t)
    return s
def key(t): return t.strip(' ')
cmd=sys.argv[1]
if cmd=='new':
    pend=[];seen=set()
    for f in sys.argv[2:]:
        for t in strs(f):
            k=key(t)
            if k and k not in tm and k not in seen: seen.add(k);pend.append(k)
    json.dump(pend,open(PEND,'w',encoding='utf-8'),ensure_ascii=False)
    for i,t in enumerate(pend): print(i,t)
    print('#',len(pend),'new')
elif cmd=='add':
    pend=json.load(open(PEND,encoding='utf-8')); arr=json.load(open(sys.argv[2],encoding='utf-8'))
    assert len(arr)==len(pend),(len(arr),len(pend))
    for a,b in zip(pend,arr):
        b=b.strip(' ')
        b.encode('latin-1')
        tm[a]=b
    json.dump(tm,open(TMF,'w',encoding='utf-8'),ensure_ascii=False,indent=0); print('tm',len(tm))
elif cmd=='build':
    for f in sys.argv[2:]:
        m={}
        for t in strs(f):
            k=key(t)
            if k in tm:
                la=len(t)-len(t.lstrip(' ')); ta=len(t)-len(t.rstrip(' '))
                m[t]=' '*la+tm[k]+' '*ta
        os.makedirs(os.path.dirname(OUT+f),exist_ok=True)
        tmp='/tmp/_m.json'; json.dump(m,open(tmp,'w',encoding='utf-8'),ensure_ascii=False)
        print(f,end=' '); npcstr.inject(N+f,tmp,OUT+f)
