# ABOUTME: An op that stores (an assignment, a /g match writing pos()) whose handler rebound no
# ABOUTME: slot, moved no memory and put nothing on the chain is refused by name, not dropped.

use v5.42.0;
use Test2::V0;
use lib 'lib';
use SoN::FromOptree;

# WHY (sixth final audit, U3, U4, U9, U20: stores with no node). Each of
# those was a handler (or a merge after it) that made the store's node and
# placed it nowhere -- a /g match in a loop body floated with no control and
# no memory. The handler's sites are fixed one by one; this is the rule
# under them: after the handler of a storing op, a slot was rebound, memory
# moved or the chain grew -- or the op is refused. Made to fail on purpose
# here: placement switched off, the /g match must be refused, not dropped.

sub f { my $s = shift; $s =~ /a/g; pos($s) }

ok lives { SoN::FromOptree->translate( \&f ) }, 'placed: a /g match as a statement translates';

{
    no warnings 'redefine';
    my $real = \&SoN::FromOptree::_place;
    local *SoN::FromOptree::_place = sub ( $sim, $node ) {
        return $node if $node->operation eq 'RegexMatch';   # (placed nowhere)
        return $real->( $sim, $node );
    };
    like dies { SoN::FromOptree->translate( \&f ) },
        qr/GAP: match stores \(pos\(\) on its subject\) and its handler made no store/,
        'refused: a /g match whose handler placed nothing';
}

done_testing;
