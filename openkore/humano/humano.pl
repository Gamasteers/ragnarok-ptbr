# humano - deixa os bots menos "quadrados":
#  1) ritmo de gente: pausas curtas e longas, emotes a esmo
#  3) vida na cidade: vende o loot, compra poção, passeia um pouco na cidade antes de voltar
#  4) fala: cumprimenta, comemora level up, agradece cura/buff
#  6) troca o mapa de caça conforme o nível
# config: humano 1
#         humano_maps  1:prt_fild08,12:prt_fild05,...   (nivel:mapa)
#         humano_shop  prt_in 126 76                     (NPC de utilidades: mapa x y)
#         humano_town  prontera,prt_in                   (mapas da cidade)
#         humano_bots  Lyra,Kael,...                     (outros bots: nao cumprimenta)
package humano;
our %radar;
my ($shopTrip, $shopCool) = (0, 0);
my %atributos = (Irene => '86 int, 40 vit, 30 dex, 99 int, 82 vit, 70 dex', Kael => '90 str, 90 vit, 70 dex, 60 agi', Tavi => '99 dex, 99 agi, 50 vit',
	Bruno => '99 str, 70 dex, 70 agi, 80 vit', Selene => '99 int, 90 dex, 60 vit', Lyra => '99 int, 90 dex, 60 vit');
our $classeOn = 0;   # fazendo a quest de 2a classe   # posicoes vindas do servidor (#pos)
use strict;
use Plugins;
use Globals qw($char %config $field $accountID %items_control %pickupitems $playersList $messageSender %talk %ai_v %mon_control %items_lut $questList $itemsList $storeList $npcsList $monstersList $portalsList @chars);
use Utils qw(distance);
use Log qw(message);
use Time::HiRes qw(time);
use AI;
use Misc qw(configModify createCharacter);
use Settings;
use Skill;

