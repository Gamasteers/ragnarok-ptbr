# Traduz o Script de item do rAthena para linhas de descricao em portugues (usado por gen_iteminfo_extra.py)
import re, glob, yaml

RACE={'RC_Formless':'Amorfo','RC_Undead':'Morto-vivo','RC_Brute':'Bruto','RC_Plant':'Planta','RC_Insect':'Inseto','RC_Fish':'Peixe','RC_Demon':'Demônio','RC_DemiHuman':'Humanoide','RC_Angel':'Anjo','RC_Dragon':'Dragão','RC_Player_Human':'jogadores Humanos','RC_Player_Doram':'jogadores Doram','RC_All':'todas as raças'}
ELE={'Ele_Neutral':'Neutro','Ele_Water':'Água','Ele_Earth':'Terra','Ele_Fire':'Fogo','Ele_Wind':'Vento','Ele_Poison':'Veneno','Ele_Holy':'Sagrado','Ele_Dark':'Sombrio','Ele_Ghost':'Fantasma','Ele_Undead':'Morto-vivo','Ele_All':'todos'}
SIZE={'Size_Small':'pequenos','Size_Medium':'médios','Size_Large':'grandes','Size_All':'de todos os tamanhos'}
CLS={'Class_Normal':'monstros comuns','Class_Boss':'chefes','Class_Guardian':'guardiões','Class_All':'todos os monstros'}
EFF={'Stun':'Atordoamento','Freeze':'Congelamento','Stone':'Petrificação','Curse':'Maldição','Silence':'Silêncio','Blind':'Cegueira','Poison':'Envenenamento','Sleep':'Sono','Confusion':'Confusão','Bleeding':'Sangramento','Dpoison':'Envenenamento Mortal','Burning':'Queimadura','Freezing':'Gelo','Deepsleep':'Sono Profundo','Fear':'Medo','Crystalize':'Cristalização','Crystallization':'Cristalização'}
STAT={'bStr':'STR','bAgi':'AGI','bVit':'VIT','bInt':'INT','bDex':'DEX','bLuk':'LUK','bPow':'POW','bSta':'STA','bWis':'WIS','bSpl':'SPL','bCon':'CON','bCrt':'CRT'}
# bonus de 1 valor: (texto, sufixo)
B1=dict({k:(v,'') for k,v in STAT.items()})
B1.update({'bAllStats':('Todos os atributos',''),'bAllTraitStats':('Todos os talentos',''),'bMaxHP':('HP máx.',''),'bMaxSP':('SP máx.',''),'bMaxHPrate':('HP máx.','%'),'bMaxSPrate':('SP máx.','%'),
'bBaseAtk':('ATQ',''),'bAtk':('ATQ',''),'bMatk':('ATQM',''),'bAtkRate':('ATQ','%'),'bWeaponAtkRate':('ATQ da arma','%'),'bMatkRate':('ATQM','%'),'bDef':('DEF',''),'bDefRate':('DEF','%'),'bMdef':('DEFM',''),'bMdefRate':('DEFM','%'),
'bHit':('Precisão',''),'bFlee':('Esquiva',''),'bFlee2':('Esquiva perfeita',''),'bCritical':('Crítico',''),'bCriticalLong':('Crítico à distância',''),'bCritAtkRate':('Dano crítico','%'),'bNonCritAtkRate':('Dano não crítico','%'),'bCRate':('Dano crítico (C.Rate)',''),
'bAspd':('ASPD',''),'bAspdRate':('Velocidade de ataque','%'),'bLongAtkRate':('Dano físico à distância','%'),'bShortAtkRate':('Dano físico corpo a corpo','%'),'bSMatk':('S.ATQM',''),'bPAtk':('P.ATQ',''),'bRes':('RES',''),'bMRes':('RESM',''),
'bHealPower':('Poder de cura','%'),'bHealPower2':('Cura recebida','%'),'bHealpower2':('Cura recebida','%'),'bHPlus':('H.Plus (cura)',''),'bVariableCastrate':('Conjuração variável','%'),'bFixedCastrate':('Conjuração fixa','%'),'bDelayrate':('Pós-conjuração','%'),'bUseSPrate':('Custo de SP','%'),
'bPerfectHitAddRate':('Chance de acerto perfeito','%'),'bPerfectHitRate':('Chance de acerto perfeito','%'),'bSPrecovRate':('Recuperação natural de SP','%'),'bHPrecovRate':('Recuperação natural de HP','%'),'bSpeedRate':('Velocidade de movimento','%'),'bAddItemHealRate':('Cura por itens','%'),'bSplashRange':('Área do ataque (células)',''),
'bCriticalDef':('Resistência a crítico',''),'bLongAtkDef':('Resistência a ataque à distância','%'),'bShortWeaponDamageReturn':('Reflete dano corpo a corpo','%'),'bLongWeaponDamageReturn':('Reflete dano à distância','%'),'bMagicDamageReturn':('Chance de refletir magia','%'),'bReduceDamageReturn':('Redução de dano refletido','%'),
'bSPDrainValue':('SP por ataque',''),'bSPGainValue':('SP ao matar (corpo a corpo)',''),'bHPGainValue':('HP ao matar (corpo a corpo)',''),'bLongSPGainValue':('SP ao matar (à distância)',''),'bMagicSPGainValue':('SP ao matar (magia)',''),'bNoMagicDamage':('Redução de dano mágico recebido','%'),
'bBreakArmorRate':('Chance de quebrar a armadura do alvo','%/100'),'bBreakWeaponRate':('Chance de quebrar a arma do alvo','%/100'),'bFixedCast':('Conjuração fixa','ms')})
FLAG={'bNoCastCancel':'A conjuração não pode ser interrompida','bNoCastCancel2':'A conjuração não pode ser interrompida','bUnbreakableWeapon':'A arma não quebra','bUnbreakableArmor':'A armadura não quebra','bRestartFullRecover':'Ao reviver, recupera todo o HP e SP','bNoGemStone':'Habilidades não consomem gemas','bNoSizeFix':'Ignora penalidade de tamanho do alvo','bIntravision':'Enxerga inimigos ocultos','bNoKnockback':'Imune a empurrão','bNoWalkDelay':'Não para de andar ao levar dano','bNoMadoFuel':'Mado Gear não gasta combustível'}
# bonus de 2 valores: (modelo, tipo do 1o, divisor do 2o, inverte sinal)
B2={'bAddEle':('Dano físico contra elemento {a}','E',1,0),'bAddRace':('Dano físico contra {a}','R',1,0),'bAddRace2':('Dano físico contra o grupo {a}','G',1,0),'bAddSize':('Dano físico contra monstros {a}','S',1,0),'bAddClass':('Dano físico contra {a}','C',1,0),'bAddDamageClass':('Dano físico contra {a}','M',1,0),
'bMagicAddEle':('Dano mágico contra elemento {a}','E',1,0),'bMagicAddRace':('Dano mágico contra {a}','R',1,0),'bMagicAddRace2':('Dano mágico contra o grupo {a}','G',1,0),'bMagicAddSize':('Dano mágico contra monstros {a}','S',1,0),'bMagicAddClass':('Dano mágico contra {a}','C',1,0),'bMagicAtkEle':('Dano mágico de elemento {a}','E',1,0),
'bSubEle':('Dano recebido de elemento {a}','E',1,1),'bSubRace':('Dano recebido de {a}','R',1,1),'bSubRace2':('Dano recebido do grupo {a}','G',1,1),'bSubSize':('Dano recebido de monstros {a}','S',1,1),'bSubClass':('Dano recebido de {a}','C',1,1),'bMagicSubSize':('Dano mágico recebido de monstros {a}','S',1,1),
'bSkillAtk':('Dano de {a}','K',1,0),'bSubSkill':('Dano recebido de {a}','K',1,1),'bSkillHeal':('Cura de {a}','K',1,0),'bSkillHeal2':('Cura recebida de {a}','K',1,0),'bResEff':('Resistência a {a}','F',100,0),
'bIgnoreDefRaceRate':('Ignora DEF de {a}','R',1,0),'bIgnoreMdefRaceRate':('Ignora DEFM de {a}','R',1,0),'bIgnoreDefClassRate':('Ignora DEF de {a}','C',1,0),'bIgnoreMdefClassRate':('Ignora DEFM de {a}','C',1,0),
'bCriticalAddRace':('Crítico contra {a}','R',1,0),'bExpAddRace':('EXP ganha de {a}','R',1,0),'bDropAddRace':('Drop de {a}','R',1,0),'bWeaponDamageRate':('Dano com {a}','W',1,0),'bAddItemHealRate':('Cura de {a}','I',1,0),'bAddItemGroupHealRate':('Cura de itens do grupo {a}','G',1,0),'bAddDefMonster':('Dano recebido de {a}','M',1,1)}
WPN={'W_DAGGER':'adagas','W_1HSWORD':'espadas de 1 mão','W_2HSWORD':'espadas de 2 mãos','W_1HSPEAR':'lanças de 1 mão','W_2HSPEAR':'lanças de 2 mãos','W_1HAXE':'machados de 1 mão','W_2HAXE':'machados de 2 mãos','W_MACE':'maças','W_STAFF':'cajados','W_2HSTAFF':'cajados de 2 mãos','W_BOW':'arcos','W_KNUCKLE':'soqueiras','W_MUSICAL':'instrumentos','W_WHIP':'chicotes','W_BOOK':'livros','W_KATAR':'katares','W_REVOLVER':'revólveres','W_RIFLE':'rifles','W_GATLING':'metralhadoras','W_SHOTGUN':'espingardas','W_GRENADE':'lança-granadas','W_HUUMA':'shurikens Huuma'}

