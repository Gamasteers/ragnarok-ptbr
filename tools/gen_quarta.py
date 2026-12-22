#!/usr/bin/env python3
# Gera src/quarta_classe.txt: quests de 4a classe (todas menos Shadow Cross, que e a mao).
# Segue os guias do iRO Wiki, sem instancias: lutas acontecem no mapa, monstros do servidor.
# Uso: python3 tools/gen_quarta.py <pasta rathena extraida (db/re + npc)>  > src/quarta_classe.txt
import sys, re, glob, yaml

RA = sys.argv[1] if len(sys.argv) > 1 else '/tmp/rA'
MOBS = {m['Id']: m for m in yaml.safe_load(open(RA + '/db/re/mob_db.yml'))['Body']}
ITEMS = {}
for f in ('item_db_etc.yml', 'item_db_usable.yml', 'item_db_equip.yml'):
    for i in yaml.safe_load(open(RA + '/db/re/' + f))['Body']:
        ITEMS[i['Id']] = i['AegisName']

_warps = {}
for f in glob.glob(RA + '/npc/**/*.txt', recursive=True):
    for ln in open(f, encoding='latin1', errors='ignore'):
        m = re.match(r'^([a-z0-9_]+),\d+,\d+,\d+\s+warp\s+\S+\s+\d+,\d+,([a-z0-9_]+),(\d+),(\d+)', ln)
        if m:
            _warps.setdefault(m.group(2), []).append((int(m.group(3)), int(m.group(4))))


def cell(mp, k=0):
    """celula andavel: destino de algum warp que chega nesse mapa"""
    return _warps[mp][k % len(_warps[mp])]


class N:  # NPC
    def __init__(s, mp, x, y, name, spr='4_M_HUMAN_01', d=4):
        if x is None:
            x, y = cell(mp)
        s.mp, s.x, s.y, s.name, s.spr, s.d = mp, x, y, name, spr, d

    def key(s):
        return (s.mp, s.x, s.y, s.name)


def S(kind, npc, pages=None, goal='', **kw):
    d = dict(kind=kind, npc=npc, pages=pages or [], goal=goal)
    d.update(kw)
    return d


QUESTS = []


def Q(var, final, title, jobs, steps, rewardtxt=None):
    QUESTS.append(dict(var=var, final=final, title=title, jobs=jobs, steps=steps))


def J(*names):
    out = []
    for n in names:
        out.append('Job_' + n)
        if n == 'Super_Novice':
            out.append('Job_Super_Novice_E')
        elif n not in ('Star_Emperor', 'Soul_Reaper', 'Rebellion', 'Kagerou', 'Oboro', 'Summoner'):
            out.append('Job_' + n + '_T')
    return out


def esc(t):
    return t.replace('"', "'")


# ------------------------------------------------------------------ Dragon Knight
oscar = N('gef_fild08', 54, 101, 'Oscar', '4_M_CHAOS')
letizia = N('gef_fild08', 58, 101, 'Letizia', '4_F_IU')
Q('J4_DK', 'Job_Dragon_Knight', 'Dragon Knight', J('Rune_Knight'), [
    S('talk', oscar, [["Você chegou até aqui, Rune Knight. Eu sou o Oscar e guardo as provas do dragão.",
                       "São três: a ^0000FFProva da Força Vital^000000, a ^0000FFProva de Protetor^000000 e a ^0000FFProva da Força^000000.",
                       "A última é contra a Letizia, aqui perto."]],
      goal='Falar com o Oscar em gef_fild08 (54,101).'),
    S('kill', oscar, [["Primeira prova: mostre que aguenta o ritmo do abismo.",
                       "Cace ^FF000030 Ferus^000000 nas profundezas do Abyss Lake e volte aqui."]],
      goal='Caçar 30 Ferus no Abyss Lake.', mobs=[1714, 1717, 1758, 1760, 2832], n=30, what='Ferus'),
    S('kill', oscar, [["Eu vi o que você fez. Agora a prova de protetor: proteger o que é frágil.",
                       "Mate ^FF000010 Acidus^000000 que rondam as fontes de vida do abismo."]],
      goal='Caçar 10 Acidus no Abyss Lake.', mobs=[1713, 1716, 1757, 1759, 3178, 3179], n=10, what='Acidus'),
    S('boss', letizia, [["Eu sou a Letizia, e não vou conter minha forma.",
                         "Mostre que você merece a força do dragão. Derrote o ^FF0000Detardeurus^000000 que invoco."]],
      goal='Derrotar o Detardeurus (invocado pela Letizia).', mob=(1719, 'Detardeurus'), mp='gef_fild08'),
    S('final', letizia, [["Você suportou a minha fúria. Está provado.",
                          "Tire a montaria antes de seguir, se estiver com uma. Receba o nome: ^FF0000Dragon Knight^000000."]],
      goal='Falar com a Letizia para virar Dragon Knight.'),
])

# ------------------------------------------------------------------ Arch Mage
Q('J4_AM', 'Job_Arch_Mage', 'Arch Mage', J('Warlock'), [
    S('talk', N('ba_maison', 200, 266, 'Fada Yoop', '4_ENERGY_BLUE'), [
        ["Psiu... você é um mago poderoso, não é? Eu sou o Yoop, a fada do jardim.",
         "A Maggie, a fada-mestre, quer testar você. Ela fica aqui perto, em ^0000FFba_maison (205,262)^000000."]],
      goal='Falar com a fada Yoop em ba_maison (200,266).'),
    S('items', N('ba_maison', 205, 262, 'Maggie', '4_F_01'), [
        ["Então você veio. A prova do Arch Mage é uma receita de três ingredientes:"],
        ["1 ^0000FFBurning Heart^000000 (de monstros de fogo no Thor Volcano),",
         "1 ^0000FFHeart of Mermaid^000000 (de monstros do ba_bath),",
         "1 ^0000FFSeed of Yggdrasil^000000 (de um Shining Plant no Odin Temple)."]],
      goal='Trazer à Maggie: 1 Burning Heart, 1 Heart of Mermaid e 1 Seed of Yggdrasil.',
      items=[(7097, 1), (950, 1), (608, 1)]),
    S('boss', N('ba_maison', 205, 262, 'Maggie', '4_F_01'), [
        ["Perfeito. Plante a semente, jogue os corações no caldeirão... e prepare-se.",
         "Um monstro do jardim foi despertado pela mistura. Derrote o ^FF0000Stormy Knight^000000."]],
      goal='Derrotar o Stormy Knight em ba_maison.', mob=(1251, 'Stormy Knight'), mp='ba_maison'),
    S('final', N('ba_maison', 205, 262, 'Maggie', '4_F_01'), [
        ["O jardim voltou ao normal. Vá ao Mestre Egnoloria, no centro do tapete, e peça:",
         "^0000FF'Quero ser um grande mago'^000000. Eu mesma o chamo."]],
      goal='Falar com a Maggie para virar Arch Mage.'),
])

