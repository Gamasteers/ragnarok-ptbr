import sys,json,os
sys.path.insert(0,'/home/claude/ptbr/tools'); import npcstr
N='/home/claude/br/new/'; OUT='/home/claude/ragnarok-ptbr/overlay/'; TR='/home/claude/ptbr/tr/'
f=sys.argv[1]; arr=json.load(open(sys.argv[2],encoding='utf-8'))
s=[];seen=set()
for l in open(N+f,encoding='latin-1').read().split('\n'):
  for _,_,t in npcstr.scan(l):
    if t not in seen: seen.add(t);s.append(t)
assert len(arr)==len(s),(len(arr),len(s))
m={}
for a,b in zip(s,arr):
  # keep leading/trailing spaces of original
  la=len(a)-len(a.lstrip(' ')); ta=len(a)-len(a.rstrip(' '))
  b=b.strip(' ')
  m[a]=' '*la+b+' '*ta if b else a
os.makedirs(os.path.dirname(TR+f),exist_ok=True); json.dump(m,open(TR+f+'.json','w',encoding='utf-8'),ensure_ascii=False,indent=0)
os.makedirs(os.path.dirname(OUT+f),exist_ok=True)
src=N+f
npcstr.inject(src,TR+f+'.json',OUT+f)
