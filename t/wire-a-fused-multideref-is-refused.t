# ABOUTME: A peephole-fused `multideref` (code perl compiled before B::SoN turned the optimizer off:
# ABOUTME: List::Util, which B::SoN loads) is refused by name, not walked as an element with no index.
use v5.42.0;
use Test2::V0;
use JSON::PP;

# TRACED (audit 16, ka145): List::Util::_Pair::key is `shift->[0]`, a
# multideref carrying its index in its aux list. The op map popped the
# container alone and made a Subscript with no index, at no memory version.
my $w = qx($^X -Ilib -MO=-q,SoN,json -e 'use List::Util qw(first); print first { \$_ } 1; print "\\n"' 2>/dev/null);
my $wire = JSON::PP->new->decode($w);
my $g = $wire->{methods};
ok !exists $g->{'List::Util::_Pair::key'}, '_Pair::key is not on the wire';
like $wire->{refused}{'List::Util::_Pair::key'} // '', qr/\AGAP: .*multideref/, 'refused by name';
is [ grep { $_->{op} eq 'Subscript' && ( $_->{inputs} // [] )->@* < 2 } map { $_->{nodes}->@* } values %$g ], [], 'no element without an index anywhere';
done_testing;
