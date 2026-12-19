# Andamento da tradução

## Como continuar (para o Claude numa conversa nova)
1. Clonar este repo e o rAthena no commit de `RATHENA_COMMIT` (só a pasta `npc/` e `conf/` são usadas). Os scripts esperam:
   - rAthena original em `/home/claude/br/new/` (com `npc/`), este repo em `/home/claude/ragnarok-ptbr/`,
   - `tools/` copiado para `/home/claude/ptbr/tools/` e `tr/tm.json` copiado para `/home/claude/ptbr/tm.json`.
2. `python3 tools/tm.py new <arquivos>` lista as frases ainda não traduzidas (já reaproveita a memória de tradução `tr/tm.json`).
3. Escrever um JSON com a lista traduzida na mesma ordem, `python3 tools/tm.py add arquivo.json`, depois `python3 tools/tm.py build <arquivos>` (gera em `overlay/`) e `python3 tools/patches.py`.
4. Copiar `tm.json` de volta para `tr/`, commit e push. No servidor (Dockhand, stack `ragnarok`), aumentar `PTBR_REV` no compose e dar Save & redeploy — **só quando o Gabriel não estiver jogando** (reinicia o servidor).

Regras: textos em Latin-1; manter nomes de itens/monstros/habilidades em inglês (o cliente é em inglês); manter códigos de cor `^RRGGBB`; opções de `select` separadas por `:`; menus cujas strings são comparadas no código vão em `tools/patches.py`.

## Feito
- conf/msg_conf/map_msg.conf (tradução oficial do rAthena)
- Kafras: functions_kafras, kafras, cool_event_corp, dts_warper
- Todos os guias pré-renewal (npc/pre-re/guides)
- Cidades: prontera, izlude, alberta, geffen, payon, morocc, yuno, aldebaran

## Falta (nesta ordem)
1. Cidades: amatsu, ayothaya, comodo, einbech, einbroch, gonryun, hugel, jawaii, lighthalzen, louyang, lutie, manuk, moscovia, niflheim, rachel, splendide, umbala, veins
2. Mudança de classe: npc/jobs e npc/pre-re/jobs
3. Lojas e outros: npc/merchants, npc/pre-re/merchants, npc/other, npc/pre-re/other, npc/guild, npc/instances
4. Quests: npc/quests, npc/pre-re/quests
