# ABOUTME: `\substr(...)` and `\(substr(...) = ...)` are an LVALUE reference on the wire: a Ref marked
# ABOUTME: `lvalue: substr` of a substr Call whose first input is the variable, kept in memory.
use v5.42.0;
use Test2::V0;
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use SoN::MOP::Type ();
use lib 'lib';
use SoN::Verify;

# Audit 8, R18 (trb812): docs/research/2026-12-05-an-lvalue-reference.md.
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
for my $src (
    'my $x = 1; my $rf = \((substr($x, 0, 1) = "z")); print ref($rf), "|$x\n";',
    'my $s = "abc"; my $r = \substr($s, 1, 1); print ref($r), $$r, "\n";',
    'our $g = "abc"; my $r = \substr($g, 1); print ref($r), $$r, "\n";',
    # (a `my` a closure captures: its cell)
    'my $s = "abc"; my $f = sub { $s = "xyz" }; my $r = \substr($s, 1, 1); $f->(); print $$r, "\n";',
) {
    my ( $err, $json ) = wire($src);
    unlike $err, qr/GAP/, "lowered: $src";
    my $w = Sereal::Decoder->new->decode($json);
    my @n = $w->{methods}{'main::__PROGRAM__'}{nodes}->@*;
    my %by = map { ( $_->{id} => $_ ) } @n;
    my ($ref) = grep { $_->{op} eq 'Ref' && ( $_->{fields}{lvalue} // '' ) eq 'substr' } @n;
    ok $ref, "an LVALUE reference: $src";
    my $c = $ref ? $by{ $ref->{inputs}[0] } : {};
    is [ $c->{op} // '', $c->{fields}{name} // '', scalar( ( $c->{inputs} // [] )->@* ) ], [ 'Call', 'substr', 3 ], "of a substr of three inputs: $src";
    my $v = $by{ ( $c->{inputs} // [-1] )->[0] // -1 } // {};
    $v = $by{ $v->{inputs}[0] } // {} while ( $v->{op} // '' ) eq 'Coerce';   # (a builtin's operand, typed)
    like $v->{op} // '', qr/\A(?:LexicalAccess|EntryDef|CellRead|MakeCell)\z/, "its first input the variable: $src";
    is [ map { "$_->{rule}: $_->{detail}" } SoN::Verify::verify($w)->{violations}->@* ], [], "verifies: $src";
}
# (A `my` MADE ANEW EACH PASS: each pass's reference is to that pass's
# variable, as `\$x`'s -- fresh_each_pass on the Ref)
{
    my ( $err, $json ) = wire('my @r; for my $i (1..2) { my $s = "ab$i"; push @r, \substr($s, 1); } print join(",", map { $$_ } @r), "\n";');
    my ($ref) = grep { $_->{op} eq 'Ref' && $_->{fields}{lvalue} } Sereal::Decoder->new->decode($json)->{methods}{'main::__PROGRAM__'}{nodes}->@*;
    ok $ref && $ref->{fields}{fresh_each_pass}, 'an LVALUE reference to a `my` of a loop body is fresh each pass';
}
# (V16 rejects one of another shape)
{
    my ( undef, $json ) = wire('my $s = "abc"; my $r = \substr($s, 1, 1); print ref($r), "\n";');
    my $w = Sereal::Decoder->new->decode($json);
    my ($ref) = grep { $_->{op} eq 'Ref' && $_->{fields}{lvalue} } $w->{methods}{'main::__PROGRAM__'}{nodes}->@*;
    my ($k) = grep { $_->{op} eq 'Constant' } $w->{methods}{'main::__PROGRAM__'}{nodes}->@*;
    $ref->{inputs} = [ $k->{id} ];
    ok( ( grep { $_->{rule} eq 'lvalue-ref' } SoN::Verify::verify($w)->{violations}->@* ), 'V16: an LVALUE reference of other than a substr: rejected' );
}
done_testing;
