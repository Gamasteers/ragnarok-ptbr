#!/usr/bin/env python3
"""Gera o itemInfo_extra.lua do cliente: cadastra todos os itens do servidor que o cliente nao conhece
(evita 'Unknown Item' em lojas, trocas, drops e quests). Uso:
  gen_iteminfo_extra.py <rathena_db_re> <overlay> <itemInfo.lua do cliente> <itemInfo_EN.lua> <saida.lua>
O icone e o de um item conhecido do mesmo tipo (o cliente nao tem o icone real)."""
import sys,re,glob,yaml,os
sys.path.append(os.path.dirname(os.path.abspath(__file__))); import item_desc
db,ov,cli,cli2,out=sys.argv[1:6]
raw=open(cli,'rb').read()
known=set(int(m.group(1)) for m in re.finditer(rb'^\s*\[(\d+)\]\s*=\s*\{',raw,re.M))
known|=set(int(m.group(1)) for m in re.finditer(rb'^\s*\[(\d+)\]\s*=\s*\{',open(cli2,'rb').read(),re.M))
def res_of(i):
    m=re.search(rb'\['+str(i).encode()+rb'\]\s*=\s*\{.*?identifiedResourceName = "([^"]*)"',raw,re.S)
    return m.group(1)
ICON={'potion':res_of(501),'etc':res_of(909),'weapon':res_of(1201),'armor':res_of(2301),'head':res_of(2220),'card':res_of(4001),'ammo':res_of(1750)}
# asas da loja: o GRF ja tem o icone certo, so o itemInfo do cliente nao as conhecia
ASAS={i:n.encode() for i,n in {20587:'light_darkness_wing',20525:'c_bloody_wing',20526:'c_blueangeling_wing',20527:'c_pinkbutterfly_wing',20528:'c_goldbutterfly_wing',20530:'c_wings_of_gabriel',20536:'violet_halo',20541:'angelribbonwing',20571:'c_valkyrie_wing',20572:'wingofheart',20577:'balloon_wing',31737:'wings_of_lucifer',20578:'wings_of_raguel',20579:'wings_of_raphael',480069:'c_shining_angel_wing',20599:'c_sakura_wing',20603:'c_papilio_ulysses_feather',20992:'fairy_of_eden',480082:'c_sandalphon_wing_tw',20988:'c_mechanical_butterfly',480235:'c_diabolic_friend',480247:'c_giant_angeling',480252:'c_mystical_wing',480221:'c_ninetail_tail'}.items()}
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
    b=item_desc.describe(m.get('Script'))
    if not b and m.get('Type')=='Card': b=['Sem efeito programado no servidor.']
    if b: L.append('^FFFFFF_^000000'); L+=b
    L.append('Peso:^009900 %d^000000'%(int(m.get('Weight',0))//10))
    return L
item_desc.load(db,items)
n=0
with open(out,'wb') as o:
    o.write(b'-- gerado por tools/gen_iteminfo_extra.py: itens do servidor sem entrada no cliente (icone de reserva por tipo)\r\ntbl_extra = {\r\n')
    for i in sorted(items):
        if i in known: continue
        m=items[i]; k=kind(m)
        nm=str(m.get('Name',m.get('AegisName','?'))).replace('\\','').replace('"',"'").encode('latin1','replace')
        r=ASAS.get(i,ICON[k]); w=int(m.get('Weight',0))//10
        o.write(b'\t['+str(i).encode()+b'] = {\r\n\t\tunidentifiedDisplayName = "'+nm+b'",\r\n\t\tunidentifiedResourceName = "'+r+b'",\r\n\t\tunidentifiedDescriptionName = { "..." },\r\n\t\tidentifiedDisplayName = "'+nm+b'",\r\n\t\tidentifiedResourceName = "'+r+b'",\r\n\t\tidentifiedDescriptionName = {\r\n'+b',\r\n'.join(b'\t\t\t"'+x.encode('latin1','replace').replace(b'"',b"'")+b'"' for x in desc(m,k))+b'\r\n\t\t},\r\n\t\tslotCount = 0,\r\n\t\tClassNum = 0,\r\n\t\tcostume = false\r\n\t},\r\n')
        n+=1
    o.write(b'}\r\n')
print('itens cadastrados:',n,'ja conhecidos:',len(known))

# cartas que o cliente conhece mas sem descricao: sobrescreve so a descricao
def bloco_sem_desc(items):
    out=[b'tbl_desc = {\r\n']
    for l in open(os.path.join(os.path.dirname(os.path.abspath(__file__)),'cartas_sem_desc.txt')):
        if not l.strip().isdigit(): continue
        m=items.get(int(l))
        if not m or m.get('Type')!='Card': continue
        loc=', '.join(x.replace('_',' ') for x in (m.get('Locations') or {}))
        lines=(item_desc.describe(m.get('Script')) or ['Sem efeito programado no servidor.'])+['^FFFFFF_^000000','Tipo:^0000FF Carta^000000','Encaixa em:^777777 %s^000000'%loc,'Peso:^009900 %d^000000'%(int(m.get('Weight',0))//10)]
        out.append(b'\t['+l.strip().encode()+b'] = { '+b', '.join(b'"'+x.encode('latin1','replace').replace(b'\\',b'').replace(b'"',b"'")+b'"' for x in lines)+b' },\r\n')
    out.append(b'}\r\nfor id,l in pairs(tbl_desc) do if tbl and tbl[id] then tbl[id].identifiedDescriptionName = l end end\r\n')
    return b''.join(out),len(out)-2

blk,nd=bloco_sem_desc(items)
open(out,'ab').write(blk)
print('cartas sem descricao preenchidas:',nd)
