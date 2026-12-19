# smartloot - pega só itens úteis para este bot (que o dono não usa) e equipa se for melhor.
# Tabela: control/smartloot.txt  (id nivelMinimo pontuacao)
package smartloot;
use strict;
use Plugins;
use Globals qw($char %config);
use Log qw(message);
use Time::HiRes qw(time);
use Settings;

my %tbl;
my $last = 0;
Plugins::register('smartloot', 'equipa automaticamente itens uteis', \&unload);
my $hooks = Plugins::addHooks(['start3', \&load], ['AI_pre', \&tick]);

sub unload { Plugins::delHooks($hooks); }

sub load {
	%tbl = ();
	my $f = Settings::getControlFilename('smartloot.txt');
	open my $fh, '<', $f or return;
	while (<$fh>) {
		next if /^\s*#/;
		my ($id, $lv, $sc) = split;
		$tbl{$id} = [$lv, $sc] if defined $sc;
	}
	close $fh;
	message "[smartloot] " . scalar(keys %tbl) . " itens na tabela\n";
}

sub score { my $t = $tbl{$_[0]}; return $t ? $t->[1] : 0; }

sub tick {
	return unless $config{smartLoot} && $char && $char->inventory && $char->inventory->isReady;
	return if time - $last < 5;
	$last = time;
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
			message "[smartloot] Equipando $it->{name} (pontos $t->[1] > $cur)\n";
			$it->equip;
			return;
		}
	}
}

1;
