# ABOUTME: A foreach over a hash's values (or an element of it) whose body may delete an entry is lowered:
# ABOUTME: chalk's alias is the value's scalar; map and grep over them stay refused by name.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use lib 'lib';

# Audit 8 trt001-trt005: docs/memory/chalks-hash-alias-is-the-entry.md.
my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub wire_err ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$f.err >/dev/null);
    open my $e, '<', "$f.err" or die $!;
    return join( '', <$e> );
}
for my $src (
    'my %x = (k => 1); for my $e (values %x) { delete $x{k}; print $e // "u", "\n" }',
    'my %x = (k => 1); for (values %x) { delete $x{k}; print $_ // "u", "\n" }',
    'my %x = (k => 1); sub d { delete $x{k} } for my $e (values %x) { d(); print $e // "u", "\n" }',
    'my %x = (k => 1); for my $e (values %x) { delete $x{k}; $x{k} = 5; print $e // "u", " $x{k}\n" }',
    'my %x = (k => 1); for my $e ($x{k}) { delete $x{k}; print $e // "u", "\n" }',
) {
    unlike wire_err($src), qr/GAP/, "lowered: $src";
}
for my $c (
    [ q{my %x = (k => 1); for my $e (%x) { delete $x{k}; print $e // "u", "\n" }}, qr/GAP: a foreach, map or grep over a slice or a hash.s values, whose body may store/ ],
    [ 'my %x = (k => 1); for my $e (@x{"k"}) { delete $x{k}; print $e // "u", "\n" }', qr/GAP: a foreach, map or grep over a slice or a hash's values, whose body may store/ ],
) {
    like wire_err( $c->[0] ), $c->[1], "refused by name: $c->[0]";
}
# (the scalars themselves on the wire, an AliasList: a delete takes the entry, not the scalar)
for my $src (
    'my %x = (k => 1); print map({ delete $x{k}; $_ // "u" } values %x), "\n";',
    'my %x = (k => 1); for my $e (reverse values %x) { delete $x{k}; print $e // "u", "\n" }',
) {
    unlike wire_err($src), qr/GAP/, "built: $src";
}
done_testing;