SKILL={}; MOB={}; ITEM={}
def load(db, items):
    for m in yaml.safe_load(open(db+'/skill_db.yml',encoding='utf8',errors='ignore'))['Body']:
        SKILL[m['Name'].upper()]=m.get('Description',m['Name']); SKILL[m['Id']]=SKILL[m['Name'].upper()]
    for m in yaml.safe_load(open(db+'/mob_db.yml',encoding='utf8',errors='ignore'))['Body']:
        MOB[m['Id']]=m.get('Name','?'); MOB[str(m.get('AegisName','')).upper()]=MOB[m['Id']]
    for i,m in items.items():
        ITEM[i]=m.get('Name','?'); ITEM[str(m.get('AegisName','')).upper()]=ITEM[i]

def _q(a): return a.strip().strip('"\'')
def skill(a):
    a=_q(a); k=int(a) if a.isdigit() else a.upper()
    return SKILL.get(k, re.sub(r'^[A-Z]{2,4}_','',a).replace('_',' ').title())
def name(kind,a):
    a=_q(a)
    if kind=='E': return ELE.get(a,a[4:])
    if kind=='R': return RACE.get(a,a.replace('RC_',''))
    if kind=='S': return SIZE.get(a,a)
    if kind=='C': return CLS.get(a,a)
    if kind=='K': return skill(a)
    if kind=='F': return EFF.get(a.replace('Eff_','').title(),a.replace('Eff_',''))
    if kind=='W': return WPN.get(a,a.replace('W_','').title())
    if kind=='M': return MOB.get(int(a) if a.isdigit() else a.upper(),a)
    if kind=='I': return ITEM.get(int(a) if a.isdigit() else a.upper(),a)
    return re.sub(r'^(RC2|IG)_','',a).replace('_',' ').title()

