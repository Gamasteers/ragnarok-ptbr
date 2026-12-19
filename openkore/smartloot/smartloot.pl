# smartloot - loot "de gente" para bots de suporte.
#  - pega e equipa itens uteis para o proprio bot (control/smartloot.txt: id nivelMin pontos)
#  - pega itens bons para o dono e entrega por troca (control/smartloot_owner.txt: ids)
#  - pega itens de cura e divide meio a meio com o dono (control/smartloot_heal.txt: ids)
# config: smartLoot 1, smartLoot_owner <nome do personagem do dono>
package smartloot;
use strict;
use Plugins;
use Globals qw($char %config %pickupitems %currentDeal %incomingDeal %outgoingDeal $playersList);
use Log qw(message);
use Time::HiRes qw(time);
use Settings;
use AI;
use Utils qw(distance);

my (%tbl, %own, %heal, %keep, %keepOld);
my ($lastEquip, $lastGift) = (0, 0);
my $dealing = 0;
Plugins::register('smartloot', 'loot inteligente para bots de suporte', \&unload);
my $hooks = Plugins::addHooks(
	['start3', \&load],
	['AI_pre', \&tick],
	['engaged_deal', \&onEngaged],
	['finalized_deal', \&onFinalized],
	['complete_deal', \&onEnd],
	['cancelled_deal', \&onCancel],
	['error_deal', \&onEnd],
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
	$pickupitems{$_} = 1 for keys %tbl, keys %heal;
	if ($config{smartLoot_owner}) { $pickupitems{$_} = 1 for keys %own; }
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
		next if $it->{equipped};
		if ($own{$it->{nameID}} && !$tbl{$it->{nameID}}) {
			push @g, [$it, $it->{amount}];
		} elsif ($heal{$it->{nameID}}) {
			my $k = $keep{$it->{nameID}} || 0;
			$k = $keep{$it->{nameID}} = $it->{amount} if $k > $it->{amount};
			my $give = int(($it->{amount} - $k) / 2);
			push @g, [$it, $give] if $give > 0;
		}
	}
	return @g;
}

sub tick {
	return unless $config{smartLoot} && $char && $char->inventory && $char->inventory->isReady;
	my $now = time;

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

sub onCancel { %keep = (%keep, %keepOld); onEnd(); }

1;
