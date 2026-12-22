import re,glob,yaml,os,collections,sys
R='/tmp/rA/'; O='/home/claude/ragnarok-ptbr/overlay/'
byname={}; names={}
for f in glob.glob(R+'db/re/item_db_*.yml')+[O+'db/import/item_db.yml']:
    try: d=yaml.safe_load(open(f,encoding='utf8',errors='ignore'))
    except Exception as e: print('yaml',f,e); continue
    for m in (d or {}).get('Body',[]) or []:
        if 'Id' in m:
            names[m['Id']]=m.get('Name',m.get('AegisName','?'))
            if 'AegisName' in m: byname[m['AegisName'].lower()]=m['Id']
def rid(x):
    x=str(x).strip()
    if x.lstrip('-').isdigit(): return int(x)
    return byname.get(x.lower())
client=set()
for f in ['/mnt/user-data/uploads/RO_PreRenewal/3_Client/System/LuaFiles514/itemInfo.lua','/mnt/user-data/uploads/RO_PreRenewal/3_Client/System/itemInfo_EN.lua']:
    for m in re.finditer(rb'^\s*\[(\d+)\]\s*=\s*\{',open(f,'rb').read(),re.M): client.add(int(m.group(1)))
print('client ids',len(client),'db ids',len(names))
found=collections.defaultdict(set)   # id -> set(files)
def add(i,f):
    if i is not None: found[i].add(f)
files=[f for f in glob.glob(R+'npc/**/*.txt',recursive=True) if '/pre-re/' not in f]+glob.glob(O+'npc/**/*.txt',recursive=True)
shoprx=re.compile(r'\t(?:shop|cashshop|pointshop|itemshop|marketshop)\t[^\t]*\t[^,]*,(.*)$')
for f in files:
    for l in open(f,encoding='latin1',errors='ignore'):
        m=shoprx.search(l.rstrip('\n'))
        if m:
            for part in m.group(1).split(','):
                it=part.split(':')[0]
                add(rid(it),f.replace(R,'').replace(O,'overlay/'))
        # npcshopitem / sellitem
        for m2 in re.finditer(r'(?:sellitem|npcshopitem)\s+"?[^,"]*"?\s*,\s*([^,;:]+)',l):
            pass
for f in glob.glob(R+'npc/**/barters*.yml',recursive=True)+glob.glob(R+'npc/**/barters/*.yml',recursive=True)+[R+'npc/barters.yml']:
    if not os.path.exists(f): continue
    txt=open(f,encoding='utf8',errors='ignore').read()
    for m in re.finditer(r'^\s*-?\s*(?:Item|Material|Currency):\s*(\S+)',txt,re.M): add(rid(m.group(1)),f.replace(R,''))
for f in [R+'db/re/item_cash.yml',O+'db/import/item_cash.yml']:
    if os.path.exists(f):
        for m in re.finditer(r'Item:\s*(\S+)',open(f).read()): add(rid(m.group(1)),f.replace(R,'').replace(O,'overlay/'))
miss={i:fs for i,fs in found.items() if i not in client}
print('itens em lojas:',len(found),' sem cadastro no cliente:',len(miss))
by=collections.defaultdict(list)
for i,fs in sorted(miss.items()):
    for f in fs: by[f].append(i)
for f,ids in sorted(by.items(),key=lambda x:-len(x[1])): print(len(ids),f,[(i,names.get(i)) for i in ids[:6]])
import json; json.dump({str(i):[names.get(i),sorted(fs)] for i,fs in miss.items()},open('/tmp/miss.json','w'),ensure_ascii=False)