# ------------------------------------------------------------------ Windhawk
Q('J4_WH', 'Job_Windhawk', 'Windhawk', J('Ranger'), [
    S('talk', N('payon', 100, 177, 'Velho Bêbado', '4_M_LAZY'), [
        ["Hic... um Ranger de verdade! Meu amigo, há uma cabana na Floresta de Luluka, a oeste.",
         "Quem passa dez dias lá sobrevive ao que o vento ensina. Fale com a ^0000FFEstátua do Sapo^000000 em ^0000FFum_fild01 (47,345)^000000."]],
      goal='Falar com o Velho Bêbado em payon (100,177).'),
    S('talk', N('um_fild01', 47, 345, 'Estátua do Sapo', '4_ENERGY_BLUE'), [
        ["A estátua brilha. Você vê uma cabana ao norte, uma horta, um balde e uma pilha de lenha."],
        ["Para os dez dias de sobrevivência você precisará de provisões:",
         "^0000FF20 Meat^000000 (comida), ^0000FF10 Empty Bottle^000000 (água) e ^0000FF30 Wooden Block^000000 (lenha)."]],
      goal='Falar com a Estátua do Sapo em um_fild01 (47,345).'),
    S('items', N('um_fild01', 49, 345, 'Cabana de Luluka', '4_ENERGY_BLUE'), [
        ["Você entra na cabana e organiza o estoque. Os dias passam um a um:",
         "o fogo aceso, o balde cheio, a comida guardada."]],
      goal='Levar 20 Meat, 10 Empty Bottle e 30 Wooden Block à cabana em um_fild01 (49,345).',
      items=[(517, 20), (713, 10), (1019, 30)]),
    S('final', N('um_fild01', 51, 345, 'Dono da Tenda', '4_M_RASWORD'), [
        ["Dez dias. Você aguentou. Agora solte a corda, Ranger.",
         "O vento reconhece você: ^FF0000Windhawk^000000."]],
      goal='Falar com o Dono da Tenda em um_fild01 (51,345).'),
])

# ------------------------------------------------------------------ Cardinal
Q('J4_CD', 'Job_Cardinal', 'Cardinal', J('Arch_Bishop'), [
    S('talk', N('prt_church', 114, 122, 'Padre Jergus', '4_M_BELIEVER02'), [
        ["Arch Bishop, as Escrituras se espalharam. Leia os três ^0000FFLivros da Ilusão^000000.",
         "O primeiro está em ^0000FFpay_dun00 (16,30)^000000, o segundo em ^0000FForcsdun01 (93,169)^000000 e o terceiro em ^0000FFgl_church (299,292)^000000."]],
      goal='Falar com o Padre Jergus em prt_church (114,122).'),
    S('talk', N('pay_dun00', 16, 30, 'Livro da Ilusão Vol. 1', '4_ENERGY_BLUE'), [
        ["As páginas se abrem e uma voz sussurra o primeiro capítulo da fé."]],
      goal='Ler o Livro da Ilusão Vol. 1 em pay_dun00 (16,30).'),
    S('talk', N('orcsdun01', 93, 169, 'Livro da Ilusão Vol. 2', '4_ENERGY_BLUE'), [
        ["O segundo capítulo fala da paciência. A voz pede que você siga para o Monastério."]],
      goal='Ler o Livro da Ilusão Vol. 2 em orcsdun01 (93,169).'),
    S('kill', N('gl_church', 299, 292, 'Livro da Ilusão Vol. 3', '4_ENERGY_BLUE'), [
        ["O terceiro livro pede uma purificação: ^FF000030 monstros^000000 deste mapa precisam cair."]],
      goal='Matar 30 monstros em gl_church e voltar ao Livro Vol. 3.', mobs=[], n=30, what='monstros', maps=['gl_church']),
    S('boss', N('gl_church', 299, 292, 'Livro da Ilusão Vol. 3', '4_ENERGY_BLUE'), [
        ["A última provação: a ^FF0000Dark Illusion^000000 surge das páginas.",
         "Fique de pé e a derrote."]],
      goal='Derrotar a Dark Illusion em gl_church.', mob=(1302, 'Dark Illusion'), mp='gl_church'),
    S('final', N('gl_church', 299, 292, 'Livro da Ilusão Vol. 3', '4_ENERGY_BLUE'), [
        ["A ilusão se dissipou. A fé que resta em você é de aço."]],
      goal='Falar com o Livro Vol. 3 para virar Cardinal.'),
])

# ------------------------------------------------------------------ Meister
maura = N('verus04', 214, 251, 'Maura', '4_F_01')
Q('J4_MS', 'Job_Meister', 'Meister', J('Mechanic'), [
    S('talk', N('yuno', 112, 208, 'Roday', '4_M_SAGE_A'), [
        ["Um Mechanic de verdade! Em Verus há uma pesquisadora, a Maura, que procura alguém como você.",
         "Ela fica em ^0000FFverus04 (214,251)^000000."]],
      goal='Falar com o Roday em yuno (112,208).'),
    S('talk', maura, [["Ah... finalmente. Eu pesquiso Juperos há anos."], ["Preciso de ajuda para ver os rastros do fogo-fátuo."]],
      goal='Falar com a Maura em verus04 (214,251).'),
    S('talk', maura, [["Os rastros estão por perto. Procure-os ao redor de mim, três deles."]],
      goal='Falar de novo com a Maura em verus04 (214,251).'),
    S('talk', N('verus04', 217, 251, 'Rastro do Fogo-Fátuo A', '4_ENERGY_RED'), [["Você sente um calor residual. Um dos rastros."]],
      goal='Investigar o Rastro A (verus04 217,251).'),
    S('talk', N('verus04', 217, 254, 'Rastro do Fogo-Fátuo B', '4_ENERGY_RED'), [["Mais um rastro. A energia segue na mesma direção."]],
      goal='Investigar o Rastro B (verus04 217,254).'),
    S('talk', N('verus04', 211, 254, 'Rastro do Fogo-Fátuo C', '4_ENERGY_RED'), [["O último rastro apontando para o Portão da Verdade."]],
      goal='Investigar o Rastro C (verus04 211,254).'),
    S('boss', N('verus04', 214, 255, 'Portão da Verdade', '4_ENERGY_BLUE'), [
        ["O portão se abre e um guardião de Juperos acorda: ^FF0000Stormy Knight^000000. Derrote-o."]],
      goal='Derrotar o guardião no Portão da Verdade (verus04 214,255).', mob=(1251, 'Stormy Knight'), mp='verus04'),
    S('final', maura, [["Você abriu o portão! Desça da Madogear se estiver montado.", "Receba: ^FF0000Meister^000000."]],
      goal='Falar com a Maura para virar Meister.'),
])

