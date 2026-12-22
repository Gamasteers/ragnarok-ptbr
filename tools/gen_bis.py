#!/usr/bin/env python3
"""Gera openkore/humano/humano_bis.txt: equipamentos que dropam de monstros comuns (sem chefe) em mapas de caca seguros.
Formato: id<TAB>chance mobid nivel mapa quantidade;..."""
import re,yaml,sys
H='/home/claude/ragnarok-ptbr/openkore/humano/'
boss=set()
for m in yaml.safe_load(open('/tmp/rA/db/re/mob_db.yml'))['Body']:
    if m.get('Class') in ('Boss','Guardian') or any(k in (m.get('Modes') or {}) for k in ('Mvp',)): boss.add(m['Id'])
MAP=re.compile(r'^(prt_fild|moc_fild|pay_fild|gef_fild|cmd_fild|mjolnir_|pay_dun|gef_dun|iz_dun|orcsdun|moc_pryd|prt_sewb|tur_dun|ayo_dun|lou_dun|gl_|mag_dun|ein_dun|um_fild|yuno_fild|ra_fild|spl_fild|man_fild|schg_dun|alde_dun|abyss|ama_dun|xmas_dun|thor_v|odin_tem|beach_dun|treasure)')
gear={}
for l in open(H+'humano_gear.txt'):
    if l[0]=='#': continue
    p=l.split()
    if len(p)>=9 and 'acc' not in p[1].split(',') and 'robe' not in p[1].split(','): gear[int(p[0])]=1
import glob,collections
mobs={m['Id']:m for m in yaml.safe_load(open('/tmp/rA/db/re/mob_db.yml'))['Body']}
spawn=collections.defaultdict(collections.Counter)   # mobid -> map -> qtd
name2={}
for i,m in mobs.items(): name2.setdefault(m['AegisName'],i)
for f in glob.glob('/tmp/rA/npc/re/mobs/**/*.txt',recursive=True):
    for l in open(f,encoding='latin1'):
        m=re.match(r'(\w+),\d+,\d+(?:,\d+,\d+)?\tmonster\t[^\t]+\t(\d+),(\d+)',l)
        if m: spawn[int(m.group(2))][m.group(1)]+=int(m.group(3))
drops=collections.defaultdict(list)
for i,m in mobs.items():
    if i in boss: continue
    for d in m.get('Drops') or []:
        if 'Item' in d and 'Rate' in d: drops[d['Item']].append((d['Rate'],i))
ids={}
import glob as g2
for f in g2.glob('/tmp/rA/db/re/item_db_*.yml'):
    for m in yaml.safe_load(open(f)).get('Body',[]) or []: ids[m['AegisName']]=m['Id']
out=[];n=0
for aeg,lst in drops.items():
    iid=ids.get(aeg)
    if iid not in gear: continue
    keep=[]
    for rate,mob in lst:
        lv=mobs[mob].get('Level',0)
        for mp,cnt in spawn.get(mob,{}).items():
            if MAP.match(mp) and cnt>=20 and rate>=1: keep.append('%d %d %d %s %d'%(rate,mob,lv,mp,cnt))
    if keep: out.append('%d\t%s'%(iid,';'.join(keep))); n+=1
out.sort(key=lambda x:int(x.split('\t')[0]))
open(H+'humano_bis.txt','w').write('# equipamento (id) <TAB> chance(1/10000) monstro nivel mapa qtd; gerado por tools/gen_bis.py\n'+'\n'.join(out)+'\n')
print(n,'itens')
