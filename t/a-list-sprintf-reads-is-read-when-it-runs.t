# ABOUTME: sprintf and printf take a list's own elements, as join does: one a later argument stores into is
# ABOUTME: read when the call runs. Perl flags their operands as an lvalue's, and the lists rule skipped them.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use lib 't/lib';
use WireText qw(wire_text);

my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub compile ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    return scalar qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$f.err) || do { open my $e, '<', "$f.err"; local $/; <$e> };
}
# (as audit 8's R9: the keys, or the indices, there when the list was pushed,
# their values read when it is used -- a Slice in the call's list)
like wire_text( compile($_) ), qr/\bSlice\b/, "read again: $_" for
    'my %h = (a => 1); sub c { $h{a} = 9; "c" } print sprintf("%s|%s", (values %h), c()), "\n";',
    'my %h = (a => 1); sub c { $h{a} = 9; "c" } printf "%s|%s\n", (values %h), c();';
my $gap = qr/GAP: a list item perl aliases element by element .* is read when its list is used, and a later item may store into or reshape/;
like compile($_), $gap, "refused: $_" for
    'my @x = (1, 2); sub c { $x[0] = 9; "c" } print sprintf("%s|%s", (reverse @x), c()), "\n";',
    'my @x = (1, 2); print sprintf("%s|%s|%s", (sort @x), $x[0] = 7), "\n";',
    'my @x = (1, 2); printf "%s|%s|%s\n", (sort @x), $x[0] = 7;';
unlike compile($_), qr/GAP/, "nothing later stores: $_" for
    'my @x = (2, 1); sub c { "c" } print sprintf("%s|%s|%s", (sort @x), c()), "\n";',
    'my %h = (a => 1); printf "%s|%s\n", (values %h), 3;';
# A SCALAR handed on by an operator, beside a call that stores it
like compile($_), qr/GAP: an SV .*is read when its consumer runs, after a later operand may store it/, "refused: $_" for
    'my $x = 1; my $z = 0; sub c { $x = 9; "c" } print sprintf("%s|%s", ($z ? 0 : $x), c()), "\n";',
    'my $x = 1; my $z = 0; sub c { $x = 9; "c" } print sprintf("%s|%s", ($z || $x), c()), "\n";',
    'my @x = (1, 2); sub c { push @x, 9; "c" } print sprintf("%s|%s", $#x, c()), "\n";';
# AN ARRAY READ WHOLE is read as join reads it: where it stands, its site and
# strict refs named -- not the place a push's target is
sub nodes ($src) {
    my $t = wire_text( compile($src) );
    $t =~ s/\b(?:sprintf|join)\b/JOINS/g;
    $t =~ s{\Q$dir\E/p\d+\.pl}{FILE}g;
    return $t;
}
for my $src (
    'our @a = (1, 2); sub c { push @a, 9; "c" } print sprintf("%s-%s-%s", @a, c()), "\n";',
    'my @x = (1, 2); sub c { push @x, 9; "c" } print sprintf("%s-%s-%s", @x, c()), "\n";',
    'my @x = (1, 2); sub c { $x[0] = 9; "c" } print sprintf("%s-%s-%s", @x, c()), "\n";',
    'my %h = (a => 2); sub c { $h{a} = 9; "c" } print sprintf("%s-%s-%s", %h, c()), "\n";',
    'my %h = (a => 2); sub c { $h{b} = 9; "c" } print sprintf("%s-%s-%s", %h, c()), "\n";',
    'use strict; my $r = [1, 2]; sub c { push @$r, 9; "c" } print sprintf("%s-%s-%s", $r->@*, c()), "\n";',
) {
    is nodes($src), nodes( $src =~ s/sprintf/join/r ), "as join's: $src";
}
done_testing;