# ------------------------------------------------------------------ Imperial Guard
kk = N('prt_castle', 181, 10, 'Cavaleiro do Rei', '4_M_RASWORD')
Q('J4_IG', 'Job_Imperial_Guard', 'Imperial Guard', J('Royal_Guard'), [
    S('talk', kk, [["Royal Guard, o rei precisa de quem prove a lealdade. Quer aceitar o desafio?",
                    "Procure o ^0000FFCavaleiro da Devoção^000000 em ^0000FFprontera (58,364)^000000 e o ^0000FFCavaleiro do Armamento^000000 em ^0000FFprontera (277,354)^000000."]],
      goal='Falar com o Cavaleiro do Rei em prt_castle (181,10).'),
    S('talk', N('prontera', 58, 364, 'Cavaleiro da Devoção', '4_M_RASWORD'), [["Fé e lealdade. Vá e siga o seu caminho."]],
      goal='Falar com o Cavaleiro da Devoção em prontera (58,364).'),
    S('talk', N('prontera', 277, 354, 'Cavaleiro do Armamento', '4_M_RASWORD'), [["Fé e lealdade, nada mais. Volte ao palácio."]],
      goal='Falar com o Cavaleiro do Armamento em prontera (277,354).'),
    S('boss', kk, [["Agora o torneio. Primeiro, o ^FF0000Cavaleiro da Devoção^000000 (Corrupted Abysmal Knight)."]],
      goal='Derrotar o primeiro cavaleiro em prt_castle.', mob=(2470, 'Cavaleiro da Devoção'), mp='prt_castle'),
    S('boss', kk, [["Bem. Agora o ^FF0000Cavaleiro do Armamento^000000 (Stormy Knight)."]],
      goal='Derrotar o segundo cavaleiro em prt_castle.', mob=(1251, 'Cavaleiro do Armamento'), mp='prt_castle'),
    S('final', kk, [["Dois cavaleiros derrotados. Você é um ^FF0000Imperial Guard^000000."]],
      goal='Falar com o Cavaleiro do Rei para virar Imperial Guard.'),
])

# ------------------------------------------------------------------ Biolo
aldina = N('verus04', 157, 165, 'Aldina', '4_F_01')
gregor = N('verus04', 53, 263, 'Gregor', '4_M_SAGE_A')
Q('J4_BL', 'Job_Biolo', 'Biolo', J('Genetic'), [
    S('talk', aldina, [["Um Genetic! Preciso de ajuda para um experimento. Primeiro, reúna material no lixão ao sul, em ^0000FFverus04 (28,115)^000000."]],
      goal='Falar com a Aldina em verus04 (157,165).'),
    S('give', N('verus04', 28, 115, 'Lixo Empilhado', '4_SOIL'), [["Você remexe no lixo e encontra pano preto, uma bolsa de agulhas e carvão."]],
      goal='Remexer o Lixo Empilhado em verus04 (28,115).', give=[(7205, 20), (7213, 1), (6251, 10)]),
    S('talk', aldina, [["Você achou o material. Agora vá ao Laboratório do Biólogo em ^0000FFverus04 (53,263)^000000. O Gregor está lá."]],
      goal='Voltar à Aldina em verus04 (157,165).'),
    S('items', gregor, [["O Gregor pede: 10 Tangled Chain, 10 Coral Reef, 1 Branch of Dead Tree e 10 Beautiful Flower."]],
      goal='Levar ao Gregor: 10 Tangled Chain, 10 Coral Reef, 1 Branch of Dead Tree e 10 Beautiful Flower.',
      items=[(7221, 10), (7013, 10), (604, 1), (6511, 10)]),
    S('talk', N('verus04', 51, 268, 'Estante de Livros', '4_SOIL'), [["Você sacode a poeira e lê os livros. Gregor autoriza o uso da mesa."]],
      goal='Ler a Estante de Livros em verus04 (51,268).'),
    S('final', gregor, [["Você usou a mesa limpa e pegou a incubadora de mandrágora. Receba: ^FF0000Biolo^000000."]],
      goal='Falar com o Gregor para virar Biolo.'),
])

# ------------------------------------------------------------------ Abyss Chaser
vicente = N('rachel', 123, 59, 'Vicente', '4_M_CHAOS')
Q('J4_AC', 'Job_Abyss_Chaser', 'Abyss Chaser', J('Shadow_Chaser'), [
    S('talk', vicente, [["O Ateliê das Sombras precisa de um Shadow Chaser. Procure a ^0000FFJulie^000000 no mercado a sudoeste de Rachel."]],
      goal='Falar com o Vicente em rachel (123,59).'),
    S('talk', N('rachel', 54, 48, 'Julie', '4_F_IU'), [["As crianças sumiram. Procure a ^0000FFMulie^000000 em ^0000FFve_fild02 (53,189)^000000."]],
      goal='Falar com a Julie em rachel (54,48).'),
    S('talk', N('ve_fild02', 53, 189, 'Mulie', '4_F_IU'), [["Eu e o Peter vimos uma sombra. Corremos! Veja em ^0000FFve_fild01 (54,187)^000000."]],
      goal='Falar com a Mulie em ve_fild02 (53,189).'),
    S('talk', N('ve_fild01', 54, 187, 'Sombra Pálida', '1_SHADOW_NPC'), [["Uma sombra quase transparente. Volte ao Vicente."]],
      goal='Investigar a Sombra Pálida em ve_fild01 (54,187).'),
    S('items', vicente, [["O Vicente precisa de 5 Dark Crystal e 20 Piece of Darkness para firmar a sombra."]],
      goal='Levar ao Vicente: 5 Dark Crystal (Crystal of Darkness) e 20 Piece of Darkness.', items=[(7799, 5), (6089, 20)]),
    S('talk', N('ve_fild05', 313, 110, 'Doomk', '4_M_HUMAN_01'), [["Eu sou o Doomk. A sombra está por perto. Vá até a árvore a oeste."]],
      goal='Falar com o Doomk em ve_fild05 (313,110).'),
    S('boss', N('ve_fild05', 310, 108, 'Sombra', '1_SHADOW_NPC'), [["A sombra manipula um possuído a atacar você. Derrote-o."]],
      goal='Derrotar o possuído da sombra em ve_fild05.', mob=(1302, 'Possuído'), mp='ve_fild05'),
    S('final', N('ve_fild05', 310, 108, 'Sombra', '1_SHADOW_NPC'), [["A sombra reconhece você. Você é o ^FF0000Abyss Chaser^000000."]],
      goal='Falar com a Sombra para virar Abyss Chaser.'),
])

