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
n=0
with open(out,'wb') as o:
    o.write(b'-- gerado por tools/gen_iteminfo_extra.py: itens do servidor sem entrada no cliente (icone de reserva por tipo)\r\ntbl_extra = {\r\n')
    for i in sorted(items):
        if i in known: continue
        m=items[i]; k=kind(m)
        nm=str(m.get('Name',m.get('AegisName','?'))).replace('\\','').replace('"',"'").encode('latin1','replace')
        r=ICON[k]; w=int(m.get('Weight',0))//10
        o.write(b'\t['+str(i).encode()+b'] = {\r\n\t\tunidentifiedDisplayName = "'+nm+b'",\r\n\t\tunidentifiedResourceName = "'+r+b'",\r\n\t\tunidentifiedDescriptionName = { "..." },\r\n\t\tidentifiedDisplayName = "'+nm+b'",\r\n\t\tidentifiedResourceName = "'+r+b'",\r\n\t\tidentifiedDescriptionName = {\r\n\t\t\t"Item sem descricao no cliente.",\r\n\t\t\t"^FFFFFF_^000000",\r\n\t\t\t"Tipo:^0000FF '+TXT[k].encode()+b'^000000",\r\n\t\t\t"Peso:^009900 '+str(w).encode()+b'^000000"\r\n\t\t},\r\n\t\tslotCount = 0,\r\n\t\tClassNum = 0,\r\n\t\tcostume = false\r\n\t},\r\n')
        n+=1
    o.write(b'}\r\n')
print('itens cadastrados:',n,'ja conhecidos:',len(known))
