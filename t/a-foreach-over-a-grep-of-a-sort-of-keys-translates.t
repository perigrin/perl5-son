# ABOUTME: a foreach over grep { } sort keys %h translates: the scalars the grep
# ABOUTME: and the sort hand on are the ones keys made, new values none else holds.

use v5.42.0;
use Test2::V0;
use SoN::FromOptree;

# FOUND SELF-HOSTING (wire-check-a-value-in-its-callers-context-is-a-subs-value.t):
# Chalk::IR::Serialize::WireCheck::check's `for my $d ( grep { /::DESTROY\z/ }
# sort keys $defined->%* ) { next if $self->_inert($d); ... }` was refused as a
# foreach over "the scalars sort, grep or reverse hand on, whose body may store
# one": the walk stopped at the sort, one level down, and never saw the keys.
package G {
    sub inert ($d) { return $d =~ /x/ }
    sub check ($h) {
        my $n = 0;
        for my $d ( grep { /::D\z/ } sort keys $h->%* ) {
            next if inert($d);
            $n++;
        }
        return $n;
    }
    sub nodes ($h) { return map { "$_!" } sort keys $h->%* }
    sub walked ($h) {
        my $n = 0;
        for my $e ( grep { length } nodes($h) ) { next if inert($e); $n++ }
        return $n;
    }
    sub stored ($h) {
        my @l = ( 3, 1, 2 );
        my $n = 0;
        for my $d ( grep { $_ > 1 } sort @l ) { inert($d); $n++ }
        return $n;
    }
}

my $g = eval { SoN::FromOptree->translate( \&G::check ) };
ok( $g, 'grep over sort over keys: translates' ) or diag $@;

my $w = eval { SoN::FromOptree->translate( \&G::walked ) };
ok( $w, q{grep over a sub's results (copies perl's leavesub made): translates} ) or diag $@;

# (a sort of an array's own scalars stays refused: a store through $d is the array's)
my $s = eval { SoN::FromOptree->translate( \&G::stored ) };
like( $@, qr/the scalars sort, grep or reverse hand on/, 'grep over sort over an array: still refused' );

done_testing;
