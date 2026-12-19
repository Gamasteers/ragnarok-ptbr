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

## Falta (ordem de progressão do jogo, pedida pelo Gabriel)
1. Treinamento de Aprendiz: npc/pre-re/jobs/novice/novice.txt, npc/quests/skills/novice_skills.txt, npc/merchants/novice_exchange.txt
2. Classes 1: npc/pre-re/jobs/1-1/*, npc/jobs/1-1e/* (taekwon, ninja, gunslinger) + quests de habilidade (npc/quests/skills/*_skills.txt das classes 1, npc/pre-re/quests/skills/swordman_skills.txt)
3. Classes 2: npc/jobs/2-1/*, npc/jobs/2-2/*, npc/pre-re/jobs/2-2/crusader.txt + quests de habilidade das classes 2
4. Cidades intermediárias: comodo, umbala, amatsu, gonryun, louyang, ayothaya, niflheim, lutie
5. Transclasse: npc/jobs/valkyrie.txt, npc/jobs/2-1a/*, npc/jobs/2-2a/*, 2-1e, 2-2e, novice/supernovice.txt
6. Cidades finais: einbroch, einbech, lighthalzen, hugel, rachel, veins, moscovia, jawaii, manuk, splendide
7. Lojas e outros: npc/merchants, npc/pre-re/merchants, npc/other, npc/pre-re/other, npc/guild, npc/instances
8. Quests: npc/quests, npc/pre-re/quests (por episódio)
