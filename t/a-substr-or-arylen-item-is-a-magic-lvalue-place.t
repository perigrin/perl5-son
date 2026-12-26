# ABOUTME: A substr or $#a as a foreach, map or grep item is perl's magic lvalue: on the wire an
# ABOUTME: `Lvalue` place (kind substr [variable, offset, length] or arylen [array]) the alias is bound to.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use SoN::MOP::Type ();
use lib 'lib';
use SoN::Verify;

# Audit 8 (trb804) and audit 3 N11: docs/research/2026-12-06-a-magic-lvalue-place.md.
my $dir = tempdir( CLEANUP => 1 );
my $n   = 0;
sub wire ($src) {
    my $f = "$dir/p" . ++$n . '.pl';
    open my $o, '>', $f or die $!;
    print $o $src;
    close $o;
    my $json = qx($^X -Ilib -MO=-q,SoN,sereal $f 2>$f.err);
    open my $e, '<', "$f.err" or die $!;
    return ( join( '', <$e> ), $json );
}
sub nodes ($json) { ( ( eval { Sereal::Decoder->new->decode($json) } // {} )->{methods}{"main::__PROGRAM__"}{nodes} // [] )->@* }

for my $c (
    [ substr => '$_ .= "!" for (substr($x, 0, 1) = "z");', 'my $x = 1; ' ],
    [ substr => 'for (substr($x, 1)) { $_ = "Z" }', 'my $x = "abc"; ' ],
    [ substr => 'for my $e (substr($x, 0, 1), substr($x, 1, 1)) { $e = "[$e]" }', 'my $x = "ab"; ' ],
    [ substr => 'my @m = map { $_ = uc; 1 } substr($x, 1, 2);', 'my $x = "abcdef"; ' ],
    [ substr => 'my @g = grep { s/b/BB/ } substr($x, 0, 3);', 'my $x = "abcdef"; ' ],
    [ substr => 'sub c { $x = 9 } for my $e (substr($x, 0, 1)) { c(); print $e }', 'our $x = "a"; ' ],
    [ arylen => 'for ($#a) { $_ = 0 }', 'my @a = (1, 2, 3); ' ],
    [ arylen => 'my @m = map { $_-- } $#a;', 'our @a = (1, 2, 3); ' ],
    [ arylen => '$_ = 4 for $#$r;', 'my $r = [1, 2]; ' ],
) {
    my ( $kind, $body, $pre ) = @$c;
    my $src = $pre . $body . ' print "done\n";';
    my ( $err, $json ) = wire($src);
    unlike $err, qr/GAP/, "lowered: $src";
    next unless $json =~ /\S/;
    my @n = nodes($json);
    my %by = map { ( $_->{id} => $_ ) } @n;
    my ($lv) = grep { $_->{op} eq 'Lvalue' } @n;
    ok $lv && $lv->{fields}{place} && ( $lv->{fields}{kind} // '' ) eq $kind, "an Lvalue place of kind $kind: $src";
    is scalar( ( $lv->{inputs} // [] )->@* ), ( $kind eq 'substr' ? 3 : 1 ), "its inputs: $src" if $lv;
    is [ map { "$_->{rule}: $_->{detail}" } SoN::Verify::verify( Sereal::Decoder->new->decode($json) )->{violations}->@* ], [], "verifies: $src";
}

# AFTER A STORE (`substr(...) = V`) the place's length is V's, as perl's PVLV
# then names the replacement -- for an offset and length the walk can read
{
    my ( undef, $json ) = wire('my $x = "abc"; $_ .= "!" for (substr($x, 0, 1) = "zz"); print "$x\n";');
    my @n = nodes($json);
    my %by = map { ( $_->{id} => $_ ) } @n;
    my ($lv) = grep { $_->{op} eq 'Lvalue' } @n;
    is $lv && $by{ $lv->{inputs}[2] }{op}, 'Length', 'after a store, its length is the value\'s';
}

# WHAT HAS NO PLACE stays refused by name: a substr of an element (the
# LVALUE's target is a scalar variable), one stored with an offset the walk
# cannot read, a 4-argument substr is a value (perl's is no lvalue).
for my $c (
    [ 'my @a = ("abc"); for (substr($a[0], 0, 1)) { $_ = "Z" } print "@a\n";', qr/GAP: substr of other than a scalar variable/ ],
    [ 'my $x = "abc"; my $i = @ARGV ? 2 : 1; $_ .= "!" for (substr($x, $i, 1) = "z"); print "$x\n";', qr/GAP: an assignment to substr .* offset or length/ ],
    [ 'my $x = "abc"; $_ .= "!" for (substr($x, -1, 1) = "z"); print "$x\n";', qr/GAP: an assignment to substr .* offset or length/ ],
    [ 'my @a = (1, 2); for my $e ($#a) { @a = (); print "$e\n" }', qr/GAP: \$#a of a `my` array assigned whole/ ],
    [ 'my @a = (1, 2); for ($#a = 1) { push @a, 3; print "$_\n" }', qr/GAP: an assignment to \$#a as a foreach/ ],
) {
    my ( $err ) = wire( $c->[0] );
    like $err, $c->[1], "refused by name: $c->[0]";
}
# A RANGE'S BOUND is no item: `for my $i (0 .. $#a)` keeps its iterator a value (rel12)
{
    my ($err) = wire('my @a = (5, 3, 8); my ($mx, $ix) = (0, -1); for my $i (0 .. $#a) { if ($a[$i] > $mx) { $mx = $a[$i]; $ix = $i } } print "$mx $ix\n";');
    unlike $err, qr/GAP/, 'a range bounded by $#a: lowered';
}
{
    my ( $err, $json ) = wire('my $x = "abc"; for (substr($x, 0, 1, "Q")) { $_ .= "!" } print "$x\n";');
    unlike $err, qr/GAP/, 'a 4-argument substr item: lowered';
    ok !( grep { $_->{op} eq 'Lvalue' } nodes($json) ), '...as a value, no Lvalue place';
}

# (V17 rejects an Lvalue of another shape)
{
    my ( undef, $json ) = wire('my $x = "abc"; for (substr($x, 1)) { $_ = "Z" } print "$x\n";');
    my $w = Sereal::Decoder->new->decode($json);
    my @n = $w->{methods}{'main::__PROGRAM__'}{nodes}->@*;
    my ($lv) = grep { $_->{op} eq 'Lvalue' } @n;
    my ($k) = grep { $_->{op} eq 'Constant' } @n;
    $lv->{inputs}[0] = $k->{id};
    ok( ( grep { $_->{rule} eq 'lvalue-place' } SoN::Verify::verify($w)->{violations}->@* ), 'V17: an Lvalue substr of other than a variable: rejected' );
    $lv->{fields}{kind} = 'vec';
    ok( ( grep { $_->{rule} eq 'lvalue-place' } SoN::Verify::verify($w)->{violations}->@* ), 'V17: an Lvalue of another kind: rejected' );
}
done_testing;
