import sys,json
sys.path.insert(0,'/home/claude/ptbr/tools'); import npcstr
N='/home/claude/br/new/'
f=sys.argv[1]; s=[];seen=set()
for l in open(N+f,encoding='latin-1').read().split('\n'):
  for _,_,t in npcstr.scan(l):
    if t not in seen: seen.add(t);s.append(t)
lo=int(sys.argv[2]) if len(sys.argv)>2 else 0; hi=int(sys.argv[3]) if len(sys.argv)>3 else len(s)
for i in range(lo,min(hi,len(s))): print(i, s[i])
