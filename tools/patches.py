# Manual patches applied after build (menus whose strings are compared in code)
O='/home/claude/ragnarok-ptbr/overlay/'
def patch(f,old,new):
    p=O+f; t=open(p,encoding='latin-1').read()
    if new in t: return
    assert old in t,(f,old[:40]); t=t.replace(old,new,1)
    open(p,'w',encoding='latin-1',newline='').write(t)
k='\t.@menu$ = implode(.@K_Menu0$,":");\n'
patch('npc/kafras/functions_kafras.txt',k,k+''.join('\t.@menu$ = replacestr(.@menu$,"%s","%s");\n'%p for p in [
 ("Use Guild Storage","Usar Armazém do Clã"),("Use Storage","Usar Armazém"),("Use Teleport Service","Usar Serviço de Teleporte"),
 ("Rent a Pushcart","Alugar um Carrinho"),("Check Other Information","Outras Informações"),("Save","Salvar"),("Cancel","Cancelar")]))
import re as _re
for _f in ['npc/kafras/kafras.txt','npc/kafras/cool_event_corp.txt']:
    _p=OUT+_f if 'OUT' in globals() else '/home/claude/ragnarok-ptbr/overlay/'+_f
    _t=open(_p,encoding='latin-1').read()
    open(_p,'w',encoding='latin-1').write(_re.sub(r'savepoint ([^;]+?),([^,;]+),([^,;]+),1,1;',r'callfunc "F_KafSalvaAqui",\1,\2,\3;',_t))
print('patches ok')