def split_top(s,sep=','):
    out=[];cur='';d=0;q=''
    for c in s:
        if q:
            cur+=c
            if c==q: q=''
            continue
        if c in '"': q=c
        elif c in '([{': d+=1
        elif c in ')]}': d-=1
        if c==sep and d==0: out.append(cur.strip()); cur=''
        else: cur+=c
    if cur.strip(): out.append(cur.strip())
    return out

# ---- parser ----
def parse(src):
    src=re.sub(r'/\*.*?\*/','',src,flags=re.S); src=re.sub(r'//[^\n]*','',src)
    p=0; n=len(src)
    def ws():
        nonlocal p
        while p<n and src[p] in ' \t\r\n;': p+=1
    def scan(stops):
        nonlocal p
        s=p;d=0;q=''
        while p<n:
            c=src[p]
            if q:
                if c=='\\': p+=1
                elif c==q: q=''
            elif c=='"': q=c
            elif d==0 and c in stops: break
            elif c in '([{': d+=1
            elif c in ')]}': d-=1
            p+=1
        return src[s:p]
    def stmt():
        nonlocal p
        ws()
        if p>=n: return None
        if src[p]=='{':
            p+=1; out=[]
            while True:
                ws()
                if p>=n or src[p]=='}': p+=1; return ('block',out)
                out.append(stmt())
        m=re.compile(r'(if|for)\s*\(').match(src,p)
        if m:
            p=m.end(); cond=scan(')'); p+=1
            body=stmt()
            if m[1]=='for': return body
            save=p; ws()
            if src.startswith('else',p): p+=4; return ('if',cond,body,stmt())
            p=save; return ('if',cond,body,None)
        s=scan(';}').strip()
        if p<n and src[p]==';': p+=1
        return ('cmd',s)
    out=[]
    while True:
        ws()
        if p>=n: return ('block',out)
        if src[p]=='}': p+=1; continue
        out.append(stmt())

