# ABOUTME: a foreach over `ref $r eq 'HASH' ? values $r->%* : $r->@*` translates where
# ABOUTME: the body may store: each arm is its aggregate's own scalars, chalk's alias list.

use v5.42.0;
use Test2::V0;
use SoN::FromOptree;

# FOUND SELF-HOSTING (wire-check-a-value-in-its-callers-context-is-a-subs-value.t):
# Chalk::IR::Serialize::WireCheck::_may_reach's `for my $n ( ref $ns eq 'HASH'
# ? values $ns->%* : $ns->@* ) { ... $self->_f( $n, 'sigil' ) ... }` was refused:
# "what a call returns as aliases ... the wire has no alias list" -- $ns is
# no place B::SoN names. A foreach directly over `values $ns->%*` was not.
package G {
    sub g { $_[0] }
    sub walk ($self, $m) {
        my $ns = $m->nodes;
        my $n = 0;
        for my $x ( ref $ns eq 'HASH' ? values $ns->%* : $ns->@* ) { $n++ if $self->f($x) }
        return $n;
    }
}

my $g = eval { SoN::FromOptree->translate( \&G::walk ) };
ok( $g, 'translates' ) or diag $@;

done_testing;