Plugins::register('humano', 'comportamento mais humano', \&unload);
# presentes do dono (troca/correio): estado
my @gathered;
my ($dealGave, $giftWin, $giftFrom, $mailGo, $mailNext, $mailOwner, $mailAt) = (0, 0, 0, 0, 0, 0, 0);
my $hooks = Plugins::addHooks(
	['start3', \&init],
	['charSelectScreen', \&onCharScreen],
	['AI_pre', \&tick],
	['AI_pre/manual', \&wakeTick],   # acorda da pausa (AI_pre nao roda em manual)
	['player_exist', \&onPlayer],
	['base_level_changed', \&onLevel],
	['packet_skilluse', \&onSkill],
	['packet_mapChange', \&onMap],
	['packet_sysMsg', sub { my $m = $_[1]{Msg}; $radar{$1} = { map => $2, x => $3, y => $4, t => time } if defined $m && $m =~ /#pos (\S+) (\S+) (\d+) (\d+)/; }],
	['npc_talk_responses', \&onJobMenu],
	['self_died', \&onDied],
	['npc_talk', \&onNpcTalk],
	['npc_talk_done', \&onNpcDone],
	['packet_sysMsg', \&onClasseSys],
	['item_gathered', \&onGathered],
	['complete_deal', \&onDealComplete],
	['packet_partyMsg', \&onHolyAsk],
	['cancelled_deal', sub { $dealGave = 0; }],
	['deal_you_added', sub { $dealGave = 1; }],
	['rodex_mail_list', \&onMailList],
	['packet_privMsg', \&onOwnerPM],
	['rodex_unread_mail', sub { $mailGo = time; }],     # o servidor avisa o bot quando chega carta nova (ou ao logar com carta pendente)
);
# conta nova sem personagem: cria o Aprendiz sozinho (so pro Clint, uma vez)
my $criouChar = 0;
sub onCharScreen {
	my (undef, $args) = @_;
	return if $criouChar || grep { $_ } @chars;
	return unless ($config{username} || '') =~ /^bot_clint(_M)?$/;
	$criouChar = 1;
	configModify('char', 0, 1);
	message "[humano] Conta sem personagem: criando Clint\n";
	$args->{return} = 2 if createCharacter(0, 'Clint', 1, 0, 'male');
}

sub unload { Plugins::delHooks($hooks); }

my @queue;               # [hora, comando]
my %greeted;             # nome => hora
my $lastThanks = 0;
my ($nextShort, $nextLong, $nextEmote, $lastMapCheck) = (0, 0, 0, 0);
my ($breakUntil, $breakHP) = (0, 0);
my ($lingerUntil, $lingerDone, $baseMap) = (0, 0, undef);
my %bots;
my %leilao;               # ids que valem leilao
my ($nextLeilao, $nextMail, $talkAt) = (0, 0, 0);
my $waitUntil = 0;
my ($noArrow, $arrowTp) = (0, 0);
my ($farShop, $farFollow) = (0, 0);   # sem flecha: vai de teleporte comprar e o lider nao puxa de volta
my %npcLeilao = (prontera => [146, 94], payon => [163, 99]);
my %parties;              # grupo => [membros]
my ($easyUntil, $easyMap) = (0, '');   # mapa mais facil depois de morrer muito
my ($lastParty, $followSet) = (0, 0);
my ($errandUntil, $errandCool) = (0, 0);

# comportamentos ligados/desligados pelo painel (/cfg/bots.cfg: "chave=1" geral, "Nome.chave=0" so um bot)
my (%flagTbl, $flagAt);
sub flagOn {
	my ($k) = @_;
	if (!$flagAt || time - $flagAt > 15) {
		$flagAt = time; %flagTbl = ();
		if (open my $fh, '<', ($config{humano_cfg} || '/cfg/bots.cfg')) {
			while (<$fh>) { if (/^(?:([A-Za-z]+)\.)?([a-z]+)=([01])\s*$/) { $flagTbl{(defined $1 ? $1 : '') . "|$2"} = $3; } }
			close $fh;
		}
	}
	my $me = $char ? ($char->{name} || '') : '';
	return $flagTbl{"$me|$k"} if defined $flagTbl{"$me|$k"};
	return defined $flagTbl{"|$k"} ? $flagTbl{"|$k"} : 1;
}

sub rnd { my ($a, $b) = @_; return $a + rand($b - $a); }
sub pick { return $_[int rand @_]; }
sub say_later { my ($delay, $cmd) = @_; return if $cmd =~ /^(p|c|e) / && !flagOn('falas'); push @queue, [time + $delay, $cmd]; }
sub following {
	return 1 if $config{follow};
	# bot de suporte (smartloot): so age sozinho quando esta no modo caca (attackAuto 2)
	return 1 if $config{smartLoot_owner} && ($config{attackAuto} || 0) != 2;
	return 0;
}
sub busy {
	return 1 if AI::inQueue('attack', 'skill_use', 'items_take', 'take', 'sellAuto', 'buyAuto', 'storageAuto', 'deal', 'NPC');
	return 0;
}
sub inTown {
	return 0 unless $field;
	my $m = $field->baseName;
	return scalar grep { $_ eq $m } split /\s*,\s*/, ($config{humano_town} || '');
}

sub loadBotTable {
	my $f = Settings::getControlFilename('humano_bots.txt');
	open my $fh, '<', $f or return;
	my @names;
	while (<$fh>) {
		chomp; next if /^\s*(#|$)/;
		my ($user, $maps, $shop, $town, $party, $leader) = split /\|/;
		(my $n = $user) =~ s/^bot_//; push @names, ucfirst $n;
		push @{ $parties{$party} }, ucfirst $n if $party;
		if ($config{username} && $user eq $config{username}) {
			configModify('humano_party', $party || '', 1);
			configModify('humano_leader', $leader || '', 1);
		}
		next unless $config{username} && $user eq $config{username};
		configModify('humano', 1, 1);
		configModify('humano_maps', $maps, 1);
		configModify('humano_shop', $shop, 1);
		configModify('humano_town', $town, 1);
	}
	close $fh;
	configModify('humano_bots', join(',', @names), 1) if @names;
}

my @pegarIds;      # todos os ids de equipamento/carta; o filtro por classe/nivel/valor roda no lootFilter
my %questIds;      # materiais de quest de classe: so sao pegos durante a quest
sub init {
	loadBotTable();
	return unless $config{humano};
	%bots = map { $_ => 1 } split /\s*,\s*/, ($config{humano_bots} || '');
	my $now = time;
	$nextShort = $now + rnd(300, 900);
	$nextLong  = $now + rnd(2400, 4800);
	$nextEmote = $now + rnd(240, 720);

	# vender tudo que nao estiver equipado, menos: pocoes/curas, cartas, flechas
	$items_control{all} = { keep => 0, storage => 0, sell => 1 };
	my $keep = { keep => 0, storage => 0, sell => 0 };
	my $lf = Settings::getControlFilename($config{smartLoot_owner} ? 'smartloot_leilao.txt' : 'humano_leilao.txt');
	if ($lf && open my $fh, '<', $lf) {
		while (<$fh>) { next if /^\s*#/; my ($id) = split; $leilao{$id} = 1 if $id; }
		close $fh;
	}
	$items_control{$_} = $keep for keys %leilao;
	$items_control{$_} = $keep for (4001 .. 4499, 1750 .. 1775, 523, 610, 611);
	$items_control{$_} = $keep for (13200 .. 13299);   # balas e granadas: sem isto vendia a municao recem comprada, em loop
	# consumivel/comida/erva que sobra e vendido; asas: guarda ate 15 de cada, o excesso vende
	$items_control{$_} = { keep => 0, storage => 0, sell => 1 } for (501 .. 522, 524 .. 599, 603 .. 609, 612 .. 699);
	$items_control{$_} = { keep => 15, storage => 0, sell => 1 } for (601, 602);
	# bau (Kafra): carta e equipamento bom vao pro armazem quando a bolsa enche; o servidor anuncia de la no Leiloeiro
	if ($config{humano_bau}) {
		my $bau = { keep => 0, storage => 1, sell => 0 };
		$items_control{$_} = $bau for (keys %leilao, 4001 .. 4499);
		configModify('storageAuto', 1, 1);
		configModify('storageAuto_npc', $config{humano_bau_npc} || 'prontera 146 89', 1);
		configModify('storageAuto_npc_type', 3, 1);
		configModify('storageAuto_npc_steps', 'c r1', 1);
	}

	if (my $shop = $config{humano_shop}) {
		configModify('sellAuto', 1, 1);
		configModify('sellAuto_npc', $shop, 1);
		configModify('buyAuto_0', '', 1);              # o healTick liga a compra so quando precisa
		configModify('buyAuto_0_npc', $shop, 1);
		configModify('buyAuto_0_minAmount', 2, 1);
		configModify('buyAuto_0_maxAmount', 15, 1);
		configModify('buyAuto_0_zeny', '> 1000', 1);
	}
	# cura por faixa de HP: 30-45% gasta o que pegou no chao (mais fraco primeiro); abaixo de 30% a mais forte
	# listas de cura montadas no healTick conforme o HP maximo (ignora cura fraca demais pro nivel)
	configModify('useSelf_item_0_hp', '30..60%', 1);
	configModify('useSelf_item_1_hp', '< 30%', 1);
	# F) SP em luta: fraco primeiro abaixo de 30%, forte (Blue Potion/Royal Jelly) so abaixo de 15%; fora de luta senta
	configModify('useSelf_item_2', 'Grape,Grape Juice,Blue Herb', 1);
	configModify('useSelf_item_2_sp', '< 45%', 1);
	configModify('useSelf_item_2_onAction', 'attack,skill_use', 1);
	configModify('useSelf_item_3', 'Blue Potion,Royal Jelly', 1);
	configModify('useSelf_item_3_sp', '< 15%', 1);
	configModify('useSelf_item_3_onAction', 'attack,skill_use', 1);
	$pickupitems{$_} = 1 for (505, 510, 514, 526, 533);
	# loot: so equipamento (arma/armadura/acessorio), cartas, materiais de quest de classe, asas e gemas da classe; o resto fica no chao
	if (!$config{smartLoot_owner}) {
		$pickupitems{all} = 0;
		my $n = 0;
		for my $f ('humano_pegar.txt', 'humano_quest.txt') {
			my $fn = Settings::getControlFilename($f);
			next unless $fn && open my $lx, '<', $fn;
			while (<$lx>) { next if /^\s*#/; my ($id) = split; next unless $id; if ($f eq 'humano_quest.txt') { $questIds{$id} = 1; $items_control{$id} = { keep => 99999, storage => 0, sell => 0 }; } else { push @pegarIds, $id; $n++; } }
			close $lx;
		}
		$pickupitems{$_} = 1 for (505, 510, 514, 526, 533);
		message "[humano] loot: $n ids de equip/cartas candidatos; pega so upgrade da classe, item de valor, BIS e cartas\n";
	}
	message "[humano] ligado\n";
}

# --- 6) mapa conforme o nivel
my $bisMap = '';    # mapa de caca do BIS (bisTick)
sub mapForLevel {
	return $easyMap if $easyUntil && $easyMap;
	return $bisMap if $bisMap && flagOn('bis');
	my $best;
	for (split /\s*,\s*/, ($config{humano_maps} || '')) {
		my ($lv, $map) = split /:/;
		$best = $map if defined $map && $char->{lv} >= $lv;
	}
	return $best;
}

my ($awayMapSince, $mapTpLast) = (0, 0);
sub mapTick {
	my ($now) = @_;
	return if $now - $lastMapCheck < 30;
	$lastMapCheck = $now;
	my $want = mapForLevel() or return;
	if ($config{smartLoot_owner}) {          # bot de suporte: so muda o mapa de caca solo
		configModify('smartLoot_huntMap', $want, 1) if ($config{smartLoot_huntMap} || '') ne $want;
		return;                                  # o smartloot decide quando usar esse mapa
	}
	return if following() || $config{humano_leader} && $config{humano_leader} ne $char->{name};
	return if $lingerUntil;                                  # passeando na cidade
	return if $classeOn;                                     # fazendo quest de classe
	# longe do mapa de caca: o lider usa o NPC de teleporte (como um Kafra) antes de esperar o grupo,
	# senao ele anda o caminho todo matando bicho fraco. No meio de compra/venda/bau nao teleporta.
	if ($field->baseName ne $want && !AI::inQueue('sellAuto', 'buyAuto', 'storageAuto', 'NPC', 'deal')) {
		$awayMapSince ||= $now;
		if ($now - $awayMapSince >= 25 && $now - $mapTpLast >= 120) {
			$mapTpLast = $now;
			$waitUntil = 0;
			$baseMap = $want;
			configModify('lockMap', $want, 1);
			configModify('route_randomWalk', 1, 1);
			message "[humano] Indo de NPC-teleporte para $want\n";
			AI::clear('route', 'mapRoute', 'move');
			Commands::run("c \@ireneparty mapa $want");
			return;
		}
	} else { $awayMapSince = 0; }
	return if $waitUntil;                                    # esperando o grupo
	if (($config{lockMap} || '') ne $want) {
		message "[humano] Nivel $char->{lv}: indo cacar em $want\n";
		configModify('lockMap', $want, 1);
	}
	$baseMap = $want;
}

# --- 3) passear na cidade depois de vender/comprar ou de renascer
sub onMap { $lingerDone = 0; }

sub townTick {
	my ($now) = @_;
	return if following() || $noArrow;
	if ($lingerUntil) {
		if ($now >= $lingerUntil || !inTown()) {
			$lingerUntil = 0;
			configModify('route_randomWalk', 1, 1);
			configModify('lockMap', $baseMap || mapForLevel() || '', 1);
			message "[humano] Voltando a cacar\n";
		}
		return;
	}
	return unless inTown() && !$lingerDone && !busy();
	$lingerDone = 1;
	return if rand() < 0.25;                   # as vezes passa direto
	$baseMap = $config{lockMap} || mapForLevel();
	$lingerUntil = $now + rnd(60, 240);
	configModify('lockMap', '', 1);
	configModify('route_randomWalk', 1, 1);
	message "[humano] Passeando na cidade um pouco\n";
	say_later(rnd(5, 30), 'e ' . pick(qw(heh ok hmm yawn ho))) if rand() < 0.4;
}

# --- 1) pausas
sub wakeTick { breakTick(time) if $config{humano} && $char && $field && $breakUntil; }

sub breakTick {
	my ($now) = @_;
	if ($breakUntil) {
		my $hurt = $char->{hp} < $breakHP;
		my $chamado = following();             # dono logou / chamou: para a pausa na hora
		if ($now >= $breakUntil || $hurt || $chamado) {
			$breakUntil = 0;
			Commands::run('ai auto');
			message "[humano] Fim da pausa" . ($hurt ? " (fui atacado)" : $chamado ? " (dono chegou)" : "") . "\n";
		}
		return;
	}
	return if following() || busy() || inTown();
	my $long = $now >= $nextLong;
	return unless $long || $now >= $nextShort;
	my $dur = $long ? rnd(300, 720) : rnd(20, 90);
	$nextShort = $now + rnd(300, 900);
	$nextLong = $now + rnd(2400, 4800) if $long;
	$breakUntil = $now + $dur;
	$breakHP = $char->{hp};
	Commands::run('ai manual');
	Commands::run('sit');
	message sprintf("[humano] Pausa de %d s\n", $dur);
	say_later(rnd(2, 8), 'e ' . pick(qw(yawn sweat swt2 hmm ... e7))) if rand() < 0.5;
}

# --- 4) fala
sub onPlayer {
	my (undef, $a) = @_;
	return unless $config{humano} && $a->{player};
	my $name = $a->{player}{name} or return;
	return if $bots{$name} || $name eq $char->{name};
	my $now = time;
	return if $greeted{$name} && $now - $greeted{$name} < 900;
	$greeted{$name} = $now;
	if ($config{smartLoot_owner} && $name eq $config{smartLoot_owner}) {
		say_later(rnd(2, 6), 'p ' . pick('opa, cheguei', 'eae', 'to aqui', 'bora', 'oi oi'));
		say_later(rnd(7, 10), 'e ' . pick(qw(wav ho heh)));
		return;
	}
	return if rand() > 0.35;
	say_later(rnd(2, 7), 'e ' . pick(qw(wav ho heh ok)));
	say_later(rnd(8, 14), 'c ' . pick('eae', 'opa', 'oi', 'salve', 'eae, bom up')) if rand() < 0.5;
}

my ($lastTalk, $lastEmo, $lastUp) = (0, 0, 0);
sub onLevel {
	return unless $config{humano} && $char;
	return if $config{smartLoot_owner};   # bot do dono: avisa por whisper (smartloot)
	return if time - $lastUp < 600;   # comemora no maximo 1x a cada 10 min
	$lastUp = time;
	return if rand() > 0.7;
	my $chan = ($char->{party} && %{ $char->{party} }) ? 'p' : 'c';
	say_later(rnd(1, 4), 'e ' . pick(qw(e11 no1 heh ho)));
	say_later(rnd(5, 9), "$chan " . pick('upei!', 'upei \o/', "lvl $char->{lv} finalmente", 'mais um', 'up!'));
}

my %support = map { $_ => 1 } (28, 29, 33, 34);   # Heal, Inc AGI, Angelus, Blessing
sub onSkill {
	my (undef, $a) = @_;
	return unless $config{humano} && $char;
	return unless $a->{targetID} && $a->{targetID} eq $accountID;
	return if !$a->{sourceID} || $a->{sourceID} eq $accountID;
	return unless $support{$a->{skillID}};
	my $now = time;
	return if $now - $lastThanks < 120 || rand() > 0.6;
	$lastThanks = $now;
	say_later(rnd(1, 3), 'e thx');
	say_later(rnd(3, 6), 'c ' . pick('vlw', 'valeu!', 'obg', 'brigado')) if rand() < 0.6;
}

sub emoteTick {
	my ($now) = @_;
	return if $now < $nextEmote;
	$nextEmote = $now + rnd(300, 900);
	return if busy() || rand() > 0.6;
	say_later(0, 'e ' . pick(qw(heh hmm ho ok swt ... e15 e10)));
}


# --- troca de classe pela quest oficial, como um jogador (config jobChange <classe>)
#     cada classe: NPC (mapa x y), respostas desejadas nos menus (regex, em ordem de preferencia), id da classe nova
my %jobQuest = (
	Taekwon => { npc => ['payon_in01', 62, 10], want => [qr/join you|junto/i, qr/head on|de frente/i, qr/Accept differences|aceito/i, qr/^Yes|^Sim/i], id => 4046,
	             fala => 'vou virar taekwon, ja volto', pronto => 'virei taekwon!' },
);
my ($jobOn, $jobTalk, $jobMove, $jobSaid) = (0, 0, 0, 0);
sub jobTick {
	my ($now) = @_;
	my $q = $jobQuest{$config{jobChange} || ''} or return 0;
	if (($char->{jobID} // -1) == $q->{id}) {           # conseguiu
		configModify('jobChange', '', 1);
		configModify('skillsAddAuto_list', $config{jobChange_skills}, 1) if $config{jobChange_skills};
		configModify('statsAddAuto_list', $config{jobChange_stats}, 1) if $config{jobChange_stats};
		configModify('follow', $config{humano_leader} && $config{humano_leader} ne $char->{name} ? 1 : 0, 1);
		configModify('attackAuto', 2, 1); configModify('autoTalkCont', 0, 1);
		Commands::run(($char->{party} && %{ $char->{party} } ? 'p ' : 'c ') . $q->{pronto});
		message "[humano] Troca de classe concluida\n";
		$jobOn = 0;
		return 0;
	}
	return 0 unless ($char->{jobID} // -1) == 0 && ($char->{lv_job} || 0) >= 10;   # Novice com nivel de classe 10
	if (!$jobOn) {
		$jobOn = 1;
		configModify('follow', 0, 1); configModify('lockMap', '', 1); configModify('route_randomWalk', 0, 1);
		configModify('attackAuto', 1, 1); configModify('autoTalkCont', 1, 1); configModify('route_maxWarpFee', 10000, 1);
		AI::clear('route', 'move', 'attack');
		Commands::run(($char->{party} && %{ $char->{party} } ? 'p ' : 'c ') . $q->{fala}) unless $jobSaid++;
		message "[humano] Indo fazer a quest de $config{jobChange}\n";
	}
	return 1 if AI::inQueue('NPC', 'attack');
	my ($m, $x, $y) = @{ $q->{npc} };
	my $pos = $char->position;
	if ($field->baseName ne $m || abs($pos->{x} - $x) + abs($pos->{y} - $y) > 4) {
		if (!AI::inQueue('route', 'mapRoute', 'move') && $now - $jobMove > 10) { $jobMove = $now; Commands::run("move $m $x $y"); }
		return 1;
	}
	if ($now - $jobTalk > 15) { $jobTalk = $now; Commands::run("talknpc $x $y"); }
	return 1;
}
sub onJobMenu {
	my (undef, $a) = @_;
	# a conversa da compra/armazem (Kafra, teleporte) e do OpenKore: a quest nao responde por cima
	my $npc = $a->{ID} && $npcsList ? $npcsList->getByID($a->{ID}) : undef;
	my $kafra = ($npc && ($npc->{name} // '') =~ /Kafra/i) || grep { /->\s*[\d,]+ z|^Use Storage|^Save$/ } @{ $a->{responses} || [] };
	return classeMenu($a->{responses} || []) if $classeOn && !$kafra;
	# conversa que o NPC puxou sozinho (pisou perto, tipo o Busy Boy de Prontera): sai dela
	if (!$config{jobQuest} && AI::is('NPC')) {
		my $t = AI::args();
		if (ref $t && ($t->{type} // '') eq 'autotalk') {
			my @r = @{ $a->{responses} || [] };
			my ($i) = grep { $r[$_] =~ /cancel|sair|leave|nao|no thanks/i } reverse 0 .. $#r;
			$i //= $#r;
			message "[humano] NPC puxou conversa: saindo ($r[$i])\n";
			Commands::run("talk resp $i");
			return;
		}
	}
	my $q = $jobQuest{$config{jobChange} || ''} or return;
	my @r = @{ $a->{responses} || [] };
	for my $re (@{ $q->{want} }) {
		for my $i (0 .. $#r) {
			next unless $r[$i] =~ $re;
			message "[humano] Quest: escolhendo '$r[$i]'\n";
			Commands::run("talk resp $i");
			return;
		}
	}
	Commands::run("talk resp $#r");   # nada conhecido: sai da conversa
}

# --- party junta: membro longe do lider vai direto (sem lutar/sentar); lider espera quem ficou em outro mapa
my ($ptTravel, $lastPt, $waitSave) = (0, 0, undef);
my ($ptFarSince, $ptTpLast) = (0, 0);
my %ptSave;
sub partyMember {
	my ($name) = @_;
	my $r = $smartloot::radar{$name} // $radar{$name};
	if ($r && time - $r->{t} < 6) {               # radar do servidor: posicao certa mesmo parado
		my $u = { name => $name, online => 1, map => $r->{map}, pos => { x => $r->{x}, y => $r->{y} } };
		return $u;
	}
	return unless $char->{party} && $char->{party}{users};
	for my $u (values %{ $char->{party}{users} }) { return $u if ($u->{name} || '') eq $name; }
	return;
}
my ($awaySince, $backSince, $solo) = (0, 0, 0);
sub leaderAway {
	my ($now, $u) = @_;
	(my $m = $u && $u->{online} ? $u->{map} // '' : '') =~ s/\.gat$//;
	my %caca = map { (split /:/)[1] => 1 } split /,/, ($config{humano_maps} || '');
	my $fora = $m && !$caca{$m} && $m !~ /^(prontera|prt_in|gef_fild00|geffen|aldebaran|mjolnir_)/;
	if ($fora) { $awaySince ||= $now; $backSince = 0; }
	# ja cacando sozinho: passar por Prontera nao conta como voltar (lider em quest ou compra)
	elsif (!$solo || !$m || $caca{$m} || $m =~ /^mjolnir_/) { $backSince ||= $now; $awaySince = 0; }
	else { $backSince = 0; }
	if (!$solo && $awaySince && $now - $awaySince >= 45) {
		$solo = 1;
		if ($ptTravel) { configModify($_, $ptSave{$_}, 1) for keys %ptSave; $ptTravel = 0; }
		configModify('follow', 0, 1); AI::clear('follow');
		configModify('attackAuto', 2, 1);
		message "[humano] Lider fora da caca ($m): cacando sem ele\n";
	} elsif ($solo && $backSince && $now - $backSince >= 10) {
		$solo = 0;
		configModify('follow', 1, 1); configModify('lockMap', '', 1); configModify('route_randomWalk', 0, 1);
		message "[humano] Lider voltou: seguindo de novo\n";
	}
	setIf('follow', 0) if $solo;
	if ($solo && !$noArrow && !$farShop) {
		my $w = mapForLevel() || '';
		if ($w) {
			configModify('lockMap', $w, 1) if ($config{lockMap} || '') ne $w;
			configModify('route_randomWalk', 1, 1) unless $config{route_randomWalk};
			if ($field->baseName ne $w && $now - $mapTpLast >= 120 && !AI::inQueue('sellAuto', 'buyAuto', 'storageAuto', 'NPC', 'deal')) {
				$mapTpLast = $now; AI::clear('route', 'mapRoute', 'move');
				Commands::run("c \@ireneparty mapa $w");
			}
		}
	}
	return $solo;
}
sub partyTravelTick {
	my ($now) = @_;
	my $leader = $config{humano_leader} or return;
	return if $leader eq $char->{name} || $config{smartLoot_owner};
	return if $errandUntil > $now;                  # resolvendo coisas na cidade: nao puxa pro lider
	return if $now - $lastPt < 1;
	$lastPt = $now;
	my $want = 0;
	my $u = partyMember($leader);
	return if leaderAway($now, $u);
	if ($u && $u->{online}) {
		(my $m = $u->{map} // '') =~ s/\.gat$//;
		if ($m ne $field->baseName) { $want = 1; }
		elsif ($u->{pos} && $char->{pos_to}) {
			my $d = abs($char->{pos_to}{x} - $u->{pos}{x}); my $e = abs($char->{pos_to}{y} - $u->{pos}{y}); $d = $e if $e > $d;
			$want = $d > 14 ? 1 : ($d <= 8 ? 0 : $ptTravel);
		}
	}
	$want = 0 if $noArrow || $farShop || AI::inQueue('storageAuto', 'buyAuto');   # indo comprar/guardar: nao puxa de volta (virava laco)
	# longe do lider ha mais de 20 s: teleporta ate ele (como a Irene faz com o dono)
	if ($want && $ptTravel) {
		$ptFarSince ||= $now;
		if ($now - $ptFarSince >= 20 && $now - $ptTpLast >= 60) {
			$ptTpLast = $now;
			AI::clear('route', 'mapRoute', 'move');
			Commands::run("c \@ireneparty lider $leader");
			message "[humano] Longe do lider: teleportando ate $leader\n";
		}
	} else { $ptFarSince = 0; }
	return if $want == $ptTravel;
	$ptTravel = $want;
	my @k = qw(attackAuto sitAuto_hp_lower sitAuto_sp_lower);
	if ($ptTravel) {
		%ptSave = map { $_ => $config{$_} } @k;
		configModify($_, 0, 1) for @k;
		AI::clear('attack', 'sitAuto'); Commands::run('stand') if $char->{sitting};
		message "[humano] Longe do lider: indo direto ate ele\n";
	} else {
		configModify($_, $ptSave{$_} // ($_ eq 'attackAuto' ? 2 : ($_ eq 'sitAuto_hp_lower' ? 40 : 0)), 1) for @k;
		message "[humano] Junto do lider de novo\n";
	}
}
my $waitCool = 0;
sub leaderWaitTick {
	my ($now) = @_;
	my $party = $config{humano_party} or return;
	return unless ($config{humano_leader} || '') eq $char->{name};
	my %caca = map { (split /:/)[1] => 1 } split /\s*,\s*/, ($config{humano_maps} || '');
	my @longe;
	for my $n (@{ $parties{$party} || [] }) {
		next if $n eq $char->{name};
		my $u = partyMember($n) or next;
		next unless $u->{online};
		(my $m = $u->{map} // '') =~ s/\.gat$//;
		next if $m =~ /^(job_|gef_tower|geffen$|prt_church)/;   # fazendo quest de classe: nao segura o grupo
		next if $m =~ /^(prontera|prt_in|izlude|izlude_in)$/ && !inTown();   # fazendo compras: nao para o grupo por isso
		push @longe, $n if $m && $caca{$m} && $m ne $field->baseName;   # fora da rota de caca = quest: nao segura
	}
	@longe = () if ($char->{lv} || 0) >= 99;   # lider no nivel maximo nao precisa esperar ninguem
	if (@longe && !$waitUntil && $now >= $waitCool && !busy()) {
		$waitUntil = $now + 300;   # espera no maximo 5 min
		$waitSave = $config{lockMap};
		configModify('lockMap', '', 1); configModify('route_randomWalk', 0, 1);
		AI::clear('route', 'move');
		message "[humano] Esperando @longe chegar\n";
	} elsif ($waitUntil && (!@longe || $now >= $waitUntil)) {
		$waitCool = $now + 1800 if @longe;    # estourou o prazo: segue a vida por 30 min
		$waitUntil = 0;
		configModify('lockMap', $waitSave || $baseMap || mapForLevel() || '', 1); configModify('route_randomWalk', 1, 1);
		message "[humano] Grupo reunido, voltando a cacar\n";
	}
}

# --- dono (Gamasteers) chamou o pessoal: com ele na minha party, sigo ele em vez do lider
my ($ownerMode, $lastOwner, $ownerRw) = (0, 0, 0);
my %ownerTp;   # teleportAuto_* guardados enquanto o dono esta na party (a Fly Wing levaria ele junto)
my @ownerTpKeys = qw(teleportAuto_hp teleportAuto_deadly teleportAuto_maxDmg teleportAuto_maxDmgInLock teleportAuto_totalDmg teleportAuto_minAggressives teleportAuto_minAggressivesInLock teleportAuto_search teleportAuto_idle teleportAuto_unstuck teleportAuto_atkMiss teleportAuto_atkCount teleportAuto_portal route_teleport);
sub ownerTick {
	my ($now) = @_;
	return if $config{smartLoot_owner} || !$config{humano_party} || $classeOn || $jobOn;
	return if $now - $lastOwner < 10;
	$lastOwner = $now;
	my $dono = $config{humano_dono} || 'Gamasteers';
	my $com = 0;
	$com = scalar grep { ($_->{name} || '') eq $dono } values %{ $char->{party}{users} || {} }
		if $char->{party} && $char->{party}{joined} && flagOn('dono');
	if ($com && !$ownerMode) {
		$ownerMode = 1;
		$ownerRw = $config{route_randomWalk} || 0;
		configModify('follow', 1, 1);
		configModify('followTarget', $dono, 1);
		configModify('followSitAuto', 1, 1);
		configModify('attackAuto', 2, 1);
		configModify('route_maxWarpFee', 10000, 1);
		%ownerTp = map { $_ => ($config{$_} // 0) } @ownerTpKeys;
		configModify($_, 0, 1) for @ownerTpKeys;   # com o dono: anda, nunca usa Fly Wing/Teleport
		configModify('lockMap', '', 1);
		configModify('route_randomWalk', 0, 1);
		$lingerUntil = 0;
		AI::clear('route', 'mapRoute', 'move');
		message "[humano] Dono chamou: seguindo $dono\n";
	} elsif (!$com && $ownerMode) {
		$ownerMode = 0;
		$followSet = 0; $lastParty = 0;             # volta pro grupo dos bots
		configModify($_, $ownerTp{$_} // 0, 1) for @ownerTpKeys; %ownerTp = ();
		if (($config{humano_leader} || '') eq $char->{name}) {
			configModify('follow', 0, 1);
			configModify('route_randomWalk', $ownerRw, 1);
		}
		AI::clear('route', 'mapRoute', 'move', 'follow');
		message "[humano] Dono dispensou: voltando pro meu grupo\n";
	}
}

# --- grupos entre bots: o lider cria o grupo e convida; os outros seguem o lider e lutam junto
sub partyTick {
	my ($now) = @_;
	ownerTick($now);
	return if $ownerMode;
	if (!flagOn('grupo')) {                   # grupos dos bots desligados no painel: cada um joga solo
		if ($followSet) { $followSet = 0; configModify('follow', 0, 1) unless $config{smartLoot_owner}; }
		return;
	}
	my $party = $config{humano_party} or return;
	my $leader = $config{humano_leader} or return;
	return if $now - $lastParty < 45;
	$lastParty = $now;
	if ($leader eq $char->{name}) {
		if (!$char->{party} || !$char->{party}{joined}) {
			message "[humano] Criando o grupo $party\n";
			Commands::run("party create $party");
			return;
		}
		my %in = map { ($_->{name} || '') => 1 } values %{ $char->{party}{users} || {} };
		for my $m (@{ $parties{$party} || [] }) {
			next if $m eq $char->{name} || $in{$m};
			Commands::run("party request $m");
			last;
		}
	} elsif ($char->{party} && $char->{party}{joined} && ($char->{party}{name} // '') ne $party) {
		message "[humano] Saindo do grupo antigo '$char->{party}{name}' pra entrar em $party\n";
		Commands::run('party leave');
	} elsif (!$followSet) {
		$followSet = 1;
		configModify('follow', 1, 1);
		configModify('followTarget', $leader, 1);
		configModify('followSitAuto', 1, 1);
		configModify('attackAuto', 2, 1);
		configModify('route_maxWarpFee', 10000, 1);   # pode usar a Kafra pra alcancar o lider
		configModify('lockMap', '', 1);                # quem manda no mapa e o lider
		configModify('route_randomWalk', 0, 1);
		message "[humano] Seguindo o lider $leader\n";
	}
}


# --- leilao: leva cartas/equipamentos bons ao Leiloeiro; recolhe o correio
sub leilaoItems {
	my @l;
	for my $it (@{ $char->inventory->getItems }) {
		next if $it->{equipped} || !$it->{identified};
		my $card = ($it->{type} == 6) && !$config{smartLoot_owner};   # suporte manda carta pro dono
		push @l, $it if $card || $leilao{$it->{nameID}};
	}
	return @l;
}

sub leilaoTick {
	my ($now) = @_;
	return if busy() || !$field;
	return if following() && ($config{smartLoot_owner} || !inTown());   # quem segue o lider vai quando o grupo passa na cidade
	my $npc = $npcLeilao{$field->baseName} or return;
	# (o correio agora e aberto pelo mailTick, em qualquer lugar)
	return if $now < $nextLeilao;                       # sem intervalo ficava falando com o Leiloeiro sem parar
	my @l = leilaoItems() or return;
	my $pos = $char->position;
	my $d = abs($pos->{x} - $npc->[0]) + abs($pos->{y} - $npc->[1]);
	if ($d > 5) {
		return if $talkAt && $now - $talkAt < 30;   # ja esta indo
		$talkAt = $now;
		Commands::run("move $npc->[0] $npc->[1]");
		return;
	}
	$talkAt = 0;
	$nextLeilao = $now + (inTown() ? rnd(240, 420) : rnd(1200, 2400));   # na cidade: de novo so depois de ~5 min
	message "[humano] Levando " . scalar(@l) . " item(ns) ao Leiloeiro\n";
	Commands::run("talknpc $npc->[0] $npc->[1] c n");
}

# bots nunca se teleportam sozinhos (Fly Wing/skill): andam e se curam; padrao do OpenKore teleporta com HP<10%, dano alto ou erros
my $noTpNext = 0;
my @noTpKeys = qw(teleportAuto_hp teleportAuto_deadly teleportAuto_maxDmg teleportAuto_maxDmgInLock teleportAuto_totalDmg teleportAuto_minAggressives teleportAuto_minAggressivesInLock teleportAuto_search teleportAuto_idle teleportAuto_unstuck teleportAuto_atkMiss teleportAuto_atkCount teleportAuto_portal teleportAuto_sp teleportAuto_allPlayers teleportAuto_whenDanger_useSkill);
# preso na rota (mesma celula 45 s com rota ativa): sai com Fly Wing; sem item, vai ate o lider via NPC
my ($stuckPos, $stuckSince, $stuckTp) = ('', 0, 0);
sub stuckTick {
	my ($now) = @_;
	return unless $char && $char->{pos_to} && $field && !$classeOn;
	my $p = $field->baseName . ':' . $char->{pos_to}{x} . ',' . $char->{pos_to}{y};
	if ($p ne $stuckPos || AI::inQueue('attack', 'skill_use') || !AI::inQueue('route', 'mapRoute', $config{smartLoot_owner} ? 'sellAuto' : ())) { $stuckPos = $p; $stuckSince = $now; return; }
	return if $now - $stuckSince < 45 || $now - $stuckTp < 90 || $errandUntil > $now;
	$stuckTp = $now;
	message "[humano] Preso em $p ha 45 s: saindo\n";
	AI::clear('route', 'mapRoute', 'move');
	# suporte nao pode usar o NPC-teleporte: celula onde o servidor nao deixa andar (Morroc) so sai com @warp
	if ($config{smartLoot_owner}) { Commands::run('c @warp prontera 146 89'); return; }
	my $leader = $config{humano_leader};
	if ($solo) { Commands::run("c \@ireneparty mapa " . $field->baseName); }
	elsif ($leader && $leader ne $char->{name}) { Commands::run("c \@ireneparty lider $leader"); }
	else { $char->useTeleport(1); }
}

# --- identificar equipamento: compra Magnifier (consumivel) na cidade e usa em tudo que estiver sem identificar
my $lastIdent = 0;
my $buyGearId;
sub gearPending {
	return 0 unless $buyGearId && $char && $char->inventory && $char->inventory->isReady;
	return (grep { $_->{nameID} == $buyGearId } @{ $char->inventory->getItems }) ? 0 : 1;
}
sub identTick {
	my ($now) = @_;
	return if $now - $lastIdent < 6;
	$lastIdent = $now;
	return unless $char && $char->inventory && $char->inventory->isReady && !$char->{dead};
	if (@::identifyID) {                                   # lista aberta: identifica o proximo
		Commands::run('identify 0');
		return;
	}
	my ($lupa, $sem) = (undef, 0);
	for my $it (@{ $char->inventory->getItems }) {
		$lupa = $it if $it->{nameID} == 611;
		$sem++ if !$it->{identified} && !$it->{equipped} && ($it->{type} == 4 || $it->{type} == 5);
	}
	my $want = ($sem && $field->baseName =~ /^(prontera|prt_in)$/ && (!$lupa || $lupa->{amount} < ($sem > 5 ? 5 : $sem))) ? 'Magnifier' : '';
	setIf('buyAuto_5', $want);
	setIf('buyAuto_5_npc', 'prontera 146 104') if $want;
	setIf('buyAuto_5_minAmount', 1);
	setIf('buyAuto_5_maxAmount', 5);
	setIf('buyAuto_5_zeny', '> 100');
	return if busy();
	Commands::run('is ' . $lupa->{binID}) if $lupa && $sem;
}

# --- cidade: o bot nao precisa seguir o lider enquanto resolve as coisas dele (identificar, comprar equipamento, Leiloeiro)
sub errandTick {
	my ($now) = @_;
	return if $config{smartLoot_owner} || !$followSet;
	return unless $char && $field && $char->inventory && $char->inventory->isReady;
	if ($errandUntil) {
		my $acabou = $now >= $errandUntil || !inTown() || !errandPending();
		return unless $acabou;
		$errandUntil = 0; $errandCool = $now + 600;
		configModify('follow', 1, 1);
		message "[humano] Tarefas da cidade feitas: voltando a seguir o lider\n";
		return;
	}
	return if $now < $errandCool || !inTown() || busy();
	return unless errandPending();
	$errandUntil = $now + 240;
	AI::clear('follow');
	configModify('follow', 0, 1);
	message "[humano] Na cidade: resolvendo identificar/equipamento/leilao antes de seguir o lider\n";
}
sub errandPending {
	return 1 if gearPending() || @::identifyID;
	my $sem = 0;
	for my $it (@{ $char->inventory->getItems }) { $sem++ if !$it->{identified} && !$it->{equipped} && ($it->{type} == 4 || $it->{type} == 5); }
	return 1 if $sem;
	return 1 if $npcLeilao{$field->baseName} && leilaoItems();
	return 0;
}
# o OpenKore para de varrer buyAuto_N no primeiro indice que nao existe: garante 0..5 existindo (vazio = desligado)
sub buyIdxTick {
	for my $i (0 .. 6) { configModify("buyAuto_$i", '', 1) unless exists $config{"buyAuto_$i"}; }
}
sub noTpTick {
	my ($now) = @_;
	return if $now < $noTpNext;
	$noTpNext = $now + 15;
	for my $k (@noTpKeys) { configModify($k, 0, 1) if $config{$k}; }
}

# diagnostico: bolsa pesada -> mostra os itens que mais pesam (a cada 5 min)
my $pesoNext = 0;
sub pesoTick {
	my ($now) = @_;
	return if $now < $pesoNext;
	$pesoNext = $now + 300;
	return unless $char && $char->{weight_max} && $char->inventory && $char->inventory->isReady;
	my $w = 100 * $char->{weight} / $char->{weight_max};
	return if $w < 70;
	my @l = sort { $b->[1] <=> $a->[1] } map { [ $_->{name} . ' x' . $_->{amount}, ($_->{weight} || 0) * $_->{amount} ] } @{ $char->inventory->getItems };
	message sprintf("[humano] peso %.0f%%: %s\n", $w, join(', ', map { "$_->[0] ($_->[1])" } grep { $_ } @l[0 .. ($#l < 7 ? $#l : 7)]));
}

# teto de asas (15 de cada) e gemas conforme a classe (so pega enquanto estiver abaixo do teto)
my %jobName;
my $capNext = 0;
sub capTick {
	my ($now) = @_;
	return if $now < $capNext || $config{smartLoot_owner};
	$capNext = $now + 5;
	return unless $char && $char->inventory && $char->inventory->isReady;
	my %n;
	$n{$_->{nameID}} += $_->{amount} for @{ $char->inventory->getItems };
	my $job = $jobName{$char->{jobID}} // '';
	my %cap = (601 => 15, 602 => 15);
	if ($job =~ /Acolyte|Priest|Bishop/) { $cap{717} = 30; $cap{523} = 10; }       # Blue Gemstone: Sanctuary/Magnus/Resurrection; Holy Water: Aspersio
	elsif ($job =~ /Mage|Wizard|Warlock|Sage/) { $cap{717} = 15; }                 # Blue Gemstone: Fire Pillar/Safety Wall
	$pickupitems{$_} = (($classeOn || $jobOn) ? 1 : 0) for keys %questIds;
	lootFilter();
	for my $id (601, 602, 715, 716, 717, 523) { $pickupitems{$id} = (($n{$id} || 0) < ($cap{$id} || 0)) ? 1 : 0; }
}

sub tick {
	return unless $config{humano} && $char && $field;
	my $now = time;
	if (my $a = $atributos{$char->{name} // ''}) { setIf('statsAddAuto', 1); setIf('statsAddAuto_list', $a); }   # pontos parados nao ajudam ninguem
	# peso que nao da pra vender (Kael 55%) passava do gatilho de 48% e virava venda sem fim;
	# e o portalRecord aprendia portal errado na porta das lojas (vai e volta)
	setIf('itemsMaxWeight_sellOrStore', ($char->{jobID} // 0) == 3 ? 89 : 68);   # arqueiro na quest: nao fica tentando vender
	setIf('portalRecord', 0);
	noTpTick($now);
	stuckTick($now);
	pesoTick($now);
	capTick($now);
	shopTripTick($now);
	return if !$shopTrip && holyTick($now);
	buyIdxTick();
	identTick($now) unless $config{smartLoot_owner};
	errandTick($now);
	while (@queue && $queue[0][0] <= $now) {
		my $q = shift @queue;
		# cooldown: no maximo 1 fala a cada 3 min e 1 emote por minuto
		if ($q->[1] =~ /^(p|c) /) { next if $now - $lastTalk < 180; $lastTalk = $now; }
		elsif ($q->[1] =~ /^e /) { next if $now - $lastEmo < 60; $lastEmo = $now; }
		Commands::run($q->[1]);
	}
	@queue = sort { $a->[0] <=> $b->[0] } @queue;
	reviveTick($now) if flagOn('revive');
	prtInTick($now);
	rebirthTick($now);
	if (classeTick($now)) { healTick($now); if (flagOn('equip')) { gearTick($now) unless $::wlAneis; gearBuyTick($now) unless $::wlAneis || $::classeSemLoja; } arrowTick($now) unless $::classeSemLoja; return; }
	# de Einbroch o bot nao chega a pe na loja de Prontera: vai pelo NPC-teleporte
	if (!$config{smartLoot_owner} && AI::inQueue('sellAuto', 'buyAuto', 'storageAuto') && $field->baseName =~ /^(einbroch|ein_in01|ein_fild\d+|yuno_fild0\d)$/) { cWarp($now, 'prontera'); }
	return if kafraTick($now);
	if (jobTick($now)) { healTick($now); return; }   # fazendo a quest de classe: o resto espera
	partyTick($now);
	farTick($now);
	partyTravelTick($now);
	leaderWaitTick($now);
	mapTick($now);
	leilaoTick($now) if flagOn('leilao');
	healTick($now);
	leafTick($now) if flagOn('folhas');
	gearTick($now) if flagOn('equip');
	gearBuyTick($now) if flagOn('equip');
	bisTick($now) if flagOn('bis');
	cardTick($now) if flagOn('cartas');
	mailTick($now);
	giftTick($now);
	dangerTick($now) if flagOn('dificil');
	arrowTick($now);
	emoteTick($now) if flagOn('falas');
}

# volta pra cidade com Butterfly Wing (no maximo 1 vez a cada 2 min)
my $lastWing = 0;
sub flyHome {
	my ($now) = @_;
	return if $now - $lastWing < 120;
	my $w = $char->inventory->getByNameID(602) or return;
	$lastWing = $now;
	message "[humano] Sem suprimento longe da cidade: Butterfly Wing\n";
	say_later(1, 'p acabou meu suprimento, volto ja');
	Commands::run("is $w->{binID}");
}

# --- arqueiro: equipa flecha, compra quando acaba e nao fica atirando sem flecha
my ($lastArrow, $followOff) = (0, 0);
my $inTownNow = sub { my (undef, $t) = nearShop(); my %c = map { $_ => 1 } split /,/, $t; return $c{$field->baseName}; };
sub arrowTick {
	my ($now) = @_;
	return if $now - $lastArrow < 3;
	$lastArrow = $now;
	return gsAmmo($now) if ($char->{jobID} // -1) == 24;
	return unless $char->getSkillLevel(Skill->new(handle => 'AC_DOUBLE')) || ($char->{jobID} // -1) == 3;
	return unless $char->inventory && $char->inventory->isReady;
	my ($eq, $best, $n) = (undef, undef, 0);
	for my $it (@{ $char->inventory->getItems }) {
		next unless $it->{nameID} >= 1750 && $it->{nameID} <= 1775;
		$n += $it->{amount};
		$eq = $it if $it->{equipped};
		$best = $it if !$best || $it->{amount} > $best->{amount};
	}
	Commands::run("eq $best->{binID}") if $best && !$eq;
	my ($shopNpc) = nearShop();
	# as lojas comuns deste servidor nao vendem flecha: compra no NPC Consumiveis da praca de Prontera
	$shopNpc = 'prontera 146 104';
	setIf('buyAuto_1', 'Arrow');
	setIf('buyAuto_1_npc', $shopNpc) unless AI::inQueue('buyAuto');
	setIf('buyAuto_1_minAmount', 0);
	setIf('buyAuto_1_maxAmount', 1500);
	setIf('buyAuto_1_zeny', '> 500');
	# sem flecha: NPC-teleporte ate Prontera (como um Kafra) se o mapa atual nao tem loja que venda flecha
	if (!$n && !$config{smartLoot_owner} && $now - $arrowTp >= 60 && $field->baseName !~ /^(prontera|prt_in)$/) {
		$arrowTp = $now;
		AI::clear('route', 'mapRoute', 'move', 'attack', 'skill_use');
		message "[humano] Sem flecha: indo de NPC-teleporte pra Prontera\n";
		Commands::run("c \@ireneparty mapa prontera");
	}
	# quem segue o lider para de seguir enquanto compra flecha
	if (!$n && !$config{smartLoot_owner} && $config{follow}) { $followOff = 1; configModify('follow', 0, 1); AI::clear('follow'); }
	elsif ($n && $followOff) { $followOff = 0; configModify('follow', 1, 1); }
	if (!$n && !$noArrow) { $noArrow = 1; configModify('attackAuto', 0, 1); AI::clear('attack', 'skill_use'); message "[humano] Sem flecha: indo comprar\n"; }
	elsif (!$n) { setIf('attackAuto', 0); }
	elsif ($n && $noArrow) { $noArrow = 0; configModify('attackAuto', following() ? 2 : 2, 1); message "[humano] Flechas compradas\n"; }
}

# --- 7) cura: peso e reabastecimento pelo total de cura na bolsa
my %healPts = (501 => 55, 502 => 120, 503 => 210, 504 => 375, 512 => 18, 515 => 20, 517 => 85, 507 => 20, 508 => 45, 509 => 105);
my %healName = (501 => 'Red Potion', 502 => 'Orange Potion', 503 => 'Yellow Potion', 504 => 'White Potion', 512 => 'Apple', 515 => 'Carrot', 517 => 'Meat', 507 => 'Red Herb', 508 => 'Yellow Herb', 509 => 'White Herb');
my ($lastHeal, %fraco) = (0);

# gunslinger: arma na mao, Bullet equipada; estojo da quest primeiro, depois compra em Alberta
sub gsAmmo {
	my ($now) = @_;
	return unless $char->inventory && $char->inventory->isReady;
	my ($eq, $bala, $estojo, $rifle, $arma, $n) = (undef, undef, undef, undef, 0, 0);
	for my $it (@{ $char->inventory->getItems }) {
		my $id = $it->{nameID};
		if ($id == 13200) { $n += $it->{amount}; $bala = $it; $eq = $it if $it->{equipped}; }
		$estojo = $it if $id == 12149;
		$rifle = $it if $id == 13180;
		$arma = 1 if $id >= 13100 && $id <= 13199 && $it->{equipped};
	}
	setIf('attackDistance', 5); setIf('attackMaxDistance', 9);   # atira de longe em vez de encostar
	if (!$arma && $rifle) { Commands::run("eq $rifle->{binID}"); return; }
	if ($bala && !$eq) { Commands::run("eq $bala->{binID}"); return; }
	if ($n < 50 && $estojo) { Commands::run("is $estojo->{binID}"); return; }
	setIf('buyAuto_1', 'Bullet');
	setIf('buyAuto_1_npc', 'prontera 146 104') unless AI::inQueue('buyAuto');
	setIf('buyAuto_1_minAmount', 50);
	# pede so o que o zeny paga (Bullet 1z): pedir 1500 sem dinheiro dava 'insufficient zeny' em loop
	my $lote = 100 * int(($char->{zeny} || 0) * 0.8 / 100); $lote = 1500 if $lote > 1500; $lote = 100 if $lote < 100;
	setIf('buyAuto_1_maxAmount', $lote);
	setIf('buyAuto_1_zeny', '> 100');
	if (!$n && $now - $arrowTp >= 60 && $field->baseName ne 'prontera') {
		$arrowTp = $now;
		AI::clear('route', 'mapRoute', 'move', 'attack', 'skill_use');
		message "[humano] Sem municao: indo comprar em Prontera\n";
		Commands::run("c \@ireneparty mapa prontera");
	}
}
sub setIf { my ($k, $v) = @_; configModify($k, $v, 1) if ($config{$k} // '') ne $v; }

# loja de pocao/venda da cidade mais perto do mapa atual: [npc, mapas que contam como "essa cidade"]
my @shops = (
	# mapas longe de cidade com loja (a de Yuno foi removida do servidor): compra no Consumiveis de Prontera
	[qr/^(yuno_fild|ein_fild)/,                             'prontera 146 104',   'prontera,prt_in'],
	[qr/^(prt_|prontera|mjolnir_0[1-4]|prt_sewb|prt_maze)/, 'prt_in 126 76',      'prontera,prt_in'],
	[qr/^(izlu|iz_dun|izlude)/,                             'izlude_in 57 110',   'izlude,izlude_in'],
	[qr/^(pay_|payon)/,                                     'payon_in01 5 49',       'payon,payon_in01,payon_in02,pay_arche'],
	[qr/^(alb|alberta|treasure)/,                           'alberta_in 182 97',  'alberta,alberta_in'],
	[qr/^(gef_|geffen|glast|orcsdun)/,                      'geffen_in 77 167',   'geffen,geffen_in'],
	[qr/^(moc_|morocc|anthell|in_sphinx|cmd_)/,             'morocc 146 103',     'morocc,morocc_in'],
	[qr/^(mjolnir|aldeba|alde_|c_tower)/,                   'aldeba_in 94 56',    'aldebaran,aldeba_in'],
	[qr/^(yuno|juno)/,                                      'yuno 218 97',        'yuno,yuno_in01'],
);
# mapa longe: quando vai comprar/vender, vai de NPC-teleporte pra Prontera (a volta e o teleporte do lider/seguidor)
sub farTick {
	my ($now) = @_;
	return if $config{smartLoot_owner} || !$field;
	my $indo = AI::inQueue('sellAuto', 'buyAuto');
	if (!$farShop) {
		return unless $indo && $field->baseName =~ /^(yuno_fild|ein_fild)/;
		$farShop = $now;
		if ($config{follow}) { $farFollow = 1; configModify('follow', 0, 1); AI::clear('follow'); }
		AI::clear('route', 'mapRoute', 'move', 'attack', 'skill_use');
		message "[humano] Compras: indo de NPC-teleporte pra Prontera\n";
		Commands::run("c \@ireneparty mapa prontera");
	} elsif ($now - $farShop > 300 || ($now - $farShop > 20 && !$indo)) {
		$farShop = 0;
		if ($farFollow) { $farFollow = 0; configModify('follow', 1, 1); }
	}
}

sub nearShop {
	my $m = $field->baseName;
	for my $s (@shops) { return ($s->[1], $s->[2]) if $m =~ $s->[0]; }
	my ($t) = split / /, ($config{humano_shop} || 'payon_in01 5 49');
	return ($config{humano_shop} || 'payon_in01 5 49', $t);
}

# [nome, peso, zeny minimo, id] da pocao da faixa de nivel
sub potTier {
	my $lv = $char->{lv} || 1;
	my @t = (['Red Potion', 7, 1500, 501], ['Orange Potion', 10, 8000, 502], ['Yellow Potion', 13, 8000, 503], ['White Potion', 15, 20000, 504]);
	my $i = $lv < 40 ? 0 : $lv < 60 ? 1 : $lv <= 75 ? 2 : 3;
	# nunca compra cura fraca demais pro HP (menos de 5% do HP maximo): o proprio bot a vende de volta e fica em loop
	my $min = ($char->{hp_max} || 0) * 0.05;
	$i++ while $i < 3 && ($healPts{ $t[$i][3] } // 0) < $min;
	# sem zeny pra pelo menos 10 da pocao do nivel: desce pra mais barata (pocao fraca e melhor que nenhuma)
	my %custo = (501 => 50, 502 => 200, 503 => 550, 504 => 1200);
	$i-- while $i > 0 && ($char->{zeny} || 0) * 0.6 < 10 * $custo{ $t[$i][3] };
	return $t[$i];
}
# estoque alvo: ate 125 pocoes, usando no maximo 25% da carga (margem grande como a do dono)
sub potTarget {
	my ($peso) = @_;
	my $cap = int(($char->{weight_max} || 2000) * 0.25 / $peso);
	$cap = 125 if $cap > 125;
	return $cap < 20 ? 20 : $cap;
}

my $kaahiT = 0;
sub healTick {
	my ($now) = @_;
	# Soul Linker: Kaahi cura sozinho quando apanha, economiza pocao (caiu na morte ou em 5 min: recasta)
	$kaahiT = 0 if $char && $char->{dead};
	if ($char && ($char->{jobID} // -1) == 4049 && !$char->{dead} && !$char->{sitting} && $now - $kaahiT > 300 && $char->{skills}{SL_KAAHI} && $char->{skills}{SL_KAAHI}{lv}
		&& ($char->{sp} || 0) > 200 && $field && $field->baseName !~ /^(prontera|prt_in)$/ && !AI::inQueue('NPC', 'deal', 'storageAuto', 'buyAuto')) {
		$kaahiT = $now; Commands::run("ss SL_KAAHI $char->{skills}{SL_KAAHI}{lv}");
	}
	return if $now - $lastHeal < 2;
	$lastHeal = $now;
	return unless $char->inventory && $char->inventory->isReady;
	my $hpPct = $char->{hp_max} ? 100 * $char->{hp} / $char->{hp_max} : 100;
	my $wPct = $char->{weight_max} ? 100 * $char->{weight} / $char->{weight_max} : 0;
	# cura que vale a pena pro nivel: pelo menos 5% do HP maximo (maca de 18 HP nao serve pra quem tem 2000)
	my $min = ($char->{hp_max} || 0) * 0.05;
	my $barata = $healPts{ potTier()->[3] };      # sem zeny, a pocao comprada tem que contar como cura
	$min = $barata if $barata < $min;
	my @bons = sort { $healPts{$a} <=> $healPts{$b} } grep { $healPts{$_} >= $min } keys %healPts;
	setIf('useSelf_item_0', join(',', map { $healName{$_} } @bons) || 'Red Potion');            # 30-60%: mais fraca primeiro
	setIf('useSelf_item_1', join(',', map { $healName{$_} } reverse @bons) || 'Red Potion');    # <30%: mais forte primeiro
	for my $id (keys %healPts) {                     # a fraca demais nao pega do chao e vende
		my $f = $healPts{$id} < $min ? 1 : 0;
		next if ($fraco{$id} // -1) == $f;
		$fraco{$id} = $f;
		$pickupitems{$id} = $f ? 0 : 1 if exists $pickupitems{$id} || $f;
		$items_control{$id} = $f ? { keep => 0, storage => 0, sell => 1 } : { keep => 125, storage => 0, sell => 1 };    # estoque maximo 125; passou disso vende o excesso
	}
	my $pts = 0;
	for my $it (@{ $char->inventory->getItems }) {
		my $v = $healPts{$it->{nameID}} or next;
		$pts += $v * $it->{amount} unless $fraco{$it->{nameID}};
	}
	return unless $config{humano_shop};
	my ($name, $peso, $zeny, $id) = @{ potTier() };
	my $max = potTarget($peso);
	# cabe no bolso: gasta no maximo 60% do zeny (o resto fica de reserva), nunca deixa de comprar por falta
	my %preco = (501 => 50, 502 => 200, 503 => 550, 504 => 1200);
	my $tem = 0; for my $it (@{ $char->inventory->getItems }) { $tem += $it->{amount} if $it->{nameID} == $id; }
	my $pode = $tem + int(($char->{zeny} || 0) * 0.6 / $preco{$id});
	$max = $pode if $pode < $max;
	# nao pede mais do que cabe na bolsa: o servidor recusa o lote inteiro e o bot fica em loop na loja
	if ($char->{weight_max}) { my $cabe = $tem + int(($char->{weight_max} * 0.88 - $char->{weight}) / $peso); $max = $cabe if $cabe < $max; }
	$max = $tem + 1 if $max <= $tem;
	setIf('buyAuto_0_maxAmount', $max);
	setIf('buyAuto_0_zeny', "> " . $preco{$id} * 2);
	# compra quando a cura na bolsa cai abaixo de 30% do estoque alvo
	my ($shopNpc, $towns) = nearShop();
	my %inTown0 = map { $_ => 1 } split /,/, $towns;
	# longe da cidade so volta com menos de 30%; ja na cidade da loja, repoe tudo ate 80%
	my $low = $pts < ($inTown0{$field->baseName} ? 0.8 : 0.3) * $max * $healPts{$id};
	# sem dinheiro pra repor mais que ~2 po��es: nao compra (senao compra 1 por vez em loop ate zerar o zeny); so compra se estiver sem cura nenhuma
	$low = 0 if $low && $max <= $tem + 2 && $pts > 0;
	# quebrado longe da cidade: nao viaja pra comprar 1 ou 2 pocoes (fica cacando, senta pra curar e junta zeny dos mobs)
	$low = 0 if $low && ($char->{zeny} || 0) < 3000 && !$inTown0{$field->baseName};
	unless (AI::inQueue('buyAuto', 'sellAuto')) {        # nao troca de loja no meio do caminho
		setIf('sellAuto_npc', $shopNpc);
		setIf('buyAuto_0_npc', $shopNpc);
	}
	my %inTown = map { $_ => 1 } split /,/, $towns;
	my $shopMap = $inTown{$field->baseName} ? $field->baseName : '';
	# seguindo o dono: so compra se ja estiver na cidade da loja, nunca larga ele no mapa
	# emergencia (zerou a cura) so pra quem nao tem Heal; quem cura com skill nunca larga o dono
	my $temHeal = $char->getSkillLevel(Skill->new(handle => 'AL_HEAL'));
	$low = 0 if $low && following() && $field->baseName ne $shopMap && ($pts > 0 || $temHeal);
	# fora da hora de comprar, desliga a compra (com 0 pocoes o OpenKore achava que faltava e ia embora)
	setIf('buyAuto_0', $low ? $name : '');
	setIf('buyAuto_0_minAmount', $low ? $max - 1 : 0);
	# G) Butterfly Wing: aproveita a viagem pra ter ate 15 na bolsa; sem cura nenhuma longe da cidade, volta voando
	setIf('buyAuto_2', $low ? 'Butterfly Wing' : '');
	setIf('buyAuto_2_npc', $shopNpc) unless AI::inQueue('buyAuto');
	setIf('buyAuto_2_minAmount', 3); setIf('buyAuto_2_maxAmount', 15);
	setIf('buyAuto_2_zeny', '> 4600');    # sem dinheiro pro lote cheio o servidor recusa e o bot fica em loop na loja
	flyHome($now) if $low && $pts == 0 && !following() && !$shopMap;
	AI::clear('buyAuto') if !$low && AI::inQueue('buyAuto') && following() && !gearPending() && !$config{buyAuto_5};
	# vender: seguindo o dono, so quando estiver na cidade da loja (nunca larga ele no mapa)
	# pesado (>=85%) vende mesmo seguindo o lider, senao trava nos 90% sem atacar
	my $canSell = !(following() && $field->baseName ne $shopMap) || ($char->{weight_max} && $char->{weight} * 100 >= $char->{weight_max} * 85);
	setIf('sellAuto', $canSell ? 1 : 0);
	# pesado e ja na cidade: a compra nao deixava a venda rodar, entao forca o autosell
	our $vendaForcada;
	if ($shopMap && $char->{weight_max} && $char->{weight} * 100 >= $char->{weight_max} * 85 && $now - ($vendaForcada || 0) >= 120 && !AI::inQueue('sellAuto', 'NPC', 'deal', 'storageAuto')) {
		$vendaForcada = $now;
		AI::clear('buyAuto', 'route', 'mapRoute', 'move');
		message "[humano] Pesado na cidade: vendendo antes de comprar\n";
		# revolver/adaga repetidos estao na lista de leilao (nunca vendiam) e e o que trava o peso; o equipado nao e vendido
		$items_control{$_} = { keep => 0, storage => 0, sell => 1 } for (13127, 28705);
		Commands::run('autosell');
	}
	AI::clear('sellAuto') if !$canSell && AI::inQueue('sellAuto');

}

# --- suporte: anda com pelo menos 5 Folhas de Yggdrasil (Consumiveis da praca de Prontera, 10.000z)
#     e revive quem da party cair perto
my %suporte = (Irene => 1, Lyra => 1);
my ($lastLeaf, $lastRevive) = (0, 0);
my $reviveTarget;
sub leafCount { my $n = 0; for my $it (@{ $char->inventory->getItems }) { $n += $it->{amount} if $it->{nameID} == 610; } return $n; }
sub leafTick {
	my ($now) = @_;
	return unless $suporte{$char->{name}};
	return if $now - $lastLeaf < 5;
	$lastLeaf = $now;
	return unless $char->inventory && $char->inventory->isReady;
	$items_control{610} = { keep => 99999, storage => 0, sell => 0 };
	$pickupitems{610} = 2;
	my $n = leafCount();
	my $falta = 5 - $n;
	# compra so estando em Prontera (unica loja que vende); sem nenhuma e sozinha, vai buscar
	my $ok = $falta > 0 && ($char->{zeny} || 0) >= 10000 * $falta + 5000
		&& ($field->baseName eq 'prontera' || ($n == 0 && !following()));
	setIf('buyAuto_3', $ok ? 'Yggdrasil Leaf' : '');
	setIf('buyAuto_3_npc', 'prontera 146 104');
	setIf('buyAuto_3_minAmount', $ok ? 4 : 0);
	setIf('buyAuto_3_maxAmount', 5);
}
sub reviveTick {
	my ($now) = @_;
	return unless $suporte{$char->{name}};
	return if $now - $lastRevive < 2 || $char->{dead};
	return unless $char->inventory && $char->inventory->isReady && $playersList;
	my $leaf = $char->inventory->getByNameID(610) or return;
	my $users = ($char->{party} && $char->{party}{users}) || {};
	my $res = $char->getSkillLevel(Skill->new(handle => 'ALL_RESURRECTION'));
	for my $p (@{ $playersList->getItems }) {
		next unless $p->{dead} && $users->{$p->{ID}};
		my $d = distance($char->{pos_to}, $p->{pos_to});
		if ($d > 7) {
			main::ai_route($field->baseName, $p->{pos_to}{x}, $p->{pos_to}{y}, distFromGoal => 2, attackOnRoute => 0, noSitAuto => 1)
				unless AI::inQueue('route') && ($reviveTarget // '') eq $p->{ID};
			$reviveTarget = $p->{ID};
			return;
		}
		$lastRevive = $now + 3;
		if ($res && $char->{sp} >= 60) {
			$messageSender->sendSkillUse(54, $res, $p->{ID});
		} else {
			$leaf->use;                                  # abre o alvo da Folha
			$messageSender->sendSkillUse(54, 1, $p->{ID});
		}
		message "[humano] Revivendo $p->{name}\n";
		if (($config{smartLoot_owner} || '') eq $p->{name}) { Commands::run("pm \"$p->{name}\" levanta ai!"); }
		else { say_later(1, "p levanta ai, $p->{name}!"); }
		return;
	}
}

# --- 5) equipamento: veste o que for melhor (tabela do item_db, por classe e nivel)
%jobName = (0 => 'Novice', 1 => 'Swordman', 2 => 'Mage', 3 => 'Archer', 4 => 'Acolyte', 5 => 'Merchant', 6 => 'Thief',
	7 => 'Knight', 8 => 'Priest', 9 => 'Wizard', 10 => 'Blacksmith', 11 => 'Hunter', 12 => 'Assassin', 14 => 'Crusader',
	15 => 'Monk', 16 => 'Sage', 17 => 'Rogue', 18 => 'Alchemist', 19 => 'BardDancer', 20 => 'BardDancer', 23 => 'SuperNovice',
	4046 => 'Taekwon', 4047 => 'StarGladiator', 4049 => 'SoulLinker', 24 => 'Gunslinger', 25 => 'Ninja',
	# renascidos usam a mesma tabela de equipamento da classe base
	4001 => 'Novice', 4002 => 'Swordman', 4003 => 'Mage', 4004 => 'Archer', 4005 => 'Acolyte', 4006 => 'Merchant', 4007 => 'Thief',
	4008 => 'Knight', 4009 => 'Priest', 4010 => 'Wizard', 4011 => 'Blacksmith', 4012 => 'Hunter', 4013 => 'Assassin', 4015 => 'Crusader',
	4016 => 'Monk', 4017 => 'Sage', 4018 => 'Rogue', 4019 => 'Alchemist', 4020 => 'BardDancer', 4021 => 'BardDancer');
my %gear;   # id => [slots, atk, matk, def, cartas, nivel, {classes}, tipo]
my $lastGear = 0;
sub loadGear {
	my $f = Settings::getControlFilename('humano_gear.txt') or return;
	open my $fh, '<', $f or return;
	while (<$fh>) {
		next if /^#/;
		my ($id, $sl, $atk, $matk, $def, $c, $lv, $cl, $t) = split;
		next unless $t;
		$gear{$id} = [[split /,/, $sl], $atk, $matk, $def, $c, $lv, { map { $_ => 1 } split /,/, $cl }, $t];
	}
	close $fh;
}
sub nCards { my $c = $_[0]{cards} // ''; return scalar grep { $_ } unpack('v4', $c . ("\0" x 8)); }
sub gearScore {
	my ($it) = @_;
	my $g = $gear{$it->{nameID}} or return -1;
	my $mago = ($jobName{$char->{jobID}} // '') =~ /Mage|Wizard|Sage|Acolyte|Priest|Monk|SoulLinker/ ? 1 : 0;
	my $sc = $g->[3] * 4 + $g->[4] * 2 + nCards($it) * 8 + ($it->{upgrade} || 0) * 3;
	$sc += $mago ? $g->[2] * 2 + $g->[1] * 0.3 : $g->[1] + $g->[2] * 0.2;
	return $sc;
}
# arqueiro nunca troca o arco por arma corpo a corpo (ficaria sem ataque a distancia)
sub archerNoMelee {
	my ($g, $job) = @_;
	return 0 unless ($job // '') =~ /Archer|Hunter|Ranger/;
	return (grep({ $_ eq 'rightHand' } @{ $g->[0] }) && $g->[7] !~ /Bow/) ? 1 : 0;
}

# arma so de Gunslinger/Ninja: ninguem do grupo usa
sub semDono { my ($g) = @_; return $g && keys %{ $g->[6] } && !grep { !/Gunslinger|Ninja|Rebellion|Kagerou|Oboro/ } keys %{ $g->[6] }; }

# seguidor nunca passa na cidade: pesado e com equipamento de valor parado, vai de NPC ate Prontera e guarda no Kafra
my ($kafraAte, $kafraCool, $kafraAct) = (0, 0, 0);
sub kafraTick {
	my ($now) = @_;
	return 0 if $config{smartLoot_owner} || !$field || !$char->{weight_max} || !$char->inventory->isReady;
	my @g = grep { !$_->{equipped} && $leilao{ $_->{nameID} } && !($_->{nameID} >= 4001 && $_->{nameID} <= 4499) } @{ $char->inventory->getItems };
	if (!$kafraAte) {
		return 0 unless $now >= $kafraCool && @g >= 3 && (100 * $char->{weight} / $char->{weight_max} >= 80 || $field->baseName eq 'prontera') && following();
		$kafraAte = $now + 240;
		message "[humano] Pesado: levando " . scalar(@g) . " item(ns) pro Kafra de Prontera\n";
		AI::clear('follow', 'route', 'mapRoute', 'move', 'attack');
	}
	if (!@g || $now >= $kafraAte) {
		Commands::run('storage close') if $char->storage && $char->storage->isReady;
		$kafraAte = 0; $kafraCool = $now + 1800;
		configModify('follow', 1, 1); configModify('attackAuto', 2, 1);
		message "[humano] Kafra: feito, voltando pro grupo\n";
		return 0;
	}
	setIf('follow', 0); setIf('attackAuto', 0);
	AI::clear('follow') if AI::inQueue('follow');
	if ($field->baseName ne 'prontera') { cWarp($now, 'prontera'); return 1; }
	return 1 if $now - $kafraAct < 3;
	if ($char->storage && $char->storage->isReady) {
		$kafraAct = $now;
		Commands::run("storage add $g[0]{binID}");
	} elsif (!cNear(146, 89, 3)) {
		if (!AI::inQueue('route', 'move')) { $kafraAct = $now; Commands::run('move prontera 146 89'); }
	} elsif (!AI::inQueue('NPC')) { $kafraAct = $now + 8; Commands::run('talknpc 146 89 c r1'); }
	return 1;
}

# equipamento: so pega upgrade possivel (da minha classe, ate 10 niveis acima), item de valor (leilao), BIS e cartas; arqueiro pega flechas
my (%bisIds, $lootKey);
sub lootFilter {
	return unless $char && $char->{jobID} && @pegarIds;
	my $job = $jobName{$char->{jobID}} // return;
	my $lv = $char->{lv} || 1;
	my $key = "$job:" . int($lv / 5);
	return if defined $lootKey && $lootKey eq $key;
	$lootKey = $key;
	loadGear() unless %gear;
	unless (%bisIds) {
		if (my $bf = Settings::getControlFilename('humano_bis.txt')) {
			if (open my $fh, '<', $bf) { while (<$fh>) { next if /^\s*#/; my ($id) = split; $bisIds{$id} = 1 if $id; } close $fh; }
		}
		$bisIds{0} = 1 unless %bisIds;
	}
	my ($on, $off) = (0, 0);
	for my $id (@pegarIds) {
		my $g = $gear{$id};
		my $ok = ($id >= 4001 && $id <= 4499) || ($leilao{$id} && !semDono($g)) || $bisIds{$id}
		      || ($g && $g->[6]{$job} && $g->[5] <= $lv + 10 && !archerNoMelee($g, $job))
		      || ($id >= 1750 && $id <= 1775 && $job =~ /Archer|Hunter|Ranger/);
		$pickupitems{$id} = $ok ? 1 : 0;
		$ok ? $on++ : $off++;
	}
	message "[humano] loot de equipamento ($job, nv $lv): $on liberados, $off ignorados\n";
}

sub canWear {
	my ($it) = @_;
	my $g = $gear{$it->{nameID}} or return 0;
	my $job = $jobName{$char->{jobID}} // return 0;
	return 0 unless $it->{identified} && $g->[6]{$job} && ($char->{lv} || 1) >= $g->[5];
	return 0 if archerNoMelee($g, $job);
	# duas maos: so arco (arqueiro) e cajado (mago); o resto prefere escudo
	return 0 if grep({ $_ eq 'leftHand' } @{ $g->[0] }) && grep({ $_ eq 'rightHand' } @{ $g->[0] }) && $g->[7] !~ /Bow|Staff|Revolver/;
	return 1;
}
# arco/cajado de duas maos ocupa as duas maos: escudo desequiparia a arma
sub twoHander {
	for my $k ('rightHand', 'leftHand') {
		my $e = $char->{equipment}{$k} or next;
		my $g = $gear{$e->{nameID}} or next;
		return 1 if $g->[7] =~ /Bow/ && grep({ $_ eq 'leftHand' } @{ $g->[0] });
		return 1 if grep({ $_ eq 'leftHand' } @{ $g->[0] }) && grep({ $_ eq 'rightHand' } @{ $g->[0] });
	}
	return 0;
}
sub gearTick {
	my ($now) = @_;
	return if $now - $lastGear < 20;
	$lastGear = $now;
	return if busy() || $char->{dead} || !$char->inventory || !$char->inventory->isReady;
	loadGear() unless %gear;
	my %slotKey = (acc => ['leftAccessory', 'rightAccessory']);
	for my $it (@{ $char->inventory->getItems }) {
		next if $it->{equipped} || !canWear($it);
		my $g = $gear{$it->{nameID}};
		next if twoHander() && grep({ $_ eq 'leftHand' } @{ $g->[0] }) && !grep({ $_ eq 'rightHand' } @{ $g->[0] });   # escudo com arco/arma de 2 maos
		my @keys = map { @{ $slotKey{$_} || [$_] } } @{ $g->[0] };
		my ($cur, %vi) = (0);
		if ($g->[0][0] eq 'acc') {        # acessorio: compara com o pior dos dois
			my @s = map { my $e = $char->{equipment}{$_}; $e ? gearScore($e) : 0 } @keys;
			$cur = $s[0] < $s[1] ? $s[0] : $s[1];
		} else {
			for my $k (@keys) { my $e = $char->{equipment}{$k} or next; next if $vi{$e->{ID}}++; $cur += gearScore($e); }
		}
		my $new = gearScore($it);
		$new = $cur + 100 if $g->[7] =~ /Bow/ && !twoHander();   # arqueiro sem arco: arco sempre ganha do escudo
		next unless $new > $cur + 2;
		message "[humano] Equipamento melhor: $it->{name} ($new > $cur)\n";
		$it->equip;
		$lastGear = $now + 5;
		return;
	}
}


# --- 5b) compra de equipamento nas lojas de NPC da cidade: o melhor que a classe/nivel veste e o zeny paga
my (%preco, %lojaEq, $lastBuyGear);
sub loadBuyData {
	return if %preco;
	for my $pair (['humano_precos.txt', \%preco], ['humano_lojas.txt', \%lojaEq]) {
		my $f = Settings::getControlFilename($pair->[0]) or next;
		open my $fh, '<', $f or next;
		while (<$fh>) { next if /^#/; chomp; my ($id, $v) = split /\t/, $_, 2; $pair->[1]{$id} = $v if $id && defined $v; }
		close $fh;
	}
}
sub gearBuyTick {
	my ($now) = @_;
	return if $now - ($lastBuyGear // 0) < 90;
	$lastBuyGear = $now;
	return unless inTown() && !busy() && !$char->{dead} && $char->inventory && $char->inventory->isReady;
	loadGear() unless %gear;
	loadBuyData();
	my $job = $jobName{$char->{jobID}} // return;
	my $zeny = $char->{zeny} || 0;
	my (undef, $towns) = nearShop();
	my %town = map { $_ => 1 } split /,/, ($towns || '');
	# o que ja foi comprado e ainda nao vestido: espera o gearTick
	for my $it (@{ $char->inventory->getItems }) { return if !$it->{equipped} && $gear{$it->{nameID}} && $preco{$it->{nameID}} && canWear($it); }
	my ($melhor, $ganho, $npc) = (0, 3);
	if ($job =~ /Archer|Hunter|Ranger/ && !twoHander() && $zeny >= 1500) {      # sem arco nao ha como atacar: compra o Bow [3]
		my $tem = 0; for my $it (@{ $char->inventory->getItems }) { $tem = 1 if $gear{$it->{nameID}} && $gear{$it->{nameID}}[7] =~ /Bow/; }
		if (!$tem) { for my $w (split /;/, ($lojaEq{1701} || '')) { my ($m) = split / /, $w; if ($town{$m}) { ($melhor, $ganho, $npc) = (1701, 100, $w); last; } } }
	}
	for my $id (keys %preco) {
		last if $melhor == 1701;
		my $g = $gear{$id} or next;
		next unless $g->[6]{$job} && ($char->{lv} || 1) >= $g->[5];
		next if archerNoMelee($g, $job);
		my @sl = @{ $g->[0] };
		next if grep { $_ eq 'acc' || $_ eq 'robe' || $_ eq 'lowHead' || $_ eq 'midHead' } @sl;          # so arma, escudo, capacete, armadura, calcado
		next if grep({ $_ eq 'leftHand' } @sl) && grep({ $_ eq 'rightHand' } @sl) && $g->[7] !~ /Bow|Staff/;
		next if twoHander() && grep({ $_ eq 'leftHand' } @sl) && !grep({ $_ eq 'rightHand' } @sl);
		my $p = $preco{$id}; next unless $p > 0 && $p <= $zeny - 2500;                                  # sobra pra pocao
		# vendido nesta cidade?
		my $where; for my $w (split /;/, ($lojaEq{$id} || '')) { my ($m) = split / /, $w; if ($town{$m}) { $where = $w; last; } }
		next unless $where;
		my $cur = 0;
		for my $k (@sl) {
			my $e = $char->{equipment}{$k}; $cur += gearScore($e) if $e;
		}
		my $new = $g->[3] * 4 + $g->[4] * 2 + (($jobName{$char->{jobID}} // '') =~ /Mage|Wizard|Sage|Acolyte|Priest|Monk/ ? $g->[2] * 2 + $g->[1] * 0.3 : $g->[1] + $g->[2] * 0.2);
		next unless $new - $cur > $ganho;
		($melhor, $ganho, $npc) = ($id, $new - $cur, $where);
	}
	return unless $melhor;
	my $nome = Misc::itemNameSimple($melhor);
	$nome .= " [$gear{$melhor}[4]]" if ($gear{$melhor}[4] || 0) > 0;     # a loja lista itens com slot como 'Bow [3]'
	message "[humano] Vou comprar equipamento: $nome ($preco{$melhor}z, ganho $ganho) em $npc\n";
	$items_control{lc $nome} = { keep => 1, storage => 0, sell => 0 };   # a chave do OpenKore e o nome em minusculo, nao o id
	$buyGearId = $melhor;
	configModify('buyAuto_4', $nome, 1);
	configModify('buyAuto_4_npc', $npc, 1);
	configModify('buyAuto_4_minAmount', 0, 1);
	configModify('buyAuto_4_maxAmount', 1, 1);
	configModify('buyAuto_4_zeny', '> ' . ($preco{$melhor} + 500), 1);
}


# --- 5c) BIS: escolhe o mapa de caca onde dropa o melhor equipamento que a classe/nivel pode usar
my ($bisId, $lastBis, %bisData) = (0, 0);
sub bisTick {
	my ($now) = @_;
	return if $config{smartLoot_owner} || $now - $lastBis < 600;
	return unless $char && $char->{lv};
	$lastBis = $now;
	loadGear() unless %gear;
	unless (%bisData) {
		my $f = Settings::getControlFilename('humano_bis.txt');
		if ($f && open my $fh, '<', $f) { while (<$fh>) { next if /^#/; chomp; my ($id, $r) = split /\t/, $_, 2; $bisData{$id} = $r if $r; } close $fh; }
	}
	my $job = $jobName{$char->{jobID}} // return;
	my $mago = $job =~ /Mage|Wizard|Sage|Acolyte|Priest|Monk/ ? 1 : 0;
	my ($best, $bv, $bm, $bn) = (0, 0, '', '');
	for my $id (keys %bisData) {
		my $g = $gear{$id} or next;
		next unless $g->[6]{$job} && ($char->{lv} || 1) >= $g->[5];
		my @sl = @{ $g->[0] };
		next if grep({ $_ eq 'leftHand' } @sl) && grep({ $_ eq 'rightHand' } @sl) && $g->[7] !~ /Bow|Staff/;
		my $cur = 0; for my $k (@sl) { my $e = $char->{equipment}{$k}; $cur += gearScore($e) if $e; }
		my $new = $g->[3] * 4 + $g->[4] * 2 + ($mago ? $g->[2] * 2 + $g->[1] * 0.3 : $g->[1] + $g->[2] * 0.2);
		my $gain = $new - $cur; next if $gain < 4;
		for my $e (split /;/, $bisData{$id}) {
			my ($rate, $mob, $mlv, $map, $cnt) = split / /, $e;
			next if $mlv > $char->{lv} + 6 || $mlv < $char->{lv} - 10;
			my $v = $gain * $rate * ($cnt > 150 ? 150 : $cnt);
			($best, $bv, $bm, $bn) = ($id, $v, $map, "$mob/$mlv") if $v > $bv;
		}
	}
	if ($best && $bm ne $bisMap) {
		message "[humano] BIS: caçando item $best em $bm (monstro $bn)\n";
	}
	$bisMap = $best ? $bm : ''; $bisId = $best;
	# item BIS ja equipado: as copias na bolsa sao lixo e podem ser vendidas (senao acumulam ate travar por peso)
	$items_control{$best} = (grep { $_->{equipped} && $_->{nameID} == $best } @{ $char->inventory->getItems }) ? { keep => 0, storage => 0, sell => 1 } : { keep => 1, storage => 0, sell => 0 } if $best;
}

# --- 6) cartas: encaixa nos equipamentos as cartas mais baratas (as caras vao pro Leiloeiro)
my (%cardVal, %cardTried); my $cardPending; my $lastCard = 0;
sub cardTick {
	my ($now) = @_;
	return if $config{smartLoot_owner};             # suporte do dono manda carta pra ele
	return if $now - $lastCard < 8;
	$lastCard = $now;
	return if busy() || !$char->inventory || !$char->inventory->isReady;
	unless (%cardVal) {
		my $f = Settings::getControlFilename('humano_cartas.txt');
		if ($f && open my $fh, '<', $f) { while (<$fh>) { next if /^#/; my ($id, $v) = split; $cardVal{$id} = $v if $v; } close $fh; }
		$cardVal{0} = 1;
	}
	if ($cardPending) {                               # resposta do servidor: lista de equipamentos que aceitam a carta
		my ($card, $t) = @$cardPending;
		my $cand = $char->{cardMerge} && $char->{cardMerge}{candidates};
		if ($cand && %$cand) {
			my @c = sort { ($b->{equipped} ? 1 : 0) <=> ($a->{equipped} ? 1 : 0) } grep { $_ } values %$cand;
			my $alvo = $c[0];
			my $cd = $char->inventory->getByID($card);
			if ($alvo && $cd && $alvo->{equipped}) {
				message "[humano] Encaixando $cd->{name} em $alvo->{name}\n";
				$messageSender->sendCardMerge($cd->{ID}, $alvo->{ID});
			}
			$cardTried{$cd ? $cd->{nameID} : 0} = $now + ($alvo && $alvo->{equipped} ? 0 : 1800);
			undef $cardPending; delete $char->{cardMerge};
		} elsif ($now - $t > 6) {
			my $cd = $char->inventory->getByID($card);
			$cardTried{$cd->{nameID}} = $now + 1800 if $cd;   # nao cabe em nada agora: tenta de novo em 30 min
			undef $cardPending; Commands::run('card mergecancel'); delete $char->{cardMerge};
		}
		return;
	}
	for my $it (@{ $char->inventory->getItems }) {
		next unless $it->{nameID} >= 4001 && $it->{nameID} < 4500;
		next if ($cardTried{$it->{nameID}} || 0) > $now;
		next if ($cardVal{$it->{nameID}} || 100000) > 150000;   # carta de chefe/cara: vende
		$cardPending = [$it->{ID}, $now];
		Commands::run("card use $it->{binID}");
		return;
	}
}


# --- presentes do dono (troca ou correio): depois de receber, avisa por PM se o item serve
sub onGathered { my (undef, $a) = @_; push @gathered, [time, $a->{item}, $a->{amount}]; shift @gathered while @gathered > 80; }
sub onDealComplete {
	my $gave = $dealGave; $dealGave = 0;
	return if $gave || !$config{humano};                       # troca em que eu entreguei itens (Irene dando pro dono): nao e presente
	$giftFrom = time - 8; $giftWin = time + 3;
}
sub onMailList {
	my (undef, $a) = @_;
	my $dono = lc($config{humano_dono} || 'Gamasteers');
	$mailOwner = scalar grep { lc($_->{sender} // '') eq $dono } values %{ $a->{mails} || {} };
}
sub loadCardVals {
	return if %cardVal;
	my $f = Settings::getControlFilename('humano_cartas.txt');
	if ($f && open my $fh, '<', $f) { while (<$fh>) { next if /^#/; my ($id, $v) = split; $cardVal{$id} = $v if $v; } close $fh; }
	$cardVal{0} = 1;
}
sub giftVerdict {
	my ($it) = @_;
	my $id = $it->{nameID};
	loadGear() unless %gear;
	if ($gear{$id}) {                                              # equipamento
		my $g = $gear{$id};
		my $job = $jobName{$char->{jobID}} // '';
		return "nao e da minha classe" unless $g->[6]{$job};
		return "preciso do nivel $g->[5] (tenho $char->{lv})" if ($char->{lv} || 1) < $g->[5];
		return "preciso identificar antes de usar" unless $it->{identified};
		return "nao consigo usar" unless canWear($it);
		my @keys = map { $_ eq 'acc' ? ('leftAccessory', 'rightAccessory') : $_ } @{ $g->[0] };
		my ($cur, %vi) = (0);
		if ($g->[0][0] eq 'acc') { my @sc = map { my $e = $char->{equipment}{$_}; $e ? gearScore($e) : 0 } @keys; $cur = $sc[0] < $sc[1] ? $sc[0] : $sc[1]; }
		else { for my $k (@keys) { my $e = $char->{equipment}{$k} or next; next if $vi{$e->{ID}}++; $cur += gearScore($e); } }
		my $new = gearScore($it);
		return $cur ? ($new > $cur + 2 ? "melhor que o que eu uso, vou equipar" : "serve, mas o que eu uso ja e melhor") : "serve e meu slot esta vazio, vou equipar";
	}
	if ($id >= 4001 && $id < 4500) {                               # carta
		loadCardVals();
		my $v = $cardVal{$id} || 0;
		return $config{smartLoot_owner} ? "carta, te devolvo se quiser" : ($v && $v <= 150000 ? "carta que cabe no meu equipamento, vou encaixar" : "carta valiosa, vou mandar pro Leiloeiro");
	}
	if ($healPts{$id}) {
		my $min = ($char->{hp_max} || 0) * 0.05;
		return $healPts{$id} >= $min ? "cura boa pro meu nivel, vou usar" : "cura fraca pro meu HP, vou vender";
	}
	if (($it->{type} // -1) == 10) {
		return ($jobName{$char->{jobID}} // '') =~ /Archer|Hunter|Bard|Dancer|Ranger/ ? "flecha, eu uso" : "eu nao uso flecha";
	}
	return "bom item, vou pro Leiloeiro" if $leilao{$id};
	return "nao tenho uso, vou vender pro NPC";
}
sub giftTick {
	my ($now) = @_;
	return unless $giftWin && $now >= $giftWin;
	my $mail = $giftFrom && $mailAt && $mailAt >= $giftFrom - 1;     # a janela foi aberta pelo correio
	$giftWin = 0;
	return if $mail && !$mailOwner;                                    # correio sem carta do dono: so loot e devolucoes do leilao
	return unless flagOn('feedback') && $config{humano_chatty} && $char->inventory && $char->inventory->isReady;
	my (%qty, @order);
	for my $g (@gathered) { next if $g->[0] < $giftFrom; push @order, $g->[1] unless $qty{$g->[1]}; $qty{$g->[1]} += $g->[2]; }
	@gathered = ();
	return unless @order;
	my $dono = $config{humano_dono} || 'Gamasteers';
	my $n = 0;
	for my $name (@order) {
		my $it = $char->inventory->getByName($name) or next;
		if (++$n > 5) { say_later(2 * $n, "pm \"$dono\" ... e mais " . (@order - 5) . " itens"); last; }
		say_later(2 * $n, "pm \"$dono\" $name x$qty{$name}: " . giftVerdict($it));
	}
	message "[humano] Feedback de $n item(ns) enviado ao dono\n";
}
# o dono avisa por PM que mandou correio (mail, correio, mandei, enviei...): abre assim que puder
sub onOwnerPM {
	my (undef, $a) = @_;
	return unless $config{humano} && defined $a->{privMsgUser} && defined $a->{privMsg};
	return unless lc($a->{privMsgUser}) eq lc($config{humano_dono} || 'Gamasteers');
	return unless $a->{privMsg} =~ /mail|correio|rodex|mandei|enviei|presente|carta/i;
	return unless flagOn('correio');
	$mailGo = time;
	say_later(rnd(2, 5), "pm \"$a->{privMsgUser}\" ok, vou olhar o correio") if flagOn('feedback') && $config{humano_chatty};
}
# correio: abre quando chega carta nova (aviso automatico do servidor), a cada ~40 min e quando o dono avisa por PM
sub mailTick {
	my ($now) = @_;
	return if $now < $mailNext && !$mailGo;
	return if busy() || $char->{dead} || !flagOn('correio');
	$mailNext = $now + rnd(2200, 2800); $mailGo = 0; $mailOwner = 0; $mailAt = $now;
	$giftFrom = $now + 4; $giftWin = $now + 16;
	Commands::run('rodex open');
	say_later(4, 'rodex getall');
	say_later(18, 'rodex close');
}

# --- 4) mapa dificil: morreu 2 vezes em 30 min no mesmo mapa -> caca num mapa mais facil por 1 hora
my @deaths;
sub onDied {
	return unless $config{humano} && $field;
	my $now = time;
	push @deaths, [$now, $field->baseName];
	@deaths = grep { $now - $_->[0] < 1800 } @deaths;
}
sub dangerTick {
	my ($now) = @_;
	return if $config{smartLoot_owner} && following();
	if ($easyUntil) { ($easyUntil, $easyMap, @deaths) = (0, '') if $now > $easyUntil; return; }
	my $want = mapForLevel() or return;
	my $n = grep { $_->[1] eq $want } @deaths;
	if ($n >= 2 && !$easyUntil) {
		my @m = map { [split /:/] } split /\s*,\s*/, ($config{humano_maps} || '');
		my $prev;
		for my $x (@m) { last if $x->[1] eq $want; $prev = $x->[1]; }
		return unless $prev;
		($easyUntil, $easyMap) = ($now + 3600, $prev);
		message "[humano] $want ta pesado (morri $n vezes): indo pra $prev por 1 hora\n";
		say_later(rnd(5, 20), "p $want ta pesado demais, vou upar em $prev um pouco");
	}
}

# =====================================================================
# --- 2a classe: quest oficial completa, passo a passo, como um jogador
#     espera o nivel de classe 50 (quests mais curtas) e todos os pontos de skill gastos
# =====================================================================

my %segunda = (Kael => 'RoyalGuard', Tavi => 'Hunter', Selene => 'Wizard', Lyra => 'SoulLinker', Clint => 'Gunslinger');
my %QD;
my ($cq, $cStep, $cStart, $cTalk, $cMove, $cLog, $cTalked, $cSaid, $cWay, $cFight, $cItemSaid) = ('', 0, 0, 0, 0, '', 0, 0, 0, -1, 0);
my (@quiz, %drops);
sub cFile { return Settings::getControlFilename('config.txt') =~ s/config\.txt$/humano_classe.txt/r; }
sub cSave { if (open my $fh, '>', cFile()) { print $fh "$cq $cStep\n"; close $fh; } }
sub cLoad {
	if (open my $fh, '<', cFile()) { my $l = <$fh> // ''; close $fh; ($cq, $cStep) = split ' ', $l; $cq //= ''; $cStep ||= 0; }
	my $f = Settings::getControlFilename('humano_quiz.txt');
	if ($f && open my $q, '<', $f) { while (<$q>) { chomp; next if /^#/; my ($p, $o, $n) = split /\t/; push @quiz, [$p, $o, $n] if $n; } close $q; }
	$f = Settings::getControlFilename('humano_drops.txt');
	if ($f && open my $d, '<', $f) { while (<$d>) { chomp; next if /^#/; my ($id, $l) = split /\t/; $drops{$id} = [map { [split / /] } split /;/, ($l // '')]; } close $d; }
}
sub cSay { my ($t) = @_; Commands::run(($char->{party} && $char->{party}{joined} ? 'p ' : 'c ') . $t); }
sub cHave { my ($id) = @_; my $n = 0; for my $it (@{ $char->inventory->getItems }) { $n += $it->{amount} if $it->{nameID} == $id; } return $n; }
sub cWalkable {   # ponto do caminho em cima de NPC/parede: usa a celula livre mais perto
	my ($x, $y) = @_;
	return ($x, $y) unless $field && $field->can('isWalkable');
	return ($x, $y) if $field->isWalkable($x, $y);
	for my $r (1 .. 4) { for my $dy (-$r .. $r) { for my $dx (-$r .. $r) { return ($x + $dx, $y + $dy) if $field->isWalkable($x + $dx, $y + $dy); } } }
	return ($x, $y);
}
sub cNear { my ($x, $y, $d) = @_; my $p = $char->position or return 0; return abs($p->{x} - $x) <= $d && abs($p->{y} - $y) <= $d; }

# condicao de "etapa feita"
sub cDone {
	my ($c) = @_;
	return 0 unless $c;
	return $c->() if ref $c eq 'CODE';
	my $m = $field ? $field->baseName : '';
	my $p = $char->position || {};
	return 0 if defined $c->{map} && $m ne $c->{map};
	return 0 if defined $c->{notmap} && $m eq $c->{notmap};
	return 0 if defined $c->{msg} && $cLog !~ $c->{msg};
	return 0 if defined $c->{job} && ($char->{jobID} // -1) != $c->{job};
	return 0 if defined $c->{talked} && $cTalked < $c->{talked};
	return 0 if defined $c->{xmin} && ($p->{x} // 0) < $c->{xmin};
	return 0 if defined $c->{xmax} && ($p->{x} // 999) > $c->{xmax};
	return 0 if defined $c->{ymin} && ($p->{y} // 0) < $c->{ymin};
	return 0 if defined $c->{ymax} && ($p->{y} // 999) > $c->{ymax};
	if ($c->{items}) { for my $i (@{ $c->{items} }) { return 0 if cHave($i->[0]) < $i->[1]; } }
	return 1;
}
sub cGo { my ($i) = @_; $cStep = $i; $cStart = time; $cLog = ''; $cTalked = 0; $cWay = 0; $cItemSaid = 0; cSave(); message "[classe] $cq: etapa $i\n"; }
sub cFightMode {
	my ($f) = @_;
	return if $cFight == $f;
	$cFight = $f;
	configModify('attackAuto', $f, 1);
	configModify('route_randomWalk', 0, 1);
	configModify('lockMap', '', 1);
	configModify('follow', 0, 1);
}

# --- renascimento: o servidor faz a troca (bot_extras.txt); aqui o bot se ajusta ao nivel baixo
my %rbSkills = (
	Irene => 'AL_HOLYWATER 1, AL_DP 5, AL_HEAL 3, AL_BLESSING 5, AL_INCAGI 5, AL_HEAL 10, AL_BLESSING 10, AL_INCAGI 10, AL_ANGELUS 5, AL_RUWACH 1, AL_TELEPORT 2, AL_WARP 4, AL_PNEUMA 1, AL_DP 10, AL_ANGELUS 10, MG_SRECOVERY 4, PR_STRECOVERY 1, ALL_RESURRECTION 4, PR_KYRIE 10, PR_MAGNIFICAT 5, PR_GLORIA 5, PR_IMPOSITIO 5, PR_SUFFRAGIUM 3, AL_HEAL 10, PR_SANCTUARY 7, MG_SRECOVERY 10, PR_ASPERSIO 5, PR_LEXDIVINA 5, PR_TURNUNDEAD 5, PR_LEXAETERNA 1, PR_BENEDICTIO 5, PR_MAGNUS 10, PR_SANCTUARY 10',
	Selene => 'MG_COLDBOLT 5, MG_FIREBOLT 5, MG_SRECOVERY 5, MG_COLDBOLT 10, MG_FIREBOLT 10, MG_LIGHTNINGBOLT 10, MG_NAPALMBEAT 4, MG_SOULSTRIKE 5, MG_SIGHT 1, MG_FROSTDIVER 10, MG_FIREBALL 5, MG_FIREWALL 5, MG_SRECOVERY 10, MG_STONECURSE 1, WZ_EARTHSPIKE 5, WZ_HEAVENDRIVE 5, MG_NAPALMBEAT 1, MG_LIGHTNINGBOLT 1, WZ_JUPITEL 10, MG_SIGHT 1, WZ_SIGHTRASHER 10, MG_LIGHTNINGBOLT 4, MG_THUNDERSTORM 1, WZ_METEOR 10, MG_COLDBOLT 5, MG_FROSTDIVER 1, WZ_STORMGUST 10, WZ_ICEWALL 1, WZ_FROSTNOVA 5, WZ_QUAGMIRE 5',
	Tavi => 'AC_OWL 5, AC_DOUBLE 10, AC_VULTURE 10, AC_CONCENTRATION 10, AC_SHOWER 10, AC_OWL 10',
);
my ($rbLast, %rbAtk, %rbKeep) = (0);
sub rebirthTick {
	my ($now) = @_;
	my $id = $char->{jobID} // 0;
	return unless $id >= 4001 && $id <= 4021 && $now - $rbLast >= 5;
	$rbLast = $now;
	my $job = $jobName{$id} // '';
	# pontos de skill: AL/MG/AC primeiro, depois as da 2a classe
	my $list = $rbSkills{$char->{name}} // '';
	my $q = $job eq 'Hunter' ? $QD{Hunter} : $job eq 'Wizard' ? $QD{Wizard} : undef;
	$list .= ", $q->{skills}" if $q && $q->{skills};
	if ($list && ($config{skillsAddAuto_list} || '') ne $list) { configModify('skillsAddAuto_list', $list, 1); configModify('skillsAddAuto', 1, 1); }
	# equipamento antigo que ainda nao pode usar: vai pro armazem (nunca vende)
	for my $it (@{ $char->inventory->getItems }) {
		next if $it->{equipped} || !$gear{ $it->{nameID} } || $rbKeep{ $it->{nameID} }++;
		$items_control{ $it->{nameID} } = { keep => 0, storage => 1, sell => 0 };
	}
	setIf('storageAuto', 1);
	setIf('storageAuto_npc', $config{humano_bau_npc} || 'prontera 146 89');
	setIf('storageAuto_npc_type', 3);
	setIf('storageAuto_npc_steps', 'c r1');
	# nivel baixo nao acompanha o lider: caca sozinho no mapa do proprio nivel
	if (($char->{lv} || 1) < 90 && ($config{humano_leader} || '') ne '') {
		configModify('humano_leader', '', 1);
		configModify('follow', 0, 1) if ($config{followTarget} || '') ne ($config{humano_dono} || 'Gamasteers');
		AI::clear('follow', 'route', 'mapRoute', 'move');
	}
	# Sacerdotisa renascida nao acerta com arma: usa Heal como ataque nos mortos-vivos
	if (($id == 4005 || $id == 4009) && !exists $config{attackSkillSlot_0}) {
		my %h = (lvl => 10, sp => '> 20', dist => 7, maxDist => 8, monsters => 'Zombie, Skeleton, Soldier Skeleton, Archer Skeleton');
		configModify('attackSkillSlot_0', 'Heal', 1);
		configModify("attackSkillSlot_0_$_", $h{$_}, 1) for keys %h;
	}
	my $temMagia = 0;
	# magia de ataque ainda nao aprendida trava o ataque (nem usa a arma): desliga o bloco ate aprender
	for (my $i = 0; exists $config{"attackSkillSlot_$i"}; $i++) {
		my $nome = $config{"attackSkillSlot_$i"} or next;
		my $sk = eval { Skill->new(auto => $nome) } or next;
		my $sabe = $char->getSkillLevel($sk) ? 1 : 0;
		$temMagia ||= $sabe;
		setIf("attackSkillSlot_${i}_disabled", $sabe ? 0 : 1);
	}
	# sem arco/sem magia ainda, bate de perto (faca do renascimento)
	if (!$config{smartLoot_owner}) {
		%rbAtk = map { $_ => ($config{$_} // 1) } qw(attackDistance attackMaxDistance attackUseWeapon) unless %rbAtk;
		$rbAtk{runFromTarget} //= $config{runFromTarget} // 0;
		my $perto = $job eq 'Novice' || ($job eq 'Archer' || $job eq 'Hunter') && !twoHander() || ($id == 4003 || $job eq 'Wizard') && !$temMagia;
		setIf('attackDistance', $perto ? 1 : $rbAtk{attackDistance});
		setIf('attackMaxDistance', $perto ? 2 : $rbAtk{attackMaxDistance});
		# mago sem magia aprendida: sem isso nao ataca nada (config de mago desliga a arma e foge do alvo)
		setIf('attackUseWeapon', $perto ? 1 : $rbAtk{attackUseWeapon});
		setIf('runFromTarget', $perto ? 0 : $rbAtk{runFromTarget});
	}
}

sub classeTick {
	my ($now) = @_;
	if ($char->{name} eq 'Selene') { $items_control{$_} = { keep => 99999, sell => 0, storage => 0 } for (2796, 2797, 6151, 6152); }   # aneis da quest de warlock (pausada)
	my $qn = $segunda{$char->{name}} or return 0;
	my $q = $QD{$qn} or return 0;
	cLoad() unless @quiz || %drops;
	if (($char->{jobID} // -1) == $q->{to}) {                  # virou!
		if (($char->{points_skill} || 0) > 0 && ($config{skillsAddAuto_list} || '') ne $q->{skills}) { configModify('skillsAddAuto_list', $q->{skills}, 1); configModify('skillsAddAuto', 1, 1); }
		if ($classeOn) {
			if ($qn eq 'ArchBishop') { $::abAtiva = 0; $::abSemAgua = 0; $::holyTrip = 0; }
			$classeOn = 0; $cq = ''; $cStep = 0; cSave();
			configModify('skillsAddAuto_list', $q->{skills}, 1);
			configModify('sellAuto', 1, 1);
			configModify('attackAuto', 2, 1);
			configModify('follow', $config{humano_leader} && $config{humano_leader} ne $char->{name} ? 1 : 0, 1);
			$mon_control{all} = undef;
			cSay($q->{pronto});
			message "[classe] Troca de classe concluida: $qn\n";
		}
		return 0;
	}
	return 0 unless ($char->{jobID} // -1) == $q->{from} && ($char->{lv_job} || 0) >= ($q->{min} || 50);
	if (($char->{points_skill} || 0) > 0) {                   # a quest exige todos os pontos gastos
		if ($q->{gasta} && ($config{skillsAddAuto_list} || '') ne $q->{gasta}) { configModify('skillsAddAuto_list', $q->{gasta}, 1); configModify('skillsAddAuto', 1, 1); }
		return 0;
	}
	if (!$classeOn) {
		$classeOn = 1;
		($cq, $cStep) = ($qn, 0) if $cq ne $qn;
		cGo($cStep);
		cSay($q->{fala}) unless $cSaid++;
		AI::clear('route', 'move', 'attack', 'follow');
	}
	# Arch Bishop tem duas perguntas de digitar (senha da peregrinacao e a confissao)
	if ($qn eq 'ArchBishop' && $field && ($ai_v{'npc_talk'}{'talk'} // '') eq 'text') {
		if ($now - $cTalk > 3) { $cTalk = $now; Commands::run('talk text "' . ($field->baseName eq 'umbala' ? "I'm here for the Holy Pilgrimage" : 'forgive me') . '"'); }
		return 1;
	}
	# o teste do templario abre conversa sozinho (entra na fila NPC) e prende o personagem
	if ($field && $field->baseName =~ /^(job_cru|job_hunte|job_soul)$/ && ($talk{ID} || AI::inQueue('NPC'))
		|| $qn eq 'Warlock' && $field && $field->baseName eq 'splendide' && $talk{ID} && !AI::inQueue('NPC')
		|| $qn eq 'ArchBishop' && $field && $field->baseName =~ /^(yggdrasil01|job3_arch02)$/ && $talk{ID} && !AI::inQueue('NPC')) {
		if ($now - $cTalk > 3) { $cTalk = $now; Commands::run('talk cont'); }
		return 1;
	}
	return 1 if AI::inQueue('NPC');
	my $steps = $q->{steps};
	$cStep = 0 if $cStep > $#$steps;
	my $s = $steps->[$cStep];
	# caiu fora do teste (falhou, morreu, acabou o tempo): volta pra etapa indicada
	if ($s->{fail} && $field) {
		for my $f (@{ $s->{fail} }) { if ($field->baseName eq $f->[0]) { message "[classe] Fora do teste ($f->[0]): recomecando da etapa $f->[1]\n"; cGo($f->[1]); return 1; } }
	}
	if (cDone($s->{done})) { cGo($cStep + 1 > $#$steps ? $#$steps : $cStep + 1); return 1; }
	return $s->{run}->($now) if $s->{run};
	cFightMode($s->{fight} // 1);
	# monstros: so ataca os do nome certo (teste do cacador)
	if ($s->{only}) { %mon_control = (all => { attack_auto => 0 }, map { lc($_) => { attack_auto => 1 } } @{ $s->{only} }); }
	elsif ($s->{peace}) { $mon_control{all} = { attack_auto => 0 }; }
	else { delete $mon_control{all}; }
	return 1 if AI::inQueue('attack', 'skill_use') && ($s->{fight} // 1);
	my $m = $field->baseName;
	if (my $t = $s->{talk}) {
		my ($tm, $x, $y) = @$t;
		if ($m ne $tm || !cNear($x, $y, 4)) {
			if (!AI::inQueue('route', 'mapRoute', 'move') && $now - $cMove > 8) { $cMove = $now; Commands::run("move $tm $x $y"); }
			return 1;
		}
		if ($now - $cTalk > ($s->{every} || 12)) { $cTalk = $now; Commands::run("talknpc $x $y"); }
		return 1;
	}
	if (my $c = $s->{chat}) {                                  # sala de espera do teste
		if (!cNear($c->[0], $c->[1], 3)) { Commands::run("move $c->[0] $c->[1]") if !AI::inQueue('route', 'move') && $now - $cMove > 6 && ($cMove = $now); return 1; }
		if ($now - $cTalk > 10) { $cTalk = $now; Commands::run('chat join 0'); }
		return 1;
	}
	if ($s->{on} && $m ne $s->{on}) {                          # caiu fora do mapa do teste (reinicio, morte): recomeca
		message "[classe] Fora de $s->{on}: recomecando\n"; cGo($s->{restart} // 0); return 1;
	}
	if (my $w = $s->{walk}) {                                  # anda pelos pontos (pisa nos gatilhos)
		$cWay = $#$w if $cWay > $#$w;
		my ($x, $y) = cWalkable(@{ $w->[$cWay] });
		if (cNear($x, $y, 2)) {
			if ($cWay < $#$w) { $cWay++; $cMove = 0; }
			elsif ($now - $cMove > 15) { $cWay-- if $cWay > 0; }   # gatilho nao disparou: sai e pisa de novo
			return 1;
		}
		if (!AI::inQueue('route', 'move') && $now - $cMove > 4) { $cMove = $now; Commands::run("move $x $y"); }
		return 1;
	}
	if (my $its = $s->{items}) { return itemsStep($now, $its); }
	return 1;
}

# --- Templario: a etapa e decidida pela quest que esta no log (sobrevive a reinicio)
my @cruSet = ([957, 959, 1099, 901], [932, 1043, 1098, 1094], [958, 930, 1041, 1062]);
my %cruMapa = (957 => 'pay_dun00', 959 => 'beach_dun3', 1099 => 'cmd_fild03', 901 => 'pay_dun02', 932 => 'pay_dun01', 1043 => 'orcsdun01', 1098 => 'xmas_dun02', 1094 => 'pay_dun02', 958 => 'ayo_dun01', 930 => 'moc_pryd03', 1041 => 'mjo_dun03', 1062 => 'gef_dun01');
my ($cruWarp, $cruLog, $cruLast) = (0, 0, '');
my ($cruLoja, $cruLojaCool) = (0, 0);
sub cTem { my ($id) = @_; return $questList && $questList->{$id}; }
# preso numa sala do prt_in/prt_cas sem rota ate a loja: parado 45 s comprando/vendendo, sai pra Prontera
my ($prtPos, $prtSince) = ('', 0);
sub prtInTick {
	my ($now) = @_;
	return if $config{smartLoot_owner} || !$field || !$char || !$char->{pos_to};
	my $p = $field->baseName =~ /^(prt_in|prt_cas)$/ ? "$char->{pos_to}{x},$char->{pos_to}{y}" : '';
	if (!$p || $p ne $prtPos || !AI::inQueue('buyAuto', 'sellAuto')) { $prtPos = $p; $prtSince = $now; return; }
	return if $now - $prtSince < 45;
	$prtSince = $now;
	cWarp($now, 'prontera');
}
sub cWarp {
	my ($now, $map) = @_;
	return if $now - $cruWarp < 40;
	$cruWarp = $now;
	AI::clear('route', 'mapRoute', 'move', 'attack', 'skill_use');
	message "[classe] NPC-teleporte para $map\n";
	Commands::run("c \@ireneparty mapa $map");
}
# o NPC-teleporte pra prt_cas cai num patio sem saida: entra sempre por Prontera, a pe
sub cViaProntera {
	my ($now) = @_;
	my $m = $field->baseName; my $p = $char->position || {};
	my $preso = $m eq 'prt_cas' && ($p->{x} // 0) >= 60 && $p->{x} <= 100 && ($p->{y} // 0) < 60;
	return 0 if !$preso && $m =~ /^(prontera|prt_in|prt_church|prt_cas|job_cru)$/;
	cWarp($now, 'prontera');
	return 1;
}
sub cTalkAt {
	my ($now, $map, $x, $y) = @_;
	return 1 if cViaProntera($now);
	if ($field->baseName ne $map || !cNear($x, $y, 4)) {
		if (!AI::inQueue('route', 'mapRoute', 'move') && $now - $cMove > 8) { $cMove = $now; Commands::run("move $map $x $y"); }
		return 1;
	}
	if ($now - $cTalk > 12) { $cTalk = $now; Commands::run("talknpc $x $y"); }
	return 1;
}
sub cruStep {
	my ($now) = @_;
	my $m = $field->baseName;
	my $et = cTem(3015) ? 'final' : cTem(3013) || cTem(3014) ? 'purif' : cTem(3011) || cTem(3012) ? 'quiz' : cTem(3010) ? 'resist' : cTem(3009) ? 'anguish' : cTem(3006) ? 'itens0' : cTem(3007) ? 'itens1' : cTem(3008) ? 'itens2' : 'aceitar';
	if ($et ne $cruLast || $now - $cruLog > 300) { $cruLog = $now; $cruLast = $et; my $tem = $et =~ /^itens(\d)/ ? join(', ', map { "$_=" . cHave($_) } @{ $cruSet[$1] }) : ''; message "[classe] Templario: $et (nv $char->{lv}, mapa $m) $tem\n"; }
	$::classeSemLoja = $et !~ /^itens/;           # nas etapas de NPC/teste, ir comprar equipamento puxa pra longe
	# fora da coleta de itens nao vende: o sellAuto puxa pra loja no meio do caminho (e trava o ataque no teste)
	setIf('sellAuto', $::classeSemLoja ? 0 : 1);
	AI::clear('sellAuto') if $::classeSemLoja && AI::inQueue('sellAuto');
	delete $mon_control{all};
	if ($et =~ /^itens(\d)/) {
		my $arma = $char->{equipment}{rightHand};
		if ($arma && $arma->{nameID} == 1107 && ($char->{zeny} || 0) >= 55000 && $now > $cruLojaCool) {
			$cruLoja ||= $now;
			if ($now - $cruLoja > 300) { $cruLoja = 0; $cruLojaCool = $now + 3600; }
			else {
				cFightMode(1); $cFight = -1;
				cWarp($now, 'prontera') if $m !~ /^(prontera|prt_in)$/;
				return 0;
			}
		}
		my @falta = grep { cHave($_) < 10 } @{ $cruSet[$1] };
		return cFightMode(1) || cTalkAt($now, 'prt_cas', 251, 75) unless @falta;
		my ($id) = @falta; my $mp = $cruMapa{$id};
		$mon_control{$_} = { attack_auto => 0 } for $mp eq 'pay_dun02' ? ('hydra', 'mandragora', 'red plant') : ();   # nao largam o item e tomam o tempo
		$pickupitems{$id} = 2;
		$items_control{$_} = { keep => 99999, storage => 0, sell => 0 } for @{ $cruSet[$1] };
		configModify('lockMap', $mp, 1) if ($config{lockMap} || '') ne $mp;
		configModify('attackAuto', 2, 1) if ($config{attackAuto} || 0) != 2;
		configModify('route_randomWalk', 1, 1) unless $config{route_randomWalk};
		$cFight = -1;
		cWarp($now, $mp) if $m ne $mp && !AI::inQueue('sellAuto', 'buyAuto', 'storageAuto', 'NPC', 'deal');
		return 0;                                  # cacando: o resto do bot (pocao, venda) segue normal
	}
	# Rosary (vendido pela freira da igreja) equipado para os testes
	if ($et eq 'anguish' || $et eq 'resist' || $et eq 'purif') {
		my ($ros) = grep { $_->{nameID} == 2608 } @{ $char->inventory->getItems };
		if (!$ros) {
			return 1 if cViaProntera($now);
			cFightMode(1);
			setIf('buyAuto_6', 'Rosary'); setIf('buyAuto_6_npc', 'prt_church 108 124');
			setIf('buyAuto_6_minAmount', 0); setIf('buyAuto_6_maxAmount', 1);
			return 0;
		}
		setIf('buyAuto_6', '');
		if (!$ros->{equipped}) { if ($now - $cTalk > 5) { $cTalk = $now; Commands::run("eq $ros->{binID}"); } return 1; }
	}
	# dentro do teste nao da pra vender: o sellAuto fica tentando rota e trava o ataque (estoura os 4 min)
	if ($m eq 'job_cru') {
		my $p = $char->position || {};
		if (($p->{x} // 0) >= 150) {               # purificacao: pisa nos gatilhos e mata os mortos-vivos
			cFightMode(2);
			return 1 if AI::inQueue('attack', 'skill_use');
			# vai e volta pelas ondas sem pisar na saida (168,180): so sai depois dos 10 mortos
			my @w = $et eq 'final' ? ([168, 180]) : ([168, 45], [168, 80], [168, 115], [168, 150], [168, 115], [168, 80]);
			$cWay = 0 if $cWay > $#w;
			my ($x, $y) = cWalkable(@{ $w[$cWay] });
			if (cNear($x, $y, 2)) { if ($now - $cMove > 6) { $cWay = ($cWay + 1) % @w; $cMove = 0; } return 1; }
			if (!AI::inQueue('route', 'move') && $now - $cMove > 4) { $cMove = $now; Commands::run("move $x $y"); }
			return 1;
		}
		cFightMode(0);
		setIf('attackAuto', -1);                     # -1 = nem revida; matar um bicho aqui reprova
		$mon_control{all} = { attack_auto => -1 };
		AI::clear('attack', 'skill_use') if AI::inQueue('attack', 'skill_use');
		if (($p->{x} // 0) < 60 && ($p->{y} // 0) > 120) {   # sala de espera
			if (!cNear(24, 187, 3)) { if (!AI::inQueue('route', 'move') && $now - $cMove > 6) { $cMove = $now; Commands::run("move 24 185"); } }
			elsif ($now - $cTalk > 10) { $cTalk = $now; Commands::run('chat join 0'); }
			$cWay = 0;
			return 1;
		}
		if (!AI::inQueue('route', 'move') && $now - $cMove > 4) { $cMove = $now; Commands::run("move 98 105"); }
		return 1;
	}
	# ja entra no teste de paciencia sem atacar: matar qualquer bicho reprova
	if ($et eq 'resist') { cFightMode(0); setIf('attackAuto', -1); $mon_control{all} = { attack_auto => -1 }; } else { cFightMode(1); }
	return cTalkAt($now, 'prt_church', 95, 127) if $et eq 'quiz';
	return cTalkAt($now, 'prt_cas', 238, 94) if $et eq 'anguish' || $et eq 'resist';
	if ($et eq 'purif') {
		if (!cHave(523)) {
			my ($g) = grep { $_->{nameID} == 523 } @{ $itemsList->getItems };
			if ($g) { if ($now - $cTalk > 3) { $cTalk = $now; Commands::run("take $g->{binID}"); } return 1; }
		}
		if (!cHave(523)) { if ($now - $cItemSaid > 900) { $cItemSaid = $now; cSay('preciso de 1 Holy Water pra terminar a quest'); } return 1; }
		return cTalkAt($now, 'prt_cas', 261, 101);
	}
	return cTalkAt($now, 'prt_cas', 251, 75);          # aceitar a quest / trocar de classe
}

# --- Cacador: etapa decidida pela quest do log (sobrevive a reinicio)
my @hTraps = ([53,140,0,1], [54,141,0,0], [55,141,0,0], [55,140,0,0], [54,140,0,0], [52,138,0,0], [53,138,0,0], [62,140,0,1], [63,140,0,1], [64,140,0,0], [64,141,0,0], [65,140,0,0], [65,141,0,0], [62,138,0,0], [63,138,0,0], [72,140,0,1], [73,140,0,1], [72,138,0,0], [72,138,0,0], [78,140,0,0], [78,141,0,0], [79,140,0,0], [79,141,0,0], [82,138,0,0], [82,139,0,0], [83,138,0,0], [83,139,0,0], [99,138,1,0], [99,139,1,0], [101,138,0,0], [101,139,0,0], [106,140,0,1], [107,140,0,1], [106,138,0,0], [107,138,0,0], [112,140,0,0], [112,141,0,0], [113,140,0,0], [113,141,0,0], [116,140,0,0], [116,141,0,0], [117,140,0,0], [117,141,0,0], [120,138,0,0], [120,139,0,0], [121,138,0,0], [121,139,0,0], [126,139,0,2], [127,139,0,2], [126,136,0,0], [127,136,0,0], [52,134,0,1], [53,134,0,1], [52,132,0,0], [53,132,0,0], [124,130,0,0], [124,131,0,0], [125,130,0,0], [125,131,0,0], [64,128,0,0], [64,129,0,0], [65,128,0,0], [65,129,0,0], [68,126,0,0], [68,127,0,0], [69,126,0,0], [69,127,0,0], [75,128,1,0], [75,129,1,0], [77,128,0,0], [77,129,0,0], [82,126,0,0], [82,127,0,0], [83,126,0,0], [83,127,0,0], [96,128,0,0], [96,129,0,0], [97,128,0,0], [97,129,0,0], [100,126,0,0], [100,127,0,0], [101,126,0,0], [101,127,0,0], [106,128,0,0], [106,129,0,0], [107,128,0,0], [107,129,0,0], [112,126,0,0], [112,127,0,0], [113,126,0,0], [113,127,0,0], [126,126,0,0], [126,127,0,0], [127,126,0,0], [127,127,0,0], [52,122,0,1], [52,122,0,1], [53,120,1,0], [54,121,0,0], [55,121,0,0], [55,120,0,0], [66,120,0,0], [66,121,0,0], [67,120,0,0], [67,121,0,0], [114,118,0,0], [114,119,0,0], [115,118,0,0], [115,119,0,0], [124,120,0,1], [125,120,0,1], [124,118,0,0], [125,118,0,0], [66,116,0,0], [66,117,0,0], [67,116,0,0], [67,117,0,0], [76,114,0,0], [76,115,0,0], [77,114,0,0], [77,115,0,0], [82,116,0,0], [82,117,0,0], [83,116,0,0], [83,117,0,0], [86,114,0,0], [86,115,0,0], [87,114,0,0], [87,115,0,0], [92,115,1,0], [92,114,1,0], [90,115,0,0], [102,116,0,0], [102,117,0,0], [103,116,0,0], [103,117,0,0], [114,114,0,0], [114,115,0,0], [115,114,0,0], [115,115,0,0], [54,110,0,1], [55,110,0,1], [54,108,0,0], [55,108,0,0], [64,112,0,0], [64,113,0,0], [65,112,0,0], [65,113,0,0], [80,110,0,0], [80,111,0,0], [81,110,0,0], [81,111,0,0], [90,108,0,6], [91,108,0,5], [91,102,0,0], [98,109,0,2], [99,109,0,2], [103,109,3,0], [103,108,3,0], [97,106,2,0], [96,107,1,0], [94,108,0,1], [95,109,0,0], [95,108,0,0], [94,106,0,0], [96,102,0,3], [97,102,0,3], [95,98,2,0], [94,99,1,0], [92,98,0,0], [112,110,0,0], [112,111,0,0], [113,110,0,0], [113,111,0,0], [126,108,0,1], [127,108,0,1], [126,106,0,0], [126,106,0,0], [53,102,1,1], [55,102,0,1], [53,100,1,0], [55,100,0,0], [64,106,0,0], [64,107,0,0], [65,106,0,0], [65,107,0,0], [66,100,0,0], [66,101,0,0], [67,100,0,0], [67,101,0,0], [86,106,0,1], [87,106,0,1], [82,104,5,0], [81,105,4,0], [76,105,0,0], [76,104,0,0], [78,101,0,2], [79,101,0,2], [76,99,1,0], [77,98,2,0], [74,99,0,0], [74,98,0,0], [82,100,0,0], [82,101,0,0], [83,100,0,0], [83,101,0,0], [106,104,0,0], [106,105,0,0], [107,104,0,0], [107,105,0,0], [112,104,0,1], [113,104,0,1], [112,102,0,0], [113,102,0,0], [54,92,0,0], [54,93,0,0], [55,92,0,0], [55,93,0,0], [52,90,0,0], [52,91,0,0], [53,90,0,0], [53,91,0,0], [64,92,0,0], [64,93,0,0], [65,92,0,0], [76,94,0,0], [76,95,0,0], [77,94,0,0], [77,95,0,0], [78,92,0,0], [78,93,0,0], [79,92,0,0], [79,93,0,0], [86,92,0,0], [86,93,0,0], [87,92,0,0], [87,93,0,0], [90,96,0,0], [90,97,0,0], [91,96,0,0], [91,97,0,0], [99,95,1,0], [99,94,1,0], [101,94,0,1], [100,93,0,0], [100,92,0,0], [101,92,0,0], [102,98,0,0], [102,99,0,0], [103,98,0,0], [103,99,0,0], [102,90,0,0], [102,91,0,0], [103,90,0,0], [103,91,0,0], [114,96,0,0], [114,97,0,0], [115,96,0,0], [115,97,0,0], [112,90,0,0], [112,91,0,0], [113,90,0,0], [113,91,0,0], [125,97,1,0], [125,96,1,0], [127,96,0,0], [127,97,0,0], [52,86,0,0], [52,87,0,0], [53,86,0,0], [53,87,0,0], [66,88,0,0], [66,89,0,0], [67,88,0,0], [67,89,0,0], [114,84,0,0], [114,85,0,0], [115,84,0,0], [115,85,0,0], [126,86,0,0], [126,87,0,0], [127,86,0,0], [127,87,0,0], [54,80,0,1], [55,80,0,1], [55,80,0,0], [55,78,0,0], [64,82,0,1], [65,82,0,1], [64,80,0,0], [65,80,0,0], [66,78,0,0], [66,79,0,0], [67,78,0,0], [67,79,0,0], [74,78,0,0], [74,79,0,0], [75,78,0,0], [75,79,0,0], [78,80,0,0], [78,81,0,0], [79,80,0,0], [79,81,0,0], [82,78,0,0], [82,79,0,0], [83,78,0,0], [83,79,0,0], [94,78,0,0], [94,79,0,0], [95,78,0,0], [95,79,0,0], [101,80,1,0], [101,81,1,0], [103,81,0,0], [103,80,0,0], [104,78,0,0], [104,79,0,0], [105,78,0,0], [105,79,0,0], [110,78,0,0], [110,79,0,0], [111,78,0,0], [111,79,0,0], [114,80,0,0], [114,81,0,0], [115,80,0,0], [115,81,0,0], [124,78,0,0], [124,79,0,0], [125,78,0,0], [125,79,0,0], [126,82,0,0], [126,83,0,0], [127,82,0,0], [127,83,0,0], [52,68,0,1], [53,68,0,1], [52,66,0,0], [53,66,0,0], [54,70,0,1], [55,70,0,1], [54,68,0,0], [55,68,0,0], [59,66,1,0], [59,67,1,0], [61,67,0,0], [61,66,0,0], [68,68,0,1], [69,68,0,1], [68,66,0,0], [69,66,0,0], [76,66,0,0], [76,67,0,0], [77,66,0,0], [77,67,0,0], [82,68,0,0], [82,69,0,0], [83,68,0,0], [83,69,0,0], [96,66,0,0], [96,67,0,0], [97,66,0,0], [97,67,0,0], [100,68,0,0], [100,69,0,0], [101,68,0,0], [101,69,0,0], [107,66,1,0], [107,67,1,0], [109,67,0,0], [109,66,0,0], [117,69,1,0], [117,68,1,0], [119,69,0,0], [119,68,0,0], [124,66,0,0], [124,67,0,0], [125,66,0,0], [125,67,0,0], [126,70,0,0], [126,71,0,0], [127,70,0,0], [127,71,0,0]);
my %hItens = (4002 => [[928, 5], [1019, 5], [509, 3]], 4003 => [[925, 3], [932, 5], [511, 3]], 4004 => [[1013, 3], [919, 3], [507, 5]],
	4005 => [[947, 3], [7033, 3], [914, 10]], 4006 => [[935, 9], [955, 9], [508, 9]], 4007 => [[913, 3], [938, 1], [948, 1]], 4008 => [[1027, 2], [942, 1], [1026, 1]]);
my %hMapa = (928 => 'prt_sewb4', 1019 => 'pay_fild10', 509 => 'gef_dun03', 925 => 'moc_fild02', 932 => 'pay_dun01', 511 => 'prt_fild08',
	1013 => 'prt_fild02', 919 => 'mjolnir_09', 507 => 'moc_fild01', 947 => 'pay_fild09', 7033 => 'mjolnir_06', 914 => 'prt_fild08',
	935 => 'gef_fild00', 955 => 'cmd_fild08', 508 => 'yuno_fild11', 913 => 'moc_pryd01', 938 => 'pay_fild04', 948 => 'pay_fild07',
	1027 => 'mjolnir_01', 942 => 'prt_fild03', 1026 => 'gef_fild02');
my @hSpawn = ([67, 80], [114, 78], [90, 92], [89, 127], [53, 73], [125, 70]);
my %hBad;
my ($hShot, $hStep, $hSpot, $hLog, $hLast) = (0, 0, 0, 0, '');
my $hExit = 0;   # hora em que o botao de saida foi ativado (o portal fica fora da visao)
sub hBlocked {
	my ($x, $y) = @_;
	unless (%hBad) { for my $t (@hTraps) { for my $dx (-$t->[2] .. $t->[2]) { for my $dy (-$t->[3] .. $t->[3]) { $hBad{($t->[0] + $dx) . ',' . ($t->[1] + $dy)} = 1; } } } }
	return $hBad{"$x,$y"} || !$field->isWalkable($x, $y);
}
sub hLine {   # linha reta livre (flecha)
	my ($x, $y, $tx, $ty) = @_;
	while ($x != $tx || $y != $ty) { $x += ($tx <=> $x); $y += ($ty <=> $y); return 0 unless $field->isWalkable($x, $y); }
	return 1;
}
# anda por um caminho sem armadilha: busca em largura e manda so o primeiro trecho RETO (o servidor nao desvia dele)
sub hWalk {
	my ($now, $goal) = @_;
	return if $now - $hStep < 0.5;
	my $p = $char->{pos_to} or return;
	my $me = $char->position;
	return if $me->{x} != $p->{x} || $me->{y} != $p->{y};
	$hStep = $now;
	my @q = ([$p->{x}, $p->{y}]); my %prev = ("$p->{x},$p->{y}" => 0); my $fim;
	while (@q) {
		my $c = shift @q;
		if ($goal->(@$c)) { $fim = $c; last; }
		for my $d ([1, 0], [-1, 0], [0, 1], [0, -1], [1, 1], [1, -1], [-1, 1], [-1, -1]) {
			my ($x, $y) = ($c->[0] + $d->[0], $c->[1] + $d->[1]);
			next if exists $prev{"$x,$y"} || hBlocked($x, $y);
			next if $d->[0] && $d->[1] && (hBlocked($c->[0] + $d->[0], $c->[1]) || hBlocked($c->[0], $c->[1] + $d->[1]));
			$prev{"$x,$y"} = $c; push @q, [$x, $y];
		}
	}
	if (!$fim) { message "[classe] Sem caminho livre de armadilha\n" if $now - $hLog > 20 && ($hLog = $now); return; }
	my @path; for (my $c = $fim; $c; $c = $prev{"$c->[0],$c->[1]"}) { unshift @path, $c; }
	return if @path < 2;
	my ($dx, $dy) = ($path[1][0] - $path[0][0], $path[1][1] - $path[0][1]);
	my $k = 1;
	$k++ while $k < $#path && $k < 6 && $path[$k + 1][0] - $path[$k][0] == $dx && $path[$k + 1][1] - $path[$k][1] == $dy;
	$messageSender->sendMove($path[$k][0], $path[$k][1]);
}
sub hTest {
	my ($now) = @_;
	my $p = $char->position || {};
	my ($x, $y) = ($p->{x} // 0, $p->{y} // 0);
	configModify('attackAuto', -1, 1) if ($config{attackAuto} // 0) != -1;
	configModify('route_randomWalk', 0, 1) if $config{route_randomWalk};
	configModify('itemsTakeAuto', 0, 1) if $config{itemsTakeAuto};
	$mon_control{all} = { attack_auto => -1 };
	AI::clear('attack', 'skill_use', 'route', 'mapRoute', 'move', 'take', 'items_take', 'items_gather', 'follow');
	my @fl = grep { $_->{nameID} >= 1750 && $_->{nameID} <= 1775 } @{ $char->inventory->getItems };
	if (@fl && !(grep { $_->{equipped} } @fl) && $now - $cTalk > 3) { $cTalk = $now; Commands::run("eq $fl[0]{binID}"); }
	if ($y < 55) {                                              # entrada: guia e sala de espera
		if (!cNear(178, 37, 2)) { hWalk($now, sub { abs($_[0] - 178) <= 1 && abs($_[1] - 36) <= 1 }); }   # passo direto: a rota do OpenKore era apagada a cada tick
		elsif ($now - $cTalk > 10) { $cTalk = $now; Commands::run('chat join 0'); }
		$hSpot = 0; $hExit = 0;
		return 1;
	}
	my @npc = @{ $npcsList->getItems };
	if ($now - $hExit < 100 || grep { $_->{pos} && abs($_->{pos}{x} - 89) <= 1 && abs($_->{pos}{y} - 139) <= 1 } @npc, @{ $portalsList->getItems }) {   # saida aberta
		hWalk($now, sub { abs($_[0] - 89) <= 1 && abs($_[1] - 139) <= 1 }); return 1;
	}
	if (grep { $_->{pos} && $_->{pos}{x} == 93 && $_->{pos}{y} == 101 } @npc) {                      # botao no centro
		if (abs($x - 93) <= 1 && abs($y - 101) <= 1) {           # ja em cima: sai e pisa de novo
			hWalk($now, sub { abs($_[0] - 93) == 3 }) if $now - $cTalk > 8 && !$talk{ID};
		} else { hWalk($now, sub { abs($_[0] - 93) <= 1 && abs($_[1] - 101) <= 1 }); }
		return 1;
	}
	my @alvo = sort { abs($a->{pos_to}{x} - $x) + abs($a->{pos_to}{y} - $y) <=> abs($b->{pos_to}{x} - $x) + abs($b->{pos_to}{y} - $y) }
		grep { ($_->{name_given} || $_->{name} || '') =~ /^Job Change Monster$/i && !$_->{dead} } @{ $monstersList->getItems };
	if (my $m = $alvo[0]) {
		my ($mx, $my) = ($m->{pos_to}{x}, $m->{pos_to}{y});
		if (abs($mx - $x) <= 7 && abs($my - $y) <= 7 && hLine($x, $y, $mx, $my)) {
			if ($now - $hShot > 0.7) { $hShot = $now; $messageSender->sendAction($m->{ID}, 0); }   # um tiro por vez: ataque continuo persegue o bicho por cima das armadilhas
		} else { hWalk($now, sub { abs($_[0] - $mx) <= 6 && abs($_[1] - $my) <= 6 && hLine($_[0], $_[1], $mx, $my) }); }
		return 1;
	}
	$hSpot %= @hSpawn;
	my ($sx, $sy) = @{ $hSpawn[$hSpot] };
	if (abs($x - $sx) <= 4 && abs($y - $sy) <= 4) { $hSpot++; return 1; }
	hWalk($now, sub { abs($_[0] - $sx) <= 4 && abs($_[1] - $sy) <= 4 });
	return 1;
}
# NPC em casa fechada: NPC-teleporte pra cidade de fora e entra andando
sub hTalk {
	my ($now, $map, $x, $y) = @_;
	my %cidade = (payon => 'payon', hu_in01 => 'hugel', payon_in02 => 'pay_arche', payon_in03 => 'payon');
	my $m = $field->baseName;
	if ($m ne $map && $m ne $cidade{$map}) { cWarp($now, $cidade{$map}); return 1; }
	if ($m ne $map || !cNear($x, $y, 4)) {
		if (!AI::inQueue('route', 'mapRoute', 'move') && $now - $cMove > 8) { $cMove = $now; Commands::run("move $map $x $y"); }
		return 1;
	}
	if ($now - $cTalk > 12) { $cTalk = $now; Commands::run("talknpc $x $y"); }
	return 1;
}
sub huntStep {
	my ($now) = @_;
	my $m = $field->baseName;
	my ($it) = grep { cTem($_) } 4002 .. 4008;
	my ($id) = grep { cTem($_) } 4000 .. 4013;
	my $et = $id // 'nova';
	my @falta = $it ? grep { cHave($_->[0]) < $_->[1] } @{ $hItens{$it} } : ();
	if ($et ne $hLast || $now - $cruLog > 300) { $hLast = $et; $cruLog = $now; message "[classe] Cacador: etapa $et (mapa $m) " . join(', ', map { "$_->[0]=" . cHave($_->[0]) . "/$_->[1]" } @falta) . "\n"; }
	$::classeSemLoja = !@falta;
	setIf('sellAuto', 0);   # vender no meio da coleta prende no portal (yuno_fild11)
	AI::clear('sellAuto') if AI::inQueue('sellAuto');
	setIf('follow', 0);
	AI::clear('follow') if AI::inQueue('follow');
	return hTest($now) if $m eq 'job_hunte';
	configModify('itemsTakeAuto', 2, 1) unless $config{itemsTakeAuto};
	delete $mon_control{all};
	if (@falta) {                                                # caca os itens do teste
		my ($i) = @{ $falta[0] }; my $mp = $hMapa{$i};
		for (@{ $hItens{$it} }) { $pickupitems{$_->[0]} = 2; $items_control{$_->[0]} = { keep => 99999, storage => 0, sell => 0 }; }
		configModify('lockMap', $mp, 1) if ($config{lockMap} || '') ne $mp;
		return 1 if $noArrow;   # sem flecha: o arrowTick leva pra comprar
		configModify('attackAuto', 2, 1) if ($config{attackAuto} || 0) != 2;
		configModify('route_randomWalk', 1, 1) unless $config{route_randomWalk};
		cWarp($now, $mp) if $m ne $mp && !AI::inQueue('sellAuto', 'buyAuto', 'storageAuto', 'NPC', 'deal');
		return 1;
	}
	configModify('lockMap', '', 1) if $config{lockMap};
	configModify('route_randomWalk', 0, 1) if $config{route_randomWalk};
	configModify('attackAuto', 1, 1) if ($config{attackAuto} // 0) != 1;
	return hTalk($now, 'hu_in01', 382, 382) if $et =~ /^(4001|400[2-8])$/;
	return hTalk($now, 'payon_in03', 131, 7) if $et eq '4009';
	return hTalk($now, 'payon_in02', 21, 31) if $et =~ /^(4010|4011|4012)$/;
	return hTalk($now, 'hu_in01', 386, 373);                     # entrevista e troca de classe
}

# --- Gunslinger (Aprendiz job 10): Miller em que_ng -> Wise Bull Horn em Payon -> itens cacados -> leite
my ($gsLast, $gsLog) = ('', 0);
my @gsItens = ([914, 3, 'prt_fild06'], [511, 3, 'prt_fild06'], [935, 10, 'gef_fild00'], [1013, 3, 'prt_fild02'], [1019, 1, 'pay_fild01'], [912, 3, 'xmas_dun01']);
sub gsMiller {
	my ($now) = @_;
	my $m = $field->baseName;
	if ($m ne 'que_ng' && $m ne 'einbroch') { cWarp($now, 'einbroch'); return 1; }
	if ($m ne 'que_ng' || !cNear(152, 167, 4)) {
		if (!AI::inQueue('route', 'mapRoute', 'move') && $now - $cMove > 8) { $cMove = $now; Commands::run('move que_ng 152 167'); }
		return 1;
	}
	if ($now - $cTalk > 12) { $cTalk = $now; Commands::run('talknpc 152 167'); }
	return 1;
}
sub gsCaca {
	my ($now, $mp) = @_;
	if ($field->baseName ne $mp) {   # fora do mapa: so NPC-teleporte, sem rota a pe (passava por mapa perigoso)
		configModify('lockMap', '', 1) if $config{lockMap};
		setIf('route_randomWalk', 0); setIf('attackAuto', 1);
		AI::clear('route', 'mapRoute', 'move') if AI::inQueue('route', 'mapRoute') && !AI::inQueue('NPC', 'deal', 'buyAuto');
		cWarp($now, $mp) if !AI::inQueue('NPC', 'deal');
		return 1;
	}
	configModify('lockMap', $mp, 1) if ($config{lockMap} || '') ne $mp;
	setIf('attackAuto', 2); setIf('route_randomWalk', 1);
	cWarp($now, $mp) if $field->baseName ne $mp && !AI::inQueue('NPC', 'deal');
	return 1;
}
sub gsStep {
	my ($now) = @_;
	my ($id) = grep { cTem($_) } 6020 .. 6024;
	my $et = $id // 'nova';
	my @falta = $et eq '6021' ? grep { cHave($_->[0]) < $_->[1] } @gsItens : $et eq '6023' ? grep { !cHave($_->[0]) } ([519, 1, 'moc_fild12']) : ();
	if ($et ne $gsLast || $now - $gsLog > 300) { $gsLast = $et; $gsLog = $now; message "[classe] Gunslinger: etapa $et (mapa " . $field->baseName . ") " . join(', ', map { "$_->[0]=" . cHave($_->[0]) . "/$_->[1]" } @falta) . "\n"; }
	$::classeSemLoja = !@falta;
	setIf('sellAuto', 0);
	AI::clear('sellAuto') if AI::inQueue('sellAuto');
	setIf('follow', 0);
	delete $mon_control{all};
	setIf('itemsTakeAuto', 2) unless $config{itemsTakeAuto};
	# compra de pocao disputava o teleporte da quest: sem dinheiro cancela; com dinheiro vai comprar em Prontera
	if (AI::inQueue('buyAuto')) {
		if (($char->{zeny} || 0) < 3000) { AI::clear('buyAuto', 'route', 'mapRoute', 'move'); }
		else {
			if ($field->baseName !~ /^(prontera|prt_in|alberta|alberta_in)$/) { AI::clear('buyAuto', 'route', 'mapRoute', 'move'); cWarp($now, 'prontera'); }
			return 1;
		}
	}
	if (@falta) {
		for (@gsItens, [519, 1]) { $pickupitems{$_->[0]} = 2; $items_control{$_->[0]} = { keep => 99999, storage => 0, sell => 0 }; }
		# Seal (Zargon) bate forte: o aprendiz so vai nele a partir do 45
		@falta = grep { $_->[0] != 912 || $char->{lv} >= 45 } @falta;
		return gsCaca($now, $char->{lv} < 40 ? 'prt_fild07' : 'prt_fild02') unless @falta;
		# Stainer e companhia matam o aprendiz fraco: antes do 30 so pega item facil, depois upa ate aguentar
		my ($facil) = grep { $char->{lv} >= 30 || $_->[0] == 914 || $_->[0] == 511 || $_->[0] == 935 || $_->[0] == 519 } @falta;
		return gsCaca($now, $facil ? $facil->[2] : 'moc_fild11');
	}
	configModify('lockMap', '', 1) if $config{lockMap};
	setIf('route_randomWalk', 0); setIf('attackAuto', 1);
	return gsMiller($now) if $et eq 'nova' || $et eq '6024';
	return hTalk($now, 'payon', 184, 65);
}

# --- Soul Linker (Taekwon job 50): Kid em Morroc -> 3 itens -> teste em job_soul
my ($slLast, $slLog) = ('', 0);
my ($slPos, $slPosT) = ('', 0);
my $soulNpc;   # ultima conversa no job_soul (pra fechar antes de falar com outro)
my %slMapa = (929 => 'moc_pryd03', 748 => 'mosk_dun03', 732 => 'moc_pryd04');   # Verit, Mavka, Isis
sub slStep {
	my ($now) = @_;
	my $m = $field->baseName;
	my $et = cTem(6008) ? 6008 : cTem(6007) ? 6007 : cTem(6006) ? 6006 : cTem(6005) ? 6005 : 'nova';
	my @falta = $et eq '6005' ? grep { !cHave($_) } 929, 748, 732 : ();
	if ($et ne $slLast || $now - $slLog > 300) { $slLast = $et; $slLog = $now; message "[classe] SoulLinker: etapa $et (mapa $m) falta @falta\n"; }
	$::classeSemLoja = !@falta;
	setIf('sellAuto', 0);
	AI::clear('sellAuto') if AI::inQueue('sellAuto');
	setIf('follow', 0);
	AI::clear('follow') if AI::inQueue('follow');
	if (AI::inQueue('buyAuto') && $m !~ /^(prontera|prt_in)$/) { AI::clear('buyAuto', 'route', 'mapRoute', 'move'); cWarp($now, 'prontera'); return 1; }
	return 1 if AI::inQueue('buyAuto');
	delete $mon_control{all};
	if (@falta) {
		my ($i) = @falta; my $mp = $slMapa{$i};
		for (929, 748, 732) { $pickupitems{$_} = 2; $items_control{$_} = { keep => 99999, storage => 0, sell => 0 }; }
		configModify('lockMap', $mp, 1) if ($config{lockMap} || '') ne $mp;
		configModify('attackAuto', 2, 1) if ($config{attackAuto} || 0) != 2;
		configModify('route_randomWalk', 1, 1) unless $config{route_randomWalk};
		configModify('itemsTakeAuto', 2, 1) unless $config{itemsTakeAuto};
		cWarp($now, $mp) if $m ne $mp && !AI::inQueue('buyAuto', 'storageAuto', 'NPC', 'deal');
		return 1;
	}
	configModify('lockMap', '', 1) if $config{lockMap};
	configModify('route_randomWalk', 0, 1) if $config{route_randomWalk};
	configModify('attackAuto', 1, 1) if ($config{attackAuto} // 0) != 1;
	if ($m eq 'job_soul') {
		my ($x, $y) = $et eq '6006' ? (30, 31) : $et eq '6007' ? (30, 35) : (35, 30);
		# 6007/6008: o servidor deixa clicar no NPC de longe, nao precisa chegar perto
		if ($et eq '6006' && !cNear($x, $y, 2)) {
			# o NPC ocupa a celula: anda ate duas casas antes dele
			my ($ax, $ay) = $et eq '6006' ? (30, 30) : $et eq '6007' ? (30, 33) : (33, 30);
			# o .fld do job_soul nao tem celula andavel: manda o passo direto pro servidor, sem rota
			if ($now - $cMove > 3) { $cMove = $now; AI::clear('route', 'mapRoute', 'move'); $messageSender->sendMove($ax, $ay); }
		} elsif ($now - $cTalk > 10) { $cTalk = $now; if ($et eq '6006') { $messageSender->sendMove(36, 36); } else { if ($soulNpc) { message "[classe] Fechando conversa aberta no teste\n"; $messageSender->sendTalkCancel($soulNpc); undef $soulNpc; $cTalk = $now - 8; } else { Commands::run("talknpc $x $y"); } } }
		return 1;
	}
	if ($m ne 'morocc_in' && $m ne 'morocc') { cWarp($now, 'morocc'); return 1; }
	# o NPC-teleporte e aleatorio e as vezes cai num bolso sem caminho: parado 30s = teleporta de novo
	my $pp = $char->{pos_to} || {}; my $k = "$m " . ($pp->{x} // 0) . ' ' . ($pp->{y} // 0);
	if ($k ne $slPos) { $slPos = $k; $slPosT = $now; }
	if (!($m eq 'morocc_in' && cNear(174, 30, 4)) && $now - $slPosT > 30) { $slPosT = $now; cWarp($now, 'morocc'); return 1; }
	if ($m ne 'morocc_in' || !cNear(174, 30, 4)) {
		if (!AI::inQueue('route', 'mapRoute', 'move') && $now - $cMove > 8) { $cMove = $now; Commands::run('move morocc_in 174 30'); }
		return 1;
	}
	if ($now - $cTalk > 12) { $cTalk = $now; Commands::run('talknpc 174 30'); }
	return 1;
}

# --- Arch Bishop (Irene). DESLIGADA: pra ligar, Irene => 'ArchBishop' no %segunda (e reiniciar o servidor por causa do @ireneparty mapa).
# Etapa decidida pela quest do log: 2187 peregrinacao, 2188 Yggdrasil, 2189 freira de Hugel, 2190/2191 arena.
# Na arena o pergaminho chama uma Valkyrie mercenaria, que e quem luta.
my %abSit;
my ($abLast, $abLog, $abFase, $abWay, $abPadre, $abAct) = ('', 0, 1, 0, 0, 0);
my @abRota1 = ([94, 123], [154, 211], [255, 268], [203, 286], [113, 322]);
my @abRota2 = ([207, 279], [278, 234], [190, 146], [206, 113], [244, 50]);
sub abIr {
	my ($now, $map, $x, $y) = @_;
	# yggdrasil01: a tabela de portais aponta 27,195, mas o warp do servidor fica em 26,193
	if ($field->baseName eq 'yggdrasil01' && cNear(27, 195, 3)) {
		if ($now - $cMove > 3) { $cMove = $now; AI::clear('route', 'mapRoute', 'move'); Commands::run('move 26 193'); }
		return 0;
	}
	my $porta = $map eq 'prt_church' ? 'prontera' : $map eq 'hu_in01' ? 'hugel' : $map;   # entra a pe pelo mapa de fora
	if ($field->baseName ne $map && $field->baseName ne $porta) { cWarp($now, $porta); return 0; }
	if ($field->baseName ne $map || !cNear($x, $y, 3)) {
		if (!AI::inQueue('route', 'mapRoute', 'move') && $now - $cMove > 8) { $cMove = $now; Commands::run("move $map $x $y"); }
		return 0;
	}
	return 1;
}
sub abFala { my ($now, $map, $x, $y) = @_; if (abIr($now, $map, $x, $y) && $now - $cTalk > 12) { $cTalk = $now; Commands::run("talknpc $x $y"); } return 1; }
sub abNpcEm { my ($x, $y) = @_; return scalar grep { !(grep { /BURROW|HIDE|HIDING|CLOAK|INVISIBLE/ } keys %{ $_->{statuses} || {} }) && abs($_->{pos}{x} - $x) <= 1 && abs($_->{pos}{y} - $y) <= 1 } @{ $npcsList->getItems }; }
sub abItem { my ($id) = @_; my ($i) = grep { $_->{nameID} == $id } @{ $char->inventory->getItems }; return $i; }
sub abStep {
	my ($now) = @_;
	return 0 if ($char->{lv} || 0) < 99;
	my $m = $field->baseName;
	my $et = cTem(2191) || cTem(2190) ? 'arena' : cTem(2189) ? 'freira' : cTem(2188) ? 'yggdrasil' : cTem(2187) ? 'peregrino' : 'aceitar';
	if ($et ne $abLast || $now - $abLog > 300) { $abLast = $et; $abLog = $now; message "[classe] ArchBishop: etapa $et (mapa $m)\n"; }
	$::classeSemLoja = 1; $::abAtiva = 1; $::holyTrip = 1;          # holyTrip: o smartloot para de seguir o dono
	$::abSemAgua = $et eq 'freira' || $et eq 'arena';
	setIf('sellAuto', 0); AI::clear('sellAuto') if AI::inQueue('sellAuto');
	setIf('follow', 0); AI::clear('follow') if AI::inQueue('follow');
	configModify('lockMap', '', 1) if $config{lockMap};
	setIf('route_randomWalk', 0); setIf('route_maxWarpFee', 10000);
	return abFala($now, 'prt_church', 103, 88) if $et eq 'aceitar';
	return abFala($now, 'umbala', 139, 227) if $et eq 'peregrino';
	return abFala($now, 'hu_in01', 205, 204) if $et eq 'freira';
	if ($et eq 'yggdrasil') {
		# depois de rezar o NPC devolve pra Umbala: fala com o padre uma vez antes de (re)ir a Yggdrasil
		if ($m eq 'yggdrasil01') { $abPadre = 0; abIr($now, 'yggdrasil01', 220, 47); return 1; }
		if ($m eq 'umbala' && !$abPadre) { abFala($now, 'umbala', 139, 227); $abPadre = 1 if $cTalk == $now; return 1; }
		abIr($now, 'yggdrasil01', 220, 47); return 1;
	}
	# arena
	if ($m eq 'job3_arch02') { abArena($now); return 1; }
	if (%abSit) { configModify($_, $abSit{$_}, 1) for keys %abSit; %abSit = (); }
	($abFase, $abWay) = (1, 0);
	if ($m eq 'job3_arch01') {
		if ($char->has_mercenary) { if ($now - $abAct > 5) { $abAct = $now; Commands::run('merc fire'); } return 1; }
		return abFala($now, 'job3_arch01', 29, 34);
	}
	if (abNpcEm(281, 275)) { return abFala($now, 'odin_tem02', 281, 275); }
	abIr($now, 'odin_tem02', 282, 263); return 1;
}
sub abArena {
	my ($now) = @_;
	setIf('mercenary_attackAuto', 2); setIf('attackAuto', 1);
	# sentar para recuperar cancela a caminhada na arena: desliga enquanto estiver la
	if (!%abSit) { %abSit = map { $_ => ($config{$_} // 0) } qw(sitAuto_hp_lower sitAuto_sp_lower); }
	setIf($_, 0) for qw(sitAuto_hp_lower sitAuto_sp_lower);
	if ($char->{sitting}) { AI::clear('sitAuto'); Commands::run('stand'); }
	my ($pa, $pb) = (abItem(12381), abItem(12382));
	$abFase = 3 if cHave(6154) >= 2;
	$abFase = 2, $abWay = 0 if $pb && $abFase < 2;
	my $scroll = $abFase == 1 ? $pa : $abFase == 2 ? $pb : undef;
	if ($scroll) {                                      # sem a Valkyrie o primeiro gatilho expulsa: usa antes de andar
		if ($now - $abAct > 3) { $abAct = $now; Commands::run("is $scroll->{binID}"); }
		return;
	}
	if ($abFase == 1 && abNpcEm(113, 327)) {             # venceu o 1o pesadelo: dispensa a mercenaria e fala
		if ($char->has_mercenary) { if ($now - $abAct > 3) { $abAct = $now; Commands::run('merc fire'); } return; }
		abFala($now, 'job3_arch02', 113, 327); return;
	}
	if ($abFase == 2 && abNpcEm(244, 46)) { abFala($now, 'job3_arch02', 244, 46); return; }
	if ($abFase == 3) { abIr($now, 'job3_arch02', 279, 234); return; }
	# pesadelo (morto-vivo) a vista: Heal da dano nele
	my ($boss) = grep { ($_->{nameID} || 0) == 2036 } @{ $monstersList->getItems };
	if ($boss && $now - $abAct > 2 && !AI::inQueue('skill_use')) { $abAct = $now; Commands::run("sm 28 $boss->{binID} 10"); return; }
	my @r = $abFase == 1 ? @abRota1 : @abRota2;
	$abWay = $#r if $abWay > $#r;
	my ($x, $y) = cWalkable(@{ $r[$abWay] });
	if (cNear($x, $y, 3)) { $abWay++ if $abWay < $#r; return; }
	if (!AI::inQueue('route', 'move') && $now - $cMove > 4) { $cMove = $now; Commands::run("move $x $y"); }
}

# --- Royal Guard (Kael): Heinrich em prt_cas -> 100 Burning Heart -> pano na igreja -> Schmidtz. Sem combate em sala
my ($rgLast, $rgLog, $rgTrace, $rgClicks) = ('', 0, -1, 0);
my @rgTraces = ([173,88], [158,103], [139,90], [126,62], [148,5], [185,72], [211,94], [185,125], [143,125], [105,115]);
sub rgTalk {
	my ($now, $map, $x, $y) = @_;
	if ($map eq 'prt_cas') { return cTalkAt($now, $map, $x, $y); }
	if ($field->baseName ne $map) { cWarp($now, $map) if !AI::inQueue('NPC', 'deal'); return 1; }
	if (!cNear($x, $y, 4)) {
		if (!AI::inQueue('route', 'mapRoute', 'move') && $now - $cMove > 8) { $cMove = $now; Commands::run("move $map $x $y"); }
		return 1;
	}
	if ($now - $cTalk > ($map eq 'gl_church' ? 7 : 12)) { $cTalk = $now; $rgClicks++; Commands::run("talknpc $x $y"); }
	return 1;
}
# --- Warlock (Selene): espaco distorcido em morocc -> aneis do Yoop -> Naga/Bradium Golem em spl_fild02 (so conta o ultimo golpe: vai sozinha)
# -> Yoop -> Mestre -> camara magica (3 ondas + Hollow Stone) -> Mestre
my ($wlLast, $wlLog, $wlEq) = ('', 0, 0);
sub wlSala {   # salas fechadas do spl_in02: a do Mestre so pelo espaco distorcido (splendide 141,284); a do Yoop pelo portal de splendide
	my ($now, $x, $y) = @_;
	my $m = $field->baseName; my $p = $char->position or return 1;
	my $yoop = $x < 70;
	my $dentro = $m eq 'spl_in02' && ($yoop ? ($p->{x} < 75 && $p->{y} > 210) : ($p->{x} > 62 && $p->{x} < 98 && $p->{y} > 90 && $p->{y} < 125));
	if ($dentro) {
		if (!cNear($x, $y, 4)) {
			if (!AI::inQueue('route', 'mapRoute', 'move') && $now - $cMove > 8) { $cMove = $now; Commands::run("move spl_in02 $x $y"); }
			return 1;
		}
		if ($now - $cTalk > 12) { $cTalk = $now; Commands::run("talknpc $x $y"); }
		return 1;
	}
	return 1 if AI::inQueue('NPC');
	if ($m ne 'splendide') { cWarp($now, 'splendide'); return 1; }
	if (!AI::inQueue('route', 'mapRoute', 'move') && $now - $cMove > 8) {
		$cMove = $now;
		if ($yoop) { Commands::run("move spl_in02 $x $y"); }
		else { $wlEq ^= 2; Commands::run(cNear(141, 284, 1) || ($wlEq & 2) ? "move 141 280" : "move 141 284"); }   # pisa no gatilho; se nao disparou, sai e pisa de novo
	}
	return 1;
}
sub wlStep {
	my ($now) = @_;
	my $m = $field->baseName;
	my $et = cTem(11112) ? 'fim' : cTem(11111) ? 'pedra' : cTem(11110) ? 'camara' : cTem(11109) ? 'rubis' : cTem(11108) ? 'mestre'
		: cTem(11107) ? 'caca' : cTem(11106) ? 'prova' : 'nova';
	my $pronto = cHave(6151) && cHave(6152);
	if ($et ne $wlLast || $now - $wlLog > 300) { $wlLast = $et; $wlLog = $now; message "[classe] Warlock: etapa $et (mapa $m) bradium=" . cHave(6151) . " cristal=" . cHave(6152) . "\n"; }
	my $caca = $et eq 'caca' && !$pronto;
	$::classeSemLoja = !$caca;
	$::wlAneis = $et eq 'caca';                    # o gearTick nao troca os aneis da quest
	setIf('sellAuto', 0);
	AI::clear('sellAuto') if AI::inQueue('sellAuto');
	setIf('follow', 0);
	AI::clear('follow') if AI::inQueue('follow');
	%mon_control = ();
	if (!$caca) { setIf('attackAuto', 2); setIf('route_randomWalk', 0); }
	configModify('lockMap', '', 1) if $config{lockMap} && !$caca;
	$pickupitems{$_} = 2 for (6151, 6152);
	$items_control{$_} = { keep => 99999, storage => 0, sell => 0 } for (2796, 2797, 6151, 6152, 12384, 12385, 12386, 12387);
	my @aneis = grep { $_->{nameID} == 2796 || $_->{nameID} == 2797 } @{ $char->inventory->getItems };
	if (AI::inQueue('buyAuto')) {
		if ($m =~ /^job3_war/) { AI::clear('buyAuto'); }   # no teste nao sai pra comprar
		elsif ($m !~ /^(prontera|prt_in)$/) { AI::clear('buyAuto', 'route', 'mapRoute', 'move'); cWarp($now, 'prontera'); }
		return 1;
	}
	if ($caca) {
		for my $it (@aneis) {
			next if $it->{equipped} || $now - $wlEq < 4;
			$wlEq = $now; Commands::run("eq " . ($it->{nameID} == 2796 ? 'leftAccessory' : 'rightAccessory') . " $it->{binID}"); return 1;
		}
		setIf('itemsTakeAuto', 2) unless $config{itemsTakeAuto};
		# so ataca o que ainda falta; o resto so se atacar primeiro
		%mon_control = (all => { attack_auto => 0 }, (cHave(6152) ? () : ('naga' => { attack_auto => 1 })), (cHave(6151) ? () : ('bradium golem' => { attack_auto => 1 })));
		return gsCaca($now, 'spl_fild02');
	}
	if ($et eq 'caca') {                           # tem os dois: o Yoop quer os aneis desequipados
		for my $it (grep { $_->{equipped} } @aneis) { if ($now - $cTalk > 4) { $cTalk = $now; Commands::run("uneq $it->{binID}"); } return 1; }
		return wlSala($now, 60, 231);
	}
	return wlSala($now, 77, 107) if $et eq 'nova' || $et eq 'prova';
	return wlSala($now, 80, 108) if $et eq 'mestre' || $et eq 'fim';
	if ($et eq 'camara' && $m eq 'job3_war01') {   # sala de espera: entrar no chat comeca o teste
		if (!cNear(29, 25, 3)) { if (!AI::inQueue('route', 'move') && $now - $cMove > 6) { $cMove = $now; Commands::run("move 29 25"); } return 1; }
		if ($now - $cTalk > 10) { $cTalk = $now; Commands::run('chat join 0'); }
		return 1;
	}
	return 1 if $et eq 'camara' && $m eq 'job3_war02';   # luta: o attackAuto cuida
	if ($m eq 'job3_war02') { return 1; }          # depois da pedra o servidor devolve pra spl_in02
	if ($m eq 'job3_war01') {                      # sair da camara
		if (!cNear(29, 25, 3)) { if (!AI::inQueue('route', 'move') && $now - $cMove > 6) { $cMove = $now; Commands::run("move 29 25"); } return 1; }
		if ($now - $cTalk > 12) { $cTalk = $now; Commands::run('talknpc 29 25'); }
		return 1;
	}
	return wlSala($now, 84, 103);                  # rubis / entregar a pedra
}

sub royalStep {
	my ($now) = @_;
	my $m = $field->baseName;
	my $et = cTem(12094) ? 12094 : cTem(12093) ? 12093 : cTem(12092) ? 12092 : cTem(12091) ? 12091 : cTem(12090) ? 12090 : 'nova';
	my $falta = $et eq '12091' && cHave(7097) < 100;
	if ($et ne $rgLast || $now - $rgLog > 300) { $rgLast = $et; $rgLog = $now; message "[classe] RoyalGuard: etapa $et (mapa $m) coracoes=" . cHave(7097) . " pano=" . cHave(6274) . "\n"; }
	$::classeSemLoja = !$falta;
	setIf('sellAuto', 0);
	AI::clear('sellAuto') if AI::inQueue('sellAuto');
	setIf('follow', 0);
	AI::clear('follow') if AI::inQueue('follow');
	delete $mon_control{all};
	$pickupitems{7097} = 2; $items_control{7097} = { keep => 99999, storage => 0, sell => 0 };
	$items_control{$_} = { keep => 99999, storage => 0, sell => 0 } for 6274, 6275;
	if (AI::inQueue('buyAuto')) {
		if ($m !~ /^(prontera|prt_in)$/) { AI::clear('buyAuto', 'route', 'mapRoute', 'move'); cWarp($now, 'prontera'); }
		return 1;
	}
	if ($falta) { setIf('itemsTakeAuto', 2) unless $config{itemsTakeAuto}; return gsCaca($now, 'mag_dun01'); }
	configModify('lockMap', '', 1) if $config{lockMap};
	setIf('route_randomWalk', 0); setIf('attackAuto', 1);
	if ($et eq '12093' && !cHave(6274)) {
		# cada clique sorteia de novo: fica no mesmo vestigio; troca pro mais perto apos 12 (se desabou, some por 60 s)
		if ($field->baseName ne 'gl_church') { $rgTrace = -1; $rgClicks = 0; }
		elsif ($rgTrace < 0 || $rgClicks >= 12) {
			my $p = $char->{pos_to} || {}; my ($best, $bd) = (0, 1e9);
			for my $i (0 .. $#rgTraces) {
				my $d = abs($rgTraces[$i][0] - ($p->{x} // 0)) + abs($rgTraces[$i][1] - ($p->{y} // 0));
				($best, $bd) = ($i, $d) if $i != $rgTrace && $d < $bd && $d > ($rgClicks >= 12 ? 3 : -1);
			}
			$rgTrace = $best; $rgClicks = 0;
		}
		return rgTalk($now, 'gl_church', @{ $rgTraces[$rgTrace < 0 ? 0 : $rgTrace] });
	}
	return rgTalk($now, 'glast_01', 240, 366) if $et eq '12094';
	return rgTalk($now, 'prt_cas', 172, 275);
}

# --- Alchemist (Bruno): taxa + 1a tarefa -> Fastidious (job 50 pula a prova) -> Studying Man -> Illusion Flower -> Mestre
my ($alLast, $alLog, $alPos, $alPosT) = ('', 0, '', 0);
sub alcCaca {
	my ($now, $mp, @its) = @_;
	for (@its) { $pickupitems{$_} = 2; $items_control{$_} = { keep => 99999, storage => 0, sell => 0 }; }
	setIf('itemsTakeAuto', 2) unless $config{itemsTakeAuto};
	return gsCaca($now, $mp);
}
sub alcFala {   # NPCs da guilda em alde_alche (salas ligadas por portais)
	my ($now, $x, $y) = @_;
	configModify('lockMap', '', 1) if $config{lockMap};
	setIf('route_randomWalk', 0); setIf('attackAuto', 1);
	my $m = $field->baseName;
	my $pp = $char->{pos_to} || {}; my $k = "$m " . ($pp->{x} // 0) . ' ' . ($pp->{y} // 0);
	if ($k ne $alPos) { $alPos = $k; $alPosT = $now; }
	my $perto = $m eq 'alde_alche' && cNear($x, $y, 4);
	if ($m ne 'alde_alche' || (!$perto && $now - $alPosT > 30)) { $alPosT = $now; cWarp($now, 'alde_alche'); return 1; }
	if (!$perto) {
		if (!AI::inQueue('route', 'mapRoute', 'move') && $now - $cMove > 8) { $cMove = $now; Commands::run("move alde_alche $x $y"); }
		return 1;
	}
	if ($now - $cTalk > 12) { $cTalk = $now; Commands::run("talknpc $x $y"); }
	return 1;
}
sub alcStep {
	my ($now) = @_;
	my $et = (grep { cTem($_) } 2034, 2039, 2040) ? 'mestre' : cTem(2033) ? 'flor' : cTem(2032) ? 'estudo' : cTem(2031) ? 'chato'
		: cTem(2029) ? 'fornalha' : (cTem(2028) || cTem(2030)) ? 'livro' : 'nova';
	if ($et ne $alLast || $now - $alLog > 300) { $alLast = $et; $alLog = $now; message "[classe] Alchemist: etapa $et (mapa " . $field->baseName . ") flor=" . cHave(710) . " livro=" . cHave(1006) . " martelo=" . cHave(1005) . " fornalha=" . cHave(612) . "\n"; }
	my $compra = $et eq 'fornalha' && cHave(612) < 100 && !(cHave(1005) && cHave(1006));
	my $caca = ($et eq 'flor' && !cHave(710)) || ($et eq 'livro' && !(cHave(1005) && cHave(1006)));
	$::classeSemLoja = !($caca || $compra);
	setIf('sellAuto', 0);
	AI::clear('sellAuto') if AI::inQueue('sellAuto');
	setIf('follow', 0);
	AI::clear('follow') if AI::inQueue('follow');
	delete $mon_control{all};
	$items_control{$_} = { keep => 99999, storage => 0, sell => 0 } for (612, 710, 1005, 1006);
	setIf('buyAuto_6', $compra ? 'Mini Furnace' : '');
	if ($compra) {
		setIf('buyAuto_6_npc', 'prontera 146 104') unless AI::inQueue('buyAuto');
		setIf('buyAuto_6_minAmount', 99); setIf('buyAuto_6_maxAmount', 100); setIf('buyAuto_6_zeny', '> 100');
		configModify('lockMap', '', 1) if $config{lockMap};
		setIf('route_randomWalk', 0); setIf('attackAuto', 1);
		cWarp($now, 'prontera') if $field->baseName !~ /^(prontera|prt_in)$/ && !AI::inQueue('buyAuto');
		return 1;
	}
	AI::clear('storageAuto') if AI::inQueue('storageAuto') && $field->baseName eq 'alde_alche';   # travava a conversa da guilda
	if (AI::inQueue('buyAuto') && $field->baseName =~ /^(mosk_dun03|c_tower1|moc_pryd05)$/) { cWarp($now, 'prontera'); return 1; }   # nao acha saida a pe
	return 1 if AI::inQueue('buyAuto');   # deixa o OpenKore terminar a compra (teleportar no meio virava laco)
	return alcCaca($now, cHave(1006) ? 'moc_pryd05' : 'c_tower1', 1005, 1006) if $et eq 'livro' && $caca;
	return alcCaca($now, 'mosk_dun03', 710) if $caca;
	return alcFala($now, 101, 184) if $et eq 'mestre';
	return alcFala($now, 175, 107) if $et eq 'chato';
	return alcFala($now, 13, 15) if $et eq 'estudo' || $et eq 'flor';
	return alcFala($now, 27, 185);
}

# --- Holy Water: a Irene (quem tem Aqua Benedicta) faz nas ruinas de Morroc e entrega pro Kael quando ele pede
my ($holyAsk, $holyTrip, $holyAct, $holyCool, $holyStart) = (0, 0, 0, 0, 0);
my %holyOld;
my $holyShop = 0;
sub onHolyAsk {
	my (undef, $a) = @_;
	$holyAsk = time if ($a->{Msg} // '') =~ /preciso de 1 Holy Water/ && ($a->{MsgUser} // '') ne ($char->{name} // '');
}
sub holyEnd {
	configModify($_, $holyOld{$_}, 1) for keys %holyOld;
	setIf('buyAuto_6', ''); $holyTrip = 0; $::holyTrip = 0;
}
# o dono so segura a Irene se estiver na party DELA (o radar do servidor mostra ele mesmo fora da party)
sub ownerInParty {
	my $dono = $config{humano_dono} || 'Gamasteers';
	return 0 unless $char->{party} && $char->{party}{users};
	return scalar grep { ($_->{name} || '') eq $dono && $_->{online} } values %{ $char->{party}{users} };
}
sub shopTripTick {
	my ($now) = @_;
	return 0 unless $config{smartLoot_owner} && $char && $field && $char->inventory && $char->inventory->isReady && !$::abAtiva;
	if (!$shopTrip) {
		return 0 if $now < $shopCool || $holyTrip || ownerInParty();
		return 0 if ($char->{equipment}{leftHand} && $char->{equipment}{shoes}) || ($char->{zeny} || 0) < 5000;
		$shopTrip = $now; $::holyTrip = 1;
		%holyOld = map { $_ => $config{$_} } qw(follow lockMap attackAuto route_randomWalk humano_town);
		configModify('humano_town', 'prontera,prt_in', 1);      # senao o codigo de compra nao reconhece a cidade
		configModify('follow', 0, 1); configModify('lockMap', 'prontera', 1); configModify('route_randomWalk', 1, 1);
		AI::clear('follow', 'route', 'mapRoute', 'move');
		message "[compras] Indo a Prontera comprar equipamento\n";
	}
	if ($now - $shopTrip > 600 || $char->{equipment}{leftHand} && $char->{equipment}{shoes} && !AI::inQueue('buyAuto')) {
		$shopTrip = 0; $shopCool = $now + 3600;
		holyEnd();
		return 0;
	}
	configModify('follow', 0, 1) if $config{follow};
	configModify('lockMap', 'prontera', 1) if ($config{lockMap} || '') ne 'prontera';
	configModify('attackAuto', 1, 1) if ($config{attackAuto} || 0) > 1;      # nao para pra cacar no caminho
	if ($field->baseName !~ /^(prontera|prt_in)$/ && !AI::inQueue('route', 'mapRoute', 'move', 'attack', 'skill_use', 'sellAuto', 'buyAuto')) { Commands::run('move prontera 146 89'); }
	return 0;
}
sub holyTick {
	my ($now) = @_;
	return 0 unless $char && $field && $char->inventory && $char->inventory->isReady && $char->getSkillLevel(Skill->new(handle => 'AL_HOLYWATER')) && !$::abSemAgua;
	my ($water) = grep { $_->{nameID} == 523 } @{ $char->inventory->getItems };
	if ($water && $holyAsk && $now - $holyAsk < 600) {      # entrega: vai ate o lider e larga no chao
		my $leader = $config{humano_leader} || $config{smartLoot_leader} || 'Kael';
		my ($p) = grep { ($_->{name} // '') eq 'Kael' } @{ $playersList->getItems };
		$::holyTrip = 1;
		if ($p && abs($p->{pos_to}{x} - $char->{pos_to}{x}) <= 3 && abs($p->{pos_to}{y} - $char->{pos_to}{y}) <= 3) {
			Commands::run("drop $water->{binID} 1");
			message "[holy] Holy Water entregue pro Kael\n";
			$holyAsk = 0; $::holyTrip = 0;
		} elsif ($now - $holyAct > 20) {
			$holyAct = $now;
			if ($p) { Commands::run("move $p->{pos_to}{x} $p->{pos_to}{y}"); }
			else { AI::clear('route', 'mapRoute', 'move', 'follow'); Commands::run('c @ireneparty lider Kael'); }
		}
		return 1;
	}
	if (!$holyTrip) {
		return 0 if $water || $now < $holyCool || ownerInParty();
		$holyTrip = 1; $::holyTrip = 1; $holyStart = $now;
		%holyOld = map { $_ => $config{$_} } qw(follow lockMap attackAuto route_randomWalk);
		configModify('follow', 0, 1); configModify('lockMap', '', 1); configModify('route_randomWalk', 0, 1);
		AI::clear('follow', 'route', 'mapRoute', 'move');
		message "[holy] Indo fazer Holy Water nas ruinas de Morroc\n";
	}
	if ($water || $now - $holyStart > 900) {
		message $water ? "[holy] Holy Water pronta\n" : "[holy] Nao consegui fazer, tento de novo mais tarde\n";
		$holyCool = $now + 1800;
		holyEnd();
		return 0;
	}
	configModify('follow', 0, 1) if $config{follow};
	configModify('attackAuto', 1, 1) if ($config{attackAuto} || 0) > 1;
	if (!cHave(713)) {
		# o buyAuto do OpenKore abre esta loja e nao envia a compra: faz na mao (abre, espera, compra)
		setIf('buyAuto_6', '');
		return 0 if AI::inQueue('route', 'mapRoute', 'move', 'sellAuto', 'buyAuto');
		if ($holyShop) {
			return 0 if $now - $holyShop < 3;
			my $item = $storeList->getByName('Empty Bottle');
			if ($item) { Commands::run("buy $item->{binID} 2"); message "[holy] Comprando 2 Empty Bottle\n"; }
			$holyShop = 0; $holyAct = $now + 5;
		} elsif ($now - $holyAct > 15) {
			$holyAct = $now;
			if ($field->baseName eq 'moc_ruins' && cNear(91, 128, 4)) { Commands::run('talknpc 91 128 b'); $holyShop = $now; }
			else { Commands::run('move moc_ruins 93 128'); }
		}
		return 0;
	}
	setIf('buyAuto_6', '');
	return 0 if AI::inQueue('route', 'mapRoute', 'move', 'sellAuto', 'buyAuto', 'skill_use', 'NPC');
	if ($now - $holyAct > 6) {
		$holyAct = $now;
		if ($field->baseName eq 'moc_ruins' && cNear(100, 136, 0)) { Commands::run('ss 31 1'); }
		else { Commands::run('move moc_ruins 100 136'); }
	}
	return 0;
}

# --- juntar itens cacando (so o que da pra cacar no nivel atual; o resto espera upar)
my $lastItemsMap = '';
sub itemsStep {
	my ($now, $its) = @_;
	for my $i (@$its) {
		my ($id, $n) = @$i;
		next if cHave($id) >= $n;
		$pickupitems{$id} = 2;
		$items_control{$id} = { keep => 99999, storage => 0, sell => 0 };
		my @ok = grep { $_->[2] <= ($char->{lv} || 1) + 5 && $_->[3] !~ /^(job_|gld|guild|.*_pvp|que_|1@|2@)/ } @{ $drops{$id} || [] };
		if (!@ok) {
			if ($now - $cItemSaid > 1800) { $cItemSaid = $now; cSay("preciso de " . itemName($id) . " pra quest, mas ainda nao aguento o monstro que dropa. vou upar mais"); }
			# continua cacando no mapa normal do nivel
			configModify('lockMap', mapForLevel() || '', 1) if ($config{lockMap} || '') ne (mapForLevel() || '');
			configModify('attackAuto', 2, 1); configModify('route_randomWalk', 1, 1);
			return 0;                                          # deixa o resto do bot jogar normal
		}
		my $mp = $ok[0][3];
		if ($lastItemsMap ne $mp) { $lastItemsMap = $mp; cSay("vou cacar " . itemName($id) . " em $mp pra quest"); }
		configModify('lockMap', $mp, 1) if ($config{lockMap} || '') ne $mp;
		configModify('attackAuto', 2, 1); configModify('route_randomWalk', 1, 1);
		return 0;
	}
	return 1;
}
sub itemName { my ($id) = @_; return $items_lut{$id} || "item $id"; }

# --- menus da quest: quiz oficial (pergunta + opcoes), regras por contexto, preferencias
sub onNpcTalk { my (undef, $a) = @_; $soulNpc = $a->{ID} if $classeOn && $field && $field->baseName eq 'job_soul' && $a->{ID}; $cLog .= "\n" . ($a->{msg} // '') if $classeOn; $cLog = substr($cLog, -4000) if length $cLog > 4000; }
sub onNpcDone { $cTalked++ if $classeOn; }
sub onClasseSys { my (undef, $a) = @_; $cLog .= "\n" . ($a->{Msg} // '') if $classeOn; }
sub classeMenu {
	my ($r) = @_;
	my $q = $QD{$cq} or return 0;
	my @r = @$r;
	my $ctx = substr($talk{msg} // '', -700);
	(my $flat = $ctx) =~ s/\^[0-9a-fA-F]{6}//g;
	my $opts = join(':', grep { !/^Cancel Chat$/i } @r);   # o OpenKore acrescenta 'Cancel Chat' na lista
	for my $z (@quiz) {                                         # quiz oficial
		next unless $z->[1] eq $opts && index($flat, substr($z->[0], 0, 40)) >= 0;
		return pickResp($z->[2] - 1, $r[$z->[2] - 1]);
	}
	for my $z (@quiz) { return pickResp($z->[2] - 1, $r[$z->[2] - 1]) if $z->[1] eq $opts; }
	for my $rule (@{ $q->{ask} || [] }) {                      # [pergunta, resposta]
		next unless $flat =~ $rule->[0];
		for my $i (0 .. $#r) { return pickResp($i, $r[$i]) if $r[$i] =~ $rule->[1]; }
	}
	for my $re (@{ $q->{want} || [] }) {
		for my $i (0 .. $#r) { return pickResp($i, $r[$i]) if $r[$i] =~ $re; }
	}
	return pickResp($#r, $r[-1]);                               # desconhecido: sai
}
sub pickResp { my ($i, $t) = @_; $hExit = time if $t eq 'Escape'; message "[classe] Respondendo '$t'\n"; Commands::run("talk resp $i"); return 1; }

%QD = (
	ArchBishop => { from => 8, to => 4057, fala => 'vou fazer a quest de arch bishop, ja volto', pronto => 'virei arch bishop!',
		skills => 'AB_JUDEX 5, AB_CLEMENTIA 3, AB_CANTO 3, AB_ANCILLA 1, AB_ADORAMUS 10, AB_CHEAL 3, AB_RENOVATIO 1, AB_HIGHNESSHEAL 5, AB_PRAEFATIO 10, AB_EPICLESIS 5, AB_LAUDAAGNUS 3',
		want => [qr/^How do I become like that/, qr/^Yes I want to/, qr/^Talk to her/, qr/^A dream\?/, qr/^I'll inves?t?gate/, qr/^The way of meditation/, qr/^Touch Valkyrie/, qr/^Yes$/, qr/^How can I do that/],
		steps => [ { run => \&abStep, done => { job => 4057 } } ] },
	Alchemist => { from => 5, to => 18, min => 40, fala => 'vou fazer a quest de alquimista, ja volto', pronto => 'virei alquimista!',
		skills => 'AM_AXEMASTERY 10, AM_LEARNINGPOTION 10, AM_PHARMACY 5, AM_POTIONPITCHER 5, AM_CP_WEAPON 5, AM_CP_SHIELD 3, AM_CP_ARMOR 3, AM_CP_HELM 3',
		gasta => 'MC_VENDING 10',
		want => [qr/^I want to become an Alchemist/, qr/^I would like to apply/, qr/^Bruno$/, qr/^I want to learn how/, qr/^I brought it/],
		steps => [ { run => \&alcStep, done => { job => 18 } } ] },
	Warlock => { from => 9, to => 4055, fala => 'vou fazer a quest de warlock, ja volto', pronto => 'virei warlock!',
		skills => 'WL_SUMMONFB 1, WL_CRIMSONROCK 5, WL_RADIUS 3, WL_DRAINLIFE 1, WL_SOULEXPANSION 3, WL_WHITEIMPRISON 5, WL_SOULEXPANSION 5, WL_HELLINFERNO 5, WL_COMET 5, WL_SUMMONWB 1, WL_FROSTMISTY 5, WL_JACKFROST 5, WL_SUMMONBL 1, WL_CHAINLIGHTNING 5, WL_SUMMONSTONE 1, WL_SIENNAEXECRATE 2, WL_EARTHSTRAIN 5, WL_STASIS 1',
		want => [qr/^Search the area/, qr/^Extend (arm|your hand)/, qr/^I'm not sure/, qr/^What is a/, qr/^Could I become/, qr/^What do I need/, qr/^How can I be/, qr/^I brought the materials/, qr/^Go outside/],
		steps => [ { run => \&wlStep, done => { job => 4055 } } ] },
	RoyalGuard => { from => 14, to => 4066, fala => 'vou fazer a quest de royal guard, ja volto', pronto => 'virei royal guard!',
		skills => 'LG_SHIELDPRESS 10, LG_PIETY 5, LG_TRAMPLE 3, LG_PRESTIGE 5, LG_FORCEOFVANGUARD 5, LG_RAGEBURST 1',
		want => [qr/^I haven't seen you/, qr/^You don't look like/, qr/^Just looking around/, qr/^Not really/, qr/^Schmidzt's trace/, qr/^Royal Guard\?/, qr/^Can't you tell me/, qr/^I want to know more/, qr/^If you can't trust/, qr/^I'm serious/, qr/^Decision and Bravery/, qr/^What can I do/, qr/^I will try/, qr/^Ok tell me/, qr/^Are there still/, qr/^So the reason/, qr/^How much progress/, qr/^The rest of/, qr/^Interesting\. Can I go/, qr/^I'm not kidding/, qr/^Sure it's wasn't/, qr/^Can I keep/, qr/^I brought a relic/, qr/^Do you know Heinrich/, qr/^How has he/, qr/^What's the meaning/, qr/^So what now/, qr/^Sure, of course/, qr/^Great\./],
		steps => [ { run => \&royalStep, done => { job => 4066 } } ] },
	Crusader => { from => 1, to => 14, fala => 'vou fazer a quest de templario, ja volto', pronto => 'virei templario!',
		skills => 'CR_TRUST 10, CR_AUTOGUARD 10, CR_SHIELDCHARGE 3, CR_SHIELDBOOMERANG 3, CR_REFLECTSHIELD 10, CR_HOLYCROSS 10, CR_GRANDCROSS 10, CR_DEFENDER 5, KN_SPEARMASTERY 10, CR_SPEARQUICKEN 10, AL_CURE 1, AL_DP 5, AL_DEMONBANE 5, AL_HEAL 10, CR_PROVIDENCE 5, CR_DEVOTION 5',
		want => [qr/^I want to prepare/, qr/^Yes, I do/, qr/^I'd like to take the Crusader test/, qr/^Let me retake/, qr/^I would like to begin/],
		steps => [ { run => \&cruStep, done => { job => 14 } } ] },
	Hunter => { from => 3, to => 11, fala => 'vou fazer a quest de cacadora, ja volto', pronto => 'virei cacadora!',
		skills => 'AC_OWL 10, AC_VULTURE 10, AC_CONCENTRATION 10, AC_DOUBLE 10, HT_BEASTBANE 10, HT_FALCON 1, HT_BLITZBEAT 5, HT_STEELCROW 10, HT_SKIDTRAP 5, HT_ANKLESNARE 5, HT_FLASHER 1, HT_SANDMAN 5, HT_FREEZINGTRAP 5, HT_DETECTING 4, HT_LANDMINE 5',
		want => [qr/^Yes. That's what/, qr/^Yes~ Let's start/, qr/^Quietly ask/, qr/^Use the Kafra/, qr/^Sell items I do not/, qr/^Go back to town/,
			qr/^Would it be possible/, qr/^Open a chatroom/, qr/^Give some of my items/, qr/^Tell them which way/, qr/^Watch, then attack/, qr/^Try to find the owner/,
			qr/^Yes, that is correct/, qr/^Begin test/, qr/^Okay. Let's start/, qr/^Yes, let's start/, qr/^Keep trying/, qr/^Escape/],
		steps => [ { run => \&huntStep, done => { job => 11 } } ] },
	SoulLinker => { from => 4046, to => 4049, fala => 'vou virar soul linker, ja volto', pronto => 'virei soul linker!',
		skills => 'SL_MONK 1, SL_PRIEST 5, SL_SAGE 1, SL_WIZARD 5, SL_CRUSADER 5, SL_STIN 7, SL_STUN 7, SL_SMA 10, SL_KAAHI 7, SL_KAITE 7, SL_KAIZEL 7, SL_ASSASIN 1, SL_ROGUE 1, SL_KAUPE 3, SL_SWOO 7, SL_SKA 3, SL_KNIGHT 1, SL_SKE 3, SL_ALCHEMIST 5, SL_BARDDANCER 1, SL_HUNTER 1',
		want => [qr/^You're awfully rude/, qr/^Soul Linker\?/, qr/^Alright\. What do I have/, qr/^There you are/, qr/^Yes$/, qr/^Become a Soul Linker/],
		steps => [ { run => \&slStep, done => { job => 4049 } } ] },
	Gunslinger => { from => 0, to => 24, min => 10, fala => 'vou virar gunslinger, ja volto', pronto => 'virei gunslinger!',
		skills => 'GS_GLITTERING 5, GS_SINGLEACTION 10, GS_SNAKEEYE 10, GS_CHAINACTION 10, GS_RAPIDSHOWER 10',
		want => [qr/^I want to become a Gunslinger/, qr/^Sure/],
		steps => [ { run => \&gsStep, done => { job => 24 } } ] },
	Priest => { from => 4, to => 8, fala => 'vou fazer a quest de sacerdotisa, ja volto', pronto => 'virei sacerdotisa!',
		skills => 'MG_SRECOVERY 4, PR_STRECOVERY 1, ALL_RESURRECTION 4, AL_DP 3, AL_ANGELUS 2, PR_KYRIE 10, PR_MAGNIFICAT 5, PR_GLORIA 5, PR_IMPOSITIO 5, PR_SUFFRAGIUM 3, AL_HEAL 1, PR_SANCTUARY 7, MG_SRECOVERY 10, AL_HOLYWATER 1, PR_ASPERSIO 5',
		want => [qr/^I want to be a Priest/, qr/^Yes, I do/, qr/^I am ready|^I'm ready|^I'll try again/, qr/^Out of my sight|^No deal|^I'll never listen|^God will protect|^Begone|^No, Baphomet|^Silence/],
		ask => [
			[qr/give your life to God\?\s*$/, qr/^Yes/], [qr/selfish, destructive or greedy/, qr/^No/], [qr/help aid others/, qr/^Yes/],
			[qr/sacrifice yourself for the sake/, qr/^Yes/], [qr/repeatly say the same phrase/, qr/^No/], [qr/lure many monsters/, qr/^No/],
			[qr/demands you to kill yourself/, qr/^Yes/], [qr/swear to adhere/, qr/^I do/],
		],
		steps => [
			{ talk => ['prt_church', 16, 41], done => { map => 'job_prist' } },                         # 0 Bispo
			{ talk => ['job_prist', 24, 187], done => { map => 'job_prist', ymax => 120, xmax => 60 }, fail => [['prontera', 0]] },        # 1 Peter: comeca o teste
			{ on => 'job_prist', walk => [[24, 50], [24, 60], [24, 70], [24, 80], [24, 90], [24, 100], [24, 109]], fight => 2,   # 2 corredor dos zumbis
			  done => { map => 'job_prist', xmin => 120 }, fail => [['prontera', 0]] },
			{ on => 'job_prist', walk => [[168, 45], [168, 80], [168, 115], [168, 150], [168, 177]], fight => 0, peace => 1,    # 3 tentacoes
			  done => { map => 'job_prist', xmax => 120, ymax => 60 }, fail => [['c_tower2', 0], ['mjolnir_05', 0], ['gef_dun02', 0], ['gl_church', 0], ['glast_01', 0]] },
			{ walk => [[98, 55], [98, 70], [98, 85], [98, 103]], fight => 1, on => 'job_prist', restart => 0,                                  # 4 mumias
			  done => { map => 'prt_church' } },
			{ talk => ['prt_church', 27, 24], done => { msg => qr/completed your oath|Bishop Paul is now waiting/ } },   # 5 Irma Cecilia
			{ talk => ['prt_church', 16, 41], done => { job => 8 } },                                       # 6 Bispo: troca
		] },
	Wizard => { from => 2, to => 9, fala => 'vou fazer a quest de bruxa, ja volto', pronto => 'virei bruxa!',
		skills => 'MG_STONECURSE 1, WZ_EARTHSPIKE 5, WZ_HEAVENDRIVE 5, MG_NAPALMBEAT 1, MG_LIGHTNINGBOLT 1, WZ_JUPITEL 10, MG_SIGHT 1, WZ_SIGHTRASHER 10, MG_LIGHTNINGBOLT 4, MG_THUNDERSTORM 1, WZ_METEOR 10, MG_COLDBOLT 5, MG_FROSTDIVER 1, WZ_STORMGUST 10, WZ_ICEWALL 1, WZ_FROSTNOVA 5, WZ_QUAGMIRE 5',
		want => [qr/^I want to become a Wizard/, qr/^Yes, I do/, qr/^I would like to continue with the tests/, qr/^No, it's ok, I'm ready/, qr/^Continue testing|^Continue the test|^Continue with the test|^Begin the test/, qr/^I want to try again on my own/],
		steps => [
			{ talk => ['gef_tower', 111, 37], done => { talked => 1 } },                                   # 0 Guilda
			{ talk => ['gef_tower', 102, 24], done => { map => 'job_wiz' } },                               # 1 Bruxo Sombrio: quiz e teste
			{ chat => [50, 162], done => sub { $field->baseName ne 'job_wiz' || ($char->position->{y} // 0) < 175 && ($char->position->{x} // 0) > 70 }, fail => [['geffen', 1]] },   # 2 sala de espera
			{ fight => 2, done => { map => 'gef_tower' }, fail => [['geffen', 1]] },                          # 3 salas: agua, terra, fogo (o teste leva de sala em sala)
			{ talk => ['gef_tower', 111, 37], done => { job => 9 } },                                      # 4 Guilda: troca
		] },
);


1;