# ------------------------------------------------------------------ Elemental Master
elma = N('gef_tower', None, None, 'Elma', '4_F_01')
Q('J4_EM', 'Job_Elemental_Master', 'Elemental Master', J('Sorcerer'), [
    S('talk', elma, [["No topo da Torre de Geffen, a Elma observa os magos. Sorcerer, a prova é de domínio dos elementos."],
                     ["Vá a Varmundt (^0000FFba_pw01^000000) e toque na Pedra de Mana Potente."]],
      goal='Falar com a Elma no topo da Torre de Geffen (gef_tower).'),
    S('kill', N('ba_pw01', 140, 140, 'Pedra de Mana Potente', '4_ENERGY_BLUE'), [["A pedra pulsa. Mate ^FF000010 Spell Addicted Dolor^000000 e ^FF000010 Released Spell^000000 por perto."]],
      goal='Matar 10 Spell Addicted Dolor e 10 Released Spell em ba_pw01.', mobs=[20689, 20690], n=20, what='Dolor/Spell', maps=['ba_pw01']),
    S('kill', N('ba_maison', 170, 99, 'Estante de Mana Potente', '4_SOIL'), [["A estante vibra. Mate ^FF000010 Roaming Spellbook^000000."]],
      goal='Matar 10 Roaming Spellbook em ba_maison.', mobs=[20684], n=10, what='Roaming Spellbook', maps=['ba_maison']),
    S('boss', N('ba_maison', 172, 99, 'Guardião do Elemento', '4_ENERGY_BLUE'), [["Os elementos tomam forma. Derrote o ^FF0000Abysmal Knight^000000 que os controla."]],
      goal='Derrotar o guardião dos elementos em ba_maison.', mob=(1219, 'Guardião'), mp='ba_maison'),
    S('final', N('ba_maison', 172, 99, 'Guardião do Elemento', '4_ENERGY_BLUE'), [["Os elementos aceitam você: ^FF0000Elemental Master^000000."]],
      goal='Falar com o Guardião do Elemento para virar Elemental Master.'),
])

# ------------------------------------------------------------------ Inquisitor
einhar = N('prt_monk', 97, 214, 'Einhar', '4_M_CHAOS')
Q('J4_IQ', 'Job_Inquisitor', 'Inquisitor', J('Sura'), [
    S('talk', N('prontera', 107, 218, 'Atendente da Hospedaria', '4_F_01'), [["Um monge de verdade! A hóspede ^0000FFSeriang^000000 está no andar de cima."]],
      goal='Falar com o Atendente em prontera (107,218).'),
    S('talk', N('prontera', 109, 218, 'Seriang', '4_F_IU'), [["O Einhar precisa de você. Ele está em ^0000FFprt_fild03 (360,272)^000000."]],
      goal='Falar com a Seriang em prontera (109,218).'),
    S('talk', N('prt_fild03', 360, 272, 'Einhar', '4_M_CHAOS'), [["Siga-me ao Monastério de Prontera, em ^0000FFprt_monk (97,214)^000000. Quatro selos precisam ser quebrados."]],
      goal='Falar com o Einhar em prt_fild03 (360,272).'),
    S('boss', einhar, [["Os selos Nied, Is, Siegel e Wyn caem. O ^FF0000Baphomet^000000 desperta (1 de 3)."]],
      goal='Derrotar o Baphomet (1 de 3) em prt_monk.', mob=(1039, 'Baphomet'), mp='prt_monk'),
    S('boss', einhar, [["Mais uma vez. O ^FF0000Baphomet^000000 retorna (2 de 3)."]],
      goal='Derrotar o Baphomet (2 de 3) em prt_monk.', mob=(1039, 'Baphomet'), mp='prt_monk'),
    S('boss', einhar, [["A terceira e última vez. O ^FF0000Baphomet^000000 (3 de 3)."]],
      goal='Derrotar o Baphomet (3 de 3) em prt_monk.', mob=(1039, 'Baphomet'), mp='prt_monk'),
    S('final', einhar, [["Três vezes, três provas. Receba: ^FF0000Inquisitor^000000."]],
      goal='Falar com o Einhar para virar Inquisitor.'),
])

# ------------------------------------------------------------------ Troubadour / Trouvere
def trov(var, final, title, jobs, start, extra_pages):
    fol = N('odin_tem03', 193, 301, 'Folclorista', '4_M_SAGE_A')
    Q(var, final, title, jobs, [
        S('talk', start, extra_pages, goal='Falar com o ' + start.name + '.'),
        S('talk', fol, [["Eu sou o Folclorista. Preciso de três Peças de Inspiração e três Peças de Emoção para reunir a canção."]],
          goal='Falar com o Folclorista em odin_tem03 (193,301).'),
        S('kill', fol, [["Primeiro, a Inspiração: cace ^FF000020 monstros^000000 de nível alto (Loli Ruri, Bloody Murderer, Gibbet)."]],
          goal='Matar 20 Loli Ruri / Bloody Murderer / Gibbet.', mobs=[1505, 1507, 1503], n=20, what='Loli Ruri/Murderer/Gibbet'),
        S('kill', fol, [["Segunda peça: ^FF000015 monstros de fogo^000000 do Thor Volcano (Salamander, Kasa)."]],
          goal='Matar 15 Salamander / Kasa.', mobs=[1831, 1833], n=15, what='Salamander/Kasa'),
        S('kill', fol, [["Terceira: ^FF000010 criaturas do abismo^000000 (Acidus, Ferus)."]],
          goal='Matar 10 Acidus / Ferus.', mobs=[1713, 1716, 1757, 1759, 3178, 3179, 1714, 1717, 1758, 1760, 2832], n=10, what='Acidus/Ferus'),
        S('talk', N('prt_church', 94, 116, 'Seguidor', '4_M_BELIEVER02'), [["Cada voz guarda uma emoção. Escute a minha: alegria no coro."]],
          goal='Falar com o Seguidor em prt_church (94,116).'),
        S('talk', N('comodo', 47, 85, 'Estátua Que Aguarda', '4_ENERGY_BLUE'), [["A estátua guarda a emoção da espera."]],
          goal='Falar com a Estátua Que Aguarda em comodo (47,85).'),
        S('talk', N('payon', 62, 157, 'Contador de Histórias', '4_M_LAZY'), [["A terceira emoção: o fim de toda história é um recomeço."]],
          goal='Falar com o Contador de Histórias em payon (62,157).'),
        S('boss', fol, [["Com seis peças, o Guardião desperta. Derrote 3 ^FF0000Guardian Stone^000000 no templo."]],
          goal='Destruir 3 Guardian Stone em odin_tem03.', mob=(1907, 'Guardian Stone'), mp='odin_tem03', count=3),
        S('final', N('odin_tem03', 195, 301, 'Primavera da Árvore Guardiã', '4_ENERGY_BLUE'), [["A canção se completou. Receba: ^FF0000" + title + "^000000."]],
          goal='Falar com a Primavera da Árvore Guardiã em odin_tem03 (195,301).'),
    ])


trov('J4_TB', 'Job_Troubadour', 'Troubadour', J('Minstrel'), N('lighthalzen', 186, 124, 'Entregador de Panfletos', '4_M_HUMAN_01'),
     [["Um Minstrel! Procure o Folclorista no Odin Temple F3, em ^0000FFodin_tem03 (193,301)^000000."]])
