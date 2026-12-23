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
        # o import do servidor so sobrescreve alguns campos (ex.: Flags das cartas): junta, nao substitui
        if 'Id' in m: items[m['Id']]={**items.get(m['Id'],{}),**m}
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

RACE={'RC_Formless':'Amorfo','RC_Undead':'Morto-vivo','RC_Brute':'Bruto','RC_Plant':'Planta','RC_Insect':'Inseto','RC_Fish':'Peixe','RC_Demon':'Demonio','RC_DemiHuman':'Humanoide','RC_Angel':'Anjo','RC_Dragon':'Dragao','RC_Player_Human':'Jogadores Humanos','RC_Player_Doram':'Jogadores Doram','RC_All':'Todas as racas','RC_NonDemiHuman':'Nao-humanoides','RC_NonPlayer':'Monstros'}
ELE={'Ele_Neutral':'Neutro','Ele_Water':'Agua','Ele_Earth':'Terra','Ele_Fire':'Fogo','Ele_Wind':'Vento','Ele_Poison':'Veneno','Ele_Holy':'Sagrado','Ele_Dark':'Sombrio','Ele_Ghost':'Fantasma','Ele_Undead':'Morto-vivo','Ele_All':'Todos os elementos'}
SIZE={'Size_Small':'Pequeno','Size_Medium':'Medio','Size_Large':'Grande','Size_All':'Todos os tamanhos'}
CLS={'Class_Normal':'monstros comuns','Class_Boss':'chefes','Class_Guardian':'guardioes','Class_All':'todos os monstros'}
EFF={'Eff_Stun':'Atordoamento','Eff_Freeze':'Congelamento','Eff_Stone':'Petrificacao','Eff_Curse':'Maldicao','Eff_Silence':'Silencio','Eff_Blind':'Cegueira','Eff_Poison':'Veneno','Eff_Sleep':'Sono','Eff_Confusion':'Confusao','Eff_Bleeding':'Sangramento','Eff_Burning':'Queimadura','Eff_Freezing':'Gelo','Eff_Deepsleep':'Sono Profundo','Eff_Fear':'Medo','Eff_Crystalize':'Cristalizacao'}
def _n(d,k): return d.get(k.strip(),k.strip().replace('RC_','').replace('Ele_','').replace('Size_','').replace('Class_',''))
def _sg(v): v=int(v); return ('+' if v>=0 else '')+str(v)
def _sk(a):
    a=a.strip().strip('"\'')
    a=_re.sub(r'^[A-Z]{2,3}_','',a)
    return a.replace('_',' ').title()
def bonus2(kind,a,b):
    try:
        if kind=='bAddRace': return 'Dano fisico contra %s %s%%'%(_n(RACE,a),_sg(b))
        if kind=='bSubRace': return 'Dano recebido de %s %s%%'%(_n(RACE,a),_sg(-int(b)))
        if kind=='bMagicAddRace': return 'Dano magico contra %s %s%%'%(_n(RACE,a),_sg(b))
        if kind=='bAddEle': return 'Dano fisico contra elemento %s %s%%'%(_n(ELE,a),_sg(b))
        if kind=='bSubEle': return 'Resistencia a elemento %s %s%%'%(_n(ELE,a),_sg(b))
        if kind=='bMagicAddEle': return 'Dano magico de elemento %s %s%%'%(_n(ELE,a),_sg(b))
        if kind=='bAddSize': return 'Dano fisico contra tamanho %s %s%%'%(_n(SIZE,a),_sg(b))
        if kind=='bMagicAddSize': return 'Dano magico contra tamanho %s %s%%'%(_n(SIZE,a),_sg(b))
        if kind=='bSubSize': return 'Dano recebido de tamanho %s %s%%'%(_n(SIZE,a),_sg(-int(b)))
        if kind=='bAddClass': return 'Dano fisico contra %s %s%%'%(_n(CLS,a),_sg(b))
        if kind=='bSubClass': return 'Dano recebido de %s %s%%'%(_n(CLS,a),_sg(-int(b)))
        if kind=='bResEff': return 'Resistencia a %s %s%%'%(_n(EFF,a),_sg(int(b)/100))
        if kind=='bIgnoreDefRaceRate': return 'Ignora %s%% da DEF de %s'%(b,_n(RACE,a))
        if kind=='bIgnoreMdefRaceRate': return 'Ignora %s%% da MDEF de %s'%(b,_n(RACE,a))
        if kind=='bExpAddRace': return 'EXP de %s %s%%'%(_n(RACE,a),_sg(b))
        if kind=='bSkillAtk': return 'Dano de %s %s%%'%(_sk(a),_sg(b))
        if kind=='bSkillCooldown': return 'Recarga de %s %sms'%(_sk(a),_sg(b))
        if kind=='bSkillUseSP': return 'Custo de SP de %s %s'%(_sk(a),_sg(b))
        if kind=='bVariableCastrate': return 'Conjuracao variavel de %s %s%%'%(_sk(a),_sg(b))
    except Exception: pass
def bonuses(m):
    out=[]
    sc=str(m.get('Script','') or '')
    for l in sc.replace('\n',' ').split(';'):
        mm=_re.match(r'\s*bonus\s+(\w+)\s*,\s*(-?\d+)\s*$',l)
        if mm and mm.group(1) in SIMPLE:
            v=int(mm.group(2)); out.append('%s %s%d'%(SIMPLE[mm.group(1)],'+' if v>=0 else '',v))
        mm=_re.match(r'\s*bonus2\s+(\w+)\s*,\s*([^,]+?)\s*,\s*(-?\d+)\s*$',l)
        if mm:
            r=bonus2(mm.group(1),mm.group(2),mm.group(3))
            if r: out.append(r)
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
