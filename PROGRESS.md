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
- Treinamento de Aprendiz: novice.txt, novice_skills.txt, novice_exchange.txt

## Falta — servidor agora é RENEWAL (19/12/2026, PRERE "no", imagem ptbr-6re)
No renewal valem: npc/cities, npc/kafras, map_msg (já traduzidos) + arquivos npc/re/*.
Os de npc/pre-re/* (guias, Aprendiz, classes 1) ficam no overlay mas não carregam.
Ordem de progressão (renewal):
1. Academia de Aprendiz: npc/re/jobs/novice/academy.txt (~3686 strings novas)
2. Classes 1: npc/re/jobs/1-1/* (~300; resto já no TM) + npc/re/quests/skills/*
3. npc/re/guides/* (~623), npc/re/kafras/* (~70), npc/re/cities/* (~1484)
4. Classes 2, 3 e expandidas: npc/jobs/2-1, 2-2, npc/re/jobs/2-2, 3-1, 3-2, 2e, doram
5. Resto: merchants, other, quests, instances (npc/re/* primeiro)
Feito (renewal): linha dos Gatunos (re/jobs/1-1/thief, first_class/tu_thief01, skills/thief_skills), re/guides prontera+morroc, re/quests/quests_morocc, re/cities/prontera
Próximo pedido do Gabriel: quests_prontera.txt (~1785) e quests_morocc.txt (~1153)

## Antigo (pré-renewal)
## Falta (ordem de progressão do jogo, pedida pelo Gabriel)
1. ~~Treinamento de Aprendiz~~ (feito)
2. Classes 1: npc/pre-re/jobs/1-1/*, npc/jobs/1-1e/* (taekwon, ninja, gunslinger) + quests de habilidade (npc/quests/skills/*_skills.txt das classes 1, npc/pre-re/quests/skills/swordman_skills.txt)
3. Classes 2: npc/jobs/2-1/*, npc/jobs/2-2/*, npc/pre-re/jobs/2-2/crusader.txt + quests de habilidade das classes 2
4. Cidades intermediárias: comodo, umbala, amatsu, gonryun, louyang, ayothaya, niflheim, lutie
5. Transclasse: npc/jobs/valkyrie.txt, npc/jobs/2-1a/*, npc/jobs/2-2a/*, 2-1e, 2-2e, novice/supernovice.txt
6. Cidades finais: einbroch, einbech, lighthalzen, hugel, rachel, veins, moscovia, jawaii, manuk, splendide
7. Lojas e outros: npc/merchants, npc/pre-re/merchants, npc/other, npc/pre-re/other, npc/guild, npc/instances
8. Quests: npc/quests, npc/pre-re/quests (por episódio)

## Bots (OpenKore, stack ragnarok-bots no Dockhand)
- 6 bots: Lyra (Aprendiz), Kael (Espadachim), Bruno (Mercador), Selene (Mago), Tavi (Arqueiro), Irene (Noviço suporte, segue Gamasteers).
- Plugins em openkore/: smartloot (Irene: equipa itens dela, entrega itens do dono por troca, divide cura; caça sozinha até o nível do dono) e humano (pausas, vende/compra na cidade, passeia, fala, mapa por nível — tabela humano_bots.txt).
- Para atualizar plugins: push aqui + subir ARG SMART_REV e a tag da imagem no compose dos bots.
- Leiloeiro: src/leiloeiro.txt (fonte UTF-8) -> overlay/npc/custom/leiloeiro.txt (Latin-1). Prontera 152,92 e Payon 163,99. Anúncios de 12h, lance + arremate, tudo via correio (RODEX). Bots anunciam cartas/equips bons e recolhem o correio; reanunciando, decidem se baixam o preço.

## Pack extra (volume ragnarok-zephy)
NPCs e ajustes de banco extras ficam no volume Docker `ragnarok-zephy` do servidor (fora do git) e são aplicados a cada start por `/zephy/aplicar.sh`. Para voltar atrás: compose salvo em `E:\Games\RO_PreRenewal\backup_server_2026-12-27\stack-ragnarok-antes-zephy.yml` (imagem `ptbr-72re`). Os comandos `canwear`/`questdisplay` estão em `patches/03-comandos-crafters.patch`.
