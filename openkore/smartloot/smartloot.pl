# smartloot - loot "de gente" para bots de suporte.
#  - pega e equipa itens uteis para o proprio bot (control/smartloot.txt: id nivelMin pontos)
#  - pega itens bons para o dono e entrega por troca (control/smartloot_owner.txt: ids)
#  - pega itens de cura e divide meio a meio com o dono (control/smartloot_heal.txt: ids)
# config: smartLoot 1, smartLoot_owner <nome do personagem do dono>
package smartloot;
use strict;
use Plugins;
use Globals qw($char $field %config %pickupitems %items_control %currentDeal %incomingDeal %outgoingDeal $playersList $messageSender);
use Log qw(message);
use Time::HiRes qw(time);
use Settings;
use AI;
use Utils qw(distance);
use Misc qw(configModify);
use Commands;
use Skill;

my (%tbl, %own, %heal, %keep, %keepOld, %leil);
my ($heavy, $lastSos, $travel, $lastTravel, $spLow) = (0, 0, 0, 0, 0);
my %travelSave;
my ($lastWsp, $travelStart, $lastStatus, $wasBuy, $wasSell, %ownCount) = (0, 0, 0, 0, 0);

# --- conversa com o dono por whisper (so com ele online; no maximo 1 por minuto, menos urgente)
sub wsp {
	my ($t, $urgente) = @_;
	my $name = $config{smartLoot_owner} or return;
	return unless ownerOnline();
	return if !$urgente && !$config{smartLoot_chatty};   # avisos de rotina (nivel, equipou, compra/venda, status) so com smartLoot_chatty 1
	my $now = time;
	return if !$urgente && $now - $lastWsp < 60;
	$lastWsp = $now;
	Commands::run("pm \"$name\" $t");
}
my ($lastEquip, $lastGift, $lastMode) = (0, 0, 0);
my $mode = '';
my $stay = 0;            # dono mandou ficar
my $solta;               # dono mandou "tchau": joga sozinha ou com outra party
sub soltaGet { return $solta || 0; }   # quem manda de verdade e o servidor: ele tira/poe ela na party do dono
sub soltaSet { $solta = $_[0]; Commands::run('c @ireneparty ' . ($solta ? 'solta' : 'volta')); }
my $grupo = 'Kael';      # sem o dono: joga com a party do Kael
sub partyHas { my ($n) = @_; return 0 unless $char->{party} && $char->{party}{users}; for my $u (values %{ $char->{party}{users} }) { return 1 if ($u->{name} // '') eq $n && $u->{online}; } return 0; }
my ($lastFly, $ownerLast) = (0, undef);
my $dealing = 0;
Plugins::register('smartloot', 'loot inteligente para bots de suporte', \&unload);
my $hooks = Plugins::addHooks(
	['start3', \&load],
	['AI_pre', \&tick],
	['engaged_deal', \&onEngaged],
	['finalized_deal', \&onFinalized],
	['complete_deal', \&onEnd],
	['cancelled_deal', \&onCancel],
	['error_deal', \&onDealError],
	['base_level_changed', sub { wsp("upei pro " . ($char->{lv} || '') . "!") }],
	['packet_sysMsg', \&onRadar],
	['self_died', sub { wsp("morri :( ja volto e te encontro", 1) }],
	['packet_partyMsg', sub { onChat($_[1]{MsgUser}, $_[1]{Msg}) }],
	['packet_privMsg', sub { onChat($_[1]{privMsgUser}, $_[1]{privMsg}, 1) }],
	['packet_pubMsg', sub { onChat($_[1]{pubMsgUser}, $_[1]{pubMsg}) }],
);

sub unload { Plugins::delHooks($hooks); }

sub readIds {
	my ($name, $cb) = @_;
	my $f = Settings::getControlFilename($name);
	open my $fh, '<', $f or return;
	while (<$fh>) { next if /^\s*(#|$)/; $cb->(split); }
	close $fh;
}

sub load {
	%tbl = (); %own = (); %heal = ();
	readIds('smartloot.txt', sub { $tbl{$_[0]} = [$_[1], $_[2]] if defined $_[2] });
	readIds('smartloot_owner.txt', sub { $own{$_[0]} = 1 });
	readIds('smartloot_heal.txt', sub { $heal{$_[0]} = 1 });
	return unless $config{smartLoot};
	# nivel do dono guardado da ultima vez que ela viu ele (sobrevive a reinicio do bot)
	if (open my $fh, '<', Settings::getControlFilename('config.txt') =~ s/config\.txt$/owner_level.txt/r) {
		my $lv = <$fh>; close $fh; chomp $lv if defined $lv;
		configModify('smartLoot_ownerLevel', $lv, 1) if $lv && $lv > ($config{smartLoot_ownerLevel} || 0);
	}
	# Heal de manutencao: 70% de HP, mas so com SP > 25% (sobra mana pra se salvar e buffar)
	for my $k (keys %config) {
		next unless $k =~ /^(useSelf_skill|partySkill)_\d+$/ && ($config{$k} || '') eq 'Heal';
		configModify($1 eq 'partySkill' ? "${k}_target_hp" : "${k}_hp", '< 70%', 1);
		configModify("${k}_sp", '> 25%', 1);
	}
	if ($config{smartLoot_owner}) {
		configModify('route_teleport', 0, 1);              # anda, nao fica pulando de Fly Wing
		configModify('route_maxWarpFee', 10000, 1);        # pode pagar teleporte da Kafra
	}
	$pickupitems{$_} = 1 for keys %tbl, keys %heal;
	if ($config{smartLoot_owner}) {
		readIds('smartloot_leilao.txt', sub { $pickupitems{$_[0]} = 1; $leil{$_[0]} = 1 });   # bom pra outros: leiloar
		$pickupitems{$_} = 1 for keys %own;
		$items_control{$_} = { keep => 0, storage => 0, sell => 0 } for keys %own;   # nao vender o que e do dono
	}
	message sprintf("[smartloot] proprios %d, dono %d, cura %d\n", scalar(keys %tbl), scalar(keys %own), scalar(keys %heal));
}

sub score { my $t = $tbl{$_[0]}; return $t ? $t->[1] : 0; }

sub owner {
	my $name = $config{smartLoot_owner} or return;
	return unless $playersList;
	for my $p (@{ $playersList->getItems }) {
		return $p if $p->{name} eq $name;
	}
	return;
}

# itens a entregar: [item, quantidade]
sub giftList {
	my @g;
	for my $it (@{ $char->inventory->getItems }) {
		next if $it->{equipped} || $it->{nameID} == 610;   # Folha de Yggdrasil fica com ela
		if ($own{$it->{nameID}} && !$tbl{$it->{nameID}}) {
			push @g, [$it, $it->{amount}];
		} elsif (0 && $heal{$it->{nameID}}) {   # pocoes ficam com ela (nao divide mais no trade)
			my $k = $keep{$it->{nameID}} || 0;
			$k = $keep{$it->{nameID}} = $it->{amount} if $k > $it->{amount};
			my $give = int(($it->{amount} - $k) / 2);
			$give = $it->{amount} - 8 if $it->{amount} - $give < 8;   # reserva minima de 8 de cada
			push @g, [$it, $give] if $give > 0;
		}
	}
	return @g;
}


# modo do bot: dono online e na party -> segue, ataca o que ele ataca e da buff/cura.
# dono offline ou fora da party -> joga como os outros bots (humano: mapa por nivel, cidade, pausas), sem limite de nivel.
sub ownerOnline {
	my $name = $config{smartLoot_owner} or return 0;
	return 0 unless $char->{party} && $char->{party}{users};
	for my $u (values %{ $char->{party}{users} }) {
		return 1 if $u->{name} eq $name && $u->{online};
	}
	return 0;
}

sub setMode {
	my ($m) = @_;
	return if $m eq $mode;
	$mode = $m;
	if ($m eq 'follow') {
		my ($om) = ownerPartyPos(); (my $omm = $om // '') =~ s/\.gat$//;
		my $aqui = $field ? $field->baseName : '';
		my $upando = $aqui =~ /fild|dun|cave|tower|abbey|maze|sewb/ ? ' upando' : '';
		wsp($omm && $omm eq $aqui ? "eae! to aqui perto de voce" : "eae! to em $aqui$upando, ja to indo ai", 1);
		configModify('followTarget', $config{smartLoot_owner}, 1);
		configModify('follow', 1, 1); configModify('attackAuto', 1, 1); configModify('attackAuto_party', 1, 1);
		configModify('lockMap', '', 1); configModify('route_randomWalk', 0, 1);
		# com o dono: nunca foge de Fly Wing/Teleport (a Fly Wing levaria ele junto)
		configModify($_, 0, 1) for qw(teleportAuto_hp teleportAuto_deadly teleportAuto_maxDmg teleportAuto_maxDmgInLock teleportAuto_totalDmg teleportAuto_minAggressives teleportAuto_minAggressivesInLock teleportAuto_search teleportAuto_idle teleportAuto_unstuck teleportAuto_atkMiss teleportAuto_atkCount teleportAuto_portal);
		message "[smartloot] Dono online: seguindo $config{smartLoot_owner}\n";
	} elsif ($m eq 'grupo') {
		configModify('follow', 1, 1); configModify('followTarget', $grupo, 1); configModify('attackAuto', 1, 1); configModify('attackAuto_party', 1, 1);
		configModify('lockMap', '', 1); configModify('route_randomWalk', 0, 1);
		configModify($_, 0, 1) for qw(teleportAuto_hp teleportAuto_deadly);
		message "[smartloot] Dono offline: jogando com a party do $grupo (cura e buff neles)\n";
	} elsif ($m eq 'stay') {
		configModify('follow', 0, 1); configModify('attackAuto', 1, 1); configModify('attackAuto_party', 1, 1);
		configModify('lockMap', $field ? $field->baseName : '', 1); configModify('route_randomWalk', 0, 1);
		AI::clear('move', 'route', 'mapRoute');
		message "[smartloot] Dono mandou ficar: parada aqui\n";
	} elsif ($m eq 'hunt') {
		configModify('follow', 0, 1); configModify('attackAuto', 2, 1); configModify('attackAuto_party', 1, 1);
		configModify('lockMap', $config{smartLoot_huntMap} || '', 1); configModify('route_randomWalk', 1, 1);
		# nunca se teleporta (humano.pl noTpTick)
		message "[smartloot] Dono offline ou fora da party: jogando sozinha\n";
	} else {
		configModify('follow', 0, 1); configModify('attackAuto', 1, 1);
		configModify('lockMap', $config{smartLoot_waitMap} || 'payon', 1); configModify('route_randomWalk', 0, 1);
		message "[smartloot] Chegou no nivel do dono: esperando na cidade\n";
	}
}

sub modeTick {
	my ($now) = @_;
	return unless $config{smartLoot_owner} && $config{smartLoot_huntMap};
	return if $now - $lastMode < 10;
	$lastMode = $now;
	my $p = owner();
	if ($p && $p->{lv} && $p->{lv} > ($config{smartLoot_ownerLevel} || 0)) {
		configModify('smartLoot_ownerLevel', $p->{lv}, 1);
		if (open my $fh, '>', Settings::getControlFilename('config.txt') =~ s/config\.txt$/owner_level.txt/r) { print $fh $p->{lv}; close $fh; }
	}
	if ($mode eq 'hunt' && ($config{lockMap} || '') ne ($config{smartLoot_huntMap} || '')) {
		configModify('lockMap', $config{smartLoot_huntMap} || '', 1);
	}
	return if $::holyTrip;
	if (soltaGet()) { $stay = 0; setMode(partyHas($grupo) ? 'grupo' : 'hunt'); return; }   # dono mandou tchau
	if (ownerOnline()) { setMode($stay ? 'stay' : 'follow'); }          # dono online E na party dela
	elsif (partyHas($grupo)) { $stay = 0; setMode('grupo'); grupoTp($now); }   # sem o dono continua upando, mesmo acima do nivel dele
	else { $stay = 0; setMode('hunt'); }
}

# no modo grupo, se o lider esta em outro mapa: vai pelo NPC de teleporte em vez de andar o caminho todo
my ($grupoLonge, $grupoTpLast) = (0, 0);
sub grupoTp {
	my ($now) = @_;
	my ($u) = grep { ($_->{name} // '') eq $grupo && $_->{online} } values %{ $char->{party}{users} };
	(my $m = $u ? $u->{map} // '' : '') =~ s/\.gat$//;
	if (!$m || $m eq $field->baseName || $m =~ /^(prontera|prt_in|job_|prt_cas|prt_church)/ || AI::inQueue('sellAuto', 'buyAuto', 'storageAuto', 'NPC', 'deal')) { $grupoLonge = 0; return; }
	$grupoLonge ||= $now;
	return if $now - $grupoLonge < 15 || $now - $grupoTpLast < 60;
	$grupoTpLast = $now;
	AI::clear('route', 'mapRoute', 'move');
	Commands::run("c \@ireneparty lider $grupo");
	message "[smartloot] $grupo em outro mapa: indo de NPC-teleporte\n";
}


# --- o dono usou Fly Wing / Kafra e sumiu longe no mesmo mapa: ela tenta se teleportar ate cair perto
# radar do servidor: "#pos <nome> <mapa> <x> <y>" a cada 2s (posicao mesmo com ele parado)
our %radar;
sub onRadar {
	my (undef, $a) = @_;
	return unless defined $a->{Msg} && $a->{Msg} =~ /#pos (\S+) (\S+) (\d+) (\d+)/;
	$radar{$1} = { map => $2, x => $3, y => $4, t => time };
}

sub ownerPartyPos {
	my $name = $config{smartLoot_owner} or return;
	my $r = $radar{$name};
	return ($r->{map}, $r->{x}, $r->{y}) if $r && time - $r->{t} < 6;
	return unless $char->{party} && $char->{party}{users};
	for my $u (values %{ $char->{party}{users} }) {
		next unless $u->{name} eq $name && $u->{online};
		return ($u->{map}, $u->{pos}{x}, $u->{pos}{y});
	}
	return;
}

sub flyTick {
	my ($now) = @_;
	return unless $mode eq 'follow' && $field;
	my ($map, $x, $y) = ownerPartyPos();
	unless (defined $x && defined $map) { $ownerLast = undef; return; }
	(my $m = $map) =~ s/\.gat$//;
	my $last = $ownerLast;
	$ownerLast = [$x, $y, $now, $m];
	return unless $last && $last->[3] eq $m && $m eq $field->baseName;
	# o dono "sumiu" de um ponto e apareceu longe em ~2s: usou Fly Wing. Ela usa uma junto (uma so) e depois anda.
	my $jump = abs($last->[0] - $x) > abs($last->[1] - $y) ? abs($last->[0] - $x) : abs($last->[1] - $y);
	return unless $jump > 25 && $now - $last->[2] <= 2.5;
	return if $now - $lastFly < 8;
	my $me = $char->{pos_to} or return;
	my $dist = abs($me->{x} - $x) > abs($me->{y} - $y) ? abs($me->{x} - $x) : abs($me->{y} - $y);
	return if $dist <= 20;
	$lastFly = $now;
	message "[smartloot] Dono usou Fly Wing: indo junto\n";
	$char->useTeleport(1);
}

# --- "vem" no chat (party, PM ou normal): ela larga o que esta fazendo e vai ate o dono
my $lastCall = 0;
my $sellNext = 0;    # proxima venda automatica na cidade (0 = agora)
sub onChat {
	my ($user, $msg, $pm) = @_;
	my $name = $config{smartLoot_owner} or return;
	return unless defined $user && $user eq $name && defined $msg;
	if ($msg =~ /^\s*sp\s*\??\s*$/i && $char->{sp_max}) {     # "sp": responde a porcentagem
		my $r = sprintf('SP %d%%', int(100 * $char->{sp} / $char->{sp_max}));
		Commands::run($pm ? "pm \"$name\" $r" : "p $r");
		return;
	}
	my $resp = sub { Commands::run($pm ? "pm \"$name\" $_[0]" : "p $_[0]"); };
	my $o = owner();
	if ($msg =~ /^\s*(vem\s*tp|tp|teleporta|vem teleporta)\s*!*\s*$/i) {
		soltaSet(0) if soltaGet() || !ownerOnline();
		$stay = 0;
		AI::clear('attack', 'move', 'route', 'mapRoute', 'items_take', 'take', 'sitting');
		Commands::run('c @ireneparty tp');
		$resp->("indo!");
		return;
	}
	if ($msg =~ /^\s*(tchau|xau|vaza|pode ir|vai upar)\s*!*\s*$/i) {
		soltaSet(1);
		$resp->(partyHas($grupo) ? "falou! vou jogar com a party do $grupo. quando quiser me chama com vem" : "falou! vou upar por ai. quando quiser me chama com vem");
		return;
	}
	if ((soltaGet() || !ownerOnline()) && $msg =~ /^\s*(vem|vem ca|vem aqui|cola|aqui|irene vem|segue|bora|volta)\s*!*\s*$/i) {
		soltaSet(0);
		$resp->("bora! voltando pra sua party, ja te acho");
		return;
	}
	if ($msg =~ /^\s*(chama\s+)?(todos|a galera|o pessoal|os bots|grupo)\s+tp\s*!*\s*$/i) {
		Commands::run('c @ireneparty todostp');
		$resp->("teleportando a galera!");
		return;
	}
	if ($msg =~ /^\s*(chama\s+(todos|a galera|o pessoal|os bots)|galera|todos|grupo)\s*!*\s*$/i) {
		Commands::run('c @ireneparty todos');
		$resp->("chamei a galera, eles vem andando!");
		return;
	}
	if ($msg =~ /^\s*(dispensa|dispensa\s+(todos|a galera|o pessoal|os bots))\s*!*\s*$/i) {
		Commands::run('c @ireneparty dispensa');
		$resp->("dispensei, cada um volta pro seu canto");
		return;
	}
	if ($msg =~ /^\s*(desenrola|organiza|arruma|limpa|vende)(\s+(a\s+)?(bolsa|itens|tudo))?\s*!*\s*$/i) {
		$sellNext = 0; $resp->("ok, vou vender o que sobrou assim que der");
		return;
	}
	if ($msg =~ /^\s*(comandos|ajuda)\s*\??\s*$/i) {
		$resp->("vem, vem tp, chama todos, todos tp, dispensa, fica, tchau, buff, cura, sp, pot, folha, status, desenrola");
		return;
	}
	if ($msg =~ /^\s*(fica|espera|para)\s*!*\s*$/i) {
		$stay = 1; setMode('stay') if $mode eq 'follow';
		$resp->("ok, fico aqui. fala vem quando quiser");
		return;
	}
	if ($msg =~ /^\s*(buff|bufa|benca)\s*!*\s*$/i) {
		return $resp->("to longe, chega mais perto") unless $o && distance($char->{pos_to}, $o->{pos_to}) <= 9;
		my $bl = $char->getSkillLevel(Skill->new(handle => 'AL_BLESSING'));
		my $ag = $char->getSkillLevel(Skill->new(handle => 'AL_INCAGI'));
		$messageSender->sendSkillUse(34, $bl, $o->{ID}) if $bl;
		$messageSender->sendSkillUse(29, $ag, $o->{ID}) if $ag;
		$resp->($bl || $ag ? "ta na mao!" : "ainda nao tenho buff");
		return;
	}
	if ($msg =~ /^\s*(cura|heal|hp)\s*!*\s*$/i) {
		return $resp->("to longe, chega mais perto") unless $o && distance($char->{pos_to}, $o->{pos_to}) <= 9;
		my $hl = $char->getSkillLevel(Skill->new(handle => 'AL_HEAL'));
		$messageSender->sendSkillUse(28, $hl, $o->{ID}) if $hl;
		$resp->($hl ? "curando!" : "nao tenho heal ainda");
		return;
	}
	if ($msg =~ /^\s*(pot|pots|pocao|pocoes|folha|folhas)\s*\??\s*$/i) {
		my ($pt, $fl) = (0, 0);
		for my $it (@{ $char->inventory->getItems }) { $pt += $it->{amount} if $heal{$it->{nameID}}; $fl += $it->{amount} if $it->{nameID} == 610; }
		$resp->("$pt pocoes e $fl folhas de yggdrasil");
		return;
	}
	if ($msg =~ /^\s*status\s*\??\s*$/i) {
		$resp->(sprintf('lv %d (job %d), HP %d%%, SP %d%%, em %s', $char->{lv}, $char->{lv_job}, $char->{hp_max} ? 100 * $char->{hp} / $char->{hp_max} : 0, $char->{sp_max} ? 100 * $char->{sp} / $char->{sp_max} : 0, $field ? $field->baseName : '?'));
		return;
	}
	return unless $msg =~ /^\s*(vem|vem ca|vem aqui|cola|aqui|irene vem|segue|bora)\s*!*\s*$/i;
	$stay = 0;
	return if time - $lastCall < 5;
	$lastCall = time;
	setMode('follow') if $mode ne 'follow';
	AI::clear('attack', 'move', 'route', 'mapRoute', 'items_take', 'take', 'sitting');
	Commands::run('stand');
	my ($map, $x, $y) = ownerPartyPos();
	my $reply = 'Indo!';
	if (defined $map && $field) {
		(my $m = $map) =~ s/\.gat$//;
		if ($m eq $field->baseName) {
			Commands::run("move $x $y") if defined $x;
		} else {
			Commands::run("move $m");
			$reply = "Indo pra $m!";
		}
	}
	Commands::run($pm ? "pm \"$name\" $reply" : "p $reply");
}


# vende o que sobrou na bolsa quando estiver na cidade (a cada 10 min, ou na hora com o comando "desenrola")
sub sellTick {
	my ($now) = @_;
	return if $now < $sellNext || !$field || !$config{sellAuto};
	my $m = $field->baseName;
	return unless grep { $_ eq $m } split /\s*,\s*/, ($config{humano_town} || '');
	return if AI::inQueue('attack', 'skill_use', 'items_take', 'take', 'sellAuto', 'buyAuto', 'storageAuto', 'deal', 'NPC');
	$sellNext = $now + 600;
	my $w = $char->{weight_max} ? 100 * $char->{weight} / $char->{weight_max} : 0;
	return if $w < 15;
	message "[smartloot] Na cidade com bolsa a $w%: vendendo o que sobrou\n";
	Commands::run('autosell');
}
sub tick {
	return unless $config{smartLoot} && $char && $char->inventory && $char->inventory->isReady;
	return if $humano::classeOn;   # fazendo a quest de classe
	my $now = time;
	modeTick($now);
	sosTick($now);
	talkTick($now);
	travelTick($now);
	spTick();
	heavyTick();
	sellTick($now);

	# 1) equipar o que for melhor
	if ($now - $lastEquip >= 5) {
		$lastEquip = $now;
		my @items = @{ $char->inventory->getItems };
		for my $it (@items) {
			my $t = $tbl{$it->{nameID}} or next;
			next if $it->{equipped} || !$it->{identified} || !$it->{type_equip};
			next if $t->[0] > $char->{lv};
			my $cur = 0;
			for my $e (@items) {
				next unless $e->{equipped} && ($e->{equipped} & $it->{type_equip});
				my $s = score($e->{nameID});
				$cur = $s if $s > $cur;
			}
			if ($t->[1] > $cur) {
				message "[smartloot] Equipando $it->{name}\n";
				wsp("equipei $it->{name}");
				$it->equip;
				last;
			}
		}
	}

	# 2) entregar presentes ao dono (a cada 90s no maximo, fora de combate, com ele perto)
	return unless $config{smartLoot_owner};
	if ($dealing && $now - $lastGift > 60) {   # dono ignorou a troca
		message "[smartloot] Troca sem resposta, cancelando\n";
		Commands::run("deal no");
		onCancel();
		return;
	}
	return if $dealing || %currentDeal || %incomingDeal || %outgoingDeal;
	return if $now - $lastGift < 90;
	return if AI::inQueue('attack', 'skill_use', 'items_take', 'take');
	my $p = owner() or return;
	return if distance($char->{pos_to}, $p->{pos_to}) > 4;
	my @g = giftList() or return;
	my $total = 0; $total += $_->[1] for @g;
	# so vale a troca se tiver equipamento/carta ou pelo menos 6 curas pra dar
	return unless grep({ $own{$_->[0]{nameID}} } @g) || $total >= 6;
	$lastGift = $now;
	$dealing = 1;
	message "[smartloot] Chamando $p->{name} para troca\n";
	Commands::run("deal $p->{binID}");
}

sub onEngaged {
	my (undef, $a) = @_;
	return unless $config{smartLoot_owner} && $a->{name} eq $config{smartLoot_owner};
	$dealing = 1;
	my $n = 0;
	for my $g (giftList()) {
		last if $n >= 10;
		Commands::run("deal add $g->[0]{binID} $g->[1]");
		if ($heal{$g->[0]{nameID}}) {
			$keepOld{$g->[0]{nameID}} = $keep{$g->[0]{nameID}} || 0;
			$keep{$g->[0]{nameID}} = $g->[0]{amount} - $g->[1];
		}
		$n++;
	}
	Commands::run("deal");   # confirma (OK) o lado do bot
}

sub onFinalized {
	my (undef, $a) = @_;
	return unless $dealing && $currentDeal{you_finalize} && $currentDeal{other_finalize};
	Commands::run("deal");   # dono deu OK -> bot aperta Trocar
}

sub onEnd { $dealing = 0; %keepOld = (); }

# troca recusada pelo jogo (peso ou bolsa cheia do dono): espera 10 min pra tentar de novo
sub onDealError { %keep = (%keep, %keepOld); onEnd(); $lastGift = time + 600; message "[smartloot] Troca falhou (peso/espaco?): tento de novo em 10 min\n"; }

# indo encontrar o dono (outro mapa ou longe): nao para pra lutar nem senta no caminho
# mesmo mapa mas sem saber onde ele esta (ele parado nao manda posicao): anda pelo mapa ate achar
my ($searchSince, $lastSearch, $searchSaid) = (0, 0, 0);
sub searchOwner {
	my ($now) = @_;
	$searchSince ||= $now;
	return 0 if $now - $searchSince < 4;            # da um tempinho pra posicao chegar
	if (!$searchSaid || $now - $searchSaid > 300) { $searchSaid = $now; wsp("cheguei no mapa mas nao te achei, ja to procurando"); }
	if ($now - $lastSearch > 12 && !AI::inQueue('route', 'move')) {
		$lastSearch = $now;
		for (1 .. 30) {
			my ($rx, $ry) = (int(rand($field->width)), int(rand($field->height)));
			next unless $field->isWalkable($rx, $ry);
			Commands::run("move $rx $ry");
			last;
		}
	}
	return 1;
}

sub travelTick {
	my ($now) = @_;
	return if $now - $lastTravel < 1;
	$lastTravel = $now;
	my $want = 0;
	if ($mode eq 'follow' && $field) {
		my ($map, $x, $y) = ownerPartyPos();
		(my $m = $map // '') =~ s/\.gat$//;
		if (!$map || $m ne $field->baseName) { $want = 1; }
		elsif (defined $x && $char->{pos_to}) {
			my $d = abs($char->{pos_to}{x} - $x) > abs($char->{pos_to}{y} - $y) ? abs($char->{pos_to}{x} - $x) : abs($char->{pos_to}{y} - $y);
			$want = $d > 14 ? 1 : ($d <= 8 ? 0 : $travel);
			$want = searchOwner($now) if $want == 0 && !owner();   # posicao velha: ele nao esta aqui
		} else {
			$want = owner() ? 0 : searchOwner($now);            # mesmo mapa, sem posicao dele
		}
		$searchSince = 0 if owner();
	}
	return if $want == $travel;
	$travel = $want;
	my @k = qw(attackAuto attackAuto_party sitAuto_hp_lower sitAuto_sp_lower);
	if ($travel) {
		%travelSave = map { $_ => $config{$_} } @k;
		configModify($_, 0, 1) for @k;
		AI::clear('attack', 'sitAuto') ; Commands::run('stand') if $char->{sitting};
		message "[smartloot] Indo ate o dono: sem parar no caminho\n";
		$travelStart = $now;
		my ($om) = ownerPartyPos(); (my $omm = $om // '') =~ s/\.gat$//;
		wsp("to indo te encontrar" . ($omm && $omm ne $field->baseName ? " em $omm" : ""));
	} elsif ($mode eq 'follow') {
		configModify($_, $travelSave{$_} // ($_ =~ /^attack/ ? 1 : ($_ eq 'sitAuto_hp_lower' ? 40 : 20)), 1) for @k;
		message "[smartloot] Perto do dono de novo\n";
		if ($travelStart && $now - $travelStart > 20) { $lastWsp = 0; wsp("cheguei"); }
		$travelStart = 0;
	}
}

# --- avisos por whisper: item pra ele, compra/venda na cidade, status a cada 10 min
sub talkTick {
	my ($now) = @_;
	return unless $mode eq 'follow';
	return if $now - ($ownCount{_t} // 0) < 2;
	my $t0 = $now;
	# 3) pegou item que e do dono
	my %c;
	for my $it (@{ $char->inventory->getItems }) { $c{$it->{nameID}} += $it->{amount} if $own{$it->{nameID}} && !$tbl{$it->{nameID}}; }
	if (%ownCount || !$lastStatus) {
		for my $id (keys %c) {
			next unless $c{$id} > ($ownCount{$id} || 0) && exists $ownCount{_t};
			my $it = $char->inventory->getByNameID($id);
			wsp("peguei " . ($it ? $it->{name} : 'um item') . " pra voce, ja te passo no trade") if $lastStatus;
			last;
		}
	}
	%ownCount = (%c, _t => $t0);
	# 8) comprando / vendendo (so acontece na cidade com ele)
	my $b = AI::inQueue('buyAuto') ? 1 : 0; my $sv = AI::inQueue('sellAuto') ? 1 : 0;
	wsp("vou comprar pocao rapidinho") if $b && !$wasBuy;
	wsp("vou vender o loot rapidinho") if $sv && !$wasSell;
	($wasBuy, $wasSell) = ($b, $sv);
	# 9) status a cada 10 min
	if (!$lastStatus) { $lastStatus = $now; return; }
	return if $now - $lastStatus < 600 || !$char->{sp_max} || !$char->{weight_max};
	$lastStatus = $now;
	my $pots = 0; for my $it (@{ $char->inventory->getItems }) { $pots += $it->{amount} if $heal{$it->{nameID}}; }
	$lastWsp = 0;
	wsp(sprintf("SP %d%%, %d pocoes, bolsa %d%%", 100 * $char->{sp} / $char->{sp_max}, $pots, 100 * $char->{weight} / $char->{weight_max}));
}

# com o dono: avisa uma vez quando o SP cai abaixo de 20%, e "bora" quando volta a 100%
sub spTick {
	return unless $mode eq 'follow' && $char->{sp_max};
	my $pct = 100 * $char->{sp} / $char->{sp_max};
	if (!$spLow && $pct < 20) { $spLow = 1; Commands::run('p to sem sp, vou sentar um pouco'); }
	elsif ($spLow && $pct >= 100) { $spLow = 0; Commands::run('p bora'); }
}

# com o dono: Fly Wing/Teleport so em ultimo caso (HP < 15% e sem nenhuma cura)
sub sosTick {
	my ($now) = @_;
	return;   # sem teleporte: bots nunca fogem de Fly Wing, so andam e se curam
	return unless $mode eq 'follow' && $char->{hp_max};
	return if $now - $lastSos < 15;
	return unless 100 * $char->{hp} / $char->{hp_max} < 15;
	return if $char->{sp} >= 40 && $char->getSkillLevel(Skill->new(handle => 'AL_HEAL'));
	for my $it (@{ $char->inventory->getItems }) { return if $heal{$it->{nameID}}; }
	$lastSos = $now;
	message "[smartloot] HP critico e sem cura: fugindo\n";
	wsp("tava morrendo sem cura, tive que fugir", 1);
	$char->useTeleport(1);
}

# com o dono e bolsa perto de 50%: para de pegar o que e so pra vender/leiloar (cartas e itens do dono continuam)
sub heavyTick {
	return unless $char->{weight_max};
	my $w = 100 * $char->{weight} / $char->{weight_max};
	my $want = ($mode eq 'follow' && $w >= 46) ? 1 : ($w < 40 ? 0 : $heavy);
	return if $want == $heavy;
	$heavy = $want;
	for my $id (keys %leil, keys %heal) {
		next if $id >= 4001 && $id <= 4499;
		next if $own{$id} || $tbl{$id};
		$pickupitems{$id} = $heavy ? 0 : 1;
	}
	message $heavy ? "[smartloot] Bolsa pesada: pegando so o que vale\n" : "[smartloot] Bolsa leve de novo\n";
}

sub onCancel { %keep = (%keep, %keepOld); onEnd(); }

1;