trov('J4_TV', 'Job_Trouvere', 'Trouvere', J('Wanderer'), N('comodo', 142, 165, 'Chefe da Maçã Dourada', '4_M_HUMAN_01'),
     [["Uma Wanderer! Procure o Folclorista no Odin Temple F3, em ^0000FFodin_tem03 (193,301)^000000."]])

# ------------------------------------------------------------------ Sky Emperor
eunha = N('mjolnir_03', 283, 252, 'Eunha', '4_M_CHAOS')
Q('J4_SE', 'Job_Sky_Emperor', 'Sky Emperor', J('Star_Emperor'), [
    S('talk', N('payon', 215, 202, 'Placa', '4_ENERGY_BLUE'), [["A placa indica: Eunha espera em ^0000FFmjolnir_03 (283,252)^000000."]],
      goal='Ler a Placa em payon (215,202).'),
    S('talk', eunha, [["Estrela do Imperador, há pessoas aflitas em Veins. Vá até lá."]], goal='Falar com o Eunha em mjolnir_03 (283,252).'),
    S('items', N('veins', 236, 110, 'Pessoa Aflita', '4_M_HUMAN_01'), [["Preciso de 3 Sticky Poison, 3 Root of Maneater e 20 Blossom of Maneater."]],
      goal='Levar à Pessoa Aflita em veins (236,110): 3 Sticky Poison, 3 Root of Maneater, 20 Blossom of Maneater.',
      items=[(7565, 3), (1033, 3), (1032, 20)]),
    S('kill', N('einbech', 155, 243, 'Pessoa Aflita', '4_M_HUMAN_01'), [["Preciso que você mate ^FF000010 White Mineral^000000 na mina de Einbech."]],
      goal='Matar 10 White Mineral em ein_dun02.', mobs=[20596], n=10, what='White Mineral'),
    S('talk', N('einbech', 155, 243, 'Pessoa Aflita', '4_M_HUMAN_01'), [["Obrigado! Vá a Morroc falar com o Homem Aflito em ^0000FFmorocc (235,73)^000000."]],
      goal='Falar de novo com a Pessoa Aflita em einbech (155,243).'),
    S('needle', N('morocc', 235, 73, 'Homem Aflito', '4_M_HUMAN_01'), [["Perdi uma agulha no deserto. Procure nos cinco pontos marcados: ^0000FFmoc_fild12 (230,227)^000000, ^0000FFmoc_fild12 (233,61)^000000, ^0000FFmoc_fild18 (127,222)^000000, ^0000FFmoc_fild18 (312,191)^000000 e ^0000FFmoc_fild17 (218,258)^000000."]],
      goal='Achar a agulha em um dos cinco pontos do deserto de Morroc e devolver ao Homem Aflito.',
      spots=[('moc_fild12', 230, 227), ('moc_fild12', 233, 61), ('moc_fild18', 127, 222), ('moc_fild18', 312, 191), ('moc_fild17', 218, 258)]),
    S('boss', eunha, [["Heeun apareceu. Derrote-o: ^FF0000Abysmal Knight^000000."]], goal='Derrotar o Heeun (Abysmal Knight) em mjolnir_03.',
      mob=(1219, 'Heeun'), mp='mjolnir_03'),
    S('final', eunha, [["Você venceu o Heeun. Receba: ^FF0000Sky Emperor^000000."]], goal='Falar com o Eunha para virar Sky Emperor.'),
])

# ------------------------------------------------------------------ Soul Ascetic
JON = N('pay_fild05', None, None, 'Jonchosa', '4_M_CHAOS')
Q('J4_SA', 'Job_Soul_Ascetic', 'Soul Ascetic', J('Soul_Reaper'), [
    S('talk', N('payon', 195, 119, 'Atendente', '4_M_HUMAN_01'), [["Um Soul Reaper! O mestre Banyak está logo ao lado."]],
      goal='Falar com o Atendente em payon (195,119).'),
    S('talk', N('payon', 197, 119, 'Banyak', '4_M_SAGE_A'), [["Siga a trilha ao leste: a cabana, o portal, o quadro da paisagem. O Jonchosa espera em ^0000FFpay_fild05^000000."]],
      goal='Falar com o Banyak em payon (197,119).'),
    S('talk', JON, [["Eu sou o Jonchosa. Primeiro, o filhote de lobo."]],
      goal='Falar com o Jonchosa em pay_fild05.'),
    S('boss', JON, [["Um filhote surge. Não o ataque de frente... mas aqui, só há luta."]],
      goal='Derrotar o Baby Desert Wolf em pay_fild05.', mob=(1107, 'Filhote de Lobo'), mp='pay_fild05'),
    S('boss', JON, [["Agora o ^FF0000Eddga^000000."]],
      goal='Derrotar o Eddga em pay_fild05.', mob=(1115, 'Eddga'), mp='pay_fild05'),
    S('boss', JON, [["Por fim, ^FF0000Seo^000000 (Phantom Wolf)."]],
      goal='Derrotar o Seo (Phantom Wolf) em pay_fild05.', mob=(21307, 'Seo'), mp='pay_fild05'),
    S('final', JON, [["Você enfrentou os três. Receba: ^FF0000Soul Ascetic^000000."]],
      goal='Falar com o Jonchosa para virar Soul Ascetic.'),
])

# ------------------------------------------------------------------ Night Watch (sem guia oficial)
Q('J4_NW', 'Job_Night_Watch', 'Night Watch', J('Rebellion'), [
    S('talk', N('einbech', None, None, 'Capitão da Vigília', '4_M_EIN_SOLDIER'), [
        ["Rebelde, a vigília noturna de Einbech precisa de gente de confiança.",
         "O guia oficial dessa quest não tem os passos publicados, então esta é uma versão do servidor."]],
      goal='Falar com o Capitão da Vigília em einbech.'),
    S('items', N('einbech', None, None, 'Capitão da Vigília', '4_M_EIN_SOLDIER'), [["Traga as peças para a vigília: 10 Tangled Chain e 10 Coral Reef."]],
      goal='Levar ao Capitão: 10 Tangled Chain e 10 Coral Reef.', items=[(7221, 10), (7013, 10)]),
    S('boss', N('einbech', None, None, 'Capitão da Vigília', '4_M_EIN_SOLDIER'), [["Um intruso invadiu a mina. Derrote o ^FF0000Stormy Knight^000000."]],
      goal='Derrotar o Stormy Knight em einbech.', mob=(1251, 'Stormy Knight'), mp='einbech'),
    S('final', N('einbech', None, None, 'Capitão da Vigília', '4_M_EIN_SOLDIER'), [["A vigília aceita você: ^FF0000Night Watch^000000."]],
      goal='Falar com o Capitão da Vigília para virar Night Watch.'),
])

