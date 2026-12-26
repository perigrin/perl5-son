# ABOUTME: `use integer` arithmetic is the plain nodes with `integer` set: operands
# ABOUTME: truncated, results wrapped. A bitwise op under it is signed; one on strings is not touched.
use 5.42.0;
use utf8;
use Test::More;
use File::Temp qw(tempdir);
use Sereal::Decoder ();
use SoN::Wire ();
use SoN::Deparse;

my $dir = tempdir(CLEANUP => 1);

sub src_file ($src) {
    state $n = 0;
    my $file = "$dir/p" . $n++ . ".pl";
    open my $fh, '>', $file or die; print {$fh} "$src\n"; close $fh;
    return $file;
}
sub produce ($src) {
    my $file = src_file($src);
    my $json = qx{$^X -Ilib -MO=-q,SoN,sereal,not_package=SoN $file 2>$dir/err};
    open my $e, '<', "$dir/err" or die; local $/;
    return ( scalar( eval { SoN::Wire::by_name(Sereal::Decoder->new->decode($json)) } ), <$e> =~ s{^\S+ syntax OK\n}{}mr );
}
sub run_perl ($src) { my $file = src_file($src); return scalar qx{$^X $file 2>/dev/null} =~ s{ at \S+ line \d+\.}{}gr }

# (the op, and whether the node says so)
my $in = 'my ($x, $y) = ($ENV{X} // 7, $ENV{Y} // -2); my $big = $ENV{B} // 9223372036854775807; my $f = $ENV{F} // 5.9;';
for my $case (
    [ Add      => '$x + 0.9' ],  [ Add => '"12abc" + $x' ],  [ Add => '$big + 1' ],  [ Subtract => '$f - 0.5' ], [ Multiply => '$f * 1.5' ],
    [ Multiply => '$big * 3' ],  [ Divide => '$x / $y' ], [ Divide => '(-$big - 1) / -1' ], [ Modulo => '$x % $y' ],
    [ Modulo   => '-$x % 3' ],   [ Negate => '-$f' ],     [ Negate => '-"abc$x"' ],
    [ NumLt    => '($f < 5.95) + 0' ], [ NumEq => '($f == 5.1) + 0' ], [ NumCmp => '$f <=> 5.1' ], [ NumGe => '($f >= 5.95) + 0' ],
    [ Divide   => 'eval { $x / 0.5 } // $@' ], [ Modulo => 'eval { $x % 0.5 } // $@' ],
    [ Divide   => 'do { my $z = $f; $z /= 2; $z }' ], [ Add => 'do { my %h = (k => 1.9); $h{k} += $f; $h{k} }' ],
    [ Subtract => 'do { my @a = (1.9); $a[0] -= $f; $a[0] }' ], [ Multiply => 'do { our $g = $f; $g *= 2.9; $g }' ],
    [ Add      => 'do { my $z; $z = $f + 1.9; $z }' ], [ Add => 'do { my $t = 0.5; for my $i (1 .. 3) { $t += $i + 0.9 } $t }' ],
    [ BitAnd => '$y & -1' ], [ BitOr => '$y | 1' ], [ BitXor => '$y ^ 1' ], [ Complement => '~$x' ], [ BitAnd => '$x & 3' ],
    [ BitAnd => 'do { use feature "bitwise"; "$y" & -1 }' ], [ Complement => 'do { use feature "bitwise"; ~"$x" }' ],
    [ LeftShift => '$x << 61' ], [ RightShift => '$y >> 1' ], [ RightShift => '$y >> 64' ], [ RightShift => '$y >> -2' ], [ LeftShift => '$y << -1' ],
    [ RightShift => 'do { my $z = $y; $z >>= 1; $z }' ], [ BitOr => 'do { my %h = (k => $y); $h{k} |= 1; $h{k} }' ],
    [ Complement => '~~$y' ], [ RightShift => '($y >> 1) . do { no integer; "," . ($y >> 1) }' ],
    [ Divide   => '($f / 2) . do { no integer; "," . $f / 2 }' ],
) {
    my ($op, $expr) = @$case;
    my $src = qq{use integer; $in print $expr, "\\n";};
    my ($wire, $err) = produce($src);
    is( $err, '', "$expr: the producer says nothing" ) or next;
    my @flagged = grep { $_->{op} eq $op && $_->{fields} && $_->{fields}{integer} } map { $_->{nodes}->@* } values $wire->{methods}->%*;
    ok( scalar @flagged, "$expr: its $op says integer" );
    is( join( ' ', map { $_->{stamp} } grep { $_->{stamp} ne 'Int' } @flagged ), '', "$expr: an Int" ) if $op =~ /\A(?:Add|Subtract|Multiply|Divide|Modulo)\z/;
    my $d   = SoN::Deparse->new;
    my $out = $d->render($wire);
    ok( defined $out, "$expr: rendered" ) or do { diag $d->gap; next };
    is( run_perl($out), run_perl($src), "$expr: perl's answer" ) or diag $out;
}

# ++ and -- are the plain ones (perl's i_preinc is pp_preinc: 5.9 to 6.9).
{
    my $src = qq{use integer; $in \$f++; print "\$f\\n";};
    my ($wire, $err) = produce($src);
    is( $err, '', '++: the producer says nothing' );
    is( run_perl( SoN::Deparse->new->render($wire) // '' ), run_perl($src), '++: perl\'s answer' );
}

# A string bitwise op is no different under it, and does not say so.
{
    my $src = q{use integer; use feature 'bitwise'; my $s = $ENV{X} // 'ab'; print $s |. '  ', "\n";};
    my ($wire, $err) = produce($src);
    is( $err, '', '|.: the producer says nothing' );
    ok( !( grep { $_->{fields} && exists $_->{fields}{integer} } map { $_->{nodes}->@* } values $wire->{methods}->%* ), '|.: no integer' );
    is( run_perl( SoN::Deparse->new->render($wire) // '' ), run_perl($src), '|.: perl\'s answer' );
}

# Outside its scope, the plain ops say nothing.
{
    my ($wire, $err) = produce(q{my $x = $ENV{X} // 7; print $x * 1.5, "\n";});
    is( $err, '', 'no use integer: no refusal' );
    ok( !( grep { $_->{fields} && exists $_->{fields}{integer} } map { $_->{nodes}->@* } values $wire->{methods}->%* ), 'no use integer: no integer' );
}

done_testing;
