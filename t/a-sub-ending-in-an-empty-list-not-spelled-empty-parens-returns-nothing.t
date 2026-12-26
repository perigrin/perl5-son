# ABOUTME: A sub ending in an empty list not spelled `()` -- `((), ())`, `("a", ())`, `do { () }`,
# ABOUTME: `eval { () }`, a sub with no body -- returns what its items push, and nothing below them.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use lib 'lib';
use Sereal::Decoder ();
use SoN::MOP::Type ();

# THE DEFECT (seventh final audit, V4, 18 probes: t/tc36, tn85-tn87, tn98,
# tn105, tn108-tn112, to35, to47-to49, to51-to53). Audit 6's U5 fix knew a
# sub ending in the op `()` (a stub). Three shapes were left:
#  (a)/(c) a list of items some of which are empty: the walk popped one value
#     per item, and an empty item pushes none, so the Return took what an
#     earlier statement left below the list's mark (the `shift`);
#  (b) a `do`/`eval` block ending in `()` (the same residue), and a sub whose
#     one exit is valueless: its Return was one undef, which a caller's merge
#     took as one element.

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub graph ($src, $name) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    my $w = Sereal::Decoder->new->decode( scalar qx($^X -Ilib -MO=-q,SoN,sereal $f 2>/dev/null) || '{}' );
    my $g = $w->{methods}{$name} or return undef;
    return { map { ( $_->{id} => $_ ) } $g->{nodes}->@* };
}
sub describe ($by, $id) {
    my $x = $by->{$id};
    return 'undef' if $x->{op} eq 'Constant' && $x->{fields}{const_type} eq 'undef';
    return "'$x->{fields}{value}'" if $x->{op} eq 'Constant';
    return '(' . join( ', ', map { describe( $by, $_ ) } $x->{inputs}->@* ) . ')' if $x->{op} eq 'ArrayLiteral';
    return describe( $by, $x->{inputs}[0] ) if $x->{op} eq 'Coerce';
    return $x->{op};
}
# (the Return's list face and scalar face, as perl values)
sub faces ($src, $name = 'main::c1') {
    my $by = graph( $src, $name ) or return 'no graph';
    my ($ret) = grep { $_->{op} eq 'Return' } values %$by;
    my ( $list, $scalar ) = $ret->{inputs}->@*;
    return describe( $by, $list ) . ' / ' . ( defined $scalar ? describe( $by, $scalar ) : 'no scalar face' );
}
# (does the Return's value reach the `shift` an earlier statement made?)
sub reaches_shift ($src) {
    my $by = graph( $src, 'main::c1' ) or return 'no graph';
    my ($ret) = grep { $_->{op} eq 'Return' } values %$by;
    my ( %seen, @todo ) = ();
    @todo = $ret->{inputs}->@*;
    while ( defined( my $id = shift @todo ) ) {
        next if $seen{$id}++;
        my $x = $by->{$id};
        return 1 if $x->{op} eq 'Call' && ( $x->{fields}{name} // '' ) eq 'shift';
        push @todo, $x->{inputs}->@* unless $x->{op} eq 'If';
    }
    return 0;
}

my %faces = (
    'sub c1 { my $x = shift; ((), ()) }'      => '() / undef',
    'sub c1 { my $x = shift; (), () }'        => '() / undef',
    'sub c1 { my $x = shift; ((), (), ()) }'  => '() / undef',
    'sub c1 { my $x = shift; ((), "a", ()) }' => "('a') / undef",
    'sub c1 { my $x = shift; ("a", ()) }'     => "('a') / undef",
    'sub c1 { my $x = shift; ((), undef) }'   => '(undef) / undef',
    'sub c1 { my $x = shift; ((), "a") }'     => "('a') / 'a'",
    'sub c1 { my $x = shift; do { () } }'     => '() / undef',
    'sub c1 { my $x = shift; eval { () } }'   => '() / undef',
    'sub c1 { () }'                           => '() / undef',
    'sub c1 { }'                              => '() / undef',
);
is faces($_), $faces{$_}, $_ for sort keys %faces;

for my $src (
    'sub c1 { my $x = shift; return "t" if $x; ((), ()) }',
    'sub c1 { my $x = shift; if ($x) { return "t" } ((), ()) }',
    'sub c1 { my $x = shift; $x and return "t"; ((), "a", ()) }',
    'sub c1 { my $x = shift; return "t" if $x; ((), undef) }',
    'sub c1 { my $x = shift; return "t" if $x; do { () } }',
) {
    is reaches_shift($src), 0, "the value is not what was below the list: $src";
}

# A CALL WHOSE CALLEE IS NOT KNOWN HERE (a code reference, a method) returns
# a count no one knows, and the merge took it as one value: `$f->()` of
# `sub { () }` gave one element, of `sub { (1, 2) }` one for two. Refused by
# name where another exit merges with it; alone it is passed through as is.
# LOWERED AGAIN beside exits of one value (`return "t"`): the call is made in
# the caller's context since audit 8, and chalk prints perl's answer
# (t/a-method-call-merges-with-one-value-exits.t). Beside a list too: the graph
# says the call's context, and need not know its count (perigrin, 2026-12-22).
sub refusal ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    my $err = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>&1 >/dev/null);
    return $err =~ /(GAP: [^\n]*count[^\n]*)/ ? 'refused' : 'not refused';
}
for my $src (
    'my $f = sub { () }; sub c1 { my $x = shift; return "t" if $x; $f->() } my @a = c1(0);',
    'my $f = sub { (1, 2) }; sub c1 { my $x = shift; return "t" if $x; return $f->() } my @a = c1(0);',
    'package O; sub new { bless {}, shift } sub m { () } package main; my $o = O->new; sub c1 { my $x = shift; return "t" if $x; $o->m } my @a = c1(0);',
) {
    is refusal($src), 'not refused', $src;
}
is refusal('my $f = sub { () }; sub c1 { my $x = shift; return ("t", "u") if $x; $f->() } my @a = c1(0);'), 'not refused',
    'beside a list exit: built';
is refusal('my $f = sub { () }; sub c1 { $f->() } my @a = c1(0);'), 'not refused', 'one way out: passed through';

done_testing;
