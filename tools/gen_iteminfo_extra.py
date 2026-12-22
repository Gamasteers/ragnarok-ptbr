#!/usr/bin/env python3
"""Gera o itemInfo_extra.lua do cliente: cadastra todos os itens do servidor que o cliente nao conhece
(evita 'Unknown Item' em lojas, trocas, drops e quests). Uso:
  gen_iteminfo_extra.py <rathena_db_re> <overlay> <itemInfo.lua do cliente> <itemInfo_EN.lua> <saida.lua>
O icone e o de um item conhecido do mesmo tipo (o cliente nao tem o icone real)."""
import sys,re,glob,yaml,os
db,ov,cli,cli2,out=sys.argv[1:6]
raw=open(cli,'rb').read()
known=set(int(m.group(1)) for m in re.finditer(rb'^\s*\[(\d+)\]\s*=\s*\{',raw,re.M))
known|=set(int(m.group(1)) for m in re.finditer(rb'^\s*\[(\d+)\]\s*=\s*\{',open(cli2,'rb').read(),re.M))
def res_of(i):
    m=re.search(rb'\['+str(i).encode()+rb'\]\s*=\s*\{.*?identifiedResourceName = "([^"]*)"',raw,re.S)
    return m.group(1)
ICON={'potion':res_of(501),'etc':res_of(909),'weapon':res_of(1201),'armor':res_of(2301),'head':res_of(2220),'card':res_of(4001),'ammo':res_of(1750)}
items={}
for f in sorted(glob.glob(db+'/item_db_*.yml'))+[ov+'/db/import/item_db.yml']:
    if not os.path.exists(f): continue
    for m in (yaml.safe_load(open(f,encoding='utf8',errors='ignore')) or {}).get('Body',[]) or []:
        if 'Id' in m: items[m['Id']]=m
def kind(m):
    t=m.get('Type','Etc')
    if t=='Weapon': return 'weapon'
    if t=='Armor': return 'head' if any(k in (m.get('Locations') or {}) for k in ('Head_Top','Head_Mid','Head_Low','Costume_Head_Top','Costume_Head_Mid','Costume_Head_Low')) else 'armor'
    if t=='Card': return 'card'
    if t=='Ammo': return 'ammo'
    if t in ('Healing','Usable','DelayConsume','Cash'): return 'potion'
    return 'etc'
TXT={'weapon':'Arma','armor':'Armadura','head':'Chapeu','card':'Carta','ammo':'Municao','potion':'Consumivel','etc':'Item Variado'}

SIMPLE={'bStr':'STR','bAgi':'AGI','bVit':'VIT','bInt':'INT','bDex':'DEX','bLuk':'LUK','bPow':'POW','bSta':'STA','bSpl':'SPL','bCon':'CON','bCrt':'CRT','bAllStats':'Todos os atributos','bMaxHP':'HP Max.','bMaxSP':'SP Max.','bMaxHPrate':'HP Max. %','bMaxSPrate':'SP Max. %','bBaseAtk':'ATQ','bAtk':'ATQ','bMatk':'MATQ','bAtkRate':'ATQ %','bMatkRate':'MATQ %','bDef':'DEF','bMdef':'MDEF','bHit':'Precisao','bFlee':'Esquiva','bFlee2':'Esquiva Perfeita','bCritical':'Critico','bCritAtkRate':'Dano Critico %','bAspd':'ASPD','bAspdRate':'ASPD %','bLongAtkRate':'Dano a distancia %','bShortAtkRate':'Dano corpo a corpo %','bSMatk':'SMATQ','bPAtk':'PATQ','bRes':'RES','bMRes':'MRES','bHealPower':'Poder de cura %','bVariableCastrate':'Tempo de conjuracao variavel %','bFixedCast':'Conjuracao fixa (s)','bDelayrate':'Atraso apos habilidade %','bUseSPrate':'Custo de SP %'}
import re as _re
def bonuses(m):
    out=[]
    sc=str(m.get('Script','') or '')
    for l in sc.replace('\n',' ').split(';'):
        mm=_re.match(r'\s*bonus\s+(\w+)\s*,\s*(-?\d+)\s*$',l)
        if mm and mm.group(1) in SIMPLE:
            v=int(mm.group(2)); out.append('%s %s%d'%(SIMPLE[mm.group(1)],'+' if v>=0 else '',v))
        mm=_re.match(r'\s*(?:itemheal|heal)\s+(-?\d+)\s*,\s*(-?\d+)',l)
        if mm: out.append('Recupera HP %s / SP %s'%(mm.group(1),mm.group(2)))
        mm=_re.match(r'\s*percentheal\s+(\d+)\s*,\s*(\d+)',l)
        if mm: out.append('Recupera HP %s%% / SP %s%%'%(mm.group(1),mm.group(2)))
    return out
def desc(m,k):
    L=['^FFFFFF_^000000','Tipo:^0000FF '+TXT[k]+'^000000']
    if m.get('Attack'): L.append('Ataque:^777777 %s^000000'%m['Attack'])
    if m.get('MagicAttack'): L.append('Ataque Magico:^777777 %s^000000'%m['MagicAttack'])
    if m.get('Defense'): L.append('Defesa:^777777 %s^000000'%m['Defense'])
    if m.get('Range'): L.append('Alcance:^777777 %s^000000'%m['Range'])
    if m.get('Slots'): L.append('Slots:^777777 %s^000000'%m['Slots'])
    if m.get('WeaponLevel'): L.append('Nivel da Arma:^777777 %s^000000'%m['WeaponLevel'])
    if m.get('EquipLevelMin'): L.append('Nivel necessario:^777777 %s^000000'%m['EquipLevelMin'])
    jobs=[j for j,v in (m.get('Jobs') or {}).items() if v]
    if jobs and 'All' not in jobs and len(jobs)<=8: L.append('Classes:^777777 '+', '.join(jobs)+'^000000')
    loc=[x.replace('_',' ') for x in (m.get('Locations') or {})]
    if loc: L.append('Local:^777777 '+', '.join(loc)+'^000000')
    b=bonuses(m)
    if b: L.append('^FFFFFF_^000000'); L+=b
    L.append('Peso:^009900 %d^000000'%(int(m.get('Weight',0))//10))
    return L
n=0
with open(out,'wb') as o:
    o.write(b'-- gerado por tools/gen_iteminfo_extra.py: itens do servidor sem entrada no cliente (icone de reserva por tipo)\r\ntbl_extra = {\r\n')
    for i in sorted(items):
        if i in known: continue
        m=items[i]; k=kind(m)
        nm=str(m.get('Name',m.get('AegisName','?'))).replace('\\','').replace('"',"'").encode('latin1','replace')
        r=ICON[k]; w=int(m.get('Weight',0))//10
        o.write(b'\t['+str(i).encode()+b'] = {\r\n\t\tunidentifiedDisplayName = "'+nm+b'",\r\n\t\tunidentifiedResourceName = "'+r+b'",\r\n\t\tunidentifiedDescriptionName = { "..." },\r\n\t\tidentifiedDisplayName = "'+nm+b'",\r\n\t\tidentifiedResourceName = "'+r+b'",\r\n\t\tidentifiedDescriptionName = {\r\n'+b',\r\n'.join(b'\t\t\t"'+x.encode('latin1','replace').replace(b'"',b"'")+b'"' for x in desc(m,k))+b'\r\n\t\t},\r\n\t\tslotCount = 0,\r\n\t\tClassNum = 0,\r\n\t\tcostume = false\r\n\t},\r\n')
        n+=1
    o.write(b'}\r\n')
print('itens cadastrados:',n,'ja conhecidos:',len(known))