# ---- expressoes ----
def tidy(e):
    while True:
        n=re.sub(r'(?<![A-Za-zÀ-ú])\(\s*([^()+\-*/?:<>=&|!]+?)\s*\)',r'\1',e).strip()
        if n.startswith('('):
            d=0
            for i,c in enumerate(n):
                d+=(c=='(')-(c==')')
                if d==0: break
            if i==len(n)-1: n=n[1:-1].strip()
        if n==e: return e
        e=n

def ternary(e):
    """(c)?a:b -> (c, a, b)"""
    q=split_cond(tidy(e),'?')
    if len(q)!=2: return None
    ab=split_cond(q[1],':')
    return (q[0],ab[0],ab[1]) if len(ab)==2 else None

def nice(e,env,depth=0):
    e=e.strip()
    def var(m):
        v=m[0]
        if v in env and env[v] and depth<4: return '('+env[v][0][1]+')'
        return v
    e=re.sub(r'\.@\w+',var,e)
    e=re.sub(r'getrefine\(\)',' refino ',e); e=re.sub(r'getenchantgrade\([^)]*\)',' grau ',e)
    e=re.sub(r'readparam\((b\w+)\)',lambda m:' '+STAT.get(m[1],m[1])+' base ',e)
    e=re.sub(r'getskilllv\(\s*"?(\w+)"?\s*\)',lambda m:' nível de '+skill(m[1])+' ',e)
    e=e.replace('BaseLevel',' nível base ').replace('JobLevel',' nível de classe ')
    e=re.sub(r'\s+',' ',e).strip()
    e=tidy(e)
    if re.match(r'^[\d\s+\-*/()]+$',e):
        try: return str(int(eval(e.replace('/','//'))))
        except Exception: pass
    return e