# ------------------------------------------------------------------ Shinkiro / Shiranui
for var, final, title, jobs in (('J4_SK', 'Job_Shinkiro', 'Shinkiro', J('Kagerou')), ('J4_SR', 'Job_Shiranui', 'Shiranui', J('Oboro'))):
    seo = N('amatsu', 82, 118, 'Seoyeon', '4_F_IU')
    ye = N('ama_dun02', None, None, 'Rastro de Yeongwi', '4_ENERGY_BLUE')
    Q(var, final, title, jobs, [
        S('talk', seo, [["Eu sou a Seoyeon. Preciso que você limpe as masmorras de Amatsu: o Labirinto de Tatame, a Floresta Subterrânea e o Santuário Subterrâneo."]],
          goal='Falar com a Seoyeon em amatsu (82,118).'),
        S('kill', seo, [["Mate ^FF0000100 monstros^000000 nas três masmorras de Amatsu."]],
          goal='Matar 100 monstros em ama_dun01, ama_dun02 e ama_dun03.', mobs=[], n=100, what='monstros', maps=['ama_dun01', 'ama_dun02', 'ama_dun03']),
        S('talk', seo, [["Agora procure os Rastros de Yeongwi na Floresta Subterrânea (^0000FFama_dun02^000000)."]],
          goal='Voltar à Seoyeon em amatsu (82,118).'),
        S('talk', ye, [["Os rastros se agitam. Yeongwi aparece e aceita o seu desafio."]],
          goal='Falar com o Rastro de Yeongwi em ama_dun02.'),
        S('boss', ye, [["Derrote o ^FF0000Phantom Wolf^000000 (Yeongwi)."]], goal='Derrotar o Yeongwi (Phantom Wolf) em ama_dun02.',
          mob=(21307, 'Yeongwi'), mp='ama_dun02'),
        S('final', ye, [["O rastro se acalma. Receba: ^FF0000" + title + "^000000."]], goal='Falar com o Rastro de Yeongwi para virar ' + title + '.'),
    ])

# ------------------------------------------------------------------ Spirit Handler
chulho = N('pay_fild09', 108, 346, 'Barulho Suspeito', '4_ENERGY_BLUE')
Q('J4_SH', 'Job_Spirit_Handler', 'Spirit Handler', J('Summoner'), [
    S('talk', N('payon', 165, 116, 'Quadro de Pedidos', '4_ENERGY_BLUE'), [["Um pedido: o carpinteiro Firewood perdeu uma ferramenta. Fale com ele em ^0000pay_fild08 (157,129)^000000."]],
      goal='Ler o Quadro de Pedidos em payon (165,116).'),
    S('talk', N('payon', 252, 297, 'Atendente da Loja', '4_M_HUMAN_01'), [["O Firewood está atrás de ajuda. Ele está na floresta ao norte."]],
      goal='Falar com o Atendente da Loja em payon (252,297).'),
    S('talk', N('pay_fild08', 157, 129, 'Carpinteiro Firewood', '4_M_HUMAN_01'), [["Minha ferramenta quebrou. Procure rastros bagunçados pela floresta: pay_fild08 e pay_fild09."]],
      goal='Falar com o Carpinteiro Firewood em pay_fild08 (157,129).'),
    S('talk', N('pay_fild08', 153, 116, 'Rastro Bagunçado 1', '4_SOIL'), [["Pegadas de algo pequeno."]], goal='Investigar o Rastro 1 (pay_fild08 153,116).'),
    S('talk', N('pay_fild08', 137, 88, 'Rastro Bagunçado 2', '4_SOIL'), [["Mais pegadas, rumo ao leste."]], goal='Investigar o Rastro 2 (pay_fild08 137,88).'),
    S('talk', N('pay_fild08', 165, 68, 'Rastro Bagunçado 3', '4_SOIL'), [["As pegadas somem na grama."]], goal='Investigar o Rastro 3 (pay_fild08 165,68).'),
    S('talk', N('pay_fild08', 214, 89, 'Rastro Bagunçado 4', '4_SOIL'), [["Uma pista: migalhas de comida."]], goal='Investigar o Rastro 4 (pay_fild08 214,89).'),
    S('talk', N('pay_fild09', 31, 87, 'Rastro Bagunçado 5', '4_SOIL'), [["O último rastro leva a um som estranho a leste."]], goal='Investigar o Rastro 5 (pay_fild09 31,87).'),
    S('items', N('pay_fild08', 155, 128, 'Ferramenta Quebrada', '4_SOIL'), [["O Firewood pede um morango como oferenda à criatura."]],
      goal='Entregar 1 Strawberry na Ferramenta Quebrada em pay_fild08 (155,128).', items=[(578, 1)]),
    S('talk', N('payon', 232, 158, 'Pilha de Comida', '4_SOIL'), [["A comida desapareceu. O culpado está a leste."]], goal='Visitar a Pilha de Comida em payon (232,158).'),
    S('talk', chulho, [["Você abre a porta e entra. Chulho espera lá dentro."]], goal='Falar com o Barulho Suspeito em pay_fild09 (108,346).'),
    S('boss', chulho, [["Chulho invoca um monstro. Derrote-o."]], goal='Derrotar o monstro do Chulho em pay_fild09.',
      mob=(1013, 'Monstro de Chulho'), mp='pay_fild09'),
    S('boss', chulho, [["Agora o guarda e o Hyeonrok. Derrote-o."]], goal='Derrotar o monstro do Hyeonrok em pay_fild09.',
      mob=(1013, 'Monstro de Hyeonrok'), mp='pay_fild09'),
    S('final', chulho, [["Você lê a carta. Receba: ^FF0000Spirit Handler^000000."]], goal='Falar com o Barulho Suspeito para virar Spirit Handler.'),
])

# ------------------------------------------------------------------ Hyper Novice
Q('J4_HN', 'Job_Hyper_Novice', 'Hyper Novice', J('Super_Novice'), [
    S('talk', N('aldebaran', 110, 69, 'Grape', '4_F_IU'), [["Eu sou a Grape. Aceita o desafio do Hyper Novice? Há oito memórias e um quiz no fim."]],
      goal='Falar com a Grape em aldebaran (110,69).'),
    S('quiz', N('aldebaran', 110, 69, 'Grape', '4_F_IU'), [["Responda ao quiz da Grape:"]],
      goal='Responder ao quiz da Grape em aldebaran (110,69).'),
    S('final', N('aldebaran', 110, 69, 'Grape', '4_F_IU'), [["Você viu tudo. Receba: ^FF0000Hyper Novice^000000."]], goal='Falar com a Grape para virar Hyper Novice.'),
])

# =============================================================== geracao
HEAD = '''//===== Quests de 4a classe (todas, menos Shadow Cross) ==========
//= Gerado por tools/gen_quarta.py. Segue os guias do iRO Wiki, sem instancias:
//= as lutas acontecem no proprio mapa, com monstros do servidor.
//= Requisitos: Base 200, Job 60 (70 recomendado), 3a classe correspondente.
//= Variaveis por quest: J4_XX (etapa), J4_XX_K (abates), J4_XX_B (chefe), J4_XX_T (hora).
//============================================================
'''