WORD=r'(refino|grau|nível base|nível de classe|[A-Z]{3} base|nível de [^()*/+\-]+)'
def amount(e,suf,neg):
    """devolve o texto do valor: '+10%', '+2% a cada 3 refinos', ..."""
    e=re.sub(r'\(\s+','(',re.sub(r'\s+([),])',r'\1',e))
    # min(teto, X) ou min(teto, X/d): tira o min e anota ate onde conta
    for pat,f in ((r'min\((\d+),\s*'+WORD+r'\s*/\s*(\d+)\)',lambda m:(m[2]+'/'+m[3],int(m[1])*int(m[3]),m[2])),
                  (r'min\(\s*'+WORD+r'\s*,\s*(\d+)\)',lambda m:(m[1],int(m[2]),m[1])),
                  (r'min\((\d+),\s*'+WORD+r'\)',lambda m:(m[2],int(m[1]),m[2]))):
        m=re.search(pat,e)
        if m:
            rep,cap,x=f(m)
            return '%s (conta até %d de %s)'%(amount(e[:m.start()]+rep+e[m.end():],suf,neg),cap,x.strip())
    e=tidy(e)
    t=ternary(e)
    if t and tidy(t[2])=='0': return '%s (só com %s)'%(amount(t[1],suf,neg),cond_txt(t[0],{}))
    if t: return '%s (com %s: %s)'%(amount(t[2],suf,neg),cond_txt(t[0],{}),amount(t[1],suf,neg))
    s=e.replace('(','').replace(')','') if re.match(r'^\(?\s*\(?'+WORD+r'\s*/\s*\d+\)?',e) else e
    s=s.strip()
    unit=suf
    def sg(v):
        v=-v if neg else v
        if suf=='ms': return ('+' if v>=0 else '-')+('%g s'%(abs(v)/1000))
        if suf=='%/100': return ('+' if v>=0 else '')+'%g%%'%(v/100)
        return ('+' if v>=0 else '')+('%g'%v)+unit
    if re.match(r'^-?\d+$',s): return sg(int(s))
    m=re.match(r'^(-?)\(?\s*'+WORD+r'\s*(?:/\s*(\d+))?\)?\s*(?:\*\s*(-?\d+))?$',s) or None
    if m:
        v=int(m[4] or 1)*(-1 if m[1] else 1); d=int(m[3] or 1)
        return '%s a cada %s de %s'%(sg(v),d,m[2].strip())
    m=re.match(r'^(-?\d+)\s*\*\s*\(?\s*'+WORD+r'\s*(?:/\s*(\d+))?\)?$',s)
    if m: return '%s a cada %s de %s'%(sg(int(m[1])),m[3] or 1,m[2].strip())
    m=re.match(r'^(-?\d+)\s*\+\s*\(?(.*?)\)?$',s)
    if m:
        rest=amount(m[2],suf,neg)
        if rest: return '%s e mais %s'%(sg(int(m[1])),rest)
    m=re.match(r'^min\((.*),\s*(\d+)\)$',s)
    if m: return '%s (máximo %s)'%(amount(m[1],suf,neg),sg(int(m[2])))
    m=re.match(r'^max\((.*),\s*(\d+)\)$',s)
    if m: return '%s (mínimo %s)'%(amount(m[1],suf,neg),sg(int(m[2])))
    return ('-' if neg else '')+'('+e+')'+('' if suf in ('ms','%/100') else suf)
def cond_txt(c,env):
    c=c.strip()
    if re.match(r'^\.@\w+(\s*(>|!=)\s*0)?$',c): return ''
    for sep,j in (('||',' ou '),('&&',' e ')):
        parts=split_cond(c,sep)
        if len(parts)>1: return j.join(x for x in (cond_txt(x,env) for x in parts) if x)
    if c.startswith('(') and c.endswith(')') and len(split_cond(c,'&&'))==1: c=c[1:-1]; return cond_txt(c,env)
    c=nice(c,env)
    c=re.sub(r'refino\s*>=\s*(\d+)',r'refino +\1 ou mais',c); c=re.sub(r'refino\s*>\s*(\d+)',lambda m:'refino acima de +'+m[1],c)
    c=re.sub(r'refino\s*<=\s*(\d+)',r'refino até +\1',c); c=re.sub(r'refino\s*<\s*(\d+)',lambda m:'refino abaixo de +'+m[1],c)
    c=re.sub(r'eaclass\(\)\s*&\s*EAJL_FOURTH','4ª classe',c); c=re.sub(r'eaclass\(\)\s*&\s*EAJL_THIRD','3ª classe',c); c=re.sub(r'eaclass\(\)\s*&\s*EAJL_2','2ª classe',c)
    c=re.sub(r'\(?getitempos\(\)\)?\s*==\s*EQP_ACC_L','no acessório esquerdo',c); c=re.sub(r'\(?getitempos\(\)\)?\s*==\s*EQP_ACC_R','no acessório direito',c)
    c=re.sub(r'getequiparmorlv\(\)\s*==\s*(\d+)',r'equipamento nível \1',c); c=re.sub(r'getequipweaponlv\(\)\s*==\s*(\d+)',r'arma nível \1',c)
    c=re.sub(r'(BaseClass|BaseJob|Class|eaclass\(\)\s*&\s*\w+\)?)\s*==\s*Job_(\w+)',lambda m:'classe '+m[2].replace('_',' '),c)
    c=re.sub(r'(BaseClass|BaseJob|Class)\s*!=\s*Job_(\w+)',lambda m:'classe diferente de '+m[2].replace('_',' '),c)
    c=re.sub(r'\s*>=\s*(\d+)',r' \1 ou mais',c); c=re.sub(r'\s*<=\s*(\d+)',r' até \1',c)
    c=c.replace('==',' = ').replace('!=',' diferente de ')
    return c