def cond(q):
    return '(' + ' || '.join('Class == ' + j for j in q['jobs']) + ')'


def goal_of(q, i):
    return q['steps'][i]['goal']


def emit():
    out = [HEAD]
    # verificacoes
    for q in QUESTS:
        for s in q['steps']:
            for it in s.get('items', []):
                assert it[0] in ITEMS, (q['var'], it)
            for it in s.get('give', []):
                assert it[0] in ITEMS, (q['var'], it)
            if 'mob' in s:
                assert s['mob'][0] in MOBS, (q['var'], s['mob'])
            for m in s.get('mobs', []):
                assert m in MOBS, (q['var'], m)
    # listener de abates
    out.append('-\tscript\tQuartaClasseKill\t-1,{\nOnInit:\n\tend;\n')
    out.append('OnNPCKillEvent:')
    out.append('\t.@map$ = strcharinfo(3);')
    for q in QUESTS:
        v = q['var']
        for i, s in enumerate(q['steps']):
            if s['kind'] != 'kill':
                continue
            c = [v + ' == ' + str(i)]
            if s['mobs']:
                c.append('(' + ' || '.join('killedrid == ' + str(m) for m in s['mobs']) + ')')
            if s.get('maps'):
                c.append('(' + ' || '.join('.@map$ == "' + m + '"' for m in s['maps']) + ')')
            out.append('\tif (%s) { if (%s_K < %d) { %s_K++; dispbottom "[%s] %s: " + %s_K + "/%d"; } }' %
                       (' && '.join(c), v, s['n'], v, q['title'], s['what'], v, s['n']))
    out.append('\tend;\n}\n')

    for q in QUESTS:
        v, T = q['var'], q['title']
        steps = q['steps']
        # agrupar por NPC
        groups = {}
        order = []
        for i, s in enumerate(steps):
            k = s['npc'].key()
            if k not in groups:
                groups[k] = []
                order.append(k)
            groups[k].append(i)
        npcn = {}
        for gi, k in enumerate(order):
            npcn[k] = '%s#%s%d' % (steps[groups[k][0]]['npc'].name, v.lower(), gi)
        out.append('// ---------------- ' + T + ' ----------------')
        for gi, k in enumerate(order):
            idxs = groups[k]
            n = steps[idxs[0]]['npc']
            nm = npcn[k]
            lines = []
            lines.append('%s,%d,%d,%d\tscript\t%s\t%s,{' % (n.mp, n.x, n.y, n.d, nm, n.spr))
            first = idxs[0]
            lines.append('\tmes "[%s]";' % esc(n.name))
            lines.append('\tif (Class == %s) {' % q['final'])
            lines.append('\t\tmes "Você já completou esta jornada.";\n\t\tclose;\n\t}')
            lines.append('\tif (!%s) {' % cond(q))
            lines.append('\t\tmes "...";\n\t\tmes "Esta questão é só para %s." ;\n\t\tclose;\n\t}' % '/'.join(['quem trilhou o caminho do ' + T]))
            if first == 0:
                lines.append('\tif (%s == 0 && (BaseLevel < 200 || JobLevel < 60)) {' % v)
                lines.append('\t\tmes "Você ainda não está pronto.";\n\t\tmes "Preciso de ^FF0000Base 200^000000 e ^FF0000Job 60^000000 (70 recomendado).";\n\t\tclose;\n\t}')
            if first > 0:
                lines.append('\tif (%s < %d) {' % (v, first))
                lines.append('\t\tmes "Você ainda não chegou até mim.";\n\t\tmes "Próximo passo: ^0000FF" + callfunc("F_%s_Goal") + "^000000";\n\t\tclose;\n\t}' % v.title().replace('_', ''))
            for i in idxs:
                s = steps[i]
                body = []
                for pg in s['pages']:
                    for ln in pg:
                        body.append('\t\tmes "%s";' % esc(ln))
                    body.append('\t\tnext;')
                    body.append('\t\tmes "[%s]";' % esc(n.name))
                # remover ultimo next/mes
                if body:
                    body = body[:-2]
                lines.append('\tif (%s == %d) {' % (v, i))
                kind = s['kind']
                if kind == 'talk':
                    lines += body
                    lines.append('\t\t%s = %d;' % (v, i + 1))
                    lines.append('\t\tnext;\n\t\tmes "[%s]";\n\t\tmes "Próximo passo: ^0000FF%s^000000";' % (esc(n.name), esc(steps[i + 1]['goal'])))
                    lines.append('\t\tclose;')
                elif kind == 'give':
                    lines += body
                    lines.append('\t\tif (!checkweight(%d,1)) { next; mes "[%s]"; mes "Você está carregando coisas demais."; close; }' % (s['give'][0][0], esc(n.name)))
                    for (it, q_) in s['give']:
                        lines.append('\t\tgetitem %d,%d;' % (it, q_))
                    lines.append('\t\t%s = %d;' % (v, i + 1))
                    lines.append('\t\tnext;\n\t\tmes "[%s]";\n\t\tmes "Próximo passo: ^0000FF%s^000000";\n\t\tclose;' % (esc(n.name), esc(steps[i + 1]['goal'])))
                elif kind == 'items':
                    lines += body
                    chk = ' || '.join('countitem(%d) < %d' % (it, q_) for it, q_ in s['items'])
                    lst = ', '.join('%d x ^0000FF%s^000000' % (q_, ITEMS[it].replace('_', ' ')) for it, q_ in s['items'])
                    lines.append('\t\tnext;\n\t\tmes "[%s]";' % esc(n.name))
                    lines.append('\t\tif (%s) {' % chk)
                    lines.append('\t\t\tmes "Ainda faltam itens. Preciso de: %s.";' % lst)
                    lines.append('\t\t\tclose;\n\t\t}')
                    for it, q_ in s['items']:
                        lines.append('\t\tdelitem %d,%d;' % (it, q_))
                    lines.append('\t\t%s = %d;' % (v, i + 1))
                    lines.append('\t\tmes "Tudo certo. Itens entregues.";\n\t\tmes "Próximo passo: ^0000FF%s^000000";\n\t\tclose;' % esc(steps[i + 1]['goal']))
                elif kind == 'kill':
                    lines.append('\t\tif (%s_K == 0) {' % v)
                    lines += ['\t' + b for b in body]
                    lines.append('\t\t\tnext;\n\t\t\tmes "[%s]";' % esc(n.name))
                    lines.append('\t\t\tmes "Objetivo: ^FF0000%d %s^000000.";\n\t\t\tclose;\n\t\t}' % (s['n'], s['what']))
                    lines.append('\t\tif (%s_K < %d) {' % (v, s['n']))
                    lines.append('\t\t\tmes "Progresso: " + %s_K + "/%d (%s).";\n\t\t\tclose;\n\t\t}' % (v, s['n'], esc(s['what'])))
                    lines.append('\t\t%s_K = 0;\n\t\t%s = %d;' % (v, v, i + 1))
                    lines.append('\t\tmes "Missão cumprida!";\n\t\tmes "Próximo passo: ^0000FF%s^000000";\n\t\tclose;' % esc(steps[i + 1]['goal']))
                elif kind == 'boss':
                    mid, mnm = s['mob']
                    cnt = s.get('count', 1)
                    lines.append('\t\tif (%s_B == 2) {' % v)
                    lines.append('\t\t\t%s_B = 0;\n\t\t\t%s = %d;' % (v, v, i + 1))
                    lines.append('\t\t\tmes "Muito bem! Você venceu.";\n\t\t\tmes "Próximo passo: ^0000FF%s^000000";\n\t\t\tclose;\n\t\t}' % esc(steps[i + 1]['goal']))
                    lines.append('\t\tif (%s_B == 1 && gettimetick(2) - %s_T < 240) {' % (v, v))
                    lines.append('\t\t\tmes "Derrote ^FF0000%s^000000. Ele está por aqui.";\n\t\t\tclose;\n\t\t}' % esc(mnm))
                    lines += body
                    lines.append('\t\tclose2;')
                    lines.append('\t\t%s_B = 1;\n\t\t%s_T = gettimetick(2);\n\t\t%s_C = 0;' % (v, v, v))
                    assert s['mp'] == n.mp, (v, s['mp'], n.mp)
                    lines.append('\t\tareamonster "%s",%d,%d,%d,%d,"%s",%d,%d,strnpcinfo(0)+"::OnBoss%s";' % (n.mp, max(1, n.x - 6), max(1, n.y - 6), n.x + 6, n.y + 6, esc(mnm), mid, cnt, v))
                    lines.append('\t\tend;')
                elif kind == 'needle':
                    lines.append('\t\tif (%s_B == 2) {' % v)
                    lines.append('\t\t\t%s_B = 0;\n\t\t\t%s = %d;' % (v, v, i + 1))
                    lines.append('\t\t\tmes "Minha agulha! Obrigado, eu te sigo.";\n\t\t\tmes "Próximo passo: ^0000FF%s^000000";\n\t\t\tclose;\n\t\t}' % esc(steps[i + 1]['goal']))
                    lines += body
                    lines.append('\t\tclose;')
                elif kind == 'quiz':
                    lines += body
                    lines.append('\t\tnext;')
                    lines.append('\t\tmes "[%s]";\n\t\tmes "Qual afirmação é verdadeira?";' % esc(n.name))
                    lines.append('\t\tif (select("Todos eles começam como Novice:Todos nascem com 99 de Base:Super Novice não existe") != 1) { mes "Não é essa. Tente de novo."; close; }')
                    lines.append('\t\tnext;\n\t\tmes "[%s]";\n\t\tmes "De quem é esta memória?";' % esc(n.name))
                    lines.append('\t\tif (select("Windsor:Nodor:Kachua") != 2) { mes "Não é essa. Tente de novo."; close; }')
                    lines.append('\t\tnext;\n\t\tmes "[%s]";\n\t\tmes "Quem é o Sly (o astuto)?";' % esc(n.name))
                    lines.append('\t\tif (select("Deforte:Jade:Kachua") != 3) { mes "Não é essa. Tente de novo."; close; }')
                    lines.append('\t\t%s = %d;' % (v, i + 1))
                    lines.append('\t\tnext;\n\t\tmes "[%s]";\n\t\tmes "Acertou! Próximo passo: ^0000FF%s^000000";\n\t\tclose;' % (esc(n.name), esc(steps[i + 1]['goal'])))
                elif kind == 'final':
                    lines += body
                    lines.append('\t\tif (!checkweight(490087,1)) {\n\t\t\tnext;\n\t\t\tmes "[%s]";\n\t\t\tmes "Você está carregando coisas demais. Libere peso e volte.";\n\t\t\tclose;\n\t\t}' % esc(n.name))
                    lines.append('\t\tnext;')
                    lines.append('\t\t%s = 0;\n\t\t%s_K = 0;\n\t\t%s_B = 0;\n\t\t%s_T = 0;' % (v, v, v, v))
                    lines.append('\t\tgetitem 490087,1;\n\t\tjobchange %s;' % q['final'])
                    lines.append('\t\tmes "[%s]";\n\t\tmes "Parabéns, ^FF0000%s^000000!";\n\t\tclose;' % (esc(n.name), T))
                lines.append('\t}')
            lines.append('\tmes "Já cumpri a minha parte.";')
            lines.append('\tmes "Próximo passo: ^0000FF" + callfunc("F_%s_Goal") + "^000000";' % v.title().replace('_', ''))
            lines.append('\tclose;')
            # eventos de chefe
            bosses = [i for i in idxs if steps[i]['kind'] == 'boss']
            if bosses:
                lines.append('OnBoss%s:' % v)
                for i in bosses:
                    cnt = steps[i].get('count', 1)
                    lines.append('\tif (%s == %d && %s_B == 1) {' % (v, i, v))
                    if cnt > 1:
                        lines.append('\t\t%s_C++;\n\t\tif (%s_C < %d) { dispbottom "Monstro destruído: " + %s_C + "/%d"; end; }' % (v, v, cnt, v, cnt))
                    lines.append('\t\t%s_B = 2;\n\t\tdispbottom "[%s] Você venceu a luta. Volte a falar com o NPC.";\n\t\tend;\n\t}' % (v, T))
                lines.append('\tend;')
            lines.append('}')
            out.append('\n'.join(lines) + '\n')
        # NPCs de pontos de agulha
        for i, s in enumerate(steps):
            if s['kind'] == 'needle':
                for j, (mp, x, y) in enumerate(s['spots']):
                    out.append('%s,%d,%d,0\tscript\tPonto Marcado#%s%d\t4_SOIL,{\n'
                               '\tif (%s != %d) { mes "[Ponto Marcado]"; mes "Nada aqui."; close; }\n'
                               '\tif (getcharid(0) %% 5 != %d) { mes "[Ponto Marcado]"; mes "Você revira a areia, mas não há agulha aqui."; close; }\n'
                               '\tif (%s_B == 2) { mes "[Ponto Marcado]"; mes "Você já achou a agulha. Leve-a ao Homem Aflito."; close; }\n'
                               '\t%s_B = 2;\n\tmes "[Ponto Marcado]";\n\tmes "Você achou a agulha! Volte ao Homem Aflito em morocc (235,73).";\n\tclose;\n}\n'
                               % (mp, x, y, v.lower(), j, v, i, j, v, v))
        # funcao de objetivo atual
        out.append('function\tscript\tF_%s_Goal\t{' % v.title().replace('_', ''))
        for i, s in enumerate(steps):
            out.append('\tif (%s == %d) return "%s";' % (v, i, esc(s['goal'])))
        out.append('\treturn "Fale com o primeiro NPC da quest.";\n}\n')
    return '\n'.join(out)


print(emit())