def split_cond(c,sep):
    out=[];d=0;cur='';i=0
    while i<len(c):
        if c[i]=='(': d+=1
        if c[i]==')': d-=1
        if d==0 and c.startswith(sep,i): out.append(cur.strip()); cur=''; i+=len(sep); continue
        cur+=c[i]; i+=1
    out.append(cur.strip()); return out

# ---- comandos -> linhas ----
def pct(v,env,div=1):
    v=nice(v,env)
    if re.match(r'^-?\d+$',v): return '%g%%'%(int(v)/div)
    return '(%s)%s%%'%(v,'' if div==1 else '/%d'%div)
def lvl(v,env): return nice(v,env)
def secs(v,env):
    v=nice(v,env); return '%g s'%(int(v)/1000) if re.match(r'^\d+$',v) else v+' ms'

def render(kind,args,env):
    """lista de (condicoes_extras, texto)"""
    def terms(a):
        a=a.strip()
        if re.match(r'^-?\s*\.@\w+$',a):
            neg=a.startswith('-'); v=a.lstrip('- ')
            if env.get(v): return [(c,('-(%s)'%e if neg else e),k>0) for k,(c,e) in enumerate(env[v])]
        return [((),nice(a,env),False)]
    out=[]
    k=args[0].strip() if args else ''
    if kind=='bonus':
        if k in FLAG: return [((),FLAG[k])]
        if k=='bNoRegen': return [((),'Impede a recuperação de '+('HP' if nice(args[1],env)=='1' else 'SP'))]
        if k=='bDefEle': return [((),'Elemento da armadura: '+name('E',args[1]))]
        if k=='bDefRatioAtkClass': return [((),'Quanto maior a DEF de %s, maior o dano'%name('C',args[1]))]
        if k=='bIgnoreDefClass': return [((),'Ignora a DEF de '+name('C',args[1]))]
        if k=='bIgnoreDefRace': return [((),'Ignora a DEF de '+name('R',args[1]))]
        if k=='bIgnoreMDefRace': return [((),'Ignora a DEFM de '+name('R',args[1]))]
        if k=='bClassChange': return [((),'Ao atacar, %s de chance de transformar o monstro'%pct(args[1],env,100))]
        if k=='bAbsorbDmgMaxHP2': return [((),'Dano acima de %s do HP máx. é absorvido'%pct(args[1],env))]
        if k in B1:
            t,suf=B1[k]
            for c,e,extra in terms(args[1]):
                out.append((c,'%s %s%s'%(t,amount(e,suf,0),' adicional' if extra else '')))
            return out
    if kind=='bonus2':
        a,b=args[1],args[2]
        if k in B2:
            t,typ,div,neg=B2[k]
            for c,e,extra in terms(b):
                suf='%'
                if k=='bCriticalAddRace': suf=''
                if div==100:
                    e2=str(int(e)/100).rstrip('0').rstrip('.') if re.match(r'^-?\d+$',e) else e+'/100'
                    val=('-' if neg else ('' if e2.startswith('-') else '+'))+e2+'%'
                else: val=amount(e,suf,neg)
                out.append((c,'%s %s%s'%(t.format(a=name(typ,a)),val,' adicional' if extra else '')))
            return out
        if k=='bSkillCooldown': return [(c,'Recarga de %s %s'%(skill(a),amount(e,'ms',0))) for c,e,_ in terms(b)]
        if k=='bSkillFixedCast': return [(c,'Conjuração fixa de %s %s'%(skill(a),amount(e,'ms',0))) for c,e,_ in terms(b)]
        if k=='bVariableCastrate': return [(c,'Conjuração variável de %s %s'%(skill(a),amount(e,'%',0))) for c,e,_ in terms(b)]
        if k=='bFixedCastrate': return [(c,'Conjuração fixa de %s %s'%(skill(a),amount(e,'%',0))) for c,e,_ in terms(b)]
        if k=='bSkillUseSP': return [(c,'Custo de SP de %s %s'%(skill(a),amount(e,'',1))) for c,e,_ in terms(b)]
        if k=='bSkillUseSPrate': return [(c,'Custo de SP de %s %s'%(skill(a),amount(e,'%',0))) for c,e,_ in terms(b)]
        if k=='bAddEff': return [((),'%s de chance de causar %s ao atacar'%(pct(b,env,100),name('F',a)))]
        if k=='bAddEff2': return [((),'%s de chance de sofrer %s ao atacar'%(pct(b,env,100),name('F',a)))]
        if k=='bAddEffWhenHit': return [((),'%s de chance de causar %s em quem te ataca'%(pct(b,env,100),name('F',a)))]
        if k=='bAddSkillBlow': return [((),'%s empurra o alvo %s células'%(skill(a),lvl(b,env)))]
        if k=='bComaClass': return [((),'%s de chance de deixar %s à beira da morte'%(pct(b,env,100),name('C',a)))]
        if k=='bAddMonsterDropItem': return [((),'%s de chance de dropar %s ao matar monstros'%(pct(b,env,100),name('I',a)))]
        if k=='bAddMonsterDropItemGroup': return [((),'%s de chance de dropar um item do grupo %s'%(pct(b,env,100),name('G',a)))]
        if k=='bGetZenyNum': return [((),'%s de chance de ganhar até %s Zeny ao matar'%(pct(b,env),lvl(a,env)))]
        if k=='bHPDrainRate': return [((),'%s de chance de absorver %s do dano como HP'%(pct(a,env,10),pct(b,env)))]
        if k=='bSPDrainRate': return [((),'%s de chance de absorver %s do dano como SP'%(pct(a,env,10),pct(b,env)))]
        if k in ('bHPRegenRate','bSPRegenRate'): return [((),'Recupera %s de %s a cada %s'%(lvl(a,env),k[1:3],secs(b,env)))]
        if k in ('bHPLossRate','bSPLossRate'): return [((),'Perde %s de %s a cada %s'%(lvl(a,env),k[1:3],secs(b,env)))]
        if k in ('bRegenPercentHP','bRegenPercentSP'): return [((),'Recupera %s do %s a cada %s'%(pct(a,env),k[-2:],secs(b,env)))]
        if k=='bSPGainRace': return [((),'Recupera %s de SP ao matar %s'%(lvl(b,env),name('R',a)))]
    if kind in ('bonus3','bonus4','bonus5'):
        if k in ('bAutoSpell','bAutoSpellWhenHit'):
            when='ao atacar' if k=='bAutoSpell' else 'ao receber dano'
            return [((),'%s de chance de usar %s Nv.%s %s'%(pct(args[3],env,10),skill(args[1]),lvl(args[2],env),when))]
        if k=='bAutoSpellOnSkill': return [((),'%s de chance de usar %s Nv.%s ao usar %s'%(pct(args[4],env,10),skill(args[2]),lvl(args[3],env),skill(args[1])))]
        if k=='bAddEff': return [((),'%s de chance de causar %s ao atacar'%(pct(args[2],env,100),name('F',args[1])))]
        if k=='bAddEffWhenHit': return [((),'%s de chance de causar %s em quem te ataca'%(pct(args[2],env,100),name('F',args[1])))]
        if k=='bAddEffOnSkill': return [((),'%s de chance de causar %s ao usar %s'%(pct(args[3],env,100),name('F',args[2]),skill(args[1])))]
        if k=='bAddMonsterDropItem': return [((),'%s de chance de dropar %s ao matar %s'%(pct(args[3],env,100),name('I',args[1]),name('R',args[2])))]
        if k=='bSPVanishRate': return [((),'%s de chance de destruir %s do SP do alvo'%(pct(args[1],env,10),pct(args[2],env)))]
        if k=='bSubRace': return [((),'Dano recebido de %s -%s'%(name('R',args[1]),pct(args[2],env)))]
    return [((),'Efeito especial: %s %s'%(kind,', '.join(args)))]

def walk(node,conds,env,out,depth):
    if node is None: return
    if node[0]=='block':
        for x in node[1]: walk(x,conds,env,out,depth)
        return
    if node[0]=='if':
        _,c,a,b=node
        t=cond_txt(c,env)
        walk(a,conds+((t,) if t else ()),env,out,depth)
        if b is not None: walk(b,conds+(('caso contrário (%s)'%t if t else 'caso contrário'),),env,out,depth)
        return
    s=node[1]
    m=re.match(r'^(\.@\w+)\s*(\+|-|)=\s*(.*)$',s,re.S)
    if m:
        v,op,e=m.groups(); e=nice(e,env)
        if op=='-': e='-%s'%e if re.match(r'^\d+$',e) else '-(%s)'%e
        if op=='' and not conds: env[v]=[((),e)]
        else: env.setdefault(v,[]).append((conds,e))
        return
    m=re.match(r'^(\w+)\s*(.*)$',s,re.S)
    if not m: return
    cmd,rest=m.groups()
    rest=rest.strip()
    if rest.startswith('(') and rest.endswith(')') and len(split_top(rest))==1: rest=rest[1:-1]
    args=split_top(rest)
    if cmd.startswith('bonus') and args:
        for extra,line in render(cmd,args,env):
            out.append((conds+tuple(x for x in extra if x not in conds),line))
    elif cmd in ('autobonus','autobonus2','autobonus3') and len(args)>=3:
        inner=[]; walk(parse(_q(args[0]).strip()),(),dict(env),inner,depth+1)
        when={'autobonus':'Ao atacar','autobonus2':'Ao receber dano'}.get(cmd) or 'Ao usar %s'%skill(args[3])
        out.append((conds,'%s, %s de chance de ativar por %s:'%(when,pct(args[1],env,10),secs(args[2],env))))
        for c,l in inner: out.append((conds,'  '+(('(%s) '%' e '.join(c)) if c else '')+l))
    elif cmd=='skill' and len(args)>=2: out.append((conds,'Permite usar %s Nv.%s'%(skill(args[0]),lvl(args[1],env))))
    elif cmd=='sc_start' and args: out.append((conds,'Ativa o efeito %s'%_q(args[0]).replace('SC_','').replace('_',' ').title()))
    elif cmd=='active_transform' and args: out.append((conds,'Transforma em %s'%name('M',args[0])))
    elif cmd in ('heal','itemheal') and len(args)>=2: out.append((conds,'Recupera HP %s / SP %s'%(nice(args[0],env),nice(args[1],env))))
    elif cmd=='percentheal' and len(args)>=2: out.append((conds,'Recupera HP %s%% / SP %s%%'%(nice(args[0],env),nice(args[1],env))))

def describe(script):
    out=[]; walk(parse(str(script or '')),(),{},out,0)
    if not out and script and re.search(r'hateffect|specialeffect',str(script)): return ['Apenas efeito visual.']
    lines=[]; last=()
    for conds,l in out:
        if conds!=last and conds: lines.append('^777777Se %s:^000000'%' e '.join(conds))
        elif not conds and last: lines.append('^777777Sempre:^000000')
        last=conds
        lines.append(l)
    return lines
